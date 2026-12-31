--- hotstrings/engine/word_reset.lua

--- ==============================================================================
--- MODULE: Word Reset Settings
--- DESCRIPTION:
--- Owns the config.toml leaves that decide when the hotstring buffer is
--- forgotten and the next key starts a new word: `hotstrings.idle_reset_seconds`
--- (a pause without typing, 0 = never), `hotstrings.click_resets_word` (a
--- pointer click), `hotstrings.arrow_resets_word` (Left, Right, Up, Down),
--- `hotstrings.shortcut_resets_word` (a key struck under Ctrl, Alt or Super)
--- and `hotstrings.tap_hold_resets_word` (a tap-hold key's own command, and a
--- shortcut struck under a tap-hold or navigation-layer hold). It also holds
--- `hotstrings.cascade_max_arrows`, the longest hotstring chain, the other matcher parameter that is read on every
--- keystroke and follows the same scope (adopt, restore, cleanup ownership).
--- And the Backspace undo of an expansion: `hotstrings.backspace_restore_enabled`
--- and `hotstrings.backspace_restore_window_ms`, read on the Backspace that
--- follows each expansion and owned by the same scope. And the two switches the
--- keystroke path reads after a character, owned by the same scope:
--- `hotstrings.magic_key_space_enabled` and `hotstrings.typed_sums_enabled`.
---
--- FEATURES & RATIONALE:
--- 1. Before them the buffer kept the last word for as long as the user stayed
---    away, and a click did not touch it at all: the first key typed after a
---    pause or a click was read as the continuation of text elsewhere, so every
---    word-start hotstring stayed silent until a delimiter.
--- 2. An arrow or a shortcut used to empty the buffer at an UNKNOWN position,
---    so a word-start hotstring could not fire on the next word either. With
---    its option on the event starts a word (known boundary); off, the word and
---    its start are kept exactly as they were.
--- 3. A tap-hold command (copy, paste, a window switch) never reached the
---    hotstring engine at all. Its option owns it, and every shortcut whose
---    Ctrl, Alt or Super came from a tap-hold, so turning it off keeps the word
---    across "c", tap-hold Ctrl+V, "t★" even while shortcuts reset words.
--- 4. The values are cached: the input path reads them on every keystroke and
---    never touches the disk. The pause rule itself is the shared engine's
---    `idle_resets_word`, which the other two drivers apply too.
--- 5. Setters publish a sparse canonical write before changing runtime state,
---    and the Hotstrings scope adopts and restores every leaf with the others.
--- 6. Ctrl+Backspace deletes the previous word: the caret then sits where that
---    word began, so the next key starts a word whatever the settings say.
---    Alt+Backspace (undo in many editors) and Super+Backspace keep their
---    reset to an unknown start.
--- 7. A field left empty: a bare Enter in a terminal submits the line, and
---    Ctrl+A (outside a terminal) or Ctrl+L in a browser selects the whole
---    text. A Backspace that finds the buffer empty there deleted nothing, so
---    the engine keeps the word start (its line-start reset). Windows and
---    macOS apply the same rules.
--- 8. The undo window is validated by the value schema's declared range and by
---    the shared rule's own domain (hotstrings.engine.backspace_restore), the
---    one the macOS expander applies too, so no driver admits a value another
---    refuses.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Manifest = require("menu.engine.manifest_reader")
local Paths = require("settings.engine.paths")
local Writer = require("core.text.engine.toml_codec.writer")
local Codec = require("core.text.engine.toml_codec")
local Preferences = require("hotstrings.engine.matcher.preferences")
local ConfigOutdated = require("settings.engine.migration.outdated")
local Engine = require("hotstrings.engine.engine")
local DelayRules = require("hotstrings.engine.matcher.delay_rules")
local Monotonic = require("core.logger.engine.monotonic")
local BackspaceRestore = require("hotstrings.engine.backspace_restore")
local Reminder = require("hotstrings.engine.matcher.reminder")
local InsertionPolicy = require("hotstrings.engine.matcher.insertion_policy")
local ConfigKeys = require("settings._generated.keys")
local KEY, LEAF = ConfigKeys.KEY, ConfigKeys.LEAF

local LOG = "hotstrings.word_reset"

local IDLE_PATH = KEY.HOTSTRINGS_IDLE_RESET_SECONDS
local CASCADE_PATH = KEY.HOTSTRINGS_CASCADE_MAX_ARROWS
local RESTORE_WINDOW_PATH = KEY.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS
local RESTORE_WINDOW_FIELD = LEAF.BACKSPACE_RESTORE_WINDOW_MS
local REMINDER_PATH = KEY.HOTSTRINGS_REMINDER_MODE

