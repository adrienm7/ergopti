--- hotstrings/ui/hotstring_editor/bridge.lua

--- ==============================================================================
--- BRIDGE HANDLER: Hotstring Editor
--- DESCRIPTION:
--- Hosts _shared/ui/hotstring_editor/ — the window where a user writes their own
--- hotstrings. Bridge name: "hsEditor".
---
--- WHY THIS FILE WAS REWRITTEN RATHER THAN EXTENDED:
--- The window is ONE shared HTML/JS application; both Lua drivers host the same
--- files. Everything a user sees is therefore identical by construction, and the
--- only thing that can differ is the bridge. This one differed completely.
---
--- It answered `ready` with `{hotstrings, groups, config_dir}`. The shared script
--- reads `{sections, trigger_char, star, compact_view, auto_close,
--- default_section, default_priority, open_mode}` and not one of the three keys
--- it was sent — `window.initData` assigns the payload to `D` and `render()` walks
--- `D.sections`, which was nil. **The editor opened empty on Linux, every time.**
--- It also called `state.config.get_all_hotstrings()`, a function that does not
--- exist on this driver, through a `:` on a module of flat functions.
---
--- It had no branch for `save_pref` or `window_focus`, so the compact-view toggle
--- and the focus tracking silently did nothing. And it dispatched on `refresh`,
--- `delete`, `test` and `duplicate` — four actions the shared UI never sends. The
--- `delete` branch persisted to disk and could not be reached, which is exactly
--- the kind of thing that answers "does Linux support deleting a hotstring?" with
--- a yes it has not earned.
---
--- The contract below is macOS's, because macOS is the driver whose editor works.
---
--- FEATURES & RATIONALE:
--- 1. One file, one group. Personal hotstrings live in `personal.toml` inside the
---    hotstrings config directory, which the loader turns into the `personal`
---    category the menu already shows. Writing them anywhere else would produce a
---    category the rest of the driver does not know about.
--- 2. Whole-file writes. The UI sends its entire model on every save — that is
---    what `persist()` in the shared script builds — so the file is replaced, not
---    merged. Merging would resurrect entries the user just deleted.
--- 3. Preferences persist. `compact_view` and the rest come back to a window that
---    reopens the way it was left; a preference that resets is a preference the
---    user sets once and then works around.
--- ==============================================================================

local M = {}
M.bridge_name = "hsEditor"

local Logger = require("core.logger.engine.shim")
local Storage = require("core.fs.adapters.storage")
local MagicKey = require("hotstrings.engine.magic_key")
local Json = require("core.text.engine.json")
local ActionEntry = require("hotstrings.engine.matcher.action_entry")
local EditorRequests = require("hotstrings.engine.editor.requests")

local LOG = "bridge.hsEditor"
local APP_NAME = "hotstring_editor"

-- The file personal hotstrings live in, inside the hotstrings config directory.
-- The stem IS the category id: the loader groups by file stem, so this name is
-- what makes these entries the "personal" category the menu renders.
local PERSONAL_FILE = "personal.toml"

-- The category the shared priority table scores personal hotstrings under, used
-- for the placeholder the priority field shows when an entry inherits.
local PERSONAL_CATEGORY = "personal"

-- Preferences the editor asks us to remember, and their defaults. Declared as a
-- set so an unknown key from the UI is refused rather than written: the bridge is
-- a storage boundary and the page is the least trusted thing on the other side.
local PREF_DEFAULTS = {
	compact_view    = false,
	auto_close      = false,
	default_section = "",
}

-- Where preferences live. Namespaced so they cannot collide with the hotstring
-- category toggles, which share the same storage.
local PREF_PREFIX = "hotstring_editor."

-- The app name this bridge's page lives under in _shared/ui/. Named once: it is
-- both the directory the HTML is read from and the key eval_js pushes to, and a
-- second spelling of it is what made the settings window open on an error page.
local APP_NAME = "hotstring_editor"

-- How the window was opened, decided by whoever opened it. The shared page sends
-- `ready` with an empty data object, so it cannot tell the host anything here —
-- reading the mode off the message meant "shortcut" was unreachable and the
-- quick-add flow the page gates on it could never run.
local _pending_mode = "menu"
-- What the hotstring palette asked the next opening to show, or nil.
local _pending_intent = nil

-- Lazily-loaded codecs. Required at call time rather than at load so a driver
-- missing the codec still boots and reports the failure when the window opens.
local _writer, _reader = nil, nil
local _opening = nil

-- Whether the last save of the current page was refused. The page's shortcut
-- auto-close sends `close` right after `save` without reading its answer, so
-- closing then would destroy the only copy of the draft.
local _save_refused = false

--- @return table|nil
local function get_writer()
	if _writer then return _writer end
	local ok, mod = pcall(require, "core.text.engine.toml_codec.writer")
	if ok and type(mod) == "table" and type(mod.write) == "function" then _writer = mod end
	return _writer
