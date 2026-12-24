--- _shared/tests/lua/layouts/xkb/xkb_layout_builder.lua

--- ==============================================================================
--- MODULE: Small Layouts for the XKB Converter Contracts
--- DESCRIPTION:
--- Builds the canonical form of a layout of a few keys, and the injected tables a
--- conversion needs, so that a contract states one rule on one key. The key of code
--- N is <AC0N>, keyMap 0 is the resting one, and keyMaps 1 to 6 are selected in the
--- order of the XKB levels 2 to 7 (Caps, Shift, Shift+Caps, Cmd, AltGr, Shift+AltGr).
--- ==============================================================================

local M = {}

local SET = "main"

--- The selectors of keyMaps 1 to 6, in the order of the XKB levels 2 to 7.
local function standard_selects()
	local selects = {}
	for index, required in ipairs({
		{ "caps" }, { "shift" }, { "shift", "caps" }, { "command" }, { "option" }, { "shift", "option" },
	}) do
		selects[index] = { index = index, modifiers = { { required = required, optional = {} } } }
	end
	return selects
end

--- The keyMaps of { [index] = { [code] = "text" | { "action id" }, base = index } }, in index order.
local function key_maps(maps)
	local indices, out = {}, {}
	for index in pairs(maps) do indices[#indices + 1] = index end
	table.sort(indices)
	for _, index in ipairs(indices) do
		local codes, keys = {}, {}
		for code in pairs(maps[index]) do if code ~= "base" then codes[#codes + 1] = code end end
		table.sort(codes)
		for _, code in ipairs(codes) do
			local value = maps[index][code]
			keys[#keys + 1] = type(value) == "table" and { code = code, action = value[1] } or { code = code, output = value }
		end
		local base = maps[index].base
		out[#out + 1] = { index = index, keys = keys, base = base and { set = SET, index = base } or nil }
	end
	return out
end

--- @param spec table { maps, actions = { { id, { state, output =, next = }... } }, terminators = { state = text }, selects }
--- @return table canonical The schema-1 form of the layout.
function M.layout(spec)
	local actions, terminators = {}, {}
	for _, action in ipairs(spec.actions or {}) do
		local whens = {}
		for position = 2, #action do
			local when = action[position]
			whens[#whens + 1] = { state = when[1], output = when.output, next = when.next }
		end
		actions[#actions + 1] = { id = action[1], whens = whens }
	end
	for state, output in pairs(spec.terminators or {}) do
		terminators[#terminators + 1] = { state = state, output = output }
	end
	return {
		schema = 1, name = "Small", map_set = SET, default_index = 0,
		selects = spec.selects or standard_selects(),
		key_map_sets = { { id = SET, key_maps = key_maps(spec.maps) } },
		actions = actions, terminators = terminators,
	}
end

--- The XKB name of the key of one code.
function M.key_name(code) return string.format("AC%02d", code) end

--- Keycode pairs of the codes 1 to `count`.
function M.keycodes(count)
	local list = {}
	for code = 1, count do list[code] = { M.key_name(code), code } end
	return list
end

--- A symbols template with one line per key.
function M.template(keycodes)
	local lines = { 'xkb_symbols "old" {', '\tname[Group1]= "Old";' }
	for _, key in ipairs(keycodes) do lines[#lines + 1] = "\tkey <" .. key[1] .. "> { [ x ] };" end
	lines[#lines + 1] = '\tinclude "level3(ralt_switch)"'
	lines[#lines + 1] = "};"
	return table.concat(lines, "\n") .. "\n"
end

--- Keysym names of the characters the small layouts type: XKB's own.
function M.keysyms()
	local names = {
		["^"] = "asciicircum", ["~"] = "asciitilde", [" "] = "space", ["&"] = "ampersand",
		["\226\133\157"] = "fiveeighths", ["\226\133\154"] = "fivesixths",
	}
	for byte = ("a"):byte(), ("z"):byte() do
		names[string.char(byte)] = string.char(byte)
		names[string.char(byte):upper()] = string.char(byte):upper()
	end
	for digit = 0, 9 do names[tostring(digit)] = tostring(digit) end
	return names
end

--- Conversion options for a layout of `count` keys.
--- @param count number
--- @param changes table|nil Options replacing or completing the defaults.
function M.options(count, changes)
	local options = {
		keycodes = M.keycodes(count), keysyms = M.keysyms(), layout_id = "small", display_name = "Small",
		locale_extended_prefixes = {},
	}
	for name, value in pairs(changes or {}) do options[name] = value end
	options.template = options.template or M.template(options.keycodes)
	return options
end

--- Writes the key types' real names, which the converter owns, over SEVEN_TYPE and ELEVEN_TYPE.
function M.named(text)
	local plan = require("layouts.engine.composer.xkb_converter").level_plan
	local eleven = plan({ keys = { { xkb = "RCTL", keysym = "ISO_Level5_Shift" } } }).name
	return (text:gsub("ELEVEN_TYPE", eleven):gsub("SEVEN_TYPE", plan(nil).name))
end

--- The keysyms a converted symbols file gives a key, comma-joined.
function M.levels(symbols_text, key)
	return symbols_text:match("key <" .. key .. "> { type%[group1%] = \"[^\"]*\", %[([^%]]*)%] };")
end

--- The characters shown in the comment of a key's line.
function M.comment(symbols_text, key)
	return symbols_text:match("key <" .. key .. "> [^\n]- }; // ([^\n]*)")
end

--- Whether a refused call names its reason: the error is the converter's own, not a crash.
function M.refusal(fn, ...)
	local ok, err = pcall(fn, ...)
	if ok or type(err) ~= "table" then return nil end
	return err.keylayout_error
end

return M
