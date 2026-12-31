--- tests/support/onboarding/wizard_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Port Fixture
--- DESCRIPTION:
--- Loads the real onboarding wizard over recording fakes of every port it
--- reaches: the window and its bridge, the files, the language store, the
--- answers contract, the remap owner and the deferred work. Every side effect
--- goes to one ordered log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

M.CONFIG = "/cfg/hammerspoon/config.toml"
M.TAP_HOLD = "/cfg/hammerspoon/tap_hold.toml"

local FAKED = {
	"onboarding.ui", "core.ui.adapters.webview_result", "core.i18n.engine.i18n", "core.text.engine.toml.writer",
	"core.text.engine.toml.codec", "core.ui.engine.notifications", "core.fs.engine.paths",
	"core.logger.engine.logger", "core.timing.engine.deferred_work", "menu.engine.manifest_reader",
	"core.fs.adapters.file_system", "onboarding.engine.answers", "onboarding.engine.import_request", "onboarding.engine.widgets_request",
	"onboarding.engine.publication", "onboarding.engine.locale_strings", "_generated.locale_table",
	"settings.engine.paths", "settings.ui.menu.paths", "layouts.engine.emulation.number_row_live",
	"hotstrings.engine.magic_key_display", "hotstrings.engine.catalogue.import_sources", "keyboard.engine",
	"keyboard.engine.layers.nav_layer", "keyboard.engine.runtime.defaults", "core.lifecycle.engine.shutdown.termination_coordinator",
	"core.ui.engine.dialog_util", "core.ui.ui.builder", "core.ui.engine.webview.reading_preferences", "menu.ui",
	"core.fs.adapters.storage", "settings.engine.migration.migrate", "tap_hold.engine.shared_file",
}

