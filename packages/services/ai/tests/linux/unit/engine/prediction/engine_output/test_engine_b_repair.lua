--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_repair.lua

--- ==============================================================================
--- MODULE: Engine Runtime, Repair And Replacement
--- DESCRIPTION:
--- The repair or the replacement server chosen in the refusal dialog, and
--- switching the AI off.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.runtime_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local rewriting, with_engine, BACKEND, MODEL, ENABLED = World.rewriting, World.with_engine, World.BACKEND, World.MODEL, World.ENABLED
local CLOSINGS, settled_owner = Core.CLOSINGS, Core.settled_owner

helpers.describe("engine runtime: the repair chosen in the dialog", function()
	helpers.it("starts the managed runtime and refreshes the menu when it runs", function()
		with_engine({ enabled = false }, function(world)
			local changes = 0
			helpers.assert_nil(world.start_repair(function() changes = changes + 1 end))
			helpers.assert_eq(#world.starts, 1)
			local start = world.starts[1]
			helpers.assert_eq(start.self, world.controller)
			helpers.assert_eq(start.handle, world.handle)
			helpers.assert_eq(start.action, "start")
			helpers.assert_eq(start.explicit, true)
			helpers.assert_eq(world.admission_cancels, 1, "the refused probe is retired first")
			start.on_done("text")
			start.on_done({ ok = false })
			helpers.assert_eq(changes, 0)
			start.on_done({ ok = true })
			helpers.assert_eq(changes, 1)
			world.request.observer({ ok = true })
			helpers.assert_eq(world.repairs[1].ok, true)
			helpers.assert_eq(#world.sent, 0, "a success needs no notice")
			helpers.assert_eq(changes, 1)
			world.start_repair()
			world.starts[2].on_done({ ok = true })
		end)
		with_engine({ enabled = false }, function(world)
			world.loopback, world.stale, world.resolved = true, true, { status = "missing" }
			world.on_show = function(replacements) return true, false, replacements[1].value end
			world.refuse()
			helpers.assert_eq(world.starts[1].action, "download")
		end)
	end)

	helpers.it("a failure is told once, with its class, and the menu is redrawn", function()
		with_engine({ enabled = false }, function(world)
			local changes = 0
			world.start_repair(function() changes = changes + 1 end)
			local result = { ok = false, error = "disk_full", install_failure = "disk" }
			world.request.observer(result)
			helpers.assert_eq(world.noticed, result)
			helpers.assert_eq(changes, 1)
			helpers.assert_eq(#world.sent, 1)
			helpers.assert_eq(world.sent[1].text, "<ollama.failed>")
			helpers.assert_eq(world.sent[1].title, "<ollama.fail_title>")
			helpers.assert_eq(world.sent[1].level, "error")
			helpers.assert_true(world.logged("error: Local Ollama repair refused", "disk_full", "install class disk: disk"))
			helpers.assert_eq(world.diagnosed, world.handle)
			helpers.assert_eq(world.logged("after its source changed"), false)
			helpers.assert_eq(world.logged("was not delivered"), false)
			world.diagnostic, world.sent_result, world.notice_level = false, false, "info"
			world.request.observer(result)
			helpers.assert_true(world.logged("info: Local Ollama repair refused"))
			helpers.assert_true(world.logged("after its source changed"))
			helpers.assert_true(world.logged("warn: The local Ollama failure notice was not delivered."))
			for _, quiet in ipairs({ { ok = false, error = "runtime_cancelled" }, "text", { ok = nil } }) do
				world.request.observer(quiet)
			end
			helpers.assert_eq(#world.sent, 2, "a cancelled repair is no failure")
			helpers.assert_eq(#world.repairs, 5)
		end)
	end)
end)

helpers.describe("engine runtime: the repair chosen in the dialog, part 2", function()
	helpers.it("a repair that lost its owner tells the failure but redraws nothing", function()
		local losses = {
			function(world) world.engine.stop_runtime() end, CLOSINGS[2],
			function(world) world.request.settled = false; world.engine.stop_runtime() end,
			CLOSINGS[1],
		}
		for index, lose in ipairs(losses) do
			with_engine({ enabled = false }, function(world)
				local changes = 0
				world.start_repair(function() changes = changes + 1 end)
				lose(world)
				world.starts[1].on_done({ ok = true })
				world.request.observer({ ok = false, error = "disk_full" })
				helpers.assert_eq(changes, 0, "case " .. index)
				helpers.assert_eq(#world.sent, 1)
			end)
		end
	end)

	helpers.it("a repair that ended without a menu to redraw raises nothing", function()
		with_engine({ enabled = false }, function(world)
			world.start_repair()
			world.starts[1].on_done({ ok = true })
			world.request.observer({ ok = false, error = "disk_full" })
			helpers.assert_eq(#world.sent, 1)
		end)
	end)

	helpers.it("starts nothing when the choice outlived its source or its probe", function()
		local cases = {
			function(world) world.admission_cancel = false end,
			function(world) world.handle = nil end,
			function(world) world.on_admission_cancel = function() world.source_changed = true end end,
			function(world) world.on_handle = function() world.source_changed = true end end,
		}
		for index, change in ipairs(cases) do
			with_engine({ enabled = false }, function(world)
				change(world)
				helpers.assert_nil(world.start_repair())
				helpers.assert_eq(#world.starts, 0, "case " .. index)
				world.source_changed = false
				helpers.assert_eq(world.engine.runtime_pending(), false, "nothing is owned")
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.loopback, world.stale, world.resolved = true, true, { status = "installed" }
			world.on_show = function(replacements) world.source_changed = true; return true, false, replacements[1].value end
			world.refuse()
			helpers.assert_eq(#world.starts + world.admission_cancels, 0)
		end)
	end)
end)

helpers.describe("engine runtime: the repair chosen in the dialog, part 3", function()
	helpers.it("the request it starts must settle before anything else runs", function()
		with_engine({ enabled = false }, function(world)
			world.request.settled, world.request.retired = false, false
			world.start_repair()
			world.dispatched = true
			helpers.assert_eq(world.engine.runtime_pending(), true)
			helpers.assert_eq(world.engine.enable(), false)
			for _, name in ipairs({ "disable", "stop_runtime", "cancel" }) do
				helpers.assert_eq(world.engine[name](), false, name)
			end
			helpers.assert_eq(world.engine.set_model("m2"), false)
			helpers.assert_eq(world.engine.set_backend("api"), false)
			helpers.assert_eq(world.engine.set_backend("ollama"), false)
			helpers.assert_eq(world.request.cancelled, 6)
			helpers.assert_nil(world.set)
			helpers.assert_eq(world.engine.get_backend(), "ollama")
			world.request.retired = true
			helpers.assert_eq(world.engine.stop_runtime(), false, "retired but not settled")
			helpers.assert_eq(world.engine.runtime_pending(), true)
			world.request.settled = true
			helpers.assert_eq(world.engine.runtime_pending(), false)
			helpers.assert_eq(world.engine.stop_runtime(), true)
			local cancelled = world.request.cancelled
			helpers.assert_eq(world.engine.stop_runtime(), true)
			helpers.assert_eq(world.request.cancelled, cancelled, "a retired request is forgotten")
		end)
		for index, broken in ipairs({ function() error("gone") end, function() return "yes" end }) do
			with_engine({ enabled = false }, function(world)
				world.start_repair()
				world.request.is_settled = nil
				helpers.assert_eq(world.engine.runtime_pending(), false, "the captured method is kept")
			end)
			with_engine({ enabled = false }, function(world)
				world.request.is_settled = broken
				world.start_repair()
				helpers.assert_eq(world.engine.runtime_pending(), true, "case " .. index)
				helpers.assert_eq(world.engine.stop_runtime(), false)
			end)
			with_engine({ enabled = false }, function(world)
				world.request.cancel = broken
				world.start_repair()
				helpers.assert_eq(world.engine.stop_runtime(), false, "case " .. index)
			end)
		end
	end)

	helpers.it("a constructor that fails or answers without its methods stays owned", function()
		local function incomplete(missing)
			return function(world)
				local request = { cancel = world.request.cancel, is_settled = world.request.is_settled,
					on_result = world.request.on_result, settled = true, retired = true, cancelled = 0 }
				request[missing] = nil
				return request
			end
		end
		for index, start in ipairs({ function() error("half built") end, function() return nil end, function() return "x" end,
			incomplete("cancel"), incomplete("is_settled"), incomplete("on_result") }) do
			with_engine({ enabled = false }, function(world)
				world.on_start = function() return start(world) end
				helpers.assert_nil(world.start_repair())
				helpers.assert_true(world.logged("error: Local Ollama repair construction is unknown"), "case " .. index)
				helpers.assert_eq(world.engine.runtime_pending(), true)
				helpers.assert_eq(world.engine.stop_runtime(), false)
			end)
		end
	end)
end)

helpers.describe("engine runtime: the repair chosen in the dialog, part 4", function()
	helpers.it("a stop received while it is being built cancels it as soon as it exists", function()
		with_engine({ enabled = false }, function(world)
			world.on_start = function()
				helpers.assert_eq(world.engine.runtime_pending(), true)
				helpers.assert_eq(world.engine.stop_runtime(), false, "an unfinished construction cannot acknowledge")
				return world.request
			end
			world.start_repair()
			helpers.assert_eq(world.request.cancelled, 1)
		end)
		with_engine({ enabled = false }, function(world)
			world.start_repair()
			helpers.assert_eq(world.request.cancelled, 0)
		end)
		with_engine({ enabled = false }, function(world)
			world.on_start = function()
				world.engine.acquire_configuration(settled_owner())
				return world.request
			end
			world.start_repair()
			helpers.assert_eq(world.request.cancelled, 1, "the app epoch moved")
		end)
		with_engine({ enabled = false }, function(world)
			world.on_start = function()
				helpers.assert_eq(world.engine.cancel(), false)
				return world.request
			end
			world.start_repair()
			helpers.assert_eq(world.request.cancelled, 1, "a cancellation, the app epoch unchanged")
		end)
	end)
end)

--- Chooses the discovered server in the refusal dialog.
local function choose(world, on_changed)
	world.on_show = function(replacements) return true, false, replacements[1].value end
	return world.refuse(on_changed)
end

helpers.describe("engine runtime: the replacement server chosen in the dialog", function()
	helpers.it("saves it, selects the API backend and enables the AI", function()
		with_engine({ enabled = false }, function(world)
			local changes, contexts = 0, 0
			world.on_enable = function(context)
				contexts = contexts + 1
				return contexts > 1 and context.commit("source")
			end
			helpers.assert_nil(choose(world, function() changes = changes + 1 end))
			helpers.assert_eq(world.applied.receipt, "lm-receipt")
			helpers.assert_eq(world.applied.model, "typed")
			helpers.assert_eq(world.applied.current, true)
			helpers.assert_eq(world.engine.get_backend(), "api")
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_eq(changes, 1)
			helpers.assert_eq(world.logged("AI enable was refused"), false)
			helpers.assert_eq(world.logged("backend selection was refused"), false)
		end)
		with_engine({ enabled = false }, function(world)
			choose(world)
			helpers.assert_eq(world.engine.get_backend(), "api")
			helpers.assert_true(world.logged("warn: The replacement backend was selected; AI enable was refused."))
		end)
	end)

	helpers.it("saves nothing from a view that changed, and selects nothing it could not save", function()
		with_engine({ enabled = false }, function(world)
			world.on_show = function(replacements) world.stale = true; return true, false, replacements[1].value end
			world.refuse()
			helpers.assert_nil(world.applied)
		end)
		for index, result in ipairs({ false, { saved = false, entry = { id = "x" } }, { saved = true } }) do
			with_engine({ enabled = false }, function(world)
				world.apply_result = result
				local changes = 0
				helpers.assert_nil(choose(world, function() changes = changes + 1 end))
				helpers.assert_eq(world.engine.get_backend(), "ollama", "case " .. index)
				helpers.assert_eq(changes, 0)
				helpers.assert_eq(world.logged("replacement"), false)
			end)
		end
	end)
end)

helpers.describe("engine runtime: the replacement server chosen in the dialog, part 2", function()
	helpers.it("a source that changed while it was saved keeps the backend", function()
		local changes = {
			paused = function(world) world.paused = true end,
			closed = CLOSINGS[2], reconfigured = CLOSINGS[1],
			cancelled = function(world) world.engine.cancel() end,
			rewritten = function(world) world.preferences.set("llm.trigger.debounce_ms", 900) end,
			model = rewriting(function(values, source) values[MODEL] = "m2"; return values, source end),
			enabled = rewriting(function(values, source) values[ENABLED] = true; return values, source end),
			backend = rewriting(function(values, source) values[BACKEND] = "api"; return values, source end),
			status = rewriting(function(values, source) return values, { status = "absent", content = source.content } end),
			content = rewriting(function(values, source) return values, { status = source.status, content = "other" } end),
			entries = function(world) world.entry_current = false end,
		}
		for name, change in pairs(changes) do
			with_engine({ enabled = false }, function(world)
				world.on_apply = function() change(world) end
				local redraws = 0
				choose(world, function() redraws = redraws + 1 end)
				helpers.assert_eq(world.engine.get_backend(), "ollama", name)
				helpers.assert_true(world.logged("warn: The replacement server was saved; its backend selection was refused."), name)
				helpers.assert_eq(redraws, 1, "the saved server is shown")
				helpers.assert_eq(world.engine.is_enabled(), false)
			end)
		end
		for name, entry in pairs({ none = false, other = { id = "other", model = "typed" }, model = { id = "local-entry", model = "x" } }) do
			with_engine({ enabled = false }, function(world)
				world.apply_result = { saved = true, entry = { id = "local-entry" } }
				world.entry_source, world.entry = "entries", entry or nil
				choose(world)
				helpers.assert_eq(world.engine.get_backend(), "ollama", name)
			end)
		end
		with_engine({ enabled = false }, function(world)
			world.apply_result = { saved = true, entry = { id = "local-entry" } }
			world.entry = { id = "local-entry", model = "typed" }
			choose(world)
			helpers.assert_eq(world.engine.get_backend(), "ollama", "an entries file that could not be read")
		end)
	end)
end)

helpers.describe("engine runtime: switching the AI off", function()
	helpers.it("persists, cancels the work and stops what the app started", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			local sent = #world.chats
			local revision = world.engine.streaming_revision()
			world.shutdowns, world.delete_cancels = 0, 0
			helpers.assert_eq(world.engine.disable(), true)
			helpers.assert_eq(world.engine.is_enabled(), false)
			helpers.assert_eq(world.disabled, 1)
			helpers.assert_eq(world.cancels.ollama, sent)
			helpers.assert_eq(world.resets, 1)
			helpers.assert_eq(world.shutdowns, 1)
			helpers.assert_eq(world.delete_cancels, 1)
			helpers.assert_true(world.engine.streaming_revision() > revision)
			helpers.assert_eq(world.logged("AI switched off but"), false)
			local reasons = {}
			world.engine.stop_live = function(reason, notice) reasons[#reasons + 1] = reason .. ":" .. tostring(notice) end
			world.engine.disable()
			helpers.assert_eq(reasons[1], "AI switched off:false")
		end)
	end)

	helpers.it("a stop that is refused is an error, not a refusal", function()
		for name, text in pairs({ warmup_stop = "Ollama service", transfers = "model download", delete_cancel = "model deletion" }) do
			with_engine(nil, function(world)
				world[name] = false
				helpers.assert_eq(world.engine.disable(), true, name)
				helpers.assert_true(world.logged("error: AI switched off but the", text), name)
				for other, unexpected in pairs({ warmup_stop = "Ollama service", transfers = "model download",
					delete_cancel = "model deletion" }) do
					if other ~= name then helpers.assert_eq(world.logged("AI switched off but", unexpected), false) end
				end
			end)
		end
	end)

	helpers.it("keeps the current state when it cannot be written or a probe cannot be retired", function()
		with_engine(nil, function(world)
			world.disable_result = false
			local revision = world.engine.streaming_revision()
			helpers.assert_eq(world.engine.disable(), false)
			helpers.assert_eq(world.engine.streaming_revision(), revision + 1, "earlier admissions are revoked all the same")
			helpers.assert_eq(world.engine.is_enabled(), true)
			helpers.assert_true(world.logged("error: Prediction engine disable was not persisted"))
			world.profiles.disable = nil
			helpers.assert_eq(world.engine.disable(), false)
			helpers.assert_eq(world.engine.is_enabled(), true)
		end)
		with_engine({ enabled = false }, function(world)
			world.engine.enable()
			world.admission_cancel = false
			helpers.assert_eq(world.engine.disable(), false)
			helpers.assert_nil(world.disabled, "nothing is written")
			world.admission_cancel = true
			helpers.assert_eq(world.engine.disable(), true)
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				close(world)
				helpers.assert_eq(world.engine.disable(), false, "case " .. index)
				helpers.assert_nil(world.disabled)
			end)
		end
	end)
end)

helpers.describe("engine runtime: switching the AI off, part 2", function()
	helpers.it("the toggle switches off what is on or being switched on", function()
		with_engine({ enabled = false }, function(world)
			local function refresh() end
			world.dispatched = true
			helpers.assert_eq(world.engine.toggle(refresh), true)
			helpers.assert_eq(world.context.changed, refresh)
			helpers.assert_nil(world.disabled)
			world.admission_pending = true
			helpers.assert_eq(world.engine.toggle(), true)
			helpers.assert_eq(world.disabled, 1)
			world.admission_pending = false
			world.engine.toggle()
			helpers.assert_eq(world.disabled, 1)
			world.context.commit("source")
			helpers.assert_eq(world.engine.toggle(), true)
			helpers.assert_eq(world.disabled, 2)
		end)
	end)
end)
