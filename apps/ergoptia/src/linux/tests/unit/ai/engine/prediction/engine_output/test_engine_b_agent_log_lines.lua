--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_agent_log_lines.lua

--- ==============================================================================
--- MODULE: Engine Agent, What The Log Records
--- DESCRIPTION:
--- A manual agent request leaves a line at each step and at each way it ends:
--- what was sent (sizes only), what the user accepted, and why nothing came.
--- None of them carries the user's text.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.agent_world")
local with_engine, MAIL = World.with_engine, World.MAIL

helpers.describe("engine agent: what the log records", function()
	helpers.it("sizes what it sends, then names the accepted action and its end", function()
		with_engine(nil, function(world)
			world.engine.agent_selection()
			helpers.assert_true(world.logged("info: Sending agent request (source=selection, backend=b2, model=smart, "
				.. #world.selection .. " byte(s), 2 tool(s))."))
			world.system2.chats[1].on_done(MAIL)
			world.engine.accept(1)
			helpers.assert_true(world.logged("info: Agent action accepted: mail."))
			world.runs[1].on_done(true)
			helpers.assert_true(world.logged("info: Agent mail action done."))
			helpers.assert_eq(world.logged(world.selection), false)
		end)
	end)

	helpers.it("says why a request ended without an offer", function()
		local cases = {
			{ line = "info: Agent answer ignored: a newer action or an edit superseded it.",
				act = function(world) world.engine.dismiss(); world.system2.chats[1].on_done(MAIL) end },
			{ line = "was paused while it ran.",
				act = function(world) world.paused = true; world.system2.chats[1].on_done(MAIL) end },
		}
		for _, case in ipairs(cases) do
			with_engine(nil, function(world)
				world.engine.agent_selection()
				case.act(world)
				helpers.assert_true(world.logged(case.line), case.line)
				helpers.assert_eq(#world.engine.get_suggestions(), 0)
			end)
		end
	end)

	helpers.it("says why a selection or a command started nothing", function()
		with_engine(nil, function(world)
			world.selection = "  "
			world.engine.agent_selection()
			helpers.assert_true(world.logged("info: Agent selection refused: nothing is selected."))
		end)
		with_engine(nil, function(world)
			world.command = "   "
			-- The answer, not the call's own return: the dialog may answer later.
			world.engine.agent_command()
			helpers.assert_true(world.logged("info: Agent command cancelled: nothing was typed."))
			helpers.assert_eq(#world.system2.chats, 0)
		end)
		with_engine(nil, function(world)
			world.private, world.command = true, "Appelle Paul"
			helpers.assert_eq(world.engine.agent_selection(), false)
			helpers.assert_eq(world.engine.agent_command(), false)
			helpers.assert_true(world.logged("debug: Agent selection suppressed: secure field or excluded context."))
			helpers.assert_true(world.logged("debug: Agent command suppressed: secure field or excluded context."))
			helpers.assert_eq({ #world.reads, #world.dialogs, #world.system2.chats }, { 0, 0, 0 })
		end)
	end)

	helpers.it("a toggle after the engine closed or during a settings change changes nothing", function()
		for _, finish in ipairs({
			function(world) world.engine.shutdown_runtime() end,
			function(world) world.engine.acquire_configuration({ pending = function() return false end }) end,
		}) do
			with_engine(nil, function(world)
				finish(world)
				local reads = world.mode_reads
				helpers.assert_eq(world.engine.toggle_agent_auto(), false)
				helpers.assert_eq({ world.modes_set, world.notices, world.mode_reads }, { {}, {}, reads })
			end)
		end
	end)
end)
