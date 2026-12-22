--- _shared/hotstrings/engine/catalogue/palette_session.lua

--- ==============================================================================
--- MODULE: Hotstring Palette Session (Shared)
--- DESCRIPTION:
--- The page contract of the hotstring palette (_shared/ui/hotstring_palette)
--- for the macOS and Linux hosts; the Windows host
--- (hotstrings/ui/hotstring_palette.ahk) answers the same messages. The host
--- supplies the catalogue and the ports that insert, copy, edit, write and
--- pause; the session admits only an entry it offered, for its own token, so a
--- page cannot insert or edit an id of its own making.
---
--- FEATURES & RATIONALE:
--- 1. One action per message, then the session waits for the host: a second
---    Enter while the first insertion runs is refused, never typed twice.
--- 2. The page's history of searches is kept only when it is a short list of
---    short strings; a malformed one is dropped, the action still runs.
--- 3. « Share » is one line of a personal hotstrings file, quoted as TOML, so
---    a friend pastes it into their own file (vectors in
---    _shared/tests/corpus/hotstring_palette/share_vectors.json, replayed by
---    the three drivers).
--- ==============================================================================

local BasicString = require("core.text.engine.toml_codec.basic_string")
local TextUtils = require("core.text.engine.utils_core")
local TimedPause = require("shortcuts.engine.timed_pause")
local Timings = require("core.timing.engine.timings")

local M = {}

-- The page's identity, read by every host: its folder under _shared/ui/ and
-- apps.manifest.json key, and the bridge it posts to (host_bridge.js).
M.APP_ID = "hotstring_palette"
M.BRIDGE_NAME = "hotstring_palette_bridge"
-- The most past searches kept, and the longest one, in bytes.
M.HISTORY_LIMIT = Timings.count("ui", "hotstring_palette_history_searches")
M.HISTORY_ENTRY_MAX_BYTES = Timings.count("ui", "hotstring_palette_history_search_length")

local Session = {}
Session.__index = Session

-- One token per window: a message from a page the host replaced is refused.
local _serial = 0

--- The TOML line a shared hotstring is, for a personal hotstrings file.
--- @param trigger string
--- @param output string
--- @return string line
function M.share_line(trigger, output)
	if type(trigger) ~= "string" or type(output) ~= "string" then
		error("A shared hotstring needs a trigger and an output.", 2)
	end
	return '"' .. BasicString.escape_body(trigger) .. '" = { output = "' .. BasicString.escape_body(output) .. '" }'
end

--- The history the page sent, when it is one the host may keep.
--- @param history any
--- @return table|nil
function M.admitted_history(history)
	if type(history) ~= "table" or #history > M.HISTORY_LIMIT then return nil end
	local kept = {}
	for index, past in ipairs(history) do
		if type(past) ~= "string" or past == "" or #past > M.HISTORY_ENTRY_MAX_BYTES then return nil end
		kept[index] = past
	end
	return kept
end

local REQUIRED_PORTS = { "entries", "categories", "keys", "clipboard", "history", "remember", "insert", "copy",
	"edit", "share", "create", "pause", "cancel" }

--- Opens one session.
--- @param opts table Ports, each a function: entries() -> array of { id, trigger,
---   output, category, category_label, personal? }; categories() -> array of
---   { id, label }; keys() -> { modifier, modifier_label, digits? };
---   clipboard() -> { text?, concealed? }; history() -> array of strings;
---   remember(history); insert(entry), copy(entry), edit(entry) -> committed;
---   share(line) -> committed; create(trigger, output) -> committed, notice?
---   (opens the personal editor filled with them);
---   pause(minutes) -> committed; cancel(). Optional: query (the opening filter).
--- @return table session
function M.new(opts)
	if type(opts) ~= "table" then error("The hotstring palette needs its ports.", 2) end
	for _, name in ipairs(REQUIRED_PORTS) do
		if type(opts[name]) ~= "function" then error("The hotstring palette needs its " .. name .. " port.", 2) end
	end
	if opts.query ~= nil and type(opts.query) ~= "string" then error("The palette's opening filter is not text.", 2) end
	_serial = _serial + 1
	return setmetatable({ token = "hotstring-palette-" .. _serial, ports = opts, closed = false, busy = false,
		offered = nil, first = true }, Session)
