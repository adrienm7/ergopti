--- tests/unit/keyboard/engine/settings_edit/test_settings_write_raises.lua

--- ==============================================================================
--- MODULE: Settings Write That Raises
--- DESCRIPTION:
--- A writer that raises proves nothing: the new bytes may be on the disk or not.
--- The edit is refused, so whichever happened both settings files must hold the
--- user's earlier settings, and the keyboard settings must stay usable.
--- ==============================================================================

local helpers = require("tests.helpers")
local Edit = require("tests.support.keyboard.settings_edit_fixture")

local KEYS = '# my keys\n[tap_holds.caps_lock]\ntap = "escape"\n'
local ROWS = "# my delays\n[tap_holds]\nsticky_timeout_ms = 1111\n"

--- Runs a body over files whose next write of one path raises.
--- @param path string The file whose writer raises, once.
--- @param published boolean Whether the bytes reached the disk before it raised.
--- @param body function Receives the desk.
local function with_raising_writer(path, published, body)
	Edit.with_desk(function(desk)
		desk.seed({ mod_combos_config = {} })
		desk.config.build_recommended_state = function()
			local settings = Edit.recommended_settings()
			settings.mod_combos_config = {}
			return settings
		end
		desk.config.save_user_config = helpers.load_with_stubs("keyboard.engine.runtime.config").save_user_config
		desk.files = { [Edit.SETTINGS] = KEYS, [Edit.ROWS] = ROWS }
		desk.writes[path] = function(content)
			desk.writes[path] = nil
			if published then desk.files[path] = content end
			error("the disk went away")
		end
		body(desk)
	end)
end

--- Both files hold the earlier settings, and the next edit is accepted.
local function assert_given_back(desk, case)
	helpers.assert_eq(desk.files, { [Edit.SETTINGS] = KEYS, [Edit.ROWS] = ROWS }, case)
	helpers.assert_eq(desk.remap.settings_pending(), false, case)
	helpers.assert_true(desk.remap.set_tap_hold_timeout(345), case)
	helpers.assert_contains(desk.files[Edit.SETTINGS], "345")
end

local EDITS = {
	-- Writes both files.
	{ "a reset", function(remap) return remap.reset_to_defaults(function() end) end, { Edit.SETTINGS, Edit.ROWS } },
	-- Writes tap_hold.toml alone.
	{ "one delay", function(remap) return remap.set_tap_hold_timeout(333) end, { Edit.SETTINGS } },
	-- Writes config.toml first, then the same tap_hold.toml.
	{ "one row", function(remap) return remap.set_sticky_timeout(1500) end, { Edit.ROWS } },
}

helpers.describe("a keyboard settings edit whose writer raises", function()
	for _, published in ipairs({ true, false }) do
		local when = published and "after the bytes were written" or "before anything was written"
		helpers.it("gives the earlier settings back when it raises " .. when, function()
			for _, edit in ipairs(EDITS) do
				for _, path in ipairs(edit[3]) do
					with_raising_writer(path, published, function(desk)
						local case = edit[1] .. ", " .. path
						helpers.assert_eq(edit[2](desk.remap), false, case)
						assert_given_back(desk, case)
					end)
				end
			end
		end)
	end

	helpers.it("owes nothing for a config.toml another program changed first", function()
		with_raising_writer(Edit.ROWS, false, function(desk)
			local changed = ROWS .. "\n[gestures]\nenabled = false\n"
			desk.writes[Edit.ROWS] = function()
				desk.writes[Edit.ROWS], desk.files[Edit.ROWS] = nil, changed
				return false, "changed"
			end
			helpers.assert_eq(desk.remap.set_sticky_timeout(1500), false)
			helpers.assert_eq(desk.files[Edit.ROWS], changed, "the other program's bytes stay")
			helpers.assert_eq(desk.remap.settings_pending(), false)
		end)
	end)

	helpers.it("waits for a file that cannot be read yet, then gives it back", function()
		for _, published in ipairs({ true, false }) do
			with_raising_writer(Edit.SETTINGS, published, function(desk)
				local raise = desk.writes[Edit.SETTINGS]
				desk.writes[Edit.SETTINGS] = function(content)
					desk.reads[Edit.SETTINGS] = function() return nil, "error", "busy" end
					return raise(content)
				end
				desk.remap.set_tap_hold_timeout(333)
				helpers.assert_true(desk.remap.settings_pending(), "nothing is claimed back before it is")
				desk.reads[Edit.SETTINGS] = nil
				helpers.assert_true(desk.remap.retry_settings_recovery())
				assert_given_back(desk, published)
			end)
		end
	end)
end)
