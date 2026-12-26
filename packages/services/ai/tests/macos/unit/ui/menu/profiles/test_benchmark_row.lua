--- tests/unit/ai/ui/menu/profiles/test_benchmark_row.lua

--- ==============================================================================
--- MODULE: AI Runtime Benchmark Row Contract
--- DESCRIPTION:
--- Exact reason sentences, plan list, dialog buttons and end-of-run steps of the
--- benchmark row, and the native ports it uses when no services are injected.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = {
	"ai.ui.benchmark", "core.i18n.engine.i18n", "core.logger.engine.logger", "core.timing.engine.timings",
	"ai.engine.benchmark_core", "ai.engine.runtimes.benchmark_runner", "core.ui.engine.dialog_util",
	"diagnostics.adapters.progress_banner", "core.process.adapters.shell_runner", "core.events.timer_scheduler",
}

--- Loads the real row over echoing translations and recording collaborators.
--- @param scenario function Receives the module and the recorder.
local function with_row(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local seen = { infos = {}, summaries = {}, timings = {} }
		local logger = helpers.make_logger_stub()
		logger.info = function(module_name, message) seen.infos[#seen.infos + 1] = { module_name, message } end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
		package.loaded["core.timing.engine.timings"] = { sec = function(section, key)
			seen.timings[#seen.timings + 1] = { section, key }
			return 0.75
		end }
		package.loaded["ai.engine.benchmark_core"] = { summary = function(run, get, count, reason)
			seen.summaries[#seen.summaries + 1] = { run = run, get = get, count = count, reason = reason }
			return "SUMMARY"
		end }
		scenario(require("ai.ui.benchmark"), seen)
	end)
end

--- Builds recording services. `answers` names, per alert, the button pressed (1 or 2).
--- @param runner table Runner double.
--- @param answers table Button index per alert.
--- @return table env
local function services(runner, answers)
	local env = { runner = runner, alerts = {}, banner_calls = {}, opened = {}, delays = {} }
	env.alert = function(...)
		local call = table.pack(...)
		env.alerts[#env.alerts + 1] = call
		return call[2 + (answers[#env.alerts] or 2)]
	end
	env.banner = {
		show = function(text) env.banner_calls[#env.banner_calls + 1] = text end,
		close = function() env.banner_calls[#env.banner_calls + 1] = "CLOSE" end,
	}
	env.open = function(path) env.opened[#env.opened + 1] = path end
	env.after = function(seconds, fn) env.delays[#env.delays + 1] = seconds; fn() end
	return env
end

--- Returns the arguments of one alert as an array.
local function args(call) return { n = call.n, table.unpack(call, 1, call.n) } end

local PLAN = {
	{ label = "a", available = true },
	{ label = "b", available = false, reason = "disk" },
	{ label = "c", available = true },
}
local LIST = "✓ a\n✗ b — <ai_benchmark.reason_disk>\n✓ c"

local function idle_runner(plan, started)
	return {
		is_running = function() return false end,
		plan = function() return plan end,
		start = function(hooks) started.hooks = hooks; return started.answer end,
	}
end

helpers.describe("benchmark row reasons and plan", function()
	helpers.it("maps every runner reason to its own sentence, a locale key to itself", function()
		with_row(function(row)
			local expected = {
				unsupported = "ai_benchmark.reason_unsupported",
				runtime_missing = "ai_benchmark.reason_runtime_missing",
				model_missing = "ai_benchmark.reason_model_missing",
				ram = "ai_benchmark.reason_ram",
				disk = "ai_benchmark.reason_disk",
				unknown_runtime = "ai_benchmark.reason_unsupported",
				something_else = "ai_benchmark.reason_failed",
				["menu.own.key"] = "menu.own.key",
				-- A key whose only dot comes first is still a locale key
				[".own"] = ".own",
			}
			for reason, key in pairs(expected) do
				helpers.assert_eq(row.reason_text(reason), "<" .. key .. ">", reason)
			end
			helpers.assert_eq(row.reason_text(nil), "<ai_benchmark.reason_failed>")
		end)
	end)

	helpers.it("lists every pair and counts only the runnable ones", function()
		with_row(function(row)
			local text, runnable = row.plan_text(PLAN)
			helpers.assert_eq(text, LIST)
			helpers.assert_eq(runnable, 2)
			local empty, none = row.plan_text({})
			helpers.assert_eq(empty, "")
			helpers.assert_eq(none, 0)
		end)
	end)

	helpers.it("only informs when nothing can run", function()
		with_row(function(row)
			local env = services(idle_runner({ PLAN[2] }, {}), {})
			helpers.assert_eq(row.run(env), false)
			helpers.assert_eq(#env.alerts, 1)
			helpers.assert_eq(args(env.alerts[1]), { n = 3,
				"<menu.debug.ai_runtime_benchmark>",
				"<ai_benchmark.none_body>\n\n✗ b — <ai_benchmark.reason_disk>",
				"<field_check.close>" })
			helpers.assert_eq(#env.banner_calls, 0)
		end)
	end)

	helpers.it("asks to start with the list, and logs a refusal", function()
		with_row(function(row, seen)
			local started = {}
			local env = services(idle_runner(PLAN, started), { 2 })
			helpers.assert_eq(row.run(env), false)
			helpers.assert_eq(args(env.alerts[1]), { n = 4,
				"<menu.debug.ai_runtime_benchmark>", "<ai_benchmark.confirm_body>\n\n" .. LIST,
				"<ai_benchmark.start>", "<button.cancel>" })
			helpers.assert_eq(started.hooks, nil)
			helpers.assert_eq(seen.infos, { { "ai.ui.benchmark", "AI runtime benchmark declined." } })
		end)
	end)

	helpers.it("shows the banner, runs, and reports whether the runner started", function()
		for _, answer in ipairs({ true, "no" }) do
			with_row(function(row)
				local started = { answer = answer }
				local env = services(idle_runner(PLAN, started), { 1 })
				helpers.assert_eq(row.run(env), answer == true)
				helpers.assert_eq(env.banner_calls, { "<menu.debug.ai_runtime_benchmark>" })
				started.hooks.progress("2/3")
				helpers.assert_eq(env.banner_calls[2], "<menu.debug.ai_runtime_benchmark> — 2/3")
			end)
		end
	end)
end)

helpers.describe("benchmark row reasons and plan (2)", function()
	helpers.it("ends with the summary and opens the report only on request", function()
		for _, case in ipairs({ { cancelled = false, body = "done_body", button = 1, opened = { "/f/report.md" } },
			{ cancelled = true, body = "cancelled_body", button = 2, opened = {} } }) do
			with_row(function(row, seen)
				local started = { answer = true }
				local env = services(idle_runner(PLAN, started), { 1, case.button })
				row.run(env)
				local run = { cancelled = case.cancelled }
				started.hooks.finished(run, "/f")
				helpers.assert_eq(env.banner_calls[2], "CLOSE")
				helpers.assert_eq(env.delays, { 0.75 })
				helpers.assert_eq(seen.timings, { { "ui", "ui_handoff_ms" } })
				helpers.assert_eq(#seen.summaries, 1)
				helpers.assert_true(seen.summaries[1].run == run)
				helpers.assert_eq(seen.summaries[1].count, 3)
				helpers.assert_eq(seen.summaries[1].get("k"), "<k>")
				helpers.assert_true(seen.summaries[1].reason == row.reason_text)
				helpers.assert_eq(args(env.alerts[2]), { n = 4, "<menu.debug.ai_runtime_benchmark>",
					"<ai_benchmark." .. case.body .. ">\n\nSUMMARY",
					"<ai_benchmark.open_report>", "<field_check.close>" })
				helpers.assert_eq(env.opened, case.opened)
			end)
		end
	end)

	helpers.it("says the report was not written and offers no open button", function()
		with_row(function(row)
			local started = { answer = true }
			local env = services(idle_runner(PLAN, started), { 1, 1 })
			row.run(env)
			started.hooks.finished({ cancelled = false }, nil)
			helpers.assert_eq(args(env.alerts[2]), { n = 3, "<menu.debug.ai_runtime_benchmark>",
				"<ai_benchmark.done_body>\n\nSUMMARY\n\n<ai_benchmark.report_unwritten>",
				"<field_check.close>" })
			helpers.assert_eq(env.opened, {})
		end)
	end)

	helpers.it("offers to stop a running benchmark and keeps it on the other button", function()
		for _, button in ipairs({ 1, 2 }) do
			with_row(function(row)
				local cancels = 0
				local env = services({ is_running = function() return true end,
					cancel = function() cancels = cancels + 1 end,
					plan = function() error("no plan while running") end }, { button })
				helpers.assert_eq(row.run(env), false)
				helpers.assert_eq(args(env.alerts[1]), { n = 4, "<menu.debug.ai_runtime_benchmark>",
					"<ai_benchmark.running_body>", "<ai_benchmark.stop>", "<ai_benchmark.keep_running>" })
				helpers.assert_eq(cancels, button == 1 and 1 or 0)
			end)
		end
	end)
end)

helpers.describe("benchmark row reasons and plan (3)", function()
	helpers.it("uses the native runner, dialog, banner, opener and timer by default", function()
		with_row(function(row)
			local calls = {}
			local hooks
			package.loaded["ai.engine.runtimes.benchmark_runner"] = {
				is_running = function() return false end,
				plan = function() return PLAN end,
				start = function(given) hooks = given; return true end,
			}
			package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(_, _, first)
				calls[#calls + 1] = { "alert", first }
				return first
			end }
			package.loaded["diagnostics.adapters.progress_banner"] = {
				show = function(text) calls[#calls + 1] = { "show", text } end,
				close = function() calls[#calls + 1] = { "close" } end,
			}
			package.loaded["core.process.adapters.shell_runner"] = {
				open = function(path) calls[#calls + 1] = { "open", path } end,
			}
			package.loaded["core.events.timer_scheduler"] = { after = function(seconds, fn)
				calls[#calls + 1] = { "after", seconds }
				fn()
			end }
			helpers.assert_eq(row.run(), true)
			hooks.finished({ cancelled = false }, "/x")
			helpers.assert_eq(calls, {
				{ "alert", "<ai_benchmark.start>" },
				{ "show", "<menu.debug.ai_runtime_benchmark>" },
				{ "close" },
				{ "after", 0.75 },
				{ "alert", "<ai_benchmark.open_report>" },
				{ "open", "/x/report.md" },
			})
		end)
	end)
end)
