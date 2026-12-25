--- tests/unit/ai/ui/menu/panels/test_local_server_rows.lua

--- ==============================================================================
--- MODULE: Local Server Panel Rows, Sweeps And Model Choice
--- DESCRIPTION:
--- The rows' inert states, the deferred stale sweep, the rescan, the model
--- choice with its backend switch, and the views the actions are bound to.
--- ==============================================================================

local helpers = require("tests.helpers")
local lib = require("tests.support.ai.ui.local_server_world")

local logged = lib.logged

helpers.describe("Local server panel rows", function()
	helpers.it("keeps a failure handler, refreshes the views and offers the server's actions", function()
		lib.run(function(w)
			local rows = w.rows()
			helpers.assert_eq(type(w.handler), "function")
			helpers.assert_eq(w.refreshes, 1)
			helpers.assert_true(#rows > 0)
			helpers.assert_eq(type(w.item("m1").action), "function")
			helpers.assert_eq(type(w.item("menu.llm.local_servers.address").action), "function")
			helpers.assert_eq(w.server_row().label:find("LM", 1, true) ~= nil, true)
		end)
	end)

	helpers.it("ticks the active server and model on the API backend", function()
		lib.run(function(w)
			local entry = { id = "e1", provider = "lm", model = "m2" }
			w.entries.lm, w.active = entry, entry
			w.ctx.state.llm_backend = "api"
			helpers.assert_eq(w.server_row().checked, true)
			helpers.assert_eq(w.item("m2").checked, true)
			helpers.assert_eq(w.item("m1").checked, false)
			w.entries.lm = { id = "other" }
			helpers.assert_eq(w.server_row().checked, false, "the active entry is not the server's")
			w.entries.lm = nil
			helpers.assert_eq(w.server_row().checked, false)
		end)
	end)

	helpers.it("greys the actions with the AI off, an unreadable pause or held verdicts", function()
		for _, fault in ipairs({ "off", "nostate", "unreadable", "held" }) do
			lib.run(function(w)
				if fault == "off" then w.ctx.state.llm_enabled = false
				elseif fault == "nostate" then w.ctx.state.llm_enabled = nil
				elseif fault == "unreadable" then w.ctx.is_paused = function() return nil end
				else w.held = true end
				helpers.assert_nil(w.item("m1").action)
				helpers.assert_eq(w.item("m1").disabled, true)
			end)
		end
		lib.run(function(w)
			w.paused = true
			helpers.assert_eq(type(w.item("m1").action), "function", "a pause greys nothing")
		end)
	end)

	helpers.it("builds nothing without the remote backend's sweep", function()
		for _, broken in ipairs({ "none", "nosweep" }) do
			lib.run(function(w)
				local engine = package.loaded["ai.engine"]
				if broken == "none" then engine.api_remote = nil else engine.api_remote.detect_local_servers = nil end
				helpers.assert_eq(w.rows(), {})
				helpers.assert_true(logged(w, "error"):find("remote backend is unavailable", 1, true) ~= nil)
				helpers.assert_nil(w.handler)
			end)
		end
	end)

	helpers.it("queues one stale sweep for after the build and runs it then", function()
		lib.run(function(w)
			w.stale = true
			w.rows()
			w.rows()
			helpers.assert_eq(#w.deferred, 1)
			helpers.assert_eq(w.deferred[1].delay, 0)
			helpers.assert_eq(w.deferred[1].label, "menu_llm.local_servers.rescan")
			helpers.assert_eq(#w.scans, 0, "nothing sweeps inside the build")
			w.deferred[1].callback()
			helpers.assert_eq(#w.scans, 1)
			w.rows()
			helpers.assert_eq(#w.deferred, 2, "the next stale build queues again")
		end)
	end)
end)

helpers.describe("Local server panel rows (2)", function()
	helpers.it("queues nothing when fresh, paused, off, or unreadable", function()
		for _, case in ipairs({ "fresh", "paused", "off", "unreadable" }) do
			lib.run(function(w)
				w.stale = case ~= "fresh"
				if case == "paused" then w.paused = true
				elseif case == "off" then w.ctx.state.llm_enabled = false
				elseif case == "unreadable" then w.ctx.is_paused = nil end
				w.rows()
				helpers.assert_eq(#w.deferred, 0)
			end)
		end
	end)

	helpers.it("drops the queued sweep on a switch-off or a pause, and retries a refused schedule", function()
		lib.run(function(w)
			w.stale = true
			w.rows()
			w.ctx.state.llm_enabled = false
			w.deferred[1].callback()
			helpers.assert_eq(#w.scans, 0)
		end)
		lib.run(function(w)
			w.stale = true
			w.rows()
			w.paused = true
			w.deferred[1].callback()
			helpers.assert_eq(#w.scans, 0)
		end)
		lib.run(function(w)
			w.stale, w.schedule_result = true, false
			w.rows()
			w.rows()
			helpers.assert_eq(#w.deferred, 2)
		end)
	end)
end)

helpers.describe("Local server panel rescan", function()
	helpers.it("sweeps, redraws only on a change, then tells the caller", function()
		lib.run(function(w)
			local done = 0
			helpers.assert_eq(w.panel.rescan(w.ctx, function() done = done + 1 end), true)
			w.scans[1](false)
			helpers.assert_eq(w.updates, 0)
			helpers.assert_eq(done, 1)
			w.scans[1](true)
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(done, 2)
		end)
	end)

	helpers.it("logs a failing redraw and tolerates a context without one", function()
		lib.run(function(w)
			w.ctx.update_menu = function() error("redraw boom") end
			w.panel.rescan(w.ctx)
			w.scans[1](true)
			helpers.assert_true(logged(w, "error"):find("Menu redraw after the sweep failed", 1, true) ~= nil)
			w.ctx.update_menu = nil
			w.panel.rescan(w.ctx)
			w.scans[2](true)
		end)
	end)

	helpers.it("says a paused rescan waits, and refuses an unreadable owner silently", function()
		lib.run(function(w)
			w.paused = true
			helpers.assert_eq(w.panel.rescan(w.ctx), false)
			helpers.assert_eq(#w.scans, 0)
			helpers.assert_eq(w.notices, { { title = "menu.llm.local_servers.header", body = "notify.paused_refused",
				kind = "warning" } })
			helpers.assert_true(logged(w, "warn"):find("refused while paused", 1, true) ~= nil)
		end)
		for _, ctx in ipairs({ { is_paused = function() error("x") end }, {}, { is_paused = function() return 0 end } }) do
			lib.run(function(w)
				helpers.assert_eq(w.panel.rescan(ctx), false)
				helpers.assert_eq(#w.scans, 0)
				helpers.assert_eq(#w.notices, 0)
			end)
		end
		lib.run(function(w)
			helpers.assert_eq(w.panel.rescan(nil), false)
		end)
	end)

	helpers.it("logs a notice that raises", function()
		lib.run(function(w)
			w.paused, w.notify_raises = true, true
			w.panel.rescan(w.ctx)
			helpers.assert_true(logged(w, "error"):find("Local server notice failed", 1, true) ~= nil)
		end)
	end)

	helpers.it("runs from the rescan row of the menu", function()
		lib.run(function(w)
			local row
			for _, r in ipairs(w.rows()) do if r.label == "menu.llm.local_servers.rescan" then row = r end end
			row.action()
			helpers.assert_eq(#w.scans, 1)
		end)
	end)
end)

local function choose(w, on_selected)
	return w.panel.select_model(w.ctx, "lm", "m1", on_selected)
end

local function finish(w, committed)
	local selected
	choose(w, function(v) selected = v end)
	local entry = { id = "e1", provider = "lm", model = "m1" }
	w.entries.lm, w.active = entry, entry
	if w.before_done then w.before_done(entry) end
	w.applies[1].done(committed)
	return selected
end

helpers.describe("Local server panel model choice", function()
	helpers.it("stores the model under the pause-free configuration context", function()
		lib.run(function(w)
			helpers.assert_eq(choose(w), true)
			local a = w.applies[1]
			helpers.assert_eq(a.id, "lm")
			helpers.assert_eq(a.fields, { model = "m1" })
			helpers.assert_eq(a.ctx.paused, false)
			helpers.assert_eq(a.ctx.is_paused(), false)
			helpers.assert_true(rawequal(a.ctx.state, w.ctx.state))
			w.paused = true
			helpers.assert_eq(a.ctx.is_paused(), false, "a pause does not stop a configuration write")
			helpers.assert_eq(a.admission(), true)
			w.ctx.is_paused = function() return nil end
			helpers.assert_eq(a.ctx.is_paused(), true, "an unreadable owner still refuses")
			helpers.assert_eq(a.admission(), false)
			helpers.assert_true(logged(w, "info"):find("'lm' model 'm1' chosen", 1, true) ~= nil)
		end)
	end)

	helpers.it("switches to the API backend once stored and reports the selection", function()
		lib.run(function(w)
			helpers.assert_eq(finish(w, true), true)
			helpers.assert_eq(w.activations, 1)
			helpers.assert_eq(logged(w, "warn"), "")
		end)
	end)

	helpers.it("does not switch again when the API backend already serves", function()
		lib.run(function(w)
			w.ctx.state.llm_backend = "api"
			helpers.assert_eq(finish(w, true), true)
			helpers.assert_eq(w.activations, 0)
		end)
	end)

	helpers.it("reports no selection for a refused store, switch or mismatched entry", function()
		local cases = {
			{ committed = false },
			{ setup = function(w) w.activate_result = false end },
			{ setup = function(w) w.activate_result = "raise" end },
			{ setup = function(w) w.ctx.activate_api = nil end },
			{ setup = function(w) w.ctx.activate_api = function() return true end end },
			{ before = function(w) w.ctx.is_paused = function() return nil end end },
			{ before = function(w) w.active = nil end },
			{ before = function(w) w.active = { id = "x" } end },
			{ before = function(_, entry) entry.model = "m2" end },
		}
		for _, case in ipairs(cases) do
			lib.run(function(w)
				if case.setup then case.setup(w) end
				w.before_done = case.before and function(entry) case.before(w, entry) end
				local committed = case.committed ~= false
				helpers.assert_eq(finish(w, committed), false)
				helpers.assert_eq(logged(w, "warn"):find("API backend is not selected yet", 1, true) ~= nil, committed)
			end)
		end
	end)

	helpers.it("does not switch for a refused store", function()
		lib.run(function(w)
			finish(w, false)
			helpers.assert_eq(w.activations, 0)
		end)
	end)

	helpers.it("refuses a server without a target or an unreadable owner", function()
		lib.run(function(w)
			helpers.assert_eq(w.panel.select_model(w.ctx, "gone", "m1"), false)
			w.ctx.is_paused = nil
			helpers.assert_eq(choose(w), false)
			helpers.assert_eq(#w.applies, 0)
		end)
	end)
end)

helpers.describe("Local server panel model choice (2)", function()
	helpers.it("admits a model outside the list without a receipt, not through a menu row", function()
		lib.run(function(w)
			helpers.assert_eq(w.panel.select_model(w.ctx, "lm", "typed"), true)
		end)
	end)

	helpers.it("use_server acts through the last menu context", function()
		lib.run(function(w)
			helpers.assert_eq(w.panel.use_server("lm", "m1"), false)
			helpers.assert_true(logged(w, "error"):find("'lm' cannot be selected", 1, true) ~= nil)
			w.rows()
			local selected
			helpers.assert_eq(w.panel.use_server("lm", "m1", function(v) selected = v end), true)
			helpers.assert_eq(w.applies[1].fields, { model = "m1" })
			w.applies[1].done(false)
			helpers.assert_eq(selected, false)
		end)
	end)
end)

local function act(w, mutate)
	local action = w.item("m1").action
	mutate(w)
	return action()
end

helpers.describe("Local server panel row views", function()
	helpers.it("stores through a row whose view is unchanged", function()
		lib.run(function(w)
			helpers.assert_eq(act(w, function() end), true)
			helpers.assert_eq(w.applies[1].fields, { model = "m1" })
			helpers.assert_eq(w.applies[1].admission(), true)
		end)
	end)

	helpers.it("refuses a row whose identity, address or verdict changed", function()
		local changes = {
			function(w) w.generation = 2 end,
			function(w) w.targets.lm = nil end,
			function(w) w.targets.lm.id = "other" end,
			function(w) w.targets.lm.entry_id = "e2" end,
			function(w) w.targets.lm.provider = "openai" end,
			function(w) w.targets.lm.base_url = "http://other" end,
			function(w) w.targets.lm.token = "new" end,
			function(w) w.verdicts.lm = nil end,
			function(w) w.verdicts.lm = lib.verdict() end,
			function(w) w.verdicts.lm.status = "down" end,
			function(w) w.verdicts.lm.models = { "m1" } end,
			function(w) w.verdicts.lm.models = { "m1", "m2", "m3" } end,
			function(w) w.verdicts.lm.models = { "m2", "m1" } end,
			function(w) w.verdicts.lm.models = { "m1", "zz" } end,
			function(w) w.ctx.is_paused = nil end,
		}
		for index, change in ipairs(changes) do
			lib.run(function(w)
				helpers.assert_eq(act(w, change), false, "change " .. index)
				helpers.assert_eq(#w.applies, 0)
			end)
		end
	end)

	helpers.it("refuses a row whose model left the served list", function()
		lib.run(function(w)
			local action = w.item("m1").action
			w.verdicts.lm.models[1] = "x1"
			helpers.assert_eq(action(), false)
		end)
	end)
end)
