--- tests/unit/gestures/test_gesture_scope_scalar_table.lua

--- ==============================================================================
--- MODULE: A Gestures Entry That Is No Table Is Never Applied
--- DESCRIPTION:
--- A hand-edited configuration can hold `gestures = "off"` where the gesture
--- table belongs. Clearing the scope must refuse it: read as a table, a string
--- answers nil for every slot, so the clear would apply every default over the
--- user's line and report success.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Scope = require("gestures.engine.scope")

--- A runtime owner recording what the scope applies to it.
--- @param applied table Receives every applied state.
--- @return table gestures
local function runtime(applied)
	return {
		DEFAULT_GESTURES = { tap_3 = "none" },
		split_action_parameter_key = function() return nil, nil end,
		get_action_parameter_spec = function() return nil end,
		get_all_action_parameters = function() return {} end,
		scope_legacy_operations = function() return {} end,
		capture_scope_click_retirement = function() return function() end end,
		capture_scope_state = function() return { actions = { tap_3 = "enter" }, parameters = {} } end,
		apply_scope_state_provisional = function(state)
			applied[#applied + 1] = state.actions.tap_3
			return true
		end,
	}
end

helpers.describe("gesture scope clear over a scalar gestures entry", function()
	helpers.it("refuses it, keeps the file and leaves the captured state in place", function()
		local source = 'gestures = "off"\n'
		Sandbox.with_config(source, function(path)
			local backup = path .. ".scope-scalar-backup"
			local applied = {}
			local owner = Scope.new({ path = path, backup_path = backup, gestures = runtime(applied) })
			local ok, detail = owner.apply("clear")
			local content = Sandbox.read_bytes(path)
			os.remove(backup)
			helpers.assert_eq(ok, false, tostring(detail))
			helpers.assert_eq(content, source, "the user's line is kept")
			helpers.assert_eq(applied, { "enter" }, "only the captured state is put back")
		end)
	end)
end)
