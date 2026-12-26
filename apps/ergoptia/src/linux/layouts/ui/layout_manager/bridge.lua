--- layouts/ui/layout_manager/bridge.lua

--- ==============================================================================
--- BRIDGE HANDLER: Layout Manager
--- DESCRIPTION:
--- Implements the protocol of _shared/ui/layout_manager/script.js on Linux.
--- Bridge name: "layout_manager_bridge". The message rules and the page state
--- are shared with macOS (_shared/layouts/engine/manager_bridge.lua); this file
--- wires them to the Linux registry client, the WebKitGTK window and xdg-open.
--- The layout editor has its own window (_shared/ui/layout_editor_window, bridge
--- "layout_editor_window_bridge"): M.editor is its handler, built by the same
--- factory, and the manager page's open_editor shows it.
--- When the manager window cannot open, on_window_unavailable offers its
--- essential Ergopti actions without it (layouts/ui/layout_manager/tray_actions.lua).
--- ==============================================================================

local Json          = require("core.text.engine.json")
local Logger        = require("core.logger.engine.shim")
local Paths         = require("core.fs.engine.paths")
local FileSystem    = require("core.fs.adapters.file_system")
local ManagerBridge = require("layouts.engine.manager_bridge")
local LayoutChange  = require("layouts.ui.layout_manager.change")
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "bridge.layout_manager"

-- The two windows: the app (a directory of _shared/ui), its bridge, the strings
-- its page declares and whether it is the layout editor's own window.
local MANAGER_SPEC = {
	app_name = require("settings.engine.keys").COMMAND.LAYOUT_MANAGER,
	bridge_name = "layout_manager_bridge",
	strings_file = "ui/layout_manager/strings.json",
	editor_window = false,
}
local EDITOR_SPEC = {
	app_name = "layout_editor_window",
	bridge_name = "layout_editor_window_bridge",
	strings_file = "ui/layout_editor_window/strings.json",
	editor_window = true,
}

--- A dependency injected by tests, or the production module.
--- @param state table
--- @param field string
--- @param module_name string
--- @return table|nil
local function dependency(state, field, module_name)
	if type(state[field]) == "table" then return state[field] end
	local ok, module = pcall(require, module_name)
	return ok and type(module) == "table" and module or nil
end

--- A dependency kept only when it offers the operation the page needs of it.
--- @param state table
--- @param field string
--- @param module_name string
--- @param operation string
--- @return table|nil
local function capability(state, field, module_name, operation)
	local module = dependency(state, field, module_name)
	return module and type(module[operation]) == "function" and module or nil
end

--- The translated strings a page shows.
--- @param i18n table|nil
--- @param strings_file string The page's strings.json under _shared.
--- @return table
local function page_strings(i18n, strings_file)
	return ManagerBridge.page_strings(Paths.shared(strings_file), FileSystem.read, function(key)
		return type(i18n) == "table" and type(i18n.get) == "function" and i18n.get(key) or key
	end, Logger, LOG)
end

-- The module, declared before the handlers: the manager window's « Layout
-- editor » asks the editor window's handler for its tab.
local M