-- The boolean leaves of [hotstrings] this module owns, each a runtime field of
-- the same name, and the full feature path of each.
local SWITCHES = { LEAF.CLICK_RESETS_WORD, LEAF.ARROW_RESETS_WORD, LEAF.SHORTCUT_RESETS_WORD, LEAF.TAP_HOLD_RESETS_WORD,
	LEAF.BACKSPACE_RESTORE_ENABLED, LEAF.MAGIC_KEY_SPACE_ENABLED, LEAF.TYPED_SUMS_ENABLED }
local SWITCH_PATH = {
	[LEAF.CLICK_RESETS_WORD] = KEY.HOTSTRINGS_CLICK_RESETS_WORD,
	[LEAF.ARROW_RESETS_WORD] = KEY.HOTSTRINGS_ARROW_RESETS_WORD,
	[LEAF.SHORTCUT_RESETS_WORD] = KEY.HOTSTRINGS_SHORTCUT_RESETS_WORD,
	[LEAF.TAP_HOLD_RESETS_WORD] = KEY.HOTSTRINGS_TAP_HOLD_RESETS_WORD,
	[LEAF.BACKSPACE_RESTORE_ENABLED] = KEY.HOTSTRINGS_BACKSPACE_RESTORE_ENABLED,
	[LEAF.MAGIC_KEY_SPACE_ENABLED] = KEY.HOTSTRINGS_MAGIC_KEY_SPACE_ENABLED,
	[LEAF.TYPED_SUMS_ENABLED] = KEY.HOTSTRINGS_TYPED_SUMS_ENABLED,
}

-- The caret keys arrow_resets_word governs, by the hook's control-key name.
-- Home, End, Page Up/Down and Insert keep their unconditional reset.
local ARROWS = { up = true, down = true, left = true, right = true }

-- Control keys that keep their own handling even under Ctrl, Alt or Super:
-- Backspace and Delete then remove text by an unknown amount, Home, End, Page
-- Up/Down and Insert move the caret by an unknown amount, and Tab is the
-- daemon's focus boundary. None of them is governed by an option.
local UNGOVERNED_CHORDS = { backspace = true, delete = true, home = true, ["end"] = true,
	pageup = true, pagedown = true, insert = true, tab = true }

-- Browsers, whose Ctrl+L selects the whole address of the address bar.
local BROWSER_APPS = {
	firefox = true, ["firefox-esr"] = true, librewolf = true, waterfox = true,
	chromium = true, ["chromium-browser"] = true, ["chromium-browse"] = true, ["google-chrome"] = true,
	chrome = true, brave = true, ["brave-browser"] = true, vivaldi = true,
	["vivaldi-stable"] = true, opera = true, ["microsoft-edge"] = true,
	epiphany = true, falkon = true, floorp = true, zen = true,
}

-- Populated once; no preference IO on each keystroke.
local _settings = nil
-- Monotonic time of the last physical keystroke, nil before the first.
local _last_key_ms = nil




-- =========================================
-- =========================================
-- ======= 1/ The settings =================
-- =========================================
-- =========================================

--- Copies the runtime values, so a caller never aliases the cache.
--- @param settings table Validated settings.
--- @return table copy
local function copy_settings(settings)
	local copy = { idle_seconds = settings.idle_seconds, cascade_max_arrows = settings.cascade_max_arrows,
		[RESTORE_WINDOW_FIELD] = settings[RESTORE_WINDOW_FIELD],
		[LEAF.REMINDER_MODE] = settings[LEAF.REMINDER_MODE] }
	for _, key in ipairs(SWITCHES) do copy[key] = settings[key] end
	return copy
end

--- The manifest defaults of every leaf.
--- @return table settings
local function default_settings()
	local defaults = { idle_seconds = Manifest.default_for(IDLE_PATH),
		cascade_max_arrows = Manifest.default_for(CASCADE_PATH),
		[RESTORE_WINDOW_FIELD] = Manifest.default_for(RESTORE_WINDOW_PATH),
		[LEAF.REMINDER_MODE] = Manifest.default_for(REMINDER_PATH) }
	for _, key in ipairs(SWITCHES) do defaults[key] = Manifest.default_for(SWITCH_PATH[key]) end
	return defaults
end

