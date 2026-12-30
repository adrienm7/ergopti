--- dictionary/engine/learned_session.lua

--- ==============================================================================
--- MODULE: Learned Words Page Session
--- DESCRIPTION:
--- The page contract of the learned words (_shared/ui/learned_words) for macOS and
--- Linux: the words the computer learned, one added, one forgotten, all of them
--- forgotten, those never to propose, and their file, written or brought by the user. Windows keeps the same
--- contract (dictionary/engine/learned_words_window.ahk) over the same vectors
--- (_shared/tests/corpus/dictionary/learned_session_vectors.json).
---
--- FEATURES & RATIONALE:
--- 1. Every answer is the whole state, so the page never shows a word that is gone.
--- 2. A word refused says why, as the phones do; the engine alone decides what a word
---    is, this module only names the reason.
--- 3. The file is the one the phones read and write too (learned_share.lua). Nothing
---    else leaves the program, and a file brought is merged, never put in its place.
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

--- How a file dialog ended. A file that was read comes with its text.
M.SAVED = "saved"
M.READ = "read"
M.CANCELLED = "cancelled"
M.FAILED = "failed"
M.TOO_BIG = "too_big"
M.NOT_TEXT = "not_text"

local _sequence = 0

local Session = {}
Session.__index = Session

--- @param ports table { owner = dictionary/engine/learned_owner, limits = constants.toml [learned],
---   learning = function() -> boolean, whether words are being learned,
---   export = function(text, done(M.SAVED | M.CANCELLED | M.FAILED)),
---   import = function(done(M.READ, text | M.CANCELLED | M.FAILED | M.TOO_BIG | M.NOT_TEXT)),
---   push = function(state) hands the page a state later }
--- @return table session { handle(payload) -> reply|nil, close, close() }
function M.new(ports)
	for _, name in ipairs({ "learning", "export", "import", "push" }) do
		if type(ports[name]) ~= "function" then error("the learned words page needs the port " .. name, 2) end
	end
	_sequence = _sequence + 1
	return setmetatable({ ports = ports, token = M.APP_ID .. "-" .. _sequence, closed = false }, Session)
end

--- The state the page draws.
--- @param notice string|nil What just happened, by its id.
--- @param word string|nil The word it is about.
--- @param brought table|nil What a file brought, by kind.
--- @return table
function Session:state(notice, word, brought)
	local owner = self.ports.owner
	return { session = self.token, state = owner.state(), learning = self.ports.learning(), words = Json.array(owner.list()),
		never = Json.array(owner.never()), brought = brought,
		shortest = self.ports.limits.shortest, longest = self.ports.limits.longest, notice = notice, word = word }
end

--- Adds a word or never proposes it again, or names what is wrong with it.
--- @param word string
--- @param take function The owner's act on the word: true once done.
--- @param done string The notice of that act.
--- @return string notice
function Session:take(word, take, done)
	local limits, length = self.ports.limits, #Charset.chars(word)
	if length < limits.shortest then return "short" end
	if length > limits.longest then return "long" end
	if Written.has_digit(word) then return "digit" end
	return take(word) and done or "one_word"
end

--- Asks where the words go, and tells the page once they are there.
function Session:export()
	self.ports.export(self.ports.owner.text(), function(result)
		if self.closed or result == M.CANCELLED then return end
		if result == M.SAVED then Logger.info(LOG, "The learned words were exported.")
		else Logger.warn(LOG, "The learned words could not be exported.") end
		self.ports.push(self:state(result == M.SAVED and "exported" or "export_failed"))
	end)
end

--- Asks for a file, merges its words and tells the page what it brought.
function Session:import()
	self.ports.import(function(result, text)
		if self.closed or result == M.CANCELLED then return end
		if result ~= M.READ then
			Logger.warn(LOG, "The file of words could not be read: %s.", result)
			return self.ports.push(self:state("import_" .. result))
		end
		local refusal, brought = self.ports.owner.bring(text)
		if refusal ~= "" then return self.ports.push(self:state("import_" .. refusal)) end
		self.ports.push(self:state("imported", nil, brought))
	end)
end

--- Lets a word be proposed again, when it was not.
--- @param word string
--- @return table|nil state
function Session:allow(word)
	local owner = self.ports.owner
	for _, never in ipairs(owner.never()) do
		if never == word then
			owner.allow(word)
			return self:state("allowed", word)
		end
	end
	return nil
end

--- Carries out what the user asked of the words.
--- @param action any
--- @param word any
--- @return table|nil state
function Session:act(action, word)
	local owner = self.ports.owner
	if action == "forget_all" then return self:state(owner.forget_all() and "forgotten_all" or "forget_failed") end
	if action == "export" then return self:export() end
	if not owner.is_ready() then return nil end
	if action == "import" then return self:import() end
	if type(word) ~= "string" then return nil end
	if action == "add" then return self:state(self:take(word, owner.keep, "added"), word) end
	if action == "ban" then return self:state(self:take(word, owner.ban, "banned"), word) end
	if action == "allow" then return self:allow(word) end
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
