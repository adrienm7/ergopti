--- tests/unit/ai/ui/menu/api_panel/test_operation_reports.lua

--- ==============================================================================
--- MODULE: API Panel Operation Reports And Lease
--- DESCRIPTION:
--- Runs every entry operation of the panel through the same four refusals: the
--- predictions that do not reset, another change that starts during that reset,
--- a save that never starts and a save that is rejected. Each is reported under
--- the name of its operation, and none leaves a half-applied change.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_lib = require("tests.support.ai.ui.api_panel_world")

local E = world_lib.entry
local row, add_row = world_lib.row, world_lib.add_row

--- A world with two chat entries, one decisions entry and one local server.
local function options()
	return {
		entries = { E("a", "openai", "m-a"), E("b", "openai", "m-b"), E("j", "jev", "jm") }, active = "a",
		order = { "openai", "jev" },
		servers = { lmstudio = { id = "lmstudio", label = "LM Studio",
			base_url = "http://127.0.0.1:1234/v1", auth = "optional" } },
		server_entry_ids = { lmstudio = "local-lmstudio" },
	}
end

--- Clicks one row of a fresh menu, confirming any alert.
local function click(w, label)
	w.alert_choice = "first"
	return row(world_lib.build(w), label).action()
end

--- Runs the add form of one provider.
local function add(w, provider, answers)
	w.answers = answers
	return add_row(world_lib.build(w), provider).action()
end

-- Each operation: its reset label (nil when it resets nothing), its save label,
-- the name its rejection carries, and what runs it up to the save
local OPERATIONS = {
	{ reset = "select remote API entry", save = "set_active", name = "Remote API entry selection",
		run = function(w) return click(w, "openai/m-b") end },
	{ reset = "delete remote API entry", save = "delete", name = "Remote API entry deletion",
		run = function(w) return click(w, "🗑️ menu.llm.api_remove_entry (openai/m-a)") end },
	{ reset = "delete System 1 API entry", save = "delete system1", name = "System 1 API entry deletion",
		run = function(w) return click(w, "🗑️ menu.llm.api_remove_entry (jev/jm)") end },
	{ reset = "stage remote API entry", save = "add_entry_ok", name = "Remote API entry creation",
		run = function(w)
			local started = add(w, "OpenAI", { "https://api.openai.test/v1", "k", "m-new" })
			if w.checks[1] then w.checks[1].ok() end
			return started
		end },
	{ reset = "stage System 1 API entry", save = "add_system1_entry", name = "System 1 API entry creation",
		run = function(w)
			local started = add(w, "Jev", { "https://jev.test/v1", "k", "jm2" })
			if w.tests[1] then w.tests[1].ok("hi", 1) end
			return started
		end },
	{ reset = "select No Model", save = "clear_active", name = "No Model selection",
		run = function(w) return w.panel.clear_active_entry(w.ctx) end },
	{ reset = "change remote API entry model", save = "set_model", name = "Remote API model change",
		run = function(w) return w.panel.set_entry_model(w.ctx, "a", "new") end },
	{ save = "set_token", name = "Remote API key change",
		run = function(w) return w.panel.set_entry_token(w.ctx, "a", "new") end },
	{ reset = "apply local server entry", save = "local server", name = "Local server entry",
		run = function(w) return w.panel.apply_local_server(w.ctx, "lmstudio", { model = "m" }) end },
}

--- Runs one scenario per operation, each over a fresh panel.
--- @param scenario function Receives the world, the operation and the engine double.
local function each(scenario)
	for _, operation in ipairs(OPERATIONS) do
		world_lib.run(options(), function(w) scenario(w, operation, package.loaded["ai.engine"]) end)
	end
end

