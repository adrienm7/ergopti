--- common/layouts/engine/manager_bridge.lua

--- ==============================================================================
--- MODULE: Layout Manager Bridge (Shared)
--- DESCRIPTION:
--- The part of hosting the layout manager page (common/ui/layout_manager)
--- that macOS and Linux do the same way: which messages the page may send,
--- what each one is allowed to touch, and the state pushed back after every
--- refresh and operation. The window itself (WKWebView, WebKitGTK) stays with
--- each driver; the Windows host applies the same rules in
--- windows/layouts/ui/layout_manager/init.ahk.
---
--- FEATURES & RATIONALE:
--- 1. Allowlist: a page message is an action of M.ACTIONS or nothing. Install
---    and update name a layout of the catalogue the page was shown; uninstall
---    and select an installed one; open_homepage only opens the https homepage
---    the catalogue gives for that layout, never a URL the page sends.
--- 2. One state shape for the three drivers:
---    { platform, shortcut_menu_path, index, source, error, installed, provided,
---      builtin, active, busy, result, record_error }, so the page decides the
---    rows once.
--- 3. The unified layout editor mounted in the page opens and saves its files
---    through source_open and source_save (layouts/engine/composer/source_store.lua bounds
---    them); initData says whether this host offers them.
--- 4. The editor applies a source's navigation layer with nav_save {text}: the
---    host's apply_nav runs the navigation layer editor's own save (validation
---    on every OS, exact-byte publish, regeneration) and answers navResult.
--- 5. « Emulate without installing » (composer_emulate {source, keylayout
---    [, emulation]}): the registry stores the source for the layout emulation
---    alone, then the host's emulate port makes the composed layout the
---    emulated one and reloads the engine. Nothing is installed in the system.
--- 6. The editor has its own window (common/ui/layout_editor_window): the
---    manager's « Layout editor » button posts open_editor, which the host's
---    deps.open_editor_window answers by opening it. A controller made with
---    deps.editor_window serves that window: its ready answers with the last
---    saved source (sourceData) at once and fetches no catalogue.
--- 7. The editor's downloads (XKB archive, KLC, DLL images, macOS bundle) are
---    built in the page with the export data the app ships; source_export
---    {filename, data} hands their bytes (base64) to the registry's
---    source_export, which writes them to the Downloads folder
---    (composer/source_store.lua) and answers exportResult {ok, code, detail, path}.
--- 8. Ergopti Studio reads the user's own typing (keystats_ngrams): the host's
---    deps.read_keystats answers with the character, bigram and trigram counts
---    of the local keystats store (common/metrics/engine/view/studio_ngrams.lua),
---    read only and pushed to this page alone (keystatsNgrams {ok, ngrams} or
---    {ok = false, code}). Only the editor window offers it: the page posts it
---    once when the window opens (« My typing » is the app's default corpus) and
---    from its « Analyse my typing » button.
--- 9. The Studio's analysis panels open their « i » links in the system browser
---    (open_link {url}): only an https URL, and only from the editor window.
--- 10. Ergopti Studio keeps the user's personal layouts for its comparison
---    (studio_layouts, studio_layout_save, studio_layout_remove, each with the
---    page's request number): the registry's studio_* operations
---    (composer/studio_store.lua) store each layout's JSON text as given, and
---    the page receives studioLayouts and studioLayoutResult. Editor window only.
---    studio_corpus {request, id} runs one built-in corpus's generated tables
---    (registry.studio_corpus) in the page through deps.run_script, then
---    answers studioCorpus: the macOS and Linux hosts inline the page's
---    scripts, so the page cannot load them from a relative URL.
---    studio_profile_load and studio_profile_save {request, text | reset} keep the
---    user's fingering profile (the Comparer's « Doigté ») as the JSON text the
---    page sent; the page receives studioProfile and studioProfileResult.
---    studio_workspace_load and studio_workspace_save {request, text} keep the
---    editor's tabs and their unsaved edits the same way (initData
---    studio_workspace); the page receives studioWorkspace {request, ok,
---    workspace} and studioWorkspaceResult.
--- 11. The editor window's XKB and KLC downloads run the shared export adapter
---    with the driver's own Lua (lua_export {request, step, input}, through
---    registry.source_export_step, composer/export_step.lua): the window's
---    content policy refuses the page's fengari VM. The page receives
---    luaExportResult {request, ok, output} or {request, ok = false, code, detail}.
--- 12. The editor window's Windows package carries the generic Windows layout
---    installer, a file of the app the page cannot fetch from its inline
---    document: kbd_setup_stub {request} reads it (registry.studio_setup_stub,
---    composer/studio_store.lua) and answers kbdSetupStub {request, ok, data}
---    with its bytes as base64, or {request, ok = false, code, detail}; the
---    page checks them against the size and SHA-256 its build recorded.
--- 13. « Typed with the Ergopti+ shortcuts » types a corpus with the user's own
---    hotstrings: studio_hotstrings {request, sections} asks the host's
---    deps.read_hotstrings which of the catalogue's section ids the page sent
---    are enabled, and for the user's personal hotstrings, end characters and
---    cascade bound (hotstrings/engine/studio_hotstrings.lua); the page receives
---    studioHotstrings {request, ok, hotstrings} or {request, ok = false, code,
---    detail}. Editor window only; initData studio_hotstrings offers it.
--- 14. The same option reads a built-in corpus's text, which the app does not
---    ship: studio_corpus_text {request, path, sha256, bytes, refresh} asks the
---    host's deps.read_corpus_text, which downloads it into its cache folder
---    (composer/studio_corpus_text.lua); the page receives studioCorpusText
---    {request, ok, data} with its bytes as base64, or {request, ok = false,
---    code, detail}, and checks them against the size and SHA-256 the codegen
---    pinned. Editor window only; initData studio_corpus_text offers it.
--- 15. PURE Lua: the driver injects the layout registry client, the push to the
---    page, the strings, the URL opener and the window close.
--- ==============================================================================