--- Whether a Backspace undo window is admissible: inside the value schema's
--- declared range and the shared rule's domain.
--- @param window_ms any
--- @return boolean valid
--- @return table checked The value check's verdict, for the refusal report.
local function check_restore_window(window_ms)
	local ValueCheck = require("settings.engine.value_check")
	local checked = ValueCheck.check_value(
		ValueCheck.declaration(ValueCheck.KEY.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS), window_ms)
	return checked.ok == true and BackspaceRestore.valid_window_ms(window_ms), checked
end

--- Resolves exactly the leaves consumed here. A value of another shape is
--- an outdated entry: warned once, read as the manifest default and left
--- unmarked for the cleanup.
--- @param document table Decoded canonical configuration.
--- @param mark function|nil Cleanup ownership visitor.
--- @return table settings `{ idle_seconds, cascade_max_arrows, click_resets_word,
---   arrow_resets_word, shortcut_resets_word, tap_hold_resets_word,
---   backspace_restore_enabled, backspace_restore_window_ms, magic_key_space_enabled,
---   typed_sums_enabled, reminder_mode }`.
local function resolve_settings(document, mark)
	local section = ConfigOutdated.settings_table(document.hotstrings, { "hotstrings" }, Logger)
	local idle = section and section.idle_reset_seconds
	if idle ~= nil then
		-- The engine's domain and the shared value schema's declared range.
		local ValueCheck = require("settings.engine.value_check")
		local checked = ValueCheck.check_value(ValueCheck.declaration(ValueCheck.KEY.HOTSTRINGS_IDLE_RESET_SECONDS), idle)
		if not (checked.ok and DelayRules.valid_idle_reset_seconds(idle)) then
			ConfigOutdated.report(IDLE_PATH, string.format("the value is refused (%s, %s..%s s)",
				tostring(checked.reason), tostring(checked.min), tostring(checked.max)), Logger)
			idle = nil
		end
	end
	if idle == nil then idle = Manifest.default_for(IDLE_PATH)
	elseif mark then mark(KEY.HOTSTRINGS, LEAF.IDLE_RESET_SECONDS) end
	assert(DelayRules.valid_idle_reset_seconds(idle), "the manifest default of idle_reset_seconds must be valid")

	local arrows = section and section.cascade_max_arrows
	if arrows ~= nil and not Engine.valid_cascade_max_arrows(arrows) then
		ConfigOutdated.report(CASCADE_PATH, "the value is not a whole number from 1 to 10", Logger)
		arrows = nil
	end
	if arrows == nil then arrows = Manifest.default_for(CASCADE_PATH)
	elseif mark then mark(KEY.HOTSTRINGS, LEAF.CASCADE_MAX_ARROWS) end
	assert(Engine.valid_cascade_max_arrows(arrows), "the manifest default of cascade_max_arrows must be valid")

	local window = section and section[RESTORE_WINDOW_FIELD]
	if window ~= nil then
		local valid, checked = check_restore_window(window)
		if not valid then
			ConfigOutdated.report(RESTORE_WINDOW_PATH, string.format("the value is refused (%s, %s..%s ms)",
				tostring(checked.reason), tostring(checked.min), tostring(checked.max)), Logger)
			window = nil
		end
	end
	if window == nil then window = Manifest.default_for(RESTORE_WINDOW_PATH)
	elseif mark then mark(KEY.HOTSTRINGS, RESTORE_WINDOW_FIELD) end
	assert(check_restore_window(window), "the manifest default of backspace_restore_window_ms must be valid")

	local reminder = section and section[LEAF.REMINDER_MODE]
	if reminder ~= nil and not Reminder.is_mode(reminder) then
		ConfigOutdated.report(REMINDER_PATH, "the value is not off, reminder or strict", Logger)
		reminder = nil
	end
	if reminder == nil then reminder = Manifest.default_for(REMINDER_PATH)
	elseif mark then mark(KEY.HOTSTRINGS, LEAF.REMINDER_MODE) end
	assert(Reminder.is_mode(reminder), "the manifest default of reminder_mode must be a mode")

	local settings = { idle_seconds = idle, cascade_max_arrows = arrows, [RESTORE_WINDOW_FIELD] = window,
		[LEAF.REMINDER_MODE] = reminder }
	for _, key in ipairs(SWITCHES) do
		local path = SWITCH_PATH[key]
		local value = section and section[key]
		if value ~= nil and type(value) ~= "boolean" then
			ConfigOutdated.report(path, "the value is not a boolean", Logger)
			value = nil
		end
		if value == nil then value = Manifest.default_for(path)
		elseif mark then mark("hotstrings", key) end
		assert(type(value) == "boolean", "the manifest default of " .. key .. " must be a boolean")
		settings[key] = value
	end
	return settings
