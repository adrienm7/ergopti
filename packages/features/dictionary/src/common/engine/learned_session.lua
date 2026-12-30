--- dictionary/engine/learned_session.lua

--- ==============================================================================
--- MODULE: Learned Words Page Session
--- DESCRIPTION:
--- The page contract of the learned words (_shared/ui/learned_words) for macOS and
--- Linux: the words the computer learned, one added, one forgotten, all of them
--- forgotten, and their export to a file the user chooses. Windows keeps the same
--- contract (dictionary/engine/learned_words_window.ahk) over the same vectors
--- (_shared/tests/corpus/dictionary/learned_session_vectors.json).
---
--- FEATURES & RATIONALE:
--- 1. Every answer is the whole state, so the page never shows a word that is gone.
--- 2. A word refused says why, as the phones do; the engine alone decides what a word
---    is, this module only names the reason.
--- 3. The export is plain text, in the format the Android keyboard reads: a word, a
---    tab, the times it was typed. Nothing else leaves the program.
--- ==============================================================================

local M = {}

local Charset = require("dictionary.engine.charset")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local Written = require("dictionary.engine.written")

local LOG = "dictionary.learned_page"

M.APP_ID = "learned_words"
M.BRIDGE_NAME = "learned_words_bridge"
M.RECEIVE = "receiveLearnedWords"
M.NAME = "learned words"

--- How an export ended.
M.SAVED = "saved"
M.CANCELLED = "cancelled"
M.FAILED = "failed"

local _sequence = 0

local Session = {}
Session.__index = Session

--- @param ports table { owner = dictionary/engine/learned_owner, limits = constants.toml [learned],
---   learning = function() -> boolean, whether words are being learned,
---   export = function(text, done(M.SAVED | M.CANCELLED | M.FAILED)),
---   push = function(state) hands the page a state later }
--- @return table session { handle(payload) -> reply|nil, close, close() }
function M.new(ports)
	for _, name in ipairs({ "learning", "export", "push" }) do
		if type(ports[name]) ~= "function" then error("the learned words page needs the port " .. name, 2) end
	end
	_sequence = _sequence + 1
	return setmetatable({ ports = ports, token = M.APP_ID .. "-" .. _sequence, closed = false }, Session)
end

--- The state the page draws.
--- @param notice string|nil What just happened, by its id.
--- @param word string|nil The word it is about.
--- @return table
function Session:state(notice, word)
	local owner = self.ports.owner
	return { session = self.token, state = owner.state(), learning = self.ports.learning(), words = Json.array(owner.list()),
		shortest = self.ports.limits.shortest, longest = self.ports.limits.longest, notice = notice, word = word }
end

--- Adds a word, or names what is wrong with it.
--- @param word string
--- @return string notice
function Session:add(word)
	local limits, length = self.ports.limits, #Charset.chars(word)
	if length < limits.shortest then return "short" end
	if length > limits.longest then return "long" end
	if Written.has_digit(word) then return "digit" end
	return self.ports.owner.keep(word) and "added" or "one_word"
end

--- The words as a text file, the most typed first.
--- @return string
function Session:text()
	local lines = {}
	for index, entry in ipairs(self.ports.owner.list()) do lines[index] = ("%s\t%d\n"):format(entry.word, entry.times) end
	return table.concat(lines)
end

--- Asks where the words go, and tells the page once they are there.
function Session:export()
	self.ports.export(self:text(), function(result)
		if self.closed or result == M.CANCELLED then return end
		if result == M.SAVED then Logger.info(LOG, "The learned words were exported.")
		else Logger.warn(LOG, "The learned words could not be exported.") end
		self.ports.push(self:state(result == M.SAVED and "exported" or "export_failed"))
	end)
end

--- Carries out what the user asked of the words.
--- @param action any
--- @param word any
--- @return table|nil state
function Session:act(action, word)
	local owner = self.ports.owner
	if action == "forget_all" then return self:state(owner.forget_all() and "forgotten_all" or "forget_failed") end
	if action == "export" then return self:export() end
	if type(word) ~= "string" or not owner.is_ready() then return nil end
	if action == "add" then return self:state(self:add(word), word) end
	if action ~= "forget" or not owner.owns(word) then return nil end
	owner.forget(word)
	return self:state("forgotten", word)
end

--- Handles one page message.
--- @param payload any "ready", or { action, session, word? }.
--- @return table|nil reply The page's next state.
--- @return boolean close Whether the window closes.
function Session:handle(payload)
	if self.closed then return nil, false end
	if payload == "ready" then return self:state(), false end
	if type(payload) ~= "table" then return nil, false end
	-- A page that never received its token may still close.
	if payload.action == "cancel" and (payload.session == self.token or payload.session == "") then return nil, true end
	if payload.session ~= self.token then return nil, false end
	return self:act(payload.action, payload.word), false
end

--- Ends the session: later messages and a late export are ignored.
function Session:close()
	self.closed = true
end

return M
