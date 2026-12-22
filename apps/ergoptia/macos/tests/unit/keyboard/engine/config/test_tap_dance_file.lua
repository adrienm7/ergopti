--- tests/unit/keyboard/engine/config/test_tap_dance_file.lua

--- ==============================================================================
--- MODULE: Tap Dances In The Shared Tap-Hold File On macOS
--- DESCRIPTION:
--- The tap-dance slots of tap_hold.toml through the real macOS reader and
--- writer: a slot kept by a save and spelled as every driver spells it, one past
--- the maximum refused with its notice, a risky key told once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Folder = require("tests.support.keyboard.tap_hold_folder")
local read, write, decode, with_folder = Folder.read, Folder.write, Folder.decode, Folder.with_folder

helpers.describe("Tap dances in the shared tap_hold.toml on macOS (tap-hold-tap-dance)", function()
	helpers.it("a tap dance is read, kept by a save and written back as every driver spells it (tap-hold-tap-dance)", function()
		with_folder(function(f)
			local fields = require("keyboard.engine.runtime.defaults").tap_dance_fields
			local double, last = fields.taps[2], fields.taps[fields.max_count]
			local after_one, after_two = fields.holds[2], fields.holds[3]
			local source = '[tap_hold.keys.caps_lock]\ntap_action = "copy"\nhold_modifier = "shift"\n'
				.. double .. ' = "enter"\n' .. after_one .. ' = "shift + ctrl"\n' .. after_two .. ' = "nav"\n'
			write(f.path, source)
			local state = f.load()
			local binding = state.tap_hold_config.caps_lock
			helpers.assert_eq(binding[double], "return", "the macOS id of the file's Enter")
			helpers.assert_eq(binding[after_one], "ctrl_shift")
			helpers.assert_eq(binding[after_two], "layer")
			-- A save of another setting leaves every spelling alone.
			binding.timeout_ms = 300
			helpers.assert_true(f.config.save_user_config(state, f.path))
			local stored = decode(read(f.path)).tap_hold.keys.caps_lock
			helpers.assert_eq({ stored[double], stored[after_one], stored[after_two] }, { "enter", "shift + ctrl", "nav" })
			-- An edited slot is written with the shared spelling, a cleared one goes.
			state = f.load()
			binding = state.tap_hold_config.caps_lock
			binding[double], binding[last], binding[after_one] = nil, "return", "shift"
			helpers.assert_true(f.config.save_user_config(state, f.path))
			stored = decode(read(f.path)).tap_hold.keys.caps_lock
			helpers.assert_eq({ stored[double], stored[last], stored[after_one], stored[after_two] },
				{ nil, "enter", "shift", "nav" })
		end)
	end)
end)

helpers.describe("What macOS says of a tap dance in the shared tap_hold.toml", function()
	helpers.it("refuses more taps than the maximum and tells it once, the rest of the key applying (tap-dance-max)", function()
		with_folder(function(f)
			local FileDance = require("tap_hold.engine.file_dance")
			local fields = require("keyboard.engine.runtime.defaults").tap_dance_fields
			local over = fields.prefixes.tap .. (fields.max_count + 1)
			local real, told = FileDance.notify_limit, {}
			FileDance.notify_limit = function(key_id, field, max_count) told[#told + 1] = { key_id, field, max_count } end
			local ok, err = pcall(function()
				write(f.path, '[tap_hold.keys.caps_lock]\ntap_action = "copy"\n' .. over .. ' = "cut"\n'
					.. fields.taps[fields.max_count] .. ' = "paste"\n')
				local state = f.load()
				f.load()
				local binding = state.tap_hold_config.caps_lock
				helpers.assert_eq(binding.tap, "copy")
				helpers.assert_eq(binding[fields.taps[fields.max_count]], "paste", "the maximum itself counts")
				helpers.assert_nil(binding[over])
				binding.timeout_ms = 300
				helpers.assert_true(f.config.save_user_config(state, f.path))
				helpers.assert_eq(decode(read(f.path)).tap_hold.keys.caps_lock[over], "cut", "the user's line stays in the file")
			end)
			FileDance.notify_limit = real
			assert(ok, tostring(err))
			helpers.assert_eq(told, { { "caps_lock", over, fields.max_count } })
		end)
	end)

	helpers.it("warns of a tap dance on a key often pressed in a row, and of no shipped one (tap-dance-risky)", function()
		with_folder(function(f)
			local FileDance = require("tap_hold.engine.file_dance")
			local Defaults = require("keyboard.engine.runtime.defaults")
			local fields = Defaults.tap_dance_fields
			local real, told = FileDance.notify_risky, {}
			FileDance.notify_risky = function(key_id) told[#told + 1] = key_id end
			local ok, err = pcall(function()
				write(f.path, '[tap_hold.keys.backspace]\n' .. fields.taps[2] .. ' = "cut"\n'
					.. '[tap_hold.keys.caps_lock]\n' .. fields.taps[2] .. ' = "cut"\n')
				f.load()
				f.load()
			end)
			FileDance.notify_risky = real
			assert(ok, tostring(err))
			helpers.assert_eq(told, { "backspace" })
			local shipped = 0
			for key_id, preset in pairs(Defaults.tap_hold) do
				if require("tap_hold.engine.tap_dance_fields").has_slot(fields, preset) then
					shipped = shipped + 1
					helpers.assert_nil(Defaults.tap_dance_risky_keys[key_id], key_id .. " ships a risky tap dance")
				end
			end
			helpers.assert_true(shipped > 0)
		end)
	end)
end)
