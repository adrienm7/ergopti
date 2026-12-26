--- tests/unit/hotstrings/engine/catalogue/test_erase_trigger_false.lua

--- ==============================================================================
--- MODULE: Action Entry That Keeps Its Trigger
--- DESCRIPTION:
--- `erase_trigger = false` runs the action and leaves what was typed.
---
--- ROOT CAUSE ENCODED: the loader copied the flag with « and or », which turned
--- false into nil, and an absent flag erases.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("loader: erase_trigger = false", function()
	helpers.it("keeps the trigger of an action entry that says not to erase it", function()
		local path = os.tmpname() .. ".toml"
		local file = assert(io.open(path, "wb"))
		file:write('[_meta]\nsections_order = ["a"]\n[a]\n'
			.. '"sel" = { output = "", action = "select_all", erase_trigger = false, auto_expand = true }\n')
		file:close()
		local mappings = require("hotstrings.engine.loader").load({ path })
		os.remove(path)
		helpers.assert_eq(mappings[1].erase_trigger, false)
		local engine = require("hotstrings.engine.engine").new()
		assert(engine:load_mappings(mappings))
		engine:on_char("s"); engine:on_char("e")
		local result = engine:on_char("l")
		helpers.assert_eq(result.erase_trigger, false)
		helpers.assert_eq(result.backspace_count, 0)
	end)
end)

return helpers
