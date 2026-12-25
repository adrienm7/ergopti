--- tests/unit/ai/engine/runtimes/test_benchmark.lua

--- ==============================================================================
--- MODULE: AI runtime benchmark — core, runner and Tests row
--- DESCRIPTION:
--- Drives the shared benchmark core and the macOS runner against a fake
--- OpenAI server: no process, no network, no model.
---
--- FEATURES & RATIONALE:
--- 1. The measured request is the app's: basic profile, line stops, thinking
---    off, one 1-token primer before every measured request.
--- 2. single sends one candidate, sequential the app's number of predictions.
--- 3. The runner skips what this Mac cannot run with its reason, measures the
---    rest one pair at a time, stops each server it started, and writes
---    report.md and report.json under the logs folder.
--- 4. Cancel ends the run after the request in flight; the report says so.
--- ==============================================================================

local helpers = require("tests.helpers")

for _, name in ipairs({ "ai.engine.benchmark_core", "ai.engine.runtimes.benchmark_runner",
	"ai.engine.runtimes.control", "ai.engine.runtimes.mtplx", "ai.engine.runtimes.server_lifecycle",
	"ai.ui.benchmark" }) do
	package.loaded[name] = nil
end
local Core = require("ai.engine.benchmark_core")
local Runner = require("ai.engine.runtimes.benchmark_runner")
local Control = require("ai.engine.runtimes.control")
local Json = require("core.text.engine.json")

local OLLAMA = "http://127.0.0.1:11435"
local REPLY = '{"choices":[{"message":{"content":"word"}}],"usage":{"completion_tokens":4}}'





-- ===============================
-- ===============================
-- ======= 1/ Fake Host ==========
-- ===============================
-- ===============================

