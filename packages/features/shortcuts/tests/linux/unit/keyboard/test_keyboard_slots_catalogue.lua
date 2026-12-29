--- tests/unit/shortcuts/keyboard/test_keyboard_slots_catalogue.lua

--- ==============================================================================
--- MODULE: Keyboard Slots, Names, Catalogue And Physical Keys (Linux)
--- DESCRIPTION:
--- What the menu shows for a slot and a group, which slots each group offers,
--- what a broken key catalogue answers, how a physical press is named and how
--- a chord is recorded.
--- ==============================================================================

local helpers = require("tests.helpers")
local logged = require("tests.support.logger_capture")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local Writer = require("core.text.engine.toml_codec.writer")
local Paths = require("core.fs.engine.paths")

local CATALOGUE = "shortcuts/data/actions/modifier_chords.json"
local GROUPS = { "primary_", "primary_shift_", "alt_", "meta_" }

--- Runs a body over a fresh module with no stored assignment.
--- @param body function Receives (Shortcuts, seen).
local function with_module(body)
	local path = os.tmpname()
	os.remove(path)
	local restore = helpers.keep_loaded({ "shortcuts.engine.keyboard_shortcuts", "settings.engine.paths",
		"gestures.engine.manager" })
	package.loaded["settings.engine.paths"] = { config = function() return path end }
	package.loaded["gestures.engine.manager"] = {
		is_assignable = function(id) return id == "none" or id == "select_line" end,
		execute_action = function() end,
	}
	package.loaded["shortcuts.engine.keyboard_shortcuts"] = nil
	local shared = Paths.shared
	local ok, err = pcall(function() body(require("shortcuts.engine.keyboard_shortcuts"), { path = path }) end)
	Paths.shared = shared
	restore()
	os.remove(path)
	os.remove(path .. ".tmp")
	if not ok then error(err, 0) end
end