--- Checks that nothing of the operation remains applied.
local function assert_untouched(w, name)
	helpers.assert_eq(#w.entries, 3, name)
	helpers.assert_eq({ w.entries[1].model, w.entries[1].token }, { "m-a", "key-a" }, name)
	helpers.assert_eq(w.active, "a", name)
	helpers.assert_eq(w.ctx.state.llm_model, "old-model", name)
end

helpers.describe("API panel operation reports", function()
	helpers.it("names the operation whose predictions did not reset", function()
		each(function(w, operation)
			if not operation.reset then return end
			w.reset_result = false
			helpers.assert_eq(operation.run(w), false, operation.name)
			helpers.assert_eq(w.logs[#w.logs], { level = "error", tag = "api_panel", text = "Cannot " .. operation.reset
				.. ": prediction identity reset did not commit (result: false)." })
			helpers.assert_eq(#w.persists, 0, operation.name)
			assert_untouched(w, operation.name)
		end)
	end)

	helpers.it("names the operation whose save never started, then its failed rollback", function()
		each(function(w, operation, engine)
			local label = "persist_api_entries(" .. operation.save .. ")"
			engine.persist_api_entries = function()
				local function refuse() error("store", 0) end
				engine.api_remote.set_entries, engine.api_remote.set_active_entry_id = refuse, refuse
				error("disk", 0)
			end
			operation.run(w)
			local reports = {}
			for _, line in ipairs(w.logs) do
				if line.level == "error" then reports[#reports + 1] = line.text:gsub("\n.*", "") end
			end
			helpers.assert_eq(reports, {
				label .. " raised before persistence started: disk",
				"pcall '" .. label .. " failure callback' failed: store",
			})
		end)
	end)

	helpers.it("names the operation whose save was rejected and restores it", function()
		each(function(w, operation)
			w.persist_mode = "fail"
			operation.run(w)
			helpers.assert_eq(world_lib.logged(w, "error"),
				operation.name .. " was rejected; runtime state was restored.")
			assert_untouched(w, operation.name)
		end)
	end)

	helpers.it("reports no error for an operation that was saved", function()
		each(function(w, operation)
			operation.run(w)
			helpers.assert_eq(#w.persists, 1, operation.name)
			helpers.assert_eq(world_lib.logged(w, "error"), "", operation.name)
		end)
	end)

	helpers.it("names the decisions entry removal whose redraw raised", function()
		world_lib.run(options(), function(w)
			w.ctx.update_menu = function() error("redraw", 0) end
			helpers.assert_eq(click(w, "🗑️ menu.llm.api_remove_entry (jev/jm)"), true)
			helpers.assert_eq(world_lib.logged(w, "error"), "pcall 'update_menu(delete system1)' failed: redraw")
			helpers.assert_eq(#w.entries, 2)
		end)
	end)

	helpers.it("names a validation that stopped without a verdict", function()
		world_lib.run(options(), function(w)
			add(w, "OpenAI", { "https://api.openai.test/v1", "k", "m-new" })
			w.checks[1].cancel("superseded")
			-- The word in brackets is a status of the request engine: only its place is part of the sentence.
			helpers.assert_eq((world_lib.logged(w, "error"):gsub("%(%l+%)", "(status)")),
				"Remote API validation did not commit (status): superseded\n"
				.. "Remote API validation was rejected; runtime state was restored.")
			assert_untouched(w, "validation")
		end)
	end)
end)

helpers.describe("API panel mutation lease", function()
	helpers.it("yields to a change that starts while the predictions reset", function()
		each(function(w, operation)
			if not operation.reset then return end
			w.persist_mode = "hold"
			w.ctx.keymap.reset_predictions_for_configuration = function()
				helpers.assert_eq(w.panel.set_entry_token(w.ctx, "b", "nested"), true)
				return true
			end
			helpers.assert_eq(operation.run(w), false, operation.name)
			helpers.assert_eq(w.entries[2].token, "nested", operation.name)
			assert_untouched(w, operation.name)
			helpers.assert_eq(#w.persists, 1, operation.name)
			w.persists[1].done(true, nil, true)
			helpers.assert_eq(w.warmups, { "api_set_token" }, "the first change still owns its completion")
		end)
	end)

	helpers.it("yields to a change that left the entries identical", function()
		local o = options()
		o.active = ""
		world_lib.run(o, function(w)
			w.persist_mode = "hold"
			local nested = false
			w.ctx.keymap.reset_predictions_for_configuration = function()
				if nested then return true end
				nested = true
				local identity = w.identity
				helpers.assert_eq(w.panel.clear_active_entry(w.ctx), true)
				-- The backend keeps its identity when the selection does not change
				w.identity = identity
				return true
			end
			helpers.assert_eq(w.panel.apply_local_server(w.ctx, "lmstudio", { model = "m" }), false)
			helpers.assert_eq(#w.entries, 3)
			helpers.assert_eq(#w.persists, 1)
		end)
	end)

	helpers.it("holds back the settings of a server without an entry", function()
		local faults = {
			function(w) w.paused = true end,
			function(w)
				w.persist_mode = "hold"
				w.panel.set_entry_token(w.ctx, "a", "k2")
			end,
		}
		for _, fault in ipairs(faults) do
			world_lib.run(options(), function(w)
				fault(w)
				helpers.assert_eq(w.panel.apply_local_server(w.ctx, "lmstudio", { token = "t" }), false)
				helpers.assert_eq(require("ai.engine.local_servers.local_servers").pending("lmstudio"), {})
			end)
		end
	end)
end)
