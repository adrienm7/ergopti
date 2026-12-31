--- common/keyboard/engine/emoji_picker_session.lua

--- ==============================================================================
--- MODULE: Emoji Picker Session (Shared)
--- DESCRIPTION:
--- The page contract of the emoji picker (common/ui/emoji_picker) for the
--- macOS and Linux hosts; the Windows host (keyboard/ui/emoji_picker.ahk)
--- answers the same messages, and both replay
--- common/tests/corpus/emoji_picker/session_vectors.json. The host supplies the
--- ports that read and write its state file, name the emojis and type one.
---
--- FEATURES & RATIONALE:
--- 1. The recent emojis and the skin tone chosen for all are the host's: a page
---    lives as long as its window.
--- 2. What the page sends is typed into another application and kept on disk, so
---    only the shape of an emoji is admitted, never a text.
--- 3. An unreadable state file costs the recent emojis and nothing else: the
---    picker opens on the usual ones.
--- ==============================================================================

local Identifiers = require("core.text._generated.identifiers")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")
local Timings = require("core.timing.engine.timings")

local M = {}

-- The page's identity, read by every host: its folder under common/ui/ and
-- apps.manifest.json key, and the bridge it posts to (host_bridge.js).
M.APP_ID = "emoji_picker"
M.BRIDGE_NAME = "emoji_picker_bridge"
-- The file of the application's own folder that keeps the state.
M.STATE_FILE = Identifiers.emoji_picker.state_file
-- The most recent emojis kept.
M.RECENTS_LIMIT = Timings.count("ui", "emoji_picker_recents")

local LOG = M.APP_ID
-- The longest emoji, in bytes.
local EMOJI_MAX_BYTES = Timings.count("ui", "emoji_picker_emoji_length")
local STATE_VERSION = Timings.count("ui", "emoji_picker_state_version")
-- The skin tones of Unicode; 0 is none.
local LAST_TONE = Timings.count("ui", "emoji_picker_last_tone")
-- An emoji holds no ASCII, but for the digit or the sign a keycap starts with.
local EMOJI_SHAPE = "^[%d#*]?[\128-\255]+$"

local Session = {}
Session.__index = Session

-- One token per window: a message from a page the host replaced is refused.
local _serial = 0

--- Whether a text has the shape of one emoji.
--- @param text any
--- @return boolean
function M.is_emoji(text)
	return type(text) == "string" and #text <= EMOJI_MAX_BYTES and text:match(EMOJI_SHAPE) ~= nil
end

--- Whether a value is a skin tone.
--- @param tone any
--- @return boolean
local function is_tone(tone)
	return type(tone) == "number" and tone >= 0 and tone <= LAST_TONE and tone % 1 == 0
end

--- The recent emojis, when they are a list the host may keep.
--- @param recents any
--- @return table|nil
local function admitted_recents(recents)
	if type(recents) ~= "table" or #recents > M.RECENTS_LIMIT then return nil end
	local kept = {}
	for index, emoji in ipairs(recents) do
		if not M.is_emoji(emoji) then return nil end
		kept[index] = emoji
	end
	return kept
end

--- The state a file holds.
--- @param text string|nil The content of the state file, nil without one.
--- @return table state { recents, tone }, empty for a file that does not hold one.
function M.decode_state(text)
	local empty = { recents = {}, tone = 0 }
	if text == nil then return empty end
	local ok, root = pcall(Json.decode, text)
	local recents = ok and type(root) == "table" and root.version == STATE_VERSION and admitted_recents(root.recents)
	if not recents or not is_tone(root.tone) then
		Logger.warn(LOG, "The emoji picker's state file does not read: it starts without recent emojis.")
		return empty
	end
	return { recents = recents, tone = root.tone }
end

--- The content of the state file.
--- @param state table { recents, tone }
--- @return string
function M.encode_state(state)
	local recents = {}
	for index, emoji in ipairs(state.recents) do recents[index] = Json.encode(emoji) end
	-- Written by hand: an encoder cannot tell an empty list from an empty object.
	return string.format('{"version":%d,"recents":[%s],"tone":%d}\n', STATE_VERSION, table.concat(recents, ","), state.tone)
