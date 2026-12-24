--- tests/unit/ai/engine/ollama/install/test_runtime_uninstall_ports_outcomes.lua

--- ==============================================================================
--- MODULE: Linux Managed Ollama Uninstall Port Outcomes
--- DESCRIPTION:
--- Drives each port of the uninstall alone, then the whole sequence, and checks
--- what is asked of the engine and the removal, the notice the user reads and
--- the log. The native defaults run over doubles: nothing real is resolved,
--- stopped or removed.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.ollama.runtime_uninstall_ports"
local LABEL = "Ergopti's Ollama"

local function pack(...) return { n = select("#", ...), ... } end

--- Runs a body over a private copy whose dependencies are replaced.
--- @param doubles table Module name to double.
--- @param body function Receives (Ports, lines).
local function with_ports(doubles, body)
	local lines, logger, names = {}, {}, { "core.logger.engine.shim" }
	for _, level in ipairs({ "start", "success", "info", "warn", "error" }) do
		logger[level] = function(tag, template, ...)
			lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(template, ...)
		end
	end
	for name in pairs(doubles) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	package.loaded["core.logger.engine.shim"] = logger
	for name, double in pairs(doubles) do package.loaded[name] = double end
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE), lines) end)
	restore()
	if not ok then error(err, 0) end
end

