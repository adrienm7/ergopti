--- tests/unit/updater/engine/check/test_check_answer_edges.lua

--- ==============================================================================
--- MODULE: Update Check Answer Edges
--- DESCRIPTION:
--- A failed check names only what its evidence proves, and a list answers with
--- the release this computer can run, naming the one it had to withhold.
--- ==============================================================================

local helpers = require("tests.helpers")
local CheckResult = helpers.load_module("updater.engine.check_result")
local Json = require("core.text.engine.json")

--- A channel interpreter over an ordered list: every tag is offered but `current`.
local function registry(log)
	return {
		pick_latest_with = function(tags, _, admits)
			local passed = {}
			for index = 1, #tags do
				if admits(index) then return index, passed end
				passed[#passed + 1] = index
			end
			return nil, passed
		end,
		should_offer = function(tag, current) return tag ~= current end,
		newer_elsewhere = function(releases, _, _, admits)
			local out = {}
			for index in ipairs(releases) do
				log[#log + 1] = admits(index)
				out[#out + 1] = releases[index].tag
			end
			return out
		end,
	}
end

local function body(...)
	local list = {}
	for _, tag in ipairs({ ... }) do list[#list + 1] = { tag_name = tag } end
	return Json.encode(list)
end

local function opts(extra)
	local value = { registry = registry({}), channel = "main", current = "v1", installed = "main" }
	for key, item in pairs(extra or {}) do value[key] = item end
	return value
end

local function tag_of(chunk) return Json.decode(chunk).tag_name end
local function refuses(tag)
	return function(chunk)
		if tag_of(chunk) == tag then return { name = "os", minimum = "2", current = "1" } end
	end
end

helpers.describe("failed update check", function()
	helpers.it("(update-reason) the page only shows a known sentence or a classified network cause", function()
		for _, key in ipairs({ "updater.no_connection", "updater.parse_failed", "update_check.error_unexpected",
			"update_check.error_no_asset", "update_check.error_rate_limited", "update_check.offline",
			"update_check.unavailable", "network.failure.proxy_auth" }) do
			helpers.assert_eq(CheckResult.admits_reason_key(key), true, key)
		end
		for _, key in ipairs({ "network.failure.unknown", "network.failure.", "network.failure.a.b",
			"xnetwork.failure.a", "network.failure.A", "updater.other", 7 }) do
			helpers.assert_eq(CheckResult.admits_reason_key(key), false, tostring(key))
		end
	end)

	helpers.it("(update-reason) evidence names a cause only for an unreached list", function()
		local function classify(evidence, reason)
			return { CheckResult.classify_failure(reason or "no_connection", evidence) }
		end
		local function report(cause, kind, key)
			return { report = { cause = cause, kind = kind, message_key = key or ("network.failure." .. tostring(cause)) } }
		end
		local unreached = { "updater.no_connection", "error" }
		helpers.assert_eq(classify(nil), unreached)
		helpers.assert_eq(classify("x"), unreached)
		helpers.assert_eq(classify({ rate_limited = true, server_unavailable = true }),
			{ "update_check.error_rate_limited", "unavailable" })
		helpers.assert_eq(classify({ server_unavailable = true }), { "update_check.unavailable", "unavailable" })
		helpers.assert_eq(classify({ rate_limited = "yes", server_unavailable = 1 }), unreached)
		helpers.assert_eq(classify({ rate_limited = true }, "parse_failed"), { "updater.parse_failed", "error" })
		helpers.assert_eq(classify(report("offline", "offline")), { "update_check.offline", "offline" })
		helpers.assert_eq(classify(report("unreachable", "offline")), { "update_check.offline", "offline" })
		helpers.assert_eq(classify(report("proxy", "offline")), { "network.failure.proxy", "offline" })
		helpers.assert_eq(classify(report("timeout", "unavailable")), { "update_check.unavailable", "unavailable" })
		helpers.assert_eq(classify(report("certificate", "error")), { "network.failure.certificate", "error" })
		for _, evidence in ipairs({ { report = "x" }, report(7, "offline"), report("unknown", "offline"),
			report("proxy", "offline", "network.failure.other"), report("proxy", "offline", "other"),
			report("Proxy", "offline"), report("proxy", "new_kind") }) do
			helpers.assert_eq(classify(evidence), unreached, Json.encode(evidence))
		end
		helpers.assert_eq(CheckResult.failure_key("no_asset"), "update_check.error_no_asset")
	end)

	helpers.it("(update-reason) an unknown reason is the caller's error", function()
		for _, call in ipairs({ function() CheckResult.classify_failure("typo") end,
			function() CheckResult.failure({}, "typo") end }) do
			local ok, reason = pcall(call)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(reason, ":" .. debug.getinfo(call, "S").linedefined .. ": unknown update-check failure reason: typo")
		end
	end)

	helpers.it("(update-failure) carries the check it answers, and its health once failed", function()
		local failed = CheckResult.failure({ channel = "dev", current = "v1", latest = "v2" }, "no_asset", 7)
		helpers.assert_eq(failed, { state = "error", channel = "dev", current = "v1", latest = "v2", others = {},
			reason_key = "update_check.error_no_asset", detail = "7" })
		local healthy = CheckResult.with_health(failed, { last_success_at = 5, stale = 1 })
		helpers.assert_eq({ healthy.last_success_at, healthy.stale }, { 5, false })
		helpers.assert_eq(CheckResult.with_health({ state = "offline" }, { stale = true }), { state = "offline", stale = true })
		helpers.assert_eq(CheckResult.with_health({ state = "unavailable" }, nil), { state = "unavailable" })
		helpers.assert_eq(CheckResult.with_health({ state = "up_to_date" }, { stale = true }), { state = "up_to_date" })
	end)
end)

helpers.describe("answer of a release list", function()
	helpers.it("(update-answer) offers the newest, or says it is installed", function()
		local result = CheckResult.classify(body("v2", "v1"), opts())
		helpers.assert_eq({ result.state, result.latest, tag_of(result.release), result.channel, result.current },
			{ "available", "v2", "v2", "main", "v1" })
		helpers.assert_eq(result.others, { "v2", "v1" })
		helpers.assert_nil(result.check_only)
		helpers.assert_nil(result.withheld)
		local same = CheckResult.classify(body("v1"), opts({ check_only = true }))
		helpers.assert_eq({ same.state, same.check_only }, { "up_to_date" })
		helpers.assert_eq(CheckResult.classify(body("v2"), opts({ check_only = true })).check_only, true)
		helpers.assert_eq(CheckResult.classify("[]", opts()).state, "no_release")
	end)

	helpers.it("(update-answer) passes over releases without this system's files, unless the list names none", function()
		local skipped, admitted = {}, {}
		local carries = function(chunk) return tag_of(chunk) ~= "v3" end
		local result = CheckResult.classify(body("v3", "v2"), opts({ registry = registry(admitted), carries = carries,
			on_skipped = function(tags) skipped[#skipped + 1] = tags end }))
		helpers.assert_eq({ result.latest, skipped, admitted }, { "v2", { { "v3" } }, { false, true } })
		admitted = {}
		local feed = CheckResult.classify(body("v3", "v2"), opts({ registry = registry(admitted), carries = carries,
			check_only = true }))
		helpers.assert_eq({ feed.latest, admitted }, { "v3", { true, true } })
		skipped = {}
		CheckResult.classify(body("v2"), opts({ on_skipped = function(tags) skipped[#skipped + 1] = tags end }))
		helpers.assert_eq(skipped, {})
	end)

	helpers.it("(update-withheld) names the newest release this computer is too old for", function()
		local admitted, skipped = {}, {}
		local result = CheckResult.classify(body("v4", "v3", "v2"), opts({ registry = registry(admitted),
			system_refusal = function(chunk)
				if tag_of(chunk) ~= "v2" then return { name = "os", minimum = tag_of(chunk), current = "1" } end
			end, on_skipped = function(tags) skipped = tags end }))
		helpers.assert_eq(result.withheld, { tag = "v4", name = "os", minimum = "v4", current = "1" })
		helpers.assert_eq({ result.latest, admitted, skipped }, { "v2", { false, false, true }, {} })
		helpers.assert_eq(CheckResult.withheld_line(result.withheld),
			"Release v4 needs os v4 and this computer has 1: it is not offered.")
		local installed = CheckResult.classify(body("v1"), opts({ system_refusal = refuses("v1") }))
		helpers.assert_eq({ installed.state, installed.withheld }, { "no_release" })
	end)
end)
