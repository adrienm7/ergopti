--- _shared/hotstrings/engine/catalogue/choice_session.lua

--- ==============================================================================
--- MODULE: Hotstring Choice Session (Shared)
--- DESCRIPTION:
--- The page contract of the choice list (_shared/ui/hotstring_palette/page/choice_list.js) for
--- the macOS and Linux hosts: the palette's window showing the results one trigger
--- holds. It offers the rows and settles exactly once, with the row chosen or with a
--- cancellation, whichever way the window ends. The Windows host answers the same
--- messages (hotstrings/ui/hotstring_choice.ahk).
--- ==============================================================================

local M = {}

local Session = {}
Session.__index = Session

-- One token per list: a message from a page the host replaced is refused.
local _serial = 0

--- Opens one session.
--- @param opts table { lines = the previews in order, keys = function() -> { digits? },
---   chosen = function(index), cancelled = function() }
--- @return table session
function M.new(opts)
	assert(type(opts) == "table" and type(opts.lines) == "table" and #opts.lines > 0, "a choice needs its lines")
	for _, name in ipairs({ "keys", "chosen", "cancelled" }) do
		assert(type(opts[name]) == "function", "a choice needs its " .. name .. " port")
	end
	_serial = _serial + 1
	return setmetatable({ token = "hotstring-choice-" .. _serial, ports = opts, closed = false }, Session)
end

--- The state the page receives.
--- @return table state
function Session:state()
	local entries = {}
	for index, line in ipairs(self.ports.lines) do entries[index] = { id = "r" .. index, output = line } end
	return { session = self.token, mode = "choose", entries = entries, keys = self.ports.keys() }
end

--- Handles one page message.
--- @param payload any "ready", or { action = "insert"|"cancel", session, id? }.
--- @return table|nil reply The state to push to the page.
--- @return boolean close Whether the host closes the window.
function Session:handle(payload)
	if self.closed then return nil, false end
	if payload == "ready" then return self:state(), false end
	-- The page may close before its rows arrived: it has no token yet.
	if type(payload) ~= "table" or payload.session ~= self.token
		and not (payload.action == "cancel" and payload.session == "") then return nil, false end
	if payload.action == "cancel" then
		self:close()
		return nil, true
	end
	local index = type(payload.id) == "string" and tonumber(payload.id:match("^r(%d+)$")) or nil
	if payload.action ~= "insert" or not self.ports.lines[index or 0] then return nil, false end
	self.closed = true
	self.ports.chosen(index)
	return nil, true
end

--- Ends the session without a choice, unless one was made.
function Session:close()
	if self.closed then return end
	self.closed = true
	self.ports.cancelled()
end

return M
