--- tests/unit/ai/ui/test_local_server_rows_outcomes.lua

--- ==============================================================================
--- MODULE: Local Server Rows Outcomes
--- DESCRIPTION:
--- Drives ai/ui/menu/local_server_rows.lua with a fake server registry, entry
--- store, dialogs and engine, and checks which actions stay live, what each one
--- writes, when a sweep starts and when the menu redraws.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.local_server_rows_world")
local with_world = World.with_world
local activate = World.activate
local live = World.live

local inert = {
	["the AI is off"] = function(w) w.enabled = false end,
	["the AI switch cannot be read"] = function(w) w.llm.is_enabled = nil end,
	["the AI switch raises"] = function(w) w.llm.is_enabled = function() error("x") end end,
	["the AI switch is only truthy"] = function(w) w.enabled = "yes" end,
	["there is no context"] = function(w) w.context = false end,
	["the pause reader is missing"] = function(w) w.context = {} end,
	["the pause is untyped"] = function(w) w.paused = "no" end,
	["the engine has no scope check"] = function(w) w.llm.can_configure_local_servers = nil end,
	["the scope is refused"] = function(w) w.scope = false end,
	["the scope is only truthy"] = function(w) w.scope = 1 end,
	["the scope check raises"] = function(w) w.llm.can_configure_local_servers = function() error("x") end end,
	["the pause holds the verdicts"] = function(w) w.held = true end,
	["the page is stale"] = function(w) w.context.page_current = function() return false end end,
	["the page probe raises"] = function(w) w.context.page_current = function() error("gone") end end,
	["the page probe is only truthy"] = function(w) w.context.page_current = function() return 1 end end,
	["the page is retired by the pause read"] = function(w)
		local owned = true
		w.context.page_current = function() return owned end
		w.context.is_paused = function() owned = false; return false end
	end,
	["the page is retired by the scope check"] = function(w)
		local owned = true
		w.context.page_current = function() return owned end
		w.llm.can_configure_local_servers = function() owned = false; return true end
	end,
}

local unselected = {
	["no entry source could be captured"] = function(w) w.source = nil end,
	["the source moved on"] = function(w) w.source_current = false end,
	["no entry is active"] = function(w) w.active = nil end,
	["another entry is active"] = function(w) activate(w, "other") end,
	["another model is active"] = function(w) activate(w, "saved_lm", "m2") end,
}

