--- _shared/tap_hold/engine/keyboards_editor.lua

--- ==============================================================================
--- MODULE: Keyboards Editor Session
--- DESCRIPTION:
--- The page contract of the editor of the keys one keyboard sets apart
--- (tap_hold.toml `[keyboards]`) on Linux and macOS. Windows has none: it names
--- a key's keyboard only once the key is delivered (data/SCHEMA.md). A message
--- changes one thing: the session edits the document, the host writes it and has
--- the running keys read it again, and the page gets the state that results.
---
--- FEATURES & RATIONALE:
--- 1. The file is the state: every answer is read from it again, so the page
---    never shows a change that was not written.
--- 2. The names are judged by the reader's own rules (keyboards.lua) before
---    anything opens or is written: a stale or forged message sets nothing the
---    drivers would refuse.
--- 3. An entry left with nothing to say goes away: the key is the general one
---    again, and nothing dead stays in the file.
--- ==============================================================================

local M = {}

local EditorSession = require("core.ui.engine.editor_session")
local Json = require("core.text.engine.json")
local Keyboards = require("tap_hold.engine.keyboards")
local TableUtil = require("core.text.engine.table_util")

-- The page's identity, read by every host: its folder under _shared/ui/ and its
-- apps.manifest.json key, and the bridge it posts to (host_bridge.js).
M.APP_ID = "keyboards_editor"
M.BRIDGE_NAME = "keyboards_editor_bridge"
-- The page function that takes the state.
M.RECEIVE = "receiveKeyboards"

-- The fields that say what a key's hold is: writing one removes the others.
local HOLD_FIELDS = { modifier = "hold_modifier", layer = "hold_layer" }
-- The longest name a page may give a keyboard, in bytes.
local NAME_MAX = 100

local REQUIRED_PORTS = { "read", "write", "connected", "pick", "label", "holds", "layout", "push" }

local Session = {}
Session.__index = Session

-- One token per window: a message from a page the host replaced is refused.
local _serial = 0





-- =====================================
-- =====================================
-- ======= 1/ What the page sees =======
-- =====================================
-- =====================================

--- Opens one session.
--- @param opts table { platform = string } and the ports, each a function:
---   read() -> the decoded tap_hold.toml; write(what, mutate) -> committed, where
---   mutate(document) edits it in place, then the running keys read it;
---   connected() -> array of { id, name }; pick(target, current, on_picked) ->
---   opened (the shared action picker, whose on_picked(action) gets the file's own
---   name of the action); label(action) -> text; holds() -> array of { kind, id,
---   label }; layout() -> the layout's name and what its keys type, as « My
---   keyboard » has them; push(state) for an answer that comes later; and, on a
---   host that can, hear(on, heard) -> listens for one key and calls heard(name).
--- @return table session
function M.new(opts)
	EditorSession.require_ports(opts, "keyboards editor", "platform", REQUIRED_PORTS)
	_serial = _serial + 1
	return setmetatable({ token = "keyboards-" .. _serial, ports = opts, closed = false, busy = false, ready = false }, Session)
end

--- A key as the page lists it.
--- @param code string
--- @param entry table Its fields in the file.
--- @return table
local function listed_key(self, code, entry)
	local tap = type(entry.tap_action) == "string" and entry.tap_action or ""
	local row = { code = code, native = entry.enabled == false, tap = tap, label = tap ~= "" and self.ports.label(tap) or "" }
	for kind, field in pairs(HOLD_FIELDS) do
		if type(entry[field]) == "string" and entry[field] ~= "" then row.hold = { kind = kind, id = entry[field] } end
	end
	return row
end

