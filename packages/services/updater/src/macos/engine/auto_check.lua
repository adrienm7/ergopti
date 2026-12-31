--- updater/engine/auto_check.lua

--- ==============================================================================
--- MODULE: Automatic Update Checks (macOS)
--- DESCRIPTION:
--- Owns the automatic update-check cadence and the check itself on macOS. The
--- launcher's Sparkle controller only downloads and installs, when the user asks
--- (ergoptiplus://updater/check/<channel>); Sparkle's own scheduler is off
--- (SUEnableAutomaticChecks is false in the launcher's Info.plist).
---
--- FEATURES & RATIONALE:
--- 1. One schedule on every driver: common/updater/engine/schedule.lua decides
---    from the wall clock and the persisted check record (Storage port, shared
---    key), so every menu preset works (Sparkle refuses intervals under an
---    hour), a restart mid-interval does not check at boot, and a Mac that was
---    off past its due time catches up once the boot delay has passed.
--- 2. One release list: the check reads update_check.releases_url with an ETag
---    and keeps the channel's latest release through the shared registry and
---    offer rule; a 304 reuses the list copy kept in the Storage port
---    (check_state.list_storage_key), so a restart does not spend one of the 60
---    anonymous GitHub API calls an hour. The copy keeps only the fields the
---    check reads, since the full list with its notes is several megabytes.
--- 3. Never on the typing path: evaluations run from timers and the wake
---    watcher, and the request is asynchronous.
--- 4. Paused: nothing is dispatched and the record is left as it is. A wake
---    restarts the boot delay and re-evaluates at once.
--- 5. Never installs: a new release is announced once (last_notified_tag) and
---    offered by the About row; Sparkle installs only on that click.
--- 6. One interval owner: the frequency rows persist config.toml [updater]
---    check_interval_seconds through the menu's preferences transaction; a
---    value outside the presets snaps to the nearest one.
--- 7. A manual check (check_now) reads the same list with the same ETag, is
---    recorded like an automatic one and answers the update-check window with
---    the shared result (updater.check_result): the release it offers is the
---    one the About row names, and it is not announced again afterwards.
--- 8. When the API gives no list (its anonymous rate limit spent, a proxy
---    blocking api.github.com), both checks read the public releases Atom feed
---    on github.com, the changelog window's alternate source: Sparkle installs
---    from the channel's appcast, so the feed's tags are all a check needs (#99).
--- 9. The manual check goes through the launcher's native HTTP worker
---    (core/network/adapters/managed_http_worker.lua), whose closed failure
---    reasons give a native receipt: the window names a proxy, offline or
---    certificate cause the managed-network contract classified from it, as on
---    Windows and Linux (UPD-13). The background check runs through its own
---    worker transport and only logs its failure: at INFO when that receipt
---    proves the Mac offline, since a missing network is no fault (maintainer
---    report 2026-12-18), at WARNING otherwise.
--- ==============================================================================

local M = {}
local pending_session_cleanup = nil

local Identifiers = require("core.text.engine.identifiers")
local Logger    = require("core.logger.engine.logger")
local Paths     = require("core.fs.engine.paths")
local FileSystem = require("core.fs.adapters.file_system")
local JsonCodec = require("core.fs.adapters.json_codec")
local Schedule  = require("updater.engine.schedule")
local ListCache = require("updater.engine.list_cache")
local Parser   = require("updater.engine.release_parser")
local CheckResult = require("updater.engine.check_result")
local MinimumSystem = require("updater.engine.minimum_system")
local RateLimit = require("updater.engine.rate_limit")
local ReleaseSources = require("updater.engine.release_sources")
local Updater   = require("updater.engine")
local UpdateLauncher = require("updater.adapters.update_launcher")
local notifications = require("core.ui.engine.notifications")
local i18n      = require("core.i18n.engine.i18n")

local LOG = "updater.auto_check"

-- The flat preference key mapped to config.toml [updater] check_interval_seconds
-- by settings/engine/preferences/preferences.lua.
M.STATE_KEY = "update_check_interval_seconds"

--- The name GitHub's API requires of a client: the product and the running version.
--- Asked for at each request, since the launcher gives the version after this loads.
--- @param version string
--- @return string
local function user_agent(version)
	return Identifiers.product_names.app .. "-Updater-macOS/" .. version
end





-- ==================================
-- ==================================
-- ======= 1/ Shared Defaults =======
-- ==================================
-- ==================================

--- Loads the automatic-check contract from the shared updater defaults. It has
--- no fallback: a guessed cadence or URL would check the wrong list or never.
--- @return table config { timing, state_key, list_key, releases_url, feed_url, timeout_sec }
function M.load_config()
	local path = Paths.shared("updater/data/defaults.json")
	local raw = type(path) == "string" and path ~= "" and FileSystem.read(path) or nil
	if type(raw) ~= "string" then error("the shared updater defaults are unreadable", 0) end
	local decoded, decode_err = JsonCodec.decode(raw)
	if decode_err or type(decoded) ~= "table" then
		error("the shared updater defaults are not JSON: " .. tostring(decode_err), 0)
	end
	local ok, err = Schedule.validate_timing(decoded.timing)
	if not ok then error("the shared updater timing is invalid: " .. tostring(err), 0) end
	local state_key = type(decoded.check_state) == "table" and decoded.check_state.storage_key or nil
	local list_key = type(decoded.check_state) == "table" and decoded.check_state.list_storage_key or nil
	local template = type(decoded.update_check) == "table" and decoded.update_check.releases_url or nil
	local sources = decoded.release_sources
	local timeout_sec = type(sources) == "table" and sources.source_timeout_sec or nil
	local feed_template = type(sources) == "table" and sources.atom_feed_url or nil
	if type(state_key) ~= "string" or state_key == "" then
		error("the shared updater defaults declare no check_state.storage_key", 0)
	end
	if type(list_key) ~= "string" or list_key == "" or list_key == state_key then
		error("the shared updater defaults declare no distinct check_state.list_storage_key", 0)
	end
	if type(template) ~= "string" or not template:find("{owner}/{repo}", 1, true) then
		error("the shared updater defaults declare no update_check.releases_url", 0)
	end
	if type(timeout_sec) ~= "number" or timeout_sec <= 0 then
		error("the shared updater defaults declare no release_sources.source_timeout_sec", 0)
	end
	if type(feed_template) ~= "string" or not feed_template:find("{owner}/{repo}", 1, true) then
		error("the shared updater defaults declare no release_sources.atom_feed_url", 0)
	end
	local function expand(text)
		return (text:gsub("{owner}", function() return Updater.GH_OWNER end)
			:gsub("{repo}", function() return Updater.GH_REPO end))
	end
	return { timing = decoded.timing, state_key = state_key, list_key = list_key, releases_url = expand(template),
		feed_url = expand(feed_template), timeout_sec = timeout_sec }
end

--- The managed-network failure contract over the canonical policy; it has no
--- fallback: without it no failed check could name a cause.
--- @return table contract core.network.engine.failure instance.
function M.failure_contract()
	local path = Paths.shared("core/network/data/managed_network.json")
	local raw = type(path) == "string" and path ~= "" and FileSystem.read(path) or nil
	if type(raw) ~= "string" then error("the canonical managed network policy is unreadable", 0) end
	local decoded, decode_err = JsonCodec.decode(raw)
	if decode_err or type(decoded) ~= "table" then
		error("the canonical managed network policy is not JSON: " .. tostring(decode_err), 0)
	end
	return require("core.network.engine.failure").new(decoded)
end

--- Reads a header case-insensitively (HTTP/2 lowercases names, Foundation
--- capitalises them).
--- @param headers table|nil
--- @param wanted string Lowercase header name.
--- @return string|nil
local function header_value(headers, wanted)
	if type(headers) ~= "table" then return nil end
	for key, value in pairs(headers) do
		if type(key) == "string" and key:lower() == wanted and type(value) == "string" and value ~= "" then
			return value
		end
	end
	return nil
end

--- Logs, at info level, the newer releases a check passed over because they
--- carry no macOS archive: a release for another OS only is no error.
--- @param tags table Skipped release tags, newest first.
--- @param channel string Registry channel id.
local function log_skipped(tags, channel)
	for _, tag in ipairs(tags) do
		Logger.info(LOG, "Release %s of channel '%s' carries no macOS archive; a newer release for another OS "
			.. "only is skipped.", tostring(tag), tostring(channel))
	end
end

--- An HTTP entity-tag is a quoted opaque value, optionally prefixed by W/.
local function valid_etag(value)
	if type(value) ~= "string" then return false end
	local opaque = value:sub(1, 2) == "W/" and value:sub(3) or value
	return opaque:match('^"[^"%c]*"$') ~= nil
end





-- ============================
-- ============================
-- ======= 2/ The Owner =======
-- ============================
-- ============================

--- The interval a menu state stores, snapped to a preset; the default one
--- when it stores none or an invalid one.
--- @param state table Menu state (holds update_check_interval_seconds).
--- @param timing table The shared timing.
--- @return number seconds
local function stored_interval(state, timing)
	local raw = state[M.STATE_KEY]
	if raw == nil then return timing.default_check_interval_sec end
	-- The shared value schema's declaration: a whole number of seconds, 0 = never.
	local ValueCheck = require("settings.engine.value_check")
	local checked = ValueCheck.check_value(ValueCheck.declaration(ValueCheck.KEY.UPDATER_CHECK_INTERVAL_SECONDS), raw)
	if not checked.ok then
		Logger.warn(LOG, "config.toml check_interval_seconds '%s' is refused (%s, %s..%s s).",
			tostring(raw), checked.reason, tostring(checked.min), tostring(checked.max))
		return timing.default_check_interval_sec
	end
	local seconds = Schedule.snap_interval(raw, timing)
	return seconds
end

--- Exposes the existing snapped preference for source-run menu captions.
--- @param state table Menu state holding update_check_interval_seconds.
--- @param config table|nil Existing load_config() result.
--- @return number seconds The effective preset interval.
function M.stored_interval(state, config)
	if type(state) ~= "table" then error("the stored check interval needs the menu state", 2) end
	return stored_interval(state, (config or M.load_config()).timing)
end

--- The preset code of the interval a menu state stores, for a driver that
--- starts no owner: a local version names the preset on its greyed row.
--- @param state table Menu state (holds update_check_interval_seconds).
--- @param config table|nil load_config() result (tests pass one).
--- @return string code The preset's menu label key suffix.
function M.stored_interval_code(state, config)
	if type(state) ~= "table" then error("the stored check interval needs the menu state", 2) end
	local timing = (config or M.load_config()).timing
	local _, code = Schedule.snap_interval(stored_interval(state, timing), timing)
	return code
end

--- Creates the automatic-check owner of one menu session.
--- @param opts table
---   state table Menu state (holds update_check_interval_seconds).
---   save function(): boolean Transactional preferences save.
---   channel function(): string The subscribed channel.
---   is_paused function(): boolean The driver's pause.
---   on_available function(release) A new release { tag, channel } was found.
---   on_checked function|nil A background check ended and was recorded.
---   config table|nil load_config() result (tests pass one).
---   timer table { after(sec, fn) -> handle, committed; cancel(handle) -> boolean }
---   storage table { get(key, default), read_exact(key) -> ok, value, set(key, value) -> boolean }
---   http table Background transport { get(url, headers, callback(result)) -> boolean }; a
---     failed transfer's result carries failure_receipt, its native receipt.
---   manual_http table Distinct manual transport with the same contract.
---   failure_contract table The managed-network contract
---     (core.network.engine.failure) that classifies that receipt.
---   now function(): number Wall clock in epoch seconds.
---   current_version function(): string|nil, installed_channel function(): string|nil
---   carries function(chunk): boolean|nil Whether a release object holds a macOS
---     archive (default: updater.engine release_carries_platform).
---   system_refusal function(notes): table|nil Why this Mac cannot run a release
---     (default: updater.engine system_refusal).
--- @return table owner
function M.new(opts)
	if type(opts) ~= "table" or type(opts.state) ~= "table" or type(opts.save) ~= "function"
		or type(opts.channel) ~= "function" or type(opts.is_paused) ~= "function"
		or type(opts.on_available) ~= "function" or type(opts.timer) ~= "table"
		or type(opts.storage) ~= "table" or type(opts.http) ~= "table"
		or type(opts.manual_http) ~= "table" or opts.manual_http == opts.http or type(opts.now) ~= "function" then
		error("the automatic update-check owner needs its state, save, channel, pause, callback and distinct transport ports", 2)
	end
	if type(opts.storage.read_exact) ~= "function" then
		error("the automatic update-check owner needs an exact storage read", 2)
	end
	if type(opts.failure_contract) ~= "table" or type(opts.failure_contract.classify) ~= "function" then
		error("the automatic update-check owner needs the managed-network failure contract", 2)
	end
	local config = opts.config or M.load_config()
	if type(config.feed_url) ~= "string" or config.feed_url == "" then
		error("the automatic update-check owner needs the releases Atom feed URL", 2)
	end
	local timing = config.timing
	local current_version = opts.current_version or Updater.current_version
	local installed_channel = opts.installed_channel or Updater.installed_channel
	local carries = opts.carries or Updater.release_carries_platform
	local system_refusal = opts.system_refusal or Updater.system_refusal
	if type(carries) ~= "function" or type(system_refusal) ~= "function" then
		error("the automatic update-check owner needs the platform and minimum-system predicates", 2)
	end
	--- Why this Mac cannot run one release object of a list, or nil.
	local function refusal_of(chunk) return system_refusal(Parser.parse_notes(chunk)) end
	local owner = {}

	local timer_handle = nil
	local record = nil
	local started_at = nil
	local list_cache = nil     -- { url, etag, body } of the last 200, kept in the Storage port
	local in_flight = false
	local latest = nil         -- { tag, channel } offered by the last check
	local active = false
	local generation = 0
	-- Manual answers survive channel changes, but not a retired schedule owner.
	local manual_generation = 0
	local check_sequence = 0
	local published_sequence = 0

	--- The check record, loaded once; a missing install seed is created.
	local function load_record()
		if record then return record end
		local called, read_ok, stored = pcall(opts.storage.read_exact, config.state_key)
		if not called or read_ok ~= true then
			Logger.error(LOG, "The update-check record could not be read; retrying without overwriting it.")
			return nil
		end
		local state, dropped = Schedule.sanitize_state(stored)
		for _, field in ipairs(dropped) do
			Logger.warn(LOG, "Dropped the invalid '%s' of the stored update-check record.", field)
		end
		record = state
		if state.seed == nil then
			-- Spread, not secrecy: installs first run at different times.
			state.seed = string.format("%08x%08x", opts.now() % 4294967296,
				math.floor(os.clock() * 1000000) % 4294967296)
			if opts.storage.set(config.state_key, state) ~= true then
				Logger.error(LOG, "The new update-check record could not be saved.")
			end
		end
		return record
	end

	--- Saves the record; a refused write still advances this session's copy.
	local function save_record(state)
		record = state
		if opts.storage.set(config.state_key, state) == true then return true end
		Logger.error(LOG, "The update-check record could not be saved; this session keeps its copy.")
		return false
	end

	--- The list copy an earlier session stored, when it belongs to this list URL.
	--- @return table|nil copy { url, etag, body }
	local function load_list_cache()
		local stored = opts.storage.get(config.list_key, nil)
		if stored == nil then return nil end
		local copy, reason = ListCache.validate(stored, config.releases_url)
		if not copy then
			Logger.warn(LOG, "Dropped the unusable stored copy of the release list: %s.", reason)
			return nil
		end
		if not valid_etag(copy.etag) then
			Logger.warn(LOG, "Dropped the stored release list with an invalid ETag.")
			return nil
		end
		local decoded, decode_error = JsonCodec.decode(copy.body)
		if decode_error or type(decoded) ~= "table" then
			Logger.warn(LOG, "Dropped the malformed stored copy of the release list.")
			return nil
		end
		for _, entry in pairs(decoded) do
			if type(entry) ~= "table" or type(entry.tag_name) ~= "string" or entry.tag_name == "" then
				Logger.warn(LOG, "Dropped the stored release list containing an invalid entry.")
				return nil
			end
		end
		return copy
	end
	list_cache = load_list_cache()

	--- Keeps the fields the check reads from a validated list (the macOS
	--- archives among its assets included), with its ETag.
	--- A refused write leaves this session's copy; the next start sends a full request.
	--- @param decoded table The decoded release array.
	--- @param etag string|nil The response's validator.
	local function store_list_cache(decoded, etag)
		-- An empty array would encode as a JSON object, which no copy may hold.
		if not valid_etag(etag) or #decoded == 0 then
			list_cache = nil
			if opts.storage.set(config.list_key, nil) ~= true then
				Logger.error(LOG, "The stale copy of the release list could not be removed.")
			end
			return
		end
		local kept = {}
		for index, entry in ipairs(decoded) do
			kept[index] = { tag_name = entry.tag_name, published_at = entry.published_at,
				prerelease = entry.prerelease, draft = entry.draft,
				-- Of the notes, only what a 304 answered from this copy still needs
				body = MinimumSystem.line(MinimumSystem.parse(entry.body)) }
			-- The macOS archives only, so a 304 answered from this copy still
			-- skips a release published for another OS (read_list's predicate)
			local archives = {}
			for _, asset in ipairs(type(entry.assets) == "table" and entry.assets or {}) do
				if type(asset) == "table" and type(asset.name) == "string" then
					local named = { name = asset.name, browser_download_url = asset.browser_download_url }
					local encoded = JsonCodec.encode({ assets = { named } })
					if type(encoded) == "string" and carries(encoded) == true then archives[#archives + 1] = named end
				end
			end
			if #archives > 0 then kept[index].assets = archives end
		end
		local body, encode_error = JsonCodec.encode(kept)
		if type(body) ~= "string" then
			list_cache = nil
			Logger.error(LOG, "The release list copy could not be encoded: %s.", tostring(encode_error))
			return
		end
		list_cache = { url = config.releases_url, etag = etag, body = body }
		if opts.storage.set(config.list_key, list_cache) ~= true then
			Logger.error(LOG, "The release list copy could not be saved; this session keeps it.")
		end
	end

	--- The interval in force: the persisted preference snapped to a preset.
	function owner.interval()
		return stored_interval(opts.state, timing)
	end

	--- The preset code of the interval in force (its menu label key suffix).
	function owner.interval_code()
		local _, code = Schedule.snap_interval(owner.interval(), timing)
		return code
	end

	--- The presets, in menu order.
	function owner.presets()
		return timing.check_interval_presets
	end

	--- A copy of the checks' record, for the About row that says when they last
	--- ran; nil when it cannot be read.
	function owner.check_record()
		local record = load_record()
		if not record then return nil end
		return { last_check_at = record.last_check_at, last_success_at = record.last_success_at, failures = record.failures }
	end

	--- The release the last check offered, or nil.
	function owner.latest()
		return latest
	end

	local evaluate

	--- Arms the one schedule timer.
	local function arm(delay_sec)
		local handle, committed
		handle, committed = opts.timer.after(delay_sec, function()
			if not active or handle == nil or timer_handle ~= handle then return end
			timer_handle = nil
			evaluate()
		end)
		timer_handle = handle
		if committed ~= true or handle == nil then
			active = false
			Logger.error(LOG, "The update-check timer could not be armed.")
			if handle ~= nil then
				if opts.timer.cancel(handle) == true then
					timer_handle = nil
				else
					Logger.error(LOG, "The refused update-check timer remains owned pending cleanup.")
				end
			end
			return false
		end
		return true
	end

	--- Records one completed check and announces a new release once.
	local function complete(ok, release, request_sequence)
		in_flight = false
		if request_sequence < published_sequence then return end
		published_sequence = request_sequence
		local previous = load_record()
		if not previous then return end
		local state = Schedule.record_check(previous, opts.now(), ok)
		save_record(state)
		Logger.info(LOG, "Background check recorded: %s (consecutive failures: %d).",
			ok and "success" or "failure", state.failures)
		latest = release or nil
		if type(opts.on_checked) == "function" then
			local ok_checked, checked_err = pcall(opts.on_checked)
			if not ok_checked then Logger.error(LOG, "The end of a background check could not be shown: %s.", tostring(checked_err)) end
		end
		if not release then return end
		if state.last_notified_tag == release.tag then
			Logger.info(LOG, "Background check result: %s available, already notified.", release.tag)
			return
		end
		local notified = {}
		for field, value in pairs(state) do notified[field] = value end
		Logger.info(LOG, "New release available: %s (channel %s).", release.tag, release.channel)
		local ok_notify, accepted = pcall(opts.on_available, release)
		if not ok_notify or accepted ~= true then
			Logger.error(LOG, "Update notification was not accepted: %s.", tostring(accepted))
			return
		end
		if not active or request_sequence ~= published_sequence then return end
		notified.last_notified_tag = release.tag
		save_record(notified)
	end

	--- Interprets one release list for the subscribed channel. An API list
	--- offers the newest release that carries a macOS archive: a release
	--- published for another OS only (the hand-made v1.1.6-dev prereleases held
	--- the Windows executables alone) is skipped and logged. A feed list names
	--- tags only, so it keeps the channel's newest tag.
	--- @param body string Release list JSON.
	--- @param channel string Registry channel id.
	--- @param from_feed boolean|nil The list comes from the public Atom feed.
	local function read_list(body, channel, from_feed)
		local registry = Updater.channels()
		local chunks = Parser.split_releases_array(body)
		local tags = {}
		for index, chunk in ipairs(chunks) do tags[index] = Parser.parse_tag(chunk) end
		local current, installed = current_version(), installed_channel()
		local best, withheld = CheckResult.select(chunks, tags, {
			registry = registry, channel = channel, current = current, installed = installed,
			carries = from_feed ~= true and carries or nil, system_refusal = refusal_of,
			on_skipped = function(names) log_skipped(names, channel) end,
		})
		if withheld then Logger.info(LOG, "%s", CheckResult.withheld_line(withheld)) end
		if not best then
			Logger.info(LOG, "Background check result: no release on channel '%s' yet.", channel)
			return nil
		end
		local tag = tags[best]
		if not registry.should_offer(tag, current, channel, installed) then
			Logger.info(LOG, "Background check result: up to date (current %s, latest %s, channel %s).",
				tostring(current), tag, channel)
			return nil
		end
		return { tag = tag, channel = channel }
	end

	--- The headers of one list request, conditional on the stored copy.
	local function list_headers(copy)
		local headers = { Accept = "application/vnd.github+json", ["User-Agent"] = user_agent(current_version()) }
		if copy then headers["If-None-Match"] = copy.etag end
		return headers
	end

	--- Reads one list response: the usable body, or nil with the failure reason
	--- (an updater.check_result reason name), its English cause and the
	--- evidence a failed check names (updater.check_result failure_key).
	--- @param result table|nil The HTTP port's result.
	--- @return string|nil body
	--- @return string|nil reason
	--- @return string|nil detail
	--- @return table|nil evidence { rate_limited = true } for an exhausted limit,
	---   { server_unavailable = true } for an HTTP 5xx answer, { receipt } for a
	---   failed transfer whose transport gave its native receipt
	local function read_response(result, request_copy, may_store)
		local status = type(result) == "table" and tonumber(result.status) or 0
		if status == 304 and request_copy then
			Logger.debug(LOG, "Release list unchanged (304); reusing the stored copy.")
			return request_copy.body
		end
		-- An answer that does not open a JSON array (a proxy or captive portal
		-- answering with HTTP 200) is no list, by the rule Linux shares (UPD-1).
		if type(result) == "table" and result.ok == true and ReleaseSources.opens_release_array(result.body) then
			local decoded, decode_error = JsonCodec.decode(result.body)
			if decode_error or type(decoded) ~= "table" then
				return nil, "parse_failed", "a malformed release list: " .. tostring(decode_error)
			end
			for _, entry in pairs(decoded) do
				if type(entry) ~= "table" or type(entry.tag_name) ~= "string" or entry.tag_name == "" then
					return nil, "parse_failed", "a release without a tag"
				end
			end
			if may_store ~= false then store_list_cache(decoded, header_value(result.headers, "etag")) end
			return result.body
		end
		local limited = RateLimit.exhausted_detail(status, header_value(result.headers, "x-ratelimit-remaining"),
			header_value(result.headers, "x-ratelimit-reset"))
		if limited then return nil, "no_connection", limited, { rate_limited = true } end
		-- GitHub answered but is failing: the service is unavailable, the app is fine
		if status >= 500 and status <= 599 then
			return nil, "no_connection", "HTTP " .. tostring(status), { server_unavailable = true }
		end
		local receipt = type(result) == "table" and type(result.failure_receipt) == "table"
			and result.failure_receipt or nil
		return nil, "no_connection",
			tostring(type(result) == "table" and (result.error or ("HTTP " .. tostring(status))) or "no result"),
			receipt and { receipt = receipt } or nil
	end

	--- The evidence a failed check names (updater.check_result failure_key):
	--- the exhausted rate limit, and the cause the managed-network contract
	--- classifies from the transfer's native receipt. No receipt, no cause.
	--- @param evidence table|nil read_response()'s evidence.
	--- @return table|nil { rate_limited, server_unavailable, report }
	local function check_evidence(evidence)
		if type(evidence) ~= "table" then return nil end
		local report = nil
		if type(evidence.receipt) == "table" and next(evidence.receipt) ~= nil then
			local classified, value = pcall(opts.failure_contract.classify, evidence.receipt, {})
			if classified then report = value
			else Logger.error(LOG, "The check's failure receipt could not be classified: %s.", tostring(value)) end
		end
		return { rate_limited = evidence.rate_limited == true,
			server_unavailable = evidence.server_unavailable == true, report = report }
	end

	--- Reads the public releases Atom feed after the API gave no list, and
	--- answers once with its tags as a release list, or with both causes.
	--- @param http table Transport owned by this check kind.
	--- @param api_detail string Why the API list failed.
	--- @param done function(body|nil, detail|nil)
	local function read_feed(http, api_detail, done)
		local settled = false
		local function settle(body, detail)
			if settled then return end
			settled = true
			done(body, detail)
		end
		local headers = { Accept = "application/atom+xml", ["User-Agent"] = user_agent(current_version()) }
		local ok_dispatch, sent = pcall(http.get, config.feed_url, headers, function(result)
			local status = type(result) == "table" and result.status or 0
			local body = type(result) == "table" and result.body or nil
			local ok, reason = ReleaseSources.classify_feed(status, body, type(result) == "table" and result.error or nil)
			local list
			if ok then list, reason = ReleaseSources.feed_release_list(body, Updater.GH_OWNER, Updater.GH_REPO) end
			if not list then return settle(nil, api_detail .. "; Atom feed: " .. tostring(reason)) end
			settle(list, nil)
		end)
		if not ok_dispatch or sent ~= true then
			settle(nil, api_detail .. "; Atom feed: " .. (ok_dispatch and "the request was refused" or tostring(sent)))
		end
	end

	--- Sends one conditional request for the release list.
	local function dispatch(channel)
		in_flight = true
		local request_generation = generation
		check_sequence = check_sequence + 1
		local request_sequence = check_sequence
		local completed = false
		local request_copy = list_cache
		local ok_dispatch, sent = pcall(opts.http.get, config.releases_url, list_headers(request_copy), function(result)
			if completed or not active or request_generation ~= generation then return end
			completed = true
			if channel ~= opts.channel() then
				in_flight = false
				Logger.info(LOG, "Discarded a completed check for the previous channel '%s'.", channel)
				return
			end
			local body, reason, detail, evidence = read_response(result, request_copy,
				request_sequence >= published_sequence)
			if not body and reason == "no_connection" then
				Logger.info(LOG, "Background check: the GitHub API gave no list (%s); reading the Atom feed.", detail)
				read_feed(opts.http, detail, function(feed_body, feed_detail)
					if not active or request_generation ~= generation then return end
					if channel ~= opts.channel() then
						in_flight = false
						Logger.info(LOG, "Discarded a completed check for the previous channel '%s'.", channel)
						return
					end
					if not feed_body then
						-- The API attempt's evidence names the cause, as for a manual check
						local _, state = CheckResult.classify_failure("no_connection", check_evidence(evidence))
						if state == "offline" then
							Logger.info(LOG, "Background check: offline, GitHub unreachable (%s).", feed_detail)
						else
							Logger.warn(LOG, "Background check failed: %s.", feed_detail)
						end
						complete(false, nil, request_sequence)
						return
					end
					complete(true, read_list(feed_body, channel, true), request_sequence)
				end)
				return
			end
			if not body then
				Logger.warn(LOG, "Background check returned %s.", detail)
				complete(false, nil, request_sequence)
				return
			end
			complete(true, read_list(body, channel), request_sequence)
		end)
		if (not ok_dispatch or sent ~= true) and not completed and active and request_generation == generation then
			completed = true
			Logger.error(LOG, "The update-check request was not dispatched: %s.", tostring(sent))
			complete(false, nil, request_sequence)
		end
	end

	--- One evaluation: re-reads the wall clock, re-arms, and dispatches a due
	--- check unless the driver is paused.
	evaluate = function()
		if not active then return false end
		local now = opts.now()
		if now < started_at then
			Logger.info(LOG, "The wall clock moved behind startup; restarting the update-check boot delay.")
			started_at = now
		end
		local interval = owner.interval()
		if interval == 0 then return true end
		local current_record = load_record()
		if not current_record then return arm(timing.reevaluate_sec) end
		local due_at, reason = Schedule.next_due({
			now = now, started_at = started_at, interval = interval,
			state = current_record, timing = timing,
		})
		if due_at > now then
			return arm(Schedule.delay_until(due_at, now, timing))
		end
		if not arm(timing.reevaluate_sec) then return false end
		local pause_ok, paused = pcall(opts.is_paused)
		if not pause_ok or type(paused) ~= "boolean" then
			Logger.warn(LOG, "Update check deferred: the driver pause state is unavailable.")
			return true
		end
		if paused then
			Logger.debug(LOG, "Update check due (%s) but the driver is paused; the record is left as it is.", reason)
			return true
		end
		if in_flight then
			Logger.info(LOG, "Update check due (%s) while the previous one is in flight.", reason)
			return true
		end
		local channel = opts.channel()
		Logger.info(LOG, "Background update check due (%s, channel %s).", reason, channel)
		dispatch(channel)
		return true
	end

	owner._evaluate = function() evaluate() end

	--- Runs one check the user asked for, now, whatever the schedule or the
	--- pause, and answers with the shared result (updater.check_result). The
	--- check is recorded like an automatic one; a release it offers becomes the
	--- one the About row names, and a later automatic check does not announce
	--- it again: the window already showed it.
	--- @param channel string Registry channel id to check.
	--- @param on_result function(result) Receives one result unless the owner stops or restarts.
	--- @return boolean dispatched
	function owner.check_now(channel, on_result)
		local request_generation = manual_generation
		local request_sequence
		local base = { channel = channel, current = current_version() }
		local answered = false
		local function answer(result)
			if answered or request_generation ~= manual_generation then return end
			answered = true
			local ok, err = pcall(on_result, result)
			if not ok then Logger.error(LOG, "The manual check's answer raised: %s.", tostring(err)) end
		end
		local function fail(reason, detail, evidence)
			if answered or request_generation ~= manual_generation then return end
			local recorded = nil
			if request_sequence >= published_sequence then
				published_sequence = request_sequence
				local previous = load_record()
				if previous then
					recorded = Schedule.record_check(previous, opts.now(), false)
					save_record(recorded)
				end
			end
			-- An exhausted rate limit (UPD-06) and a proxy, offline or certificate
			-- cause the launcher's worker proved natively (UPD-13) are named in
			-- the window; the API attempt's evidence stands when the feed fails too
			local result = CheckResult.failure(base, reason, detail, check_evidence(evidence))
			-- When a check last succeeded, and whether a week of failures may
			-- point at a firewall; an unreadable record was logged by its reader
			local record = recorded or load_record()
			if record then
				CheckResult.with_health(result, Schedule.check_health(record, opts.now(), owner.interval(), timing))
			end
			-- An offline Mac is no fault: INFO keeps the errors file for real ones
			if result.state == "offline" then
				Logger.info(LOG, "Manual update check on channel '%s': offline, GitHub unreachable (%s).",
					tostring(channel), tostring(detail))
			else
				Logger.warn(LOG, "Manual update check failed on channel '%s' (%s): %s.", tostring(channel),
					result.state, tostring(detail))
			end
			answer(result)
		end
		Logger.start(LOG, "Manual update check (channel %s)…", tostring(channel))
		if type(channel) ~= "string" or Updater.channels().channel(channel) == nil then
			Logger.error(LOG, "Manual update check refused: '%s' is not a registry channel.", tostring(channel))
			answer(CheckResult.failure(base, "unexpected", "not a registry channel"))
			return false
		end
		check_sequence = check_sequence + 1
		request_sequence = check_sequence
		--- Answers the window from one release list, the API's or the feed's.
		--- @param body string Release list JSON.
		--- @param from_feed boolean|nil The feed's list names no assets: no platform filter.
		local function answer_from(body, from_feed)
			local result = CheckResult.classify(body, {
				registry = Updater.channels(), channel = channel,
				current = base.current, installed = installed_channel(),
				carries = from_feed ~= true and carries or nil, system_refusal = refusal_of,
				on_skipped = function(names) log_skipped(names, channel) end,
			})
			if result.withheld then Logger.info(LOG, "%s", CheckResult.withheld_line(result.withheld)) end
			if request_sequence < published_sequence then
				answer(result)
				return
			end
			published_sequence = request_sequence
			local previous = load_record()
			if not previous then answer(result); return end
			local state = Schedule.record_check(previous, opts.now(), true)
			-- A channel switched while the request ran leaves the About row to the
			-- new channel, as dispatch() does: the window still gets its answer
			if channel ~= opts.channel() then
				Logger.info(LOG, "The manual check of '%s' leaves the About row to the new channel.", channel)
			elseif result.state == "available" then
				latest = { tag = result.latest, channel = channel }
				state.last_notified_tag = result.latest
			else
				latest = nil
			end
			save_record(state)
			Logger.success(LOG, "Manual update check answered: %s (channel %s, latest %s, %d other channel(s)).",
				result.state, channel, tostring(result.latest), #result.others)
			answer(result)
		end
		local api_completed = false
		local request_copy = list_cache
		local ok_dispatch, sent = pcall(opts.manual_http.get, config.releases_url, list_headers(request_copy), function(response)
			if api_completed or answered or request_generation ~= manual_generation then return end
			api_completed = true
			local body, reason, detail, evidence = read_response(response, request_copy, request_sequence >= published_sequence)
			if body then return answer_from(body) end
			if reason ~= "no_connection" then return fail(reason, detail, evidence) end
			Logger.info(LOG, "Manual update check on channel '%s': the GitHub API gave no list (%s); reading the Atom feed.",
				tostring(channel), detail)
			read_feed(opts.manual_http, detail, function(feed_body, feed_detail)
				if answered or request_generation ~= manual_generation then return end
				if not feed_body then return fail("no_connection", feed_detail, evidence) end
				answer_from(feed_body, true)
			end)
		end)
		if (not ok_dispatch or sent ~= true) and not api_completed then
			if not answered then fail("no_connection", ok_dispatch and "the request was refused" or tostring(sent)) end
			return false
		end
		return true
	end

	--- Cancels the armed timer.
	local function disarm()
		if timer_handle == nil then return true end
		if opts.timer.cancel(timer_handle) ~= true then
			Logger.error(LOG, "The update-check timer could not be released.")
			return false
		end
		timer_handle = nil
		return true
	end

	--- Starts the schedule from the persisted record.
	--- @return boolean started
	function owner.start()
		Logger.start(LOG, "Starting automatic update checks…")
		started_at = started_at or opts.now()
		load_record()
		if not disarm() then
			active = false
			Logger.error(LOG, "Automatic update checks could not start: a previous timer is still armed.")
			return false
		end
		generation = generation + 1
		manual_generation = manual_generation + 1
		in_flight = false
		active = true
		if not evaluate() then
			Logger.error(LOG, "Automatic update checks could not start: timer admission was refused.")
			return false
		end
		Logger.success(LOG, "Automatic update checks started (every %ds).", owner.interval())
		return true
	end

	--- Stops the schedule; a completion still in flight is discarded.
	--- @return boolean stopped
	function owner.stop()
		manual_generation = manual_generation + 1
		active = false
		generation = generation + 1
		in_flight = false
		return disarm()
	end

	--- Revokes pending results when the durable channel owner publishes a change.
	function owner.on_channel_changed()
		generation = generation + 1
		check_sequence = check_sequence + 1
		published_sequence = check_sequence
		in_flight = false
		latest = nil
		if active and disarm() then return evaluate() end
		return not active
	end

	--- Restarts the boot delay at a wake and re-evaluates at once.
	function owner.on_wake()
		if not active then return end
		started_at = opts.now()
		Logger.info(LOG, "Wake: the update-check schedule is re-evaluated.")
		if disarm() then evaluate() end
	end

	--- Persists a new interval through the preferences transaction, then
	--- re-evaluates the schedule.
	--- @param seconds number A preset's seconds.
	--- @return boolean committed
	function owner.set_interval(seconds)
		if Schedule.preset_for(seconds, timing) == nil then
			Logger.error(LOG, "Check interval change refused: %s s is not a preset.", tostring(seconds))
			return false
		end
		if opts.state[M.STATE_KEY] == seconds then return true end
		local previous = opts.state[M.STATE_KEY]
		opts.state[M.STATE_KEY] = seconds
		local ok, committed = pcall(opts.save)
		if not ok or committed ~= true then
			if opts.state[M.STATE_KEY] == seconds then opts.state[M.STATE_KEY] = previous end
			Logger.error(LOG, "Check interval %ds could not be saved (%s).", seconds,
				ok and "save refused" or tostring(committed))
			return false
		end
		Logger.info(LOG, "Check interval set to %ds.", seconds)
		if active and disarm() then evaluate() end
		return true
	end

	return owner
end

--- Announces a release the automatic check found. A click asks Sparkle for it,
--- and Sparkle shows its own install dialog: nothing installs without the user.
--- @param release table { tag, channel }
--- @return boolean notified
function M.announce(release)
	-- Plain substitution: a tag is outside data, and a "%" in it would be read as
	-- a capture reference in a gsub replacement.
	local body = i18n.get("updater.tray_new_version_body")
	local at = body:find("{1}", 1, true)
	if at then
		body = body:sub(1, at - 1) .. release.tag .. body:sub(at + 3)
	else
		body = body .. " " .. release.tag
	end
	local notified, err = notifications.notify(i18n.get("updater.tray_new_version_label"), body, "info",
		function() UpdateLauncher.request_check(release.channel) end)
	if notified ~= true then
		Logger.error(LOG, "The new-release notification was refused: %s.", tostring(err))
		return false
	end
	return true
end

--- Builds the owner of one menu session over the production ports, then starts
--- it with a wake watcher. owner.stop() also stops the watcher.
--- @param opts table { state, save, channel, is_paused, on_available } as for new().
--- @return table owner The started owner.
function M.start_session(opts)
	if pending_session_cleanup then
		local ok, stopped = pcall(pending_session_cleanup.stop)
		if not ok or stopped ~= true then error("the previous update session still needs cleanup", 0) end
		pending_session_cleanup = nil
	end
	local config = M.load_config()
	local contract = M.failure_contract()
	local function classify(receipt) return contract.classify(receipt, {}) end
	-- Both checks go through the launcher's worker, whose receipt names an
	-- offline Mac; each kind keeps its own transport
	local Worker = require("core.network.adapters.managed_http_worker")
	local owner = M.new({
		state = opts.state,
		save = opts.save,
		channel = opts.channel,
		is_paused = opts.is_paused,
		on_available = opts.on_available,
		on_checked = opts.on_checked,
		config = config,
		timer = require("core.events.timer_scheduler"),
		storage = require("core.fs.adapters.storage"),
		http = Worker.new({ timeout_sec = config.timeout_sec, classify = classify }),
		manual_http = Worker.new({ timeout_sec = config.timeout_sec, classify = classify }),
		failure_contract = contract,
		now = os.time,
	})
	local watcher = require("core.events.wake_watcher").new(owner.on_wake)
	local watcher_ok, watcher_started = pcall(watcher.start)
	if not watcher_ok or watcher_started ~= true then
		Logger.error(LOG, "The wake watcher did not start; a wake is caught at the next bounded re-evaluation.")
	end
	local stop_owner = owner.stop
	function owner.stop()
		local watcher_ok, watcher_stopped = pcall(watcher.stop)
		local owner_ok, owner_stopped = pcall(stop_owner)
		return watcher_ok and watcher_stopped == true and owner_ok and owner_stopped == true
	end
	local started_ok, started = pcall(owner.start)
	if not started_ok or started ~= true then
		if not owner.stop() then pending_session_cleanup = owner end
		error("the automatic update checks could not start", 0)
	end
	return owner
end

return M