end

--- Captures one validated source for a conditional sparse write.
--- @return table settings
--- @return table source
local function read_settings()
	local content, status, detail = Writer.read_classified(Paths.config("config.toml"))
	assert(status == "ok" or status == "absent", "word-reset configuration is unreadable: " .. tostring(detail))
	local decoded = Codec.decode(content or "")
	assert(type(decoded) == "table", "word-reset configuration is malformed")
	return resolve_settings(decoded), { status = status, content = content }
end

--- Marks the same canonical values used by initialization and setters.
--- @param document table Decoded configuration.
--- @param mark function Exact ownership visitor.
function M.mark_config_reads(document, mark)
	resolve_settings(document, mark)
end

--- Reloads the runtime values only after their canonical source is validated.
--- @return boolean acknowledged
function M.refresh()
	local called, value = pcall(read_settings)
	if not called then
		Logger.error(LOG, "Word-reset configuration refresh refused: %s.", tostring(value))
		return false
	end
	_settings = value
	return true
end

--- Makes a scope's validated candidate effective before its file is published.
--- @param document table Decoded configuration candidate.
--- @return boolean adopted
function M.adopt_configuration(document)
	local called, value = pcall(resolve_settings, document)
	if not called then
		Logger.error(LOG, "Candidate word-reset configuration refused: %s.", tostring(value))
		return false
	end
	_settings = value
	return true
end

--- The runtime values, for a scope to restore after a refused publication.
--- @return table snapshot
function M.snapshot()
	return copy_settings(M.current())
end

--- Restores the exact runtime values a scope captured.
--- @param snapshot table Value returned by snapshot().
--- @return boolean restored
function M.restore_configuration(snapshot)
	if type(snapshot) ~= "table" or not DelayRules.valid_idle_reset_seconds(snapshot.idle_seconds)
		or not Engine.valid_cascade_max_arrows(snapshot.cascade_max_arrows)
		or not BackspaceRestore.valid_window_ms(snapshot[RESTORE_WINDOW_FIELD])
		or not Reminder.is_mode(snapshot[LEAF.REMINDER_MODE]) then return false end
	for _, key in ipairs(SWITCHES) do
		if type(snapshot[key]) ~= "boolean" then return false end
	end
	_settings = copy_settings(snapshot)
	return true
end

--- The cached values, read once. A configuration that cannot be read leaves
--- every leaf on its manifest default until an explicit refresh succeeds, and
--- the fallback is cached so the input path never retries the disk per keystroke.
--- @return table settings
function M.current()
	if _settings == nil and not M.refresh() then
		Logger.error(LOG, "Word-reset configuration is unreadable; the defaults apply until a refresh succeeds.")
		_settings = default_settings()
	end
	return _settings
end

--- @return number seconds Pause after which a key starts a new word; 0 = never.
function M.idle_seconds()
	return M.current().idle_seconds
end

--- @return number arrows How many expansions a chain may hold, the first one
---   included; 1 = a single expansion, no cascade.
function M.cascade_max_arrows()
	return M.current().cascade_max_arrows
end

--- @return boolean Whether a click starts a new word.
function M.click_resets_word()
	return M.current().click_resets_word
end

--- @return boolean Whether Left, Right, Up or Down starts a new word.
function M.arrow_resets_word()
	return M.current().arrow_resets_word
end

--- @return boolean Whether a key struck under Ctrl, Alt or Super starts a new word.
function M.shortcut_resets_word()
	return M.current().shortcut_resets_word
end

--- @return boolean Whether a tap-hold command, or a shortcut under a tap-hold
---   hold, starts a new word.
function M.tap_hold_resets_word()
	return M.current().tap_hold_resets_word
end

--- @return boolean Whether a space follows a hotstring the magic key expanded.
function M.magic_key_space_enabled()
	return M.current()[LEAF.MAGIC_KEY_SPACE_ENABLED]
end

--- @return boolean Whether « = » typed after a sum writes its result.
function M.typed_sums_enabled()
	return M.current()[LEAF.TYPED_SUMS_ENABLED]
end

--- @return boolean Whether a Backspace right after an expansion undoes it.
function M.backspace_restore_enabled()
	return M.current()[LEAF.BACKSPACE_RESTORE_ENABLED]
end

--- @return number window_ms How long after an expansion, inclusive, a
---   Backspace still undoes it.
function M.backspace_restore_window_ms()
	return M.current()[RESTORE_WINDOW_FIELD]
end

