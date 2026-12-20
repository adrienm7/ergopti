--- hotstrings/engine/template/keys.lua

--- ==============================================================================
--- MODULE: Template Key Names (macOS)
--- DESCRIPTION:
--- Turns the portable chord a template renders (`{ key = "cmd+shift+left" }`,
--- modifiers already resolved for macOS) into the modifier list and the key name
--- Hammerspoon presses. The non-printable names come from the shared send-input
--- vocabulary (`shortcuts/data/actions/send_keys.json`, its `hs` column), the
--- printable ones are the character itself.
---
--- FEATURES & RATIONALE:
--- 1. One vocabulary: the same table the `send_key` action and the hotstring
---    output tokens read, so a key name means the same thing everywhere.
--- 2. Fail fast: a key macOS has no name for (`f21`..`f24`) is refused when the
---    entry loads (`supported`), never skipped when the chord is pressed.
--- 3. Pure: no hs.* call, the vocabulary is passed in.
--- ==============================================================================

local M = {}

--- The modifiers the renderer can leave on macOS (`mod`, `super` and `cmd` are
--- already `cmd`), as Hammerspoon names them (a set: the names are the values).
local MODIFIERS = { ctrl = true, alt = true, shift = true, cmd = true }

--- Printable keys the registry names by word, as the character they type.
local PUNCTUATION = {
	minus = "-", equal = "=", comma = ",", period = ".", slash = "/", backslash = "\\",
	semicolon = ";", quote = "'", bracket_left = "[", bracket_right = "]", backquote = "`",
}

--- Indexes a decoded send-input vocabulary by key id and alias.
--- @param vocabulary table The decoded `send_keys.json`.
--- @return table index key id or alias -> Hammerspoon key name
local function index_vocabulary(vocabulary)
	assert(type(vocabulary) == "table" and type(vocabulary.keys) == "table", "the send-input vocabulary is unreadable")
	local index = {}
	for _, key in ipairs(vocabulary.keys) do
		index[key.id] = key.hs
		for _, alias in ipairs(key.aliases or {}) do index[alias] = key.hs end
	end
	return index
end

--- Builds the resolver over a vocabulary.
--- @param vocabulary table The decoded `send_keys.json`.
--- @return table keys { key_name, supported, resolve }
function M.new(vocabulary)
	local named = index_vocabulary(vocabulary)
	local keys = {}

	--- The Hammerspoon name of a registry key id.
	--- @param id string A key id of the template registry (`a`, `f5`, `page_up`, `minus`).
	--- @return string|nil name nil when macOS has no name for the key.
	function keys.key_name(id)
		if named[id] then return named[id] end
		if PUNCTUATION[id] then return PUNCTUATION[id] end
		if id:match("^[a-z]$") or id:match("^[0-9]$") then return id end
		return nil
	end

	--- Whether macOS can press a registry key id.
	--- @param id string
	--- @return boolean
	function keys.supported(id)
		return keys.key_name(id) ~= nil
	end

	--- Resolves a rendered chord.
	--- @param chord string Portable chord, `ctrl+alt+shift+cmd` in that order then the key.
	--- @return table|nil resolved { modifiers = { "cmd", ... }, key = "v" }
	--- @return string|nil reason "bad_key" when a part is unknown.
	function keys.resolve(chord)
		local parts = {}
		for part in chord:gmatch("[^+]+") do parts[#parts + 1] = part end
		local key = table.remove(parts)
		local name = key and keys.key_name(key)
		if not name then return nil, "bad_key" end
		local modifiers = {}
		for _, part in ipairs(parts) do
			if not MODIFIERS[part] then return nil, "bad_key" end
			modifiers[#modifiers + 1] = part
		end
		return { modifiers = modifiers, key = name }
	end

	return keys
end

return M
