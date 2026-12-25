--- tests/unit/ai/engine/runtimes/test_benchmark_runner_orchestration.lua

--- ==============================================================================
--- MODULE: AI Runtime Benchmark Runner Orchestration (macOS)
--- DESCRIPTION:
--- Runs ai/engine/runtimes/benchmark_runner.lua over a faked runtime control,
--- measuring core and host: which pairs are admitted and why, the order of
--- start, measure and stop, what a cancel or a failed start leaves in the
--- report, and when no report is written.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Json = require("core.text.engine.json")

local MODULES = {
	"ai.engine.runtimes.benchmark_runner", "ai.engine.runtimes.control", "ai.engine.benchmark_core",
	"ai.adapters.runtime_host", "core.logger.engine.logger",
}

local MODELS = {
	{ name = "no families" },
	{ families = { { name = "no models" }, { models = {
		{ name = "other", hardware_requirements = { ollama = { ram_gb = 99 } } },
		{ name = "small", hardware_requirements = { ollama = { ram_gb = 2 }, mlx = { ram_gb = 3 } } },
		{ name = "bare" },
	} } } },
}

local PAIRS = {
	{ runtime = "ollama", model = "small" },
	{ runtime = "mlx", model = "small" },
	{ runtime = "vllm", model = "small" },
	{ runtime = "ollama", model = "bare" },
}

