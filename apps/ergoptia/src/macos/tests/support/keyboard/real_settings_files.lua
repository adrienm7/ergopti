--- tests/support/keyboard/real_settings_files.lua

--- ==============================================================================
--- MODULE: Real Settings Over Files In Memory
--- DESCRIPTION:
--- The settings edit desk with the genuine Config in place of its recorded save,
--- so that a test reads what an edit leaves in tap_hold.toml and config.toml.
--- ==============================================================================

local helpers = require("tests.helpers")
local Edit = require("tests.support.keyboard.settings_edit_fixture")

--- Runs a body over the two files a user has.
--- @param keys string The tap_hold.toml.
--- @param rows string|nil The config.toml, nil for none.
--- @param body function Receives the desk.
return function(keys, rows, body)
	Edit.with_desk(function(desk)
		-- The real files name a combination by its pair, which the desk's sample has not.
		desk.seed({ mod_combos_config = {} })
		desk.config.build_recommended_state = function()
			local settings = Edit.recommended_settings()
			settings.mod_combos_config = {}
			return settings
		end
		desk.config.save_user_config = helpers.load_with_stubs("keyboard.engine.runtime.config").save_user_config
		desk.files = { [Edit.SETTINGS] = keys, [Edit.ROWS] = rows }
		body(desk)
	end)
end