local M = {}

local Base64 = require("core.lifecycle.engine.compat.base64")

--- The only actions the page may send (the page declares the same list).
M.ACTIONS = {
	ready = true,
	refresh = true,
	install = true,
	update = true,
	uninstall = true,
	select = true,
	install_system = true,
	add_source = true,
	open_homepage = true,
	close = true,
	composer_open = true,
	composer_save = true,
	composer_emulate = true,
	source_open = true,
	source_save = true,
	source_pick = true,
	source_saved = true,
	source_export = true,
	nav_save = true,
	open_editor = true,
	keystats_ngrams = true,
	open_link = true,
	studio_layouts = true,
	studio_layout_save = true,
	studio_layout_remove = true,
	studio_corpus = true,
	studio_profile_load = true,
	studio_profile_save = true,
	studio_workspace_load = true,
	studio_workspace_save = true,
	studio_hotstrings = true,
	studio_corpus_text = true,
	lua_export = true,
	kbd_setup_stub = true,
}

-- The extension file both Lua drivers load as a layout's shortcut menu; the
-- page counts it and never derives it from the platform.
M.SHORTCUT_MENU_PATH = "shortcuts/menu.lua"

-- A registry id: the rule of tools/build/generators/build-layouts-index.cjs.
local ID_PATTERN = "^[a-z][a-z0-9_]*$"





-- ========================
-- ========================
-- ======= 1/ State =======
-- ========================
-- ========================

--- The entry of an id in a decoded index, or nil.
--- @param index table|nil
--- @param id string
--- @return table|nil
local function index_entry(index, id)
	for _, entry in ipairs(type(index) == "table" and type(index.layouts) == "table" and index.layouts or {}) do
		if type(entry) == "table" and entry.id == id then return entry end
	end
	return nil
end

--- The state the page renders.
--- @param snapshot table The registry client's snapshot.
--- @param result table|nil The last operation's result.
--- @return table
function M.page_state(snapshot, result)
	return {
		platform = snapshot.platform,
		shortcut_menu_path = M.SHORTCUT_MENU_PATH,
		index = snapshot.index,
		source = snapshot.source,
		error = snapshot.error,
		installed = snapshot.installed or {},
		provided = snapshot.provided or {},
		builtin = snapshot.builtin or {},
		active = snapshot.active or "",
		busy = snapshot.busy,
		result = result,
		record_error = snapshot.record_error,
		capabilities = snapshot.capabilities,
	}
end

--- Whether a host's declared capability covers one layout: { scope = "all" },
--- { scope = "none" } or { scope = "listed", ids = {...} }.
--- @param capability table|nil
--- @param id string
--- @return boolean
function M.capability_covers(capability, id)
	if type(capability) ~= "table" then return false end
	if capability.scope == "all" then return true end
	if capability.scope ~= "listed" or type(capability.ids) ~= "table" then return false end
	for _, listed in ipairs(capability.ids) do
		if listed == id then return true end
	end
	return false
end





-- =============================
-- =============================
-- ======= 2/ Controller =======
-- =============================
-- =============================

--- Tells the host that a layout changed, so a changed emulated layout reloads.
--- @param deps table
--- @param id string The changed layout's id.
local function layout_changed(deps, id)
	if type(deps.layout_changed) ~= "function" then return end
	local ok, err = pcall(deps.layout_changed, id)
	if not ok then deps.log("error", "The layout change of '%s' could not reach the emulation: %s.", id, tostring(err)) end
end

--- Whether a layout ships a hotstring extension, from the catalogue or its
--- installed record (an uninstall reads the record before it goes).
--- @param snapshot table The registry snapshot taken before the operation.
--- @param id string
--- @return boolean
local function carries_extension(snapshot, id)
	local entry = index_entry(snapshot.index, id)
	local installed = (snapshot.installed or {})[id]
	return (type(entry) == "table" and entry.extension ~= nil)
		or (type(installed) == "table" and installed.extension ~= nil)
end
-- The Linux tray's window-less Ergopti rows decide their reload the same way
-- (linux/layouts/ui/layout_manager/tray_actions.lua).
M.carries_extension = carries_extension

