--- tests/unit/ai/ui/test_model_browser_page_actions_outcomes.lua

--- ==============================================================================
--- MODULE: Model Selector Bridge Outcomes
--- DESCRIPTION:
--- Drives ai/ui/model_browser/bridge.lua with a fake window owner, engine,
--- catalogue and shell, and checks the payload the page receives, what each page
--- message does and when a message is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.model_browser_world")
local Json = World.Json
local with_world = World.with_world
local model = World.model
local backend = World.backend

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

local INSTALL = { action = "group_action", backend = "ollama", id = "install" }

local function with_offer(body)
	with_world(function(w)
		w.bind()
		w.ollama_ok = false
		w.ready()
		body(w)
	end)
end

local PROGRESS = "if(window.injectProgress)window.injectProgress("

helpers.describe("model selector bridge: page actions (1/5)", function()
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
end)

helpers.describe("model selector bridge: page actions (2/5)", function()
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
end)

helpers.describe("model selector bridge: page actions (3/5)", function()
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
end)

helpers.describe("model selector bridge: page actions (4/5)", function()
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
end)

helpers.describe("model selector bridge: page actions (5/5)", function()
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
