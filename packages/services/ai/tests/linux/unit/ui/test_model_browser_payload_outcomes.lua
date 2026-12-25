--- tests/unit/ai/ui/test_model_browser_payload_outcomes.lua

--- ==============================================================================
--- MODULE: Model Selector Bridge Outcomes
--- DESCRIPTION:
--- Drives ai/ui/model_browser/bridge.lua with a fake window owner, engine,
--- catalogue and shell, and checks the payload the page receives, what each page
--- message does and when a message is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.model_browser_world")
local with_world = World.with_world
local model = World.model
local backend = World.backend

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

helpers.describe("model selector bridge: the payload (1/3)", function()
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
			helpers.assert_eq(w.catalogue_path:sub(-19), "ai/data/models.json")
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
end)

helpers.describe("model selector bridge: the payload (2/3)", function()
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
end)

helpers.describe("model selector bridge: the payload (3/3)", function()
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

helpers.describe("model selector bridge: who owns the page (1/2)", function()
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
end)

helpers.describe("model selector bridge: who owns the page (2/2)", function()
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
