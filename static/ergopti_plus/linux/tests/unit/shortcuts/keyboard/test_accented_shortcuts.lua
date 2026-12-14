--- tests/unit/shortcuts/keyboard/test_accented_shortcuts.lua

--- ==============================================================================
--- MODULE: Accented-Letter Shortcuts (Linux)
--- DESCRIPTION:
--- Windows remaps Ctrl, Alt and Win (+ Shift) on a key that types è, ê, é or
--- à directly to the chord on a chosen letter, so Ctrl+é acts as Ctrl+C on
--- AZERTY or an installed Ergopti layout. Linux had no equivalent; these tests
--- pin the same contract: layout-driven, AltGr left alone, digit-row keys left
--- as digits while the row types digits first, and the setting read from
--- config.toml at the press.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox

-- AZERTY's plain presses on four keys: KEY_2 types é, KEY_7 è, KEY_0 à, KEY_Q a.
local BASE = { [3] = { text = "é" }, [8] = { text = "è" }, [11] = { text = "à" }, [16] = { text = "a" },
	[26] = { text = "^", dead = true } }

local ENABLED = {
	e_grave = { letter = "z" }, e_circ = { letter = "x" },
	e_acute = { letter = "c" }, a_grave = { letter = "v" },
}

local function ports(row_mode, settings)
	return {
		base_symbol = function(code) return BASE[code] end,
		number_row_mode = function() return row_mode or "native" end,
		settings = function() return settings or ENABLED end,
	}
end

local function fresh()
	package.loaded["shortcuts.engine.accented_shortcuts"] = nil
	return require("shortcuts.engine.accented_shortcuts")
end

