--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_enable.lua

--- ==============================================================================
--- MODULE: Engine Runtime, Enabling The AI
--- DESCRIPTION:
--- What the enable admission reads and commits, and what a refused enable
--- offers instead.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.runtime_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local with_engine, BACKEND, ENABLED = World.with_engine, World.BACKEND, World.ENABLED
local CLOSINGS = Core.CLOSINGS

helpers.describe("engine runtime: enabling", function()
	helpers.it("asks the admission owner only when nothing else holds the engine", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.enable(), true, "already on")
			helpers.assert_eq(world.admissions, 0)
		end)
		with_engine({ enabled = false }, function(world)
			local function refresh() end
			helpers.assert_eq(world.engine.enable(refresh), false, "not dispatched")
			helpers.assert_eq(world.admissions, 1)
			helpers.assert_eq(world.context.changed, refresh)
			world.dispatched = true
			helpers.assert_eq(world.engine.enable(), true)
			world.admission_pending = true
			helpers.assert_eq(world.engine.enable(), false, "one probe at a time")
			helpers.assert_eq(world.admissions, 2)
			world.on_enable = function(context) context.commit("source"); return false end
			world.admission_pending = false
			helpers.assert_eq(world.engine.enable(), true, "enabled while the dialog was open")
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.dispatched = true
				close(world)
				helpers.assert_eq(world.engine.enable(), false, "case " .. index)
				helpers.assert_eq(world.admissions, 0)
			end)
		end
	end)

	helpers.it("gives it a snapshot of the source it admits", function()
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			local snapshot = world.context.snapshot()
			helpers.assert_eq(snapshot.backend, "ollama")
			helpers.assert_eq(snapshot.model, "m1")
			helpers.assert_eq(snapshot.origin, "http://ollama")
			helpers.assert_eq(snapshot.enabled, false)
			helpers.assert_eq(snapshot.paused, false)
			helpers.assert_eq(snapshot.blocked, false)
			helpers.assert_eq(snapshot.source.status, "ok")
			local generation = snapshot.generation
			helpers.assert_eq(generation, world.preferences.generation() + world.engine.streaming_revision())
			world.preferences.set("llm.trigger.debounce_ms", 700)
			helpers.assert_eq(world.context.snapshot().generation, generation + 1)
			world.model = "m2"
			helpers.assert_eq(world.context.snapshot().blocked, true, "the profiles run another model")
			world.model = "m1"
			world.preferences.admit = function() return false end
			helpers.assert_eq(world.context.snapshot().blocked, true, "the preferences refuse writes")
			world.preferences.admit = function() return true end
			world.preferences.set(ENABLED, true)
			helpers.assert_eq(world.context.snapshot().blocked, true, "the file already says enabled")
		end)
		with_engine({ enabled = false, prefs = { [BACKEND] = "api" } }, function(world)
			world.engine.enable()
			world.model = "m2"
			helpers.assert_eq(world.context.snapshot().blocked, false, "the API does not depend on the local model")
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.engine.enable()
				close(world)
				helpers.assert_eq(world.context.snapshot().blocked, true, "case " .. index)
			end)
		end
	end)
end)

helpers.describe("engine runtime: enabling, part 2", function()
	helpers.it("a cancellation retires the probe first, and stops if it cannot", function()
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			world.admission_cancel = false
			helpers.assert_eq(world.engine.cancel(), false)
			helpers.assert_eq(world.admission_cancels, 1)
			helpers.assert_nil(world.resets, "the typing buffer is kept")
			world.admission_cancel = true
			world.engine.cancel()
			helpers.assert_eq(world.resets, 1)
		end)
	end)

	helpers.it("commits through the profiles, then warms the model", function()
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			helpers.assert_eq(world.context.commit("source"), true)
			helpers.assert_eq(world.enabled_with.source, "source")
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(table.concat(world.warmups, "|"), "enable")
			helpers.assert_eq(world.enabled_with.admit(), false, "the write's admission ends with it")
		end)
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			world.on_enable_write = function() world.admitted = world.enabled_with.admit() end
			world.enable_result = false
			helpers.assert_eq(world.context.commit("source"), false)
			helpers.assert_eq(world.admitted, true)
			helpers.assert_eq(world.engine.is_enabled(), false)
			helpers.assert_eq(#world.warmups, 0)
			helpers.assert_true(world.logged("error: Prediction engine enable was not persisted"))
		end)
		local interruptions = { CLOSINGS[1], CLOSINGS[2], function(world) world.engine.stop_runtime() end,
			function(world) world.engine.cancel() end }
		for index, interrupt in ipairs(interruptions) do
			with_engine({ enabled = false }, function(world)
				world.engine.enable()
				world.on_enable_write = function() interrupt(world); world.admitted = world.enabled_with.admit() end
				helpers.assert_eq(world.context.commit("source"), false, "case " .. index)
				helpers.assert_eq(world.admitted, false, "case " .. index)
				helpers.assert_eq(world.engine.is_enabled(), false)
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.engine.enable()
				close(world)
				helpers.assert_eq(world.context.commit("source"), false, "case " .. index)
				helpers.assert_nil(world.enabled_with, "nothing is written")
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			world.profiles.enable = nil
			helpers.assert_eq(world.context.commit("source"), false)
		end)
	end)
