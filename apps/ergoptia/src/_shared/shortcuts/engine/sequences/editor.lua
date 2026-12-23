--- _shared/shortcuts/engine/sequences/editor.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Editor Session
--- DESCRIPTION:
--- The page contract of the double-tap and sequence editor
--- (_shared/ui/shortcut_sequences_editor) on macOS and Linux; the Windows host
--- ports it (windows/shortcuts/ui/sequences_editor.ahk). A message changes one
--- thing: the session turns it into rows of config.toml, the host writes them
--- and has the running shortcuts read them again, and the page gets the state
--- that results.
---
--- FEATURES & RATIONALE:
--- 1. The file is the state: every answer is read from it again, so the page
---    never shows a change that was not written.
--- 2. Sparse rows, as every setting is stored: a value equal to its default
---    deletes the row. "none" is written to switch off a trigger the manifest
---    binds, whose row would otherwise come back.
--- 3. A trigger is judged here by the driver's own check before any picker
---    opens: a stale or forged message binds nothing the driver would refuse.
--- 4. While the page records keys the running shortcuts are suspended, and the
---    end of the session always resumes them.
--- ==============================================================================

local Config = require("shortcuts.engine.sequences.config")
local Engine = require("shortcuts.engine.sequences.engine")
local Grammar = require("shortcuts.engine.sequences.grammar")
local Keys = require("settings.engine.keys")
local ValueCheck = require("settings.engine.value_check")

local M = {}

-- The page's identity, read by every host: its folder under _shared/ui/ and
-- apps.manifest.json key, and the bridge it posts to (host_bridge.js).
M.APP_ID = "shortcut_sequences_editor"
M.BRIDGE_NAME = "shortcut_sequences_bridge"

local KEY, LEAF = Keys.KEY, Keys.LEAF
-- The settings the page edits: leaf -> dotted key.
local SETTINGS = {
	[LEAF.DOUBLE_TAP_WINDOW_MS] = KEY.SHORTCUTS_SEQUENCE_SETTINGS_DOUBLE_TAP_WINDOW_MS,
	[LEAF.NEXT_KEY_TIMEOUT_MS] = KEY.SHORTCUTS_SEQUENCE_SETTINGS_NEXT_KEY_TIMEOUT_MS,
	[LEAF.HINT_DELAY_MS] = KEY.SHORTCUTS_SEQUENCE_SETTINGS_HINT_DELAY_MS,
	[LEAF.LEADER] = KEY.SHORTCUTS_SEQUENCE_SETTINGS_LEADER,
	[LEAF.UNKNOWN_CONTINUATION] = KEY.SHORTCUTS_SEQUENCE_SETTINGS_UNKNOWN_CONTINUATION,
	[LEAF.SHOW_HINTS] = KEY.SHORTCUTS_SEQUENCE_SETTINGS_SHOW_HINTS,
}
-- What a page may send: the longest group or application name, in bytes, and
-- the most applications one scope lists.
local LIMITS = require("shortcuts.engine.sequences.sequences_data").editor

local REQUIRED_PORTS = { "read", "write", "pick", "label", "slots", "claimed", "manifest_default", "manifest_rows",
	"presets", "suspend", "push", "layout_switch" }

local Session = {}
Session.__index = Session

-- One token per window: a message from a page the host replaced is refused.
local _serial = 0

--- Whether a page text can be stored: one short line.
local function is_text(value)
	return type(value) == "string" and value ~= "" and #value <= LIMITS.text_max and not value:find("[%c]")
end

--- Whether a value is admitted for a setting, by its declaration; the leader and
--- the choices have their own rule in the grammar and the data.
local function setting_fits(leaf, value)
	if leaf == LEAF.LEADER then
		if type(value) ~= "string" then return false end
		local _, reason = Grammar.leader(value)
		return reason == nil
	end
	if leaf == LEAF.SHOW_HINTS then return type(value) == "boolean" end
	if leaf == LEAF.UNKNOWN_CONTINUATION then
		for _, choice in ipairs(Grammar.data.unknown_continuation) do if choice == value then return true end end
		return false
	end
	return ValueCheck.check_value(ValueCheck.declaration(SETTINGS[leaf]), value).ok == true
end

