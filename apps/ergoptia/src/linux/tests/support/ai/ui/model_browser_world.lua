--- tests/support/ai/ui/model_browser_world.lua

--- ==============================================================================
--- MODULE: Model Browser World Test Fixture
--- DESCRIPTION:
--- The fake ports and private module instance shared by the outcome tests of the
--- same Linux AI UI module.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Shell = require("core.process.adapters.shell_runner")
local SWAPPED = { "core.ui.ui.webview_manager", "core.fs.engine.regular_file_reader",
	"core.process.adapters.shell_runner", "core.logger.engine.shim", "ai.ui.menu.backend_rows",
	"ai.ui.menu.config_guard", "ai.ui.model_browser.bridge" }
local CATALOGUE = Json.encode({ { label = "Prov", families = { { label = "Fam", models = {
	{ name = "Alpha", urls = { ollama = "https://ollama.com/library/alpha:1b", hf = "https://hf.example/alpha" } },
	{ name = "Beta", urls = { ollama = "https://ollama.com/library/beta:2b" } },
} }, { label = "Broken" } } }, { label = "Empty" } })
local INJECT = "if(window.injectModels)window.injectModels("

local function fake_manager(w)
	w.manager = {
		capture_document_owner = function() return w.document end,
		document_owner_current = function()
			if w.on_owner_current then w.on_owner_current() end
			if w.owner_raises then error("gone") end
			return w.owner_current
		end,
		document_owner_retained = function() return w.retained end,
		eval_owned_js = function(app, document, script)
			w.evals[#w.evals + 1] = { app = app, document = document, script = script }
			if w.on_eval then w.on_eval() end
			if w.eval_raises then error("eval") end
			return w.eval_ok
		end,
		get_daemon_state = function() return w.daemon_state or w.state end,
		current_epoch = function(app) w.epoch_app = app; return w.live_epoch or w.epoch end,
	}
end

local function fake_engine(w)
	w.llm = {
		get_cached_models = function() return w.models end,
		get_cached_models_status = function()
			if w.status_raises then error("status") end
			if w.on_status then w.on_status() end
			return w.models, w.known, w.identity
		end,
		get_current_model = function() return w.current end,
		refresh_models = function() w.refreshes = w.refreshes + 1 end,
		set_model = function(name)
			w.selected[#w.selected + 1] = name
			return w.select_answer == nil or w.select_answer
		end,
		download_model = function(tag, label, done)
			w.downloads[#w.downloads + 1] = { tag, label, done = done }
			return w.download_answer == nil or w.download_answer
		end,
		get_backend = function() return w.backend end,
		set_backend = function(kind, admit)
			w.backends[#w.backends + 1] = { kind, admit and admit() }
			if w.backend_refused then return false end
			w.backend = kind
			return true
		end,
	}
end

--- Builds the fake world and runs a body against a private bridge instance.
local function with_world(body)
	local previous = {}
	for _, name in ipairs(SWAPPED) do previous[name] = package.loaded[name] end
	local w = { evals = {}, refreshes = 0, selected = {}, downloads = {}, commands = {}, logs = {}, closes = 0,
		changes = 0, deleted = {}, backends = {}, api_calls = {}, models = { "alpha:1b", "mine:latest" },
		known = true, identity = {}, current = "alpha:1b", backend = "ollama", epoch = 7, document = {},
		owner_current = true, retained = true, eval_ok = true, open_ok = true, has_xdg = true,
		catalogue = CATALOGUE, api = { rows = {}, providers = {}, tools = {} } }
	fake_manager(w)
	fake_engine(w)
	w.state = { llm = w.llm, on_config_changed = function() w.changes = w.changes + 1 end }
	package.loaded["core.ui.ui.webview_manager"] = w.manager
	local real_reader = require("core.fs.engine.regular_file_reader")
	package.loaded["core.fs.engine.regular_file_reader"] = setmetatable({ read_source = function(path)
		if not path:find("models.json", 1, true) then return real_reader.read_source(path) end
		w.catalogue_path = path
		return w.catalogue
	end }, { __index = real_reader })
	package.loaded["core.process.adapters.shell_runner"] = {
		quote = Shell.quote,
		has_command = function(name) w.asked_command = name; return w.has_xdg end,
		run = function(command) w.commands[#w.commands + 1] = command; return w.open_ok end,
	}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error", "debug" }) do
		logger[level] = function(_, template, ...)
			w.logs[#w.logs + 1] = level .. ": " .. string.format(template, ...)
		end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["ai.ui.menu.backend_rows"] = { api_page = function(...)
		w.api_calls[#w.api_calls + 1] = { ... }
		return w.api
	end }
	package.loaded["ai.ui.menu.config_guard"] = { reason = function() return w.blocked end }
	package.loaded["ai.ui.model_browser.bridge"] = nil
	w.bridge = require("ai.ui.model_browser.bridge")
	w.context = { app_name = "model_browser", epoch = w.epoch, document_owner = w.document,
		close_owned_window = function() w.closes = w.closes + 1; return w.close_refused ~= true end }
	function w.bind(extra)
		w.ollama_ok, w.ollama_reason, w.phase = w.ollama_ok == nil or w.ollama_ok, w.ollama_reason, w.phase or "idle"
		local options = {
			llm = w.llm, dialogs = {}, on_changed = function() end, context = {},
			delete_model = function(name, still)
				w.deleted[#w.deleted + 1] = { name, still() }
				return w.delete_answer == nil or w.delete_answer
			end,
			ollama_state = function(engine) w.state_engine = engine; return w.ollama_ok, w.ollama_reason end,
			ollama_install_phase = function(engine) w.phase_engine = engine; return w.phase end,
			install_ollama = function(engine, done)
				w.installs = (w.installs or 0) + 1
				w.install_done = done
				return w.install_answer == nil or w.install_answer
			end,
		}
		for key, value in pairs(extra or {}) do options[key] = value end
		w.options = options
		w.bridge.bind(options)
	end
	--- The page's first message, as the window manager delivers it.
	function w.ready()
		w.bridge.on_window_acquiring(w.epoch)
		w.result = w.bridge.on_message("ready", w.state, w.context)
		w.data = w.result and w.result.data
		return w.result
	end
	function w.send(payload) return w.bridge.on_message(payload, w.state, w.context) end
	function w.last_payload()
		local script = w.evals[#w.evals].script
		assert(script:sub(1, #INJECT) == INJECT and script:sub(-1) == ")", script)
		return Json.decode(script:sub(#INJECT + 1, -2))
	end
	function w.logged(text)
		for _, line in ipairs(w.logs) do if line:find(text, 1, true) then return line end end
	end
	local ok, err = xpcall(function() body(w) end, debug.traceback)
	for _, name in ipairs(SWAPPED) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

local function find(list, key, value)
	for _, item in ipairs(list) do if item[key] == value then return item end end
end

local function model(data, name) return find(data.models, "name", name) end

local function backend(data, id) return find(data.backends, "id", id) end

return { Json = Json, with_world = with_world, model = model, backend = backend }