--- Collects the answers of one port callback.
local function answers()
	local got = {}
	return got, function(...) got[#got + 1] = pack(...) end
end

local function line(level, text) return level .. " " .. MODULE .. " " .. text end

--- Every dependency given, so no native default runs.
local function deps(overrides)
	local d = {
		download = { is_active = function() return false end },
		retention = { remove = function(_, _, _, _, done) done(true); return {} end },
		runtime = function() return "/data/runtimes/ollama" end,
		process = function() return "process port" end,
		timeout_ms = 900,
	}
	for key, value in pairs(overrides or {}) do d[key] = value end
	return d
end

helpers.describe("Linux managed Ollama uninstall port outcomes", function()
	helpers.it("(uninstall-ports-outcomes) is busy during a repair or a download only", function()
		with_ports({}, function(Ports)
			for _, case in ipairs({ { false, false, false }, { true, false, true }, { false, true, true }, { 1, 1, false } }) do
				local ports = Ports.new({ runtime_pending = function() return case[1] end },
					deps({ download = { is_active = function() return case[2] end } }))
				helpers.assert_eq(ports.busy(), case[3])
			end
		end)
	end)

	helpers.it("(uninstall-ports-outcomes) deletes the known models and logs how many", function()
		with_ports({}, function(Ports, lines)
			local deleted, got, done = {}, answers()
			local ports = Ports.new({ get_cached_models_status = function() return { "a:1", "b:2" }, true end,
				delete_model = function(tag, on_done) deleted[#deleted + 1] = tag; on_done(true); return true end }, deps())
			ports.delete_models(done)
			helpers.assert_eq(deleted, { "a:1", "b:2" })
			helpers.assert_eq(got, { { n = 1, true } })
			helpers.assert_eq(lines, { line("info", "Deleted 2 model(s) of Ergopti's Ollama.") })
		end)
	end)

	helpers.it("(uninstall-ports-outcomes) an unknown inventory deletes nothing", function()
		with_ports({}, function(Ports, lines)
			for _, answer in ipairs({ { { "a:1" }, false }, { { "a:1" }, 1 }, { "a:1", true }, { nil, true } }) do
				local got, done = answers()
				Ports.new({ get_cached_models_status = function() return answer[1], answer[2] end,
					delete_model = function() error("no model may be deleted") end }, deps()).delete_models(done)
				helpers.assert_eq(got, { { n = 1, false } })
				helpers.assert_eq(table.remove(lines),
					line("error", "The models to delete are not known: Ergopti's Ollama is not running."))
			end
			helpers.assert_eq(lines, {})
		end)
	end)

	helpers.it("(uninstall-ports-outcomes) a refused model is named in the log", function()
		with_ports({}, function(Ports, lines)
			local got, done = answers()
			Ports.new({ get_cached_models_status = function() return { "a:1", "b:2" }, true end,
				delete_model = function(tag, on_done) on_done(tag ~= "b:2"); return true end }, deps()).delete_models(done)
			helpers.assert_eq(got, { { n = 1, false } })
			helpers.assert_eq(lines, { line("error", "The model 'b:2' could not be deleted.") })
		end)
	end)

	helpers.it("(uninstall-ports-outcomes) only a literal stop answer goes on", function()
		with_ports({}, function(Ports, lines)
			for _, case in ipairs({ { true, true }, { 1, false }, { false, false } }) do
				local got, done = answers()
				Ports.new({ stop_runtime = function() return case[1] end }, deps()).stop(done)
				helpers.assert_eq(got, { { n = 1, case[2] } })
			end
			local refused = line("error", "Ergopti's Ollama did not stop; nothing is removed.")
			helpers.assert_eq(lines, { refused, refused }, "a stopped daemon logs no error")
		end)
	end)

	helpers.it("(uninstall-ports-outcomes) removes the runtime folder through the retention", function()
		with_ports({}, function(Ports, lines)
			local asked
			local got, done = answers()
			Ports.new({}, deps({ retention = { remove = function(...)
				asked = pack(...)
				return {}
			end } })).remove_files(true, done)
			helpers.assert_eq(asked.n, 5)
			helpers.assert_eq({ asked[1], asked[2], asked[3], asked[4] }, { { "/data/runtimes/ollama" }, "process port", 900, LABEL })
			helpers.assert_eq(got, {}, "the removal answers later")
			asked[5](true)
			helpers.assert_eq(got, { { n = 1, true } })
			helpers.assert_eq(lines, {})
		end)
	end)
end)

helpers.describe("Linux managed Ollama uninstall port outcomes: refusals", function()
	helpers.it("(uninstall-ports-outcomes) without a folder or a child the removal is refused", function()
		with_ports({}, function(Ports, lines)
			local untouched = { remove = function() error("nothing may be removed") end }
			for _, folder in ipairs({ "", 7, false }) do
				local got, done = answers()
				Ports.new({}, deps({ runtime = function() return folder end, retention = untouched })).remove_files(true, done)
				helpers.assert_eq(got, { { n = 1, false } })
			end
			helpers.assert_eq(lines, {})
			local got, done = answers()
			Ports.new({}, deps({ retention = { remove = function() return nil end } })).remove_files(true, done)
			helpers.assert_eq(got, { { n = 1, false } })
			helpers.assert_eq(lines, { line("error", "The removal of Ergopti's Ollama could not start.") })
		end)
	end)

	helpers.it("(uninstall-ports-outcomes) the defaults remove the pinned plan's folder with the driver's limits", function()
		local resolver, reason = { plan = function() return { runtime = "/home/u/runtimes/ollama" } end }, nil
		local removed, built, active = {}, nil, true
		with_ports({
			luv = "native binding",
			["ai.engine.local_servers.model_download"] = { is_active = function() return active end },
			["ai.engine.ollama.install_resolver"] = { new = function() return resolver, reason end },
			["ai.engine.ollama.runtime_retention"] = { remove = function(...) removed[#removed + 1] = pack(...); return {} end },
			["core.timing.engine.timings"] = { ms = function(section, name) return section .. "." .. name end },
			["ai.engine.policy.process_port"] = { new = function(...) built = pack(...); return "native port" end },
			["core.lifecycle.engine.native_worker_owner"] = "worker owner",
			["core.process.adapters.owned_process"] = "owned process",
		}, function(Ports, lines)
			local ports = Ports.new({ runtime_pending = function() return false end })
			helpers.assert_eq(ports.busy(), true, "the driver's own downloads count")
			active = false
			helpers.assert_eq(ports.busy(), false)
			local got, done = answers()
			ports.remove_files(true, done)
			helpers.assert_eq({ removed[1][1], removed[1][2], removed[1][3], removed[1][4] },
				{ { "/home/u/runtimes/ollama" }, "native port", "llm.dependency_bootstrap_timeout_ms", LABEL })
			helpers.assert_eq(built, { n = 4, "worker owner", "owned process", "native binding", "llm.poll_interval_ms" })
			helpers.assert_eq(got, {})
			for _, plan in ipairs({ { runtime = 7 }, 7 }) do
				resolver = { plan = function() return plan end }
				ports.remove_files(true, done)
			end
			helpers.assert_eq(got, { { n = 1, false }, { n = 1, false } })
			helpers.assert_eq(lines, {})
			resolver, reason = nil, "user_home_unavailable"
			ports.remove_files(true, done)
			helpers.assert_eq(got[3], { n = 1, false })
			helpers.assert_eq(#removed, 1, "no folder was guessed")
			helpers.assert_eq(lines, { line("error", "The Ollama folder could not be resolved: user_home_unavailable.") })
		end)
	end)

	helpers.it("(uninstall-ports-outcomes) the no-model notice is a warning, and its loss is logged", function()
		with_ports({}, function(Ports, lines)
			local shown
			local got = pack(Ports.no_model_notice(function(...) shown = pack(...); return true end, function(key) return "<" .. key .. ">" end))
			helpers.assert_eq(got, { n = 1, false })
			helpers.assert_eq(shown, { n = 2, "<menu.llm.ollama_runtime.no_model>",
				{ title = "<menu.llm.ollama_runtime.title>", level = "warning" } })
			helpers.assert_eq(lines, {})
			for _, notify in ipairs({ function() return false end, function() error(true) end }) do
				helpers.assert_eq(Ports.no_model_notice(notify, function(key) return key end), false)
				helpers.assert_eq(table.remove(lines), line("warn", "The no-model notice was not shown."))
			end
		end)
	end)
end)

helpers.describe("Linux managed Ollama uninstall port outcomes: verdicts", function()
	helpers.it("(uninstall-ports-outcomes) tells a finished and a refused uninstall apart", function()
		with_ports({}, function(Ports, lines)
			for _, case in ipairs({
				{ models = false, stop = true, kept = "kept", level = "success", title = "ollama.uninstall.done_title",
					text = "ollama.uninstall.done", log = line("success", "Ergopti's Ollama is uninstalled.") },
				{ models = true, stop = true, kept = "removed", level = "success", title = "ollama.uninstall.done_title",
					text = "ollama.uninstall.done_models", log = line("success", "Ergopti's Ollama is uninstalled."), before = 1 },
				{ models = false, stop = false, kept = "kept", level = "error", title = "ollama.uninstall.failed_title",
					text = "ollama.uninstall.reason_stop",
					log = line("error", "The uninstall of Ergopti's Ollama stopped at its 'stop' step."), before = 1 },
			}) do
				while #lines > 0 do table.remove(lines) end
				local llm = { runtime_pending = function() return false end, stop_runtime = function() return case.stop end,
					get_cached_models_status = function() return {}, true end }
				local shown, results = {}, {}
				Ports.uninstall(llm, case.models, function(...) shown[#shown + 1] = pack(...); return true end,
					function(key) return key end, deps(), function(result) results[#results + 1] = result end)
				helpers.assert_eq(shown, { { n = 2, case.text, { title = case.title, level = case.level } } })
				helpers.assert_eq(#results, 1)
				helpers.assert_eq(results[1].message, case.text)
				helpers.assert_eq(lines[1], line("start", "Uninstalling Ergopti's Ollama (models " .. case.kept .. ")…"))
				helpers.assert_eq(lines[2 + (case.before or 0)], case.log)
				helpers.assert_eq(#lines, 2 + (case.before or 0))
			end
		end)
	end)

	helpers.it("(uninstall-ports-outcomes) a lost notice is logged and the result still arrives", function()
		with_ports({}, function(Ports, lines)
			for _, notify in ipairs({ function() return 1 end, function() error(true) end }) do
				while #lines > 0 do table.remove(lines) end
				local result
				Ports.uninstall({ runtime_pending = function() return false end, stop_runtime = function() return true end }, false,
					notify, function(key) return key end, deps(), function(value) result = value end)
				helpers.assert_eq(result.ok, true)
				helpers.assert_eq(lines[3], line("warn", "The uninstall notice was not shown."))
			end
			local told = 0
			Ports.uninstall({ runtime_pending = function() return true end }, false, function() told = told + 1; return true end,
				function(key) return key end, deps())
			helpers.assert_eq(told, 1, "the result observer is optional")
		end)
	end)
end)