end

--- @return table|nil
local function get_reader()
	if _reader then return _reader end
	local ok, mod = pcall(require, "core.text.engine.toml.reader")
	if ok and type(mod) == "table" and type(mod.parse) == "function" then _reader = mod end
	return _reader
end





-- =========================================
-- =========================================
-- ======= 1/ Where the file lives =========
-- =========================================
-- =========================================

--- The absolute path of the personal hotstrings file.
---
--- Through the config module rather than rebuilding the path here: it is the
--- module that decides where a user's hotstrings live, and a second opinion about
--- that is a second place for them to end up.
--- @param state table Daemon state.
--- @return string|nil
local function personal_path(state)
	local config = state and state.config
	if type(config) ~= "table" or type(config.get_config_dir) ~= "function" then
		Logger.error(LOG, "No hotstrings config module in the daemon state — the editor cannot save.")
		return nil
	end
	-- A DOT, not a colon. These are flat module functions; calling them with `:`
	-- passes the module as the first argument, which is the bug that made every
	-- category read as enabled in the settings-window bridge.
	local dir = config.get_config_dir()
	if type(dir) ~= "string" or dir == "" then
		Logger.error(LOG, "The hotstrings config directory is unset — the editor cannot save.")
		return nil
	end
	return dir .. "/" .. PERSONAL_FILE
end

--- Reads a stored preference, falling back to its declared default.
--- @param key string
--- @return boolean|string
local function pref(key)
	local stored = Storage.get(PREF_PREFIX .. key, nil)
	if type(stored) ~= type(PREF_DEFAULTS[key]) then return PREF_DEFAULTS[key] end
	return stored
end

--- Reads one editor preference.
---
--- Published so the tray menu reads the same store the page does. Both drivers
--- expose these two preferences as menu rows; on this one they were readable
--- only from inside the page, which sends `save_pref` for the compact-view
--- toggle alone — so "default section" and "close after adding" were frozen at
--- their declared defaults with no way to reach them.
--- @param key string One of the PREF_DEFAULTS keys.
--- @return boolean|string|nil
function M.get_pref(key)
	if PREF_DEFAULTS[key] == nil then
		Logger.error(LOG, "get_pref(): '%s' is not an editor preference.", tostring(key))
		return nil
	end
	return pref(key)
end

--- Writes one editor preference.
--- @param key string
--- @param value boolean|string
--- @return boolean
function M.set_pref(key, value)
	if PREF_DEFAULTS[key] == nil then
		Logger.error(LOG, "set_pref(): '%s' is not an editor preference.", tostring(key))
		return false
	end
	-- Typed against the declared default rather than accepted as-is: a string
	-- where a boolean belongs is truthy in Lua, so "false" would read as on.
	if type(value) ~= type(PREF_DEFAULTS[key]) then
		Logger.error(LOG, "set_pref(): '%s' expects a %s, got %s.",
			key, type(PREF_DEFAULTS[key]), type(value))
		return false
	end
	local ok = Storage.set(PREF_PREFIX .. key, value)
	if not ok then
		Logger.error(LOG, "Editor preference '%s' could not be persisted.", key)
		return false
	end
	Logger.debug(LOG, "Editor preference %s: %s.", key, tostring(value))
	return true
end





-- =========================================
-- =========================================
-- ======= 2/ Reading, for the UI ==========
-- =========================================
-- =========================================

--- Whether the retained display belongs to the manager's current page and route.
--- @param opening table|nil Retained source and trusted window epoch.
--- @param state table Daemon state.
--- @param context table|nil Trusted manager routing context.
--- @return boolean current
local function opening_current(opening, state, context)
	if type(opening) ~= "table" or personal_path(state) ~= opening.path
		or type(context) ~= "table" or context.app_name ~= APP_NAME
		or context.epoch ~= opening.epoch then return false end
	local ok, Manager = pcall(require, "core.ui.ui.webview_manager")
	if not ok or type(Manager.current_epoch) ~= "function" then return false end
	local read_ok, epoch = pcall(Manager.current_epoch, APP_NAME)
	return read_ok and type(epoch) == "number" and epoch > 0 and epoch % 1 == 0
		and epoch == opening.epoch
end