--- One keyboard as the page lists it.
local function listed_keyboard(self, id, keyboard, connected)
	local row = { id = id, name = keyboard.name or connected[id] or "", connected = connected[id] ~= nil, keys = {}, chords = {} }
	for _, code in ipairs(TableUtil.sorted_keys(keyboard.keys)) do
		row.keys[#row.keys + 1] = listed_key(self, code, keyboard.keys[code])
	end
	for _, name in ipairs(TableUtil.sorted_keys(keyboard.chords)) do
		local action = keyboard.chords[name]
		row.chords[#row.chords + 1] = { name = name, action = action, label = self.ports.label(action) }
	end
	row.keys, row.chords = Json.array(row.keys), Json.array(row.chords)
	return row
end

--- The keyboards of the file, by id.
local function stored(self)
	return Keyboards.read(self.ports.read(), function(value) return type(value) == "table" end, function() end) or {}
end

--- The state the page receives. Its lists are declared as lists: an empty Lua table is
--- written `{}`, which the page cannot go through (keyboards-editor-empty-lists).
--- @param notice string|nil "saved", or the last part of a refusal's locale key.
--- @return table state
function Session:state(notice)
	local connected, others, listed = {}, {}, stored(self)
	for _, keyboard in ipairs(self.ports.connected()) do
		connected[keyboard.id] = keyboard.name
		if not listed[keyboard.id] then others[#others + 1] = { id = keyboard.id, name = keyboard.name } end
	end
	local rows = {}
	for _, id in ipairs(TableUtil.sorted_keys(listed)) do rows[#rows + 1] = listed_keyboard(self, id, listed[id], connected) end
	local layout, levels = self.ports.layout()
	return { session = self.token, platform = self.ports.platform, keyboards = Json.array(rows), connected = Json.array(others),
		holds = Json.array(self.ports.holds()), layout = layout, levels = levels, notice = notice }
end





-- ====================================
-- ====================================
-- ======= 2/ Changing the file =======
-- ====================================
-- ====================================

--- Changes one keyboard's table and answers with the state that results.
--- @param id string
--- @param change function (keyboard) Edits its table in place.
function Session:commit(id, change)
	local committed = self:run(self.ports.write, Keyboards.SECTION .. "." .. id, function(document)
		local section = document[Keyboards.SECTION] or {}
		document[Keyboards.SECTION] = section
		section[id] = section[id] or {}
		change(section[id], section)
		-- An empty table says nothing, and a file edited line by line cannot hold one.
		if section[id] ~= nil and next(section[id]) == nil then section[id] = nil end
		if next(section) == nil then document[Keyboards.SECTION] = nil end
	end)
	return self:state(committed == true and "saved" or "write_refused")
end

--- The entry of a key in a keyboard's table, created when absent.
local function entry_of(keyboard, code)
	keyboard.keys = keyboard.keys or {}
	keyboard.keys[code] = keyboard.keys[code] or {}
	return keyboard.keys[code]
end

--- Removes a key or a chord, and the table it leaves empty.
local function drop(keyboard, field, name)
	if keyboard[field] == nil then return end
	keyboard[field][name] = nil
	if next(keyboard[field]) == nil then keyboard[field] = nil end
end

--- Removes a key's entry once it says nothing.
local function settle(keyboard, code)
	if next(keyboard.keys[code]) == nil then drop(keyboard, "keys", code) end
end

--- What a message names on a keyboard already listed: a key or a chord.
--- @return table|nil target { id, name, chord = boolean }
local function target_of(self, message)
	if not Keyboards.is_keyboard_id(message.keyboard) or stored(self)[message.keyboard] == nil then return nil end
	local chord = Keyboards.parse_chord(message.key) ~= nil
	if not chord and not Keyboards.is_key(message.key) then return nil end
	return { id = message.keyboard, name = message.key, chord = chord }
end

--- The action a target runs now, "" for none.
local function current_action(self, target)
	local keyboard = stored(self)[target.id] or { keys = {}, chords = {} }
	if target.chord then return keyboard.chords[target.name] or "" end
	return (keyboard.keys[target.name] or {}).tap_action or ""
end

local HANDLERS = {}

--- Lists a connected keyboard, named as it names itself.
function HANDLERS.add(self, message)
	for _, keyboard in ipairs(self.ports.connected()) do
		if keyboard.id == message.keyboard and Keyboards.is_keyboard_id(keyboard.id) and not stored(self)[keyboard.id] then
			return self:commit(keyboard.id, function(entry) entry.name = keyboard.name end)
		end
	end
	return nil
end

--- Forgets a keyboard: its keys are the general ones again.
function HANDLERS.remove(self, message)
	if not Keyboards.is_keyboard_id(message.keyboard) or stored(self)[message.keyboard] == nil then return nil end
	return self:commit(message.keyboard, function(_, section) section[message.keyboard] = nil end)
end

--- Gives a keyboard the user's own name.
function HANDLERS.rename(self, message)
	local name = message.name
	if type(name) ~= "string" or name == "" or #name > NAME_MAX or name:find("%c") then return nil end
	if not Keyboards.is_keyboard_id(message.keyboard) or stored(self)[message.keyboard] == nil then return nil end
	return self:commit(message.keyboard, function(entry) entry.name = name end)
end

--- Opens the action picker for a key or a chord, then sets what it returns.
function HANDLERS.assign(self, message)
	local target = target_of(self, message)
	if target == nil then return nil end
	local opened = self:run(self.ports.pick, target, current_action(self, target), function(action)
		if self.closed or type(action) ~= "string" or action == "" then return false end
		local state = self:commit(target.id, function(keyboard)
			if target.chord then
				keyboard.chords = keyboard.chords or {}
				keyboard.chords[target.name] = action
			else
				local entry = entry_of(keyboard, target.name)
				entry.tap_action, entry.enabled = action, nil
			end
		end)
		self.ports.push(state)
		return state.notice == "saved"
	end)
	if opened ~= true then return self:state("picker_refused") end
	return nil
end

--- Sets what a key does while it is held; no kind takes its hold away.
function HANDLERS.hold(self, message)
	local target = target_of(self, message)
	if target == nil or target.chord then return nil end
	local field = nil
	if message.kind ~= "none" then
		for _, option in ipairs(self.ports.holds()) do
			if option.kind == message.kind and option.id == message.id then field = HOLD_FIELDS[option.kind] end
		end
		if field == nil then return nil end
	end
	return self:commit(target.id, function(keyboard)
		local entry = entry_of(keyboard, target.name)
		for _, other in pairs(HOLD_FIELDS) do entry[other] = nil end
		entry.hold_action, entry.enabled = nil, nil
		if field then entry[field] = message.id end
		settle(keyboard, target.name)
	end)
end

--- Makes a key itself on this keyboard, whatever it does on the others.
function HANDLERS.native(self, message)
	local target = target_of(self, message)
	if target == nil or target.chord then return nil end
	return self:commit(target.id, function(keyboard)
		keyboard.keys = keyboard.keys or {}
		keyboard.keys[target.name] = { enabled = false }
	end)
end

--- Listens for the next key, on a host that hears one the page has no name for: its
--- name comes back in the state as `heard`. The page hears the others itself.
function HANDLERS.listen(self, message)
	if self.ports.hear == nil then return nil end
	self.ports.hear(message.on == true, function(name)
		if self.closed or not (Keyboards.is_key(name) or Keyboards.parse_chord(name)) then return end
		local state = self:state()
		state.heard = name
		self.ports.push(state)
	end)
	return nil
end

--- Gives a key or a chord back to what it does on every keyboard.
function HANDLERS.clear(self, message)
	local target = target_of(self, message)
	if target == nil then return nil end
	return self:commit(target.id, function(keyboard) drop(keyboard, target.chord and "chords" or "keys", target.name) end)
end





-- ==========================
-- ==========================
-- ======= 3/ Session =======
-- ==========================
-- ==========================

EditorSession.extend(Session, HANDLERS)

--- Ends the session: later messages are refused.
function Session:close()
	self.closed = true
	if self.ports.hear then self.ports.hear(false) end
end

--- Opens the editor, or brings forward the one already open.
--- @param window table core/ui/ui/session_window.lua of the driver.
--- @param ports function (owner) -> the ports of the new session.
--- @return boolean opened
function M.open(window, ports) return EditorSession.open(window, M.new, ports) end

return M