--- Asks the host to load or drop a changed layout's extension packs, in place
--- of the emulation reload (LMH-004). Linux reloads its hotstring catalogue in
--- process; macOS reloads the driver only when the pack catalogue changed
--- (maintainer decision, 2026-11-25: a layout install keeps the window open).
--- @param deps table
--- @param id string
local function reload_extensions(deps, id)
	if type(deps.reload_extensions) ~= "function" then
		deps.log("error", "The extension of '%s' changed but this host cannot reload the driver.", id)
		return
	end
	local ok, accepted = pcall(deps.reload_extensions, id)
	if not ok or accepted ~= true then
		deps.log("error", "The reload after the extension of '%s' changed was refused: %s.", id, tostring(accepted))
	end
end

--- Handles the composer messages of the layout editor window: the registry
--- sources (composer_open), « Install and use » (composer_save with a source)
--- and « Emulate without installing » (composer_emulate). The composer field
--- check (composer/check_core.lua) saves a declaration and removes the
--- composition through the registry itself, never through a page.
--- @param deps table The controller's collaborators.
--- @param controller table
--- @param action string
--- @param payload table
--- @param push_state function
--- @return boolean handled
function M.handle_composer(deps, controller, action, payload, push_state)
	local registry = deps.registry
	local operation = registry[action]
	if type(operation) ~= "function" then
		deps.log("warn", "Refused a layout composer message: the registry has no '%s' operation.", action)
		return false
	end
	local function report(ok, code, detail, used, installed)
		-- A saved composition changes the reserved `composed` layout.
		if ok == true and action == "composer_save" then
			layout_changed(deps, "composed")
		end
		deps.push("composerResult", { action = action, ok = ok == true, code = code, detail = detail and tostring(detail),
			used = used == true,
			pending = type(installed) == "table" and installed.pending_activation == true,
			consent = type(installed) == "table" and installed.consent == true })
		push_state()
	end
	if action == "composer_open" then
		operation(function(data) deps.push("composerData", data) end)
		return true
	end
	if action == "composer_emulate" then return M.handle_emulate(deps, payload, report) end
	-- A save carries an Ergopti layout source and its compiled layout; the
	-- retired composer page's declaration is no longer a page message.
	if type(payload.source) ~= "string" or type(payload.keylayout) ~= "string" or payload.declaration ~= nil then
		deps.log("warn", "Refused a layout composer save without a layout source and its compiled layout.")
		return false
	end
	-- A source may come with the emulation table the shared compiler built from it
	-- and, on Linux, with the source compiled straight to XKB (its target).
	if payload.emulation ~= nil and type(payload.emulation) ~= "string" then
		deps.log("warn", "Refused a layout composer save whose emulation table is not text beside a source.")
		return false
	end
	if payload.target ~= nil and type(payload.target) ~= "string" then
		deps.log("warn", "Refused a layout composer save whose converter target is not text beside a source.")
		return false
	end
	operation({
		source = payload.source,
		emulation = payload.emulation,
		target = payload.target,
		keylayout = payload.keylayout,
		use = payload.use == true,
	}, report)
	return true
end

--- Whether this host emulates a layout source without installing it.
--- @param deps table
--- @return boolean
local function offers_emulate(deps)
	return type(deps.emulate) == "function" and type(deps.registry.composer_emulate) == "function"
end

--- « Emulate without installing »: stores the source for the emulation alone,
--- then turns the emulation onto it. report(ok, code, detail, used).
--- @param deps table
--- @param payload table { source, keylayout [, emulation] }
--- @param report function
--- @return boolean handled
function M.handle_emulate(deps, payload, report)
	if not offers_emulate(deps) then
		deps.log("warn", "Refused a layout emulation without install: this host does not offer it.")
		return false
	end
	if type(payload.source) ~= "string" or type(payload.keylayout) ~= "string"
		or (payload.emulation ~= nil and type(payload.emulation) ~= "string") or payload.declaration ~= nil then
		deps.log("warn", "Refused a layout emulation without its source and compiled layout as text.")
		return false
	end
	deps.registry.composer_emulate({ source = payload.source, keylayout = payload.keylayout,
		emulation = payload.emulation }, function(ok, code, detail, id)
		if not ok then
			report(false, code, detail, false)
			return
		end
		deps.emulate(id, function(emulated, emulate_code, emulate_detail)
			if not emulated then
				report(false, emulate_code or "emulate_failed", emulate_detail, false)
				return
			end
			report(true, nil, nil, true)
		end)
	end)
	return true
end

--- Whether the registry offers the layout editor's file operations.
--- @param registry table
--- @return boolean
local function offers_source(registry)
	return type(registry.source_open) == "function" and type(registry.source_save) == "function"
end

--- Whether the registry lists the sources the layout editor saved.
--- @param registry table
--- @return boolean
local function offers_saved(registry)
	return type(registry.source_saved) == "function"
end

--- Answers source_saved {request [, filename]} with sourceSaved {request, ok,
--- sources | filename, text | code, detail}: the saved layout sources, or one of them.
--- @param deps table The controller's collaborators.
--- @param payload table
--- @return boolean handled
function M.handle_saved(deps, payload)
	local request, filename = payload.request, payload.filename
	if not offers_saved(deps.registry) or type(request) ~= "number" or request < 1 or request % 1 ~= 0
		or (filename ~= nil and type(filename) ~= "string") then
		deps.log("warn", "Refused a saved layouts request: it needs a host that keeps them and a request number.")
		return false
	end
	deps.registry.source_saved({ filename = filename }, function(ok, data_or_code, detail)
		if ok then
			deps.push("sourceSaved", { request = request, ok = true, sources = data_or_code.sources,
				filename = data_or_code.filename, text = data_or_code.text })
		else
			deps.push("sourceSaved", { request = request, ok = false, code = tostring(data_or_code),
				detail = detail ~= nil and tostring(detail) or nil })
		end
	end)
	return true