--- The stored form of a binding: its action alone, or a table when it carries
--- an option.
--- @param action string
--- @param options table { swallow?, scope?, apps? }
--- @return string|table value
local function binding_value(action, options)
	local scoped = options.scope ~= nil and options.scope ~= "all"
	if not scoped and options.swallow ~= true then return action end
	local value = { action = action }
	if options.swallow == true then value.swallow = true end
	if scoped then value.scope, value.apps = options.scope, options.apps end
	return value
end

--- Opens one session.
--- @param opts table { driver = string } and the ports, each a function:
---   read() -> the decoded config.toml; write(updates) -> committed (rows
---   { section, key, value } or { section, key, delete = true }, then the running
---   shortcuts read them); pick(trigger, current, on_picked) -> opened (the
---   shared action picker; on_picked(action) once); label(action, trigger) ->
---   text; slots() -> the assigned keyboard slots; claimed() -> array of
---   { role, key, label? } (the modifiers whose taps a tap-hold runs; no label
---   for a dance with no single tap) and the set of the roles with a key left
---   free; manifest_default(key); manifest_rows(section); presets(key) -> the
---   offered numbers; suspend(on); push(state) for an answer that comes later;
---   layout_switch() -> { pairs = the modifier pairs the system switches the
---   keyboard layout with, stopped = whether a shortcut keeps it from doing so }.
--- @return table session
function M.new(opts)
	if type(opts) ~= "table" or type(opts.driver) ~= "string" then
		error("The sequence editor needs its driver and its ports.", 2)
	end
	for _, name in ipairs(REQUIRED_PORTS) do
		if type(opts[name]) ~= "function" then error("The sequence editor needs its " .. name .. " port.", 2) end
	end
	_serial = _serial + 1
	return setmetatable({ token = "shortcut-sequences-" .. _serial, ports = opts, closed = false, busy = false,
		suspended = false, ready = false }, Session)
end

--- The settings in force: each stored value its declaration admits, else the default.
local function read_settings(self, decoded)
	local shortcuts = type(decoded.shortcuts) == "table" and decoded.shortcuts or {}
	local stored = type(shortcuts[LEAF.SEQUENCE_SETTINGS]) == "table" and shortcuts[LEAF.SEQUENCE_SETTINGS] or {}
	local settings = {}
	for leaf, key in pairs(SETTINGS) do
		local value = stored[leaf]
		if value == nil or not setting_fits(leaf, value) then value = self.ports.manifest_default(key) end
		settings[leaf] = value
	end
	return settings
end

