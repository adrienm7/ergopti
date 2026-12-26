--- tests/unit/ai/ui/menu/api_panel/test_overtaken_guards.lua

--- ==============================================================================
--- MODULE: API Entry Guards Against An Overtaking Change
--- DESCRIPTION:
--- The saved entries and keys are not touched by a change that another one
--- overtook: a key change whose entry read let another change start writes
--- nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_lib = require("tests.support.ai.ui.api_panel_world")

local E = world_lib.entry

local function options()
	return { entries = { E("a", "openai", "m-a"), E("b", "openai", "m-b") }, active = "a" }
end

helpers.describe("API entry guards against an overtaking change", function()
	helpers.it("writes no key once reading the entries started another change", function()
		world_lib.run(options(), function(w)
			local remote = package.loaded["ai.engine"].api_remote
			local read = remote.get_entries
			local overtaken = false
			remote.get_entries = function()
				if not overtaken then
					overtaken = true
					w.persist_mode = "hold"
					w.panel.set_entry_model(w.ctx, "b", "other")
				end
				return read()
			end

			helpers.assert_eq(w.panel.set_entry_token(w.ctx, "a", "new-key"), false)

			helpers.assert_eq(w.entries[1].token, "key-a")
			helpers.assert_eq(w.entries[2].model, "other")
			helpers.assert_eq(#w.persists, 1)
		end)
	end)
end)
