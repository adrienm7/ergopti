--- tests/unit/layouts/ui/test_manager_bridge_wiring.lua

--- ==============================================================================
--- MODULE: Layout Manager Bridge, Wiring (Linux)
--- DESCRIPTION:
--- Every message of the two layout windows over recording collaborators: each
--- reaches its owner and is answered in its own window, a page that closes at any
--- moment of a message causes nothing more, and a daemon that injects nothing gets
--- its own modules (layouts/ui/layout_manager/bridge.lua).
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "layouts.ui.layout_manager.bridge"
local MANAGER, EDITOR = require("settings._generated.keys").COMMAND.LAYOUT_MANAGER, "layout_editor_window"
local SOURCE = { source = "[layout]", keylayout = "<keyboard/>" }

--- One message of each kind, with the push that answers it, or what it does.
local MESSAGES = {
	{ MANAGER, { action = "ready" }, "initData" },
	{ MANAGER, { action = "refresh" }, "updateState" },
	{ MANAGER, { action = "close" }, does = "hide" },
	{ MANAGER, { action = "open_editor" }, does = "show" },
	{ MANAGER, { action = "open_homepage", id = "a" }, does = "run" },
	{ MANAGER, { action = "install", id = "a" }, "updateState", does = "install" },
	{ MANAGER, { action = "uninstall", id = "a" }, "updateState", does = "uninstall" },
	{ MANAGER, { action = "select", id = "a" }, "updateState", does = "select" },
	{ MANAGER, { action = "install_system", id = "a" }, "updateState", does = "install_system" },
	{ EDITOR, { action = "ready" }, "initData" },
	{ EDITOR, { action = "composer_open" }, "composerData" },
	{ EDITOR, { action = "composer_save", source = SOURCE.source, keylayout = SOURCE.keylayout }, "composerResult" },
	{ EDITOR, { action = "composer_emulate", source = SOURCE.source, keylayout = SOURCE.keylayout }, "composerResult", does = "choose" },
	{ EDITOR, { action = "source_open" }, "sourceData" },
	{ EDITOR, { action = "source_save", filename = "a.toml", text = "x" }, "sourceResult" },
	{ EDITOR, { action = "source_export", filename = "a.toml", data = "x" }, "exportResult" },
	{ EDITOR, { action = "nav_save", text = "[layers]" }, "navResult", does = "apply_text" },
	{ EDITOR, { action = "lua_export", request = 1, step = "s", input = "i" }, "luaExportResult" },
	{ EDITOR, { action = "kbd_setup_stub", request = 1 }, "kbdSetupStub" },
	{ EDITOR, { action = "studio_corpus", request = 1, id = "fr" }, "studioCorpus" },
	{ EDITOR, { action = "studio_corpus_text", request = 1, path = "p", sha256 = "s", bytes = 1 }, "studioCorpusText" },
	{ EDITOR, { action = "studio_layouts", request = 1 }, "studioLayouts" },
	{ EDITOR, { action = "studio_layout_save", request = 1, id = "a", text = "{}" }, "studioLayoutResult" },
	{ EDITOR, { action = "studio_layout_remove", request = 1, id = "a" }, "studioLayoutResult" },
	{ EDITOR, { action = "studio_profile_load", request = 1 }, "studioProfile" },
	{ EDITOR, { action = "studio_profile_save", request = 1, text = "{}" }, "studioProfileResult" },
	{ EDITOR, { action = "studio_workspace_load", request = 1 }, "studioWorkspace" },
	{ EDITOR, { action = "studio_workspace_save", request = 1, text = "{}" }, "studioWorkspaceResult" },
	{ EDITOR, { action = "studio_hotstrings", request = 1, sections = {} }, "studioHotstrings" },
	{ EDITOR, { action = "keystats_ngrams" }, "keystatsNgrams" },
	{ EDITOR, { action = "open_link", url = "https://example.org" }, does = "run" },
}

