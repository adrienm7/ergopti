--- tests/unit/diagnostics/ui/healthcheck/test_probes_behaviour.lua

--- ==============================================================================
--- MODULE: Diagnostics Probes Boundaries (Linux)
--- DESCRIPTION:
--- The exact requests, commands and answers of each probe at their edges: HTTP
--- status boundaries and bodies, the proxy queries, the processor samples, the
--- configuration timer and the run's own admission and cancellation.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "diagnostics.ui.healthcheck.probes"
local USER_AGENT = require("core.text._generated.identifiers").product_names.app .. "-Diagnostics"

local STAT = "cpu  100 0 0 300 0 0 0 0 0 0\n"
local OWN = "1 (a) S 1 1 1 0 -1 0 0 0 0 0 7 3 0 0 20 0 1 0 1\n"

local CONFIG = {
	probes = {
		github_api = { url = "https://h.invalid/r", timeout_ms = 11 },
		ai_health = { paths = { ollama = "/v", mlx = "/m" }, timeout_ms = 12 },
		system_details = { timeout_ms = 13 },
		cpu_load = { sample_ms = 500 },
		proxy_pac = { timeout_ms = 14 },
	},
}

--- Runs body(Probes, w) over recorded adapters.
--- @param body function
local function with_probes(body)
	local w = { requests = {}, children = {}, timers = {}, logs = {}, now = 1000, http = true, shell = true, timer = true,
		proc = { ["/proc/stat"] = STAT, ["/proc/self/stat"] = OWN }, answers = {}, order = {}, cancelled = {} }
	local stubs = {
		["core.network.adapters.http_client"] = setmetatable({
			get = function(url, headers, options, done)
				w.requests[#w.requests + 1] = { url = url, headers = headers, options = options, done = done }
				return true
			end,
			cancel = function(owner) w.cancelled[#w.cancelled + 1] = owner end,
		}, { __index = function(_, key) if key == "HAS_ASYNC" then return w.http end end }),
		["core.process.adapters.shell_runner"] = setmetatable({
			has_command = function() return true end,
			run_async = function(executable, args, options, done)
				if w.refuse then return nil, "refused " .. executable end
				w.children[#w.children + 1] = { executable = executable, args = args, options = options, done = done }
				return { cancel = function() w.cancelled[#w.cancelled + 1] = executable end }
			end,
		}, { __index = function(_, key) if key == "HAS_ASYNC" then return w.shell end end }),
		["core.events.timer_scheduler"] = setmetatable({
			after = function(delay, fn) w.timers[#w.timers + 1] = { delay = delay, fn = fn, armed = true }; return w.timers[#w.timers] end,
			cancel = function() w.cancelled[#w.cancelled + 1] = "timer" end,
		}, { __index = function(_, key) if key == "HAS_ASYNC" then return w.timer end end }),
		["core.fs.engine.regular_file_reader"] = { read_source = function(path) return w.proc[path] end },
		["core.logger.engine.monotonic"] = { now_ms = function() return w.now end },
		["core.network.engine.pac_check"] = { judge = function(status, body, err)
			w.judged = { status, body, err }
			return w.verdict or "ok", "verdict text"
		end },
		["diagnostics.ui.healthcheck.bridge"] = { configuration_context = function(schema, overrides)
			return { schema = schema, overrides = overrides }
		end },
		["diagnostics.engine.healthcheck.configuration"] = { probe = function(context)
			w.context = context
			if w.probe_raises then error("first line\nsecond line") end
			return { state = "ok" }, { configuration = { items = {} } }
		end },
	}
	local saved, saved_module = {}, package.loaded[MODULE]
	for name, stub in pairs(stubs) do saved[name], package.loaded[name] = package.loaded[name], stub end
	local logger = require("core.logger.engine.shim")
	local real = {}
	for _, level in ipairs({ "trace", "done", "error" }) do
		real[level] = logger[level]
		logger[level] = function(_, message, ...) w.logs[#w.logs + 1] = level .. ": " .. string.format(message, ...) end
	end
	local ok, err = xpcall(function()
		local Probes = helpers.load_module(MODULE)
		w.start = function(state, options, paths)
			return Probes.start(CONFIG, paths or { logs_dir = "/l" }, state or {}, function(id, result, sections)
				w.answers[id] = { result = result, sections = sections }
				w.order[#w.order + 1] = id
			end, options)
		end
		body(Probes, w)
	end, debug.traceback)
	for level, fn in pairs(real) do logger[level] = fn end
	for name in pairs(stubs) do package.loaded[name] = saved[name] end
	package.loaded[MODULE] = saved_module
	if not ok then error(err, 0) end
end

--- A daemon state with an AI engine.
local function ai(backend, enabled)
	return { llm = { is_enabled = function() return enabled ~= false end, get_backend = function() return backend end,
		get_base_url = function() return "http://ai" end } }
end

--- The child running an executable, the last one when several did.
local function child(w, executable)
	local found
	for _, item in ipairs(w.children) do if item.executable == executable then found = item end end
	return found
end

--- The request to a URL.
local function request(w, url)
	for _, item in ipairs(w.requests) do if item.url == url then return item end end
end

helpers.describe("diagnostics probes (linux): processor samples", function()
	helpers.it("reads idle with iowait, stops at steal and needs four counters", function()
		with_probes(function(Probes)
			helpers.assert_eq(Probes.cpu_times("cpu  1 2 3 4 5 6 7 8 900 900\n", OWN), { total = 36, idle = 9, process = 10 })
			helpers.assert_eq(Probes.cpu_times("cpu  1 2 3 4\n", OWN), { total = 10, idle = 4, process = 10 })
			helpers.assert_nil(Probes.cpu_times("cpu  1 2 3\n", OWN))
			helpers.assert_nil(Probes.cpu_times("intr 1\n", OWN))
			helpers.assert_nil(Probes.cpu_times(STAT, "1 (a) S 1 1 1 0 -1 0 0 0 0 0 7\n"), "no stime")
			helpers.assert_nil(Probes.cpu_times(STAT, "1 (a) S 1 1 1 0 -1 0 0 0 0 0\n"), "no utime")
			helpers.assert_nil(Probes.cpu_times(STAT, nil))
		end)
	end)

	helpers.it("rounds shares to a tenth and refuses a clock that went back", function()
		with_probes(function(Probes)
			local before = { total = 0, idle = 0, process = 0 }
			helpers.assert_eq(Probes.cpu_shares(before, { total = 3, idle = 1, process = 2 }), { system = 66.7, process = 66.7 })
			helpers.assert_nil(Probes.cpu_shares(before, before), "no elapsed time measures nothing")
			helpers.assert_nil(Probes.cpu_shares({ total = 5, idle = 0, process = 0 }, { total = 4, idle = 0, process = 0 }))
		end)
	end)

	helpers.it("waits sample_ms and says which reading failed", function()
		with_probes(function(_, w)
			w.start()
			local timer
			for _, item in ipairs(w.timers) do if item.delay == 0.5 then timer = item end end
			w.proc = {}
			timer.fn()
			helpers.assert_eq(w.answers.cpu_load.result.detail, "no processor time was measured between the two samples")
			helpers.assert_eq(w.answers.cpu_load.result.state, "error")
		end)
		with_probes(function(_, w)
			w.proc = {}
			w.start()
			helpers.assert_eq(w.answers.cpu_load.result.detail, "/proc/stat or /proc/self/stat could not be read")
		end)
	end)
end)

helpers.describe("diagnostics probes (linux): HTTP answers", function()
	helpers.it("sends GitHub's headers and timeout", function()
		with_probes(function(_, w)
			w.start()
			local sent = w.requests[1]
			helpers.assert_eq(sent.url, "https://h.invalid/r")
			helpers.assert_eq(sent.headers, { ["User-Agent"] = USER_AGENT, ["Accept"] = "application/vnd.github+json" })
			helpers.assert_eq(sent.options, { timeout_ms = 11, owner = "diagnostics.github", https_only = true })
		end)
	end)

	for _, case in ipairs({
		{ "a body that is not JSON", "nope", "HTTP 200" },
		{ "an empty body", "", "HTTP 200" },
		{ "no remaining count", '{"resources":{"core":{"limit":60}}}', "HTTP 200" },
		{ "no limit", '{"resources":{"core":{"remaining":1}}}', "HTTP 200" },
		{ "both counts", '{"resources":{"core":{"remaining":0,"limit":60}}}', "HTTP 200, 0/60" },
	}) do
		helpers.it("reports GitHub with " .. case[1], function()
			with_probes(function(_, w)
				w.start()
				w.requests[1].done({ status = 200, body = case[2] })
				helpers.assert_eq(w.answers.github_api.sections, { network = { github_api = case[3] } })
			end)
		end)
	end

	for _, case in ipairs({
		{ { status = 503, error = "x" }, { state = "error", detail = "HTTP 503" } },
		{ { status = 201 }, { state = "error", detail = "HTTP 201" } },
		{ { status = 0, error = "curl: resolve" }, { state = "error", detail = "curl: resolve" } },
		{ { error = "operation timeout" }, { state = "timeout" } },
	}) do
		helpers.it("names a failed GitHub request: " .. tostring(case[2].detail or case[2].state), function()
			with_probes(function(_, w)
				w.start()
				w.requests[1].done(case[1])
				local result = w.answers.github_api.result
				helpers.assert_eq({ result.state, result.detail }, { case[2].state, case[2].detail })
			end)
		end)
	end

	helpers.it("accepts any 2xx from the AI and names the status without a version", function()
		for _, case in ipairs({ { 200, "ok", "HTTP 200" }, { 299, "ok", "HTTP 299" }, { 199, "error" }, { 300, "error" } }) do
			with_probes(function(_, w)
				w.start(ai("ollama"))
				local sent = request(w, "http://ai/v")
				helpers.assert_eq(sent.headers, {})
				helpers.assert_eq(sent.options, { timeout_ms = 12, owner = "diagnostics.ai" })
				sent.done({ status = case[1], body = '{"version":5}' })
				helpers.assert_eq(w.answers.ai_health.result.state, case[2])
				if case[3] then helpers.assert_eq(w.answers.ai_health.sections.ai.ai_health, case[3]) end
			end)
		end
	end)

	helpers.it("answers disabled or unsupported without asking a server", function()
		local broken = ai("ollama"); broken.llm.get_backend = function() error("x") end
		local nourl = ai("ollama"); nourl.llm.get_base_url = nil
		for _, case in ipairs({ { {}, "disabled" }, { { llm = {} }, "disabled" }, { ai("ollama", false), "disabled" },
			{ broken, "unsupported" }, { nourl, "unsupported" }, { ai("mlx"), "unsupported" } }) do
			with_probes(function(_, w)
				w.start(case[1])
				helpers.assert_eq(w.answers.ai_health.result.state, case[2])
				helpers.assert_eq(#w.requests, 1)
			end)
		end
	end)
end)

helpers.describe("diagnostics probes (linux): child processes", function()
	helpers.it("asks df for the logs folder and names its failure", function()
		with_probes(function(_, w)
			w.start()
			local df = child(w, "df")
			helpers.assert_eq(df.args, { "-Pk", "/l" })
			helpers.assert_eq(df.options, { timeout_ms = 13 })
			df.done({ ok = false, error = "exit 1", stdout = "" })
			helpers.assert_eq(w.answers.system_details.result.detail, "df: exit 1")
			helpers.assert_eq(w.answers.system_details.sections, { system = {} })
		end)
	end)

	helpers.it("leaves the free space unknown on an unreadable df answer", function()
		with_probes(function(_, w)
			w.start()
			child(w, "df").done({ ok = true, stdout = "nothing\n" })
			helpers.assert_eq(w.answers.system_details.result.state, "ok")
			helpers.assert_nil(w.answers.system_details.sections.system.disk_free)
		end)
	end)

	helpers.it("answers at once without a logs folder or a started child", function()
		with_probes(function(_, w)
			w.start({}, nil, {})
			helpers.assert_eq(w.answers.system_details.result.state, "ok")
			helpers.assert_nil(child(w, "df"))
		end)
		with_probes(function(_, w)
			w.refuse = true
			w.start()
			helpers.assert_eq(w.answers.system_details.result.detail, "df: refused df")
			helpers.assert_eq(w.answers.proxy_pac.sections.network.proxy_pac, "No PAC configured")
		end)
	end)

	helpers.it("reads the desktop proxy mode, then its URL, and fetches the PAC", function()
		with_probes(function(_, w)
			w.start()
			local mode = child(w, "gsettings")
			helpers.assert_eq(mode.args, { "get", "org.gnome.system.proxy", "mode" })
			helpers.assert_eq(mode.options, { timeout_ms = 14 })
			mode.done({ ok = true, stdout = "'auto'\n" })
			local url = child(w, "gsettings")
			helpers.assert_eq(url.args, { "get", "org.gnome.system.proxy", "autoconfig-url" })
			url.done({ ok = true, stdout = "'http://pac'\n" })
			local sent = request(w, "http://pac")
			helpers.assert_eq(sent.headers, { ["User-Agent"] = USER_AGENT })
			helpers.assert_eq(sent.options, { timeout_ms = 14, owner = "diagnostics.pac" })
			sent.done({ status = 201, body = "b", error = "e" })
			helpers.assert_eq(w.judged, { 201, "b", "e" })
			helpers.assert_eq(w.answers.proxy_pac.sections.network.proxy_pac, "verdict text")
		end)
	end)

	helpers.it("answers the PAC verdict as an error detail", function()
		with_probes(function(_, w)
			w.verdict = "error"
			w.start()
			child(w, "gsettings").done({ ok = true, stdout = "'auto'" })
			child(w, "gsettings").done({ ok = true, stdout = "'http://pac'" })
			request(w, "http://pac").done({ status = 200 })
			helpers.assert_eq(w.answers.proxy_pac.result.detail, "verdict text")
			helpers.assert_nil(w.answers.proxy_pac.sections)
		end)
	end)

	for _, case in ipairs({ { "a failed mode query", { ok = false, stdout = "'auto'" } },
		{ "a manual proxy", { ok = true, stdout = "'manual'" } } }) do
		helpers.it("finds no PAC after " .. case[1], function()
			with_probes(function(_, w)
				w.start()
				child(w, "gsettings").done(case[2])
				helpers.assert_eq(w.answers.proxy_pac.sections.network.proxy_pac, "No PAC configured")
				helpers.assert_eq(#w.requests, 1)
			end)
		end)
	end
end)

helpers.describe("diagnostics probes (linux): child processes", function()
	helpers.it("finds no PAC when the URL is empty", function()
		with_probes(function(_, w)
			w.start()
			child(w, "gsettings").done({ ok = true, stdout = "'auto'" })
			child(w, "gsettings").done({ ok = true, stdout = "''" })
			helpers.assert_eq(w.answers.proxy_pac.sections.network.proxy_pac, "No PAC configured")
		end)
	end)

	for _, missing in ipairs({ "shell", "http" }) do
		helpers.it("cannot check the PAC without asynchronous " .. missing, function()
			with_probes(function(_, w)
				w[missing] = false
				w.start()
				helpers.assert_eq(w.answers.proxy_pac.result.state, "unsupported")
				helpers.assert_nil(child(w, "gsettings"))
			end)
		end)
	end
end)

helpers.describe("diagnostics probes (linux): the run", function()
	helpers.it("times each answer to the nearest millisecond and publishes it once", function()
		with_probes(function(_, w)
			w.start()
			w.now = 1002.5
			w.requests[1].done({ status = 500 })
			w.requests[1].done({ status = 200, body = "{}" })
			helpers.assert_eq(w.answers.github_api.result.ms, 3)
			helpers.assert_eq(w.answers.github_api.result.state, "error")
			local seen = 0
			for _, id in ipairs(w.order) do if id == "github_api" then seen = seen + 1 end end
			helpers.assert_eq(seen, 1)
			local joined = table.concat(w.logs, "\n")
			helpers.assert_contains(joined, "trace: Probe 'github_api' started…")
			helpers.assert_contains(joined, "done: Probe 'github_api' answered: error (3 ms): HTTP 500.")
		end)
	end)

	helpers.it("logs no detail for a success or an empty one", function()
		with_probes(function(_, w)
			w.start()
			w.requests[1].done({ status = 200, body = "{}" })
			child(w, "df").done({ ok = true, stdout = "" })
			local joined = table.concat(w.logs, "\n")
			helpers.assert_contains(joined, "done: Probe 'github_api' answered: ok (0 ms).")
			helpers.assert_contains(joined, "done: Probe 'system_details' answered: ok (0 ms).")
		end)
	end)

	helpers.it("answers a raising probe with the first line of its error", function()
		with_probes(function(_, w)
			local state = ai("ollama")
			state.llm.is_enabled = function() error("broken engine") end
			w.start(state)
			helpers.assert_eq(w.answers.ai_health.result.state, "error")
			helpers.assert_contains(w.answers.ai_health.result.detail, "broken engine")
			helpers.assert_nil(w.answers.ai_health.result.detail:find("\n", 1, true))
		end)
	end)

	helpers.it("reads the configuration on the deferred timer and reports its failure as settled", function()
		with_probes(function(_, w)
			local overrides = { marker = true }
			w.start({}, { local_only = true, overrides = overrides })
			helpers.assert_eq(#w.requests + #w.children, 0)
			helpers.assert_eq(#w.timers, 1)
			helpers.assert_eq(w.timers[1].delay, require("core.timing.engine.timings").sec("ui", "healthcheck_probe_defer_ms"))
			w.timers[1].fn()
			helpers.assert_true(w.context.schema == CONFIG and w.context.overrides == overrides)
			helpers.assert_eq(w.answers.configuration.sections, { configuration = { items = {} } })
		end)
		with_probes(function(_, w)
			w.probe_raises = true
			w.start({}, { local_only = true })
			w.timers[1].fn()
			local result = w.answers.configuration.result
			helpers.assert_eq({ result.state, result.cleanup }, { "error", "settled" })
			helpers.assert_contains(result.detail, "first line")
			helpers.assert_nil(result.detail:find("second line", 1, true))
		end)
	end)

	helpers.it("starts nothing for a page that is not current", function()
		for _, current in ipairs({ function() return false end, function() return 1 end, function() error("gone") end }) do
			with_probes(function(_, w)
				local run = w.start({}, { current = current })
				helpers.assert_eq(run.cancelled, true)
				helpers.assert_eq(#w.timers + #w.requests + #w.children, 0)
			end)
		end
	end)
end)

helpers.describe("diagnostics probes (linux): the run", function()
	helpers.it("cancels in reverse order, once, past a canceller that raises", function()
		with_probes(function(_, w)
			local run = w.start()
			package.loaded["core.network.adapters.http_client"].cancel = function() error("cancel boom") end
			run.cancel()
			run.cancel()
			helpers.assert_eq(w.cancelled, { "gsettings", "timer", "df", "timer" })
			local errors = 0
			for _, line in ipairs(w.logs) do
				if line:find("error: A diagnostics probe could not be canceled: ", 1, true) then errors = errors + 1 end
			end
			helpers.assert_eq(errors, 1)
			helpers.assert_eq(w.order, { "ai_health" }, "no cancelled probe publishes")
		end)
	end)
end)
