--- _shared/updater/engine/check_result.lua

--- ==============================================================================
--- MODULE: Manual Update Check Result (Shared Lua)
--- DESCRIPTION:
--- Turns one release list into the answer the update-check window shows for a
--- manual check on macOS and Linux: the checked channel has a release to offer,
--- is up to date, or has no release yet; plus every other channel whose latest
--- release was published after the installed build. A failed check becomes the
--- same table with a localized reason.
---
--- FEATURES & RATIONALE:
--- 1. One classification for both Lua drivers: the offer rule, the channel's
---    latest release and the other-channel notices all come from the shared
---    registry interpreter (updater.channels), whose vectors every port replays.
--- 2. PURE Lua (LuaJIT and 5.4): no driver imports, no io, no OS calls. The
---    driver passes the list body, its registry and its versions.
--- 3. The result carries ids, versions and locale keys only; the page composes
---    the sentences in the menu language.
--- 4. A check that reached no list names its cause when the evidence proves
---    one (UPD-06): an exhausted GitHub rate limit, or a network cause the
---    shared managed-network contract classified from a native receipt (proxy,
---    offline, certificate, a blocked host). The Windows host applies the same
---    rule (updater/ui/update_check.ahk UpdateCheck_FailureKey), both replaying
---    _shared/tests/corpus/updater/check_session_vectors.json failure_reasons.
--- 5. A failed check is one of three answers, never all the same error: the
---    network is missing (state "offline": a calm notice, no Report, no log
---    line in the window), the service is late or refusing (state
---    "unavailable": HTTP 5xx, an exhausted rate limit or a timeout after the
---    connection; try later), or the app failed (state "error": the existing
---    path with Report and the log). The network side reuses the kind of the
---    cause in core/network/data/managed_network.json, so every OS and every
---    network feature reads the same table.
--- 6. A release this system cannot run is never offered: the check answers with
---    the newest one it can run, and names the one it withheld and what that
---    needs (result.withheld), so the user knows why nothing newer comes.
--- ==============================================================================

local Parser = require("updater.engine.release_parser")

local M = {}

-- The phases a result may carry, as the page (_shared/ui/update_check) knows them
M.STATES = { up_to_date = true, available = true, no_release = true, error = true, offline = true, unavailable = true }

-- The phases of a failed check: only "error" offers Report and today's log
M.FAILURE_STATES = { error = true, offline = true, unavailable = true }

-- The reasons a failed check may give, as locale keys the page translates
M.REASONS = {
	no_connection = "updater.no_connection",
	parse_failed  = "updater.parse_failed",
	unexpected    = "update_check.error_unexpected",
	no_asset      = "update_check.error_no_asset",
	rate_limited  = "update_check.error_rate_limited",
}

-- The calm sentences of a missing network and of an unavailable service
M.NOTICES = {
	offline     = "update_check.offline",
	unavailable = "update_check.unavailable",
}

-- The offline causes the generic « no Internet connection » notice covers; an
-- offline cause outside it (a proxy, a blocked host) keeps its own sentence,
-- which names what the user can check
local GENERIC_OFFLINE_CAUSES = { offline = true, unreachable = true }

-- The presentation kinds of managed_network.json, each with its page phase
local KIND_STATES = { offline = "offline", unavailable = "unavailable", error = "error" }

-- The reason keys a failed answer may carry besides a classified network cause
local REASON_KEYS = {}
for _, key in pairs(M.REASONS) do REASON_KEYS[key] = true end
for _, key in pairs(M.NOTICES) do REASON_KEYS[key] = true end

--- Whether a key is a network cause's message of the managed-network contract.
--- @param key any
--- @return boolean
local function network_message_key(key)
	return type(key) == "string" and key:match("^network%.failure%.[a-z][a-z_]*$") ~= nil
end

--- Whether a failed answer's reason key is one the page may show: a reason of
--- M.REASONS or a network cause's message.
--- @param key any
--- @return boolean
function M.admits_reason_key(key)
	return REASON_KEYS[key] == true or (network_message_key(key) and key ~= "network.failure.unknown")