--- @return string mode What a text typed by hand although a hotstring produces
---   it does: "off", "reminder" or "strict".
function M.reminder_mode()
	return M.current()[LEAF.REMINDER_MODE]
end

--- Publishes one sparse leaf, then the runtime value.
--- @param path string Feature path.
--- @param key string Runtime field.
--- @param value any Validated value.
--- @return boolean committed
local function persist(path, key, value)
	-- The hotstrings scope owns these leaves while it holds the preferences.
	if Preferences.is_acquired() then
		Logger.error(LOG, "Word-reset change refused: a hotstring configuration scope is still pending.")
		return false
	end
	local owner, staged = _settings, nil
	local called, committed, detail = pcall(function()
		local source
		staged, source = read_settings()
		return Writer.batch_write(Paths.config("config.toml"),
			{ Manifest.sparse_operation(path, value) }, nil, source)
	end)
	if not called or committed ~= true then
		Logger.error(LOG, "Word-reset change was not persisted: %s.", tostring(called and detail or committed))
		return false
	end
	-- Publish the complete image used for the write, unless a re-entrant
	-- configuration owner already replaced the runtime cache.
	if _settings == owner then
		staged[key] = value
		_settings = staged
	end
	Logger.info(LOG, "%s set to %s.", path, tostring(value))
	return true
end

--- Sets one boolean leaf.
--- @param key string One of SWITCHES.
--- @param enabled boolean
--- @return boolean committed
local function set_switch(key, enabled)
	if type(enabled) ~= "boolean" then
		Logger.warn(LOG, "Invalid value '%s' for hotstrings.%s refused.", tostring(enabled), key)
		return false
	end
	return persist(SWITCH_PATH[key], key, enabled)
end

--- Sets the pause after which a key starts a new word.
--- @param seconds number Non-negative seconds; 0 disables the reset.
--- @return boolean committed
function M.set_idle_seconds(seconds)
	local ValueCheck = require("settings.engine.value_check")
	if not DelayRules.valid_idle_reset_seconds(seconds)
		or not ValueCheck.check_value(ValueCheck.declaration(ValueCheck.KEY.HOTSTRINGS_IDLE_RESET_SECONDS), seconds).ok then
		Logger.warn(LOG, "Invalid idle delay '%s' refused.", tostring(seconds))
		return false
	end
	return persist(IDLE_PATH, "idle_seconds", seconds)
end

--- Sets the cascade's longest chain.
--- @param arrows number Whole number from 1 (a single expansion, no cascade) to 10.
--- @return boolean committed
function M.set_cascade_max_arrows(arrows)
	if not Engine.valid_cascade_max_arrows(arrows) then
		Logger.warn(LOG, "Invalid cascade arrow count '%s' refused.", tostring(arrows))
		return false
	end
	return persist(CASCADE_PATH, LEAF.CASCADE_MAX_ARROWS, arrows)
end

--- Sets whether a click starts a new word.
--- @param enabled boolean
--- @return boolean committed
function M.set_click_resets_word(enabled)
	return set_switch(LEAF.CLICK_RESETS_WORD, enabled)
end

--- Flips the click setting.
--- @return boolean committed
function M.toggle_click_resets_word()
	return M.set_click_resets_word(not M.click_resets_word())
end

--- Sets whether an arrow starts a new word.
--- @param enabled boolean
--- @return boolean committed
function M.set_arrow_resets_word(enabled)
	return set_switch(LEAF.ARROW_RESETS_WORD, enabled)
end

--- Flips the arrow setting.
--- @return boolean committed
function M.toggle_arrow_resets_word()
	return M.set_arrow_resets_word(not M.arrow_resets_word())
end

--- Sets whether a shortcut starts a new word.
--- @param enabled boolean
--- @return boolean committed
function M.set_shortcut_resets_word(enabled)
	return set_switch(LEAF.SHORTCUT_RESETS_WORD, enabled)
end

--- Flips the shortcut setting.
--- @return boolean committed
function M.toggle_shortcut_resets_word()
	return M.set_shortcut_resets_word(not M.shortcut_resets_word())
end

--- Sets whether a tap-hold command or a shortcut under a tap-hold hold starts
--- a new word.
--- @param enabled boolean
--- @return boolean committed
function M.set_tap_hold_resets_word(enabled)
	return set_switch(LEAF.TAP_HOLD_RESETS_WORD, enabled)
end

--- Flips the tap-hold setting.
--- @return boolean committed
function M.toggle_tap_hold_resets_word()
	return M.set_tap_hold_resets_word(not M.tap_hold_resets_word())
