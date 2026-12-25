--- updater/ui/changelog/bridge.lua

--- ==============================================================================
--- BRIDGE HANDLER: Changelog / Release Notes Viewer
--- Handles JS->Lua messages from _shared/ui/changelog/.
--- Bridge name: "changelog_bridge"
---
--- The page never reaches the network on Linux: this handler fetches the
--- release list through the shared curl adapter (bounded, proxy variables
--- honoured by curl), trying the GitHub API first and the public Atom feed
--- second (_shared/updater/engine/release_sources.lua), then pushes the result or
--- a translated error key back through window.__hostBridgeResponse.
---
--- The page's subscription banner posts set_channel; the updater manager, the
--- one channel owner, persists it, and the answer (channel_changed) carries
--- the subscription that holds afterwards. A change made from the menu is
--- pushed to an open page the same way.
---
--- A release's « Install this version » button posts install_release: the
--- shared sequence (_shared/updater/engine/release_install.lua) backs the
--- configuration up (updater/engine/config_backup.lua), finds the release in
--- the list this bridge last fetched from the GitHub API, then downloads,
--- verifies and installs it through the updater manager's update path and
--- restarts the daemon on it. A feed-only list (API unavailable) installs only
--- the channel's newest release, under its conventional asset names, once its
--- detached signature verifies against the pinned key; with no key provisioned,
--- or for an older row, it is refused. Each phase is pushed as install_progress. The
--- restore banner posts restore_backup; the daemon restarts on the restored
--- configuration. An installed release whose daemon restart is refused waits
--- (restart_pending): the page and the About menu offer to restart on it.
--- ==============================================================================

local M = {}
M.bridge_name = "changelog_bridge"

local Logger = require("core.logger.engine.shim")
local LOG = "bridge.changelog"

-- Read canonical version from the single-source module (SSoT).
local Version = require("updater.engine.version")
local Installation = require("core.lifecycle.engine.installation")
local Shell = require("core.process.adapters.shell_runner")
local Json = require("core.text.engine.json")
local Base64 = require("core.lifecycle.engine.compat.base64")
local ReleaseSources = require("updater.engine.release_sources")
local RepositoryUrl = require("updater.engine.repository_url")
local Parser = require("updater.engine.release_parser")
local ReleaseInstall = require("updater.engine.release_install")
local VersionOrder = require("updater.engine.version_core")
local MinimumSystem = require("updater.engine.minimum_system")
local NetworkFailure = require("core.network.engine.failure")
local Paths = require("core.fs.engine.paths")
local FileSystem = require("core.fs.adapters.file_system")

-- The owner and the repository come from the shared updater defaults, their
-- single source (tools/test/test-repo-url-single-source.cjs). The loader is
-- defined with the native fetch below.
local load_sources
local APP_NAME = "changelog"
local HTTP_OWNER = "changelog"
-- Feeds carry the rendered notes of ten releases (about 0.5 MB today).
local MAX_CHANGELOG_BYTES = require("core.timing.engine.timings").count("limits", "changelog_source_bytes")
local SystemCommands = require("core.process.engine.system_commands")

local _fetch_generation = 0
local _sources = nil
-- The release list the last fetch published: { kind = "json"|"feed", body }.
-- An install finds its release here, so the page and the host act on one list.
local _last_list = nil
-- The one install session of this window (created on the first request).
local _install_session = nil
-- The tray menu's redraw, told when a release starts or stops waiting for its restart.
local _pending_observer = nil
local _daemon_state = nil
local _page_epoch, _page_document = nil, nil
-- The canonical managed-network contract: the install session and the release
-- fetch classify their native failure receipts with it.
local failure_contract = NetworkFailure.canonical_loader(function(rel) return Paths.shared(rel) end,
	function(path) return FileSystem.read(path) end)

--- Returns whether a URL belongs to the repository's HTTPS surface: the root
--- itself, or a path, query or fragment below it, never a longer name.
--- @param value any
--- @return boolean
local function is_allowed_repository_url(value)
	local sources, err = load_sources()
	if not sources then
		Logger.error(LOG, "Repository unknown, no URL is allowed: %s.", tostring(err))
		return false
	end
	return RepositoryUrl.is_repository_url(value, sources.owner, sources.repo)
end