helpers.describe("local server rows: when the actions are live", function()
	helpers.it("are live with the AI on, a readable pause and an owning scope", function()
		with_world(function(world)
			local page = world.page()
			helpers.assert_true(live(page))
			helpers.assert_type(page.rows[1].run, "function")
			helpers.assert_eq(page.rows[1].name, "LM Studio/m1")
		end)
	end)

	helpers.it("stay live while paused", function()
		with_world(function(world)
			world.paused = true
			helpers.assert_true(live(world.page()))
		end)
	end)

	for name, arrange in pairs(inert) do
		helpers.it("are inert when " .. name, function()
			with_world(function(world)
				world.stale = true
				arrange(world)
				local context = world.context
				if context == false then context = nil; world.context = nil end
				local page = world.page(context)
				helpers.assert_eq(live(page), false)
				helpers.assert_nil(page.rows[1].run)
				if not world.held then helpers.assert_eq(#world.rescans, 0, "an inert view sweeps nothing") end
			end)
		end)
	end

	helpers.it("are live for a page that is still current", function()
		with_world(function(world)
			world.context.page_current = function() return true end
			helpers.assert_true(live(world.page()))
		end)
	end)
end)

helpers.describe("local server rows: sweeps", function()
	helpers.it("sweeps stale verdicts when the view is built, and only then", function()
		with_world(function(world)
			world.page()
			helpers.assert_eq(#world.rescans, 0)
			world.stale = true
			world.page()
			helpers.assert_eq(#world.rescans, 1)
			local admit = world.rescans[1].admit
			helpers.assert_eq(admit(), true)
			world.enabled = false
			helpers.assert_eq(admit(), false, "a switch turned off mid-sweep publishes nothing")
			world.enabled, world.paused = true, true
			helpers.assert_eq(admit(), false)
			world.paused = false
			world.rescans[1].done(false)
			helpers.assert_eq(world.redraws, 0)
			world.rescans[1].done(true)
			helpers.assert_eq(world.redraws, 1)
		end)
	end)

	helpers.it("waits for the resume to sweep stale verdicts", function()
		with_world(function(world)
			world.stale, world.paused = true, true
			world.page()
			helpers.assert_eq(#world.rescans, 0)
		end)
	end)

	helpers.it("runs an asked rescan when not paused", function()
		with_world(function(world)
			local started = world.page().tool("rescan").run()
			helpers.assert_eq(started, "sweep-started")
			helpers.assert_eq(#world.rescans, 1)
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

	for _, case in ipairs({ "sent", "undelivered", "raising" }) do
		helpers.it("refuses an asked rescan while paused and says so (" .. case .. " notice)", function()
			with_world(function(world)
				world.paused = true
				if case == "undelivered" then world.sent = false end
				if case == "raising" then world.notice_raises = true end
				helpers.assert_eq(world.page().tool("rescan").run(), false)
				helpers.assert_eq(#world.rescans, 0)
				helpers.assert_eq(#world.warnings, case == "sent" and 1 or 2)
				if case ~= "raising" then
					helpers.assert_eq(world.notices[1].message, "notify.paused_refused")
					helpers.assert_eq(world.notices[1].options.title, "menu.llm.local_servers.header")
					helpers.assert_eq(world.notices[1].options.level, "warning")
				end
			end)
		end)
	end
end)

helpers.describe("local server rows: selecting a model (1/2)", function()
	helpers.it("saves the model, selects the api backend, redraws and sweeps again", function()
		with_world(function(world)
			activate(world)
			local result = world.page().rows[1].run()
			helpers.assert_eq(world.applied, { { id = "lm", fields = { model = "m1" } } })
			helpers.assert_eq(world.backends, { { "api", true } })
			helpers.assert_eq(result.selected, true)
			helpers.assert_eq(world.redraws, 1)
			helpers.assert_eq(#world.rescans, 1)
			helpers.assert_eq(#world.warnings, 0)
		end)
	end)

	for name, arrange in pairs(unselected) do
		helpers.it("keeps the previous backend when " .. name, function()
			with_world(function(world)
				activate(world)
				arrange(world)
				local result = world.page().rows[1].run()
				helpers.assert_eq(result.selected, false)
				helpers.assert_eq(#world.backends, 0)
				helpers.assert_eq(#world.warnings, 1)
				helpers.assert_eq(world.redraws, 1, "the saved entry still shows")
			end)
		end)
	end

	helpers.it("reports a backend selection the engine refused", function()
		for _, answer in ipairs({ false, "yes" }) do
			with_world(function(world)
				activate(world)
				world.selected = answer
				helpers.assert_eq(world.page().rows[1].run().selected, false)
				helpers.assert_eq(#world.warnings, 1)
			end)
		end
	end)

	helpers.it("hands the engine a selection check that follows the live owners", function()
		with_world(function(world)
			activate(world)
			world.page().rows[1].run()
			helpers.assert_eq(world.selection_current(), true)
			world.scope = false
			helpers.assert_eq(world.selection_current(), false)
		end)
	end)

	helpers.it("changes nothing when the registry refuses the write", function()
		with_world(function(world)
			activate(world)
			world.apply_refused = true
			helpers.assert_eq(world.page().rows[1].run(), false)
			helpers.assert_eq(world.redraws, 0)
			helpers.assert_eq(#world.backends, 0)
			helpers.assert_eq(#world.rescans, 0)
		end)
	end)

	helpers.it("does not sweep after a save while paused", function()
		with_world(function(world)
			activate(world)
			local page = world.page()
			world.paused = true
			helpers.assert_eq(page.rows[1].run().saved, true)
			helpers.assert_eq(world.redraws, 1)
			helpers.assert_eq(#world.rescans, 0)
		end)
	end)
end)

helpers.describe("local server rows: selecting a model (2/2)", function()
	helpers.it("writes nothing once the scope is gone", function()
		with_world(function(world)
			local page = world.page()
			world.scope = false
			helpers.assert_eq(page.rows[1].run(), false)
			helpers.assert_eq(#world.applied, 0)
		end)
	end)

	helpers.it("works without a redraw callback", function()
		with_world(function(world)
			activate(world)
			local rows = world.module.page_rows(world.llm, world.dialogs, nil, world.context)
			helpers.assert_eq(rows[1].run().selected, true)
		end)
	end)
end)

helpers.describe("local server rows: address and key prompts (1/2)", function()
	helpers.it("asks for the address showing the stored one in clear text", function()
		with_world(function(world)
			world.answer = "http://new:1/v1"
			local result = world.page().action("address").run()
			helpers.assert_eq(world.prompts[1], { title = "menu.llm.local_servers.header",
				text = "address of LM Studio at http://127.0.0.1:1234/v1", initial = "http://stored/lm", hidden = false })
			helpers.assert_eq(world.applied, { { id = "lm", fields = { base_url = "http://new:1/v1" } } })
			helpers.assert_eq(result.saved, true)
			helpers.assert_nil(result.selected, "an address change selects nothing")
			helpers.assert_eq(#world.backends, 0)
		end)
	end)

	helpers.it("asks for the key hidden and prefills nothing", function()
		with_world(function(world)
			world.answer = "secret"
			world.page().action("set_key").run()
			helpers.assert_eq(world.prompts[1].text, "key of LM Studio at http://127.0.0.1:1234/v1")
			helpers.assert_eq(world.prompts[1].initial, "")
			helpers.assert_eq(world.prompts[1].hidden, true)
			helpers.assert_eq(world.applied, { { id = "lm", fields = { token = "secret" } } })
		end)
	end)

	helpers.it("reaches another server's address from the tools", function()
		with_world(function(world)
			world.answer = "http://new:2/v1"
			world.page().tool("address_2").run()
			helpers.assert_eq(world.prompts[1].text, "address of vLLM at http://127.0.0.1:8000/v1")
			helpers.assert_eq(world.applied[1].id, "vl")
		end)
	end)

	helpers.it("refuses an address that is none and names the default", function()
		with_world(function(world)
			world.answer = "nonsense"
			helpers.assert_eq(world.page().action("address").run(), false)
			helpers.assert_eq(world.errors, { { "bad address, example http://127.0.0.1:1234/v1", "LM Studio" } })
			helpers.assert_eq(#world.applied, 0)
		end)
	end)

	helpers.it("accepts any text as a key", function()
		with_world(function(world)
			world.answer = "nonsense"
			world.page().action("set_key").run()
			helpers.assert_eq(#world.errors, 0)
			helpers.assert_eq(world.applied[1].fields.token, "nonsense")
		end)
	end)

	helpers.it("writes nothing when the prompt is cancelled", function()
		with_world(function(world)
			helpers.assert_eq(world.page().action("set_key").run(), false)
			helpers.assert_eq(#world.applied, 0)
		end)
	end)

	helpers.it("opens no prompt for a stale receipt or a lost scope", function()
		for _, case in ipairs({ "current", "scope" }) do
			with_world(function(world)
				local page = world.page()
				world[case] = false
				world.answer = "x"
				helpers.assert_eq(page.action("set_key").run(), false, case)
				helpers.assert_eq(#world.prompts, 0, case)
			end)
		end
	end)
end)

helpers.describe("local server rows: address and key prompts (2/2)", function()
	helpers.it("rechecks the scope after the blocking dialog", function()
		with_world(function(world)
			world.answer = "bad"
			world.on_prompt = function() world.scope = false end
			helpers.assert_eq(world.page().action("address").run(), false)
			helpers.assert_eq(#world.errors, 0)
			helpers.assert_eq(#world.applied, 0)
		end)
	end)
end)

helpers.describe("local server rows: the menu projection", function()
	helpers.it("names the active entry by its id and checks its model", function()
		with_world(function(world)
			world.llm.get_backend = function() return "api" end
			activate(world, "entry_lm")
			local rows = world.module.rows(world.llm, world.dialogs, nil, world.context)
			local server
			for _, row in ipairs(rows) do if row.items then server = row; break end end
			helpers.assert_eq(server.checked, true)
			helpers.assert_eq(server.items[1].checked, true)
			activate(world, "entry_vl")
			rows = world.module.rows(world.llm, world.dialogs, nil, world.context)
			for _, row in ipairs(rows) do if row.items then server = row; break end end
			helpers.assert_eq(server.checked, false)
		end)
	end)
end)