--- The bindings the page lists: the user's rows, switched-off ones included,
--- then the shipped triggers left as they are.
local function read_bindings(self, decoded)
	local shortcuts = type(decoded.shortcuts) == "table" and decoded.shortcuts or {}
	local raw = type(shortcuts.sequences) == "table" and shortcuts.sequences or {}
	local shipped = {}
	for _, row in ipairs(self.ports.manifest_rows(KEY.SHORTCUTS_SEQUENCES)) do shipped[row.id] = row.default end
	local list, listed = {}, {}
	local function add(binding, changed)
		listed[binding.trigger] = true
		local scope = type(binding.scope) == "table" and binding.scope or { mode = "all", apps = {} }
		local action = type(binding.action) == "string" and binding.action or ""
		list[#list + 1] = {
			trigger = binding.trigger, action = action,
			label = action ~= Config.NO_ACTION and action ~= "" and self.ports.label(action, binding.trigger) or "",
			swallow = binding.swallow == true, scope = scope.mode, apps = scope.apps or {},
			shipped = shipped[binding.trigger] ~= nil, changed = changed,
		}
	end
	for _, binding in ipairs(Config.bindings(decoded, function() return {} end)) do add(binding, true) end
	local off = {}
	for trigger in pairs(raw) do if not listed[tostring(trigger)] then off[#off + 1] = tostring(trigger) end end
	table.sort(off)
	for _, trigger in ipairs(off) do add({ trigger = trigger, action = Config.NO_ACTION }, true) end
	for _, row in ipairs(self.ports.manifest_rows(KEY.SHORTCUTS_SEQUENCES)) do
		if not listed[row.id] then add({ trigger = row.id, action = row.default }, false) end
	end
	return list
end

--- The state the page receives.
--- @param notice string|nil "saved", or the last part of a refusal's locale key.
--- @return table state
function Session:state(notice)
	local decoded = self.ports.read()
	local shortcuts = type(decoded.shortcuts) == "table" and decoded.shortcuts or {}
	local groups = {}
	local names = shortcuts[LEAF.SEQUENCE_GROUPS]
	for prefix, label in pairs(type(names) == "table" and names or {}) do
		if type(label) == "string" and label ~= "" then groups[tostring(prefix)] = label end
	end
	local claimed, free_roles = self.ports.claimed()
	local presets = {}
	for _, leaf in ipairs({ LEAF.DOUBLE_TAP_WINDOW_MS, LEAF.NEXT_KEY_TIMEOUT_MS, LEAF.HINT_DELAY_MS }) do
		presets[leaf] = self.ports.presets(SETTINGS[leaf])
	end
	self.bindings = read_bindings(self, decoded)
	return { session = self.token, platform = self.ports.driver, bindings = self.bindings, slots = self.ports.slots(),
		claimed = claimed, free_roles = free_roles, settings = read_settings(self, decoded), presets = presets,
		layout_switch = self.ports.layout_switch(), groups = groups, notice = notice }
end

--- The listed binding of a trigger, or nil.
local function binding_of(self, trigger)
	for _, binding in ipairs(self.bindings or {}) do
		if binding.trigger == trigger then return binding end
	end
	return nil
end

--- Why the driver would refuse a trigger beside the user's own bindings, or nil.
local function refusal_of(self, trigger)
	if Grammar.too_many_taps(trigger) then return "too_many_taps" end
	if Grammar.parse(trigger) == nil then return "invalid" end
	local list = {}
	for _, binding in ipairs(self.bindings) do
		if binding.changed and binding.trigger ~= trigger and binding.action ~= Config.NO_ACTION then
			list[#list + 1] = { trigger = binding.trigger, action = binding.action,
				scope = binding.scope ~= "all" and { mode = binding.scope, apps = binding.apps } or nil }
		end
	end
	list[#list + 1] = { trigger = trigger, action = "candidate" }
	local leader = read_settings(self, self.ports.read())[LEAF.LEADER]
	local _, problems = Engine.check(list, { leader = leader, slots = self.ports.slots() })
	for _, problem in ipairs(problems) do
		if problem.trigger == trigger and Engine.REFUSALS[problem.kind] then return problem.kind end
	end
	return nil
end

--- Runs one port while the session refuses every other message.
function Session:run(port, ...)
	self.busy = true
	local ok, result = pcall(port, ...)
	self.busy = false
	-- The host reports a failed action; a raised one is a defect it must see.
	if not ok then error(result, 0) end
	return result
end

--- Writes rows and answers with the state that results.
function Session:commit(updates)
	local committed = self:run(self.ports.write, updates)
	return self:state(committed == true and "saved" or "write_refused")
end

--- The row that stores a binding, deleted when it says what the manifest says.
local function binding_row(self, trigger, value)
	local row = { section = KEY.SHORTCUTS_SEQUENCES, key = trigger }
	for _, shipped in ipairs(self.ports.manifest_rows(KEY.SHORTCUTS_SEQUENCES)) do
		if shipped.id == trigger and shipped.default == value then
			row.delete = true
			return row
		end
	end
	row.value = value
	return row
end

local HANDLERS = {}

--- Opens the action picker for a trigger, then binds what it returns.
function HANDLERS.assign(self, message)
	local trigger = message.trigger
	local existing = binding_of(self, trigger)
	if type(trigger) ~= "string" then return nil end
	if existing == nil or existing.action == Config.NO_ACTION then
		local refusal = refusal_of(self, trigger)
		if refusal then return self:state("refused") end
	elseif Grammar.parse(trigger) == nil then
		return nil
	end
	local opened = self:run(self.ports.pick, trigger, existing and existing.action or Config.NO_ACTION, function(action)
		if self.closed or type(action) ~= "string" or action == "" then return false end
		local now = binding_of(self, trigger)
		local value = action ~= Config.NO_ACTION and binding_value(action, now or {}) or action
		-- « None » in the picker unbinds: a row of the user's own goes away.
		local shipped = now ~= nil and now.shipped
		local row = (action ~= Config.NO_ACTION or shipped) and binding_row(self, trigger, value)
			or { section = KEY.SHORTCUTS_SEQUENCES, key = trigger, delete = true }
		local state = self:commit({ row })
		self.ports.push(state)
		return state.notice == "saved"
	end)
	if opened ~= true then return self:state("picker_refused") end
	return nil
end

--- Unbinds a trigger, or switches a shipped one off.
function HANDLERS.remove(self, message)
	local binding = binding_of(self, message.trigger)
	if binding == nil then return nil end
	local row = { section = KEY.SHORTCUTS_SEQUENCES, key = binding.trigger }
	if binding.shipped then row.value = Config.NO_ACTION else row.delete = true end
	return self:commit({ row })
end

--- Gives a shipped trigger its shipped action back.
function HANDLERS.restore(self, message)
	local binding = binding_of(self, message.trigger)
	if binding == nil or not binding.shipped then return nil end
	return self:commit({ { section = KEY.SHORTCUTS_SEQUENCES, key = binding.trigger, delete = true } })
end

--- Changes what a binding does with its first presses and where it works.
function HANDLERS.options(self, message)
	local binding = binding_of(self, message.trigger)
	if binding == nil or binding.action == Config.NO_ACTION or type(message.swallow) ~= "boolean"
		or type(message.apps) ~= "table" or #message.apps > LIMITS.apps_max then return nil end
	local known = false
	for _, mode in ipairs(Grammar.data.scope_modes) do known = known or mode == message.scope end
	if not known then return nil end
	local apps = {}
	for index, app in ipairs(message.apps) do
		if not is_text(app) then return nil end
		apps[index] = app
	end
	if message.scope ~= "all" and #apps == 0 then return nil end
	return self:commit({ binding_row(self, binding.trigger, binding_value(binding.action,
		{ swallow = message.swallow, scope = message.scope, apps = apps })) })
end

--- Changes one setting.
function HANDLERS.setting(self, message)
	local key = SETTINGS[message.key]
	if key == nil or not setting_fits(message.key, message.value) then return nil end
	local row = { section = KEY.SHORTCUTS_SEQUENCE_SETTINGS, key = message.key }
	if self.ports.manifest_default(key) == message.value then row.delete = true else row.value = message.value end
	return self:commit({ row })
end

--- Names a group of sequences, or forgets its name.
function HANDLERS.group(self, message)
	local parsed = type(message.prefix) == "string" and Grammar.parse(message.prefix) or nil
	if parsed == nil or parsed.kind ~= Grammar.SEQUENCE then return nil end
	local row = { section = KEY.SHORTCUTS_SEQUENCE_GROUPS, key = message.prefix }
	if message.label == "" then row.delete = true
	elseif is_text(message.label) then row.value = message.label
	else return nil end
	return self:commit({ row })
end

--- Lets every key through while the page records, and back.
function HANDLERS.recording(self, message)
	if type(message.on) ~= "boolean" then return nil end
	self:suspend(message.on)
	return nil
end

--- Suspends or resumes the running shortcuts, once per change.
function Session:suspend(on)
	if self.suspended == on then return end
	self.suspended = on
	self.ports.suspend(on)
end

--- Handles one page message.
--- @param payload any "ready", or { action, session, … }.
--- @return table|nil reply The state to push to the page.
--- @return boolean close Whether the host closes the window.
function Session:handle(payload)
	if self.closed or self.busy then return nil, false end
	if payload == "ready" then
		self.ready = true
		return self:state(), false
	end
	if type(payload) ~= "table" then return nil, false end
	-- The page may close before its state arrived: it has no token yet.
	if payload.action == "cancel" and (payload.session == self.token or payload.session == "") then
		self:close()
		return nil, true
	end
	local handler = HANDLERS[payload.action]
	if payload.session ~= self.token or not self.ready or handler == nil then return nil, false end
	return handler(self, payload), false
end

--- Ends the session: later messages are refused and the shortcuts run again.
function Session:close()
	self.closed = true
	self:suspend(false)
end

--- Opens the editor in a driver's session window, or brings forward the one
--- already open.
--- @param window table core/ui/ui/session_window.lua of the driver.
--- @param ports function (owner) -> the ports of the new session.
--- @return boolean opened
function M.open(window, ports)
	return window:open(function()
		local owner = {}
		owner.session = M.new(ports(owner))
		return owner
	end)
end

return M