--- Converts the updater's cached record to the page's release schema.
--- @param cached table
--- @param releases_url string The repository's releases page.
--- @return table
local function page_release(cached, releases_url)
	local tag = type(cached.tag) == "string" and cached.tag or ""
	local release_url = releases_url
	if tag:match("^[A-Za-z0-9._+-]+$") then release_url = release_url .. "/tag/" .. tag end
	return {
		tag_name = tag,
		body = type(cached.notes) == "string" and cached.notes or "",
		html_url = release_url,
		published_at = type(cached.published_at) == "string" and cached.published_at or "",
		prerelease = cached.prerelease == true,
	}
end

--- Returns the updater manager, the owner of the subscribed channel and of the
--- shared channel registry, or nil with the reason logged.
--- @return table|nil
local function updater()
	local ok, manager = pcall(require, "updater.engine.manager")
	if not ok or type(manager) ~= "table" then
		Logger.error(LOG, "The updater is unavailable: %s.", tostring(manager))
		return nil
	end
	return manager
end

--- Returns a channel id of the shared registry, or nil for anything else.
--- @param channel any
--- @return string|nil
local function registry_channel(channel)
	local manager = updater()
	if not manager or type(channel) ~= "string" then return nil end
	return manager.CHANNELS.channel(channel) and channel or nil
end