--- The lines of one level.
local function of_level(lines, level)
	local out = {}
	for _, line in ipairs(lines) do
		if line:sub(1, #level + 1) == level .. " " then out[#out + 1] = line end
	end
	return out
end

local function group(Shortcuts, prefix)
	for _, entry in ipairs(Shortcuts.SLOT_GROUPS) do
		if entry.prefix == prefix then return entry end
	end
end

helpers.describe("keyboard slots: names", function()
	helpers.it("keyboard-slots: a slot reads as the keys to press", function()
		with_module(function(Shortcuts)
			local expected = { primary_shift_p = "Ctrl + Maj + P", alt_period = "Alt + .", meta_comma = "Super + ,",
				meta_space = "Super + Espace", meta_enter = "Super + Entrée", primary_a = "Ctrl + A",
				meta_star = "Super + ★", primary_zz = "Ctrl + Zz", junk = "junk",
				physical_ctrl_alt_KeyA = "Ctrl + Alt + A" }
			for slot, label in pairs(expected) do
				helpers.assert_eq(Shortcuts.get_slot_label(slot), label, slot)
			end
			local reason = require("core.i18n.engine.i18n").get("menu.shortcuts.keyboard.star_slot_reason.source_missing")
			helpers.assert_eq(Shortcuts.get_slot_label("meta_star", "source_missing"), "Super + ★ (" .. reason .. ")")
		end)
	end)

	helpers.it("keyboard-slots: a key named by the catalogue takes its own label only", function()
		with_module(function(Shortcuts)
			Paths.shared = (function(real)
				local list = os.tmpname()
				Sandbox.write_bytes(list, '{"keys":[{"id":"zz","label":"Zed"},{"id":"qq","label":"Cue"}]}')
				return function(rel) if rel == CATALOGUE then return list end return real(rel) end
			end)(Paths.shared)
			helpers.assert_eq(Shortcuts.get_slot_label("primary_zz"), "Ctrl + Zed")
			helpers.assert_eq(Shortcuts.get_slot_label("primary_qq"), "Ctrl + Cue")
			helpers.assert_eq(Shortcuts.get_slot_label("primary_kk"), "Ctrl + Kk")
		end)
	end)

	helpers.it("keyboard-slots: each group has its heading, its add row and its own slots", function()
		with_module(function(Shortcuts)
			local headings = { primary_ = "Raccourcis Ctrl", primary_shift_ = "Raccourcis Ctrl + Maj",
				alt_ = "Raccourcis Alt", meta_ = "Raccourcis Super" }
			local adds = { primary_ = "menu.shortcuts.ctrl_add", primary_shift_ = "menu.shortcuts.ctrl_shift_add",
				alt_ = "menu.shortcuts.alt_add", meta_ = "menu.shortcuts.super_add" }
			local translate = require("core.i18n.engine.i18n").get
			for _, prefix in ipairs(GROUPS) do
				helpers.assert_eq(Shortcuts.get_group_label(group(Shortcuts, prefix)), headings[prefix])
				local add = group(Shortcuts, prefix).add_key
				helpers.assert_eq(add, adds[prefix])
				helpers.assert_true(translate(add) ~= add, "the add row is translated")
				local slots = Shortcuts.available_slots(prefix)
				local star = prefix == "meta_"
				helpers.assert_eq(#slots, star and 41 or 40, prefix)
				helpers.assert_eq(slots[1], prefix .. "a")
				helpers.assert_eq(slots[40], prefix .. "comma")
				helpers.assert_eq(slots[41], star and "meta_star" or nil)
			end
		end)
	end)
end)

helpers.describe("keyboard slots: a broken key catalogue", function()
	local function broken(content, expected)
		with_module(function(Shortcuts)
			local list = os.tmpname()
			if content then Sandbox.write_bytes(list, content) else os.remove(list) end
			local real = Paths.shared
			local lookups = 0
			Paths.shared = function(rel)
				if rel ~= CATALOGUE then return real(rel) end
				lookups = lookups + 1
				if content == false then return nil end
				return list
			end
			local first, second
			local lines = logged(function()
				first = Shortcuts.available_slots("primary_")
				second = Shortcuts.available_slots("meta_")
			end)
			os.remove(list)
			helpers.assert_eq(first, {}, expected)
			helpers.assert_eq(second, {}, "no ★ row without any key")
			helpers.assert_eq(lookups, 1, "reported once, not read on every rebuild")
			local errors = of_level(lines, "error")
			helpers.assert_eq(#errors, 1, expected)
			helpers.assert_true(errors[1]:find(expected, 1, true) ~= nil, errors[1])
			helpers.assert_eq(Shortcuts.get_slot_label("primary_shift_q"), "Ctrl + Maj + Q")
		end)
	end

	helpers.it("keyboard-slots: a catalogue that cannot be located, read or parsed offers nothing", function()
		broken(false, "Cannot locate the shared tree")
		broken(nil, "was not completely read")
		broken("not json", "is malformed")
		broken('{"keys":3}', "is malformed")
		broken("3", "is malformed")
	end)

	helpers.it("keyboard-slots: a catalogue the publication refuses still lists its keys", function()
		with_module(function(Shortcuts)
			local list = os.tmpname()
			Sandbox.write_bytes(list, '{"keys":[{"id":7}]}')
			local real = Paths.shared
			Paths.shared = function(rel) if rel == CATALOGUE then return list end return real(rel) end
			local slots
			local lines = logged(function() slots = Shortcuts.available_slots("primary_") end)
			os.remove(list)
			helpers.assert_eq(slots, {}, "an id that is not a text makes no slot")
			helpers.assert_eq(#of_level(lines, "error"), 1)
			helpers.assert_eq(Shortcuts.published_binding_catalogue(), nil)
		end)
	end)

	helpers.it("keyboard-slots: the read catalogue is read once and published", function()
		with_module(function(Shortcuts)
			local real, reads = Writer.read_classified, 0
			local shared = Paths.shared(CATALOGUE)
			Writer.read_classified = function(path, ...)
				if path == shared then reads = reads + 1 end
				return real(path, ...)
			end
			Shortcuts.available_slots("primary_")
			Shortcuts.available_slots("alt_")
			Writer.read_classified = real
			helpers.assert_eq(reads, 1)
			Shortcuts.physical_native_code("physical_ctrl_alt_KeyA")
			helpers.assert_not_nil(Shortcuts.published_binding_catalogue())
			Shortcuts._reset()
			helpers.assert_eq(Shortcuts.published_binding_catalogue(), nil, "a reset withdraws the publication")
		end)
	end)
end)

helpers.describe("keyboard slots: physical presses", function()
	local function press(mods, extra)
		local detail = { physical = true, code = 30, mods = mods }
		for key, value in pairs(extra or {}) do detail[key] = value end
		return detail
	end

	helpers.it("keyboard-slots: names the physical key with its modifiers", function()
		with_module(function(Shortcuts)
			helpers.assert_eq(Shortcuts.physical_slot(press({ ctrl = true })), "physical_ctrl_KeyA")
			helpers.assert_eq(Shortcuts.physical_slot(press({ alt = true })), "physical_alt_KeyA")
			helpers.assert_eq(Shortcuts.physical_slot(press({ meta = true, shift = true })), "physical_shift_super_KeyA")
			helpers.assert_eq(Shortcuts.physical_slot(press({ ctrl = true, alt = false })), "physical_ctrl_KeyA")
			helpers.assert_eq(Shortcuts.physical_code(30), "KeyA")
			helpers.assert_eq(Shortcuts.physical_native_code("physical_ctrl_alt_KeyA"), 30)
			helpers.assert_eq(Shortcuts.collision_identity("P"), "p")
			helpers.assert_eq(Shortcuts.collision_identity(" "), "space")
			helpers.assert_eq(Shortcuts.collision_identity("\r"), "enter")
			helpers.assert_eq(Shortcuts.collision_identity(""), nil)
			helpers.assert_eq(Shortcuts.collision_identity(nil), nil)
		end)
	end)

	helpers.it("keyboard-slots: AltGr, Fn, injected keys and malformed reports have no slot", function()
		with_module(function(Shortcuts)
			local refused = {
				["not a table"] = false,
				["injected"] = { code = 30, mods = { ctrl = true } },
				["no modifiers"] = { physical = true, code = 30 },
				["AltGr"] = press({ ctrl = true, altgr = true }),
				["Fn"] = press({ ctrl = true, fn = true }),
				["unlisted key"] = press({ ctrl = true }, { code = 100000 }),
			}
			for _, name in ipairs({ "ctrl", "alt", "shift", "meta" }) do
				local mods = { ctrl = true, alt = true }
				mods[name] = 1
				refused[name .. " not a boolean"] = press(mods)
			end
			for name, detail in pairs(refused) do
				helpers.assert_eq(Shortcuts.physical_slot(detail or "key"), nil, name)
			end
		end)
	end)

	helpers.it("keyboard-slots: the physical registry is refused when it is not the shipped one", function()
		with_module(function(Shortcuts)
			local real = Writer.read_classified
			Writer.read_classified = function() return "{}", "error" end
			local ran, err = pcall(Shortcuts.physical_code, 30)
			Writer.read_classified = real
			helpers.assert_eq(ran, false)
			helpers.assert_true(tostring(err):find("not completely read", 1, true) ~= nil, tostring(err))
			local Slots = require("shortcuts.engine.physical_slots")
			local constructor = Slots.new
			Slots.new = function(...) return constructor(...) end
			ran, err = pcall(Shortcuts.physical_code, 30)
			Slots.new = constructor
			helpers.assert_eq(ran, false, "a replaced constructor is not trusted")
			helpers.assert_true(tostring(err):find("constructor ownership changed", 1, true) ~= nil, tostring(err))
		end)
	end)
end)

helpers.describe("keyboard slots: the recorded chord name", function()
	helpers.it("keyboard-slots: the modifiers are named in one fixed order", function()
		with_module(function(Shortcuts)
			helpers.assert_eq(Shortcuts.chord_name({ key = "p",
				mods = { shift = true, meta = true, ctrl = true, alt = true } }), "Ctrl+Alt+Super+Maj+p")
			helpers.assert_eq(Shortcuts.chord_name({ key = "p", mods = { shift = true } }), "Maj+p")
			helpers.assert_eq(Shortcuts.chord_name({ key = "p", mods = {} }), nil)
			helpers.assert_eq(Shortcuts.chord_name({ key = "p" }), nil)
			helpers.assert_eq(Shortcuts.chord_name({ mods = { ctrl = true } }), nil)
			helpers.assert_eq(Shortcuts.chord_name(nil), nil)
		end)
	end)
end)