--- Loads the runner over fakes.
--- @param scenario function Receives (Runner, world).
local function with_runner(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local world = {
			admits = {}, starts = {}, stops = {}, sweeps = {}, written = {}, dirs = {}, progress = {},
			finished = {}, posts = {}, clock = 0, logs_dir = "/logs/", ram = 16.4, disk_asked = {},
			files = {
				["models.json"] = Json.encode(MODELS),
				["benchmark.json"] = Json.encode({ pairs = PAIRS, admission = { ram_share = 0.5 } }),
				["defaults.json"] = '{"d":1}', ["inference.json"] = '{"i":1}',
				["profiles.json"] = '{"p":1}', ["local_servers.json"] = '{"l":1}',
			},
			runtimes = {
				{ id = "ollama", available = true },
				{ id = "mlx", available = false, reason = "runtime_missing" },
			},
			make_ok = true, write_ok = {},
		}
		local logger
		logger, world.logs = LogFixture.new()
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["ai.engine.runtimes.control"] = {
			REASON_UNKNOWN_RUNTIME = "unknown_runtime",
			available_runtimes = function() return world.runtimes end,
			start = function(request, on_ready) world.starts[#world.starts + 1] = { request = request, done = on_ready } end,
			stop = function(session, callback) world.stops[#world.stops + 1] = { session = session, done = callback } end,
		}
		package.loaded["ai.engine.benchmark_core"] = {
			admit = function(need, machine, admission)
				world.admits[#world.admits + 1] = { need = need, machine = machine, admission = admission }
				if need == nil then return false, "no_requirements" end
				return true
			end,
			run_sweep = function(ports, session, data, hooks, done)
				world.sweeps[#world.sweeps + 1] = { ports = ports, session = session, data = data, hooks = hooks, done = done }
			end,
			report_markdown = function(run, t) return "md:" .. #run.pairs .. ":" .. type(t) end,
			report_json = function(run) return "json:" .. #run.pairs end,
		}
		local host = {
			shared_path = function(relative) return relative:match("^ai/data/(.+)$") end,
			read_file = function(name) return world.files[name] end,
			memory_gb = function() return world.ram end,
			free_disk_gb = function(path) world.disk_asked[#world.disk_asked + 1] = path return 42 end,
			logs_dir = function() return world.logs_dir end,
			make_dir = function(path) world.dirs[#world.dirs + 1] = path return world.make_ok end,
			write_file = function(path, content)
				world.written[#world.written + 1] = { path = path, content = content }
				return world.write_ok[path:match("[^/]+$")] ~= false
			end,
			now_ms = function() return world.clock end,
			post = function(url, body, on_result) world.posts[#world.posts + 1] = { url = url, body = body, done = on_result } end,
		}
		world.host = host
		local Runner = require("ai.engine.runtimes.benchmark_runner")
		Runner.set_host(host)
		world.hooks = {
			progress = function(text) world.progress[#world.progress + 1] = text end,
			finished = function(run, folder) world.finished[#world.finished + 1] = { run = run, folder = folder } end,
		}
		scenario(Runner, world)
	end)
end

local function text(key, ...)
	return require("core.i18n.engine.i18n").format(key, ...)
end

helpers.describe("benchmark runner plan", function()
	helpers.it("loads each shared data file under its name", function()
		with_runner(function(Runner)
			local data = Runner.load_data()
			helpers.assert_eq(data.defaults.d, 1)
			helpers.assert_eq(data.inference.i, 1)
			helpers.assert_eq(data.profiles.p, 1)
			helpers.assert_eq(data.local_servers.l, 1)
			helpers.assert_eq(#data.benchmark.pairs, #PAIRS)
			helpers.assert_eq(#data.models, 2)
		end)
	end)

	helpers.it("raises for a data file that is missing, malformed or unresolvable", function()
		for _, breakage in ipairs({
			function(world) world.files["profiles.json"] = nil end,
			function(world) world.files["profiles.json"] = "{ broken" end,
			function(world) world.host.shared_path = function() return nil end end,
		}) do
			with_runner(function(Runner, world)
				breakage(world)
				local ok, err = pcall(Runner.load_data)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("is missing or malformed", 1, true) ~= nil)
			end)
		end
	end)

	helpers.it("says for each pair whether this Mac runs it and why not", function()
		with_runner(function(Runner, world)
			local plan, machine = Runner.plan()
			helpers.assert_eq(plan[1].label, "ollama · small")
			helpers.assert_eq(plan[1].runtime, "ollama")
			helpers.assert_eq(plan[1].model, "small")
			helpers.assert_eq(plan[1].available, true)
			helpers.assert_nil(plan[1].reason)
			helpers.assert_eq(plan[2].available, false)
			helpers.assert_eq(plan[2].reason, "runtime_missing")
			helpers.assert_eq(plan[3].available, false)
			helpers.assert_eq(plan[3].reason, "unknown_runtime")
			helpers.assert_eq(plan[4].available, false)
			helpers.assert_eq(plan[4].reason, "no_requirements")
			helpers.assert_eq(#world.admits, 2, "only a runtime that runs is weighed")
			helpers.assert_eq(world.admits[1].need.ram_gb, 2, "the requirement of this model on this runtime")
			helpers.assert_eq(world.admits[1].admission.ram_share, 0.5)
			helpers.assert_eq(machine.ram_gb, 16.4)
			helpers.assert_eq(machine.free_disk_gb, 42)
			helpers.assert_eq(world.disk_asked[1], "/logs/")
			world.logs_dir = nil
			Runner.plan()
			helpers.assert_eq(world.disk_asked[2], "/")
		end)
	end)
end)

helpers.describe("benchmark runner run", function()
	helpers.it("measures one pair at a time and stops its server before the next", function()
		with_runner(function(Runner, world)
			helpers.assert_eq(Runner.is_running(), false)
			helpers.assert_eq(Runner.cancel(), false)
			helpers.assert_eq(Runner.start(world.hooks), true)
			helpers.assert_eq(Runner.is_running(), true)
			helpers.assert_eq(Runner.start(world.hooks), false, "one run at a time")
			helpers.assert_eq(#world.starts, 1)
			helpers.assert_eq(world.starts[1].request.runtime, "ollama")
			helpers.assert_eq(world.starts[1].request.model, "small")
			helpers.assert_eq(world.progress[1], text("ai_benchmark.progress_start", 1, 4, "ollama · small"))
			local session = { id = "s" }
			world.starts[1].done(true, nil, session)
			local sweep = world.sweeps[1]
			helpers.assert_true(sweep.session == session)
			helpers.assert_eq(sweep.data.defaults.d, 1)
			helpers.assert_eq(sweep.hooks.cancelled(), false)

			local answered
			world.clock = 100
			sweep.ports.post("http://x", "body", function(...) answered = { ... } end)
			helpers.assert_eq(world.posts[1].url, "http://x")
			helpers.assert_eq(world.posts[1].body, "body")
			world.clock = 350
			world.posts[1].done(200, "reply")
			helpers.assert_eq(answered[1], 200)
			helpers.assert_eq(answered[2], "reply")
			helpers.assert_eq(answered[3], 250, "the latency of this request")

			sweep.hooks.progress(2, 5, { words = 3, strategy = "single" })
			sweep.hooks.progress(0, 5, { words = 4, strategy = "sequential" })
			local i18n = require("core.i18n.engine.i18n")
			helpers.assert_eq(world.progress[2], text("ai_benchmark.progress_cell", 1, 4, "ollama · small", 3,
				i18n.get("ai_benchmark.strategy_single"), 3, 5))
			helpers.assert_eq(world.progress[3], text("ai_benchmark.progress_cell", 1, 4, "ollama · small", 4,
				i18n.get("ai_benchmark.strategy_sequential"), 1, 5))
			local ok, err = pcall(sweep.hooks.progress, 0, 1, { words = 1, strategy = "burst" })
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("unknown sweep strategy burst", 1, true) ~= nil)

			local cells = { { words = 3 } }
			sweep.done(cells, false)
			helpers.assert_eq(world.progress[4], text("ai_benchmark.progress_stop", 1, 4, "ollama · small"))
			helpers.assert_true(world.stops[1].session == session)
			helpers.assert_eq(#world.finished, 0, "the next pair waits for the server to stop")
			world.stops[1].done()
			local run = world.finished[1].run
			helpers.assert_eq(run.pairs[1].status, "done")
			helpers.assert_true(run.pairs[1].cells == cells)
			helpers.assert_eq(run.pairs[2].status, "skipped")
			helpers.assert_eq(run.pairs[2].reason, "runtime_missing")
			helpers.assert_eq(run.pairs[2].label, "mlx · small")
			helpers.assert_eq(#run.pairs, 4)
			helpers.assert_eq(run.cancelled, false)
			helpers.assert_eq(run.machine.ram_gb, "16")
			helpers.assert_true(run.started_at:match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d$") ~= nil)
			helpers.assert_eq(Runner.is_running(), false)
			local started = LogFixture.find(world.logs, "start", "started: 4 pair(s)")
			helpers.assert_eq(started and started.tag, "ai.engine.runtimes.benchmark_runner")
			helpers.assert_true(LogFixture.find(world.logs, "info", "pair mlx · small skipped: runtime_missing.") ~= nil)
		end)
	end)
end)

helpers.describe("benchmark runner report", function()
	helpers.it("writes both reports in a timestamped folder of the logs folder", function()
		with_runner(function(Runner, world)
			world.runtimes = {}
			Runner.start(world.hooks)
			local folder = world.finished[1].folder
			helpers.assert_true(folder:match("^/logs/ai%-benchmark/%d%d%d%d%-%d%d%-%d%d_%d%d%-%d%d%-%d%d$") ~= nil, folder)
			helpers.assert_eq(world.dirs[1], folder)
			helpers.assert_eq(world.written[1].path, folder .. "/report.md")
			helpers.assert_eq(world.written[1].content, "md:4:function")
			helpers.assert_eq(world.written[2].path, folder .. "/report.json")
			helpers.assert_eq(world.written[2].content, "json:4")
			helpers.assert_true(LogFixture.find(world.logs, "success", "finished; report: " .. folder) ~= nil)
		end)
	end)

	helpers.it("gives no report folder when any part of it cannot be written", function()
		for _, breakage in ipairs({
			function(world) world.make_ok = false end,
			function(world) world.write_ok["report.md"] = false end,
			function(world) world.write_ok["report.json"] = false end,
		}) do
			with_runner(function(Runner, world)
				world.runtimes = {}
				breakage(world)
				Runner.start(world.hooks)
				helpers.assert_nil(world.finished[1].folder)
				helpers.assert_true(LogFixture.find(world.logs, "error", "could not be written to /logs/ai-benchmark/") ~= nil)
			end)
		end
	end)

	helpers.it("finishes without a logs folder, a memory size or a finished hook", function()
		with_runner(function(Runner, world)
			world.runtimes, world.logs_dir, world.ram = {}, nil, nil
			Runner.start(world.hooks)
			helpers.assert_nil(world.finished[1].folder)
			helpers.assert_nil(world.finished[1].run.machine.ram_gb)
			helpers.assert_eq(#world.written, 0)
			helpers.assert_eq(LogFixture.count(world.logs, "error"), 0)
			helpers.assert_eq(Runner.start({ progress = function() end }), true)
			helpers.assert_eq(Runner.is_running(), false)
		end)
	end)
end)

helpers.describe("benchmark runner failed, cancelled and replaced runs", function()
	helpers.it("records a pair whose server does not start and moves on", function()
		with_runner(function(Runner, world)
			Runner.start(world.hooks)
			world.starts[1].done(false, "timeout")
			local run = world.finished[1].run
			helpers.assert_eq(run.pairs[1].status, "failed")
			helpers.assert_eq(run.pairs[1].reason, "timeout")
			helpers.assert_eq(#world.sweeps, 0)
			helpers.assert_eq(#world.stops, 0)
		end)
	end)

	helpers.it("lists every pair left unmeasured after a cancel", function()
		with_runner(function(Runner, world)
			Runner.start(world.hooks)
			world.starts[1].done(true, nil, {})
			helpers.assert_eq(Runner.cancel(), true)
			helpers.assert_eq(world.sweeps[1].hooks.cancelled(), true)
			world.sweeps[1].done({}, true)
			world.stops[1].done()
			local run = world.finished[1].run
			helpers.assert_eq(run.pairs[1].status, "cancelled")
			helpers.assert_eq(#run.pairs, 4)
			for index = 2, 4 do
				helpers.assert_eq(run.pairs[index].status, "cancelled")
				helpers.assert_eq(run.pairs[index].model, PAIRS[index].model)
				helpers.assert_eq(run.pairs[index].runtime, PAIRS[index].runtime)
				helpers.assert_eq(run.pairs[index].label, PAIRS[index].runtime .. " · " .. PAIRS[index].model)
			end
			helpers.assert_eq(#world.starts, 1)
			helpers.assert_true(LogFixture.find(world.logs, "info", "cancel requested") ~= nil)
			helpers.assert_true(LogFixture.find(world.logs, "success", "finished (cancelled)") ~= nil)
		end)
	end)

	helpers.it("forgets a run in progress when the host is replaced", function()
		with_runner(function(Runner, world)
			Runner.start(world.hooks)
			Runner.set_host(world.host)
			helpers.assert_eq(Runner.is_running(), false)
		end)
	end)
end)