end

--- Whether the registry writes the layout editor's downloads.
--- @param registry table
--- @return boolean
local function offers_export(registry)
	return type(registry.source_export) == "function"
end

--- Hands one download of the layout editor to the registry.
--- @param deps table The controller's collaborators.
--- @param payload table { filename, data }
--- @return boolean handled
function M.handle_export(deps, payload)
	if not offers_export(deps.registry) then
		deps.log("warn", "Refused a layout editor download: the registry writes no downloads.")
		return false
	end
	if type(payload.filename) ~= "string" or type(payload.data) ~= "string" then
		deps.log("warn", "Refused a layout editor download without its file name and bytes.")
		return false
	end
	deps.registry.source_export({ filename = payload.filename, data = payload.data }, function(ok, code, detail, path)
		deps.push("exportResult", { ok = ok == true, code = code, detail = detail and tostring(detail), path = path })
	end)
	return true
end

--- Handles the layout editor's two file messages.
--- @param deps table The controller's collaborators.
--- @param action string "source_open" or "source_save".
--- @param payload table
--- @return boolean handled
function M.handle_source(deps, action, payload)
	local registry = deps.registry
	if not offers_source(registry) then
		deps.log("warn", "Refused a layout editor message: the registry has no source operations.")
		return false
	end
	if action == "source_open" then
		registry.source_open(function(data) deps.push("sourceData", data) end)
		return true
	end
	if type(payload.filename) ~= "string" or type(payload.text) ~= "string" then
		deps.log("warn", "Refused a layout editor save without its file name and text.")
		return false
	end
	-- A source carries what the page compiled from it for the emulation picker
	-- (layouts/engine/composer/source_store.lua checks it).
	local save = { filename = payload.filename, text = payload.text, compiled = payload.compiled }
	registry.source_save(save, function(ok, code, detail, filename)
		deps.push("sourceResult", { ok = ok == true, code = code, detail = detail and tostring(detail),
			filename = filename })
	end)
	return true
end

--- Whether the registry keeps Ergopti Studio's personal layouts.
--- @param registry table
--- @return boolean
local function offers_studio(registry)
	return type(registry.studio_list) == "function" and type(registry.studio_save) == "function"
		and type(registry.studio_remove) == "function" and type(registry.studio_profile_load) == "function"
		and type(registry.studio_profile_save) == "function"
end

--- Whether the registry keeps the editor's workspace (its tabs and unsaved edits).
--- @param registry table
--- @return boolean
local function offers_workspace(registry)
	return type(registry.studio_workspace_load) == "function" and type(registry.studio_workspace_save) == "function"
end

-- The Studio's JSON documents the host keeps as given: each load and save
-- action, the registry operation, the page function it answers and, for a
-- load, the answer field that carries the text.
local DOCUMENTS = {
	studio_profile_load = { operation = "studio_profile_load", answer = "studioProfile", field = "profile" },
	studio_profile_save = { operation = "studio_profile_save", answer = "studioProfileResult" },
	studio_workspace_load = { operation = "studio_workspace_load", answer = "studioWorkspace", field = "workspace" },
	studio_workspace_save = { operation = "studio_workspace_save", answer = "studioWorkspaceResult" },
}

--- Answers one of the Studio's personal-layout messages.
--- @param deps table The controller's deps.
--- @param action string studio_layouts, studio_layout_save, studio_layout_remove, studio_corpus,
---   studio_profile_load, studio_profile_save, studio_workspace_load or studio_workspace_save.
--- @param payload table The message; request is the page's request number.
--- @return boolean handled
function M.handle_studio(deps, action, payload)
	local request = payload.request
	if type(request) ~= "number" or request < 1 or request % 1 ~= 0 then
		deps.log("warn", "Refused an Ergopti Studio layout message without its request number.")
		return false
	end
	if action == "studio_corpus" then
		deps.registry.studio_corpus({ id = payload.id }, function(ok, text_or_code, detail)
			if not ok then
				deps.push("studioCorpus", { request = request, ok = false, code = tostring(text_or_code),
					detail = detail ~= nil and tostring(detail) or nil })
			elseif deps.run_script(text_or_code) == false then
				-- On success, detail is the store's code for a corpus the page did not get.
				deps.log("error", "The Ergopti Studio page refused the tables of the corpus %s.", tostring(payload.id))
				deps.push("studioCorpus", { request = request, ok = false, code = tostring(detail),
					detail = "the page refused the corpus script" })
			else
				deps.push("studioCorpus", { request = request, ok = true })
			end
		end)
		return true
	end
	local document = DOCUMENTS[action]
	if document and document.field then
		deps.registry[document.operation](function(ok, text_or_code, detail)
			if ok then
				deps.push(document.answer, { request = request, ok = true, [document.field] = text_or_code })
			else
				deps.push(document.answer, { request = request, ok = false, code = tostring(text_or_code),
					detail = detail ~= nil and tostring(detail) or nil })
			end
		end)
		return true
	end
	if document then
		deps.registry[document.operation]({ text = payload.text, reset = payload.reset == true }, function(ok, code, detail)
			deps.push(document.answer, { request = request, ok = ok == true,
				code = (not ok and code ~= nil) and tostring(code) or nil,
				detail = detail ~= nil and tostring(detail) or nil })
		end)
		return true
	end
	if action == "studio_layouts" then
		deps.registry.studio_list(function(ok, texts_or_code, detail)
			if ok then
				deps.push("studioLayouts", { request = request, ok = true, layouts = texts_or_code })
			else
				deps.push("studioLayouts", { request = request, ok = false, code = tostring(texts_or_code),
					detail = detail ~= nil and tostring(detail) or nil })
			end
		end)
		return true
	end
	local function answer(ok, code, detail)
		deps.push("studioLayoutResult", { request = request, ok = ok == true,
			code = (not ok and code ~= nil) and tostring(code) or nil,
			detail = detail ~= nil and tostring(detail) or nil })
	end
	if action == "studio_layout_save" then
		deps.registry.studio_save({ id = payload.id, text = payload.text }, answer)
	else
		deps.registry.studio_remove({ id = payload.id }, answer)
	end
	return true
