--- tests/unit/keyboard/engine/settings_document/test_config_delay_shown.lua

--- ==============================================================================
--- MODULE: The Delays The Menus Read
--- DESCRIPTION:
--- A delay the user wrote between two milliseconds is shown as the whole one the
--- rules hold, the global one and a key's own, as on Linux and Windows.
--- ==============================================================================

local helpers = require("tests.helpers")
local Text = require("tests.support.keyboard.tap_hold_file_text")
local with_remap = require("tests.support.remap_transaction_fixture")

helpers.describe("The delays shown (global-delay-fraction)", function()
	helpers.it("answers whole milliseconds, and nothing for a key that follows the global delay", function()
		for own, shown in pairs({ ["0.2505"] = 251, [false] = false }) do
			local path = Text.private_path()
			local file = assert(io.open(path, "wb"))
			file:write("[_meta]\nschema_version = 1\n[tap_hold]\ntime_activation_seconds = 0.3005\n",
				own and "[tap_hold.keys.left_shift]\ntime_activation_seconds = " .. own .. "\n" or "")
			file:close()
			local ok, err = pcall(with_remap, function(fixture)
				local remap = fixture.load_enabled_remap({ real_user_config_path = path })
				helpers.assert_eq({ remap.get_tap_hold_timeout(), remap.get_tap_timeout("left_shift") or false }, { 301, shown })
			end)
			Text.remove_private(path)
			if not ok then error(err, 0) end
		end
	end)
end)
