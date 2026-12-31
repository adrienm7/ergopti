--- tests/unit/ai/ui/menu/panels/test_agent_panel_diagnostics.lua

--- ==============================================================================
--- MODULE: AI Agent Menu Diagnostics
--- DESCRIPTION:
--- What the agent menu logs, under which component, and what it tells the user
--- when a choice, a dialog, a listing or a refresh does not go through.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.ui.agent_panel_fixture")

local with_panel, base_state, row_starting = fixture.with_panel, fixture.base_state, fixture.row_starting

--- Loads a fresh panel whose logger records "level component: text" lines.
--- @param state table Menu state.
--- @param body function Receives (build, world, lines, mgr).
local function recorded(state, body)
	with_panel(state, function(_, world)
		local lines = {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "warn", "error" }) do
			logger[level] = function(name, message, ...)
				if name ~= "menu_llm.agent_panel" then return end
				lines[#lines + 1] = level .. " " .. name .. ": " .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["ai.ui.menu.panels.save_notice"] = nil
		package.loaded["ai.ui.menu.panels.agent_panel"] = nil
		local Panel = require("ai.ui.menu.panels.agent_panel")
		local mgr = { apply_setting_transaction = function(options)
			if world.refuse_write then return false end
			state[options.key] = options.value
			return true
		end }
		local ctx = { state = state, settings_mgr = mgr }
		body(function() return Panel.build(ctx) end, world, lines, ctx)
	end)
end

local function row_of(build, icon, label)
	local system = row_starting(build().submenu, icon)
	return row_starting(system.menu, label)
end

local function local_first()
	local state = base_state()
	state.llm_agent_system1 = "local|a1"
	return state
end

helpers.describe("AI agent menu diagnostics", function()
	helpers.it("reports a refused setting under the panel", function()
		recorded(base_state(), function(build, world, lines)
			world.refuse_write = true
			local notices = {}
			package.loaded["core.ui.engine.notifications"].notify = function(...) notices[#notices + 1] = { ... }; return true end
			helpers.assert_eq(row_of(build, "🧠", "Cerebras").fn(), false)
			helpers.assert_eq(notices, { { world.i18n.get("common.error_title"),
				world.i18n.get("dialog.bulk_toggle.save_failed"), "error" } }, "the user is told")
			helpers.assert_eq(lines, { "warn menu_llm.agent_panel: Agent setting 'llm_agent_system2' was not applied." })
		end)
	end)

	helpers.it("reports the automatic mode refused without System 1, with its notice", function()
		recorded(base_state(), function(build, world, lines)
			local mode = row_starting(build().submenu, "Mode")
			local shown
			package.loaded["core.ui.ui.tooltip"].show = function(...) shown = table.pack(...); return true end
			helpers.assert_eq(row_starting(mode.menu, "Automatic").fn(), false)
			helpers.assert_eq(lines,
				{ "info menu_llm.agent_panel: Automatic mode refused from the menu: System 1 is not chosen." })
			helpers.assert_eq({ shown.n, shown[2], shown[3] }, { 3, true, true })
			helpers.assert_eq(shown[1], world.i18n.get("llm.agent.no_system1"))
			package.loaded["core.ui.ui.tooltip"] = {}
			helpers.assert_eq(row_starting(mode.menu, "Automatic").fn(), false)
		end)
	end)

	helpers.it("asks for a model with both buttons and reports a failing dialog or a bad name", function()
		recorded(base_state(), function(build, world, lines)
			local seen
			local dialog = package.loaded["core.ui.engine.dialog_util"]
			dialog.text_prompt = function(_, _, default, ok_label, cancel_label)
				seen = { default, ok_label, cancel_label }
				error("dialog boom", 0)
			end
			helpers.assert_eq(row_of(build, "🧠", "Model").fn(), false)
			helpers.assert_eq(seen, { "", world.i18n.get("button.ok"), world.i18n.get("common.cancel") })
			dialog.text_prompt = function(_, _, _, ok_label) return ok_label, "a|b" end
			helpers.assert_eq(row_of(build, "🧠", "Model").fn(), false)
			helpers.assert_eq(lines, { "error menu_llm.agent_panel: Agent model dialog raised: dialog boom.",
				"warn menu_llm.agent_panel: Agent model refused: 'a|b' is not a model name." })
		end)
	end)

	helpers.it("reports a raising listing, redraw and Shortcuts refresh", function()
		recorded(local_first(), function(build, world, lines, ctx)
			local Runner = require("ai.engine.agent.runner")
			local asked
			Runner.refresh_tools = function(...) asked = table.pack(...); error("tools boom", 0) end
			package.loaded["ai.engine.api.ollama"].refresh_local_models = function() error("list boom", 0) end
			build()
			helpers.assert_eq({ asked.n, asked[1] }, { 2, false })
			helpers.assert_eq(lines, { "error menu_llm.agent_panel: Shortcuts refresh raised: tools boom.",
				"error menu_llm.agent_panel: Local model listing raised: list boom." })
			package.loaded["ai.engine.api.ollama"].refresh_local_models = function(done) world.listing_done = done end
			Runner.refresh_tools = function() end
			ctx.update_menu = function() error("redraw boom", 0) end
			build()
			world.listed = { a1 = true }
			world.listing_done(true)
			helpers.assert_eq(lines[3],
				"error menu_llm.agent_panel: Menu refresh after a local model listing raised: redraw boom.")
			helpers.assert_eq(#lines, 3)
		end)
	end)

	helpers.it("stays quiet when a listing, redraw and refresh all go through", function()
		recorded(local_first(), function(build, world, lines, ctx)
			ctx.update_menu = function() end
			build()
			world.listed = { a1 = true }
			world.listing_done(true)
			helpers.assert_eq(lines, {})
		end)
	end)
end)

helpers.describe("AI agent menu diagnostics, part 2", function()
	helpers.it("names the notice that could not be shown", function()
		recorded(base_state(), function(build, world)
			world.refuse_write = true
			local reports = {}
			package.loaded["core.logger.engine.logger"].callback = function(name, label) reports[#reports + 1] = { name, label } end
			helpers.assert_eq(row_of(build, "🧠", "Cerebras").fn(), false)
			helpers.assert_eq(reports, { { "menu_llm.save_notice", "Notice of a choice that was not saved" } })
		end)
	end)

	helpers.it("warns about nothing once the server says the model is installed", function()
		recorded(base_state(), function(build, world, lines)
			helpers.assert_eq(row_of(build, "🧠", "Local").fn(), true)
			world.verifications[1].on_result(true)
			helpers.assert_eq(lines, {})
		end)
	end)

	helpers.it("lets go of a menu state it recorded a choice for", function()
		local kept = setmetatable({}, { __mode = "v" })
		recorded(base_state(), function(_, _, _, ctx)
			local state = base_state()
			ctx.state, kept[1] = state, state
			local Panel = require("ai.ui.menu.panels.agent_panel")
			local row = row_starting(row_starting(Panel.build(ctx).submenu, "🧠").menu, "Cerebras")
			ctx.settings_mgr.apply_setting_transaction = function() return true end
			helpers.assert_eq(row.fn(), true)
			ctx.state, row = base_state(), nil
		end)
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_eq(kept[1], nil)
	end)
end)
