--- _shared/tests/lua/platform/keycodes_key_names_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Key Names Behaviour
--- DESCRIPTION:
--- Pins the shared key naming API over a translator that brackets the locale key
--- it receives: exact joins, platform choice, lookups, and the exact error raised
--- at the caller for each refusal.
--- ==============================================================================

--- Answers every locale key with that key in brackets; the numpad template
--- holds its placeholder.
--- @param key string Locale key.
--- @return string
local function translate(key)
	if key == "key_name.numpad" then return "Pad {1}" end
	return "[" .. key:gsub("^key_name%.", "") .. "]"
end

--- The ids, aliases, locale keys and glyphs.
local function lookup_cases(helpers, KeyNames, refuses)
	helpers.describe("key names: lookup", function()
		helpers.it("resolves ids and aliases without regard to case", function()
			helpers.assert_eq(KeyNames.canonical("Left_Ctrl"), "left_ctrl")
			helpers.assert_eq(KeyNames.canonical("LCTRL"), "left_ctrl")
			helpers.assert_eq(KeyNames.canonical("unknown"), nil)
			helpers.assert_eq(KeyNames.canonical(12), nil)
			helpers.assert_eq(KeyNames.canonical(nil), nil)
		end)

		helpers.it("gives the locale key of each platform", function()
			helpers.assert_eq(KeyNames.i18n("cmd", "windows"), "key_name.win")
			helpers.assert_eq(KeyNames.i18n("cmd", "macos"), "key_name.cmd")
			helpers.assert_eq(KeyNames.i18n("command", "linux"), "key_name.super")
			refuses("key names: unknown platform beos", "i18n", "cmd", "beos")
			refuses("key names: unknown key nope", "i18n", "nope", "linux")
		end)

		helpers.it("lists every id and alias in order", function()
			local ids, aliases = KeyNames.ids(), KeyNames.aliases()
			helpers.assert_eq({ ids[1], ids[2], ids[#ids] }, { "alt", "alt_gr", "win" })
			helpers.assert_eq({ aliases[1], aliases[2], aliases[#aliases] }, { "altgr", "arrowdown", "spacebar" })
			for index = 2, #ids do helpers.assert_true(ids[index - 1] < ids[index], ids[index]) end
			for index = 2, #aliases do helpers.assert_true(aliases[index - 1] < aliases[index], aliases[index]) end
		end)

		helpers.it("knows which keys have a macOS glyph", function()
			helpers.assert_eq(KeyNames.has_macos_symbol("Command"), true)
			helpers.assert_eq(KeyNames.has_macos_symbol("fn"), false)
			helpers.assert_eq(KeyNames.has_macos_symbol("nope"), false)
			helpers.assert_eq(KeyNames.macos_symbol("control"), "⌃")
			refuses("key names: no macOS symbol for fn", "macos_symbol", "fn")
			refuses("key names: no macOS symbol for nope", "macos_symbol", "nope")
		end)
	end)
end

--- The labels of keys, combinations and chords.
local function label_cases(helpers, KeyNames, refuses)
	helpers.describe("key names: labels", function()
		helpers.it("translates one key and refuses a missing text", function()
			helpers.assert_eq(KeyNames.label("alt", "macos", translate), "[option]")
			refuses("key names: a label needs a translate function", "label", "alt", "macos", "text")
			for _, text in ipairs({ "", false, 3 }) do
				refuses("key names: key_name.alt has no text", "label", "alt", "linux", function() return text end)
			end
		end)

		helpers.it("joins a combination in the order written", function()
			helpers.assert_eq(KeyNames.combo_label("shift + ctrl", "linux", translate), "[shift] + [ctrl]")
			helpers.assert_eq(KeyNames.combo_label("tab", "linux", translate), "[tab]")
			refuses("key names: a combination must be a string", "combo_label", { "ctrl" }, "linux", translate)
			refuses("key names: an empty combination has no name", "combo_label", " + ", "linux", translate)
		end)

		helpers.it("joins a modifier set and refuses an empty one", function()
			helpers.assert_eq(KeyNames.modifiers_label({ "shift", "alt" }, "macos", translate), "[shift] + [option]")
			refuses("key names: a modifier set must not be empty", "modifiers_label", {}, "macos", translate)
			refuses("key names: a modifier set must not be empty", "modifiers_label", "shift", "macos", translate)
		end)

		helpers.it("puts the glyphs before the names on macOS only, all or none", function()
			helpers.assert_eq(KeyNames.modifiers_heading({ "control", "alt" }, "macos", translate), "⌃⌥ [ctrl] + [option]")
			helpers.assert_eq(KeyNames.modifiers_heading({ "ctrl", "alt" }, "windows", translate), "[ctrl] + [alt]")
			helpers.assert_eq(KeyNames.modifiers_heading({ "ctrl", "fn" }, "macos", translate), "[ctrl] + [fn]")
		end)

		helpers.it("names a chord by its key name before its legend", function()
			helpers.assert_eq(KeyNames.chord_label({ "ctrl", "shift" }, { key_name = "enter", label = "X" }, "linux", translate),
				"[ctrl] + [shift] + [enter]")
			helpers.assert_eq(KeyNames.chord_label({ "ctrl" }, { label = "A" }, "linux", translate), "[ctrl] + A")
			refuses("key names: a chord needs its key", "chord_label", { "ctrl" }, "A", "linux", translate)
			for _, label in ipairs({ "", 5, false }) do
				refuses("key names: the chord key k has neither key_name nor label", "chord_label", { "ctrl" },
					{ id = "k", label = label }, "linux", translate)
			end
		end)
	end)
end

--- The filled templates and the physical positions.
local function position_cases(helpers, KeyNames, refuses)
	helpers.describe("key names: templates", function()
		helpers.it("fills the placeholder with the value taken literally", function()
			helpers.assert_eq(KeyNames.fill("row", "50%1", function() return "Add {1}, then {1}" end), "Add 50%1, then 50%1")
			helpers.assert_eq(select("#", KeyNames.fill("row", "x", function() return "{1}" end)), 1)
			helpers.assert_eq(KeyNames.fill("row", "x", function(key) return key end), "row")
		end)

		helpers.it("refuses a missing value or a template without placeholder", function()
			for _, value in ipairs({ "", 4, false }) do
				refuses("key names: row needs a value", "fill", "row", value, translate)
			end
			refuses("key names: row does not hold {1}", "fill", "row", "x", function() return "Add 1" end)
			refuses("key names: row does not hold {1}", "fill", "row", "x", function() return 5 end)
		end)
	end)

	helpers.describe("key names: physical positions", function()
		--- @param code string W3C code.
		--- @return string
		local function physical(code) return KeyNames.physical_label(code, "linux", translate) end

		helpers.it("prints letters, digits, function keys and legends as written", function()
			for code, text in pairs({ KeyQ = "Q", Digit0 = "0", F1 = "F1", F24 = "F24", Minus = "-", IntlBackslash = "<",
				PageUp = "[page_up]", ContextMenu = "[context_menu]" }) do
				helpers.assert_eq(physical(code), text)
			end
		end)

		helpers.it("wraps numpad positions in the template", function()
			for code, text in pairs({ Numpad0 = "Pad 0", NumpadAdd = "Pad +", NumpadEnter = "Pad [enter]" }) do
				helpers.assert_eq(physical(code), text)
			end
			helpers.assert_eq(select("#", physical("Numpad0")), 1)
			helpers.assert_eq(KeyNames.physical_label("Numpad7", "linux", function() return "{1} pad" end), "7 pad")
			-- A value holding a gsub escape stays literal.
			helpers.assert_eq(KeyNames.physical_label("NumpadEnter", "linux", function(key)
				return key == "key_name.numpad" and "Pad {1}" or "100%1"
			end), "Pad 100%1")
		end)

		helpers.it("shows the dotted key when the numpad template is missing", function()
			helpers.assert_eq(KeyNames.physical_label("Numpad7", "linux", function(key) return key end), "key_name.numpad 7")
		end)

		helpers.it("refuses a code it cannot name and a template without placeholder", function()
			refuses("key names: a physical code must be a string", "physical_label", 30, "linux", translate)
			for _, code in ipairs({ "Keya", "KeyAB", "Digit12", "F123", "XF1", "Numpad12", "NumpadNope", "Nope" }) do
				refuses("key names: no name for the physical key " .. code, "physical_label", code, "linux", translate)
			end
			for _, template in ipairs({ "Pad 1", false }) do
				refuses("key names: key_name.numpad does not hold {1}", "physical_label", "Numpad7", "linux",
					function() return template end)
			end
		end)
	end)
end

return function(helpers)
	local KeyNames = require("platform.input.keycodes.key_names")
	local unpack_values = table.unpack or unpack

	--- Asserts the exact message, raised at this file's line rather than inside the
	--- module, so the report names the call at fault.
	--- @param message string Expected message without its position.
	--- @param name string Function of the module.
	--- @param ... any Its arguments.
	local function refuses(message, name, ...)
		local args, count = { ... }, select("#", ...)
		local ok, err = pcall(function()
			local result = KeyNames[name](unpack_values(args, 1, count))
			return result
		end)
		helpers.assert_eq(ok, false, name .. " must refuse")
		local position, text = tostring(err):match("^(.-:%d+): (.*)$")
		helpers.assert_eq(text, message)
		helpers.assert_true(position:find("keycodes_key_names_behaviour_contract.lua", 1, true) ~= nil, "raised at " .. position)
	end

	lookup_cases(helpers, KeyNames, refuses)
	label_cases(helpers, KeyNames, refuses)
	position_cases(helpers, KeyNames, refuses)
end
