--- _shared/tests/lua/ai/policy/app_profile_overrides_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Per-Application Profile Overrides Behaviour Contract
--- DESCRIPTION:
--- States what the shared override rule promises: which profile an application
--- predicts with, how an edit leaves the map in force untouched, and which
--- stored texts are written, read or refused.
--- ==============================================================================

local M = {}

local Overrides = require("ai.engine.policy.app_profile_overrides")
local Base64 = require("core.lifecycle.engine.compat.base64")

local LOWER_APP, UPPER_APP, MIXED_APP = "\195\169diteur", "\195\137diteur", "\195\137diTeur"

--- Wraps a JSON literal in the stored envelope.
--- @param json string
--- @return string payload
local function envelope(json)
	return "v1:" .. Base64.encode(json)
end

--- Builds a map of `count` distinct applications.
--- @param count integer
--- @return table overrides
local function crowd(count)
	local overrides = {}
	for index = 1, count do overrides[string.format("app%03d", index)] = "p" end
	return overrides
end

--- Builds the JSON array of `count` distinct rows.
--- @param count integer
--- @return string
local function rows_json(count)
	local rows = {}
	for index = 1, count do rows[index] = string.format('{"app":"app%03d","profile":"p"}', index) end
	return "[" .. table.concat(rows, ",") .. "]"
end

--- Lookup of the profile in force.
--- @param helpers table Driver assertions and case registration.
local function register_resolve(helpers)
	local map = { slack = "chat", code = "dev", off = false, blank = "" }
	-- overrides, app, expected, label
	local cases = {
		{ map, "slack", "chat", "a mapped application" },
		{ map, "  Slack.EXE ", "chat", "the reported name is normalised" },
		{ map, "mail", "menu", "an unmapped application" },
		{ map, "", "menu", "an unusable identifier" },
		{ map, nil, "menu", "no focused application" },
		{ map, "off", "menu", "a mapping that is not text" },
		{ map, "blank", "menu", "an empty mapping" },
		{ nil, "slack", "menu", "no map" },
		{ "slack", "slack", "menu", "a map that is not a table" },
		{ { [UPPER_APP] = "w" }, LOWER_APP, "w", "accented capitals match" },
		{ { [LOWER_APP] = "w" }, UPPER_APP, "w", "accented capitals typed match a stored lower case" },
		{ { [UPPER_APP] = "w", [MIXED_APP] = "w" }, LOWER_APP, "w", "two spellings that agree" },
		{ { [UPPER_APP] = "w", [MIXED_APP] = "x" }, LOWER_APP, "menu", "two spellings that disagree" },
		{ { [LOWER_APP] = "own", [UPPER_APP] = "w" }, LOWER_APP, "own", "the exact key wins" },
		{ { [LOWER_APP] = "", [UPPER_APP] = "w" }, LOWER_APP, "w", "an empty exact mapping yields to a spelling" },
		{ { [UPPER_APP] = 7 }, LOWER_APP, "menu", "a spelling mapped to a number" },
		{ { [UPPER_APP] = "" }, LOWER_APP, "menu", "a spelling mapped to nothing" },
		{ { [UPPER_APP] = "w", [MIXED_APP] = "" }, LOWER_APP, "w", "an empty spelling is no conflict" },
		{ { ["\255x"] = "raw" }, "\255x", "raw", "undecodable bytes match exactly" },
		{ { ["\254"] = "raw" }, "\255", "menu", "undecodable bytes never fold together" },
		{ { ["\254"] = "raw" }, nil, "menu", "no application matches no undecodable key" },
	}
	helpers.it("a prediction uses the mapped profile, else the menu's", function()
		for _, case in ipairs(cases) do
			helpers.assert_eq(Overrides.resolve(case[1], case[2], "menu"), case[3], case[4])
		end
		helpers.assert_eq(Overrides.normalize_app(" Slack.exe "), "slack")
	end)
end

--- Edits of the map.
--- @param helpers table Driver assertions and case registration.
local function register_edits(helpers)
	helpers.it("adding or removing works on a copy under the normalised key", function()
		local map = { slack = "chat", code = "dev" }
		local added = Overrides.with(map, "Mail.exe", "polite")
		helpers.assert_eq(added, { slack = "chat", code = "dev", mail = "polite" })
		local removed = Overrides.without(map, "SLACK.EXE")
		helpers.assert_eq(removed, { code = "dev" })
		helpers.assert_eq(map, { slack = "chat", code = "dev" }, "the map in force is untouched")
		helpers.assert_eq(Overrides.with(nil, "a", "p"), { a = "p" })
		helpers.assert_eq(Overrides.without(nil, "a"), {})
		helpers.assert_eq(Overrides.without(map, ""), { slack = "chat", code = "dev" })
	end)

	helpers.it("an unusable application or profile is refused with a reason", function()
		-- app, profile, words the reason carries
		local cases = {
			{ "", "p", "application identifier" },
			{ nil, "p", "application identifier" },
			{ "a", "", "profile id" },
			{ "a", nil, "profile id" },
			{ "a", 5, "profile id" },
			{ "a", string.rep("p", 257), "profile id" },
		}
		for index, case in ipairs(cases) do
			local copy, reason = Overrides.with({}, case[1], case[2])
			helpers.assert_eq(copy, nil, "case " .. index)
			helpers.assert_contains(reason, case[3])
		end
		helpers.assert_eq(Overrides.with({}, "a", string.rep("p", 256)).a, string.rep("p", 256))
	end)

	helpers.it("the map holds at most 200 applications", function()
		helpers.assert_eq(Overrides.with(crowd(199), "new", "p").new, "p", "the 200th is accepted")
		local copy, reason = Overrides.with(crowd(200), "new", "p")
		helpers.assert_eq(copy, nil, "the 201st is refused")
		helpers.assert_contains(reason, "too many")
		helpers.assert_eq(Overrides.with(crowd(200), "app007", "q").app007, "q", "a full map can still change")
	end)

	helpers.it("rows are listed sorted by application", function()
		helpers.assert_eq(Overrides.rows({ zed = "z", alpha = "a", mid = "m" }), {
			{ app = "alpha", profile = "a" }, { app = "mid", profile = "m" }, { app = "zed", profile = "z" },
		})
		local many = Overrides.rows(crowd(200))
		for index = 1, 200 do helpers.assert_eq(many[index].app, string.format("app%03d", index)) end
		helpers.assert_eq(Overrides.rows(nil), {})
	end)
