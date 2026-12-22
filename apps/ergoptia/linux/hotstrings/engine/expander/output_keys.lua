--- hotstrings/engine/expander/output_keys.lua

--- ==============================================================================
--- MODULE: Output Keys (Linux)
--- DESCRIPTION:
--- The keys an output presses between its texts: a named key, a template's
--- shortcut, the Left arrows of a cursor mark, and the chord an application takes
--- as a line break. The injector owns the transaction and the waits; it hands its
--- checked emitter in, so a refused key still fails the whole output.
--- ==============================================================================

local EvdevCodes = require("platform.input.evdev_codes")
local InsertionPolicy = require("hotstrings.engine.matcher.insertion_policy")

local M = {}

local DOWN, UP = 1, 0

-- The Left arrow, from the control-key names (one source for the code): the
-- tone actions re-select the text they typed with Shift+Left.
for code, name in pairs(EvdevCodes.CONTROL_NAME_OF) do
	if name == "left" then M.KEY_LEFT = code end
end
if not M.KEY_LEFT then error("platform.input.evdev_codes names no Left arrow") end

-- The modifier held with Enter to type a line break, by its policy name.
local BREAK_MODIFIER_CODES = {
	shift = EvdevCodes.KEY_LEFTSHIFT, alt = EvdevCodes.KEY_LEFTALT, ctrl = EvdevCodes.KEY_LEFTCTRL,
}

--- Presses a key with its modifiers held.
--- @param emit function fn(tx, code, value, label), which raises on a refusal.
--- @param tx table Output transaction.
--- @param mods table Modifier codes, in the order they go down.
--- @param key integer
local function press_chord(emit, tx, mods, key)
	for _, code in ipairs(mods) do emit(tx, code, DOWN, "output modifier down") end
	emit(tx, key, DOWN, "output key down")
	emit(tx, key, UP, "output key up")
	for index = #mods, 1, -1 do emit(tx, mods[index], UP, "output modifier up") end
end

--- Presses one key of a parsed output, or one atom of a template.
--- @param emit function
--- @param tx table
--- @param key table { chord } | { left = count } | { entry, count }.
function M.press(emit, tx, key)
	if key.chord then return press_chord(emit, tx, key.chord.mods, key.chord.key) end
	local code, count = M.KEY_LEFT, key.left
	if key.entry then code, count = key.entry.linux, key.count end
	for _ = 1, count do press_chord(emit, tx, {}, code) end
end

--- Presses the chord of one line break.
--- @param emit function
--- @param tx table
--- @param chord string A key of InsertionPolicy.BREAK_MODIFIERS.
function M.line_break(emit, tx, chord)
	local modifier = BREAK_MODIFIER_CODES[InsertionPolicy.BREAK_MODIFIERS[chord]]
	press_chord(emit, tx, modifier and { modifier } or {}, EvdevCodes.KEY_ENTER)
end

--- The parts of a template segment for InsertionPolicy.plan, and the terminator that
--- ends it, which is typed after everything else.
--- @param atoms table Atoms of a rendered template.
--- @return table parts
--- @return string|nil terminator
function M.template_parts(atoms)
	local parts, terminator = {}, nil
	for index, atom in ipairs(atoms) do
		if atom.text then
			parts[#parts + 1] = { text = atom.text }
		elseif atom.line_break then
			parts[#parts + 1] = { line_break = true }
		elseif atom.terminator and index == #atoms then
			terminator = atom.terminator
		else
			parts[#parts + 1] = { key = atom }
		end
	end
	return parts, terminator
end

return M