end

--- The reason key and the page phase of a failed check, from its reason and
--- its evidence. Only an unreached list (no_connection) reads evidence; a
--- parse failure or an unexpected state is the app's error whatever the
--- network said.
--- @param reason string One of the M.REASONS names.
--- @param evidence table|nil { rate_limited = boolean, server_unavailable = boolean,
---   report = { cause, message_key, kind }|nil }: the API's exhausted rate
---   limit, an HTTP 5xx answer, and the managed-network report the driver
---   classified from the fetch's native receipt.
--- @return string key
--- @return string state "offline", "unavailable" or "error".
function M.classify_failure(reason, evidence)
	local key = M.REASONS[reason]
	if not key then error("unknown update-check failure reason: " .. tostring(reason), 2) end
	if reason ~= "no_connection" or type(evidence) ~= "table" then return key, "error" end
	if evidence.rate_limited == true then return M.REASONS.rate_limited, "unavailable" end
	if evidence.server_unavailable == true then return M.NOTICES.unavailable, "unavailable" end
	local report = evidence.report
	-- An unknown cause proves nothing: « Could not reach GitHub » stays an error
	if type(report) == "table" and type(report.cause) == "string" and report.cause ~= "unknown"
		and network_message_key(report.message_key) and report.message_key == "network.failure." .. report.cause
		and KIND_STATES[report.kind] then
		if report.kind == "offline" then
			return GENERIC_OFFLINE_CAUSES[report.cause] and M.NOTICES.offline or report.message_key, "offline"
		elseif report.kind == "unavailable" then
			return M.NOTICES.unavailable, "unavailable"
		end
		return report.message_key, "error"
	end
	return key, "error"
end

--- The reason key of a failed check (M.classify_failure without its phase).
--- @param reason string One of the M.REASONS names.
--- @param evidence table|nil See M.classify_failure.
--- @return string key
function M.failure_key(reason, evidence)
	local key = M.classify_failure(reason, evidence)
	return key
end

