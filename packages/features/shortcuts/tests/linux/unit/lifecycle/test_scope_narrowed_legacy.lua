--- tests/unit/shortcuts/lifecycle/test_scope_narrowed_legacy.lua

--- ==============================================================================
--- MODULE: A submenu's restore or clear over an older parameter row (Linux)
--- DESCRIPTION:
--- Regression: a parameter still stored under [linux.action_parameters] made the
--- restore and clear of its modifier group, or of the script chords, refuse the
--- whole request. The narrowed scope emptied the running value but left the
--- legacy row in the file, so the final check of the file always disagreed.
--- ==============================================================================

package.loaded["tests.support.settings.scope.shortcuts_scope_fixture"] = nil
local Fixture = require("tests.support.settings.scope.shortcuts_scope_fixture")
local helpers, Sandbox, Codec, with_scope = Fixture.helpers, Fixture.Sandbox, Fixture.Codec, Fixture.with_scope

local CHORD = "script__script_altgr_enter__open_url"
local SLOT = "keyboard__primary_k__open_url"
local OTHER = "keyboard__meta_k__open_url"

local SOURCE = '[shortcuts]\nenabled = true\n[shortcuts.keyboard]\nprimary_k = "open_url"\nmeta_k = "open_url"\n'
	.. '[shortcuts.script_control]\nscript_altgr_enter = "open_url"\n'
	.. '[linux.action_parameters]\n' .. CHORD .. ' = "https://chord.example"\n'
	.. SLOT .. ' = "https://slot.example"\n' .. OTHER .. ' = "https://other.example"\n'

--- Each narrowing and the legacy row that is its own.
local NARROWINGS = {
	{ only = "keyboard_group:primary_", own = SLOT, kept = { CHORD, OTHER } },
	{ only = "script_chords", own = CHORD, kept = { SLOT, OTHER } },
}

helpers.describe("shortcut scope: an older parameter row under a submenu request (Linux)", function()
	for _, narrowing in ipairs(NARROWINGS) do
		for _, mode in ipairs({ "clear", "recommended" }) do
			helpers.it("(mutation-scope) " .. narrowing.only .. " " .. mode
				.. " removes its own older parameter and keeps the others", function()
				with_scope(function(_, _, controls, path)
					local scope = require("shortcuts.engine.scope").new({ path = path, backup_path = path .. ".narrowed",
						files = controls.files, only = narrowing.only })
					helpers.assert_eq({ scope.apply(mode) }, { true, true })
					local legacy = Codec.decode(Sandbox.read_bytes(path)).linux.action_parameters
					helpers.assert_eq(legacy[narrowing.own], nil)
					for _, key in ipairs(narrowing.kept) do
						helpers.assert_true(legacy[key] ~= nil, key .. " is another scope's")
					end
					os.remove(path .. ".narrowed")
				end, SOURCE)
			end)
		end
	end
end)
