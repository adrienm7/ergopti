--- common/tests/lua/ai/policy/app_identity_behaviour_contract.lua

--- ==============================================================================
--- MODULE: AI Application Identity Behaviour Contract
--- DESCRIPTION:
--- States which key an application is stored under, when two identifiers name
--- the same application, and how a list of excluded applications is consulted.
--- ==============================================================================

local M = {}

local AppIdentity = require("ai.engine.policy.app_identity")

local LOWER_APP, UPPER_APP = "\195\169diteur", "\195\137diteur"

--- Builds a published list of `count` distinct applications.
--- @param count integer
--- @return table apps
local function listed(count)
	local apps = {}
	for index = 1, count do apps[index] = "app" .. index end
	return apps
end

--- The storage key and the comparison key.
--- @param helpers table Driver assertions and case registration.
local function register_keys(helpers)
	-- identifier, storage key, label
	local cases = {
		{ "  Slack.EXE \n", "slack", "trimmed, lowered, without .exe" },
		{ "a.exe.exe", "a.exe", "only the last .exe goes" },
		{ "a.exe.app", "a.exe.app", "an inner .exe stays" },
		{ "myexe", "myexe", "a name ending in exe stays" },
		{ UPPER_APP, UPPER_APP, "accented capitals are stored as typed" },
		{ string.rep("a", 256), string.rep("a", 256), "256 characters are the longest" },
		{ string.rep("a", 256) .. ".exe", string.rep("a", 256), "the length is counted after .exe" },
	}
	helpers.it("an application is stored under one normalised key", function()
		for _, case in ipairs(cases) do
			helpers.assert_eq(AppIdentity.normalize(case[1]), case[2], case[3])
		end
		helpers.assert_eq(AppIdentity.MAX_CHARS, 256)
	end)

	helpers.it("an empty, over-long or control-character identifier has no key", function()
		local refused = { "", "   ", ".exe", string.rep("a", 257), "a\tb", "a\0b", "a\127" }
		for index, app in ipairs(refused) do
			helpers.assert_eq(AppIdentity.normalize(app), nil, "case " .. index)
		end
		helpers.assert_eq(AppIdentity.normalize(nil), nil)
		helpers.assert_eq(AppIdentity.normalize(12), nil)
		helpers.assert_eq(AppIdentity.normalize({}), nil)
	end)

	helpers.it("the comparison key lowers accented capitals of valid UTF-8 only", function()
		helpers.assert_eq(AppIdentity.comparison_key(UPPER_APP .. ".exe"), LOWER_APP)
		helpers.assert_eq(AppIdentity.comparison_key("Slack"), "slack")
		helpers.assert_eq(AppIdentity.comparison_key("\255"), nil)
		helpers.assert_eq(AppIdentity.comparison_key(""), nil)
		helpers.assert_eq(AppIdentity.comparison_key(nil), nil)
	end)
end

--- Whether two identifiers name one application.
--- @param helpers table Driver assertions and case registration.
local function register_matches(helpers)
	-- left, right, expected, label
	local cases = {
		{ "Slack.exe", "slack", true, "two spellings of one key" },
		{ "slack", "code", false, "two applications" },
		{ "tool.exe.exe", "tool", false, "one more extension on the left is another file" },
		{ "tool", "tool.exe.exe", false, "one more extension on the right is another file" },
		{ UPPER_APP, LOWER_APP, true, "accented capitals" },
		{ "\226\132\170", "k", true, "a letter that lowers to ASCII, on the left" },
		{ "k", "\226\132\170", true, "a letter that lowers to ASCII, on the right" },
		{ "\255a", "\255A", true, "undecodable bytes match historically" },
		{ "\255", "\254", false, "undecodable bytes never fold together" },
		{ LOWER_APP, "\255", false, "one side undecodable" },
		{ "", "", false, "two unusable identifiers" },
		{ "", "a", false, "an unusable left side" },
		{ "a", "", false, "an unusable right side" },
	}
	helpers.it("two identifiers match by key, then by Unicode lowercase", function()
		for _, case in ipairs(cases) do
			helpers.assert_eq(AppIdentity.matches(case[1], case[2]), case[3], case[4])
		end
		helpers.assert_eq(AppIdentity.matches(nil, nil), false)
	end)
end

--- The bounded exclusion lookup.
--- @param helpers table Driver assertions and case registration.
local function register_exclusions(helpers)
	helpers.it("a listed application is found by key or accented spelling", function()
		local apps = { "Slack.exe", "", "\255x", UPPER_APP }
		local index = AppIdentity.exclusion_index(apps)
		-- app, expected, label
		local cases = {
			{ "slack", true, "the key" },
			{ "SLACK.EXE", true, "another spelling" },
			{ LOWER_APP, true, "accented capitals" },
			{ "\255X", true, "undecodable bytes" },
			{ "code", false, "an unlisted application" },
			{ "\254", false, "other undecodable bytes" },
			{ "", false, "an unusable identifier" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(AppIdentity.exclusion_contains(index, case[1], apps), case[2], case[3])
		end
		helpers.assert_eq(AppIdentity.exclusion_contains(index, nil, apps), false)
	end)

	helpers.it("one more extension is another file, for the list as for a comparison", function()
		local asked = AppIdentity.exclusion_index({ "tool" })
		helpers.assert_eq(AppIdentity.exclusion_contains(asked, "tool.exe.exe", {}), false)
		local listed_twice = AppIdentity.exclusion_index({ "tool.exe.exe" })
		helpers.assert_eq(AppIdentity.exclusion_contains(listed_twice, "tool", {}), false)
		helpers.assert_eq(AppIdentity.exclusion_contains(listed_twice, "TOOL.exe.exe", {}), true)
		local apps = listed(200)
		apps[201] = "tool"
		helpers.assert_eq(AppIdentity.exclusion_contains(AppIdentity.exclusion_index(apps), "tool.exe.exe", apps), false)
	end)

	helpers.it("a list ends at its first gap", function()
		local apps = { "a", [201] = "b" }
		local index = AppIdentity.exclusion_index(apps)
		helpers.assert_eq(AppIdentity.exclusion_contains(index, "a", apps), true)
		helpers.assert_eq(AppIdentity.exclusion_contains(index, "b", apps), false)
	end)

	helpers.it("the index holds the first 200 entries and the list answers for the rest", function()
		local full = AppIdentity.exclusion_index(listed(200))
		helpers.assert_eq(full.overflow, false, "200 entries fit")
		helpers.assert_eq(AppIdentity.exclusion_contains(full, "app200", {}), true, "the 200th is indexed")

		local apps = listed(203)
		local index = AppIdentity.exclusion_index(apps)
		helpers.assert_eq(index.overflow, true)
		helpers.assert_eq(AppIdentity.exclusion_contains(index, "app200", {}), true, "indexed without the list")
		helpers.assert_eq(AppIdentity.exclusion_contains(index, "app201", {}), false, "the 201st is not indexed")
		for _, app in ipairs({ "app201", "APP202.exe", "app203" }) do
			helpers.assert_eq(AppIdentity.exclusion_contains(index, app, apps), true, app)
		end
		helpers.assert_eq(AppIdentity.exclusion_contains(index, "app204", apps), false, "past the end")
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Shared AI application identity behaviour", function()
		register_keys(helpers)
		register_matches(helpers)
		register_exclusions(helpers)
	end)
end

return M