end

-- The refusal of a corpus text read a window may not make.
local CORPUS_TEXT_REFUSAL = "Refused a built-in corpus text read: only the editor window of a host that downloads them offers it, with a request number."

--- Answers studio_corpus_text {request, path, sha256, bytes, refresh}: reads a
--- built-in corpus's text through deps.read_corpus_text and pushes
--- studioCorpusText {request, ok, data (base64) | code, detail}. The Studio
--- window's controller and the typing trainer's host both answer it here, so
--- the page receives one shape.
--- @param deps table { read_corpus_text(payload, on_done), push(function_name, payload), log(level, message, ...) }
--- @param payload table The message; request is the page's request number.
--- @return boolean handled
function M.handle_corpus_text(deps, payload)
	local request = payload.request
	if type(deps.read_corpus_text) ~= "function"
		or type(request) ~= "number" or request < 1 or request % 1 ~= 0 then
		deps.log("warn", CORPUS_TEXT_REFUSAL)
		return false
	end
	deps.read_corpus_text({ path = payload.path, sha256 = payload.sha256, bytes = payload.bytes,
		refresh = payload.refresh }, function(ok, bytes_or_code, detail)
		if ok then
			deps.push("studioCorpusText", { request = request, ok = true, data = Base64.encode(bytes_or_code) })
		else
			deps.push("studioCorpusText", { request = request, ok = false, code = tostring(bytes_or_code),
				detail = detail ~= nil and tostring(detail) or nil })
		end
	end)
	return true
end

