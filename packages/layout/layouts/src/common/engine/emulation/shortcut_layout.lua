--- _shared/layouts/engine/emulation/shortcut_layout.lua

--- ==============================================================================
--- MODULE: Shortcuts of Another Layout (Shared)
--- DESCRIPTION:
--- The [layout] shortcut_layout choice: an emulated layout keeps its own
--- Ctrl, Alt, Win and Cmd chords ("own") or sends those of QWERTY or AZERTY,
--- whatever its keys type. macOS and Linux read it here; Windows has the same
--- in windows/layouts/engine/shortcut_layout.ahk.
---
--- FEATURES & RATIONALE:
--- 1. The keys of each choice are data (_shared/layouts/data/shortcut_layouts.json),
---    one table for the three drivers.
--- 2. Only chords change: no typing layer reads this module.
--- 3. The letter a user picked for an accented key comes first, then the
---    chosen layout's character, then the letter the emulated layout defines.
--- ==============================================================================

local M = {}

--- The choice that leaves every chord to the emulated layout.
M.OWN = "own"

--- The choices in menu order.
M.CHOICES = { M.OWN, "azerty", "qwerty" }

--- Whether a stored value is one of the choices.
--- @param value any
--- @return boolean valid
--- @return string|nil detail Why it is not.
function M.valid(value)
	for _, choice in ipairs(M.CHOICES) do
		if value == choice then return true end
	end
	return false, "the value is not own, azerty or qwerty"
end

--- The chord characters of a choice.
--- @param choice string One of M.CHOICES.
--- @param read function () -> decoded shortcut_layouts.json, called only for another layout's choice.
--- @return table|nil cells KeyboardEvent.code -> character, "" for a chord that keeps the
---   system layout's key; nil while the emulated layout keeps its own chords.
function M.cells(choice, read)
	local valid, detail = M.valid(choice)
	if not valid then error("Unknown shortcut layout " .. tostring(choice) .. ": " .. detail) end
	if choice == M.OWN then return nil end
	local root = read()
	local cells = type(root) == "table" and type(root.layouts) == "table" and root.layouts[choice] or nil
	if type(cells) ~= "table" or next(cells) == nil then
		error("shortcut_layouts.json holds no " .. choice .. " shortcuts")
	end
	return cells
end

--- The chord character of each accented letter: the letter the user picked
--- ([shortcuts]), else the layout's own letter for it. A key with neither is
--- absent and keeps the layout's Command level.
--- @param choices table id -> { letter = string|nil } (nil: unset).
--- @param letters table id -> the accented letter (è, ê, é, à, ★).
--- @param layout_letters table|nil id -> the letter the layout defines, for a
---   layout of the Ergopti family.
--- @return table accented letter -> chord letter.
--- @return table picked accented letter -> true for a letter the user picked, which
---   the shortcuts of another layout never replace.
function M.accented_choices(choices, letters, layout_letters)
	if type(choices) ~= "table" or type(letters) ~= "table" then
		error("The accented shortcuts need the choices and their letters.")
	end
	if layout_letters ~= nil and type(layout_letters) ~= "table" then
		error("The layout's accented shortcut letters are a table.")
	end
	local accented, picked = {}, {}
	for id, letter in pairs(letters) do
		local choice = choices[id]
		if type(choice) ~= "table" or (choice.letter ~= nil and type(choice.letter) ~= "string") then
			error("The accented shortcut " .. tostring(id) .. " has no resolved choice.")
		end
		accented[letter] = choice.letter or (layout_letters and layout_letters[id]) or nil
		if choice.letter ~= nil then picked[letter] = true end
	end
	return accented, picked
end

return M