end

--- Sets whether a Backspace right after an expansion undoes it.
--- @param enabled boolean
--- @return boolean committed
function M.set_backspace_restore_enabled(enabled)
	return set_switch(LEAF.BACKSPACE_RESTORE_ENABLED, enabled)
end

--- Flips the Backspace undo.
--- @return boolean committed
function M.toggle_backspace_restore_enabled()
	return M.set_backspace_restore_enabled(not M.backspace_restore_enabled())
end

--- Sets whether a space follows a hotstring the magic key expanded.
--- @param enabled boolean
--- @return boolean committed
function M.set_magic_key_space_enabled(enabled)
	return set_switch(LEAF.MAGIC_KEY_SPACE_ENABLED, enabled)
end

--- Flips the space after a hotstring the magic key expanded.
--- @return boolean committed
function M.toggle_magic_key_space_enabled()
	return M.set_magic_key_space_enabled(not M.magic_key_space_enabled())
end

--- Sets whether « = » typed after a sum writes its result.
--- @param enabled boolean
--- @return boolean committed
function M.set_typed_sums_enabled(enabled)
	return set_switch(LEAF.TYPED_SUMS_ENABLED, enabled)
end

--- Flips the result written after a typed sum.
--- @return boolean committed
function M.toggle_typed_sums_enabled()
	return M.set_typed_sums_enabled(not M.typed_sums_enabled())
end

--- Sets what a text typed by hand although a hotstring produces it does.
--- @param mode string "off", "reminder" or "strict".
--- @return boolean committed
function M.set_reminder_mode(mode)
	if not Reminder.is_mode(mode) then
		Logger.warn(LOG, "Invalid reminder mode '%s' refused.", tostring(mode))
		return false
	end
	return persist(REMINDER_PATH, LEAF.REMINDER_MODE, mode)
end

--- Sets how long after an expansion a Backspace still undoes it.
--- @param window_ms number Whole milliseconds within the declared range.
--- @return boolean committed
function M.set_backspace_restore_window_ms(window_ms)
	if not check_restore_window(window_ms) then
		Logger.warn(LOG, "Invalid Backspace undo window '%s' refused.", tostring(window_ms))
		return false
	end
	return persist(RESTORE_WINDOW_PATH, RESTORE_WINDOW_FIELD, window_ms)
end

--- Parses a free entry typed in the menu prompt through the shared value
--- check: a decimal point or comma, surrounding blanks ignored, within the
--- declared range of hotstrings.idle_reset_seconds.
--- @param text string|nil Raw prompt answer.
--- @return number|nil seconds Valid value, or nil when the text is not one.
function M.parse_seconds(text)
	local ValueCheck = require("settings.engine.value_check")
	local typed = ValueCheck.parse_entry(ValueCheck.declaration(ValueCheck.KEY.HOTSTRINGS_IDLE_RESET_SECONDS), text)
	if not typed.ok then return nil end
	return typed.value
end




-- =========================================
-- =========================================
-- ======= 2/ The input path ===============
-- =========================================
-- =========================================

--- Stamps one physical keystroke and tells whether the pause before it starts
--- a new word. Called for every key the hotstring path observes, so a pause is
--- measured from the last key of any kind.
--- @param now_ms number Monotonic time of this keystroke.
--- @return boolean idle Whether the caller must reset its buffer at a word start.
function M.observe_key(now_ms)
	local previous = _last_key_ms
	_last_key_ms = now_ms
	return DelayRules.idle_resets_word(previous, now_ms, M.idle_seconds(), Monotonic.resolution_ms())
end

--- Forgets the last keystroke time (tests and a restarted input session).
function M.forget_last_key()
	_last_key_ms = nil
end

--- The last dot-separated part of an application id, lowercase.
--- @param app_id string|nil Focused application id or WM_CLASS.
--- @return string|nil
local function app_key(app_id)
	if type(app_id) ~= "string" or app_id == "" then return nil end
	return app_id:lower():match("([^%.]+)$")
end

--- Whether the focused application is a terminal emulator, whose line editor
--- submits on Enter and ignores a Backspace at the start of the prompt.
--- @param app_id string|nil Focused application id or WM_CLASS.
--- @return boolean
function M.is_terminal_app(app_id)
	return InsertionPolicy.shipped("linux").rule(app_id).id == "terminal"
end

--- Whether the focused application is a known browser, whose address bar
--- selects an inline completion after the caret.
--- @param app_id string|nil Focused application id or WM_CLASS.
--- @return boolean
function M.is_browser_app(app_id)
	return BROWSER_APPS[app_key(app_id)] == true
