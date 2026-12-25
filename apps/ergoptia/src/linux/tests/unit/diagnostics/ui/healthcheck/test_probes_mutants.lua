--- tests/unit/diagnostics/ui/healthcheck/test_probes_mutants.lua

--- ==============================================================================
--- MODULE: Diagnostics Probes Cancellation And Refusals (Linux)
--- DESCRIPTION:
--- What a run owes when a probe is refused, its page goes away between two
--- probes or it is cancelled: every native owner cancelled, a named failure and
--- the lines the log keeps.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "diagnostics.ui.healthcheck.probes"
local REFUSED = "HTTP request refused"
local NO_TIMER = "Timer could not be started"

local SCHEMA = { probes = {
	github_api = { url = "https://g.invalid", timeout_ms = 1 },
	ai_health = { paths = { ollama = "/v" }, timeout_ms = 1 },
	system_details = { timeout_ms = 1 },
	cpu_load = { sample_ms = 100 },
	proxy_pac = { timeout_ms = 1 },
} }

--- The scriptable ports; world fields decide what each one answers.
local function ports(w)
	local function child(executable, args, _, done)
		if w.refuse == executable then
			return nil, "refused", { cancel = function() w.cancelled[#w.cancelled + 1] = "cleanup" end,
				on_settled = function() end }
		end
		w.children[#w.children + 1] = { key = args[#args], done = done }
		return { cancel = function() w.cancelled[#w.cancelled + 1] = executable end }
	end
	return {
		["core.network.adapters.http_client"] = { HAS_ASYNC = true,
			get = function(url, _, _, done) w.requests[url] = done; return not w.refuse_http end,
			cancel = function(owner) w.cancelled[#w.cancelled + 1] = owner end },
		["core.process.adapters.shell_runner"] = { HAS_ASYNC = true, run_async = child,
			has_command = function() return true end },
		["core.events.timer_scheduler"] = { HAS_ASYNC = true,
			after = function(_, fn) w.fire = w.fire or fn; return { armed = not w.disarmed } end,
			cancel = function() w.cancelled[#w.cancelled + 1] = "timer" end },
		["core.fs.engine.regular_file_reader"] = { read_source = function(path)
			return path:find("self", 1, true) and "1 (a) S 1 1 1 0 -1 0 0 0 0 0 7 3 0\n" or "cpu  1 2 3 4\n"
		end },
		["diagnostics.ui.healthcheck.bridge"] = { configuration_context = function() return {} end },
		["diagnostics.engine.healthcheck.configuration"] = { probe = function() return w.configured, {} end },
		["core.logger.engine.monotonic"] = { now_ms = function() return 0 end },
	}
end

--- Runs body(start, w, Probes) over those ports and a recording logger.
local function probing(body)
	local w = { requests = {}, children = {}, cancelled = {}, lines = {}, answers = {} }
	local previous = {}
	for name, port in pairs(ports(w)) do previous[name], package.loaded[name] = { package.loaded[name] }, port end
	local logger = require("core.logger.engine.shim")
	local levels = {}
	for _, level in ipairs({ "trace", "done", "error" }) do
		levels[level] = logger[level]
		logger[level] = function(tag, template, ...)
			local text = string.format(template, ...)
			w.lines[#w.lines + 1] = { level = level, tag = tag, text = text }
			-- Answers and native cancellations share one sequence, so their order shows.
			if level == "done" then w.cancelled[#w.cancelled + 1] = text:match("'(.-)'") end
		end
	end
	local loaded = package.loaded[MODULE]
	local ok, err = xpcall(function()
		local Probes = helpers.load_module(MODULE)
		local function start(options, state)
			local engine = { is_enabled = function() return true end, get_backend = function() return "ollama" end,
				get_base_url = function() return "http://ai" end }
			return Probes.start(SCHEMA, { logs_dir = "/l" }, state or { llm = engine },
				function(id, result, sections) w.answers[id] = { result = result, sections = sections } end, options)
		end
		body(start, w, Probes)
	end, debug.traceback)
	package.loaded[MODULE] = loaded
	for level, fn in pairs(levels) do logger[level] = fn end
	for name, held in pairs(previous) do package.loaded[name] = held[1] end
	if not ok then error(err, 0) end
end

--- Answers the two desktop proxy queries.
local function answer_proxy(w, url)
	w.children[#w.children].done({ ok = true, stdout = "'auto'" })
	w.children[#w.children].done({ ok = true, stdout = "'" .. url .. "'" })
end

--- How often a value occurs in a list.
local function count(list, value)
	local n = 0
	for _, item in ipairs(list) do if item == value then n = n + 1 end end
	return n
end

--- The done lines of one probe, joined.
local function answered(w, id)
	local out = {}
	for _, line in ipairs(w.lines) do
		if line.level == "done" and line.text:find("'" .. id .. "'", 1, true) then out[#out + 1] = line.text end
	end
	return table.concat(out, "\n")
end

helpers.describe("diagnostics probes (linux): cancelling every owner", function()
	helpers.it("cancels each client, child and timer and answers each open probe", function()
		probing(function(start, w)
			local run = start()
			answer_proxy(w, "http://pac")
			run.cancel()
			helpers.assert_eq(w.cancelled, { "diagnostics.pac", "gsettings", "gsettings", "proxy_pac", "timer", "cpu_load",
				"df", "system_details", "diagnostics.ai", "ai_health", "diagnostics.github", "github_api", "timer",
				"configuration" }, "newest first, each owner once")
			for _, id in ipairs({ "configuration", "github_api", "ai_health", "system_details", "cpu_load", "proxy_pac" }) do
				helpers.assert_eq(answered(w, id), "Probe '" .. id .. "' answered: cancelled (0 ms).")
			end
			for _, line in ipairs(w.lines) do
				helpers.assert_eq(line.tag, "healthcheck.probes")
				helpers.assert_true(line.level ~= "error", line.text)
			end
		end)
	end)

	helpers.it("keeps every earlier canceller beside a refused child's cleanup", function()
		probing(function(start, w)
			w.refuse = "df"
			start().cancel()
			helpers.assert_eq(count(w.cancelled, "cleanup"), 1)
			helpers.assert_eq(count(w.cancelled, "diagnostics.ai"), 1)
		end)
	end)
end)

helpers.describe("diagnostics probes (linux): refusals and failures", function()
	helpers.it("names a refused HTTP request for each HTTP probe", function()
		probing(function(start, w)
			w.refuse_http = true
			start()
			answer_proxy(w, "http://pac")
			for _, id in ipairs({ "github_api", "ai_health", "proxy_pac" }) do
				local result = w.answers[id].result
				helpers.assert_eq({ result.state, result.detail }, { "error", REFUSED }, id)
			end
		end)
	end)

	helpers.it("names a timer that could not be armed", function()
		probing(function(start, w)
			w.disarmed = true
			start()
			for _, id in ipairs({ "configuration", "cpu_load" }) do
				local result = w.answers[id].result
				helpers.assert_eq({ result.state, result.detail }, { "error", NO_TIMER }, id)
			end
		end)
	end)

	helpers.it("answers a failed df as an error", function()
		probing(function(start, w)
			start()
			for _, item in ipairs(w.children) do
				if item.key == "/l" then item.done({ ok = false, error = "no", stdout = "" }) end
			end
			helpers.assert_eq(w.answers.system_details.result.state, "error")
		end)
	end)

	for _, case in ipairs({
		{ "no status", { error = "curl boom" }, "error", "curl boom" },
		{ "status one", { status = 1, error = "x" }, "error", "HTTP 1" },
		{ "a bare timeout", { status = 0, error = "timeout" }, "timeout" },
	}) do
		helpers.it("classifies a failed request with " .. case[1], function()
			probing(function(start, w)
				start()
				w.requests["https://g.invalid"](case[2])
				local result = w.answers.github_api.result
				helpers.assert_eq({ result.state, result.detail }, { case[3], case[4] })
			end)
		end)
	end

	helpers.it("fetches whatever non-empty PAC URL the desktop holds", function()
		probing(function(start, w)
			start()
			answer_proxy(w, "mutated")
			helpers.assert_true(w.requests["mutated"] ~= nil)
		end)
	end)
end)

helpers.describe("diagnostics probes (linux): log detail and samples", function()
	for _, case in ipairs({
		{ "a success carrying a detail", { state = "ok", detail = "fine" }, "ok (0 ms)." },
		{ "a failure with an empty detail", { state = "error", detail = "" }, "error (0 ms)." },
	}) do
		helpers.it("adds nothing to the log for " .. case[1], function()
			probing(function(start, w)
				w.configured = case[2]
				start({ local_only = true })
				w.fire()
				helpers.assert_eq(answered(w, "configuration"), "Probe 'configuration' answered: " .. case[3])
			end)
		end)
	end

	helpers.it("measures a single elapsed tick", function()
		probing(function(_, _, Probes)
			helpers.assert_eq(Probes.cpu_shares({ total = 0, idle = 0, process = 0 }, { total = 1, idle = 0, process = 1 }),
				{ system = 100, process = 100 })
		end)
	end)
end)

helpers.describe("diagnostics probes (linux): a page that goes away", function()
	--- An admission check answering false on the listed calls only.
	local function gone_on(...)
		local refused, calls = {}, 0
		for _, index in ipairs({ ... }) do refused[index] = true end
		return function() calls = calls + 1; return not refused[calls] end
	end

	helpers.it("launches nothing further once a probe was refused", function()
		for _, call in ipairs({ 1, 2 }) do
			probing(function(start, w)
				local run = start({ current = gone_on(call) })
				helpers.assert_eq(run.cancelled, true)
				helpers.assert_eq(next(w.requests), nil)
				helpers.assert_eq(#w.children, 0)
			end)
		end
	end)

	helpers.it("cancels a local run whose page left while it started", function()
		probing(function(start)
			helpers.assert_eq(start({ local_only = true, current = gone_on(2) }).cancelled, true)
		end)
	end)

	helpers.it("still returns the cancelled run, whichever probe noticed", function()
		for _, call in ipairs({ 3, 7, 9 }) do
			probing(function(start)
				local run = start({ current = gone_on(call) })
				helpers.assert_eq(type(run), "table", "call " .. call)
				helpers.assert_eq(run.cancelled, true)
			end)
		end
	end)
end)