--- Picks the release of a channel this computer is offered: the newest whose
--- files it can install and whose minimum system it reaches. The one rule of the
--- manual check, the macOS schedule and the Linux updater.
--- @param chunks table Release objects JSON, in list order.
--- @param tags table Their tags.
--- @param opts table { registry, channel, current, installed, carries?, system_refusal?, on_skipped? }:
---   carries(chunk) and on_skipped(tags) as for classify(); system_refusal(chunk)
---   returns why this system cannot run a release (minimum_system.refusal), or nil.
--- @return number|nil best Position of the offered release.
--- @return table|nil withheld { tag, name, minimum, current }: the newest release
---   that would have been offered but for this system.
function M.select(chunks, tags, opts)
	local refusals, skipped = {}, {}
	local best, passed = opts.registry.pick_latest_with(tags, opts.channel, function(index)
		if opts.carries and opts.carries(chunks[index]) ~= true then return false end
		refusals[index] = opts.system_refusal and opts.system_refusal(chunks[index]) or nil
		return refusals[index] == nil
	end)
	local withheld = nil
	for _, index in ipairs(passed) do
		local refusal, tag = refusals[index], tags[index]
		if not refusal then
			skipped[#skipped + 1] = tag
		elseif not withheld and opts.registry.should_offer(tag, opts.current, opts.channel, opts.installed) then
			withheld = { tag = tag, name = refusal.name, minimum = refusal.minimum, current = refusal.current }
		end
	end
	if #skipped > 0 and opts.on_skipped then opts.on_skipped(skipped) end
	return best, withheld
end

--- The English log line of a withheld release, the same on every Lua driver.
--- @param withheld table M.select()'s second result.
--- @return string
function M.withheld_line(withheld)
	return string.format("Release %s needs %s %s and this computer has %s: it is not offered.",
		withheld.tag, withheld.name, withheld.minimum, withheld.current)
end

--- Classifies one release list for a manual check of one channel.
--- @param body string Raw GitHub releases array JSON.
--- @param opts table { registry, channel, current, installed, check_only?, carries?, system_refusal?, on_skipped? }:
---   the channel interpreter, the checked channel, the installed version and
---   its channel. check_only marks a list read from the public Atom feed: it
---   names tags only, so an available release is announced but cannot be
---   installed (the install needs the API's asset list and digests).
---   carries(chunk) says whether a release object holds the driver's own
---   platform files: an API list then offers the newest release that does
---   (registry.pick_latest_with), the same one the driver's updater offers, and
---   on_skipped(tags) receives the newer tags passed over, newest first. The
---   other channels are listed by the same predicate. A feed list names no
---   assets, so it ignores carries. system_refusal(chunk), as for select(), is
---   asked of both lists: the feed states each release's minimum system too.
--- @return table result { state, channel, current, latest?, release?, others, check_only?, withheld? }
---   where release is the JSON object of the offered or latest release and
---   withheld is select()'s second result.
function M.classify(body, opts)
	local registry = opts.registry
	-- One decode of the list gives every release's tag and date: the list is
	-- about 6 MB and each span used to be decoded twice more.
	local chunks, releases = Parser.index_releases(body)
	local tags = {}
	for index, release in ipairs(releases) do tags[index] = release.tag end
	-- An API list names each release's assets: the other channels are listed
	-- by the releases this platform can install, as the checked one is offered
	local filtered = type(opts.carries) == "function" and opts.check_only ~= true
	local function admits(index)
		if filtered and opts.carries(chunks[index]) ~= true then return false end
		return not (opts.system_refusal and opts.system_refusal(chunks[index]))
	end
	local result = {
		channel = opts.channel,
		current = opts.current,
		others  = registry.newer_elsewhere(releases, opts.channel, opts.current, admits),
	}
	local best
	best, result.withheld = M.select(chunks, tags, {
		registry = registry, channel = opts.channel, current = opts.current, installed = opts.installed,
		carries = filtered and opts.carries or nil, system_refusal = opts.system_refusal, on_skipped = opts.on_skipped,
	})
	if not best then
		result.state = "no_release"
		return result
	end
	result.latest = tags[best]
	result.release = chunks[best]
	if registry.should_offer(tags[best], opts.current, opts.channel, opts.installed) then
		result.state = "available"
		if opts.check_only == true then result.check_only = true end
	else
		result.state = "up_to_date"
	end
	return result
end

--- Builds the result of a check that failed.
--- @param opts table { channel, current, latest? }: latest names the release
---   a reason is about (no_asset).
--- @param reason string One of the M.REASONS names.
--- @param detail any The English cause, for the log and the report.
--- @param evidence table|nil What the failed fetch proved (M.failure_key).
--- @return table result { state = "error"|"offline"|"unavailable", channel, current, latest?, others,
---   reason_key, detail }
function M.failure(opts, reason, detail, evidence)
	if not M.REASONS[reason] then error("unknown update-check failure reason: " .. tostring(reason), 2) end
	local key, state = M.classify_failure(reason, evidence)
	return {
		state      = state,
		channel    = opts.channel,
		current    = opts.current,
		latest     = opts.latest,
		others     = {},
		reason_key = key,
		detail     = tostring(detail),
	}
end

--- Adds the update checks' health to a failed answer, so the window says when
--- a check last succeeded and, after a week of failures, what may block them.
--- A successful answer is returned unchanged: it is its own proof.
--- @param result table A classify or failure answer; it is modified.
--- @param health table|nil updater.schedule check_health, nil when the record
---   could not be read (the answer then says nothing about it).
--- @return table result
function M.with_health(result, health)
	if not M.FAILURE_STATES[result.state] or health == nil then return result end
	result.last_success_at = health.last_success_at
	result.stale = health.stale == true
	return result
end

return M