end

--- The state the page receives.
--- @param extra table|nil { notice? }
--- @return table state
function Session:state(extra)
	local state = { session = self.token, entries = self.offered, categories = self.ports.categories(),
		keys = self.ports.keys(), clipboard = self.ports.clipboard() }
	if self.first then
		state.history = self.ports.history()
		state.query = self.ports.query
		self.first = false
	end
	for key, value in pairs(extra or {}) do state[key] = value end
	return state
end

--- The offered entry an id names, or nil.
--- @param id any
--- @return table|nil
function Session:entry(id)
	if type(id) ~= "string" or type(self.offered) ~= "table" then return nil end
	for _, entry in ipairs(self.offered) do
		if entry.id == id then return entry end
	end
	return nil
end

--- Runs one port while the session refuses every other message.
--- @param port function
--- @return any committed The port's first result.
--- @return any notice The port's second result.
function Session:run(port, ...)
	self.busy = true
	local ok, committed, notice = pcall(port, ...)
	self.busy = false
	-- The host reports a failed action; a raised one is a defect it must see.
	if not ok then error(committed, 0) end
	return committed, notice
end

--- Runs an action on an offered entry.
--- @param payload table { action, id }.
--- @return boolean|nil committed nil when the page asked for a row it was not offered.
function Session:act(payload)
	local entry = self:entry(payload.id)
	if not entry then return nil end
	if payload.action == "share" then
		return self:run(self.ports.share, M.share_line(entry.trigger, entry.output)) == true
	end
	return self:run(self.ports[payload.action], entry) == true
end

--- Pauses for the minutes the page asks.
--- @param payload table { minutes }.
--- @return boolean|nil committed nil for minutes out of the page's bound.
function Session:pause(payload)
	if not TimedPause.admits(payload.minutes) then return nil end
	return self:run(self.ports.pause, payload.minutes) == true
end

--- Hands a new hotstring to the personal editor, filled: the editor owns the
--- validation and the write, so the palette closes once it opened.
--- @param payload table { trigger, output }.
--- @return boolean|nil committed nil for a blank trigger or text.
--- @return string|nil notice The host's reason for a refusal.
function Session:create(payload)
	if type(payload.trigger) ~= "string" or type(payload.output) ~= "string" then return nil end
	local trigger = TextUtils.trim(payload.trigger)
	if trigger == "" or payload.output:match("^%s*$") then return nil end
	local committed, notice = self:run(self.ports.create, trigger, payload.output)
	return committed == true, notice or "hotstring_palette.new.refused"
end

--- Keeps the page's past searches when they are well formed.
--- @param history any
function Session:remember(history)
	local admitted = M.admitted_history(history)
	if admitted then self.ports.remember(admitted) end
end

--- The method that runs each page action.
local HANDLERS = { insert = Session.act, copy = Session.act, edit = Session.act, share = Session.act,
	pause = Session.pause, create = Session.create }

--- Handles one page message.
--- @param payload any "ready", or { action, session, id?, trigger?, output?, minutes?, history? }.
--- @return table|nil reply The state to push to the page.
--- @return boolean close Whether the host closes the window.
function Session:handle(payload)
	if self.closed or self.busy then return nil, false end
	if payload == "ready" then
		self.offered = self.ports.entries()
		return self:state(), false
	end
	if type(payload) ~= "table" then return nil, false end
	-- The page may close before its catalogue arrived: it has no token yet.
	if payload.action == "cancel" and (payload.session == self.token or payload.session == "") then
		self:remember(payload.history)
		self.closed = true
		self:run(self.ports.cancel)
		return nil, true
	end
	if payload.session ~= self.token or type(self.offered) ~= "table" then return nil, false end
	self:remember(payload.history)
	local handler = HANDLERS[payload.action]
	if not handler then return nil, false end
	local committed, notice = handler(self, payload)
	if committed == nil then return nil, false end
	if committed then
		self.closed = true
		return nil, true
	end
	return self:state({ notice = notice or "hotstring_palette.refused" }), false
end

--- Ends the session: later messages are refused.
function Session:close()
	self.closed = true
end

return M