--- The modules a daemon that injects nothing uses.
local OWN = {
	webview_manager = "core.ui.ui.webview_manager", shell = "core.process.adapters.shell_runner", i18n = "core.i18n.engine.i18n",
	layout_registry = "layouts.engine.registry.registry", nav_layer_save = "keyboard.engine.layers.nav_layer_save",
	keystats_reader = "metrics.engine.reader.sqlite_reader", studio_snapshot = "metrics.engine.studio_snapshot",
	studio_hotstrings = "hotstrings.engine.catalogue.studio_ports", event_loop = "core.events.loop",
	config_paths = "settings.engine.paths", keystats_writer = "metrics.engine.journal.sqlite_writer",
	layout_emulation_preferences = "layouts.engine.registry.emulation_preferences", layout_emulation = "layouts.engine.registry.emulation",
}

--- The registry's operations: each answers at once with a plausible success.
--- @param did function Records one effect.
--- @return table registry
local function registry_double(did)
	local entry = { id = "a", name = "A", homepage = "https://example.org" }
	local registry = { snapshot = function()
		return { platform = "linux", installed = { a = entry }, index = { layouts = { entry } },
			capabilities = { install_system = { scope = "all" } } }
	end }
	local answers = { studio_corpus = { true, "TABLES" }, studio_list = { true, {} }, composer_open = { {} }, source_open = { {} },
		composer_emulate = { true, nil, nil, "composed" }, studio_setup_stub = { true, "exe" } }
	for _, name in ipairs({ "refresh", "install", "uninstall", "select", "install_system", "composer_open", "composer_save",
		"composer_emulate", "source_open", "source_save", "source_export", "studio_list", "studio_save", "studio_remove",
		"studio_corpus", "studio_corpus_text", "studio_profile_load", "studio_profile_save", "studio_workspace_load",
		"studio_workspace_save", "source_export_step", "studio_setup_stub" }) do
		registry[name] = function(...)
			did(name)
			local arguments = table.pack and table.pack(...) or { n = select("#", ...), ... }
			arguments[arguments.n]((table.unpack or unpack)(answers[name] or { true, "text" }))
		end
	end
	return registry
end

-- The store changed since every earlier read of the process.
local revision = 0

