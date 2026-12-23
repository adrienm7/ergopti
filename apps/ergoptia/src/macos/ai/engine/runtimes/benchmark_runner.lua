--- ai/engine/runtimes/benchmark_runner.lua

--- ==============================================================================
--- MODULE: AI Runtime Benchmark Runner (macOS)
--- DESCRIPTION:
--- Runs the in-app benchmark: every (runtime, model) pair of
--- _shared/ai/data/benchmark.json that this Mac can run is admitted (RAM,
--- disk), started through runtimes/control, measured by the shared core
--- (_shared/ai/engine/benchmark_core.lua) and stopped before the next one; the
--- report goes to <logs folder>/ai-benchmark/<local time>/ as report.md and
--- report.json.
---
--- FEATURES & RATIONALE:
--- 1. One pair at a time: two models in memory at once would measure the
---    memory pressure, not the runtime.
--- 2. Only what Ergopti started is stopped: each server is the session
---    runtimes/control returned, stopped through it (the exact process it
---    spawned); nothing is killed by name.
--- 3. Cancel: cancel() ends the pair after the request in flight, stops its
---    server, and the report still lists what was measured.
--- 4. Skips are named: unsupported, runtime_missing, model_missing, ram, disk,
---    failed start — each in the report, never silently dropped.
--- ==============================================================================

local M = {}

local Logger  = require("core.logger.engine.logger")
local Json    = require("core.text.engine.json")
local Core    = require("ai.engine.benchmark_core")
local Control = require("ai.engine.runtimes.control")

local LOG = "ai.engine.runtimes.benchmark_runner"

local _run = nil
local _host = nil





-- ===================================
-- ===================================
-- ======= 1/ Shared Data ============
-- ===================================
-- ===================================

--- The OS adapter (tests replace it).
local function host()
	if _host == nil then _host = require("ai.adapters.runtime_host") end
	return _host
end

--- Replaces the OS adapter (tests); nil restores the real one.
--- @param replacement table|nil
function M.set_host(replacement)
	_host = replacement
	_run = nil
end

--- Reads one shared AI data file.
local function shared(name)
	local path = host().shared_path("ai/data/" .. name)
	local decoded = path and Json.decode(host().read_file(path) or "") or nil
	if type(decoded) ~= "table" then error("benchmark: ai/data/" .. name .. " is missing or malformed") end
	return decoded
end

--- Everything the core reads.
--- @return table data
function M.load_data()
	return {
		defaults = shared("defaults.json"), inference = shared("inference.json"), profiles = shared("profiles.json"),
		local_servers = shared("local_servers.json"), benchmark = shared("benchmark.json"), models = shared("models.json"),
	}
end

--- The i18n module, required on first use like the report's.
--- @return table i18n
local function i18n()
	return require("core.i18n.engine.i18n")
end

-- The banner's words of each sweep strategy of benchmark.json; each key is
-- spelt whole, so the translation audit sees it in use.
local STRATEGY_TEXT = {
	single = "ai_benchmark.strategy_single",
	sequential = "ai_benchmark.strategy_sequential",
}

--- The user's words for a sweep strategy; an unknown one is a data defect.
--- @param strategy string A strategy of benchmark.json's sweep.
--- @return string label Localized.
local function strategy_label(strategy)
	local key = STRATEGY_TEXT[strategy]
	if key == nil then error("benchmark: unknown sweep strategy " .. tostring(strategy)) end
	return i18n().get(key)
end

--- The RAM a pair needs, from the catalogue.
local function need_of(models, name, runtime)
	for _, provider in ipairs(models) do
		for _, family in ipairs(provider.families or {}) do
			for _, model in ipairs(family.models or {}) do
				if model.name == name and type(model.hardware_requirements) == "table" then
					return model.hardware_requirements[runtime]
				end
			end
		end
	end
	return nil
end





-- ===============================
-- ===============================
-- ======= 2/ The Run ============
-- ===============================
-- ===============================

--- Whether a run is in progress.
--- @return boolean running
function M.is_running() return _run ~= nil end

--- Asks the running benchmark to stop after the request in flight.
--- @return boolean accepted
function M.cancel()
	if not _run then return false end
	Logger.info(LOG, "Benchmark cancel requested.")
	_run.cancelled = true
	return true
end

