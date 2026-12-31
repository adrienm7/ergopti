--- tests/unit/ai/ui/menu/api_panel/test_retained_rows.lua

--- ==============================================================================
--- MODULE: API Panel Retained Rows And Refused Templates
--- DESCRIPTION:
--- A row the user kept open reads the pause and the running change when it is
--- clicked, a probe that answers and then raises settles once, and a menu
--- declaration the renderer refuses hides its rows instead of raising.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_lib = require("tests.support.ai.ui.api_panel_world")

local E = world_lib.entry
local row, add_row = world_lib.row, world_lib.add_row
local REMOVE = "🗑️ menu.llm.api_remove_entry"
local TEST = "menu.llm.api_test_entry"

--- A world with one active chat entry and one decisions entry.
local function options()
	return { entries = { E("a", "openai", "m-a"), E("j", "jev", "jm") }, active = "a", order = { "openai", "jev" } }
end

helpers.describe("API panel retained rows", function()
	helpers.it("asks nothing when an add or remove row is clicked too late", function()
		local faults = {
			function(w) w.paused = true end,
			function(w)
				w.persist_mode = "hold"
				w.panel.set_entry_token(w.ctx, "a", "k2")
			end,
		}
		for index, fault in ipairs(faults) do
			world_lib.run(options(), function(w)
				local rows = world_lib.build(w)
				w.alert_choice = "first"
				fault(w)
				helpers.assert_eq(add_row(rows, "OpenAI").action(), false, "add " .. index)
				helpers.assert_eq(row(rows, REMOVE).action(), false, "remove " .. index)
				helpers.assert_eq(#w.dialogs, 0)
				helpers.assert_eq(#w.alerts, 0)
				helpers.assert_eq(#w.entries, 2)
			end)
		end
	end)

	helpers.it("takes a canceled prompt for a cancel whatever was typed", function()
		world_lib.run(options(), function(w)
			package.loaded["core.ui.engine.dialog_util"].text_prompt = function(...)
				w.dialogs[#w.dialogs + 1] = select(1, ...)
				return "button.cancel", "button.ok"
			end
			helpers.assert_eq(add_row(world_lib.build(w), "OpenAI").action(), false)
			helpers.assert_eq(#w.dialogs, 1)
			helpers.assert_eq(#w.entries, 2)
		end)
	end)

	helpers.it("reads a confirmed prompt without text as empty", function()
		world_lib.run(options(), function(w)
			w.answers = { { swapped = nil }, "k", "m-new" }
			helpers.assert_eq(add_row(world_lib.build(w), "OpenAI").action(), true)
			helpers.assert_eq(w.entries[3].base_url, "")
		end)
		world_lib.run(options(), function(w)
			w.answers = { "https://api.openai.test/v1", { swapped = nil }, "m-new" }
			helpers.assert_eq(add_row(world_lib.build(w), "OpenAI").action(), false, "a remote provider needs a key")
			helpers.assert_eq(#w.entries, 2)
		end)
	end)
end)

helpers.describe("API panel probe requests", function()
	helpers.it("logs an accepted probe before it is sent, and one without its shared request", function()
		for _, case in ipairs({ { spec = { user_text = "ping" }, level = "info", sent = 1,
			text = "API test dispatched for 'openai/m-new' (model m-new)." },
			{ level = "error", sent = 0, text = "API test refused: shared test-request spec unavailable." } }) do
			world_lib.run(options(), function(w)
				w.answers = { "https://api.openai.test/v1", "k", "m-new" }
				w.alert_choice, w.spec = "first", case.spec
				add_row(world_lib.build(w), "OpenAI").action()
				w.checks[1].ok()
				helpers.assert_eq(world_lib.logged(w, case.level), case.text)
				helpers.assert_eq(#w.tests, case.sent)
			end)
		end
	end)

	helpers.it("logs a test of the active entry without its shared request", function()
		world_lib.run(options(), function(w)
			w.spec = nil
			helpers.assert_eq(row(world_lib.build(w), TEST).action(), false)
			helpers.assert_eq(world_lib.logged(w, "error"), "API test refused: shared test-request spec unavailable.")
		end)
	end)

	helpers.it("tells one verdict of a probe that answers and then raises", function()
		for _, answer in ipairs({ "ok", "fail" }) do
			world_lib.run(options(), function(w)
				package.loaded["ai.engine"].api_remote.test_request = function(_, _, on_ok, on_fail)
					if answer == "ok" then on_ok("hi", 5) else on_fail("refused", { message = "bad key" }) end
					error("probe exploded", 0)
				end
				helpers.assert_eq(row(world_lib.build(w), TEST).action(), false)
				helpers.assert_eq(#w.notices, 1)
				helpers.assert_eq(w.notices[1].level, answer == "ok" and "success" or "error")
			end)
		end
	end)

	helpers.it("settles a decisions probe that answers and then raises once", function()
		world_lib.run(options(), function(w)
			package.loaded["ai.engine"].api_remote.test_request = function(_, _, _, on_fail)
				on_fail("refused", { message = "bad key" })
				error("probe exploded", 0)
			end
			w.answers = { "https://jev.test/v1", "k", "jm2" }
			helpers.assert_eq(add_row(world_lib.build(w), "Jev").action(), false)
			helpers.assert_eq(#w.entries, 2)
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.warmups, { "api_add_entry_rollback" })
			helpers.assert_eq(#w.notices, 1)
		end)
	end)
end)

helpers.describe("API panel refused menu declarations", function()
	helpers.it("shows nothing when a needed template is refused", function()
		for _, case in ipairs({ { "llm_api_add_provider_group" }, { "llm_api_add_separator" },
			{ "llm_api_active_boundary", "", {} }, { "llm_api_system1_frame", "", {} } }) do
			world_lib.run(options(), function(w)
				local declared = w.manifest.template_rows
				w.manifest.template_rows = function(id, ...)
					if id == case[1] then return nil end
					return declared(id, ...)
				end
				local rows, title = world_lib.build(w)
				helpers.assert_eq(title, case[2], case[1])
				helpers.assert_eq(rows, case[3], case[1])
			end)
		end
	end)

	helpers.it("leaves out the active entry rows whose command is refused", function()
		world_lib.run(options(), function(w)
			w.manifest.command_row = function() return nil end
			w.ctx.collect = {}
			local rows, title = world_lib.build(w)
			helpers.assert_eq(title, "API — openai/m-a")
			helpers.assert_nil(row(rows, REMOVE .. " (openai/m-a)"))
			helpers.assert_type(row(rows, REMOVE .. " (jev/jm)"), "table")
			helpers.assert_nil(w.ctx.collect.remove_active)
			helpers.assert_nil(w.ctx.collect.test_active)
		end)
	end)

	helpers.it("renders the rows as the backend list", function()
		world_lib.run(options(), function(w)
			local lists = {}
			w.manifest.render_rows = function(rows, list)
				lists[#lists + 1] = list
				return rows
			end
			world_lib.build(w)
			helpers.assert_eq(lists, { "llm_backend" })
		end)
	end)
end)