end

--- Whether a Backspace event is the delete-previous-word chord: Ctrl held,
--- Shift allowed, no Alt, AltGr or Super.
--- @param detail table|nil `{ mods }` as the hook reports it.
--- @return boolean
function M.deletes_previous_word(detail)
	local mods = type(detail) == "table" and type(detail.mods) == "table" and detail.mods or {}
	return mods.ctrl == true and mods.alt ~= true and mods.altgr ~= true and mods.meta ~= true
end

--- Whether a shortcut selects the whole text of the focused field: Ctrl+A
--- outside a terminal, Ctrl+L in a browser (its address bar).
--- @param detail table|nil `{ key, mods }` as the hook reports it.
--- @param app_id string|nil Focused application id.
--- @return boolean
local function selects_whole_field(detail, app_id)
	if type(detail) ~= "table" or type(detail.key) ~= "string" or not M.deletes_previous_word(detail) then
		return false
	end
	if detail.mods.shift == true then return false end
	local key = detail.key:lower()
	if key == "a" then return not M.is_terminal_app(app_id) end
	return key == "l" and BROWSER_APPS[app_key(app_id)] == true
end

--- Applies a typed character that may leave an empty line: a bare Enter in a
--- terminal submits the line and the prompt after it is empty, so the engine
--- restarts at a word start and at the start of that line.
--- @param engine table Hotstring engine (`reset(at_word_start, at_line_start)`).
--- @param ch string The character just typed.
--- @param app_id string|nil Focused application id.
--- @return boolean applied
function M.apply_typed_newline(engine, ch, app_id)
	if ch ~= "\n" or not M.is_terminal_app(app_id) then return false end
	-- A submitted line is a navigation for the AI context, as an Enter is.
	engine:reset(true, true, "navigation", "elsewhere")
	return true
end

--- Names the option that governs a control-key event, if any.
---
--- An arrow is an arrow whatever is held with it and wherever it came from (a
--- navigation-layer arrow included). A shortcut is any other key struck under
--- Ctrl, Alt or Super, Shift added or not: the hook's "shortcut" event, or a
--- control key such as Enter, Escape or F5 reported with those modifiers. AltGr
--- and Shift alone are typing and never reach here as a shortcut. The hook flags
--- `tap_hold` when the chord's Ctrl, Alt or Super, or the key itself, came from
--- the tap-hold engine: that option then owns it, not the shortcut one.
--- @param key_name string The hook's control-key name, or "shortcut".
--- @param detail table|nil `{ mods, tap_hold }` as the hook reports it.
--- @return string|nil owner "arrow", "shortcut", "tap_hold", or nil when no
---   option governs the event and its own handling stands.
function M.control_owner(key_name, detail)
	if ARROWS[key_name] then return "arrow" end
	local mods = type(detail) == "table" and type(detail.mods) == "table" and detail.mods or {}
	local chord = key_name == "shortcut"
		or (not UNGOVERNED_CHORDS[key_name] and (mods.ctrl == true or mods.alt == true or mods.meta == true))
	if not chord then return nil end
	if type(detail) == "table" and detail.tap_hold == true then return "tap_hold" end
	return "shortcut"
end

