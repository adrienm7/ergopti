--- ai/ui/benchmark.lua

--- ==============================================================================
--- MODULE: AI Runtime Benchmark Row (macOS)
--- DESCRIPTION:
--- Debug > Tests > « Benchmark the AI runtimes »: one click lists the pairs
--- this Mac can run and why the others cannot, asks to start, shows the
--- progress in the banner, and at the end shows the summary with an
--- « Open report » button. A click while it runs offers to stop it.
---
--- FEATURES & RATIONALE:
--- 1. Consent first: the dialog names every pair and says the run takes
---    minutes and loads models one after another.
--- 2. Progress without focus: the banner (diagnostics/adapters/progress_banner)
---    never takes the keyboard.
--- 3. Every text is localized (ai_benchmark.*).
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local I18n   = require("core.i18n.engine.i18n")

local LOG = "ai.ui.benchmark"

-- The runner's skip reasons that have their own sentence.
local REASON_KEYS = {
	unsupported = "ai_benchmark.reason_unsupported", runtime_missing = "ai_benchmark.reason_runtime_missing",
	model_missing = "ai_benchmark.reason_model_missing", ram = "ai_benchmark.reason_ram",
	disk = "ai_benchmark.reason_disk", unknown_runtime = "ai_benchmark.reason_unsupported",
}

--- Native services, replaceable by tests.
local function native()
	return {
		runner = require("ai.engine.runtimes.benchmark_runner"),
		alert = function(...) return require("core.ui.engine.dialog_util").block_alert(...) end,
		banner = require("diagnostics.adapters.progress_banner"),
		open = function(path) return require("core.process.adapters.shell_runner").open(path) end,
		after = function(seconds, fn) return require("core.events.timer_scheduler").after(seconds, fn) end,
	}
end

--- The sentence of one skip reason.
--- @param reason string|nil Runner reason or a locale key.
--- @return string text
function M.reason_text(reason)
	if type(reason) == "string" and reason:find(".", 1, true) then return I18n.get(reason) end
	return I18n.get(REASON_KEYS[reason] or "ai_benchmark.reason_failed")
end

--- The list of pairs for the confirmation dialog.
--- @param plan table From benchmark_runner.plan().
--- @return string text
--- @return number runnable
function M.plan_text(plan)
	local lines, runnable = {}, 0
	for _, pair in ipairs(plan) do
		if pair.available then
			runnable = runnable + 1
			lines[#lines + 1] = "✓ " .. pair.label
		else
			lines[#lines + 1] = "✗ " .. pair.label .. " — " .. M.reason_text(pair.reason)
		end
	end
	return table.concat(lines, "\n"), runnable
end

--- The Tests row: starts the benchmark, or offers to stop the one running.
--- @param services table|nil Test doubles.
--- @return boolean started
function M.run(services)
	local env = services or native()
	local title = I18n.get("menu.debug.ai_runtime_benchmark")
	if env.runner.is_running() then
		local stop, keep = I18n.get("ai_benchmark.stop"), I18n.get("ai_benchmark.keep_running")
		if env.alert(title, I18n.get("ai_benchmark.running_body"), stop, keep) == stop then env.runner.cancel() end
		return false
	end
	local plan = env.runner.plan()
	local list, runnable = M.plan_text(plan)
	if runnable == 0 then
		env.alert(title, I18n.get("ai_benchmark.none_body") .. "\n\n" .. list, I18n.get("field_check.close"))
		return false
	end
	local start, cancel = I18n.get("ai_benchmark.start"), I18n.get("button.cancel")
	if env.alert(title, I18n.get("ai_benchmark.confirm_body") .. "\n\n" .. list, start, cancel) ~= start then
		Logger.info(LOG, "AI runtime benchmark declined.")
		return false
	end
	env.banner.show(title)
	return env.runner.start({
		progress = function(text) env.banner.show(title .. " — " .. text) end,
		finished = function(run, folder)
			env.banner.close()
			local core = require("ai.engine.benchmark_core")
			local body = (run.cancelled and I18n.get("ai_benchmark.cancelled_body") or I18n.get("ai_benchmark.done_body"))
				.. "\n\n" .. core.summary(run, I18n.get, 3, M.reason_text)
			-- A modal dialog is shown from a fresh turn, not from the callback.
			env.after(require("core.timing.engine.timings").sec("ui", "ui_handoff_ms"), function()
				if folder then
					local open, close = I18n.get("ai_benchmark.open_report"), I18n.get("field_check.close")
					if env.alert(title, body, open, close) == open then env.open(folder .. "/report.md") end
				else
					env.alert(title, body .. "\n\n" .. I18n.get("ai_benchmark.report_unwritten"), I18n.get("field_check.close"))
				end
			end)
		end,
	}) == true
end

return M