end

--- The file of the emojis' names in one language, in the shared folder.
--- @param locale string
--- @return string
function M.names_file(locale)
	return "ui/" .. M.APP_ID .. "/data/locales/" .. locale .. ".txt"
end

local REQUIRED_PORTS = { "read_state", "write_state", "names", "insert" }

--- Opens one session.
--- @param opts table Ports, each a function: read_state() -> the state file's text
---   or nil; write_state(text) -> written; names() -> the text of the emojis' names
---   in the user's language (M.names_file); insert(emoji) -> committed: typed where
---   the user was, once the window closed.
--- @return table session
function M.new(opts)
	if type(opts) ~= "table" then error("The emoji picker needs its ports.", 2) end
	for _, name in ipairs(REQUIRED_PORTS) do
		if type(opts[name]) ~= "function" then error("The emoji picker needs its " .. name .. " port.", 2) end
	end
	_serial = _serial + 1
	return setmetatable({ token = "emoji-picker-" .. _serial, ports = opts, closed = false, busy = false, kept = nil },
		Session)
end

--- The state the page receives.
--- @param notice string|nil The text key of a refusal.
--- @return table
function Session:state(notice)
	return { session = self.token, recents = self.kept.recents, tone = self.kept.tone, most = M.RECENTS_LIMIT,
		names = self.ports.names(), notice = notice }
end

--- Keeps a new state once the file has it.
--- @param state table { recents, tone }
--- @return boolean written
function Session:keep(state)
	if self.ports.write_state(M.encode_state(state)) ~= true then
		Logger.warn(LOG, "The emoji picker's state file could not be written.")
		return false
	end
	self.kept = state
	return true
end

--- Types the emoji picked, then keeps the recent ones: a list that could not be
--- written costs less than an emoji that was not typed.
--- @param payload table { emoji, recents }
--- @return string|nil notice The text key of a refusal.
--- @return boolean close
function Session:pick(payload)
	local recents = admitted_recents(payload.recents)
	if not recents or not M.is_emoji(payload.emoji) then return nil, false end
	self.busy = true
	local ok, committed = pcall(self.ports.insert, payload.emoji)
	self.busy = false
	-- The host reports a refused insertion; a raised one is a defect it must see.
	if not ok then error(committed, 0) end
	if committed ~= true then return "emoji_picker.refused", false end
	self:keep({ recents = recents, tone = self.kept.tone })
	return nil, true
end

--- Keeps the skin tone chosen for all.
--- @param payload table { tone }
--- @return string|nil notice The text key of a refusal.
--- @return boolean close
function Session:choose_tone(payload)
	if not is_tone(payload.tone) then return nil, false end
	local written = self:keep({ recents = self.kept.recents, tone = payload.tone })
	return not written and "emoji_picker.tone_refused" or nil, false
end

--- The method that runs each page action.
local HANDLERS = { pick = Session.pick, tone = Session.choose_tone }

--- Handles one page message.
--- @param payload any "ready", or { action = pick|tone|close, session, emoji?, recents?, tone? }.
--- @return table|nil reply The state to push to the page.
--- @return boolean close Whether the host closes the window.
function Session:handle(payload)
	if self.closed or self.busy then return nil, false end
	if payload == "ready" then
		self.kept = M.decode_state(self.ports.read_state())
		return self:state(), false
	end
	if type(payload) ~= "table" then return nil, false end
	-- The page may close before its state arrived: it has no token yet.
	if payload.action == "close" and (payload.session == self.token or payload.session == "") then
		self.closed = true
		return nil, true
	end
	local handler = HANDLERS[payload.action]
	if not handler or payload.session ~= self.token or not self.kept then return nil, false end
	local notice, close = handler(self, payload)
	self.closed = close
	return notice and self:state(notice) or nil, close
end

--- Ends the session: later messages are refused.
function Session:close()
	self.closed = true
end

return M