--- Builds the bridge handler of one window.
--- @param spec table MANAGER_SPEC or EDITOR_SPEC.
--- @return table handler { bridge_name, on_message, on_window_closed, _reset }
local function new_handler(spec)
	local H = { bridge_name = spec.bridge_name }
	-- Registry work can outlive a page; its UI callbacks retain that exact owner.
	local _controller, _controller_owner = nil, nil
	-- Whether a « Navigation layer » entry waits for this window's page.
	local _nav_wanted = false
	-- The Studio tab an entry waits for this window's page to show.
	local _tab_wanted = nil

	--- The controller wired to this daemon.
	--- @param state table
	--- @return table
	local function controller(state, context)
		local manager = dependency(state, "webview_manager", "core.ui.ui.webview_manager")
		local epoch = type(context) == "table" and context.epoch or nil
		if epoch ~= nil and (type(epoch) ~= "number" or context.app_name ~= spec.app_name) then return nil end
		local native_current = manager and manager.page_current
		local function page_current()
			if epoch == nil then return true end
			local called, current = pcall(native_current, spec.app_name, epoch)
			return called and current == true and manager.page_current == native_current
		end
		if not page_current() then return nil end
		if _controller and _controller_owner.manager == manager
			and _controller_owner.state == state and _controller_owner.epoch == epoch then return _controller end
		local registry = dependency(state, "layout_registry", "layouts.engine.registry.registry")
		if not manager or type(manager.eval_js) ~= "function" or type(registry) ~= "table" then return nil end
		for _, method in ipairs({ "snapshot", "refresh", "install", "uninstall", "select" }) do
			if type(registry[method]) ~= "function" then
				Logger.error(LOG, "The layout registry exposes no %s operation.", method)
				return nil
			end
		end
		local owner = { manager = manager, state = state, epoch = epoch }
		_controller_owner = owner
		local function current() return _controller_owner == owner and page_current() end
		--- What a page asks, and what answers it, runs only while that exact page shows.
		local function live(operation)
			return function(...)
				if current() then return operation(...) end
				return false
			end
		end
		-- Keep a global refresh running, but revoke its retired page callback before the
		-- shared controller can read a snapshot or publish an old result.
		local owned_registry = { snapshot = registry.snapshot }
		owned_registry.refresh = live(function(done) return registry.refresh(live(done)) end)
		-- « Install for all users » (install_system) is a layout operation too: the
		-- capability the snapshot declares names it, and a registry without it
		-- leaves the bridge refusing the action.
		for _, method in ipairs({ "install", "uninstall", "select", "install_system" }) do
			local operation = registry[method]
			if type(operation) == "function" then
				owned_registry[method] = live(function(id, done)
					local settled = false
					return operation(id, function(...)
						if settled then return end
						settled = true
						-- The change itself reaches the emulation and the extensions even once
						-- the page is gone; push() then answers no one.
						done(...)
						if current() then return end
						-- A replacement explicitly observes global busy state on ready.
						-- Publish its fresh snapshot, never this retired operation's result.
						local successor = _controller_owner
						if successor and successor.ready then successor.publish() end
					end)
				end)
			end
		end
		-- The end of these reaches the shared rules even once the page is gone: a saved
		-- composition reloads the emulation that types it, while push() answers no one.
		for _, method in ipairs({ "composer_open", "composer_save", "composer_emulate", "source_open",
			"source_save", "source_saved", "source_export", "studio_list", "studio_save", "studio_remove", "studio_corpus",
			"studio_profile_load", "studio_profile_save", "studio_workspace_load", "studio_workspace_save",
			"source_export_step", "studio_setup_stub" }) do
			if type(registry[method]) == "function" then owned_registry[method] = live(registry[method]) end
		end
		local shell = dependency(state, "shell", "core.process.adapters.shell_runner")
		local i18n = dependency(state, "i18n", "core.i18n.engine.i18n")
		local nav_layer_save = capability(state, "nav_layer_save", "keyboard.engine.layers.nav_layer_save", "apply_text")
		local keystats_reader = capability(state, "keystats_reader", "metrics.engine.reader.sqlite_reader", "read_studio_ngrams")
		local studio_snapshot = capability(state, "studio_snapshot", "metrics.engine.studio_snapshot", "ports")
		local studio_hotstrings = capability(state, "studio_hotstrings", "hotstrings.engine.catalogue.studio_ports", "read")
		local event_loop = capability(state, "event_loop", "core.events.loop", "defer")
		local config_paths = dependency(state, "config_paths", "settings.engine.paths")
		local keystats_writer = capability(state, "keystats_writer", "metrics.engine.journal.sqlite_writer", "get_revision")
		local preferences = capability(state, "layout_emulation_preferences", "layouts.engine.registry.emulation_preferences", "choose")
		-- A changed layout reloads the emulation whether or not « Emulate without
		-- installing » is offered.
		local layout_emulation = dependency(state, "layout_emulation", "layouts.engine.registry.emulation")
		if not layout_emulation or type(layout_emulation.reload_if_started) ~= "function" then preferences = nil end
		-- The composed layout becomes the emulated one, as the menu's « Layout to
		-- emulate » stores it, and the emulation reloads at once
		-- (layouts/engine/registry/emulation.lua).
		local emulate_composed = live(function(id, done)
			if not preferences.choose(id) then
				done(false, "emulate_not_saved", "the layout emulation settings were not saved")
				return
			end
			if layout_emulation.reload_if_started() == false then
				done(false, "emulate_failed", "the layout emulation did not reload the composed layout")
				return
			end
			-- The tray ticks the newly emulated layout, as the menu row and macOS
			-- do (LMH-005).
			if type(state.on_config_changed) == "function" then state.on_config_changed() end
			live(done)(true)
		end)
		local run_script = live(function(text)
			local ran, accepted = pcall(manager.eval_js, spec.app_name, text)
			return ran and accepted == true
		end)
		local function push(function_name, payload)
			local ok, encoded = pcall(Json.encode, payload)
			if not ok or type(encoded) ~= "string" then
				Logger.error(LOG, "The layout manager %s payload could not be pushed.", function_name)
				return
			end
			return run_script("if(window." .. function_name .. ") window." .. function_name .. "(" .. encoded .. ")")
		end
		_controller = ManagerBridge.new({
			registry = owned_registry,
			push = push,
			-- Ergopti Studio runs a built-in corpus's generated tables in this
			-- page; WebKitGTK runs them before the push that follows.
			run_script = spec.editor_window and run_script or nil,
			strings = function() return page_strings(i18n, spec.strings_file) end,
			editor_window = spec.editor_window,
			-- The navigation layer a « Navigation layer » entry asked for, read
			-- when the page takes it (keyboard/engine/layers/nav_layer_save.lua).
			take_tab = spec.editor_window and function()
				local tab = _tab_wanted
				_tab_wanted = nil
				return tab
			end or nil,
			take_nav = spec.editor_window and function()
				if not _nav_wanted then return nil end
				_nav_wanted = false
				local read, nav = pcall(function() return nav_layer_save.studio_nav(state) end)
				if read then return nav end
				Logger.error(LOG, "The navigation layer could not be read for the Studio: %s.", tostring(nav))
				return { error = tostring(nav) }
			end or nil,
			-- The manager page's « Layout editor » shows the editor's own window.
			open_editor_window = not spec.editor_window and live(function()
				if type(manager.show) ~= "function" then return false end
				M.editor.want_tab("edit")
				return manager.show(EDITOR_SPEC.app_name)
			end) or nil,
			open_url = live(function(url)
				if not shell or not shell.has_command("xdg-open") then
					Logger.error(LOG, "xdg-open is unavailable — the layout homepage cannot be opened.")
					return
				end
				shell.run(SystemCommands.path("xdg-open") .. " " .. shell.quote(url) .. " >/dev/null 2>&1 &")
			end),
			close = live(function()
				if type(context) == "table" and type(context.close_owned_window) == "function" then
					context.close_owned_window()
				elseif type(manager.hide) == "function" then
					manager.hide(spec.app_name, epoch)
				end
			end),
			log = function(level, message, ...) Logger[level](LOG, message, ...) end,
			-- A layout that changed while it is the emulated one reloads the
			-- emulation: an uninstalled one stays chosen and stops, a reinstalled one
			-- resumes (maintainer decision, 2026-11-12), and the tray shows its state
			-- (LMH-001, LMH-002).
			layout_changed = function(id) LayoutChange.apply(state, layout_emulation, id, false) end,
			-- A layout whose extension was installed or removed loads or drops its
			-- hotstrings in place, never through a daemon restart, which closed
			-- this window (LMH-004, maintainer decision of 2026-11-25).
			reload_extensions = function(id) return LayoutChange.apply(state, layout_emulation, id, true) end,
			-- The layout editor applies a source's navigation layer through the
			-- window-free layers.toml save (keyboard/engine/layers/nav_layer_save.lua).
			apply_nav = nav_layer_save and live(function(text, done)
				live(done)(nav_layer_save.apply_text(text, state))
			end) or nil,
			-- Ergopti Studio reads the user's own typing from the local keystats
			-- store, read only, for this window alone (metrics/engine/view/studio_ngrams.lua).
			read_keystats = spec.editor_window and keystats_reader and live(function(done)
				require("metrics.engine.view.studio_ngrams").read({
					path = config_paths and config_paths.metrics_path() or nil,
					exists = FileSystem.exists,
					read = keystats_reader.read_studio_ngrams,
					-- The writer's meta.rev, bumped by every ingest; nil while metrics are off.
					stamp = keystats_writer and function()
						local rev = keystats_writer.get_revision()
						return rev ~= nil and tostring(rev) or nil
					end or nil,
					-- The last complete read, saved beside metrics.sqlite, private like it.
					snapshot = studio_snapshot and studio_snapshot.ports() or nil,
					log = function(level, message, ...) Logger[level](LOG, message, ...) end,
					-- The saved read reaches the page before the daemon reads the store.
					defer = event_loop and function(work)
						if not event_loop.defer(live(work)) then
							error("the fresh Ergopti Studio read could not be queued", 0)
						end
					end or nil,
				}, live(done))
			end) or nil,
			-- « Typed with the Ergoptia shortcuts » types with the user's own
			-- hotstrings: the daemon's gates and the personal files it loaded
			-- (hotstrings/engine/catalogue/studio_ports.lua).
			read_hotstrings = spec.editor_window and studio_hotstrings and live(function(sections, done)
				studio_hotstrings.read(sections, live(done))
			end) or nil,
			-- The same option reads a built-in corpus's text, downloaded into the
			-- cache folder by the layout registry (composer/studio_corpus_text.lua).
			read_corpus_text = spec.editor_window and type(registry.studio_corpus_text) == "function"
				and live(function(payload, done) return registry.studio_corpus_text(payload, live(done)) end) or nil,
			-- « Emulate without installing ».
			emulate = preferences and function(id, done) emulate_composed(id, done) end or nil,
		})
		local own_controller = _controller
		owner.publish = function()
			push("updateState", ManagerBridge.page_state(registry.snapshot(), own_controller.result))
		end
		return _controller
	end

	--- Handles an incoming JS message.
	--- @param payload any Action table from host_bridge.js.
	--- @param state table Daemon state and optional test-injected authorities.
	--- @param context table|nil Trusted native app and page epoch.
	--- @return table|nil Diagnostic response; page data is pushed through eval_js.
	function H.on_message(payload, state, context)
		state = type(state) == "table" and state or {}
		local active = controller(state, context)
		if active and type(payload) == "table" and payload.action == "ready" then
			_controller_owner.ready = true
		end
		local handled = active ~= nil and active.on_message(payload)
		return { handled = handled }
	end

	--- Revokes only callbacks belonging to the exact retired native page.
	--- @param epoch number|nil
	function H.on_window_closed(epoch)
		if not _controller_owner or (epoch ~= nil and _controller_owner.epoch ~= epoch) then return end
		_controller, _controller_owner = nil, nil
	end

	--- Asks this window's page to show the navigation layer: at once when its
	--- page is ready, else when it says so.
	function H.want_nav()
		_nav_wanted = true
		if _controller then _controller.show_nav() end
	end

	--- Asks this window's page to show one of its tabs: at once when its page
	--- is ready, else when it says so.
	--- @param tab string « edit », « compare » or « optimize ».
	function H.want_tab(tab)
		_tab_wanted = tab
		if _controller then _controller.show_tab() end
	end

	--- Test seam: forgets the controller and revokes all retained callbacks.
	function H._reset()
		_controller, _controller_owner = nil, nil
		_nav_wanted = false
		_tab_wanted = nil
	end

	return H