--- Builds the initial changelog data payload.
--- @param state table Daemon state.
--- @param channel string Registry channel the page shows.
--- @return table
local function _build_initial_payload(state, channel)
	state = type(state) == "table" and state or {}
	local releases = {}
	local sources, sources_err = load_sources()
	if not sources then
		Logger.error(LOG, "Release sources unavailable, no cached release is shown: %s.", tostring(sources_err))
	end

	-- The updater's cached release belongs to the channel it checked, which is
	-- the subscribed one: it is a valid first entry only on that channel's view.
	local manager = updater()
	local subscribed = nil
	if sources and manager then
		local ok_subscribed, id = pcall(manager.get_channel)
		subscribed = ok_subscribed and registry_channel(id) or nil
		local ok_cached, cached = pcall(function()
			return type(manager.get_cached_release) == "function" and manager.get_cached_release() or nil
		end)
		local ok_channel, cached_channel = pcall(function()
			return type(manager.get_channel) == "function" and manager.get_channel() or nil
		end)
		if ok_cached and cached and ok_channel and cached_channel == channel then
			releases[#releases + 1] = page_release(cached, sources.page_url)
		end
	end

	return {
		action = "releases",
		releases = releases,
		channel = channel,
		-- The channel the user receives updates from, for the page's banner.
		subscribed_channel = subscribed,
		cache_miss = #releases == 0,
		repo_url = sources and sources.page_url or nil,
		version = state._version or Version.VERSION,
		-- What this build can install and restore, for the install buttons.
		install = M._install_context(),
	}
end





-- =========================================
-- =========================================
-- ======= 1/ Native Release Fetch =========
-- =========================================
-- =========================================

--- Loads and validates the release sources once from the shared defaults.
--- @return table|nil sources
--- @return string|nil error
load_sources = function()
	if _sources then return _sources, nil end
	local ok_paths, Paths = pcall(require, "core.fs.engine.paths")
	local path = ok_paths and Paths.shared("updater/data/defaults.json") or nil
	if not path then return nil, "shared updater defaults path is unavailable" end
	local raw, status = require("core.text.engine.toml_codec.writer").read_classified(path)
	if status ~= "ok" then return nil, "shared updater defaults are unreadable" end
	local ok_json, decoded = pcall(Json.decode, raw)
	if not ok_json then return nil, "shared updater defaults are not valid JSON" end
	local sources, err = ReleaseSources.resolve(decoded)
	if not sources then return nil, err end
	_sources = sources
	return sources, nil
end

--- Default transport: the shared asynchronous curl adapter. curl itself honours
--- https_proxy/all_proxy/no_proxy from the daemon environment.
--- @param url string
--- @param headers table
--- @param timeout_ms number
--- @param callback function Receives status, body, err and the failed
---   transfer's native receipt (release_sources classifies it).
local function default_http_get(url, headers, timeout_ms, callback)
	local HttpClient = require("core.network.adapters.http_client")
	local completed = false
	local function finish(status, body, err, receipt)
		if completed then return end
		completed = true
		callback(status, body, err, receipt)
	end
	local started = HttpClient.get(url, headers, {
		owner = HTTP_OWNER,
		timeout_ms = timeout_ms,
		max_body_bytes = MAX_CHANGELOG_BYTES,
		follow_redirects = true,
		https_only = true,
		-- An offline PC is no error: the page shows its network notice, and no
		-- ERROR line may raise the error dialog for it
		failure_log_level = "info",
	}, function(result)
		result = type(result) == "table" and result or {}
		if result.ok == true then return finish(result.status, result.body) end
		finish(result.status, result.body, result.error,
			type(result.failure_receipt) == "table" and result.failure_receipt or nil)
	end)
	if started == false then finish(nil, nil, "HTTP request refused") end
end

--- Default page channel: the host->page response hook of the shared UI.
--- @param payload table
--- @return boolean pushed
local function default_push(payload, document_owner)
	local ok_manager, Manager = pcall(require, "core.ui.ui.webview_manager")
	if not ok_manager or type(Manager.eval_js) ~= "function" then
		Logger.error(LOG, "Cannot push releases: webview_manager.eval_js is unavailable.")
		return false
	end
	local encoded = Base64.encode(Json.encode(payload))
	local script = string.format("if(window.__hostBridgeResponse)window.__hostBridgeResponse('%s',true,'%s')", M.bridge_name, encoded)
	if document_owner ~= nil then
		return type(Manager.eval_owned_js) == "function" and Manager.eval_owned_js(APP_NAME, document_owner, script) == true
	end
	return Manager.eval_js(APP_NAME, script) == true
end

-- Injectable seams for tests; production uses the curl adapter and WebKit.
M._http_get = default_http_get
M._push = default_push

--- Starts one native fetch; a newer request supersedes every older result.
--- The page filters the list for the channel it shows; the host fetches the
--- same list for every channel and only checks the id.
--- @param channel string Registry channel id.
--- @return number generation
function M.start_fetch(channel)
	local loaded, host = pcall(require, "core.ui.ui.webview_manager")
	local document, epoch = _page_document, _page_epoch
	_fetch_generation = _fetch_generation + 1
	local generation = _fetch_generation
	local function fetch_current()
		if not loaded or not host or document == nil or epoch == nil
			or type(host.document_owner_current) ~= "function"
			or type(host.document_owner_retained) ~= "function" then return false end
		local function identity()
			return generation == _fetch_generation and document == _page_document and epoch == _page_epoch
				and package.loaded["core.ui.ui.webview_manager"] == host
		end
		if not identity() then return false end
		local ok, current = pcall(host.document_owner_current, document)
		return ok and current == true and identity() and host.document_owner_retained(document) == true and identity()
	end
	local function push(payload)
		if not fetch_current() then return false end
		return M._push(payload, document)
	end
	if not fetch_current() then return generation end
	_last_list = nil
	if not registry_channel(channel) then
		Logger.error(LOG, "Refused a release fetch for a channel outside the registry.")
		push({ action = "releases_error", error_key = "changelog_window.error_network" })
		return generation
	end
	local sources, err = load_sources()
	if not fetch_current() then return generation end
	if not sources then
		Logger.error(LOG, "Release sources unavailable: %s.", tostring(err))
		push({ action = "releases_error", channel = channel, error_key = "changelog_window.error_network" })
		return generation
	end
	Logger.start(LOG, "Fetching releases (channel=%s)…", channel)
	if not fetch_current() then return generation end
	local transport = M._http_get
	local function owned_get(url, headers, timeout_ms, callback)
		if not fetch_current() then return false end
		return transport(url, headers, timeout_ms, function(...)
			-- Shared source policy may log and admit a feed fallback before its
			-- final publication. Refuse stale completions before that policy runs.
			if not fetch_current() then return end
			callback(...)
		end)
	end
	ReleaseSources.fetch(sources, owned_get, Logger, LOG, function(result)
		if not fetch_current() then
			Logger.debug(LOG, "Discarded a superseded release fetch (generation %d).", generation)
			return
		end
		if result.error then
			Logger.done(LOG, "Release fetch ended %s (channel=%s).", result.offline and "offline" or "with an error",
				channel)
			if not fetch_current() then return end
			_last_list = nil
			push({ action = "releases_error", channel = channel, error_key = result.error_key })
			return
		end
		Logger.success(LOG, "Releases fetched from %s (channel=%s).", result.source, channel)
		if not fetch_current() then return end
		_last_list = { kind = result.kind, body = result.body }
		local payload = { action = "releases", channel = channel }
		if result.kind == "feed" then payload.feed = result.body else payload.json = result.body end
		push(payload)
	end, function(receipt) return failure_contract().classify(receipt, {}) end)
	return generation
end

--- Subscribes to the channel the page asked for through the updater manager,
--- the one channel owner, and has the tray menu rebuilt so its tick follows.
--- @param channel any Channel id posted by the page.
--- @param state table|nil Daemon state (on_config_changed rebuilds the menu).
--- @return table answer { action = "channel_changed", channel, ok }
function M.subscribe(channel, state)
	local manager = updater()
	local id = registry_channel(channel)
	local committed = false
	if manager and not id then
		Logger.error(LOG, "Refused a subscription to a channel outside the registry.")
	elseif manager then
		local ok, result = pcall(manager.set_channel, id)
		if not ok then Logger.error(LOG, "The updater raised while changing the channel: %s.", tostring(result)) end
		committed = ok and result == true
		if committed and type(state) == "table" and type(state.on_config_changed) == "function" then
			local notified, err = pcall(state.on_config_changed)
			if not notified then Logger.error(LOG, "The menu could not follow the new channel: %s.", tostring(err)) end
		end
	end
	local held = nil
	if manager then
		local ok_held, current = pcall(manager.get_channel)
		held = ok_held and registry_channel(current) or nil
	end
	Logger.info(LOG, "Subscription to '%s' %s (subscribed=%s).", tostring(channel),
		committed and "committed" or "refused", tostring(held))
	return { action = "channel_changed", channel = held, ok = committed }
end

--- Tells an open Versions page which channel the user now receives updates
--- from; the menu calls it after its channel rows change the subscription.
--- @param channel string Registry channel id.
--- @return boolean pushed Whether a live page received it.
function M.push_subscribed_channel(channel)
	if not registry_channel(channel) then
		Logger.error(LOG, "Refused to push a subscription outside the registry.")
		return false
	end
	return M._push({ action = "channel_changed", channel = channel, ok = true }) == true
end

-- =========================================
-- =========================================
-- ======= 2/ Release Install ==============
-- =========================================
-- =========================================

-- Test seam: the configuration backup module (updater/engine/config_backup.lua).
M._config_backup = nil

--- The configuration backup owner, built for the folder in force now.
--- @return table|nil owner
local function backup_owner()
	local module = M._config_backup or require("updater.engine.config_backup")
	return module.owner()
end

--- Why this build cannot install a release, or nil when it can.
--- @param manager table|nil
--- @return string|nil key Locale key the page shows.
local function install_blocked(manager)
	if Installation.is_source_run() then return "changelog_window.install_blocked_source" end
	if manager and type(manager.installation_kind) == "function" then
		return require("updater.engine.install_origin").update_blocked_key(manager.installation_kind(),
			type(manager.installation_refusal) == "function" and manager.installation_refusal() or nil)
	end
	return nil
end

--- The newest restorable pre-install backup as the page describes it, or nil.
--- @return table|nil
local function restorable_backup()
	return ReleaseInstall.restorable_backup(backup_owner())
end

--- What this build can install, for the page's buttons and restore banner.
--- @return table context { installed, blocked_key, backup, pending, system }
function M._install_context()
	local manager = updater()
	local blocked = install_blocked(manager)
	return {
		installed = Version.VERSION,
		blocked_key = blocked or "",
		backup = restorable_backup(),
		-- An installed release whose daemon restart was refused, for a window opened later.
		pending = _install_session and _install_session.pending() or nil,
		system = { name = MinimumSystem.WEBKITGTK, version = manager and manager.webkit_version() or "" },
	}
end

--- Finds the release of a feed-only list that may install: the newest release
--- of the channel on screen, when the shared offer rule offers it, as macOS
--- hands that one release to Sparkle (macos/updater/engine/feed_handoff.lua).
--- @param manager table|nil The updater manager.
--- @param tag string Posted tag.
--- @param channel string|nil Channel on screen, posted by the page.
--- @return string|nil chunk The feed row's release object JSON.
--- @return string|nil reason Locale key when it may not install.
local function find_feed_release(manager, tag, channel)
	-- The Atom feed carries no asset list and no checksum: only a detached
	-- signature of the pinned key authenticates a release read from it, so
	-- without a provisioned key every feed row keeps the no-details refusal.
	if not manager or type(manager.feed_install_available) ~= "function"
		or manager.feed_install_available() ~= true then
		return nil, ReleaseInstall.REASON.no_details
	end
	local registry = manager.CHANNELS
	if type(channel) ~= "string" or not registry.channel_for_tag(tag) then
		return nil, ReleaseInstall.REASON.unknown_release
	end
	local repo = manager.repo_info()
	local list = ReleaseSources.feed_release_list(_last_list.body, repo.owner, repo.repo)
	if not list then return nil, ReleaseInstall.REASON.unknown_release end
	local chunks, tags = Parser.split_releases_array(list), {}
	for index, chunk in ipairs(chunks) do tags[index] = Parser.parse_tag(chunk) end
	local wanted = VersionOrder.normalize_tag(tag)
	local best = registry.pick_latest_with(tags, channel, function(index)
		return manager.system_refusal(chunks[index]) == nil
	end)
	local newest = best and tags[best] or nil
	if not newest or VersionOrder.normalize_tag(newest) ~= wanted
		or not registry.should_offer(newest, manager.current_version(), channel, manager.installed_channel()) then
		for _, listed in ipairs(tags) do
			if VersionOrder.normalize_tag(listed) == wanted then
				return nil, ReleaseInstall.REASON.feed_not_newest
			end
		end
		return nil, ReleaseInstall.REASON.unknown_release
	end
	Logger.info(LOG, "Release %s is the newest of channel %s in the public feed: it installs only once "
		.. "its detached signature verifies.", newest, channel)
	return chunks[best], nil
end

--- Finds a release in the list the page shows.
--- @param tag string
--- @param channel string|nil Channel on screen, posted by the page.
--- @return string|nil chunk Raw release object JSON.
--- @return string|nil reason Locale key when it is not there.
local function find_release(tag, channel)
	local manager = updater()
	if not _last_list then return nil, ReleaseInstall.REASON.unknown_release end
	if _last_list.kind ~= "json" then return find_feed_release(manager, tag, channel) end
	if not manager or not manager.CHANNELS.channel_for_tag(tag) then
		return nil, ReleaseInstall.REASON.unknown_release
	end
	local wanted = VersionOrder.normalize_tag(tag)
	for _, chunk in ipairs(Parser.split_releases_array(_last_list.body)) do
		if VersionOrder.normalize_tag(Parser.parse_tag(chunk)) == wanted then
			if manager.system_refusal(chunk) then return nil, ReleaseInstall.REASON.system end
			return chunk, nil
		end
	end
	return nil, ReleaseInstall.REASON.unknown_release
end

--- The install session of this window, over the updater manager's update path.
--- @return table session
local function trusted_page_epoch(context)
	if type(context) ~= "table" or context.app_name ~= APP_NAME or type(context.epoch) ~= "number" then return nil end
	local ok, host = pcall(require, "core.ui.ui.webview_manager")
	if not ok or type(host.current_epoch) ~= "function" or type(host.is_visible) ~= "function" then return nil end
	if context.document_owner == nil or type(host.document_owner_current) ~= "function"
		or host.document_owner_current(context.document_owner) ~= true then return nil end
	return host.current_epoch(APP_NAME) == context.epoch and host.is_visible(APP_NAME) == true and context.epoch or nil
end

--- Captures actual admitted document and pause owners, privately.
local function failure_owner()
	local ok, host = pcall(require, "core.ui.ui.webview_manager")
	local state, epoch, document = _daemon_state, _page_epoch, _page_document
	if not ok or type(state) ~= "table" then return nil end
	return { list = _last_list, generation = _fetch_generation, state = state, epoch = epoch,
		host = host, document = document, pause = state.is_paused }
end

local function failure_current(owner)
	if type(owner) ~= "table" or type(owner.state) ~= "table" or type(owner.pause) ~= "function"
		or owner.document == nil or not owner.host or owner.epoch == nil then return false end
	local host = owner.host
	for _, name in ipairs({ "get_daemon_state", "document_owner_current", "document_owner_retained", "current_epoch", "is_visible" }) do
		if type(host[name]) ~= "function" then return false end
	end
	local function identity()
		local state, epoch = host.get_daemon_state(), host.current_epoch(APP_NAME)
		local visible = host.is_visible(APP_NAME)
		return state == owner.state and epoch == owner.epoch and visible == true
			and package.loaded["core.ui.ui.webview_manager"] == host and owner.document == _page_document
			and owner.list ~= nil and owner.list == _last_list and owner.generation == _fetch_generation
			and owner.state == _daemon_state and owner.state.is_paused == owner.pause
	end
	if not identity() then return false end
	local ok, paused = pcall(owner.pause)
	if not ok or paused ~= false or not identity() or host.document_owner_current(owner.document) ~= true
		or not identity() then return false end
	ok, paused = pcall(owner.pause)
	return ok and paused == false and identity() and host.document_owner_retained(owner.document) == true and identity()
end

local function install_session()
	if _install_session then return _install_session end
	local accepted_owners = {} -- Private native transaction lineage, not page consent.
	local function accepted_current(owner, release)
		local accepted = accepted_owners[owner]
		if not accepted or not rawequal(accepted.release, release) then return false end
		local manager = updater()
		return rawequal(manager, accepted.manager) and accepted_owners[owner] == accepted
			and rawget(manager, accepted.resolver) == accepted.resolve
			and rawequal(_daemon_state, accepted.state) and rawget(accepted.state, "restart_after_update") == accepted.restart
	end
	local function selected_current(accepted, record, owner, release)
		local function identity()
			if not accepted or type(accepted.selected) ~= "table" or type(record) ~= "table" then return false end
			for _, key in ipairs({ "tag", "download_url", "checksum_url" }) do
				if rawget(record, key) ~= accepted.selected[key] then return false end
			end
			return accepted_owners[owner] == accepted
		end
		return identity() and accepted_current(owner, release) and identity()
	end
	_install_session = ReleaseInstall.new({
		logger = Logger,
		log = LOG,
		failure_contract = failure_contract,
		acceptance_owner = failure_owner,
		acceptance_current = failure_current,
		accept_execution = function(owner, release)
			if not failure_current(owner) or accepted_owners[owner] ~= nil then return false end
			local tag = Parser.parse_tag(release)
			local manager, state = updater(), owner.state
			local restart = rawget(state, "restart_after_update")
			-- A release of a feed-only list names no assets: its record is the
			-- conventional one whose signature the transfer requires.
			local feed = type(owner.list) == "table" and owner.list.kind == "feed"
			local resolver = feed and "feed_release_record" or "release_record"
			local resolve = manager and rawget(manager, resolver)
			if tag == "" or type(resolve) ~= "function" or type(restart) ~= "function" then return false end
			-- Capture execution lineage now; resolve its asset only after the
			-- shared caller has completed the required configuration backup.
			if updater() ~= manager or rawget(manager, resolver) ~= resolve or not failure_current(owner) then return false end
			accepted_owners[owner] = { release = release, tag = tag, resolve = resolve, resolver = resolver,
				feed = feed, manager = manager, state = state, restart = restart }
			if not accepted_current(owner, release) or not failure_current(owner) then
				accepted_owners[owner] = nil
				return false
			end
			return true
		end,
		failure_owner = failure_owner,
		failure_current = failure_current,
		blocked = function() return install_blocked(updater()) end,
		find_release = function(tag, channel) return find_release(tag, channel) end,
		backup = function(chunk)
			local owner, err = backup_owner()
			if not owner then return nil, err end
			return owner.create("pre_install", { tag = Parser.parse_tag(chunk), from_version = Version.VERSION })
		end,
		resolve_asset = function(chunk, retained_owner)
			local accepted = accepted_owners[retained_owner]
			if not accepted or accepted.asset_resolved or not accepted_current(retained_owner, chunk) then return nil end
			accepted.asset_resolved = true -- Reserve the single post-backup resolver call.
			local resolved, record = pcall(accepted.resolve, accepted.feed and accepted.tag or chunk)
			if not resolved or not accepted_current(retained_owner, chunk) or type(record) ~= "table"
				or rawget(record, "tag") ~= accepted.tag or type(rawget(record, "download_url")) ~= "string"
				or type(rawget(record, "checksum_url")) ~= "string"
				or (accepted.feed and rawget(record, "signature_required") ~= true) then return nil end
			local selected = {}
			-- The signature fields travel too: without them the transfer neither
			-- fetches the detached signature nor requires it for a feed release.
			for _, key in ipairs({ "tag", "download_url", "checksum_url", "signature_url", "signature_required",
				"notes", "published_at", "prerelease", "size" }) do
				selected[key] = rawget(record, key)
			end
			if not accepted_current(retained_owner, chunk) then return nil end
			accepted.selected = selected
			local copy = {}
			for key, value in next, selected do copy[key] = value end
			return copy
		end,
		download = function(record, release, done, retained_owner, progress)
			local accepted = accepted_owners[retained_owner]
			if not selected_current(accepted, record, retained_owner, release) then return false end
			local manager = accepted.manager
			local download = rawget(manager, "download_release")
			if type(download) ~= "function" or not selected_current(accepted, record, retained_owner, release) then return false end
			-- A feed release that fails verification failed its signature, the only
			-- authentication it has: the page says so instead of a bare integrity error.
			local feed = accepted.feed == true
			-- The archive bytes reach the page at most one frame per
			-- ui.download_progress_frame_ms, against the size GitHub declares.
			local Monotonic = require("core.logger.engine.monotonic")
			local frame_ms = require("core.timing.engine.timings").ms("ui", "download_progress_frame_ms")
			local size = tonumber(record.size)
			local last_frame = nil
			local function received(bytes)
				if type(progress) ~= "function" or type(bytes) ~= "number" then return end
				local now = Monotonic.now_ms()
				if last_frame ~= nil and now - last_frame < frame_ms then return end
				last_frame = now
				progress(bytes, size and size > 0 and size or nil)
			end
			return download(record, function(path, err, stage, failure_receipt)
				done(path, ReleaseInstall.download_reason(stage, feed), err, failure_receipt)
			end, function()
				return rawget(manager, "download_release") == download
					and selected_current(accepted, record, retained_owner, release)
			end, received) == true
		end,
		install = function(path, _, record)
			local manager = updater()
			if manager and manager.install_release_archive(path, record.tag) == true then return true end
			return false, ReleaseInstall.REASON.install, "the installer refused the archive"
		end,
		install_async = function(path, release, record, done, retained_owner)
			local accepted = accepted_owners[retained_owner]
			local function current() return selected_current(accepted, record, retained_owner, release) end
			if not current() then return false end
			local manager = accepted.manager
			local install = rawget(manager, "install_release_archive_async")
			if type(install) ~= "function" or not current() then return false end
			-- Original accepted script intent survives later page/pause retirement.
			return install(path, accepted.tag, function(installed, detail, receipt)
				done(installed == true, ReleaseInstall.REASON.install, detail, receipt)
			end, function()
				return rawget(manager, "install_release_archive_async") == install
					and current()
			end) == true
		end,
		restart = function(chunk, retained_owner)
			local accepted = accepted_owners[retained_owner]
			local restart
			if retained_owner ~= nil then
				if not accepted or not accepted_current(retained_owner, chunk) then return false end
				restart = accepted.restart
			else restart = type(_daemon_state) == "table" and _daemon_state.restart_after_update or nil end
			if type(restart) ~= "function" then
				Logger.error(LOG, "No daemon restart hook: the installed release starts at the next launch.")
				return false
			end
			return restart(accepted and accepted.tag or Parser.parse_tag(chunk)) == true
		end,
		pending_changed = function()
			if _pending_observer then _pending_observer() end
		end,
		report = function(message, retained_owner)
			local payload = { action = "install_progress" }
			for key, value in pairs(message) do payload[key] = value end
			-- Keep the original operation's document private. Missing/stale leases
			-- cannot select a successor document through the default push channel.
			if retained_owner ~= nil then
				if type(retained_owner) ~= "table" or retained_owner.document == nil then return false end
				return M._push(payload, retained_owner.document)
			end
			return M._push(payload)
		end,
	})
	return _install_session
end

--- Restores a pre-install backup and restarts the daemon on it.
--- @param id any Backup id posted by the page.
--- @return table answer restore_progress
local function restore(id)
	local owner = backup_owner()
	if not owner then
		return { action = "restore_progress", phase = "failed", reason_key = "changelog_window.restore_error_backup" }
	end
	M._push({ action = "restore_progress", phase = "restoring" })
	local restored, reason, pre = owner.restore(id)
	if not restored then
		local key = reason == "missing" and "changelog_window.restore_error_missing"
			or reason == "backup" and "changelog_window.restore_error_backup"
			or "changelog_window.restore_error_unexpected"
		return { action = "restore_progress", phase = "failed", reason_key = key,
			backup_path = pre and pre.path or nil }
	end
	local backup_path = pre and pre.path or nil
	local restart = type(_daemon_state) == "table" and _daemon_state.restart or nil
	local called, accepted = false, nil
	if type(restart) == "function" then called, accepted = pcall(restart, "configuration restored") end
	if not called or accepted ~= true then
		-- The disk stays restored, but the old daemon keeps running: only an
		-- accepted restart may promise one. Same failure report as Windows/macOS.
		Logger.error(LOG, "The configuration is restored but the daemon could not restart on it: %s.",
			tostring(accepted))
		return { action = "restore_progress", phase = "failed", backup_path = backup_path,
			reason_key = "changelog_window.restore_error_unexpected" }
	end
	return { action = "restore_progress", phase = "restored", backup_path = backup_path }
end

--- The installed release that waits for a daemon restart that was refused.
--- @return table|nil { tag, backup_path }
function M.pending_install()
	return _install_session and _install_session.pending() or nil
end

--- Asks again for the restart that completes the held release (the tray row).
--- @return boolean accepted
function M.complete_pending_install()
	return _install_session ~= nil and _install_session.complete_restart() == true
end

--- Names the tray menu's redraw, so its completing row appears and goes away
--- with the held release. A later menu build replaces the previous redraw.
--- @param observer function
function M.set_pending_install_observer(observer)
	assert(type(observer) == "function", "the held-install observer must be a function")
	_pending_observer = observer
end

--- Clears cached state; used by tests.
function M._reset()
	_fetch_generation = 0
	_sources = nil
	_last_list = nil
	_install_session = nil
	_pending_observer = nil
	_daemon_state = nil
	_page_epoch, _page_document = nil, nil
	M._config_backup = nil
	M._http_get = default_http_get
	M._push = default_push
end





-- =========================================
-- =========================================
-- ======= 3/ Message Handler ==============
-- =========================================
-- =========================================

--- Handles an incoming JS message.
--- @param payload any  String or table from host_bridge.js.
--- @param state  table Daemon state.
--- @return any|nil  Response to send back to JS.
function M.on_message(payload, state, context)
	local page_epoch = trusted_page_epoch(context)
	if page_epoch == nil then return nil end
	if page_epoch ~= nil then _page_epoch, _page_document = page_epoch, context.document_owner end
	if type(state) == "table" then _daemon_state = state end
	if type(payload) == "string" then
		if payload == "ready" or payload == "refresh" then
			-- The window opens on the subscribed channel, as on the other drivers:
			-- this used to fetch "main" whatever the user followed.
			local manager = updater()
			local channel = manager and manager.get_channel() or nil
			if not registry_channel(channel) then
				M._push({ action = "releases_error", error_key = "changelog_window.error_network" })
				return nil
			end
			Logger.info(LOG, "Changelog UI %s (channel=%s).", payload, channel)
			M.start_fetch(channel)
			return _build_initial_payload(state, channel)
		end
		if payload == "close" then
			if _install_session then _install_session.retire() end
			Logger.info(LOG, "Changelog close requested.")
			return nil
		end
		return nil
	end

	if type(payload) ~= "table" then return nil end

	local action = payload.action

	if action == "fetch" then
		if not registry_channel(payload.channel) then
			Logger.error(LOG, "Refused a release fetch for a channel outside the registry.")
			return { action = "releases_error", error_key = "changelog_window.error_network" }
		end
		M.start_fetch(payload.channel)
		return _build_initial_payload(state, payload.channel)
	end

	if action == "set_channel" then
		return M.subscribe(payload.channel, state)
	end

	-- Only this click installs a chosen release: nothing else calls the session.
	if action == "install_release" then
		if _last_list == nil then
			local reason = _install_session and _install_session.busy() and ReleaseInstall.REASON.busy
				or ReleaseInstall.REASON.unknown_release
			return { action = "install_progress", tag = payload.tag, phase = "failed",
				reason_key = reason }
		end
		install_session().install(payload.tag, payload.channel)
		return nil
	end

	-- « Restart now » of an installed release whose daemon restart was refused.
	if action == "complete_install_restart" then
		if _install_session then _install_session.complete_restart() end
		return nil
	end

	if action == "install_failure_action" then
		if page_epoch ~= nil and _install_session then
			_install_session.failure_action(payload.operation, payload.epoch, payload.id)
		end
		return nil
	end

	if action == "restore_backup" then
		if install_session().busy() then
			return { action = "restore_progress", phase = "failed",
				reason_key = "changelog_window.restore_error_unexpected" }
		end
		return restore(payload.id)
	end

	if action == "open_url" then
		if not is_allowed_repository_url(payload.url) then
			Logger.error(LOG, "Changelog rejected a non-repository URL.")
			return { action = "open_url", opened = false, error = "Release URL refused." }
		end
		if not Shell.has_command("xdg-open") then
			Logger.error(LOG, "xdg-open is unavailable — the release URL cannot be opened.")
			return { action = "open_url", opened = false, error = "xdg-open is unavailable." }
		end
		local opened = Shell.run(SystemCommands.path("xdg-open") .. " " .. Shell.quote(payload.url) .. " >/dev/null 2>&1 &")
		if opened then
			Logger.info(LOG, "Opened changelog release URL.")
			return { action = "open_url", opened = opened }
		end
		Logger.error(LOG, "The changelog release URL could not be opened.")
		return { action = "open_url", opened = opened, error = "Release URL could not be opened." }
	end

	Logger.debug(LOG, "Unknown action: %s", tostring(action))
	return nil
end

return M