--- Creates the controller of one page.
--- deps.registry: { refresh(on_done), snapshot(), install(id, on_done),
---   uninstall(id, on_done), select(id, on_done) }; on_done(ok, detail_or_code, detail).
--- Its snapshot declares capabilities { install_system, add_source }, each
---   { scope = "all" | "none" | "listed", ids?, reason? }; the registry offers
---   install_system(id, on_done) and add_source(id, on_done) for the layouts it
---   declares (M.capability_covers), and the page grays the others with reason.
--- deps.registry also offers the composer (packages/layout/editor/docs/layout-composer.md) as
---   composer_open(on_done) and composer_save(payload, on_done)
---   (common/layouts/engine/composer/composer.lua); a registry without them
---   refuses those composer messages.
--- deps.registry may offer the layout editor's source_open(on_done) and
---   source_save(payload, on_done) (common/layouts/engine/composer/source_store.lua); a
---   registry without them refuses source_open and source_save; its optional
---   source_export(payload, on_done) writes the editor's downloads, and a
---   registry without it refuses source_export.
--- deps.pick_source(on_done) optionally opens a native file panel for the
---   layout editor and answers {filename, text} or {} when canceled, or
---   {code, detail} on a refusal (macOS); without it source_pick is refused.
--- deps.apply_nav(text, on_done) optionally saves and applies a layers.toml the
---   layout editor built from its navigation layer, through the driver's
---   navigation layer editor save; on_done({saved, applied, errors}). Without it
---   nav_save is refused.
--- deps.emulate(id, on_done) optionally makes the composed layout id the emulated
---   layout and reloads the layout emulation; on_done(ok, code, detail). With
---   registry.composer_emulate it offers composer_emulate (« Emulate without
---   installing »); without them composer_emulate is refused.
--- deps.layout_changed(id) is told after a layout was installed, updated,
---   uninstalled, saved or removed, so the host reloads the emulation when that
---   layout is the emulated one and refreshes its menu (LMH-001, LMH-002). A
---   stored emulated layout stays chosen when it is uninstalled (maintainer
---   decision, 2026-11-12): the reload stops it, a reinstall resumes it.
--- deps.reload_extensions(id) loads or drops the packs of a layout that ships a
---   hotstring extension after it was installed, updated or uninstalled, in
---   place of deps.layout_changed, whose emulation reload it includes (LMH-004);
---   it returns true when the packs were reloaded or their reload started.
--- deps.open_editor_window() opens (or focuses) the layout editor window; without
---   it open_editor is refused.
--- deps.editor_window is true for the controller of the layout editor window.
--- deps.take_nav() returns, once, the { text, hold } the drivers' « Navigation
---   layer » entries asked that window to show (nil when none is pending); the
---   page receives it as studioNav once it is ready.
--- deps.take_tab() returns, once, the Studio tab an entry asked that window to
---   show (« edit » for « Create or edit a layout… » and the manager's « Layout
---   editor »; nil when none is pending); the page receives it as studioTab once
---   it is ready, so an open Studio left on another tab comes back to the editor.
--- deps.read_keystats(on_done) optionally reads the user's keystats n-grams for
---   Ergopti Studio; on_done({ ok = true, ngrams } or { ok = false, code }), once
---   or twice: the saved read at once, then the fresh one when the store changed.
---   Only the editor window offers it; elsewhere keystats_ngrams is refused.
--- deps.read_hotstrings(sections, on_done) optionally reads the user's hotstrings
---   for Ergopti Studio (hotstrings/engine/studio_hotstrings.lua read):
---   on_done(true, answer) or on_done(false, code, detail). Only the editor
---   window offers it; elsewhere studio_hotstrings is refused.
--- deps.read_corpus_text(payload, on_done) optionally reads the text of a
---   built-in corpus for Ergopti Studio (composer/studio_corpus_text.lua read):
---   on_done(true, bytes) or on_done(false, code, detail). Only the editor
---   window offers it; elsewhere studio_corpus_text is refused.
--- deps.push(function_name, payload) evaluates window.<function_name>(payload).
--- deps.run_script(text) optionally runs a built-in corpus's generated tables in
---   the editor window's page (studio_corpus); false when the page refused it.
--- deps.strings() returns the translated strings the page shows.
--- deps.open_url(url) opens an https URL; deps.close() closes the window.
--- deps.log(level, message, ...) logs through the driver's logger.
--- @param deps table
--- @return table controller { on_message(payload) -> handled, open_editor() -> boolean }
function M.new(deps)
	local controller = { result = nil }
	local editor_window = deps.editor_window == true
	-- The editor window shows the editor as soon as its page is ready.
	local page_ready, editor_wanted = false, editor_window

	local function push_state()
		return deps.push("updateState", M.page_state(deps.registry.snapshot(), controller.result))
	end

	local function operation_done(id, action, extension)
		return function(ok, detail_or_code, detail)
			if ok then
				local warning = nil
				if type(detail_or_code) == "table" and detail_or_code.consent == true then
					-- macOS asks the user to allow a keyboard it has not seen before.
					warning = "macos_consent"
				elseif type(detail_or_code) == "table" and detail_or_code.enabled == false then
					-- macOS lists it and turns it on at the next login: not a missing step for the user.
					warning = detail_or_code.pending_activation == true and "pending_logout" or "not_enabled"
				end
				controller.result = { id = id, action = action, ok = true, warning = warning }
				if extension then
					reload_extensions(deps, id)
				elseif action ~= "select" and action ~= "add_source" then
					layout_changed(deps, id)
				end
			else
				controller.result = { id = id, action = action, ok = false, code = tostring(detail_or_code),
					detail = detail ~= nil and tostring(detail) or nil }
			end
			push_state()
		end
	end

	--- Handles one message from the page.
	--- @param payload any Decoded message.
	--- @return boolean handled False for anything outside the allowlist.
	function controller.on_message(payload)
		if type(payload) ~= "table" or type(payload.action) ~= "string" or not M.ACTIONS[payload.action] then
			deps.log("warn", "Refused a layout manager message outside the allowlist.")
			return false
		end
		local action, id = payload.action, payload.id
		if action == "ready" then
			controller.result = nil
			page_ready = true
			deps.push("initData", { strings = deps.strings(),
				state = M.page_state(deps.registry.snapshot(), nil),
				source_editor = offers_source(deps.registry),
				source_pick = type(deps.pick_source) == "function",
				source_export = offers_export(deps.registry),
				source_saved = editor_window and offers_saved(deps.registry),
				nav_apply = type(deps.apply_nav) == "function",
				emulate = offers_emulate(deps),
				keystats = editor_window and type(deps.read_keystats) == "function",
				studio_store = editor_window and offers_studio(deps.registry),
				studio_workspace = editor_window and offers_workspace(deps.registry),
				lua_export = editor_window and type(deps.registry.source_export_step) == "function",
				setup_stub = editor_window and type(deps.registry.studio_setup_stub) == "function",
				studio_hotstrings = editor_window and type(deps.read_hotstrings) == "function",
				studio_corpus_text = editor_window and type(deps.read_corpus_text) == "function" })
			-- The editor window lists no catalogue: it needs the platform alone.
			if not editor_window then deps.registry.refresh(function() push_state() end) end
			if editor_window then
				controller.show_tab()
				controller.show_nav()
			end
			if editor_wanted then
				editor_wanted = false
				M.handle_source(deps, "source_open", {})
			end
			return true
		end
		if action == "refresh" then
			deps.registry.refresh(function() push_state() end)
			return true
		end
		if action == "close" then
			deps.close()
			return true
		end
		if action == "open_editor" then
			if type(deps.open_editor_window) ~= "function" or not offers_source(deps.registry) then
				deps.log("warn", "Refused to open the layout editor window: this host has no editor window.")
				return false
			end
			return deps.open_editor_window() ~= false
		end
		if action == "composer_open" or action == "composer_save" or action == "composer_emulate" then
			return M.handle_composer(deps, controller, action, payload, push_state)
		end
		if action == "source_open" or action == "source_save" then
			return M.handle_source(deps, action, payload)
		end
		if action == "source_saved" then
			if not editor_window then
				deps.log("warn", "Refused a saved layouts request: only the editor window lists them.")
				return false
			end
			return M.handle_saved(deps, payload)
		end
		if action == "source_export" then
			return M.handle_export(deps, payload)
		end
		if action == "lua_export" then
			local request = payload.request
			if not editor_window or type(deps.registry.source_export_step) ~= "function"
				or type(request) ~= "number" or request < 1 or request % 1 ~= 0 then
				deps.log("warn", "Refused an export step: only the editor window of a host that runs them offers it, with a request number.")
				return false
			end
			deps.registry.source_export_step({ step = payload.step, input = payload.input }, function(ok, output_or_code, detail)
				if ok then
					deps.push("luaExportResult", { request = request, ok = true, output = output_or_code })
				else
					deps.push("luaExportResult", { request = request, ok = false, code = tostring(output_or_code),
						detail = detail ~= nil and tostring(detail) or nil })
				end
			end)
			return true
		end
		if action == "kbd_setup_stub" then
			local request = payload.request
			if not editor_window or type(deps.registry.studio_setup_stub) ~= "function"
				or type(request) ~= "number" or request < 1 or request % 1 ~= 0 then
				deps.log("warn", "Refused a Windows installer request: only the editor window of a host that ships it offers it, with a request number.")
				return false
			end
			deps.registry.studio_setup_stub(function(ok, bytes_or_code, detail)
				if ok then
					deps.push("kbdSetupStub", { request = request, ok = true, data = Base64.encode(bytes_or_code) })
				else
					deps.push("kbdSetupStub", { request = request, ok = false, code = tostring(bytes_or_code),
						detail = detail ~= nil and tostring(detail) or nil })
				end
			end)
			return true
		end
		if action == "studio_corpus" then
			if not editor_window or type(deps.registry.studio_corpus) ~= "function" or type(deps.run_script) ~= "function" then
				deps.log("warn", "Refused an Ergopti Studio corpus request: only the Studio window of a host that runs corpus tables offers it.")
				return false
			end
			return M.handle_studio(deps, action, payload)
		end
		if action == "studio_layouts" or action == "studio_layout_save" or action == "studio_layout_remove"
			or action == "studio_profile_load" or action == "studio_profile_save" then
			if not editor_window or not offers_studio(deps.registry) then
				deps.log("warn", "Refused an Ergopti Studio layout message: only the Studio window of a host that keeps them offers it.")
				return false
			end
			return M.handle_studio(deps, action, payload)
		end
		if action == "studio_workspace_load" or action == "studio_workspace_save" then
			if not editor_window or not offers_workspace(deps.registry) then
				deps.log("warn", "Refused an Ergopti Studio workspace message: only the Studio window of a host that keeps it offers it.")
				return false
			end
			return M.handle_studio(deps, action, payload)
		end
		if action == "studio_hotstrings" then
			local request = payload.request
			if not editor_window or type(deps.read_hotstrings) ~= "function"
				or type(request) ~= "number" or request < 1 or request % 1 ~= 0 then
				deps.log("warn", "Refused a Studio hotstrings read: only the editor window of a host that reads them offers it, with a request number.")
				return false
			end
			deps.read_hotstrings(payload.sections, function(ok, answer_or_code, detail)
				if ok then
					deps.push("studioHotstrings", { request = request, ok = true, hotstrings = answer_or_code })
				else
					deps.push("studioHotstrings", { request = request, ok = false, code = tostring(answer_or_code),
						detail = detail ~= nil and tostring(detail) or nil })
				end
			end)
			return true
		end
		if action == "studio_corpus_text" then
			if not editor_window then
				deps.log("warn", CORPUS_TEXT_REFUSAL)
				return false
			end
			return M.handle_corpus_text(deps, payload)
		end
		if action == "open_link" then
			if not editor_window or type(payload.url) ~= "string" or not payload.url:match("^https://[^%s]+$") then
				deps.log("warn", "Refused a Studio link: only the Ergopti Studio window opens an https link.")
				return false
			end
			deps.open_url(payload.url)
			return true
		end
		if action == "keystats_ngrams" then
			if not editor_window or type(deps.read_keystats) ~= "function" then
				deps.log("warn", "Refused a keystats read: only the Ergopti Studio window of a host that reads keystats offers it.")
				return false
			end
			deps.read_keystats(function(result)
				result = type(result) == "table" and result or {}
				if result.ok == true and type(result.ngrams) == "table" then
					deps.push("keystatsNgrams", { ok = true, ngrams = result.ngrams })
				else
					deps.push("keystatsNgrams", { ok = false,
						code = type(result.code) == "string" and result.code or require("metrics.engine.view.studio_ngrams").CODES.unreadable })
				end
			end)
			return true
		end
		if action == "source_pick" then
			if type(deps.pick_source) ~= "function" then
				deps.log("warn", "Refused a layout editor file pick: this host lets the page pick files.")
				return false
			end
			deps.pick_source(function(data) deps.push("sourcePicked", data) end)
			return true
		end
		if action == "nav_save" then
			if type(deps.apply_nav) ~= "function" then
				deps.log("warn", "Refused a navigation layer save: this host does not apply it from the layout editor.")
				return false
			end
			if type(payload.text) ~= "string" then
				deps.log("warn", "Refused a navigation layer save without its layers.toml text.")
				return false
			end
			deps.apply_nav(payload.text, function(result)
				result = type(result) == "table" and result or {}
				deps.push("navResult", { saved = result.saved == true, applied = result.applied == true,
					errors = type(result.errors) == "table" and result.errors or {} })
			end)
			return true
		end
		if type(id) ~= "string" or not id:match(ID_PATTERN) then
			deps.log("warn", "Refused a layout manager '%s' without a valid layout id.", action)
			return false
		end
		local snapshot = deps.registry.snapshot()
		if action == "open_homepage" then
			local entry = index_entry(snapshot.index, id) or (snapshot.installed or {})[id]
			local homepage = type(entry) == "table" and entry.homepage or nil
			if type(homepage) ~= "string" or not homepage:match("^https://[^%s]+$") then
				deps.log("warn", "Refused to open the homepage of '%s': none is published over https.", id)
				return false
			end
			deps.open_url(homepage)
			return true
		end
		-- The actions a host declares (snapshot.capabilities): refused for a layout
		-- outside the declaration, even if the page offered the button.
		if action == "install_system" or action == "add_source" then
			local operation = deps.registry[action]
			if type(operation) ~= "function"
				or not M.capability_covers((snapshot.capabilities or {})[action], id) then
				deps.log("warn", "Refused to %s '%s': this host does not offer it for that layout.", action, id)
				return false
			end
			if action == "add_source" and not (snapshot.installed or {})[id] then
				deps.log("warn", "Refused to add '%s' to the input sources: it is not installed.", id)
				return false
			end
			if action == "install_system" and not index_entry(snapshot.index, id) then
				deps.log("warn", "Refused to install '%s' for every user: the catalogue does not list it.", id)
				return false
			end
			operation(id, operation_done(id, action))
			push_state()
			return true
		end
		if action == "install" or action == "update" then
			if not index_entry(snapshot.index, id) then
				deps.log("warn", "Refused to %s '%s': the catalogue does not list it.", action, id)
				return false
			end
			deps.registry.install(id, operation_done(id, action, carries_extension(snapshot, id)))
			push_state()
			return true
		end
		if not (snapshot.installed or {})[id] then
			deps.log("warn", "Refused to %s '%s': it is not installed.", action, id)
			return false
		end
		if action == "uninstall" then
			deps.registry.uninstall(id, operation_done(id, action, carries_extension(snapshot, id)))
		else
			deps.registry.select(id, operation_done(id, action))
		end
		push_state()
		return true
	end

	--- Shows the editor, as the page's « Editor » button does: at once when the
	--- page is ready, else as soon as it says so. A host without the editor's
	--- file operations refuses.
	--- @return boolean accepted
	function controller.open_editor()
		if not offers_source(deps.registry) then
			deps.log("warn", "Refused to open the layout editor: this host has no source operations.")
			return false
		end
		if page_ready then return M.handle_source(deps, "source_open", {}) end
		editor_wanted = true
		return true
	end

	--- Shows the Studio tab an entry asked for, now when the page is ready, else
	--- on its ready.
	--- @return boolean pushed
	function controller.show_tab()
		if not editor_window or not page_ready or type(deps.take_tab) ~= "function" then return false end
		local tab = deps.take_tab()
		if tab == nil then return false end
		return deps.push("studioTab", tab) ~= false
	end

	--- Shows the navigation layer a « Navigation layer » entry asked for, now
	--- when the page is ready, else on its ready.
	--- @return boolean pushed
	function controller.show_nav()
		if not editor_window or not page_ready or type(deps.take_nav) ~= "function" then return false end
		local nav = deps.take_nav()
		if nav == nil then return false end
		return deps.push("studioNav", nav) ~= false
	end

	return controller
end

--- The translated strings a layout window page shows, from its strings.json.
--- @param path string|nil Absolute path of the page's strings.json.
--- @param read function read(path) -> string|nil
--- @param translate function translate(key) -> text
--- @param logger table The driver's logger.
--- @param tag string The driver's log tag.
--- @return table key -> text; empty when the list is unreadable.
function M.page_strings(path, read, translate, logger, tag)
	local raw = type(path) == "string" and read(path) or nil
	local ok, doc = pcall(require("core.text.engine.json").decode, raw or "")
	local strings = {}
	if not ok or type(doc) ~= "table" or type(doc.keys) ~= "table" then
		logger.error(tag, "The layout window strings list %s is unreadable.", tostring(path))
		return strings
	end
	for _, key in ipairs(doc.keys) do strings[key] = translate(key) end
	return strings
end

return M