--- Installs the texts fakes.
--- @param ctx table Scenario context.
local function install_texts(ctx)
	local push = ctx.push
	local loaded = package.loaded
	local logger = {}
	for _, level in ipairs({ "debug", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			helpers.assert_eq(tag, "onboarding")
			push(level .. " " .. string.format(message, ...))
			if ctx.on_log then ctx.on_log(level) end
		end
	end
	loaded["core.logger.engine.logger"] = logger

	ctx.locale = "en"
	local i18n = {}
	function i18n.get(key) return ctx.locale .. ":" .. key end
	function i18n.get_locale() return ctx.locale end
	function i18n.set_locale_no_reload(code) push("switch locale " .. code); ctx.locale = code end
	function i18n.persist_locale(code)
		push("persist locale " .. code)
		if ctx.persist_locale then return ctx.persist_locale(code) end
		return true
	end
	function i18n.get_sorted_locales() return { "en", "fr" } end
	ctx.i18n = i18n
	loaded["core.i18n.engine.i18n"] = i18n
	loaded["_generated.locale_table"] = { { code = "en" }, { code = "fr" } }

	ctx.strings = {
		en = { ["onboarding.window_title"] = "Setup", hello = "Hello" },
		fr = { ["onboarding.window_title"] = "Accueil", hello = "Bonjour", empty = "", number = 4 },
	}
	loaded["onboarding.engine.locale_strings"] = { reader = function(read, owner)
		ctx.strings_reader = { read = read, owner = owner }
		return function(code)
			if ctx.on_strings then ctx.on_strings(code) end
			return ctx.strings[code]
		end
	end }

	loaded["core.ui.adapters.webview_result"] = { is_error = function(value) return value == "script failed" end }
	ctx.shared_root = "/shared/"
	loaded["core.fs.engine.paths"] = { shared = function(rel)
		if ctx.shared_root then return ctx.shared_root .. rel end
		return nil
	end }
end

--- Installs the files fakes.
--- @param ctx table Scenario context.
local function install_files(ctx)
	local push = ctx.push
	local loaded = package.loaded
	-- Files: path -> content, or a { content, status } pair.
	ctx.files = {}
	local files = {}
	function files.read(path)
		push("read " .. path)
		return ctx.files[path]
	end
	function files.read_with_status(path, report)
		ctx.reads[#ctx.reads + 1] = path
		if ctx.read_with_status then return ctx.read_with_status(path, report) end
		local content = ctx.files[path]
		if content == nil then return nil, "absent" end
		return content, "ok"
	end
	ctx.reads = {}
	ctx.filesystem = files
	loaded["core.fs.adapters.file_system"] = files

	ctx.writer = { batch_write = function() push("native write"); return true end }
	loaded["core.text.engine.toml.writer"] = ctx.writer
	ctx.decoded = {}
	loaded["core.text.engine.toml.codec"] = { decode = function(text)
		if ctx.decode then return ctx.decode(text) end
		return ctx.decoded[text] or {}
	end }
	loaded["core.ui.engine.notifications"] = { notify = function(title, body)
		push("notify " .. title .. " | " .. body)
	end }
	loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
		local work = { delay = delay, fn = fn, label = label }
		if ctx.defer then
			local answer = ctx.defer(work)
			if answer ~= nil then return answer end
		end
		ctx.deferred[#ctx.deferred + 1] = work
		return true
	end }
	ctx.deferred = {}
	ctx.manifest = { manifest = true }
	loaded["menu.engine.manifest_reader"] = ctx.manifest
end

--- Installs the contracts fakes.
--- @param ctx table Scenario context.
local function install_contracts(ctx)
	local push = ctx.push
	local loaded = package.loaded
	ctx.index = { index = true }
	ctx.rows = { { section = "general", key = "a", value = true } }
	ctx.tap_hold_keys = {}
	ctx.current = { ["a.path"] = 1 }
	ctx.tap_hold = { ["tap.path"] = 2 }
	local answers = {}
	function answers.catalogue_loader(read, driver)
		ctx.catalogue_reader = { read = read, driver = driver }
		return function()
			if ctx.catalogue_error then error(ctx.catalogue_error, 0) end
			return ctx.index
		end
	end
	function answers.current_values(index, decoded, mark)
		ctx.projected = { index = index, decoded = decoded, mark = mark }
		if ctx.project then return ctx.project(decoded) end
		local out = {}
		for key, value in pairs(ctx.current) do out[key] = value end
		return out
	end
	function answers.tap_hold_values(index, report)
		ctx.reported = { index = index, report = report }
		return ctx.tap_hold
	end
	function answers.rows(index, operations, manifest)
		helpers.assert_true(rawequal(index, ctx.index) and rawequal(manifest, ctx.manifest))
		if ctx.refusal then return nil, ctx.refusal end
		return ctx.rows
	end
	function answers.tap_hold_keys(index, operations, manifest)
		helpers.assert_true(rawequal(index, ctx.index) and rawequal(manifest, ctx.manifest))
		return ctx.tap_hold_keys
	end
	function answers.commit(options)
		ctx.committed = options
		push("commit " .. tostring(options.path))
		if ctx.commit then return ctx.commit(options) end
		return true
	end
	loaded["onboarding.engine.answers"] = answers

	loaded["onboarding.engine.import_request"] = {
		wanted = function(given)
			if given.import == "bad" then return nil, "the import answer is invalid" end
			return given.import == true
		end,
		record = function(storage, wanted)
			push("record import " .. tostring(wanted) .. " " .. tostring(storage.name))
		end,
	}
	loaded["onboarding.engine.widgets_request"] = {
		wanted = function(given)
			if given.widgets == "bad" then return nil, "the widgets answer is invalid" end
			return given.widgets == true
		end,
		record = function(storage, wanted)
			push("record widgets " .. tostring(wanted) .. " " .. tostring(storage.name))
		end,
	}
	loaded["core.fs.adapters.storage"] = { name = "storage" }

	ctx.ready = true
	loaded["onboarding.engine.publication"] = { new = function(options)
		ctx.publications = (ctx.publications or 0) + 1
		ctx.publication_options = options
		local owner = { write = function() end }
		function owner.begin()
			push("begin")
			if ctx.claim_refused then return nil end
			return "claim"
		end
		function owner.finish(claim) push("finish " .. claim) end
		function owner.ready() return ctx.ready end
		ctx.publication = owner
		return owner
	end }
end

--- Installs the folders fakes.
--- @param ctx table Scenario context.
local function install_folders(ctx)
	local push = ctx.push
	local loaded = package.loaded
	-- The resolved configuration folder, moved by the folder persistence.
	ctx.config_dir = "/cfg/"
	local paths = {}
	function paths.get(key)
		helpers.assert_eq(key, "TapHoldConfigPath")
		if ctx.paths_error then error(ctx.paths_error, 0) end
		return M.TAP_HOLD
	end
	function paths.get_config_dir() return ctx.config_dir end
	function paths.metrics_dir(dir)
		if ctx.metrics_error then error(ctx.metrics_error, 0) end
		return "<metrics of " .. dir .. ">"
	end
	ctx.paths = paths
	loaded["settings.engine.paths"] = paths

	ctx.menu_dir, ctx.default_dir = "/cfg/", "/default/"
	local menu_paths = {}
	function menu_paths.get_config_dir() return ctx.menu_dir end
	function menu_paths.get_default_config_dir() return ctx.default_dir end
	function menu_paths.persist_config_dir_for_wizard(dir)
		push("persist dir " .. tostring(dir))
		if ctx.persist_dir then return ctx.persist_dir(dir) end
		ctx.config_dir = dir
		return true
	end
	function menu_paths.get(key)
		helpers.assert_eq(key, "ConfigTomlPath")
		if ctx.config_toml then return ctx.config_toml() end
		return ctx.config_dir .. "hammerspoon/config.toml"
	end
	function menu_paths.pick_config_dir(seed, prompt)
		push("pick [" .. seed .. "] " .. prompt)
		if ctx.pick then return ctx.pick() end
		return "/picked/"
	end
	ctx.menu_paths = menu_paths
	loaded["settings.ui.menu.paths"] = menu_paths

	ctx.number_row = { available = function() return true end, apply = function(spec, done)
		push("apply " .. spec.order .. " edges=" .. tostring(spec.edges))
		ctx.apply_done = done
		if ctx.apply then ctx.apply(spec, done) end
	end }
	loaded["layouts.engine.emulation.number_row_live"] = ctx.number_row
	loaded["hotstrings.engine.magic_key_display"] = { layout_default = function() return "★" end }
	loaded["hotstrings.engine.catalogue.import_sources"] = {
		detected = function()
			if ctx.on_detected then ctx.on_detected() end
			return { { id = "espanso" } }
		end,
	}
end

--- Installs the owners fakes.
--- @param ctx table Scenario context.
local function install_owners(ctx)
	local push = ctx.push
	local loaded = package.loaded
	ctx.running = false
	local remap = {}
	function remap.recommended_key_report(path)
		push("report " .. path)
		if ctx.report then return ctx.report(path) end
		return { keys = {} }
	end
	function remap.is_running() return ctx.running end
	function remap.import_recommended_keys(request, on_done)
		push("import " .. table.concat(request.keys, ","))
		ctx.import_request, ctx.import_done = request, on_done
	end
	function remap.save_recommended_keys(request)
		push("save " .. table.concat(request.keys, ",") .. " " .. request.path)
		ctx.save_request = request
		if ctx.save then return ctx.save() end
		return true
	end
	ctx.remap = remap
	loaded["keyboard.engine"] = remap

	ctx.enters_layer = false
	loaded["keyboard.engine.runtime.defaults"] = { tap_hold = { "defaults" } }
	loaded["keyboard.engine.layers.nav_layer"] = {
		recommendation_enters_layer = function(keys, presets)
			helpers.assert_eq(presets, { "defaults" })
			if ctx.layer_error then error(ctx.layer_error, 0) end
			return ctx.enters_layer
		end,
		import_owned = function(options)
			push("layer import " .. options.config_dir)
			if ctx.layer_fails then return nil end
			return "layer-receipt"
		end,
		undo_owned = function(layer) push("layer undo " .. tostring(layer)) end,
	}

	ctx.coordinated = true
	loaded["core.lifecycle.engine.shutdown.termination_coordinator"] = {
		is_initialized = function() return ctx.coordinated end,
		request_reload_owned = function(reason, on_aborted)
			push("request reload " .. reason)
			ctx.aborted = on_aborted
			if ctx.request then return ctx.request(on_aborted) end
			return true
		end,
	}
	loaded["core.ui.engine.dialog_util"] = { block_alert = function(title, body, button, ...)
		helpers.assert_eq(select("#", ...), 0)
		push("alert " .. title .. " | " .. body .. " | " .. button)
		if ctx.on_alert then ctx.on_alert() end
	end }
end

--- Installs the window fakes.
--- @param ctx table Scenario context.
local function install_window(ctx)
	local push = ctx.push
	local loaded = package.loaded
	local builder = {}
	function builder.get_app_geometry(app)
		helpers.assert_eq(app, "onboarding")
		return ctx.geometry
	end
	ctx.geometry = { width = 900, height = 700 }
	function builder.get_centered_frame(w, h) return { x = 1, y = 2, w = w, h = h } end
	function builder.set_window_title(view, title) push("title " .. title); return "titled" end
	function builder.force_focus(view, flag, options)
		push("focus " .. tostring(flag))
		ctx.focus_current = options.is_current
	end
	function builder.show_webview(spec)
		push("window")
		local view = { spec = spec, scripts = {} }
		function view:delete()
			push("delete")
			if ctx.on_delete then ctx.on_delete(self) end
		end
		function view:evaluateJavaScript(code, done)
			local name, arguments = code:match("^window%.([%w_]+)%((.*)%)$")
			helpers.assert_true(name ~= nil, "not a wizard call: " .. code)
			local entry = { name = name, payload = Json.decode(arguments), done = done, code = code }
			self.scripts[#self.scripts + 1] = entry
			push("js " .. name)
			if ctx.submit then return ctx.submit(self, entry) end
			return self
		end
		ctx.views[#ctx.views + 1] = view
		ctx.view = view
		if ctx.build then return ctx.build(view) end
		return view
	end
	ctx.views = {}
	ctx.builder = builder
	loaded["core.ui.ui.builder"] = builder
end

--- Installs the system fakes.
--- @param ctx table Scenario context.
local function install_system(ctx)
	local push = ctx.push
	local loaded = package.loaded
	loaded["core.ui.engine.webview.reading_preferences"] = { for_name = function(name)
		if name == "font" then return { module = "font-module" } end
		return nil
	end }
	loaded["menu.ui"] = { set_reading_preference = function(module, value)
		push("reading " .. module .. " " .. tostring(value))
	end }
	loaded["settings.engine.migration.migrate"] = { REGISTRY_PATH = "migration/registry.json", boot = function(options)
		ctx.migration = options
		return ctx.migration_result or { read_only = false }
	end }
	loaded["tap_hold.engine.shared_file"] = { FILE_NAME = "tap_hold.toml" }

	ctx.hs = {
		fs = { attributes = function(path) return ctx.files[path] and {} or nil end },
		screen = { mainScreen = function()
			return { frame = function() return ctx.screen end }
		end },
		webview = {
			windowMasks = { titled = 16, closable = 32, resizable = 64 },
			usercontent = { new = function(name)
				push("bridge " .. name)
				if ctx.new_bridge then return ctx.new_bridge() end
				local bridge = { released = 0 }
				function bridge:setCallback(callback)
					if callback == nil then
						push("release bridge")
						if ctx.release_error then error(ctx.release_error, 0) end
						self.released = self.released + 1
						self.callback = nil
					else
						if ctx.bind_error then error(ctx.bind_error, 0) end
						self.callback = callback
					end
				end
				ctx.bridge = bridge
				return bridge
			end },
		},
		reload = function() push("native reload") end,
	}
	ctx.screen = { x = 0, y = 0, w = 1600, h = 1000 }
end

--- Installs the fakes into ctx and package.loaded.
--- @param ctx table Scenario context.
local function install(ctx)
	function ctx.push(line) ctx.log[#ctx.log + 1] = line end
	install_texts(ctx)
	install_files(ctx)
	install_contracts(ctx)
	install_folders(ctx)
	install_owners(ctx)
	install_window(ctx)
	install_system(ctx)
end




--- Runs a scenario over a freshly loaded wizard.
--- @param scenario function scenario(wizard, ctx)
function M.with_wizard(scenario)
	local previous_hs = rawget(_G, "hs")
	local ok, err = pcall(helpers.with_fresh_modules, FAKED, function()
		local ctx = { log = {} }
		install(ctx)
		_G.hs = ctx.hs
		local wizard = require("onboarding.ui")

		--- Returns the log and empties it.
		function ctx.drain()
			local log = ctx.log
			ctx.log = {}
			return log
		end
		--- The log lines holding a fragment.
		function ctx.lines(fragment)
			local out = {}
			for _, line in ipairs(ctx.log) do
				if line:find(fragment, 1, true) then out[#out + 1] = line end
			end
			return out
		end
		--- Posts one page message through the registered bridge.
		function ctx.post(body) return ctx.bridge.callback({ body = body }) end
		--- Opens the wizard on a configuration path and empties the log.
		function ctx.open(path)
			helpers.assert_eq(wizard.run(path or M.CONFIG), true)
			ctx.drain()
		end
		--- Runs the oldest deferred work of a label.
		function ctx.run_deferred(label)
			for index, work in ipairs(ctx.deferred) do
				if work.label == label then
					table.remove(ctx.deferred, index)
					work.fn()
					return work
				end
			end
			error("no deferred work " .. label, 2)
		end
		scenario(wizard, ctx)
	end)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

return M