--- Captures the exact source whose model will be displayed, including proven absence.
--- @param state table Daemon state.
--- @param context table|nil Trusted manager routing context.
--- @return table|nil opening
local function capture_opening(state, context)
	local path, writer, reader = personal_path(state), get_writer(), get_reader()
	if not path or type(writer) ~= "table" or type(writer.read_classified) ~= "function"
		or type(reader) ~= "table" or type(reader.parse_text) ~= "function" then return nil end
	local candidate = { path = path, epoch = type(context) == "table" and context.epoch or nil }
	if not opening_current(candidate, state, context) then return nil end
	local ok, content, status = pcall(writer.read_classified, path)
	if not ok or (status ~= "ok" and status ~= "absent")
		or (status == "ok" and type(content) ~= "string")
		or (status == "absent" and content ~= nil) then return nil end
	local parsed = { meta = {}, sections_order = {}, sections = {} }
	if status == "ok" then
		local codec_ok, codec = pcall(require, "core.text.engine.toml_codec")
		if not codec_ok or type(codec.decode) ~= "function" then return nil end
		local valid, document = pcall(codec.decode, content)
		if not valid or type(document) ~= "table" then return nil end
		local parse_ok, projection, committed = pcall(reader.parse_text, content)
		if not parse_ok or committed ~= true or type(projection) ~= "table"
			or type(projection.meta) ~= "table" or type(projection.sections_order) ~= "table"
			or type(projection.sections) ~= "table" then return nil end
		parsed = projection
	end
	if not opening_current(candidate, state, context) then return nil end
	candidate.source, candidate.parsed = { status = status, content = content }, parsed
	return candidate
end

--- Builds the payload `window.initData` reads.
---
--- Every key here is one the shared script destructures. That is the whole
--- correctness condition, and the reason the previous payload — three keys, none
--- of them read — produced an empty window while every branch of this file looked
--- like it worked.
--- @param state table Daemon state.
--- @param open_mode string|nil "menu" or "shortcut".
--- @param parsed table Projection of the exact displayed source.
--- @return table
local function build_payload(state, open_mode, parsed, opening)
	opening.row_origins = {}
	local row_number = 0
	local sections = {}

	if type(parsed) == "table" and type(parsed.sections_order) == "table" then
		for _, name in ipairs(parsed.sections_order) do
			-- "-" is the menu's separator marker in a sections_order list. It is
			-- not a section, and rendering it would put an unnamed empty group in
			-- the editor.
			local sec = name ~= "-" and type(parsed.sections) == "table" and parsed.sections[name] or nil
			if type(sec) == "table" then
				local entries = {}
				for _, e in ipairs(type(sec.entries) == "table" and sec.entries or {}) do
					row_number = row_number + 1
					local id = "row:" .. row_number
					opening.row_origins[id] = { section = name, trigger = e.trigger }
					entries[#entries + 1] = {
						origin_id         = id,
						trigger           = type(e.trigger) == "string" and e.trigger or "",
						output            = type(e.output) == "string" and e.output or "",
						is_word           = e.is_word == true,
						auto_expand       = e.auto_expand == true,
						is_case_sensitive = e.is_case_sensitive == true,
						final_result      = e.final_result == true,
						is_case_sensitive_strict = e.is_case_sensitive_strict == true,
						template          = e.template == true,
						-- Omitted rather than defaulted when absent: nil means "inherit
						-- the source default", and writing a number here would silently
						-- pin every entry to whatever that default happened to be.
						priority          = type(e.priority) == "number" and e.priority or nil,
						action            = e.action,
						workflow          = e.workflow,
						erase_trigger     = ActionEntry.erase_of(e),
						-- Off when the file says `enabled = false`.
						enabled           = e.enabled ~= false,
					}
				end
				sections[#sections + 1] = {
					name        = name,
					description = type(sec.description) == "string" and sec.description or name,
					-- An explicit array: an empty Lua table encodes as {}, and the
					-- page's entries.forEach then threw inside render(), which left
					-- every later section undrawn and the shortcut form unopened.
					entries     = Json.array(entries),
				}
			end
		end
	end

	-- The placeholder the priority field shows for an entry that inherits. From
	-- the shared table, never a literal: the number lives in
	-- _shared/hotstrings/data/catalogue/priority.json and a copy here would be a second
	-- answer to a question with one.
	local default_priority = nil
	local ok_prio, Priority = pcall(require, "hotstrings.engine.priority")
	if ok_prio and type(Priority.source_priority) == "function" then
		local ok_value, value = pcall(Priority.source_priority, PERSONAL_CATEGORY)
		if ok_value and type(value) == "number" then default_priority = value end
	end

	local star = MagicKey.marker()
	return {
		-- An explicit array for the same reason: a personal file that is absent
		-- or has no section gave D.sections = {}, with no forEach or findIndex.
		sections         = Json.array(sections),
		row_identity     = true,
		-- The key in effect, which is the user's if they chose one. `star` stays
		-- the shipped character: the UI uses it for the literal it inserts from its
		-- symbol palette, and that must not drift when someone rebinds the trigger.
		trigger_char     = MagicKey.get(),
		star             = star,
		compact_view     = pref("compact_view") == true,
		auto_close       = pref("auto_close") == true,
		default_section  = pref("default_section"),
		default_priority = default_priority,
		open_mode        = open_mode or "menu",
		-- The page asks the host which system it runs on (the template panel's
		-- availability and shortcut modifiers depend on it).
		platform         = "linux",
		actions          = Json.array(require("gestures.engine.manager").get_hotstring_action_choices()),
		workflows        = Json.array(require("shortcuts.engine.workflows").choices() or {}),
		-- The tools the import dialog names first: existence checks only.
		import_detected  = require("hotstrings.engine.catalogue.import_sources").detected(),
	}
