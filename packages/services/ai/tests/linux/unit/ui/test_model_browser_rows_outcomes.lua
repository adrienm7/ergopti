--- tests/unit/ai/ui/test_model_browser_rows_outcomes.lua

--- ==============================================================================
--- MODULE: Model Selector Bridge Rows and Messages
--- DESCRIPTION:
--- Drives ai/ui/model_browser/bridge.lua with rows that repeat, miss a part or
--- cannot be sent, with a second page that is refused and with an incomplete
--- menu, and reads what each refusal leaves in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.model_browser_world")
local Json = World.Json
local with_world = World.with_world
local model = World.model

--- A bound page whose first payload was delivered.
local function with_page(body, arrange)
	with_world(function(w)
		w.bind()
		if arrange then arrange(w) end
		assert(w.ready().pushed)
		body(w)
	end)
end

helpers.describe("model selector bridge: rows of the API group", function()
	helpers.it("keeps the action of a row listed again without one", function()
		local ran = {}
		local function run(name) return function() ran[#ran + 1] = name end end
		with_page(function(w)
			helpers.assert_eq(w.send({ action = "select_model", backend = "api", name = "cloud/a" }).selected, true)
			helpers.assert_eq(w.send({ action = "row_action", backend = "api", name = "cloud/a", id = "test" }),
				{ accepted = true })
			helpers.assert_eq(ran, { "select", "test" })
		end, function(w)
			w.api.rows = {
				{ name = "cloud/a", run = run("select"),
					actions = { { id = "test", run = run("test") }, { id = "test" } } },
				{ name = "cloud/a" },
			}
		end)
	end)

	helpers.it("sends no actions that are no list", function()
		with_page(function(w)
			helpers.assert_nil(model(w.last_payload(), "cloud/a").actions)
		end, function(w) w.api.rows = { { name = "cloud/a", actions = "none" } } end)
	end)

	helpers.it("marks the current entry active wherever it is listed", function()
		with_page(function(w)
			helpers.assert_eq(w.data.active, "cloud/a")
		end, function(w)
			w.backend = "api"
			w.api.rows = { { name = "cloud/a", current = true }, { name = "cloud/b" } }
		end)
	end)

	for name, broken in pairs({
		["a value that is no data"] = function() return function() end end,
		["a value that holds itself"] = function() local value = {}; value.value = value; return value end,
	}) do
		helpers.it("sends nothing for a row with " .. name, function()
			with_world(function(w)
				w.bind()
				w.api.rows = { { name = "cloud/a", hint = broken() } }
				helpers.assert_eq(w.ready().pushed, false)
				helpers.assert_eq(#w.evals, 0)
				helpers.assert_true(w.logged("could not reach the page") ~= nil)
			end)
		end)

		helpers.it("shows no progress for " .. name, function()
			with_page(function(w)
				local sent = #w.evals
				helpers.assert_eq(w.bridge.on_download_progress("alpha:1b", 5), true)
				helpers.assert_eq(w.bridge.on_download_progress("alpha:1b", broken()), false)
				helpers.assert_eq(#w.evals, sent + 1)
			end)
		end)
	end
end)

helpers.describe("model selector bridge: the installed models", function()
	helpers.it("lists every installed name next to a catalogue model Ollama does not have", function()
		with_page(function(w)
			local listed = {}
			for _, row in ipairs(w.data.models) do if row.custom then listed[#listed + 1] = row.name end end
			helpers.assert_eq(listed, { ":latest" })
		end, function(w)
			w.models = { ":latest" }
			w.catalogue = Json.encode({ { families = { { models = {
				{ name = "Apple", urls = { mlx = "https://hf.example/apple" } } } } } } })
		end)
	end)
end)

helpers.describe("model selector bridge: which page is kept", function()
	for name, spoil in pairs({
		["from another app"] = function(context) context.app_name = "prompt_editor" end,
		["from another window"] = function(context) context.epoch = 6 end,
		["without a document"] = function(context) context.document_owner = nil end,
	}) do
		helpers.it("keeps the open page after a first message " .. name, function()
			with_page(function(w)
				local context = {}
				for key, value in pairs(w.context) do context[key] = value end
				spoil(context)
				w.bridge.on_message("ready", w.state, context)
				helpers.assert_eq(w.bridge.reproject_current(), true)
			end)
		end)
	end

	helpers.it("does not hold the page to an engine field that was no function", function()
		with_page(function(w)
			w.llm.download_model = nil
			helpers.assert_eq(w.bridge.reproject_current(), true)
		end, function(w) w.llm.download_model = "none" end)
	end)
end)

helpers.describe("model selector bridge: what a refusal leaves in the log", function()
	local INSTALL = { action = "group_action", backend = "ollama", id = "install" }
	for _, case in ipairs({
		{ "warn: Refused installing Ollama from the page: it is not offered now.", INSTALL },
		{ "info: Installing Ollama from the model selector page through the AI enable.", INSTALL, false },
		{ "warn: Model selector action 'add_model' refused: Ollama cannot run now.",
			{ action = "add_model", name = "gemma:2b" }, false },
		{ "warn: Refused adding 'bad name': not a valid Ollama name.", { action = "add_model", name = "bad name" } },
		{ "warn: Refused model source URL outside the active catalogue.",
			{ action = "open_url", name = "Alpha", url = "https://elsewhere.example/" } },
	}) do
		helpers.it("says « " .. case[1] .. " »", function()
			with_page(function(w)
				w.ollama_ok = case[3] ~= false
				helpers.assert_nil(w.logged(case[1]))
				w.send(case[2])
				helpers.assert_eq(w.logged(case[1]), case[1])
			end)
		end)
	end

	helpers.it("names itself in the log", function()
		with_page(function(w)
			local tags = {}
			package.loaded["core.logger.engine.shim"].warn = function(tag) tags[#tags + 1] = tag end
			w.send({ action = "add_model", name = "bad name" })
			helpers.assert_eq(tags, { "bridge.model_browser" })
		end)
	end)
end)

helpers.describe("model selector bridge: an incomplete menu", function()
	--- The message a refused binding raises at this file's own line.
	local function refusal(w, options)
		local ok, message = pcall(function()
			w.bridge.bind(options)
			return nil
		end)
		helpers.assert_eq(ok, false)
		return message
	end

	helpers.it("names what the binding lacks and the caller that made it", function()
		with_world(function(w)
			local here = "test_model_browser_rows_outcomes%.lua:%d+: "
			for lacking, text in pairs({
				dialogs = "model_browser bridge bind requires dialogs and delete_model",
				delete_model = "model_browser bridge bind requires dialogs and delete_model",
				ollama_state = "model_browser bridge bind requires ollama_state",
				ollama_install_phase = "model_browser bridge bind requires ollama_install_phase",
				install_ollama = "model_browser bridge bind requires install_ollama",
			}) do
				w.bind()
				w.options[lacking] = nil
				helpers.assert_true(refusal(w, w.options):match(here .. text .. "$") ~= nil, lacking)
			end
		end)
	end)

	helpers.it("deletes nothing before a menu is bound, nor once it cannot delete", function()
		with_world(function(w)
			w.ready()
			helpers.assert_eq(w.send({ action = "delete_model", name = "Alpha" }), { deleted = false })
		end)
		with_page(function(w)
			w.options.delete_model = nil
			helpers.assert_eq(w.send({ action = "delete_model", name = "Alpha" }), { deleted = false })
		end)
	end)
end)
