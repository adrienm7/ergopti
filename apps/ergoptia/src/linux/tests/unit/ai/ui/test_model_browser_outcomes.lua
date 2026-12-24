--- tests/unit/ai/ui/test_model_browser_outcomes.lua

--- ==============================================================================
--- MODULE: Model Selector Bridge Outcomes
--- DESCRIPTION:
--- Drives ai/ui/model_browser/bridge.lua with a fake window owner, engine,
--- catalogue and shell, and checks the payload the page receives, what each page
--- message does and when a message is refused.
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

--- Builds the fake world and runs a body against a private bridge instance.
local function with_world(body)
	local previous = {}
	for _, name in ipairs(SWAPPED) do previous[name] = package.loaded[name] end
	local w = { evals = {}, refreshes = 0, selected = {}, downloads = {}, commands = {}, logs = {}, closes = 0,
		changes = 0, deleted = {}, backends = {}, api_calls = {}, models = { "alpha:1b", "mine:latest" },
		known = true, identity = {}, current = "alpha:1b", backend = "ollama", epoch = 7, document = {},
		owner_current = true, retained = true, eval_ok = true, open_ok = true, has_xdg = true,
		catalogue = CATALOGUE, api = { rows = {}, providers = {}, tools = {} } }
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

helpers.describe("model selector bridge: the payload", function()
	helpers.it("answers the model_browser_bridge messages", function()
		with_world(function(w) helpers.assert_eq(w.bridge.bridge_name, "model_browser_bridge") end)
	end)

	helpers.it("sends the catalogue, what is installed and the other installed models", function()
		with_world(function(w)
			local result = w.ready()
			helpers.assert_eq(result.pushed, true)
			helpers.assert_eq(w.refreshes, 1)
			helpers.assert_eq(w.evals[1].app, "model_browser")
			helpers.assert_true(w.evals[1].document == w.document)
			helpers.assert_eq(w.epoch_app, "model_browser")
			helpers.assert_true(w.catalogue_path:find("ai/data/models.json", 1, true) ~= nil)
			local data = w.last_payload()
			helpers.assert_eq(#data.models, 3)
			helpers.assert_eq(model(data, "Alpha").installed, true)
			helpers.assert_eq(model(data, "Alpha").backend, "ollama")
			helpers.assert_eq(model(data, "Beta").installed, false)
			local custom = model(data, "mine:latest")
			helpers.assert_eq({ custom.custom, custom.installed, custom.runtime_name, custom.backend },
				{ true, true, "mine:latest", "ollama" })
			helpers.assert_eq(data.active, "Alpha")
			helpers.assert_eq(data.backend, "ollama")
			helpers.assert_eq(data.capabilities, { disable = true })
		end)
	end)

	helpers.it("states each backend's availability and reason", function()
		with_world(function(w)
			w.ready()
			local ids = {}
			for index, entry in ipairs(w.data.backends) do ids[index] = entry.id end
			helpers.assert_eq(ids, { "ollama", "mlx", "mtplx", "api" })
			local ollama, mlx, mtplx, api = backend(w.data, "ollama"), backend(w.data, "mlx"),
				backend(w.data, "mtplx"), backend(w.data, "api")
			helpers.assert_eq({ ollama.available, ollama.add_model, ollama.kind, ollama.emoji, ollama.brand },
				{ true, true, "local", "🦙", "Ollama" })
			helpers.assert_nil(ollama.reason_key)
			helpers.assert_nil(ollama.install, "no menu bound the page yet")
			helpers.assert_eq({ mlx.available, mlx.reason_key }, { false, "model_browser.reason_mlx_unsupported_os" })
			helpers.assert_eq(mlx.install, { state = "unsupported", reason_key = "model_browser.reason_mlx_unsupported_os" })
			helpers.assert_eq({ mtplx.available, mtplx.reason_key },
				{ false, "model_browser.reason_mtplx_unsupported_os" })
			helpers.assert_eq(mtplx.install,
				{ state = "unsupported", reason_key = "model_browser.reason_mtplx_unsupported_os" })
			helpers.assert_eq(api.available, true)
			helpers.assert_eq(#api.actions, 0)
			helpers.assert_eq(#api.providers, 0)
		end)
	end)

	helpers.it("greys Ollama and the API with the cause of a refused config.toml", function()
		with_world(function(w)
			w.blocked = "menu.read_only.newer_schema"
			w.bind()
			w.ready()
			for _, id in ipairs({ "ollama", "api" }) do
				local entry = backend(w.data, id)
				helpers.assert_eq({ entry.available, entry.reason_key }, { false, "menu.read_only.newer_schema" }, id)
			end
			helpers.assert_nil(backend(w.data, "ollama").add_model)
			helpers.assert_eq(backend(w.data, "ollama").install,
				{ state = "unsupported", reason_key = "menu.read_only.newer_schema" })
			helpers.assert_nil(w.state_engine, "the runtime is not probed over a refused file")
		end)
	end)

	helpers.it("greys an Ollama that cannot run with its reason", function()
		with_world(function(w)
			w.bind()
			w.ollama_ok, w.ollama_reason = false, "model_browser.reason_repair"
			w.ready()
			local ollama = backend(w.data, "ollama")
			helpers.assert_eq({ ollama.available, ollama.reason_key }, { false, "model_browser.reason_repair" })
			helpers.assert_nil(ollama.add_model)
			helpers.assert_true(w.state_engine == w.llm)
			helpers.assert_eq(ollama.install, { state = "available" })
		end)
	end)

	helpers.it("shows where the Ollama install stands", function()
		local cases = {
			{ phase = "running", ok = true, want = { state = "running" } },
			{ phase = "idle", ok = true, want = { state = "installed" } },
			{ phase = "ai_on", ok = true, want = { state = "installed" } },
			{ phase = "ai_on", ok = false, want = { state = "unsupported", reason_key = "model_browser.reason_install_ai_on" } },
			{ phase = "idle", ok = false, want = { state = "available" } },
		}
		for _, case in ipairs(cases) do
			with_world(function(w)
				w.bind()
				w.phase, w.ollama_ok = case.phase, case.ok
				w.ready()
				helpers.assert_eq(backend(w.data, "ollama").install, case.want, case.phase .. tostring(case.ok))
				helpers.assert_true(w.phase_engine == w.llm)
			end)
		end
	end)

	for name, arrange in pairs({
		["the source is unknown"] = function(w) w.known = false end,
		["the source is only truthy"] = function(w) w.known = "yes" end,
		["the source has no identity"] = function(w) w.identity = "x" end,
		["the source raises"] = function(w) w.status_raises = true end,
	}) do
		helpers.it("marks every Ollama row unknown when " .. name, function()
			with_world(function(w)
				arrange(w)
				w.ready()
				helpers.assert_eq(w.result.pushed, true)
				helpers.assert_eq(#w.data.models, 2, "unknown installed models add no custom row")
				for _, row in ipairs(w.data.models) do
					helpers.assert_eq({ row.available, row.inventory_unknown, row.installed, row.hint_key },
						{ false, true, false, "model_browser.inventory_unavailable" })
				end
			end)
		end)
	end

	helpers.it("lists the installed models alone when the catalogue is unreadable", function()
		for _, broken in ipairs({ "missing", "garbage", "scalar" }) do
			with_world(function(w)
				w.catalogue = broken == "garbage" and "{" or (broken == "scalar" and "3" or nil)
				w.ready()
				helpers.assert_eq(#w.data.models, 2, broken)
				helpers.assert_eq(model(w.data, "alpha:1b").custom, true)
				helpers.assert_eq(w.logged("could not be decoded") ~= nil, broken ~= "missing", broken)
			end)
		end
	end)

	helpers.it("reads the catalogue once until reset", function()
		with_world(function(w)
			w.ready()
			w.catalogue = nil
			helpers.assert_eq(#w.ready().data.models, 3)
			w.bridge._reset()
			helpers.assert_eq(#w.ready().data.models, 2)
		end)
	end)

	helpers.it("adds the API entries, providers and tools without their closures", function()
		with_world(function(w)
			local function noop() end
			w.api = {
				rows = { { name = "cloud/a", current = false, run = noop,
					actions = { { id = "test", text = "Test", run = noop } } }, { name = "cloud/b", current = true } },
				providers = { { id = "cloud", label = "Cloud", run = noop } },
				tools = { { id = "rescan", text = "Rescan", run = noop } },
			}
			w.bind()
			w.backend = "api"
			w.ready()
			helpers.assert_eq(w.data.backend, "api")
			helpers.assert_eq(w.data.active, "cloud/b")
			local row = model(w.data, "cloud/a")
			helpers.assert_eq(row.backend, "api")
			helpers.assert_eq(row.actions, { { id = "test", text = "Test" } })
			helpers.assert_nil(row.run)
			local api = backend(w.data, "api")
			helpers.assert_eq(api.actions, { { id = "rescan", text = "Rescan" } })
			helpers.assert_eq(api.providers, { { id = "cloud", label = "Cloud" } })
			local call = w.api_calls[1]
			helpers.assert_true(call[1] == w.llm)
			helpers.assert_true(call[2] == w.options.dialogs)
			helpers.assert_true(call[3] == w.options.on_changed)
			helpers.assert_true(call[4] == w.options.context)
			helpers.assert_eq(call[5], {})
			helpers.assert_eq(call[6](), true)
			w.bridge.on_window_closed(w.epoch)
			helpers.assert_eq(call[6](), false)
		end)
	end)

	helpers.it("has no active API model when no entry is current", function()
		with_world(function(w)
			w.bind()
			w.backend = "api"
			w.ready()
			helpers.assert_eq(w.data.active, "")
		end)
	end)

	helpers.it("treats an engine without backends as Ollama", function()
		with_world(function(w)
			w.llm.get_backend = nil
			w.current = nil
			w.ready()
			helpers.assert_eq(w.data.backend, "ollama")
			helpers.assert_eq(w.data.active, "")
		end)
	end)
end)

helpers.describe("model selector bridge: who owns the page", function()
	local REFUSED = {
		["the state is no table"] = function(w) w.state = nil end,
		["the state has no engine"] = function(w) w.state = {} end,
		["there is no context"] = function(w) w.context = nil end,
		["another app speaks"] = function(w) w.context.app_name = "prompt_editor" end,
		["the window epoch differs"] = function(w) w.context.epoch = 6 end,
		["there is no document"] = function(w) w.context.document_owner = nil end,
		["the document is another one"] = function(w) w.context.document_owner = {} end,
		["there is no manager"] = function() package.loaded["core.ui.ui.webview_manager"] = nil end,
		["the document is not current"] = function(w) w.owner_current = false end,
		["the document check raises"] = function(w) w.owner_raises = true end,
		["the document is not retained"] = function(w) w.retained = "yes" end,
		["the daemon moved to another state"] = function(w) w.daemon_state = {} end,
		["the window moved to another epoch"] = function(w) w.live_epoch = 8 end,
	}
	for _, port in ipairs({ "capture_document_owner", "document_owner_current", "document_owner_retained",
		"eval_owned_js", "get_daemon_state", "current_epoch" }) do
		REFUSED["the manager lacks " .. port] = function(w) w.manager[port] = nil end
	end
	for _, port in ipairs({ "get_cached_models", "get_cached_models_status", "get_current_model", "refresh_models" }) do
		REFUSED["the engine lacks " .. port] = function(w) w.llm[port] = nil end
	end
	for name, arrange in pairs(REFUSED) do
		helpers.it("ignores a ready page when " .. name, function()
			with_world(function(w)
				arrange(w)
				helpers.assert_nil(w.ready())
				helpers.assert_eq(#w.evals, 0)
				helpers.assert_eq(w.refreshes, 0)
			end)
		end)
	end

	helpers.it("refreshes the same page on demand and ignores a foreign one", function()
		with_world(function(w)
			helpers.assert_nil(w.send("refresh"))
			w.ready()
			local again = w.send("refresh")
			helpers.assert_eq(again.pushed, true)
			helpers.assert_eq(w.refreshes, 2)
			helpers.assert_nil(w.bridge.on_message("refresh", { llm = w.llm }, w.context))
			helpers.assert_nil(w.bridge.on_message("refresh", w.state, { document_owner = {} }))
			helpers.assert_nil(w.send("other"))
			helpers.assert_nil(w.send(3))
			w.context.document_owner = {}
			helpers.assert_nil(w.send({ action = "close" }))
			helpers.assert_eq(w.closes, 0)
			helpers.assert_eq(w.refreshes, 2)
		end)
	end)

	for _, failure in ipairs({ "refused", "raised" }) do
		helpers.it("reports a payload the page " .. failure, function()
			with_world(function(w)
				w.bind({ listing = { targets = function() w.listed = true; return {} end, list = function() end } })
				if failure == "refused" then w.eval_ok = false else w.eval_raises = true end
				helpers.assert_eq(w.ready().pushed, false)
				helpers.assert_true(w.logged("could not reach the page") ~= nil)
				helpers.assert_nil(w.listed, "no listing for a page that received nothing")
			end)
		end)
	end

	helpers.it("stops being owned once a port is swapped", function()
		for _, owner in ipairs({ "manager", "llm", "state" }) do
			with_world(function(w)
				w.ready()
				if owner == "manager" then w.manager.eval_owned_js = function() return true end
				elseif owner == "llm" then w.llm.set_model = function() return true end
				else w.state.llm = {} end
				helpers.assert_nil(w.send({ action = "close" }), owner)
			end)
		end
	end)

	helpers.it("retires the page for a successor window only", function()
		with_world(function(w)
			w.ready()
			w.bridge.on_window_closed(w.epoch + 1)
			helpers.assert_eq(w.bridge.reproject_current(), true)
			helpers.assert_eq(w.bridge.on_window_acquiring(w.epoch + 1), true)
			helpers.assert_eq(w.bridge.reproject_current(), false)
		end)
	end)

	helpers.it("reprojects only into its own current document", function()
		with_world(function(w)
			helpers.assert_eq(w.bridge.reproject_current(), false)
			w.ready()
			local sent = #w.evals
			helpers.assert_eq(w.bridge.reproject_current(), true)
			helpers.assert_eq(#w.evals, sent + 1)
			w.manager_document = w.document
			w.document = {}
			helpers.assert_eq(w.bridge.reproject_current(), false)
			helpers.assert_eq(#w.evals, sent + 1)
		end)
	end)

	helpers.it("sends the unknown inventory when the source changes while the page takes it", function()
		with_world(function(w)
			w.on_eval = function() w.on_eval = nil; w.identity = {} end
			local result = w.ready()
			helpers.assert_eq(result.pushed, true)
			helpers.assert_eq(#w.evals, 2)
			helpers.assert_eq(model(w.last_payload(), "Alpha").inventory_unknown, true)
		end)
	end)

	for name, change in pairs({
		["a model is added"] = function(w) w.models = { "alpha:1b", "mine:latest", "more" } end,
		["a model is renamed"] = function(w) w.models = { "alpha:1b", "other" } end,
		["the source turns unknown"] = function(w) w.known = false end,
		["the source starts raising"] = function(w) w.status_raises = true end,
		["the models vanish"] = function(w) w.models = nil end,
	}) do
		helpers.it("does not publish a known inventory once " .. name .. " during projection", function()
			with_world(function(w)
				local current = w.llm.get_current_model()
				w.llm.get_current_model = function() change(w); return current end
				w.ready()
				helpers.assert_eq(#w.evals, 1)
				helpers.assert_eq(model(w.last_payload(), "Alpha").inventory_unknown, true)
			end)
		end)
	end
end)

helpers.describe("model selector bridge: provider model listings", function()
	local function with_listing(body)
		with_world(function(w)
			w.asked = {}
			w.targets = { { id = "a" }, { id = "b" }, { id = "c" } }
			w.port = { targets = function() w.target_reads = (w.target_reads or 0) + 1; return w.targets end,
				list = function(entry, done)
					w.asked[#w.asked + 1] = { entry = entry, done = done }
					if w.list_raises == entry.id then error("socket") end
					return w.list_answer == nil or w.list_answer ~= entry.id
				end }
			w.bind({ listing = w.port })
			body(w)
		end)
	end

	local function listings(w) return w.api_calls[#w.api_calls][5] end

	helpers.it("asks one entry at a time and sends each answer to the page", function()
		with_listing(function(w)
			w.ready()
			helpers.assert_eq(#w.asked, 1)
			helpers.assert_eq(w.asked[1].entry.id, "a")
			helpers.assert_eq(listings(w), { a = { state = "pending" }, b = { state = "pending" },
				c = { state = "pending" } })
			helpers.assert_true(w.logged("models of 3 API entry(ies)") ~= nil)
			local sent = #w.evals
			local done = w.asked[1].done
			done({ state = "listed", ids = { "m" } })
			helpers.assert_eq(#w.evals, sent + 1)
			helpers.assert_eq(listings(w).a, { state = "listed", ids = { "m" } })
			helpers.assert_eq(w.asked[2].entry.id, "b")
			done({ state = "listed", ids = {} })
			helpers.assert_eq(#w.asked, 2, "a repeated answer is ignored")
			helpers.assert_eq(#w.evals, sent + 1)
			w.asked[2].done("garbage")
			helpers.assert_eq(listings(w).b, { state = "failed", reason = "unavailable" })
			w.asked[3].done(nil)
			helpers.assert_eq(#w.asked, 3)
			w.send("refresh")
			helpers.assert_eq(w.target_reads, 1, "a page lists once")
		end)
	end)

	for _, failure in ipairs({ "refused", "raised" }) do
		helpers.it("marks a listing that was " .. failure .. " and goes on to the next", function()
			with_listing(function(w)
				if failure == "refused" then w.list_answer = "a" else w.list_raises = "a" end
				w.ready()
				helpers.assert_eq(#w.asked, 2)
				helpers.assert_eq(listings(w).a, { state = "failed", reason = "unavailable" })
				helpers.assert_true(w.logged("could not be dispatched") ~= nil)
				w.asked[1].done({ state = "listed", ids = { "late" } })
				helpers.assert_eq(listings(w).a.state, "failed")
			end)
		end)
	end

	helpers.it("lists at most the shared entry limit", function()
		with_listing(function(w)
			local max = require("ai.engine.api.model_listing").MAX_ENTRIES
			w.targets = {}
			for index = 1, max + 3 do w.targets[index] = { id = "e" .. index } end
			w.ready()
			local queued = 0
			for _ in pairs(listings(w)) do queued = queued + 1 end
			helpers.assert_eq(queued, max)
		end)
	end)

	helpers.it("drops the answer of a retired page", function()
		with_listing(function(w)
			w.ready()
			local sent = #w.evals
			w.bridge.on_window_closed(w.epoch)
			w.asked[1].done({ state = "listed", ids = { "m" } })
			helpers.assert_eq(#w.evals, sent)
			helpers.assert_eq(#w.asked, 1)
		end)
	end)

	helpers.it("lists nothing through an incomplete port", function()
		for _, missing in ipairs({ "targets", "list" }) do
			with_listing(function(w)
				w.port[missing] = nil
				helpers.assert_eq(w.ready().pushed, true)
				helpers.assert_eq(#w.asked, 0)
				helpers.assert_nil(w.target_reads)
			end)
		end
	end)
end)

helpers.describe("model selector bridge: page actions", function()
	--- A bound page whose first payload was delivered.
	local function with_page(body, arrange)
		with_world(function(w)
			local ran = {}
			w.ran = ran
			local function runner(name)
				return function()
					ran[#ran + 1] = name
					if w.run_raises then error("private") end
					return w.run_answer
				end
			end
			w.api = {
				rows = { { name = "cloud/a", run = runner("select"),
						actions = { { id = "test", text = "Test", run = runner("test") } } },
					{ name = "cloud/off", available = false, run = runner("off") } },
				providers = { { id = "cloud", label = "Cloud", run = runner("provider") } },
				tools = { { id = "rescan", text = "Rescan", run = runner("tool") } },
			}
			w.bind()
			if arrange then arrange(w) end
			assert(w.ready().pushed)
			body(w)
		end)
	end

	helpers.it("closes the page on demand, whatever the config allows", function()
		with_page(function(w)
			w.blocked = "newer"
			helpers.assert_eq(w.send({ action = "close" }), { closed = true })
			w.close_refused = true
			helpers.assert_eq(w.send({ action = "close" }), { closed = false })
			w.context.close_owned_window = nil
			helpers.assert_eq(w.send({ action = "close" }), { closed = false })
		end)
	end)

	helpers.it("refuses every write over a refused config.toml and redraws the page", function()
		with_page(function(w)
			w.blocked = "menu.read_only.newer_schema"
			local sent = #w.evals
			local result = w.send({ action = "disable_model" })
			helpers.assert_eq(result, { accepted = false })
			helpers.assert_eq(#w.selected, 0)
			helpers.assert_eq(#w.evals, sent + 1)
			helpers.assert_true(w.logged("'disable_model' refused: menu.read_only.newer_schema") ~= nil)
			helpers.assert_eq(w.send({ action = "open_url", name = "Alpha", url = "https://hf.example/alpha" }).opened, true)
		end)
	end)

	helpers.it("disables the model, then closes", function()
		with_page(function(w)
			helpers.assert_eq(w.send({ action = "disable_model" }), { selected = true, closed = true })
			helpers.assert_eq(w.selected, { "" })
			helpers.assert_eq(w.changes, 1)
			w.select_answer = "yes"
			helpers.assert_eq(w.send({ action = "disable_model" }), { selected = false, closed = false })
			helpers.assert_eq(w.changes, 1)
			helpers.assert_eq(w.closes, 1)
		end)
	end)

	helpers.it("runs the group, provider, row and API selections", function()
		with_page(function(w)
			helpers.assert_eq(w.send({ action = "group_action", backend = "api", id = "rescan" }), { accepted = true })
			helpers.assert_eq(w.send({ action = "add_provider", provider = "cloud" }), { accepted = true })
			helpers.assert_eq(w.send({ action = "row_action", backend = "api", name = "cloud/a", id = "test" }),
				{ accepted = true })
			helpers.assert_eq(w.send({ action = "select_model", backend = "api", name = "cloud/a" }),
				{ selected = true, closed = true })
			helpers.assert_eq(w.ran, { "tool", "provider", "test", "select" })
			helpers.assert_eq(w.send({ action = "group_action", id = "missing" }), { accepted = false })
			helpers.assert_eq(w.send({ action = "add_provider", provider = "missing" }), { accepted = false })
			helpers.assert_eq(w.send({ action = "select_model", backend = "api", name = "cloud/off" }),
				{ selected = false })
			helpers.assert_eq(w.send({ action = "delete_model", backend = "api", name = "cloud/a" }),
				{ selected = false })
			helpers.assert_eq(#w.ran, 4)
		end)
	end)

	helpers.it("reports a refused or raising action and keeps the page open", function()
		for _, failure in ipairs({ "refused", "raised" }) do
			with_page(function(w)
				if failure == "refused" then w.run_answer = false else w.run_raises = true end
				helpers.assert_eq(w.send({ action = "group_action", id = "rescan" }), { accepted = false }, failure)
				helpers.assert_eq(w.send({ action = "select_model", backend = "api", name = "cloud/a" }),
					{ selected = false, closed = false }, failure)
				helpers.assert_eq(w.closes, 0)
				helpers.assert_eq(w.logged("group_action raised an error") ~= nil, failure == "raised")
			end)
		end
	end)

	helpers.it("ignores messages that name nothing usable", function()
		with_page(function(w)
			helpers.assert_nil(w.send({ action = "group_action", id = 3 }))
			helpers.assert_nil(w.send({ action = "add_provider", provider = 3 }))
			helpers.assert_nil(w.send({ action = "add_model", name = 3 }))
			helpers.assert_nil(w.send({ action = "select_model", name = 3 }))
			helpers.assert_eq(w.send({ action = "select_model", name = "Gamma" }), { selected = false })
			helpers.assert_true(w.logged("unknown row 'Gamma'") ~= nil)
			helpers.assert_eq(w.send({ action = "select_model", backend = "api", name = "Alpha" }), { selected = false })
			helpers.assert_nil(w.send({ action = "mystery", name = "Alpha" }))
			helpers.assert_true(w.logged("Unknown action: mystery") ~= nil)
		end)
	end)

	helpers.it("downloads a typed Ollama model", function()
		with_page(function(w)
			helpers.assert_eq(w.send({ action = "add_model", name = "gemma:2b" }), { downloading = true })
			helpers.assert_eq({ w.downloads[1][1], w.downloads[1][2] }, { "gemma:2b", "gemma:2b" })
			w.downloads[1].done(false)
			helpers.assert_eq(w.changes, 0)
			w.downloads[1].done(true)
			helpers.assert_eq(w.changes, 1)
			helpers.assert_true(w.logged("Model download requested via the selector page: gemma:2b.") ~= nil)
			w.download_answer = 1
			helpers.assert_eq(w.send({ action = "add_model", name = "gemma:2b" }), { downloading = false })
			helpers.assert_true(w.logged("could not be started via the selector page: gemma:2b.") ~= nil)
		end)
	end)

	helpers.it("refuses a typed model that is no Ollama name or cannot run", function()
		with_page(function(w)
			helpers.assert_eq(w.send({ action = "add_model", name = "bad name" }), { downloading = false })
			helpers.assert_eq(w.send({ action = "add_model", backend = "mlx", name = "gemma:2b" }),
				{ downloading = false })
			w.ollama_ok = false
			helpers.assert_eq(w.send({ action = "add_model", name = "gemma:2b" }), { downloading = false })
			helpers.assert_eq(#w.downloads, 0)
		end)
	end)

	helpers.it("runs no model action on an Ollama that cannot run, but still opens its source", function()
		with_page(function(w)
			w.ollama_ok = false
			for _, action in ipairs({ "select_model", "download_model", "delete_model" }) do
				helpers.assert_eq(w.send({ action = action, name = "Alpha" }), { selected = false }, action)
			end
			helpers.assert_eq(#w.selected + #w.downloads + #w.deleted, 0)
			helpers.assert_eq(w.send({ action = "open_url", name = "Alpha", url = "https://hf.example/alpha" }),
				{ opened = true })
		end)
	end)

	helpers.it("selects an installed model, then closes", function()
		with_page(function(w)
			local result = w.send({ action = "select_model", name = "Alpha" })
			helpers.assert_eq(result, { selected = true, closed = true, model = "alpha:1b" })
			helpers.assert_eq(w.selected, { "alpha:1b" })
			helpers.assert_eq(#w.backends, 0)
			helpers.assert_eq(w.changes, 1)
		end)
	end)

	helpers.it("switches back to Ollama to select its model", function()
		with_page(function(w)
			w.backend = "api"
			helpers.assert_eq(w.send({ action = "select_model", name = "Alpha" }).selected, true)
			helpers.assert_eq(w.backends, { { "ollama", true } })
			w.backend, w.backend_refused = "api", true
			local result = w.send({ action = "select_model", name = "Alpha" })
			helpers.assert_eq({ result.selected, result.closed }, { false, false })
			helpers.assert_eq(#w.selected, 1)
			helpers.assert_eq(w.changes, 1)
		end)
	end)

	helpers.it("keeps the page open when the engine refuses the model", function()
		with_page(function(w)
			w.select_answer = false
			local result = w.send({ action = "select_model", name = "Alpha" })
			helpers.assert_eq({ result.selected, result.closed }, { false, false })
			helpers.assert_eq(w.closes + w.changes, 0)
		end)
	end)

	helpers.it("redraws instead of selecting a model that is not installed", function()
		with_page(function(w)
			local sent = #w.evals
			helpers.assert_eq(w.send({ action = "select_model", name = "Beta" }), { selected = false })
			helpers.assert_eq(#w.evals, sent + 1)
			w.models = { "mine:latest" }
			helpers.assert_eq(w.send({ action = "select_model", name = "Alpha" }), { selected = false })
			helpers.assert_eq(#w.selected, 0)
		end)
	end)

	for name, arrange in pairs({
		["the source was replaced"] = function(w) w.identity = {} end,
		["the source turned unknown"] = function(w) w.known = false end,
		["the source raises"] = function(w) w.status_raises = true end,
		["an entry is not a name"] = function(w) w.models[1] = 4 end,
	}) do
		helpers.it("touches no model and redraws nothing when " .. name, function()
			with_page(function(w)
				local sent = #w.evals
				arrange(w)
				helpers.assert_eq(w.send({ action = "select_model", name = "Alpha" }), { selected = false })
				helpers.assert_eq(w.send({ action = "download_model", name = "Beta" }), { downloading = false })
				helpers.assert_eq(w.send({ action = "delete_model", name = "Alpha" }), { deleted = false })
				helpers.assert_eq(#w.selected + #w.downloads + #w.deleted, 0)
				helpers.assert_eq(#w.evals, sent)
			end)
		end)
	end

	helpers.it("trusts no inventory the page was never shown", function()
		with_page(function(w)
			w.known = true
			helpers.assert_eq(w.send({ action = "select_model", name = "Alpha" }), { selected = false })
			helpers.assert_eq(#w.selected, 0)
		end, function(w) w.known = false end)
	end)

	helpers.it("rechecks the source after the document check", function()
		with_page(function(w)
			local armed = false
			w.on_owner_current = function() if armed then w.identity = {} end end
			w.on_status = function() armed = true end
			helpers.assert_eq(w.send({ action = "delete_model", name = "Alpha" }), { deleted = false })
			helpers.assert_eq(#w.deleted, 0)
		end)
	end)

	helpers.it("downloads a catalogue model that is not installed", function()
		with_page(function(w)
			helpers.assert_eq(w.send({ action = "download_model", name = "Beta" }),
				{ selected = false, downloading = true, model = "beta:2b" })
			helpers.assert_eq({ w.downloads[1][1], w.downloads[1][2] }, { "beta:2b", "Beta" })
			w.downloads[1].done(false)
			helpers.assert_eq(w.changes, 0)
			w.downloads[1].done(true)
			helpers.assert_eq(w.changes, 1)
			w.download_answer = false
			helpers.assert_eq(w.send({ action = "download_model", name = "Beta" }).downloading, false)
		end)
	end)

	helpers.it("downloads nothing already installed", function()
		with_page(function(w)
			local sent = #w.evals
			helpers.assert_eq(w.send({ action = "download_model", name = "Alpha" }), { downloading = false })
			helpers.assert_eq(#w.evals, sent + 1)
			w.models = { "alpha:1b", "beta:2b" }
			helpers.assert_eq(w.send({ action = "download_model", name = "Beta" }), { downloading = false })
			helpers.assert_eq(#w.downloads, 0)
		end)
	end)

	for _, action in ipairs({ "delete_model", "remove_custom_model" }) do
		helpers.it("deletes an installed model through the menu's transaction (" .. action .. ")", function()
			with_page(function(w)
				helpers.assert_eq(w.send({ action = action, name = "mine:latest" }), { deleted = true })
				helpers.assert_eq(w.deleted, { { "mine:latest", true } })
				w.delete_answer = "yes"
				helpers.assert_eq(w.send({ action = action, name = "Alpha" }), { deleted = false })
			end)
		end)
	end

	helpers.it("lets the delete transaction see the model leave", function()
		with_page(function(w)
			w.options.delete_model = function(_, still)
				w.models = {}
				w.verdict = still()
				return true
			end
			helpers.assert_eq(w.send({ action = "delete_model", name = "Alpha" }), { deleted = true })
			helpers.assert_eq(w.verdict, false)
		end)
	end)

	helpers.it("deletes nothing that is not installed", function()
		with_page(function(w)
			local sent = #w.evals
			helpers.assert_eq(w.send({ action = "delete_model", name = "Beta" }), { deleted = false })
			helpers.assert_eq(#w.evals, sent + 1)
			w.models = {}
			helpers.assert_eq(w.send({ action = "delete_model", name = "Alpha" }), { deleted = false })
			helpers.assert_eq(#w.deleted, 0)
		end)
	end)

	helpers.it("opens only a source the catalogue lists", function()
		with_page(function(w)
			helpers.assert_eq(w.send({ action = "open_url", name = "Alpha", url = "https://hf.example/alpha" }),
				{ opened = true })
			helpers.assert_eq(w.asked_command, "xdg-open")
			local command = require("core.process.engine.system_commands").path("xdg-open")
			helpers.assert_eq(w.commands[1], command .. " 'https://hf.example/alpha' >/dev/null 2>&1 &")
			w.open_ok = "yes"
			helpers.assert_eq(w.send({ action = "open_url", name = "Alpha", url = "https://hf.example/alpha" }),
				{ opened = false })
			helpers.assert_eq(w.send({ action = "open_url", name = "Alpha", url = "https://evil.example" }),
				{ opened = false })
			helpers.assert_nil(w.send({ action = "open_url", name = "Alpha", url = 4 }))
			w.has_xdg = false
			helpers.assert_eq(w.send({ action = "open_url", name = "Alpha", url = "https://hf.example/alpha" }),
				{ opened = false })
			helpers.assert_eq(#w.commands, 2)
		end)
	end)
end)

helpers.describe("model selector bridge: installing Ollama", function()
	local INSTALL = { action = "group_action", backend = "ollama", id = "install" }

	local function with_offer(body)
		with_world(function(w)
			w.bind()
			w.ollama_ok = false
			w.ready()
			body(w)
		end)
	end

	helpers.it("runs the AI enable and redraws the page", function()
		with_offer(function(w)
			local sent = #w.evals
			helpers.assert_eq(w.send(INSTALL), { accepted = true })
			helpers.assert_eq(w.installs, 1)
			helpers.assert_eq(#w.evals, sent + 1)
			w.ollama_ok = true
			w.install_done()
			helpers.assert_eq(w.changes, 1)
			helpers.assert_eq(backend(w.last_payload(), "ollama").install, { state = "installed" })
		end)
	end)

	helpers.it("says the install did not start, until it is asked again", function()
		with_offer(function(w)
			w.install_answer = "no"
			helpers.assert_eq(w.send(INSTALL), { accepted = false })
			helpers.assert_eq(backend(w.last_payload(), "ollama").install,
				{ state = "available", failed_key = "model_browser.install_not_started" })
			helpers.assert_true(w.logged("was not started") ~= nil)
			w.install_answer = true
			helpers.assert_eq(w.send(INSTALL), { accepted = true })
			helpers.assert_nil(backend(w.last_payload(), "ollama").install.failed_key)
		end)
	end)

	helpers.it("refuses an install that is not offered", function()
		for _, case in ipairs({ "running", "installed", "unbound" }) do
			with_world(function(w)
				if case ~= "unbound" then w.bind() end
				w.ready()
				if case == "running" then w.phase = "running" end
				local sent = #w.evals
				helpers.assert_eq(w.send(INSTALL), { accepted = false }, case)
				helpers.assert_nil(w.installs)
				helpers.assert_eq(#w.evals, sent + 1)
			end)
		end
	end)
end)

helpers.describe("model selector bridge: download progress", function()
	local PROGRESS = "if(window.injectProgress)window.injectProgress("

	helpers.it("shows a pull's percentage on its row and keeps it across payloads", function()
		with_world(function(w)
			helpers.assert_eq(w.bridge.on_download_progress("beta:2b", 10), false)
			w.ready()
			helpers.assert_eq(w.bridge.on_download_progress("beta:2b", 10), true)
			local script = w.evals[#w.evals].script
			helpers.assert_eq(script:sub(1, #PROGRESS), PROGRESS)
			helpers.assert_eq(Json.decode(script:sub(#PROGRESS + 1, -2)),
				{ backend = "ollama", name = "Beta", percent = 10 })
			w.bridge.reproject_current()
			local row = model(w.last_payload(), "Beta")
			helpers.assert_eq({ row.pending, row.progress }, { "download", 10 })
			local sent = #w.evals
			helpers.assert_eq(w.bridge.on_download_progress("beta:2b", nil), false)
			helpers.assert_eq(#w.evals, sent)
			w.bridge.reproject_current()
			helpers.assert_nil(model(w.last_payload(), "Beta").pending)
		end)
	end)

	helpers.it("shows nothing for an unknown tag or a page that refuses it", function()
		with_world(function(w)
			w.ready()
			local sent = #w.evals
			helpers.assert_eq(w.bridge.on_download_progress("gamma", 5), false)
			helpers.assert_eq(w.bridge.on_download_progress(4, 5), false)
			helpers.assert_eq(#w.evals, sent)
			w.eval_ok = false
			helpers.assert_eq(w.bridge.on_download_progress("beta:2b", 5), false)
			w.eval_ok, w.eval_raises = true, true
			helpers.assert_eq(w.bridge.on_download_progress("beta:2b", 5), false)
		end)
	end)
end)

helpers.describe("model selector bridge: binding", function()
	helpers.it("requires the dialogs, the delete transaction and the Ollama ports", function()
		with_world(function(w)
			local function full()
				return { dialogs = {}, delete_model = function() end, ollama_state = function() end,
					ollama_install_phase = function() end, install_ollama = function() end }
			end
			w.bridge.bind(full())
			helpers.assert_eq(pcall(w.bridge.bind, nil), false)
			for _, name in ipairs({ "dialogs", "delete_model", "ollama_state", "ollama_install_phase",
				"install_ollama" }) do
				local options = full()
				options[name] = nil
				helpers.assert_eq(pcall(w.bridge.bind, options), false, name)
			end
		end)
	end)

	helpers.it("forgets the binding on reset", function()
		with_world(function(w)
			w.bind()
			w.bridge._reset()
			w.ready()
			helpers.assert_eq(#w.api_calls, 0)
			helpers.assert_nil(backend(w.data, "ollama").install)
		end)
	end)
end)