end)

helpers.describe("engine runtime: a refused enable offers what answers", function()
	helpers.it("lists the discovered server with its model and address", function()
		with_engine({ enabled = false }, function(world)
			helpers.assert_nil(world.refuse())
			local show = world.shows[1]
			helpers.assert_eq(show.origin, "http://ollama")
			helpers.assert_eq(#show.replacements, 1, "a server without a verdict is not offered")
			helpers.assert_eq(show.replacements[1].label, "use LM Studio typed host(http://127.0.0.1:1234/v1) ")
			helpers.assert_eq(show.replacements[1].value.id, "lm")
			helpers.assert_eq(show.replacements[1].value.model, "typed")
			helpers.assert_eq(show.replacements[1].value.receipt, "lm-receipt")
			helpers.assert_nil(show.note)
			helpers.assert_eq(world.loopback_asked, "http://ollama")
			helpers.assert_eq(world.owners, 0, "a remote Ollama is never repaired here")
		end)
	end)

	helpers.it("offers nothing from a stale, moving or incomplete view", function()
		for name, value in pairs({ stale = true, sweeping = true, source_changed = true, no_receipt = true, view_changed = true,
			verdict = { status = "down", models = { "typed" }, base_url = "u" }, server_list = {} }) do
			with_engine({ enabled = false }, function(world)
				world[name] = value
				world.refuse()
				helpers.assert_eq(#world.shows[1].replacements, 0, name)
			end)
		end
		for _, verdict in ipairs({ { status = "up", base_url = "u" }, { status = "up", models = {}, base_url = "u" } }) do
			with_engine({ enabled = false }, function(world)
				world.verdict = verdict
				world.refuse()
				helpers.assert_eq(#world.shows[1].replacements, 0)
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.loopback = true
			world.refuse(nil, true)
			helpers.assert_eq(#world.shows[1].replacements, 0, "only a cleanup is left")
			helpers.assert_eq(world.owners, 0)
		end)
	end)
end)

helpers.describe("engine runtime: a refused enable offers what answers, part 2", function()
	helpers.it("offers to start an installed Ollama or to download a missing one", function()
		local cases = {
			{ status = "installed", label = "<ollama.runtime_start>" },
			{ status = "missing", label = "<ollama.offer_download>", note = "<ollama.offer_body>" },
			{ status = "broken" },
		}
		for _, case in ipairs(cases) do
			with_engine({ enabled = false }, function(world)
				world.stale, world.loopback, world.resolved = true, true, { status = case.status }
				world.refuse()
				local show = world.shows[1]
				helpers.assert_eq(#show.replacements, case.label and 1 or 0, case.status)
				if case.label then helpers.assert_eq(show.replacements[1].label, case.label) end
				helpers.assert_eq(show.note, case.note)
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.loopback, world.resolved = true, { status = "installed" }
			world.refuse()
			helpers.assert_eq(#world.shows[1].replacements, 2, "after the discovered server")
			helpers.assert_eq(world.shows[1].replacements[2].label, "<ollama.runtime_start>")
			world.source_changed = true
			world.refuse()
			helpers.assert_eq(world.owners, 1, "a changed source resolves nothing")
			helpers.assert_eq(#world.shows[2].replacements, 0)
		end)
		for index, resolve in ipairs({ function(world) world.source_changed = true end, function() error("no tool") end,
			function(world) world.resolved = "text" end }) do
			with_engine({ enabled = false }, function(world)
				world.stale, world.loopback, world.resolved = true, true, { status = "installed" }
				world.on_resolve = function() resolve(world) end
				world.refuse()
				helpers.assert_eq(#world.shows[1].replacements, 0, "case " .. index)
			end)
		end
	end)

	helpers.it("a runtime that cannot be built is told in the dialog", function()
		for index, build in ipairs({ function() error("no namespace") end, function() return nil, "no namespace" end }) do
			with_engine({ enabled = false }, function(world)
				world.stale, world.loopback, world.on_new = true, true, build
				world.refuse()
				helpers.assert_eq(#world.shows[1].replacements, 0)
				helpers.assert_eq(world.shows[1].note, "<ollama.runtime_repair_failed>", "case " .. index)
				helpers.assert_true(world.logged("error: Local Ollama runtime construction refused", "no namespace"))
				world.on_new = nil
				world.refuse()
				helpers.assert_eq(world.owners, 2, "and is tried again")
				world.refuse()
				helpers.assert_eq(world.owners, 2, "then kept")
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine({ enabled = false }, function(world)
				world.stale, world.loopback, world.resolved = true, true, { status = "installed" }
				world.on_new = function()
					world.on_new = nil
					close(world)
					return { controller = world.controller, resolve = function() return world.resolved end }
				end
				world.refuse()
				helpers.assert_eq(#world.shows[1].replacements, 0, "case " .. index)
				helpers.assert_eq(world.logged("construction refused"), false)
				helpers.assert_eq(world.engine.runtime_pending(), false, "the late owner is not adopted")
			end)
		end
	end)
end)

helpers.describe("engine runtime: a refused enable offers what answers, part 3", function()
	helpers.it("passes a retry on, and survives a dialog that fails", function()
		with_engine({ enabled = false }, function(world)
			world.on_show = function() return true, true end
			helpers.assert_eq(world.refuse(), "retry")
			world.on_show = function() return true, "yes" end
			helpers.assert_nil(world.refuse())
			world.on_show = function() error("no dialog host") end
			helpers.assert_nil(world.refuse())
			helpers.assert_true(world.logged("error: The local AI refusal dialog failed", "no dialog host"))
		end)
	end)
end)

helpers.describe("engine runtime: a refused enable offers what answers, part 4", function()
	helpers.it("the dialog's own focus reset keeps the admission, once and only once", function()
		with_engine({ enabled = false }, function(world)
			world.dispatched = true
			local steps = {}
			world.on_show = function(_, observer)
				steps[1] = observer("before", { ok = true })
				local before = world.context.snapshot().generation
				world.engine.cancel()
				steps[2] = world.context.snapshot().generation - before
				world.engine.cancel()
				steps[3] = world.context.snapshot().generation - before
				steps[4] = observer("after", { ok = true })
				world.engine.cancel()
				steps[5] = world.context.snapshot().generation - before
				steps[6] = observer("other")
				return true
			end
			world.refuse()
			helpers.assert_eq(steps[1], true)
			helpers.assert_eq(steps[2], 0, "the bracketed reset is not a cancellation")
			helpers.assert_eq(steps[3], 1, "a second one is")
			helpers.assert_eq(steps[4], true)
			helpers.assert_eq(steps[5], 2, "nor is one after the dialog")
			helpers.assert_eq(steps[6], true)
		end)
		with_engine({ enabled = false }, function(world)
			local verdicts = {}
			world.on_show = function(_, observer)
				verdicts[1] = observer("before", nil)
				verdicts[2] = observer("before", { ok = false })
				local before = world.context.snapshot().generation
				world.engine.cancel()
				verdicts[3] = world.context.snapshot().generation - before
				observer("before", { ok = true })
				verdicts[4] = observer("after", { ok = false })
				verdicts[5] = observer("after", nil)
				observer("before", { ok = true })
				verdicts[6] = observer("refused", { ok = true })
				before = world.context.snapshot().generation
				world.engine.cancel()
				verdicts[7] = world.context.snapshot().generation - before
				world.source_changed = true
				verdicts[8] = observer("before", { ok = true })
				verdicts[9] = observer("after", { ok = true })
				return true
			end
			world.refuse()
			for index, expected in ipairs({ false, false, 1, false, false, false, 1, false, false }) do
				helpers.assert_eq(verdicts[index], expected, "step " .. index)
			end
		end)
		with_engine({ enabled = false }, function(world)
			world.on_show = function(_, observer)
				observer("before", { ok = true })
				world.source_changed = true
				local before = world.context.snapshot().generation
				world.engine.cancel()
				world.moved = world.context.snapshot().generation - before
				return true
			end
			world.refuse()
			helpers.assert_eq(world.moved, 1, "a changed source has nothing to keep")
			world.source_changed = false
			world.on_show = function(_, observer) observer("before", { ok = true }); return true end
			world.refuse()
			local before = world.context.snapshot().generation
			world.engine.cancel()
			helpers.assert_eq(world.context.snapshot().generation - before, 1, "a closed dialog keeps nothing")
		end)
	end)
end)