--- A daemon over recording collaborators.
--- @param options table|nil { allowed = how many times the page answers that it is current }
--- @return table state
--- @return table record { effects = name -> count, scripts, late = effects after the page was gone, looks }
local function daemon(options)
	options = options or {}
	local record = { effects = {}, scripts = {}, late = {}, looks = 0, deferred = {} }
	local gone = false
	local function did(name)
		record.effects[name] = (record.effects[name] or 0) + 1
		if gone then record.late[#record.late + 1] = name end
	end
	local function effect(name, answer) return function() did(name); return answer end end
	return {
		webview_manager = {
			page_current = function()
				record.looks = record.looks + 1
				gone = gone or record.looks > (options.allowed or math.huge)
				return not gone
			end,
			eval_js = function(app, js) did("eval_js"); record.scripts[#record.scripts + 1] = { app, js }; return true end,
			hide = effect("hide", true), show = effect("show", true),
		},
		shell = { has_command = function() return true end, quote = function(value) return value end, run = effect("run") },
		i18n = { get = function(key) return "i18n:" .. key end },
		layout_registry = registry_double(did),
		nav_layer_save = { apply_text = function() did("apply_text"); return { saved = true } end,
			studio_nav = function() return { text = "[layers]" } end },
		keystats_reader = { read_studio_ngrams = function() did("read_studio_ngrams"); return {}, true end },
		studio_snapshot = { ports = function()
			did("ports")
			-- An older read is saved, so the page gets it before the store is read.
			local Ngrams = require("metrics.engine.view.studio_ngrams")
			local older = Ngrams.encode_snapshot("older", Ngrams.project({}))
			return { read = function() return older, "ok" end, write = function() return true end }
		end },
		studio_hotstrings = { read = function(_, done) did("read_hotstrings"); done(true, {}) end },
		event_loop = { defer = function(work) record.deferred[#record.deferred + 1] = work; work(); return true end },
		config_paths = { metrics_path = function() did("metrics_path"); return "/dev/null" end },
		keystats_writer = { get_revision = function() did("get_revision"); revision = revision + 1; return revision end },
		layout_emulation_preferences = { choose = effect("choose", true) },
		layout_emulation = { reload_if_started = effect("reload_if_started", true), status = function() return { active = false } end },
	}, record
end

--- A fresh handler of one window.
local function handler(app)
	local Bridge = helpers.load_module(MODULE)
	return app == EDITOR and Bridge.editor or Bridge, Bridge
end

--- How many scripts call one function of a window's page.
local function pushes(record, app, name)
	local total = 0
	for _, script in ipairs(record.scripts) do
		if script[1] == app and script[2]:match("^if%(window%." .. name .. "%) window%." .. name .. "%(.*%)$") then total = total + 1 end
	end
	return total
end

--- Whether a window received a script holding a fragment.
local function received(record, app, fragment)
	for _, script in ipairs(record.scripts) do
		if script[1] == app and script[2]:find(fragment, 1, true) then return true end
	end
	return false
end

local function message_cases()
	helpers.it("hands each message to its owner and answers in the window that sent it", function()
		for _, message in ipairs(MESSAGES) do
			local state, record = daemon()
			local context = { app_name = message[1], epoch = 1 }
			helpers.assert_eq(handler(message[1]).on_message(message[2], state, context), { handled = true }, message[2].action)
			if message[3] then helpers.assert_true(pushes(record, message[1], message[3]) >= 1, message[2].action) end
			if message.does then helpers.assert_eq(record.effects[message.does], 1, message[2].action) end
			if message[2].action == "install" then
				helpers.assert_eq(pushes(record, MANAGER, "updateState"), 2, "its end, then what runs now")
			end
		end
	end)

	helpers.it("does nothing more once the page is gone, at whatever step of a message", function()
		for _, message in ipairs(MESSAGES) do
			local context = { app_name = message[1], epoch = 1 }
			for allowed = 0, 12 do
				local state, record = daemon({ allowed = allowed })
				handler(message[1]).on_message(message[2], state, context)
				helpers.assert_eq(record.late, {}, message[2].action .. " after look " .. allowed)
			end
		end
	end)

	helpers.it("refuses to open the editor for a page that is gone, or a machine-wide install no registry offers", function()
		local state = daemon({ allowed = 1 })
		local context = { app_name = MANAGER, epoch = 1 }
		helpers.assert_eq(handler(MANAGER).on_message({ action = "open_editor" }, state, context), { handled = false })
		state = daemon()
		state.layout_registry.install_system = nil
		helpers.assert_eq(handler(MANAGER).on_message({ action = "install_system", id = "a" }, state, context), { handled = false })
	end)
end

local function interrupted_cases()
	-- A window closed during an operation left the emulation typing the old layout, and
	-- the extension of the new one unloaded until the next start.
	helpers.it("applies a layout change whose window closed while it ran (layout-change-closed-window)", function()
		for operation, message in pairs({ composer_save = { action = "composer_save", source = "s", keylayout = "k" },
			install = { action = "install", id = "composed" }, uninstall = { action = "uninstall", id = "composed" } }) do
			local app = operation == "composer_save" and EDITOR or MANAGER
			local state, record = daemon()
			local finish = nil
			local layout = { id = "composed", name = "C" }
			state.layout_registry.snapshot = function() return { platform = "linux", installed = { composed = layout }, index = { layouts = { layout } } } end
			state.layout_registry[operation] = function(...) finish = select(select("#", ...), ...) end
			state.layout_emulation.status = function() return { active = true, id = "composed" } end
			local Window = handler(app)
			Window.on_message(message, state, { app_name = app, epoch = 1 })
			Window.on_window_closed(1)
			local scripts = #record.scripts
			finish(true)
			helpers.assert_eq({ record.effects.reload_if_started, #record.scripts }, { 1, scripts }, operation)
		end
	end)

	helpers.it("runs a corpus's tables bare, and says when the page did not take them", function()
		local state, record = daemon()
		local corpus = { action = "studio_corpus", request = 1, id = "fr" }
		local context = { app_name = EDITOR, epoch = 1 }
		handler(EDITOR).on_message(corpus, state, context)
		helpers.assert_eq(record.scripts[1], { EDITOR, "TABLES" })
		helpers.assert_contains(record.scripts[2][2], '"ok":true')
		for label, eval in pairs({ refuses = function() return false end, unsure = function() return "yes" end, raises = function() error("gone") end }) do
			local scripts = {}
			state.webview_manager.eval_js = function(_, js) scripts[#scripts + 1] = js; return eval() end
			handler(EDITOR).on_message(corpus, state, context)
			helpers.assert_contains(scripts[2], '"ok":false', label)
		end
	end)
end

local function own_module_cases()
	helpers.it("uses the daemon's own modules when it injects none", function()
		local doubles, record = daemon()
		local names = {}
		for field, name in pairs(OWN) do names[name] = doubles[field] end
		local saved = {}
		for name, double in pairs(names) do saved[name], package.loaded[name] = package.loaded[name] or false, double end
		local ok, err = pcall(function()
			for _, message in ipairs(MESSAGES) do
				record.scripts, record.effects = {}, {}
				handler(message[1]).on_message(message[2], nil, { app_name = message[1], epoch = 1 })
				if message[3] then helpers.assert_true(pushes(record, message[1], message[3]) >= 1, message[2].action) end
				if message.does then helpers.assert_eq(record.effects[message.does], 1, message[2].action) end
				if message[2].action == "keystats_ngrams" then
					helpers.assert_eq({ record.effects.metrics_path, record.effects.ports, record.effects.get_revision ~= nil, #record.deferred > 0 },
						{ 1, 1, true, true })
				end
				if message[2].action == "ready" and message[1] == MANAGER then helpers.assert_contains(record.scripts[1][2], '"i18n:') end
			end
		end)
		for name in pairs(names) do package.loaded[name] = saved[name] or nil end
		assert(ok, err)
	end)

	helpers.it("offers nothing a module does not offer", function()
		for field, action in pairs({ nav_layer_save = "nav_save", keystats_reader = "keystats_ngrams", studio_hotstrings = "studio_hotstrings",
			layout_emulation_preferences = "composer_emulate", layout_emulation = "composer_emulate" }) do
			for _, message in ipairs(MESSAGES) do
				if message[2].action == action then
					local state = daemon()
					state[field] = {}
					helpers.assert_eq(handler(EDITOR).on_message(message[2], state, { app_name = EDITOR, epoch = 1 }), { handled = false }, field)
				end
			end
		end
		for _, field in ipairs({ "studio_snapshot", "event_loop", "keystats_writer" }) do
			local state, record = daemon()
			state[field] = {}
			handler(EDITOR).on_message({ action = "keystats_ngrams" }, state, { app_name = EDITOR, epoch = 1 })
			helpers.assert_eq(pushes(record, EDITOR, "keystatsNgrams") >= 1, true, field)
		end
	end)
end

--- Runs a body with the shim's error lines counted.
local function errors_of(body)
	local Logger = require("core.logger.engine.shim")
	local real, errors = Logger.error, 0
	Logger.error = function() errors = errors + 1 end
	local ok, err = pcall(body)
	Logger.error = real
	assert(ok, err)
	return errors
end

local function waiting_cases()
	helpers.it("shows the navigation layer once, only to a page it was asked for", function()
		local state, record = daemon()
		local Editor = handler(EDITOR)
		local context = { app_name = EDITOR, epoch = 1 }
		Editor.on_message({ action = "ready" }, state, context)
		helpers.assert_eq(pushes(record, EDITOR, "studioNav"), 0, "nothing asked for it")
		Editor.want_nav()
		Editor.on_message({ action = "ready" }, state, context)
		helpers.assert_eq(pushes(record, EDITOR, "studioNav"), 1, "taken once")
		Editor.on_message({ action = "ready" }, state, context)
		helpers.assert_eq(pushes(record, EDITOR, "studioNav"), 1, "not at the next ready")
	end)

	helpers.it("forgets what a window was asked when it is reset", function()
		local state, record = daemon()
		local Editor = handler(EDITOR)
		Editor.want_nav()
		Editor.want_tab("compare")
		Editor._reset()
		Editor.on_message({ action = "ready" }, state, { app_name = EDITOR, epoch = 1 })
		helpers.assert_eq({ pushes(record, EDITOR, "studioNav"), pushes(record, EDITOR, "studioTab") }, { 0, 0 })
		Editor._reset()
		Editor.want_tab("compare")
		helpers.assert_eq(pushes(record, EDITOR, "studioTab"), 0, "nor the page it had")
	end)

	helpers.it("tells the page and the log why the navigation layer cannot be shown", function()
		for _, nav in ipairs({ { apply_text = function() end, studio_nav = function() error("no layer file", 0) end }, {} }) do
			local state, record = daemon()
			state.nav_layer_save = nav
			local Editor = handler(EDITOR)
			Editor.want_nav()
			helpers.assert_eq(errors_of(function() Editor.on_message({ action = "ready" }, state, { app_name = EDITOR, epoch = 1 }) end), 1)
			helpers.assert_eq(pushes(record, EDITOR, "studioNav"), 1)
			if nav.studio_nav then helpers.assert_eq(received(record, EDITOR, '"error":"no layer file"'), true) end
		end
	end)

	helpers.it("opens the editor on its editing tab, in its own window", function()
		local state, record = daemon()
		local Manager, Bridge = handler(MANAGER)
		Manager.on_message({ action = "open_editor" }, state, { app_name = MANAGER, epoch = 1 })
		Bridge.editor.on_message({ action = "ready" }, state, { app_name = EDITOR, epoch = 2 })
		helpers.assert_eq(received(record, EDITOR, 'if(window.studioTab) window.studioTab("edit")'), true)
		state.webview_manager.show = nil
		helpers.assert_eq(Manager.on_message({ action = "open_editor" }, state, { app_name = MANAGER, epoch = 1 }), { handled = false })
	end)
end

local function owner_cases()
	helpers.it("keeps one controller for one page, and makes another for another", function()
		local state, record = daemon()
		local Editor = handler(EDITOR)
		local function ask(own, epoch) Editor.on_message({ action = "source_open" }, own, { app_name = EDITOR, epoch = epoch }) end
		local function ready_page_shows()
			local before = pushes(record, EDITOR, "studioTab")
			Editor.want_tab("compare")
			return pushes(record, EDITOR, "studioTab") > before
		end
		Editor.on_message({ action = "ready" }, state, { app_name = EDITOR, epoch = 1 })
		ask(state, 1)
		helpers.assert_eq(ready_page_shows(), true, "the page is still the ready one")
		ask(state, 2)
		helpers.assert_eq(ready_page_shows(), false, "another page has not said it is ready")
		Editor.on_message({ action = "ready" }, state, { app_name = EDITOR, epoch = 2 })
		local other = {}
		for field, double in pairs(state) do other[field] = double end
		ask(other, 2)
		helpers.assert_eq(ready_page_shows(), false, "another daemon state")
		Editor.on_message({ action = "ready" }, other, { app_name = EDITOR, epoch = 2 })
		local manager = {}
		for name, operation in pairs(other.webview_manager) do manager[name] = operation end
		other.webview_manager = manager
		ask(other, 2)
		helpers.assert_eq(ready_page_shows(), false, "another window manager")
	end)

	helpers.it("answers the editor window's messages with the bridge's own editor", function()
		local Editor, Bridge = handler(EDITOR)
		package.loaded[MODULE] = Bridge
		local own = helpers.load_module("layouts.ui.layout_manager.editor_bridge")
		helpers.assert_eq({ own == Editor, own.bridge_name }, { true, "layout_editor_window_bridge" })
	end)

	helpers.it("shows the end of an earlier page's installation only to a page that is ready", function()
		for _, ready in ipairs({ true, false }) do
			local state, record = daemon()
			local finish = nil
			state.layout_registry.install = function(_, done) finish = done end
			local Manager = handler(MANAGER)
			Manager.on_message({ action = "install", id = "a" }, state, { app_name = MANAGER, epoch = 1 })
			Manager.on_message({ action = ready and "ready" or "open_homepage", id = "a" }, state, { app_name = MANAGER, epoch = 2 })
			local before = pushes(record, MANAGER, "updateState")
			finish(true, {})
			finish(true, {})
			helpers.assert_eq(pushes(record, MANAGER, "updateState") - before, ready and 1 or 0)
		end
	end)
end

local function log_cases()
	--- What the log says of one editor message, at the named level.
	local function said(level, message, state)
		local Logger = require("core.logger.engine.shim")
		local real, lines = Logger[level], {}
		Logger[level] = function(_, text, ...) lines[#lines + 1] = text:format(...) end
		local ok, err = pcall(function() handler(EDITOR).on_message(message, state, { app_name = EDITOR, epoch = 1 }) end)
		Logger[level] = real
		assert(ok, err)
		return lines
	end

	helpers.it("writes the refusal of a message in the log", function()
		local lines = said("warn", { action = "open_link", url = "http://example.org" }, (daemon()))
		helpers.assert_eq(#lines, 1)
		helpers.assert_contains(lines[1], "https")
	end)

	helpers.it("writes in the log that the typing read could not be saved", function()
		local state = daemon()
		state.studio_snapshot.ports = function()
			return { read = function() return nil, "absent" end, write = function() error("disk full", 0) end }
		end
		local lines = said("error", { action = "keystats_ngrams" }, state)
		helpers.assert_eq(#lines, 1)
		helpers.assert_contains(lines[1], "disk full")
	end)
end

local function failure_cases()
	helpers.it("answers the reason an emulation was not saved or not reloaded", function()
		for port, answer in pairs({
			choose = { '"code":"emulate_not_saved"', '"detail":"the layout emulation settings were not saved"' },
			reload_if_started = { '"code":"emulate_failed"', '"detail":"the layout emulation did not reload the composed layout"' },
		}) do
			local state, record = daemon()
			local owner = port == "choose" and state.layout_emulation_preferences or state.layout_emulation
			owner[port] = function() return false end
			handler(EDITOR).on_message({ action = "composer_emulate", source = "s", keylayout = "k" }, state, { app_name = EDITOR, epoch = 1 })
			local script = nil
			for _, pushed in ipairs(record.scripts) do if pushed[2]:find("composerResult", 1, true) then script = pushed[2] end end
			for _, part in ipairs(answer) do helpers.assert_contains(script, part) end
		end
	end)

	helpers.it("shows the user's typing and logs that it could not be saved beside the store", function()
		local state, record = daemon()
		state.studio_snapshot.ports = function()
			return { read = function() return nil, "absent" end, write = function() return false end }
		end
		local Logger = require("core.logger.engine.shim")
		local real, errors = Logger.error, {}
		Logger.error = function(_, message) errors[#errors + 1] = message end
		local ok, problem = pcall(function()
			handler(EDITOR).on_message({ action = "keystats_ngrams" }, state, { app_name = EDITOR, epoch = 1 })
		end)
		Logger.error = real
		helpers.assert_true(ok, tostring(problem))
		helpers.assert_eq(pushes(record, EDITOR, "keystatsNgrams"), 1)
		helpers.assert_eq(#errors, 1)
		helpers.assert_contains(errors[1], "could not be saved beside the keystats store")
	end)

	helpers.it("reports what it cannot push, and what it cannot queue", function()
		local Json, state, record = require("core.text.engine.json"), daemon()
		for label, encode in pairs({ raises = function() error("not JSON") end, empty = function() return nil end }) do
			local real = Json.encode
			Json.encode = encode
			local ok, errors = pcall(errors_of, function()
				handler(EDITOR).on_message({ action = "source_open" }, state, { app_name = EDITOR, epoch = 1 })
			end)
			Json.encode = real
			helpers.assert_eq({ ok, errors, #record.scripts }, { true, 1, 0 }, label)
		end
		state.event_loop.defer = function() return false end
		local ok, err = pcall(handler(EDITOR).on_message, { action = "keystats_ngrams" }, state, { app_name = EDITOR, epoch = 1 })
		helpers.assert_eq(ok, false)
		helpers.assert_eq(err:match("^the fresh .+ read could not be queued$"), err, "the reason, without a line of code")
	end)
end

helpers.describe("layout manager bridge wiring: messages", message_cases)
helpers.describe("layout manager bridge wiring: a window or a page that fails on the way", interrupted_cases)
helpers.describe("layout manager bridge wiring: the daemon's modules", own_module_cases)
helpers.describe("layout manager bridge wiring: what waits for a page", waiting_cases)
helpers.describe("layout manager bridge wiring: one owner per page", owner_cases)
helpers.describe("layout manager bridge wiring: what the log says", log_cases)
helpers.describe("layout manager bridge wiring: what it cannot do", failure_cases)
