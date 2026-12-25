--- _shared/tests/lua/keyboard/home_row_settings_contract.lua

--- ==============================================================================
--- MODULE: Home Row Settings Corpus Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/home_row/settings.json: what the `[home_row]`
--- table of a tap_hold.toml means over the shared board, and what is told to the
--- user. The Windows suite replays the same file through its AutoHotkey port.
--- ==============================================================================

local M = {}

-- The case count, pinned so a truncated corpus fails instead of shrinking the
-- contract. windows/tests/meta/keyboard/tap_hold/test_corpus_home_row.ahk pins it too.
M.CASE_COUNT = 10

local function assert_field(helpers, settings, name, wanted, where)
	local got = settings[name]
	if name == "keys" then
		for code, modifier in pairs(got) do helpers.assert_eq(modifier, wanted[code], where .. ": keys." .. code) end
	end
	if name == "keys" or name == "hands" then
		for code, value in pairs(wanted) do helpers.assert_eq(got[code], value, where .. ": " .. name .. "." .. code) end
	else
		helpers.assert_eq(got, wanted, where .. ": " .. name)
	end
end

--- Declares one test per case.
--- @param helpers table Driver test helpers.
--- @param corpus table The decoded settings.json.
--- @param board table The decoded home_row.toml of _shared.
--- @param decode function decode(toml) -> document
function M.run(helpers, corpus, board, decode)
	local Settings = require("tap_hold.engine.home_row_settings")
	helpers.describe("home row settings corpus", function()
		helpers.it("holds the pinned number of cases", function()
			helpers.assert_eq(#corpus.cases, M.CASE_COUNT, "settings.json changed size: update CASE_COUNT with the corpus")
		end)
		for _, case in ipairs(corpus.cases) do
			helpers.it("(home-row-settings) " .. case.id, function()
				local refused = {}
				local settings = Settings.read(decode(case.toml), board, case.system,
					function(value) return type(value) == "table" and value[1] == nil end,
					function(path) refused[#refused + 1] = table.concat(path, ".") end)
				table.sort(refused)
				helpers.assert_eq(table.concat(refused, " "), table.concat(case.refused, " "), case.id .. ": refused")
				for name, wanted in pairs(case.expected) do
					if name == "machine" then
						local machine = Settings.machine(settings, board, function(code) return code end, 500)
						helpers.assert_eq(machine ~= nil, wanted, case.id .. ": machine")
					elseif type(wanted) ~= "userdata" then
						assert_field(helpers, settings, name, wanted, case.id)
					end
				end
			end)
		end
		helpers.it("makes a machine of the keys the system has", function()
			local settings = Settings.read(decode("[home_row]\nenabled = true\nlayer_one_shots = true\n"), board, "linux",
				function(value) return type(value) == "table" end, function() end)
			local machine = Settings.machine(settings, board, function(code) return code ~= "IntlYen" and code or nil end, 500)
			helpers.assert_true(machine.flow.Space and machine.flow.KeyT and not machine.flow.Tab, "what counts as typing")
			helpers.assert_nil(machine.hands.IntlYen, "a key the system does not have")
			helpers.assert_true(machine.one_shot.KeyA and not machine.one_shot.KeyJ, "the one-shots of the left hand")
			helpers.assert_eq(machine.lone_tap_ms, 500)
			require("tap_hold.engine.home_row").new(machine, { emit = function() end,
				layer_active = function() return false end, modifier_held = function() return false end })
		end)
	end)
end

return M
