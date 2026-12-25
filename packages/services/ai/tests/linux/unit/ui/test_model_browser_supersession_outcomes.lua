--- tests/unit/ai/ui/test_model_browser_supersession_outcomes.lua

--- ==============================================================================
--- MODULE: Model Selector Bridge Supersession
--- DESCRIPTION:
--- A native probe can start a newer projection or a successor page while an
--- older one is still running. The older one must publish nothing afterwards,
--- and no action may rest on a page that stopped being current mid-check.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.model_browser_world")
local Json = World.Json
local with_world = World.with_world
local model = World.model

--- Arms one reprojection on the nth call of a probe during an outer one.
--- @return table seen { nested, outer, inner_evals }
local function supersede(w, hook, nth, stale)
	local seen, calls = {}, 0
	w[hook] = function()
		calls = calls + 1
		if calls ~= nth then return end
		w[hook] = nil
		if stale then w.identity = {} end
		seen.nested = w.bridge.reproject_current()
		seen.inner_evals = #w.evals
	end
	seen.outer = w.bridge.reproject_current()
	w[hook] = nil
	return seen
end

local function ready_with_refresh(w)
	w.bind()
	assert(w.ready().pushed)
end

helpers.describe("model selector bridge: a newer projection", function()
	for _, hook in ipairs({ "on_status", "on_owner_current", "on_eval" }) do
		for _, stale in ipairs({ false, true }) do
			helpers.it("silences the older one superseded from " .. hook .. (stale and " on a new source" or ""),
				function()
					local reached = 0
					-- The first two document checks precede the older projection itself.
					for nth = hook == "on_owner_current" and 3 or 1, 12 do
						with_world(function(w)
							ready_with_refresh(w)
							local seen = supersede(w, hook, nth, stale)
							if seen.nested == nil then return end
							reached = reached + 1
							helpers.assert_eq(seen.nested, true, "call " .. nth)
							helpers.assert_eq(seen.outer, false, "call " .. nth)
							helpers.assert_eq(#w.evals, seen.inner_evals, "call " .. nth)
						end)
					end
					helpers.assert_true(reached > 0, "the probe was reached")
				end)
		end
	end
end)

helpers.describe("model selector bridge: a successor page", function()
	helpers.it("keeps the successor taken while the older page was being captured", function()
		with_world(function(w)
			w.bridge.on_window_acquiring(w.epoch)
			local successor = {}
			local armed = true
			w.on_owner_current = function()
				if not armed then return end
				armed = false
				w.document = successor
				local context = { app_name = "model_browser", epoch = w.epoch, document_owner = successor }
				helpers.assert_eq(w.bridge.on_message("ready", w.state, context).pushed, true)
			end
			helpers.assert_nil(w.bridge.on_message("ready", w.state, w.context))
			helpers.assert_eq(w.bridge.reproject_current(), true)
		end)
	end)

	helpers.it("drops the answers asked for by a page that was drawn again", function()
		with_world(function(w)
			local answers = {}
			w.bind({ listing = { targets = function() return { { id = "a" } } end,
				list = function(_, done) answers[#answers + 1] = done; return true end } })
			w.ready()
			assert(w.bridge.on_message("ready", w.state, w.context).pushed)
			local sent = #w.evals
			answers[1]({ state = "listed", ids = {} })
			helpers.assert_eq(#w.evals, sent)
		end)
	end)

	helpers.it("sends the page the listing that could not be dispatched", function()
		with_world(function(w)
			w.bind({ listing = { targets = function() return { { id = "a" } } end,
				list = function() return false end } })
			w.ready()
			helpers.assert_eq(#w.evals, 2)
		end)
	end)

	helpers.it("is not owned once another manager is loaded, or for another state", function()
		with_world(function(w)
			w.ready()
			helpers.assert_nil(w.bridge.on_message({ action = "close" }, { llm = w.llm }, w.context))
			package.loaded["core.ui.ui.webview_manager"] = {}
			helpers.assert_nil(w.send({ action = "close" }))
			helpers.assert_eq(w.closes, 0)
		end)
	end)

	helpers.it("publishes nothing into a page closed while its payload was built", function()
		with_world(function(w)
			w.ready()
			local sent, current = #w.evals, w.llm.get_current_model()
			w.on_status = function() w.on_status = nil; w.bridge.on_window_closed(w.epoch) end
			helpers.assert_eq(w.bridge.reproject_current(), false)
			helpers.assert_eq(#w.evals, sent, current)
		end)
	end)

	helpers.it("forgets the page on reset", function()
		with_world(function(w)
			w.ready()
			w.bridge._reset()
			helpers.assert_eq(w.bridge.reproject_current(), false)
		end)
	end)
end)

helpers.describe("model selector bridge: rows the page did not get", function()
	helpers.it("logs no failure for a delivered page", function()
		with_world(function(w)
			w.ready()
			helpers.assert_nil(w.logged("could not reach the page"))
		end)
	end)

	helpers.it("acts on no row of a payload the page refused", function()
		with_world(function(w)
			w.eval_ok = false
			w.ready()
			w.eval_ok = true
			helpers.assert_eq(w.send({ action = "select_model", name = "Alpha" }), { selected = false })
			helpers.assert_eq(#w.selected, 0)
		end)
	end)

	helpers.it("greys no API row for an unknown local inventory", function()
		with_world(function(w)
			w.api = { rows = { { name = "cloud/a" } }, providers = {}, tools = {} }
			w.bind()
			w.known = false
			w.ready()
			helpers.assert_nil(model(w.data, "cloud/a").inventory_unknown)
		end)
	end)

	helpers.it("opens no empty source", function()
		with_world(function(w)
			w.catalogue = Json.encode({ { families = { { models = {
				{ name = "Bare", urls = { ollama = "https://ollama.com/library/bare", hf = "" } } } } } } })
			w.ready()
			helpers.assert_eq(w.send({ action = "open_url", name = "Bare", url = "" }), { opened = false })
		end)
	end)

	helpers.it("selects nothing on a backend this system cannot run", function()
		with_world(function(w)
			w.catalogue = Json.encode({ { families = { { models = {
				{ name = "Apple", urls = { mlx = "https://hf.example/apple" } } } } } } })
			w.ready()
			for _, action in ipairs({ "select_model", "download_model" }) do
				helpers.assert_eq(w.send({ action = action, backend = "mlx", name = "Apple" }), { selected = false }, action)
			end
			helpers.assert_eq(#w.selected + #w.downloads, 0)
		end)
	end)
end)

helpers.describe("model selector bridge: guards around an action", function()
	helpers.it("treats a row action without an id as an ordinary message", function()
		with_world(function(w)
			w.api = { rows = { { name = "cloud/a" } }, providers = {}, tools = {} }
			w.bind()
			w.ready()
			helpers.assert_eq(w.send({ action = "row_action", backend = "api", name = "cloud/a" }), { selected = false })
		end)
	end)

	helpers.it("works without a configuration listener", function()
		with_world(function(w)
			w.state.on_config_changed = nil
			w.ready()
			helpers.assert_eq(w.send({ action = "disable_model" }).selected, true)
		end)
	end)

	helpers.it("selects nothing through an engine that cannot set a model", function()
		with_world(function(w)
			w.llm.set_model = nil
			w.ready()
			helpers.assert_eq(w.send({ action = "select_model", name = "Alpha" }).selected, false)
			helpers.assert_eq(w.send({ action = "disable_model" }).selected, false)
		end)
	end)

	helpers.it("deletes nothing the page drew as not installed", function()
		with_world(function(w)
			w.bind()
			w.ready()
			w.models = { "alpha:1b", "mine:latest", "beta:2b" }
			helpers.assert_eq(w.send({ action = "delete_model", name = "Beta" }), { deleted = false })
			helpers.assert_eq(#w.deleted, 0)
		end)
	end)

	for _, case in ipairs({ { "delete_model", "Alpha" }, { "download_model", "Beta" } }) do
		helpers.it("gives up " .. case[1] .. " when the engine changes during the second source read", function()
			with_world(function(w)
				w.bind()
				w.ready()
				local reads = 0
				w.on_status = function()
					reads = reads + 1
					if reads == 2 then w.llm.set_model = function() end end
				end
				w.send({ action = case[1], name = case[2] })
				helpers.assert_eq(#w.deleted + #w.downloads, 0)
			end)
		end)
	end
end)