end

--- The stored text, written and read.
--- @param helpers table Driver assertions and case registration.
local function register_stored_text(helpers)
	helpers.it("the map is written as a sorted v1 envelope and read back", function()
		local stored = "v1:W3siYXBwIjoiY29kZSIsInByb2ZpbGUiOiJkZXYifSx7ImFwcCI6InNsYWNrIiwicHJvZmlsZSI6ImNoYXQifV0="
		helpers.assert_eq(Overrides.encode({ slack = "chat", code = "dev" }), stored)
		helpers.assert_eq(Overrides.decode(stored), { slack = "chat", code = "dev" })
		helpers.assert_eq(Overrides.encode({}), "")
		helpers.assert_eq(Overrides.encode(nil), "")
	end)

	helpers.it("an override that could not be read back is not written", function()
		local cases = { { Slack = "p" }, { ["a.exe"] = "p" }, { a = "" }, { a = 3 }, { [""] = "p" } }
		for index, case in ipairs(cases) do
			local payload, reason = Overrides.encode(case)
			helpers.assert_eq(payload, nil, "case " .. index)
			helpers.assert_contains(reason, "not storable")
		end
	end)

	helpers.it("an absent value means no override", function()
		for _, payload in ipairs({ "", "_" }) do helpers.assert_eq(Overrides.decode(payload), {}) end
		helpers.assert_eq(Overrides.decode(nil), {})
		helpers.assert_eq(Overrides.decode("v1:W10="), {}, "an empty array")
		helpers.assert_eq(Overrides.decode(envelope(" \n[]")), {}, "leading blanks")
	end)

	helpers.it("the bounds of a stored map are accepted", function()
		local map = assert(Overrides.decode(envelope(rows_json(200))))
		helpers.assert_eq(map.app200, "p")
		local long = string.rep("p", 256)
		helpers.assert_eq(Overrides.decode(envelope('[{"app":"a","profile":"' .. long .. '"}]')), { a = long })
	end)
end

--- Stored texts that are refused whole.
--- @param helpers table Driver assertions and case registration.
local function register_refusals(helpers)
	-- payload, words the reason carries, label
	local cases = {
		{ 5, "not text", "a number" },
		{ false, "not text", "false" },
		{ "v2:W10=", "v1 envelope", "a newer version" },
		{ "W10=", "v1 envelope", "no version" },
		{ "v1:!!!!", "Base64", "bad Base64" },
		{ "v1:", "JSON array", "nothing inside" },
		{ envelope("{}"), "JSON array", "an object" },
		{ envelope("x[]"), "JSON array", "text before the array" },
		{ envelope("[,]"), "valid JSON", "broken JSON" },
		{ envelope(rows_json(201)), "too many", "201 rows" },
		{ envelope("[1]"), "not { app, profile }", "a number row" },
		{ envelope("[null]"), "not { app, profile }", "a null row" },
		{ envelope('[{"profile":"p"}]'), "not { app, profile }", "no application" },
		{ envelope('[{"app":"a"}]'), "not { app, profile }", "no profile" },
		{ envelope('[{"app":1,"profile":"p"}]'), "not { app, profile }", "a number application" },
		{ envelope('[{"app":"a","profile":2}]'), "not { app, profile }", "a number profile" },
		{ envelope('[{"app":"A","profile":"p"}]'), "normalised", "an unnormalised application" },
		{ envelope('[{"app":"","profile":"p"}]'), "normalised", "an empty application" },
		{ envelope('[{"app":"a","profile":""}]'), "no usable profile", "an empty profile" },
		{ envelope('[{"app":"a","profile":"' .. string.rep("p", 257) .. '"}]'), "no usable profile", "a long profile" },
		{ envelope('[{"app":"a","profile":"p"},{"app":"a","profile":"q"}]'), "twice", "a repeated application" },
	}
	helpers.it("a damaged envelope is refused whole, with its reason", function()
		for _, case in ipairs(cases) do
			local map, reason = Overrides.decode(case[1])
			helpers.assert_eq(map, nil, case[3])
			helpers.assert_contains(reason, case[2])
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Shared per-application profile overrides behaviour", function()
		register_resolve(helpers)
		register_edits(helpers)
		register_stored_text(helpers)
		register_refusals(helpers)
	end)
end

return M