end





-- =========================================
-- =========================================
-- ======= 3/ Writing, from the UI =========
-- =========================================
-- =========================================

--- Persists the editor's whole model.
---
--- The shared script's `persist()` sends its ENTIRE state on every save, so this
--- replaces the file rather than merging into it. Merging would bring back every
--- entry the user had just deleted, and the deletion would appear to work until
--- the next restart.
--- @param state table Daemon state.
--- @param data table { sections_order, sections }.
--- @param context table Trusted manager routing context.
--- @return boolean
local function save_all(state, data, context)
	local opening = _opening
	local path = personal_path(state)
	local writer = get_writer()
	if not path or not writer or not (_opening == opening and opening_current(opening, state, context)) then return false end
	if type(data) ~= "table" or type(data.sections) ~= "table" or type(data.sections_order) ~= "table" then
		Logger.error(LOG, "Save rejected: the section model is incomplete.")
		return false
	end

	local order, listed = data.sections_order, {}
	for index in pairs(order) do
		if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #order then return false end
	end
	for index = 1, #order do
		local name = order[index]
		if type(name) ~= "string" or name == "" or listed[name] or type(data.sections[name]) ~= "table" then return false end
		if type(data.sections[name].description) ~= "string" then return false end
		local entries = data.sections[name].entries
		if type(entries) ~= "table" then return false end
		for entry_index in pairs(entries) do
			if type(entry_index) ~= "number" or entry_index % 1 ~= 0 or entry_index < 1 or entry_index > #entries then return false end
		end
		for entry_index = 1, #entries do
			local entry = entries[entry_index]
			if type(entry) ~= "table" then return false end
			if type(entry.trigger) ~= "string" or entry.trigger == "" or type(entry.output) ~= "string" then return false end
			for _, flag in ipairs({ "is_word", "auto_expand", "is_case_sensitive", "final_result", "is_case_sensitive_strict" }) do
				if type(entry[flag]) ~= "boolean" then return false end
			end
			if entry.template ~= nil and type(entry.template) ~= "boolean" then return false end
			if entry.priority ~= nil and not require("hotstrings.engine.catalogue.personal_metadata").valid("priority", entry.priority) then return false end
		end
		listed[name] = true
	end
	for name in pairs(data.sections) do if not listed[name] then return false end end
	local toml = {
		meta           = { description = "Personal" },
		sections_order = {},
		sections       = {},
	}

	-- Preserve the file-level tuning the UI model does not carry (priority,
	-- delay, color, tooltip, per-section delays). The editor owns the
	-- sections and their entries — deletions must still take effect — but
	-- the tuning lives outside that model and rebuilding the file without it
	-- would silently reset it to the shipped defaults.
	-- Parse the same exact classified bytes the publication will revalidate.
	-- A failed read is not an empty personal file, and a cached file parse is
	-- not evidence that it describes this snapshot.
	local reader = get_reader()
	if type(writer.read_classified) ~= "function" or not reader
		or type(reader.parse_text) ~= "function" then
		Logger.error(LOG, "Personal save requires classified source and snapshot parser owners.")
		return false
	end
	local source = opening.source
	local content, status = source.content, source.status
	-- Sections already in the file; the rest are the ones this save creates.
	local existing = {}
	local read_ok, current, current_status = pcall(writer.read_classified, path)
	if not read_ok or current_status ~= status or current ~= content
		or not (_opening == opening and opening_current(opening, state, context)) then
		Logger.error(LOG, "Personal source differs from the displayed model — nothing saved.")
		return false
	end
	if status == "ok" then
		-- The hotstring reader projects an already validated TOML snapshot.
		-- Validate its syntax with the canonical codec before that projection.
		local codec_ok, codec = pcall(require, "core.text.engine.toml_codec")
		if not codec_ok or type(codec) ~= "table" or type(codec.decode) ~= "function" then
			Logger.error(LOG, "Personal save requires the canonical TOML decoder.")
			return false
		end
		local decode_ok, decoded = pcall(codec.decode, content)
		if not decode_ok or type(decoded) ~= "table" then
			Logger.error(LOG, "Personal source TOML validation refused — nothing saved.")
			return false
		end
		local parse_ok, current, committed = pcall(reader.parse_text, content)
		if not parse_ok or committed ~= true or type(current) ~= "table"
			or type(current.meta) ~= "table" then
			Logger.error(LOG, "Personal source parse refused — nothing saved.")
			return false
		end
		for _, name in ipairs(type(current.sections_order) == "table" and current.sections_order or {}) do
			existing[name] = true
		end
		local file_meta = current.meta
		if type(file_meta.delay) == "number" then toml.meta.delay = file_meta.delay end
		if type(file_meta.color) == "string" then toml.meta.color = file_meta.color end
		if type(file_meta.show_tooltip) == "boolean" then toml.meta.show_tooltip = file_meta.show_tooltip end
		if type(file_meta.priority) == "number" then toml.meta.priority = file_meta.priority end
		if type(file_meta.section_delays) == "table" then
			local delays = {}
			for name, value in pairs(file_meta.section_delays) do
				if type(value) == "number" then delays[name] = value end
			end
			if next(delays) ~= nil then toml.meta.section_delays = delays end
		end
	end

	local next_origins, seen_ids = {}, {}
	for _, name in ipairs(order) do
		local sec = data.sections[name]
		if type(sec) == "table" then
			local entries = {}
			for _, e in ipairs(type(sec.entries) == "table" and sec.entries or {}) do
				if type(e.trigger) == "string" and e.trigger ~= "" then
					local id = e.origin_id
					if id ~= nil and (type(id) ~= "string" or seen_ids[id]
						or (not opening.row_origins[id] and not id:match("^new:%d+$"))) then return false end
					if id then seen_ids[id] = true; next_origins[id] = { section = name, trigger = e.trigger } end
					entries[#entries + 1] = {
						_origin = id and opening.row_origins[id] or nil,
						_identity_new = id ~= nil and opening.row_origins[id] == nil,
						trigger           = e.trigger,
						output            = type(e.output) == "string" and e.output or "",
						is_word           = e.is_word == true,
						auto_expand       = e.auto_expand == true,
						is_case_sensitive = e.is_case_sensitive == true,
						final_result      = e.final_result == true,
						is_case_sensitive_strict = e.is_case_sensitive_strict == true,
						template          = e.template == true,
						priority          = type(e.priority) == "number" and e.priority or nil,
						action            = e.action,
						workflow          = e.workflow,
						erase_trigger     = e.erase_trigger,
						enabled           = e.enabled ~= false,
					}
				end
			end
			toml.sections_order[#toml.sections_order + 1] = name
			toml.sections[name] = {
				description = type(sec.description) == "string" and sec.description or name,
				entries     = entries,
			}
		end
	end

	if not (_opening == opening and opening_current(opening, state, context)) then return false end
	local called, ok, err, committed = pcall(writer.write, path, toml, nil, nil, source, true)
	if not called then ok = false end
	if ok ~= true then
		Logger.error(LOG, "Could not write '%s': %s.", path, tostring(err))
		return false
	end

	-- Only our writer's exact payload can advance consent; a fresh disk view cannot.
	if type(committed) ~= "string" or not (_opening == opening and opening_current(opening, state, context)) then
		if _opening == opening then _opening = nil end
		Logger.error(LOG, "Personal write lacks an owned committed payload — reopen the editor.")
		return false
	end
	opening.source = { status = "ok", content = committed }
	opening.row_origins = next_origins

	local count = 0
	for _, sec in pairs(toml.sections) do count = count + #sec.entries end
	Logger.success(LOG, "Personal hotstrings saved (%d section(s), %d entrie(s)).",
		#toml.sections_order, count)

	-- Reload so the engine matches what the user just wrote. Without this the
	-- window says "saved", the file says so too, and typing the trigger does
	-- nothing until the daemon is restarted.
	local config = state and state.config
	if type(config) == "table" and type(config.reload) == "function" then
		local ok_reload = pcall(config.reload)
		if not ok_reload then
			Logger.warn(LOG, "Saved, but the reload failed — the new hotstrings need a restart.")
		end
	end
	-- A section the user creates is meant to be used (issue #96).
	local added = {}
	for _, name in ipairs(toml.sections_order) do
		if not existing[name] then added[#added + 1] = name end
	end
	if #added > 0 then
		local enabled, reason = false, "the hotstring configuration is unavailable"
		if type(config) == "table" and type(config.enable_new_sections) == "function" then
			local called, committed, refusal = pcall(config.enable_new_sections, PERSONAL_CATEGORY, added)
			enabled, reason = called and committed == true, called and refusal or committed
		end
		if enabled then
			Logger.success(LOG, "%d new personal section(s) enabled.", #added)
		else
			Logger.error(LOG, "The %d new personal section(s) could not be enabled (%s); enable them from the tray.",
				#added, tostring(reason))
		end
	end
	return true
end





-- =========================================
-- =========================================
-- ======= 4/ Pushing the payload ==========
-- =========================================
-- =========================================

--- Records how the next window opening should be presented to the page.
---
--- Called by whoever opens the editor. "shortcut" makes the page jump straight
--- to the default section's add-entry field; "import" opens its « Importer
--- depuis une autre application… » dialog; "menu" opens it normally.
--- @param mode string "menu", "shortcut" or "import".
function M.set_pending_mode(mode)
	if mode ~= "menu" and mode ~= "shortcut" and mode ~= "import" then
		Logger.error(LOG, "set_pending_mode(): '%s' is not an open mode.", tostring(mode))
		return
	end
	_pending_mode = mode
	Logger.debug(LOG, "Editor open mode: %s.", mode)
end

--- Opens the editor on its « Importer depuis une autre application… » dialog:
--- the tray row and the setup wizard's last answer. An editor already open gets
--- the dialog at once and comes forward; a new one opens on it through its init
--- payload.
--- @param manager table The webview manager.
--- @return boolean opened
function M.open_import(manager)
	if type(manager.eval_js) == "function" and manager.eval_js(APP_NAME, "HotstringImportWizard.open()") == true then
		return manager.show(APP_NAME)
	end
	M.set_pending_mode("import")
	local opened = manager.show(APP_NAME)
	-- A refused window must not leave the next ordinary opening on the dialog.
	if not opened then M.set_pending_mode("menu") end
	return opened
end

--- Records what the hotstring palette asks the next opening to show: a new
--- hotstring filled with its trigger and text, or an existing one by trigger.
--- @param intent table { kind = "create"|"edit", trigger, output? }
function M.set_pending_intent(intent)
	if type(intent) ~= "table" or (intent.kind ~= "create" and intent.kind ~= "edit")
		or type(intent.trigger) ~= "string" or (intent.kind == "create" and type(intent.output) ~= "string") then
		error("set_pending_intent(): not a palette intent", 2)
	end
	_pending_intent = { kind = intent.kind, trigger = intent.trigger, output = intent.output }
	Logger.debug(LOG, "Editor open intent: %s.", intent.kind)
end

--- Translates a key, falling back to the key itself.
--- @param key string
--- @return string
local function i18n_label(key)
	local ok, i18n = pcall(require, "core.i18n.engine.i18n")
	if not ok or type(i18n.get) ~= "function" then return key end
	local value = i18n.get(key)
	return (type(value) == "string" and value ~= "") and value or key
end

--- Calls one function of the page that sent a message, if it is still open.
--- @param context table|nil Trusted routing context of that message.
--- @param method string A function the page may define on window.
--- @param value any What it receives.
--- @param failure string What the log says when the page cannot be reached.
--- @return boolean
local function call_page(context, method, value, failure)
	local ok_json, json_mod = pcall(require, "core.text.engine.json")
	local ok_mgr, Manager = pcall(require, "core.ui.ui.webview_manager")
	if not ok_json or not ok_mgr or type(Manager.eval_js) ~= "function" then
		Logger.error(LOG, "%s", failure)
		return false
	end
	local epoch = type(context) == "table" and context.epoch or nil
	local current_epoch = Manager.current_epoch
	local page_current = Manager.page_current
	local function current()
		if epoch == nil then return true end
		if context.app_name ~= APP_NAME or type(current_epoch) ~= "function"
			or type(page_current) ~= "function" or Manager.current_epoch ~= current_epoch
			or Manager.page_current ~= page_current or package.loaded["core.ui.ui.webview_manager"] ~= Manager then return false end
		local ok, observed = pcall(current_epoch, APP_NAME)
		if not ok or observed ~= epoch then return false end
		local checked, live = pcall(page_current, APP_NAME, epoch)
		if not checked or live ~= true or Manager.page_current ~= page_current
			or Manager.current_epoch ~= current_epoch then return false end
		local reread, final = pcall(current_epoch, APP_NAME)
		return reread and final == epoch and package.loaded["core.ui.ui.webview_manager"] == Manager
			and Manager.current_epoch == current_epoch
			and Manager.page_current == page_current
	end
	if not current() then return false end
	local ok_enc, encoded = pcall(json_mod.encode, value)
	if not ok_enc then
		Logger.error(LOG, "%s", failure)
		return false
	end
	if not current() then return false end
	return Manager.eval_js(APP_NAME, "if(window." .. method .. ")" .. method .. "(" .. encoded .. ")")
end

--- Shows a message inside the editor window.
---
--- The page defines showAlert (script.js:183) and that is the only channel this
--- driver has into it — there is no native notification path here, and a failure
--- that reaches only the log is a failure the user never learns about.
--- @param message string Already translated.
--- @return boolean
function M.show_alert(message, context)
	return call_page(context, "showAlert", tostring(message), tostring(message))
end

--- Hands the page the result of `metrics.backup_now`
--- (_shared/metrics/engine/transfer/backup_job.lua describes it).
--- @param result table { ok, folder, copied, reason }
--- @return boolean
local function show_backup_result(result, context)
	return call_page(context, "metricsBackupResult", {
		ok = result.ok, folder = result.folder, reason = result.reason,
		copied = Json.array(result.copied),
	}, "The statistics copy's result could not reach the hotstring editor.")
end

--- Pushes the payload into the page by calling its own entry point.
---
--- The page reveals `#app` from inside window.initData and nowhere else, so this
--- is not one way of delivering the data — it is the only one.
--- @param state table Daemon state.
--- @param context table Trusted manager routing context.
--- @return boolean True when the push reached a live webview.
function M.push_init(state, context)
	_opening = nil
	_save_refused = false
	local opening = capture_opening(state, context)
	if not opening then return false end
	local ok_json, json_mod = pcall(require, "core.text.engine.json")
	if not ok_json or type(json_mod.encode) ~= "function" then
		Logger.error(LOG, "Cannot push initData(): the shared json module is unavailable — the editor stays on its loading screen.")
		return false
	end

	local ok_payload, encoded = pcall(function()
		local payload = build_payload(state, _pending_mode, opening.parsed, opening)
		payload.intent = _pending_intent
		return json_mod.encode(payload)
	end)
	if not ok_payload or type(encoded) ~= "string" then
		Logger.error(LOG, "Cannot push initData(): payload encoding failed (%s).", tostring(encoded))
		return false
	end

	local ok_mgr, Manager = pcall(require, "core.ui.ui.webview_manager")
	if not ok_mgr or type(Manager.eval_js) ~= "function" then
		Logger.error(LOG, "Cannot push initData(): webview_manager.eval_js is unavailable.")
		return false
	end

	-- Guarded on the page side too, exactly as macOS guards it: a push that
	-- arrives before the function is defined would throw inside the webview,
	-- where nothing on this side would ever see it.
	local pushed_ok, pushed = pcall(Manager.eval_js, APP_NAME, "if(window.initData) window.initData(" .. encoded .. ")")
	if not pushed_ok then return false end
	if pushed == true and opening_current(opening, state, context) then
		_opening = opening
		Logger.success(LOG, "Hotstring editor initialised (%d byte(s), mode '%s').", #encoded, _pending_mode)
	else
		Logger.warn(LOG, "The editor reported ready but its window is gone — initData() not pushed.")
	end

	-- One shortcut opening must not make every later menu opening behave like a
	-- shortcut one, nor one palette request every later opening.
	_pending_mode = "menu"
	_pending_intent = nil
	return _opening == opening
end




-- =========================================
-- =========================================
-- ======= 5/ Dispatch =====================
-- =========================================
-- =========================================

--- What the shared request handler reads and answers through.
--- @param state table Daemon state.
--- @return table ports
local function request_ports(state)
	return {
		push = function(function_name, payload)
			local ok, encoded = pcall(Json.encode, payload)
			if not ok then
				Logger.error(LOG, "Could not encode the %s answer.", function_name)
				return false
			end
			return require("core.ui.ui.webview_manager").eval_js(APP_NAME,
				"if(window." .. function_name .. ") window." .. function_name .. "(" .. encoded .. ")")
		end,
		read_clipboard = function() return require("clipboard.adapters.clipboard").read_for_display() end,
		save_path = function(default_name)
			local start = require("settings.engine.paths").home() .. "/" .. default_name
			local path, why = require("apps.ui.chooser").pick_path(require("core.process.adapters.shell_runner"),
				i18n_label("editor.hotstrings.export"), false, start, nil, { save = true, filter = "*.json" })
			if not path then Logger.info(LOG, "No export file chosen: %s.", tostring(why)) end
			return path
		end,
		write_file = function(path, text)
			return require("core.fs.adapters.file_system").write(path, text) == true
		end,
		read_store = function()
			local path = personal_path(state)
			if not path then return nil, "error" end
			return require("core.fs.adapters.file_system").read_with_status(EditorRequests.store_path(path))
		end,
		write_store = function(text)
			local path = personal_path(state)
			if not path then return false end
			-- write() truncates in place; this publication replaces the file whole.
			local FileSystem = require("core.fs.adapters.file_system")
			local target = EditorRequests.store_path(path)
			local content, status = FileSystem.read_with_status(target)
			return FileSystem.write_if_unchanged(target, text, { status = status, content = content }) == true
		end,
	}
end

--- Handles an incoming JS message.
--- @param payload any String or table from host_bridge.js.
--- @param state table Daemon state.
--- @param context table|nil Trusted routing context supplied by the window owner.
--- @return any|nil Response to send back to JS.
function M.on_message(payload, state, context)
	-- The shared script sends { action, data }. A bare string reaches here only
	-- from the host shim's own lifecycle messages.
	local action, data
	if type(payload) == "string" then
		action, data = payload, {}
	elseif type(payload) == "table" then
		action = payload.action
		data = type(payload.data) == "table" and payload.data or {}
	else
		return nil
	end

	if action == "ready" then
		Logger.info(LOG, "Hotstring editor ready — sending the personal set.")
		-- PUSHED, not returned. The page has no reader for a bridge response: it
		-- reveals `#app` (display:none in the markup) only from inside
		-- `window.initData`, at script.js:1376, the way macOS calls it. Returning
		-- the payload left the editor on "Chargement…" for ever — every entry, every
		-- section and the Add button all behind a div nothing ever unhid.
		--
		-- The mode is the host's to decide, not the page's: script.js sends
		-- `ready` with an empty data object, so `data.open_mode` was always nil and
		-- "shortcut" could never be reached. Whoever opens the window sets it.
		M.push_init(state, context)
		return nil
	end

	if action == "save" then
		local opening = _opening
		if opening and opening.saving then
			return { saved = false, busy = true }
		end
		if opening then opening.saving = true end
		local ok, saved = pcall(save_all, state, data, context)
		if opening then opening.saving = false end
		if not ok then error(saved, 0) end
		_save_refused = saved ~= true
		if not saved then
			-- The page flashes its "saved" toast whatever this returns — it does not
			-- read bridge responses — so a failed write was visible only as a log
			-- line the user never sees, and their edits vanished at the next restart
			-- with a confirmation on screen saying otherwise. macOS raises a native
			-- notification here; this driver's channel into the page is the alert
			-- the shared script already defines.
			M.show_alert(i18n_label("editor.hotstrings.save_error"), context)
		end
		return { saved = saved }
	end

	if action == "save_pref" then
		local key = data.key
		if PREF_DEFAULTS[key] == nil then
			-- Refused rather than stored. The page is the least trusted input the
			-- daemon has, and an unbounded key/value write into the same storage the
			-- category toggles use is how a UI bug becomes a corrupted config.
			Logger.warn(LOG, "Refusing unknown editor preference '%s'.", tostring(key))
			return { saved = false }
		end
		return { saved = M.set_pref(key, data.value) }
	end

	if action == "window_focus" then
		-- The page sends this for its TRIGGER field only (maintainer decision of
		-- 2026-11-25): a field that records a trigger receives the raw keys, so
		-- writing an existing trigger never fires it there, while the layout
		-- emulation and the hotstrings keep typing in every other Ergopti field.
		if type(data.focused) ~= "boolean" then return { ok = false } end
		local gate = type(state) == "table" and state.input_capture_gate or nil
		if type(gate) ~= "table" or type(gate.acquire) ~= "function"
			or type(gate.release) ~= "function" then
			Logger.error(LOG, "Editor focus refused — the input capture gate is unavailable.")
			return { ok = false }
		end
		local epoch = type(context) == "table" and context.epoch or nil
		local accepted, effective_epoch
		if data.focused then
			accepted, effective_epoch = gate.acquire(APP_NAME, epoch)
		else
			accepted = gate.release(APP_NAME, epoch)
		end
		Logger.debug(LOG, "Editor focus %s at epoch %s: %s.",
			data.focused and "acquired" or "released",
			tostring(effective_epoch or epoch), tostring(accepted))
		return { ok = accepted == true, epoch = effective_epoch or epoch }
	end

	if action == "metrics.backup_now" then
		-- Answered later: the copy runs in children of the daemon
		require("metrics.engine.transfer.host").service().backup.now(function(result)
			show_backup_result(result, context)
		end)
		return nil
	end
	if EditorRequests.handle(request_ports(), action, data) then return nil end
	if EditorRequests.handle(request_ports(state), action, data) then return nil end

	if action == "close" then
		-- Sent only by the shortcut auto-close. It must retire the exact window
		-- through the manager's epoch-bound capability (audit LVB-001), and never
		-- after a refused save, which would lose the draft (audit MVB-002).
		if _save_refused then
			Logger.warn(LOG, "Hotstring editor kept open: its last save was refused, the draft would be lost.")
			return { closed = false }
		end
		local close = type(context) == "table" and context.close_owned_window or nil
		if type(close) ~= "function" then
			Logger.error(LOG, "Hotstring editor close refused — no owned window capability.")
			return { closed = false }
		end
		local ok, closed = pcall(close)
		if not ok or closed ~= true then
			Logger.error(LOG, "Hotstring editor window did not close: %s.", tostring(closed))
			return { closed = false }
		end
		Logger.info(LOG, "Hotstring editor closed.")
		return { closed = true }
	end

	Logger.debug(LOG, "Unhandled editor action: %s.", tostring(action))
	return nil
end

return M