helpers.describe("linux accented-letter shortcuts (linux-accented-shortcuts)", function()
	helpers.it("accented-shortcut: Ctrl, Alt and Super on a direct accented key become the letter's chord", function()
		local Accented = fresh()
		helpers.assert_eq(Accented.combo_for({ code = 3, value = 1, mods = { ctrl = true } }, ports()), "ctrl+c")
		helpers.assert_eq(Accented.combo_for({ code = 3, value = 1, mods = { ctrl = true, shift = true } }, ports()), "ctrl+shift+c")
		helpers.assert_eq(Accented.combo_for({ code = 8, value = 1, mods = { alt = true } }, ports()), "alt+z")
		helpers.assert_eq(Accented.combo_for({ code = 11, value = 1, mods = { meta = true } }, ports()), "super+v")
	end)

	helpers.it("accented-shortcut: AltGr, a bare key, a plain letter and a dead key stay the application's", function()
		local Accented = fresh()
		helpers.assert_eq(Accented.combo_for({ code = 3, value = 1, mods = { altgr = true } }, ports()), nil)
		helpers.assert_eq(Accented.combo_for({ code = 3, value = 1, mods = { ctrl = true, altgr = true } }, ports()), nil)
		helpers.assert_eq(Accented.combo_for({ code = 3, value = 1, mods = { shift = true } }, ports()), nil)
		helpers.assert_eq(Accented.combo_for({ code = 3, value = 1, mods = {} }, ports()), nil)
		helpers.assert_eq(Accented.combo_for({ code = 16, value = 1, mods = { ctrl = true } }, ports()), nil)
		helpers.assert_eq(Accented.combo_for({ code = 26, value = 1, mods = { ctrl = true } }, ports()), nil)
	end)

	-- Every modifier combination but the typing layers (base, Shift, AltGr,
	-- Shift+AltGr) sends the letter (maintainer decision of 2026-12-14).
	helpers.it("accented-shortcut: every non-typing modifier combination sends the letter (accented-shortcut-every-chord)", function()
		local Accented = fresh()
		local names = { "ctrl", "shift", "alt", "meta" }
		local combos = 0
		for mask = 0, 15 do
			local mods, parts = {}, {}
			for bit, name in ipairs(names) do
				if math.floor(mask / 2 ^ (bit - 1)) % 2 == 1 then
					mods[name] = true
					parts[#parts + 1] = name == "meta" and "super" or name
				end
			end
			local typing = not (mods.ctrl or mods.alt or mods.meta)
			parts[#parts + 1] = "c"
			local combo = Accented.combo_for({ code = 3, value = 1, mods = mods }, ports())
			if typing then
				helpers.assert_eq(combo, nil, "a typing layer stays the layout's")
			else
				combos = combos + 1
				helpers.assert_eq(combo, table.concat(parts, "+"), "the chord keeps its modifiers and takes the letter")
			end
			mods.altgr = true
			helpers.assert_eq(Accented.combo_for({ code = 3, value = 1, mods = mods }, ports()), nil,
				"AltGr is a typing layer whatever rides along")
		end
		helpers.assert_eq(combos, 14, "every non-typing combination of Ctrl, Alt, Super and Shift")
	end)

	helpers.it("accented-shortcut: a digit-row key stays a digit while the row types digits first", function()
		local Accented = fresh()
		helpers.assert_eq(Accented.combo_for({ code = 3, value = 1, mods = { ctrl = true } }, ports("digits")), nil)
		helpers.assert_eq(Accented.combo_for({ code = 3, value = 1, mods = { ctrl = true } }, ports("symbols")), "ctrl+c")
	end)

	-- An OS layout defines no letter (maintainer decision of 2026-12-14): unset,
	-- the chord stays the accented key's own.
	helpers.it("accented-shortcut: an unset letter leaves the OS layout's chord unchanged (accented-shortcut-layout-default)", function()
		local Accented = fresh()
		local settings = { e_grave = ENABLED.e_grave, e_circ = ENABLED.e_circ, a_grave = ENABLED.a_grave,
			e_acute = {} }
		helpers.assert_eq(Accented.combo_for({ code = 3, value = 1, mods = { ctrl = true } }, ports(nil, settings)), nil)
		local unreadable = ports()
		unreadable.settings = function() return nil end
		helpers.assert_eq(Accented.combo_for({ code = 3, value = 1, mods = { ctrl = true } }, unreadable), nil,
			"an unreadable configuration consumes nothing")
	end)

	helpers.it("accented-shortcut: the press is consumed and the chord pressed on the next tick", function()
		local Accented = fresh()
		local queued, pressed, active = {}, {}, true
		local options = {
			active = function() return active end,
			emulating = function() return false end,
			defer = function(fn) queued[#queued + 1] = fn return true end,
			press = function(combo) pressed[#pressed + 1] = combo return true end,
		}
		for key, port in pairs(ports()) do options[key] = port end
		helpers.assert_eq(Accented.on_key({ code = 3, value = 1, mods = { ctrl = true } }, options), true)
		helpers.assert_eq(#pressed, 0, "nothing is pressed inside the consumption callback")
		queued[1]()
		helpers.assert_eq(pressed, { "ctrl+c" })
		active = false
		helpers.assert_eq(Accented.on_key({ code = 3, value = 1, mods = { ctrl = true } }, options), false,
			"paused, or the Shortcuts master off: the key goes to the application")
	end)

	-- AHK's ^SCxxx hotkeys fire on every auto-repeat: holding Ctrl+è undoes
	-- repeatedly on Windows. Linux consumed the press with no repeat owner, so
	-- the hook swallowed every repeat and the chord fired once (SCL-001,
	-- accented-shortcut-repeat).
	helpers.it("accented-shortcut: each auto-repeat presses the chord again (accented-shortcut-repeat)", function()
		local Accented = fresh()
		local queued, pressed, active = {}, {}, true
		local options = {
			active = function() return active end,
			emulating = function() return false end,
			defer = function(fn) queued[#queued + 1] = fn return true end,
			press = function(combo) pressed[#pressed + 1] = combo return true end,
		}
		for key, port in pairs(ports()) do options[key] = port end
		local consumed, repeat_callback = Accented.on_key({ code = 8, value = 1, mods = { ctrl = true } }, options)
		helpers.assert_eq(consumed, true)
		helpers.assert_type(repeat_callback, "function", "the held chord owns its repeats")
		helpers.assert_eq(repeat_callback({ code = 8, value = 2, mods = { ctrl = true } }), true)
		helpers.assert_eq(repeat_callback({ code = 8, value = 2, mods = { ctrl = true, shift = true } }), true)
		for _, fn in ipairs(queued) do fn() end
		helpers.assert_eq(pressed, { "ctrl+z", "ctrl+z", "ctrl+shift+z" }, "one press per repeat, held modifiers read live")
		helpers.assert_eq(repeat_callback({ code = 3, value = 2, mods = { ctrl = true } }), false,
			"another key's repeat is not its own")
		active = false
		helpers.assert_eq(repeat_callback({ code = 8, value = 2, mods = { ctrl = true } }), false,
			"paused mid-hold: the repeats go to the application")
	end)

	-- Windows registers these chords only when the Ergopti base layer is not
	-- emulated: the emulation decides a chord on its own keys. Linux ran them
	-- before the emulation, so Ctrl on the system layout's é became Ctrl+C in
	-- place of the emulated letter's chord (SCL-002, accented-under-emulation).
	helpers.it("accented-shortcut: the layout emulation owns its chords (accented-under-emulation)", function()
		local Accented = fresh()
		local queued, emulating = {}, true
		local options = {
			active = function() return true end,
			emulating = function() return emulating end,
			defer = function(fn) queued[#queued + 1] = fn return true end,
			press = function() return true end,
		}
		for key, port in pairs(ports()) do options[key] = port end
		helpers.assert_eq(Accented.on_key({ code = 3, value = 1, mods = { ctrl = true } }, options), false,
			"emulated: the emulation decides Ctrl+key")
		helpers.assert_eq(#queued, 0)
		emulating = false
		helpers.assert_eq(Accented.on_key({ code = 3, value = 1, mods = { ctrl = true } }, options), true)
		options.emulating = nil
		helpers.assert_throws(function() Accented.on_key({ code = 3, value = 1, mods = { ctrl = true } }, options) end,
			"a caller that cannot say whether the emulation runs is refused")
	end)

	helpers.it("accented-shortcut: the settings are config.toml's, over the manifest defaults", function()
		local path = os.tmpname()
		local saved = package.loaded["settings.engine.paths"]
		package.loaded["settings.engine.paths"] = { config = function() return path end }
		local ok, err = pcall(function()
			Sandbox.write_bytes(path, "")
			local Accented = fresh()
			local defaults = Accented.settings()
			for _, id in ipairs(Accented.IDS) do
				helpers.assert_eq(defaults[id], {}, id .. ": no letter by default, the layout decides")
			end
			helpers.assert_eq(Accented.set("e_acute", "q"), true)
			helpers.assert_eq(Accented.settings().e_acute, { letter = "q" })
			helpers.assert_eq(Accented.set("e_acute", nil), true)
			helpers.assert_eq(Accented.settings().e_acute, {}, "the default row unsets the letter")
			helpers.assert_eq(Accented.set("e_acute", "Q"), false, "a letter outside a-z is refused")
			local marked = {}
			Accented.mark_config_reads({ shortcuts = { e_acute = { letter = "Q" }, e_grave = { letter = "w" },
				a_grave = { enabled = true, letter = "v" } } },
				function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
			table.sort(marked)
			helpers.assert_eq(marked, { "shortcuts.a_grave.letter", "shortcuts.e_grave.letter" },
				"an outdated letter and the retired switch are left for the cleanup")
		end)
		package.loaded["settings.engine.paths"] = saved
		os.remove(path)
		if not ok then error(err, 0) end
	end)
end)