--- A fake host whose loopback is an Ollama with qwen3.5:4b and qwen3.5:0.8b.
--- @param opts table|nil { arch, memory_gb, on_chat = function(body) }.
--- @return table host
local function fake_host(opts)
	opts = opts or {}
	local paths = require("core.fs.engine.paths")
	local host = { posts = {}, written = {}, clock = 0, dirs = {} }
	function host.arch() return opts.arch or "x86_64" end
	function host.os_major() return 15 end
	function host.pid() return 1 end
	function host.getenv(name) if name == "HOME" then return "/Users/me" end return nil end
	function host.driver_root() return "/drv" end
	function host.shared_path(relative) return paths.shared(relative) end
	function host.read_file(path)
		local handle = io.open(path, "rb")
		if not handle then return nil end
		local content = handle:read("*a")
		handle:close()
		return content
	end
	function host.mode() return nil end
	function host.memory_gb() return opts.memory_gb or 16 end
	function host.free_disk_gb() return 100 end
	function host.logs_dir() return "/logs/" end
	function host.now_ms() host.clock = host.clock + 50 return host.clock end
	function host.make_dir(path) host.dirs[#host.dirs + 1] = path return true end
	function host.write_file(path, content) host.written[path] = content return true end
	function host.spawn() return nil, "no process in tests" end
	function host.after() return function() end end
	function host.probe(url, on_result)
		if url == OLLAMA .. "/api/tags" then
			on_result(200, '{"models":[{"name":"qwen3.5:4b"},{"name":"qwen3.5:0.8b"}]}')
		else
			on_result(0, nil)
		end
	end
	function host.post(url, body, on_result)
		host.posts[#host.posts + 1] = { url = url, body = body }
		if url == OLLAMA .. "/v1/chat/completions" and opts.on_chat then opts.on_chat(Json.decode(body)) end
		on_result(200, url:find("/chat/completions", 1, true) and REPLY or "{}")
	end
	return host
end

--- Installs the fake host on the runner and the runtime control.
local function install(host)
	Runner.set_host(host)
	Control.set_deps({ host = host, mlx_runtime = function() return false end,
		ollama_base_url = function() return OLLAMA end })
end





-- =====================================
-- =====================================
-- ======= 2/ Core =====================
-- =====================================
-- =====================================

helpers.describe("benchmark core — the app's request and the sweep", function()
	helpers.it("builds the app's request: basic profile, line stops, thinking off", function()
		local host = fake_host()
		install(host)
		local data = Runner.load_data()
		local request = Core.build_request(data, "Bonjour Marc, je ", 3, 3, "fr")
		helpers.assert_true(request.messages[1].content:find("Bonjour Marc, je ", 1, true) ~= nil, "the context is sent")
		helpers.assert_eq(#request.temperatures, 3)
		helpers.assert_true(request.temperatures[3] > request.temperatures[1], "variants raise the temperature")
		local body = Json.decode(Core.body(request, "m", request.temperatures[1]))
		helpers.assert_eq(body.chat_template_kwargs.enable_thinking, false)
		helpers.assert_eq(#body.stop, #data.inference.stop_sequences.line)
	end)

	helpers.it("samples typed prefixes at word ends, spread over the sentences", function()
		local prefixes = Core.sample_prefixes({ { language = "en", text = "one two three four" } }, 2)
		helpers.assert_eq(#prefixes, 2)
		helpers.assert_eq(prefixes[1].prefix, "one ")
		helpers.assert_eq(prefixes[2].previous, "one two ")
	end)

	helpers.it("admits by memory share and free disk", function()
		local admission = { ram_share = 0.75, min_free_disk_gb = 1 }
		helpers.assert_eq((Core.admit({ ram_gb = 13 }, { ram_gb = 16, free_disk_gb = 10 }, admission)), false)
		helpers.assert_eq(select(2, Core.admit({ ram_gb = 4 }, { ram_gb = 16, free_disk_gb = 0.5 }, admission)), "disk")
		helpers.assert_eq((Core.admit({ ram_gb = 4 }, { ram_gb = 16, free_disk_gb = 10 }, admission)), true)
	end)

	helpers.it("summarises latencies with nearest-rank percentiles", function()
		helpers.assert_eq(Core.percentile({ 30, 10, 20 }, 0.5), 20)
		helpers.assert_eq(Core.percentile({}, 0.5), nil)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Runner ===================
-- =====================================
-- =====================================

helpers.describe("benchmark runner — one pair at a time, report in the logs folder", function()
	helpers.it("skips what an Intel Mac cannot run and measures the Ollama pairs", function()
		local variants_seen = {}
		local host = fake_host({ on_chat = function(body)
			variants_seen[#variants_seen + 1] = body.max_tokens
		end })
		install(host)
		local finished_run, finished_folder
		local progress = {}
		helpers.assert_true(Runner.start({
			progress = function(text) progress[#progress + 1] = text end,
			finished = function(run, folder) finished_run, finished_folder = run, folder end,
		}))
		helpers.assert_true(finished_run ~= nil, "the fake server answers at once")
		local by_label = {}
		for _, pair in ipairs(finished_run.pairs) do by_label[pair.label] = pair end
		helpers.assert_eq(by_label["mtplx · Qwen3.5-4B"].status, "skipped")
		helpers.assert_eq(by_label["mtplx · Qwen3.5-4B"].reason, "model_browser.reason_mtplx_intel")
		helpers.assert_eq(by_label["mlx · Qwen3.5-4B"].status, "skipped")
		helpers.assert_eq(by_label["ollama · Qwen3.5-4B"].status, "done")
		local data = Runner.load_data()
		helpers.assert_eq(#by_label["ollama · Qwen3.5-4B"].cells, #data.benchmark.sweep.words * #data.benchmark.sweep.strategies)
		-- Each sample: a 1-token primer, then 1 (single) or N (sequential) candidates.
		local primers = 0
		for _, max_tokens in ipairs(variants_seen) do if max_tokens == 1 then primers = primers + 1 end end
		helpers.assert_true(primers > 0, "primers precede the measured requests")
		helpers.assert_true(finished_folder ~= nil and finished_folder:find("/ai%-benchmark/") ~= nil, tostring(finished_folder))
		local report = host.written[finished_folder .. "/report.md"]
		helpers.assert_true(report ~= nil and report:find("ollama · Qwen3.5-4B", 1, true) ~= nil, "report.md lists the pair")
		helpers.assert_true(Json.decode(host.written[finished_folder .. "/report.json"]) ~= nil, "report.json is JSON")
		-- Every loaded Ollama model was unloaded (keep_alive 0).
		local unloads = 0
		for _, post in ipairs(host.posts) do
			if post.url == OLLAMA .. "/api/generate" and post.body:find('"keep_alive":0', 1, true) then unloads = unloads + 1 end
		end
		helpers.assert_eq(unloads, 2, "both Ollama pairs were stopped")
		helpers.assert_eq(Runner.is_running(), false)
		helpers.assert_true(#progress > 0, "progress was reported")
		-- TODO 2026-12-16: the banner read « 3w sequential », « start » and « stop » in every language.
		local I18n = require("core.i18n.engine.i18n")
		local ollama_index, total
		for index, pair in ipairs(Runner.plan()) do
			if pair.label == "ollama · Qwen3.5-4B" then ollama_index = index end
			total = index
		end
		local function has(text)
			for _, line in ipairs(progress) do if line == text then return true end end
			return false
		end
		helpers.assert_true(has(I18n.format("ai_benchmark.progress_start", ollama_index, total, "ollama · Qwen3.5-4B")),
			"the start line is localized")
		helpers.assert_true(has(I18n.format("ai_benchmark.progress_stop", ollama_index, total, "ollama · Qwen3.5-4B")),
			"the stop line is localized")
		local samples = 0
		for _, line in ipairs(progress) do
			helpers.assert_nil(line:find("%dw ", 1), "no English word count: " .. line)
			helpers.assert_nil(line:find(" sequential", 1, true), "no raw strategy token: " .. line)
			if line:find(I18n.get("ai_benchmark.strategy_sequential"), 1, true) then samples = samples + 1 end
		end
		helpers.assert_true(samples > 0, "the sequential cells are named in the user's words")
		helpers.assert_true(I18n.get("ai_benchmark.strategy_sequential") ~= "sequential", "a real sentence, not the token")
	end)

	helpers.it("skips a pair whose model needs more memory than the plan allows", function()
		local host = fake_host({ memory_gb = 4 })
		install(host)
		local plan = Runner.plan()
		for _, pair in ipairs(plan) do
			if pair.label == "ollama · Qwen3.5-4B" then
				helpers.assert_eq(pair.available, false)
				helpers.assert_eq(pair.reason, "ram")
			end
		end
	end)

	helpers.it("a cancel ends the run after the request in flight", function()
		local host = fake_host()
		local count = 0
		host.post = (function(original)
			return function(url, body, on_result)
				count = count + 1
				if count == 3 then Runner.cancel() end
				original(url, body, on_result)
			end
		end)(host.post)
		install(host)
		local finished_run
		Runner.start({ progress = function() end, finished = function(run) finished_run = run end })
		helpers.assert_true(finished_run.cancelled)
		local statuses = {}
		for _, pair in ipairs(finished_run.pairs) do statuses[pair.label] = pair.status end
		helpers.assert_eq(statuses["ollama · Qwen3.5-4B"], "cancelled")
		helpers.assert_eq(statuses["ollama · Qwen3.5-0.8B"], "cancelled")
		Runner.set_host(nil)
		Control.set_deps(nil)
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Tests Row ================
-- =====================================
-- =====================================

helpers.describe("benchmark Tests row — consent, progress, open report", function()
	local function services(answers, runner)
		local env = { alerts = {}, banner_texts = {}, opened = nil }
		env.runner = runner
		env.alert = function(title, body, first)
			env.alerts[#env.alerts + 1] = { title = title, body = body }
			return answers[#env.alerts] == "first" and first or "other"
		end
		env.banner = { show = function(text) env.banner_texts[#env.banner_texts + 1] = text end,
			close = function() env.banner_closed = true end }
		env.open = function(path) env.opened = path end
		env.after = function(_, fn) fn() end
		return env
	end

	helpers.it("asks first, then opens the report from the end dialog", function()
		local Row = require("ai.ui.benchmark")
		local runner = {
			is_running = function() return false end,
			plan = function() return { { label = "ollama · X", available = true }, { label = "mlx · X", available = false, reason = "ram" } } end,
			start = function(hooks)
				hooks.progress("1/2")
				hooks.finished({ cancelled = false, pairs = {} }, "/logs/ai-benchmark/now")
				return true
			end,
		}
		local env = services({ "first", "first" }, runner)
		helpers.assert_true(Row.run(env))
		helpers.assert_true(env.alerts[1].body:find("ollama · X", 1, true) ~= nil, "the consent lists the pairs")
		helpers.assert_true(env.banner_closed, "the banner closes at the end")
		helpers.assert_eq(env.opened, "/logs/ai-benchmark/now/report.md")
	end)

	helpers.it("declining starts nothing, and a click while running offers to stop", function()
		local Row = require("ai.ui.benchmark")
		local started, cancelled = false, false
		local runner = {
			is_running = function() return false end,
			plan = function() return { { label = "ollama · X", available = true } } end,
			start = function() started = true return true end,
			cancel = function() cancelled = true return true end,
		}
		helpers.assert_eq(Row.run(services({ "other" }, runner)), false)
		helpers.assert_eq(started, false)
		runner.is_running = function() return true end
		Row.run(services({ "first" }, runner))
		helpers.assert_eq(cancelled, true)
	end)
end)