end

M = new_handler(MANAGER_SPEC)
M.editor = new_handler(EDITOR_SPEC)

--- Answers the webview manager when the layout manager window cannot open
--- (lgi or WebKitGTK 4.1 missing, or the window refused): the layout manager is
--- core, so its essential actions are offered without it (install and activate
--- Ergopti, or activate it), through the same registry operations as the page
--- (layouts/ui/layout_manager/tray_actions.lua).
--- @param info table { app_name, component, locale, detail } from the webview manager.
--- @return boolean delivered
function M.on_window_unavailable(info)
	return require("layouts.ui.layout_manager.tray_actions").offer_without_window(info)
end

--- Opens the layout editor in its own window (the menu's « Create or edit a
--- layout… »), or brings the open one to the front: its controller answers the
--- page's ready with the last saved source, and an open editor keeps its work.
--- @param manager table The webview manager (ui.webview_manager).
--- @param opts table|nil { nav = true } opens it on the navigation layer: the
---   « Navigation layer » menu row, gesture and shortcut (open_layer_editor);
---   { tab = "edit" } on the editor's tab, which an open Studio may have left.
--- @return boolean shown
function M.open_editor_window(manager, opts)
	if type(manager) ~= "table" or type(manager.show) ~= "function" then
		Logger.error(LOG, "No webview manager — the layout editor window cannot open.")
		return false
	end
	if type(opts) == "table" and opts.nav == true then M.editor.want_nav() end
	if type(opts) == "table" and type(opts.tab) == "string" then M.editor.want_tab(opts.tab) end
	return manager.show(EDITOR_SPEC.app_name) ~= false
end

return M