--- Applies a control key that does not edit the buffer by one character (a
--- bare Backspace is the caller's) to the hotstring engine.
---
--- A governed event resets at a word start when its option is on and leaves
--- the buffer and its start exactly as they were when it is off. Every other
--- control key keeps its unconditional reset: Escape leaves the caret where it
--- was (word start), the others move it by an unknown amount.
--- Ctrl+Backspace is no option's: it always starts a word. A shortcut that
--- selects the whole field also tells the engine the line is empty.
--- @param engine table Hotstring engine (`reset(at_word_start, at_line_start)`).
--- @param key_name string The hook's control-key name, or "shortcut".
--- @param detail table|nil As for control_owner().
--- @param app_id string|nil Focused application id.
--- @return string effect "word_start", "unknown" or "kept".
function M.apply_control(engine, key_name, detail, app_id)
	-- A Backspace under a modifier removes text by an unknown amount: the AI
	-- context no longer describes the field and is forgotten by the reset. Every
	-- other control key is a navigation, which the AI context treats by its own
	-- preference whatever the word-reset options decide for the hotstring buffer.
	local ai_effect = key_name ~= "backspace" and "navigation" or nil
	if key_name == "backspace" and M.deletes_previous_word(detail) then
		engine:reset(true, nil, nil, "word_deleted")
		return "word_start"
	end
	local owner = M.control_owner(key_name, detail)
	if owner ~= nil and not M.current()[owner .. "_resets_word"] then
		-- The word is kept, the caret still moved: what follows is typed elsewhere.
		engine:forget_hand_typed()
		if ai_effect then engine:navigated() end
		return "kept"
	end
	local at_word_start = owner ~= nil or key_name == "escape"
	engine:reset(at_word_start, owner ~= nil and key_name == "shortcut" and selects_whole_field(detail, app_id),
		ai_effect, key_name == "backspace" and "gone" or nil)
	return at_word_start and "word_start" or "unknown"
end

-- The final key of a catalogue combination, as the catalogue spells it.
local function combo_key(combo)
	if type(combo) ~= "string" then return nil end
	return combo:match("([^+]+)$")
end

local ARROW_COMBO_KEYS = { Left = true, Right = true, Up = true, Down = true }
local DELIMITER_COMBO_KEYS = { Return = "enter", Tab = "tab" }

--- Whether a catalogue combination is an arrow under any modifier (the declared
--- arrow policy applies to every origin: physical, remap, gesture, tap-hold).
--- @param combo string|nil X keysym combination such as "Left" or "ctrl+Right".
--- @return boolean
function M.is_arrow_combo(combo)
	return ARROW_COMBO_KEYS[combo_key(combo)] == true
end

--- The hook's control-key name for a delimiter a catalogue combination presses.
--- @param combo string|nil
--- @return string|nil name "enter" or "tab", or nil for any other combination.
function M.delimiter_key(combo)
	return DELIMITER_COMBO_KEYS[combo_key(combo)]
end

--- Applies the arrow policy to an arrow the catalogue emitted and the virtual
--- keyboard acknowledged. The keys never reach the hook, so this is the only
--- place the engine hears of them. hotstrings.arrow_resets_word decides the
--- word, whoever asked for the arrow; the AI context follows its own navigation
--- preference through the engine.
--- @param engine table Hotstring engine.
--- @param combo string|nil The emitted combination.
--- @return string effect "word_start", "kept", or "not_arrow".
function M.apply_emitted_combo(engine, combo)
	if not M.is_arrow_combo(combo) then return "not_arrow" end
	if not M.arrow_resets_word() then
		engine:navigated()
		return "kept"
	end
	engine:reset(true, nil, "navigation")
	return "word_start"
end

--- Applies a tap-hold key's own command (copy, paste, a window switch: any
--- catalogue action the engine could not express as a typed key) to the
--- hotstring engine. Its keys go straight to the virtual keyboard and never
--- reach the hook, so this is the only place the engine hears of it.
--- @param engine table Hotstring engine (`reset(at_word_start)`).
--- @param binding string|nil The binding the tap-hold manager ran the action
---   for: "tap_hold__<key>", or "tap_hold" for one without its key identity.
--- @return string effect "word_start", "kept", or "not_tap_hold" for an action
---   another owner ran (a key combination).
function M.apply_tap_action(engine, binding)
	if binding ~= "tap_hold" and not (type(binding) == "string" and binding:match("^tap_hold__")) then
		return "not_tap_hold"
	end
	-- The command's keys may move the caret or change text: a navigation for the
	-- AI context, whatever the hotstring option decides.
	if not M.tap_hold_resets_word() then
		engine:navigated()
		return "kept"
	end
	engine:reset(true, nil, "navigation")
	return "word_start"
end

--- Decides what a focus change of the compositor poll does to the word being
--- typed. Another window, or a change right after Tab, Shift+Tab, Return or a
--- word-starting click, starts a word. A title change of the same window keeps
--- the word when the field stays admitted and unprotected: a browser retitles
--- while its address bar is typed in, and emptying the buffer there lost « ab »
--- of « abc★ » (maintainer report of 2026-12-09). Any other change empties the
--- buffer at an unknown start. The two probes run only for a title change.
--- @param change table { moved = boolean, navigated = boolean,
---   protected = function -> boolean, admitted = function -> boolean }.
--- @return string effect "word_start", "kept" or "unknown_start".
function M.focus_change_effect(change)
	assert(type(change) == "table", "focus_change_effect needs a change")
	assert(type(change.protected) == "function" and type(change.admitted) == "function",
		"focus_change_effect needs its protected and admitted probes")
	if change.moved == true or change.navigated == true then return "word_start" end
	if change.protected() == false and change.admitted() == true then return "kept" end
	return "unknown_start"
end

return M