--- The pairs the plan names, each with what this Mac says about it, before
--- anything starts (the confirmation dialog lists them).
--- @param data table|nil From load_data().
--- @return table pairs { { label, runtime, model, available, reason } }
function M.plan(data)
	data = data or M.load_data()
	local runtimes = {}
	for _, entry in ipairs(Control.available_runtimes()) do runtimes[entry.id] = entry end
	local machine = { ram_gb = host().memory_gb(), free_disk_gb = host().free_disk_gb(host().logs_dir() or "/") }
	local out = {}
	for _, pair in ipairs(data.benchmark.pairs) do
		local runtime = runtimes[pair.runtime] or { available = false, reason = Control.REASON_UNKNOWN_RUNTIME }
		local available, reason = runtime.available == true, runtime.reason
		if available then
			local admitted, why = Core.admit(need_of(data.models, pair.model, pair.runtime), machine, data.benchmark.admission)
			if not admitted then available, reason = false, why end
		end
		out[#out + 1] = { label = pair.runtime .. " · " .. pair.model, runtime = pair.runtime, model = pair.model,
			available = available, reason = reason }
	end
	return out, machine
end

--- Runs the whole benchmark.
--- @param hooks table { progress = function(text), finished = function(run, folder|nil) }; the progress
---        text is in the user's language (the banner showed English labels, TODO 2026-12-16).
--- @return boolean started False when one already runs.
function M.start(hooks)
	if _run then return false end
	local data = M.load_data()
	local plan, machine = M.plan(data)
	local run = {
		started_at = os.date("%Y-%m-%d %H:%M:%S"), machine = { ram_gb = machine.ram_gb and string.format("%.0f", machine.ram_gb) },
		pairs = {}, cancelled = false,
	}
	_run = run
	Logger.start(LOG, "AI runtime benchmark started: %d pair(s).", #plan)
	local index = 0
	local next_pair

	local function finish()
		local folder = nil
		local logs = host().logs_dir()
		if type(logs) == "string" then
			folder = logs:gsub("/$", "") .. "/ai-benchmark/" .. os.date("%Y-%m-%d_%H-%M-%S")
			local t = i18n().get
			if not (host().make_dir(folder) and host().write_file(folder .. "/report.md", Core.report_markdown(run, t))
				and host().write_file(folder .. "/report.json", Core.report_json(run))) then
				Logger.error(LOG, "The benchmark report could not be written to %s.", folder)
				folder = nil
			end
		end
		_run = nil
		Logger.success(LOG, "AI runtime benchmark finished%s; report: %s.", run.cancelled and " (cancelled)" or "",
			tostring(folder))
		if type(hooks.finished) == "function" then hooks.finished(run, folder) end
	end

	next_pair = function()
		index = index + 1
		local pair = plan[index]
		if not pair or run.cancelled then
			for rest = index, #plan do
				local skipped = plan[rest]
				if skipped then
					run.pairs[#run.pairs + 1] = { label = skipped.label, runtime = skipped.runtime, model = skipped.model,
						status = "cancelled" }
				end
			end
			finish()
			return
		end
		local entry = { label = pair.label, runtime = pair.runtime, model = pair.model, cells = {} }
		run.pairs[#run.pairs + 1] = entry
		if not pair.available then
			entry.status, entry.reason = "skipped", pair.reason
			Logger.info(LOG, "Benchmark pair %s skipped: %s.", pair.label, tostring(pair.reason))
			next_pair()
			return
		end
		hooks.progress(i18n().format("ai_benchmark.progress_start", index, #plan, pair.label))
		Control.start({ runtime = pair.runtime, model = pair.model }, function(ok, reason, session)
			if not ok then
				entry.status, entry.reason = "failed", tostring(reason)
				next_pair()
				return
			end
			local ports = {
				post = function(url, body, on_result)
					local started = host().now_ms()
					host().post(url, body, function(status, response)
						on_result(status, response, host().now_ms() - started)
					end)
				end,
			}
			Core.run_sweep(ports, session, data, {
				progress = function(done, total, cell)
					hooks.progress(i18n().format("ai_benchmark.progress_cell", index, #plan, pair.label, cell.words,
						strategy_label(cell.strategy), done + 1, total))
				end,
				cancelled = function() return run.cancelled end,
			}, function(cells, cancelled)
				entry.cells = cells
				entry.status = cancelled and "cancelled" or "done"
				hooks.progress(i18n().format("ai_benchmark.progress_stop", index, #plan, pair.label))
				Control.stop(session, function() next_pair() end)
			end)
		end)
	end
	next_pair()
	return true
end

return M
