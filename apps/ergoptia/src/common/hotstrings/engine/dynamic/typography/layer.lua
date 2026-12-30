--- common/hotstrings/engine/dynamic/typography/layer.lua

--- ==============================================================================
--- MODULE: Typography Layer (shared)
--- DESCRIPTION:
--- The one owner of typography while typing in the macOS and Linux drivers
--- (design page typography.md). It keeps the settings, the rules with their
--- memory of the text (typography/init.lua) and the applications
--- where it stays silent, and answers the edit of one typed character. The
--- drivers send that edit as they send a hotstring. Windows owns its port in
--- windows/hotstrings/engine/dynamic/typography/layer.ahk.
---
--- FEATURES & RATIONALE:
--- 1. Off costs one nil test per key: the data is read when the switch turns on.
--- 2. The application in front is asked for only when a rule answers, so an
---    ordinary letter never waits for it.
--- 3. Fail closed: an unknown application gets no typography.
--- 4. Typed text is never logged.
--- ==============================================================================

local Typography = require("hotstrings.engine.dynamic.typography")
local SecureApps = require("apps.engine.secure_apps")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")

local M = {}

-- The last UTF-8 code point of a text.
local LAST_CODEPOINT = "[%z\1-\127\194-\244][\128-\191]*$"

local LOG = "hotstrings.typography"

--- The settings of the section, in the order the menu draws them.
M.SWITCHES = { "active", "apostrophe", "quotes", "spaces", "ellipsis", "dashes" }

local _ports = nil
local _rules = nil
local _excluded = nil
-- The rules in force, nil while the layer is off.
local _engine = nil




-- ======================================
-- ======================================
-- ======= 1/ Lifecycle =================
-- ======================================
-- ======================================

--- Gives the layer its ports. Once per driver life.
--- @param ports table { platform = "macos"|"linux", read_shared = function(path) -> text of a common file }
function M.init(ports)
	if _ports ~= nil then error("typography layer: init called twice", 2) end
	if type(ports) ~= "table" or type(ports.read_shared) ~= "function" or type(ports.platform) ~= "string" then
		error("typography layer: init needs its platform and read_shared ports", 2)
	end
	_ports = ports
	Logger.debug(LOG, "Typography layer initialised.")
end

--- Reads one shared JSON file.
local function read_json(path)
	return assert(Json.decode(assert(_ports.read_shared(path), path .. " is unreadable")), path .. " is not JSON")
end

--- Reads the rules and the excluded applications, once.
local function load_rules()
	if _rules ~= nil then return end
	local data = read_json("hotstrings/data/typography.json")
	local own = SecureApps.matcher(data.excluded, _ports.platform)
	-- The terminals and code editors the dictionary layer already leaves alone.
	local editors = SecureApps.matcher(read_json("dictionary/data/excluded_apps.json"), _ports.platform)
	_excluded = function(identity) return own(identity) or editors(identity) end
	_rules = Typography.compile(data)
end

--- Applies the hotstrings.typography settings.
--- @param settings table { active, apostrophe, quotes, spaces, ellipsis, dashes, language }
--- @return boolean committed False when the rules could not be read; the layer is then off.
function M.configure(settings)
	if _ports == nil then error("typography layer: configure before init", 2) end
	_engine = nil
	if settings.active ~= true then
		Logger.debug(LOG, "Typography is off.")
		return true
	end
	local loaded, failure = pcall(function()
		load_rules()
		_engine = Typography.new(_rules, settings)
	end)
	if not loaded then
		_engine = nil
		Logger.error(LOG, "The typography rules could not be loaded; typography stays off: %s.", tostring(failure))
		return false
	end
	Logger.info(LOG, "Typography is on (%s rules).", settings.language)
	return true
end

--- Whether the layer answers.
--- @return boolean
function M.is_on() return _engine ~= nil end

--- Releases everything (tests).
function M._reset_for_tests()
	_ports, _rules, _excluded, _engine = nil, nil, nil, nil
end




-- ======================================
-- ======================================
-- ======= 2/ Typing ====================
-- ======================================
-- ======================================

--- The edit of one typed character, asked when no hotstring took it.
--- @param char string What the key typed.
--- @param context table { before = function() -> buffer before it, before_is_empty = boolean,
---   start_known = boolean, application = function() -> identity or nil }
--- @return table|nil edit { kind, erase, insert, undoable, opens_word }: after an edit
---   that opens a word the driver drops its buffer at a word start and holds it here,
---   because the hotstrings read a no-break space as a letter of the word it precedes.
function M.typed(char, context)
	if _engine == nil then return nil end
	local edit = _engine:typed(char, context.before, context.before_is_empty, context.start_known)
	if edit == nil then return nil end
	local application = context.application()
	if type(application) ~= "string" or application == "" or _excluded(application) then
		_engine:forget()
		return nil
	end
	edit.opens_word = _rules.no_break[edit.insert:match(LAST_CODEPOINT)] == true
	Logger.debug(LOG, "Edit (%s).", edit.kind)
	return edit
end

--- Keeps the text a pause in typing, or a final hotstring, is about to forget.
--- @param buffer string The buffer before its reset.
function M.hold(buffer)
	if _engine ~= nil then _engine:hold(buffer) end
end

--- Records that Backspace gave a text back: its place is left alone.
--- @param text string The text given back.
function M.undone(text)
	if _engine ~= nil then _engine:undone(text) end
end

--- Records that Backspace erased one character (engine:erased).
--- @param char string|nil The character removed from the driver's text, nil when
---   that text was already empty.
--- @param left_empty boolean|nil Whether that emptied the driver's text.
function M.erased(char, left_empty)
	if _engine ~= nil then _engine:erased(char, left_empty) end
end

--- Forgets the text: the caret moved elsewhere, the field does not admit
--- typography, or an edit failed.
function M.forget()
	if _engine ~= nil then _engine:forget() end
end

return M
