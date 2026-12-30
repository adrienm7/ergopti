--- _shared/tests/lua/diagnostics/field_run_session_core_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Field Run Session Core Behaviour
--- DESCRIPTION:
--- The request admission at each boundary, the session's construction rules and
--- the exact port calls of its start, request handling, step sequence and done
--- marker, on a session class with recording doubles.
--- ==============================================================================

-- Set by the entry point below, before any case is registered.
local helpers

local Core = require("diagnostics.engine.field_run.session_core")

local Json = require("core.text.engine.json")

local unpack = table.unpack or unpack

local function raises(fragment, fn)
	helpers.assert_contains(tostring(helpers.assert_throws(fn)), fragment)
end

local SPEC = {
	schema = 1, max_request_bytes = 200, deadline_seconds = { min = 30, max = 600, default = 300 },
	steps = { { id = "a" }, { id = "b" }, { id = "c" } },
	step_by_id = { a = { id = "a" }, b = { id = "b" }, c = { id = "c" } },
	files = { done = "done.json" },
}

local RULES = {
	is_request_id = function(value) return type(value) == "string" and value:match("^r%d+$") ~= nil end,
	allowed_key = function(key)
		return ({ schema = true, request_id = true, steps = true, deadline_seconds = true })[key]
	end,
	all_steps = "all",
}

local function parse(text) return { Core.parse_request(SPEC, text, RULES) } end

local function request(over)
	local values = { schema = 1, request_id = "r1", steps = { "a" } }
	for key, value in pairs(over or {}) do
		values[key] = value
		if value == "absent" then values[key] = nil end
	end
	return Json.encode(values)
end

--- Registers the "field run core: declaration names and requests" cases.
local function describe_requests_and_names()
	helpers.describe("field run core: declaration names and requests", function()
		helpers.it("returns the set of a list of plain distinct names", function()
			local function raise(message) error("spec " .. message, 0) end
			helpers.assert_eq(Core.name_set({ "a_1", "B" }, "kinds", raise), { a_1 = true, B = true })
			for _, bad in ipairs({ {}, "a", false }) do
				raises("spec kinds must be a nonempty list", function() Core.name_set(bad or nil, "kinds", raise) end)
			end
			for _, bad in ipairs({ { "a-b" }, { 1 }, { "a", "a" }, { "" } }) do
				raises("spec kinds holds an invalid or duplicate name", function() Core.name_set(bad, "kinds", raise) end)
			end
		end)

		helpers.it("admits a request with the default deadline, steps in declaration order", function()
			local result = parse(request({ steps = { "c", "a" } }))
			helpers.assert_eq(result, { { request_id = "r1", steps = { { id = "a" }, { id = "c" } }, deadline_seconds = 300 } })
			helpers.assert_eq(parse(request({ steps = { "all" } }))[1].steps, SPEC.steps)
		end)

		helpers.it("admits the deadline bounds and refuses just past them", function()
			helpers.assert_eq(parse(request({ deadline_seconds = 30 }))[1].deadline_seconds, 30)
			helpers.assert_eq(parse(request({ deadline_seconds = 600 }))[1].deadline_seconds, 600)
			for _, bad in ipairs({ 29, 601, 30.5, "60" }) do
				helpers.assert_eq(parse(request({ deadline_seconds = bad })), { nil, "bad_deadline", "r1" }, tostring(bad))
			end
		end)

		helpers.it("admits text up to the size limit", function()
			local text = request()
			local padded = text .. string.rep(" ", SPEC.max_request_bytes - #text)
			helpers.assert_eq(parse(padded)[1].request_id, "r1")
			for _, bad in ipairs({ padded .. " ", "", "{", "3" }) do
				helpers.assert_eq(parse(bad), { nil, "malformed" }, bad)
			end
			helpers.assert_eq(parse(nil), { nil, "malformed" })
			helpers.assert_eq(parse(12), { nil, "malformed" })
		end)

		helpers.it("refuses a malformed request, echoing only a valid identifier", function()
			for _, over in ipairs({ { extra = 1 }, { schema = 2 }, { steps = "a" }, { steps = {} }, { steps = "absent" },
				{ steps = { "a", "a" } }, { steps = { 1 } } }) do
				helpers.assert_eq(parse(request(over)), { nil, "malformed", "r1" }, Json.encode(over))
			end
			for _, over in ipairs({ { request_id = "x" }, { request_id = "absent" }, { request_id = "x", extra = 1 } }) do
				helpers.assert_eq(parse(request(over)), { nil, "malformed" }, Json.encode(over))
			end
		end)

		helpers.it("refuses an unknown step, the all-steps word among others included", function()
			helpers.assert_eq(parse(request({ steps = { "a", "z" } })), { nil, "unknown_step", "r1" })
			helpers.assert_eq(parse(request({ steps = { "all", "a" } })), { nil, "unknown_step", "r1" })
		end)
	end)
end

--- Registers the "field run core: construction" cases.
local function describe_construction()
	helpers.describe("field run core: construction", function()
		local function opts(over)
			local result = { spec = SPEC, folder = "/f", pid = 7, ports = {} }
			for key, value in pairs(over or {}) do
				result[key] = value
				if value == "absent" then result[key] = nil end
			end
			return result
		end

		helpers.it("publishes an idle session carrying its options", function()
			local Session = {}
			Session.__index = Session
			local made = Core.new(Session, opts({ reload_ms = 0 }))
			helpers.assert_true(rawequal(getmetatable(made), Session))
			helpers.assert_eq({ made.spec == SPEC, made.folder, made.pid, made.reload_ms, made.started, made.active },
				{ true, "/f", 7, 0, false, false })
			helpers.assert_nil(made.run)
			helpers.assert_nil(made.pending)
			helpers.assert_nil(made.watcher)
			helpers.assert_nil(Core.new(Session, opts()).reload_ms)
		end)

		helpers.it("refuses each incomplete option", function()
			local cases = {
				{ "field run needs its declaration", { spec = "absent" } },
				{ "field run needs an absolute folder", { folder = "f" } },
				{ "field run needs an absolute folder", { folder = 1 } },
				{ "field run needs this process id", { pid = 0 } },
				{ "field run needs this process id", { pid = "7" } },
				{ "field run needs its ports", { ports = "absent" } },
				{ "field run needs a reload duration of zero or more milliseconds", { reload_ms = -1 } },
				{ "field run needs a reload duration of zero or more milliseconds", { reload_ms = "1" } },
			}
			for _, case in ipairs(cases) do raises(case[1], function() Core.new({}, opts(case[2])) end) end
			raises("field run needs its declaration", function() Core.new({}, nil) end)
		end)
	end)
end

--- A session of a minimal driver class, every port and hook recorded in `log`.
local function driven(over)
	over = over or {}
	local log, lines, timers = {}, {}, {}
	local Session = {}
	Session.__index = Session
	local logger = {}
	for _, severity in ipairs({ "warn", "error", "success" }) do
		logger[severity] = function(tag, fmt, ...) lines[#lines + 1] = severity .. "|" .. tag .. "|" .. fmt:format(...) end
	end
	local hooks = {
		logger = logger, log = "t", driver = "linux",
		parse = function(_, text) log[#log + 1] = "parse:" .. tostring(text); return unpack(over.parsed or {}, 1, 3) end,
		busy = function() return over.busy == true end,
		publish_done = function(_, path, document) log[#log + 1] = "done:" .. path; over.done = document
			return over.done_written ~= false end,
		publish_ready = function(_, document) over.ready = document; log[#log + 1] = "ready"
			return over.ready_written ~= false end,
	}
	if over.after_finish then hooks.after_finish = over.after_finish end
	Core.install(Session, hooks)
	function Session:path(name) return "/f/" .. name end
	function Session:results_dir(id) return "/f/results/" .. id end
	function Session:take_resume() log[#log + 1] = "take_resume"; return over.resumed end
	function Session:close_interrupted() log[#log + 1] = "close_interrupted" end
	function Session:refuse(id, reason) log[#log + 1] = "refuse:" .. tostring(id) .. ":" .. reason end
	function Session:begin(request_value, dir) log[#log + 1] = "begin:" .. dir; over.begun = request_value; return true end
	function Session:resume(run) log[#log + 1] = "resume"; over.resumed_with = run end
	function Session:guard(index) log[#log + 1] = "guard:" .. index end
	function Session:run_step(index, step, continue) log[#log + 1] = "step:" .. index .. ":" .. step
		over.continue = continue end
	function Session:notify(run, event, info, dir) over.notified = { run, event, info, dir } end
	local ports = {
		make_dir = function(path) log[#log + 1] = "make_dir:" .. path; return over.make_dir ~= false end,
		exists = function(path) log[#log + 1] = "exists:" .. path; return (over.exists or {})[path] == true end,
		remove = function(path) log[#log + 1] = "remove:" .. path; return over.remove ~= false end,
		read = function(path) log[#log + 1] = "read:" .. path; return "text" end,
		after = function(ms, fn)
			local handle = {}
			timers[#timers + 1] = { ms = ms, fn = fn, handle = handle }
			if over.no_handle then return nil end
			return handle
		end,
		iso_now = function() return "now" end,
		now_ms = function() return 1500.9 end,
	}
	local s = Core.new(Session, { spec = SPEC, folder = "/f", pid = 7, ports = ports })
	return s, log, lines, timers
end

--- Registers the "field run core: start" cases.
local function describe_start()
	helpers.describe("field run core: start", function()
		helpers.it("prepares the folder, closes an interrupted run and drops a stale request", function()
			local s, log, lines = driven({ exists = { ["/f/request"] = true } })
			helpers.assert_nil(s:open_start("no folder"))
			helpers.assert_eq(s.started, true)
			helpers.assert_eq(log, { "make_dir:/f/results", "take_resume", "close_interrupted", "exists:/f/request",
				"remove:/f/request" })
			helpers.assert_eq(lines, { "warn|t|A stale field run request was left by an earlier session; removed." })
		end)

		helpers.it("keeps a suspended run open and removes nothing without a request", function()
			local resumed = {}
			local s, log, lines = driven({ resumed = resumed })
			helpers.assert_true(rawequal(s:open_start("no folder"), resumed))
			helpers.assert_eq(log, { "make_dir:/f/results", "take_resume", "exists:/f/request" })
			helpers.assert_eq(lines, {})
		end)

		helpers.it("raises the driver's folder error as written, and refuses a second start", function()
			local s = driven({ make_dir = false })
			helpers.assert_eq(helpers.assert_throws(function() s:open_start("no folder") end), "no folder")
			raises("the field run session cannot be started twice", function() s:open_start("x") end)
		end)

		helpers.it("publishes readiness with every step id and becomes active", function()
			local over = {}
			local s, log, _, timers = driven(over)
			s:close_start(nil)
			helpers.assert_eq(s.active, true)
			helpers.assert_eq({ over.ready.schema, over.ready.driver, over.ready.pid }, { 1, "linux", 7 })
			helpers.assert_eq(Json.encode(over.ready.steps), '["a","b","c"]')
			helpers.assert_eq(log, { "ready" })
			helpers.assert_eq(#timers, 0)
		end)

		helpers.it("raises when the readiness cannot be written", function()
			local s = driven({ ready_written = false })
			helpers.assert_eq(helpers.assert_throws(function() s:close_start(nil) end),
				"the field run readiness file could not be written")
		end)

		helpers.it("resumes a suspended run on a fresh turn, only while active", function()
			for _, active in ipairs({ true, false }) do
				local resumed, over = {}, {}
				local s, log, _, timers = driven(over)
				s:close_start(resumed)
				helpers.assert_eq(timers[1].ms, 0)
				helpers.assert_true(rawequal(s.pending, timers[1].handle))
				s.active = active
				timers[1].fn()
				helpers.assert_nil(s.pending)
				helpers.assert_eq(#log, active and 2 or 1)
				if active then helpers.assert_true(rawequal(over.resumed_with, resumed)) end
			end
		end)
	end)
end

--- Registers the "field run core: requests" cases.
local function describe_requests()
	helpers.describe("field run core: requests", function()
		local REQUEST = { request_id = "r1" }

		helpers.it("defers a queued request and handles it only while active", function()
			for _, active in ipairs({ true, false }) do
				local s, log, _, timers = driven()
				s.active = active
				s:queue_request()
				helpers.assert_eq(timers[1].ms, 0)
				helpers.assert_true(rawequal(s.pending, timers[1].handle))
				helpers.assert_eq(log, {})
				timers[1].fn()
				helpers.assert_nil(s.pending)
				helpers.assert_eq(log, active and { "exists:/f/request" } or {})
			end
		end)

		helpers.it("consumes, parses and begins an admitted request", function()
			local over = { exists = { ["/f/request"] = true }, parsed = { REQUEST } }
			local s, log = driven(over)
			helpers.assert_eq(s:handle(), true)
			helpers.assert_eq(log, { "exists:/f/request", "read:/f/request", "remove:/f/request", "parse:text",
				"exists:/f/results/r1", "make_dir:/f/results/r1", "begin:/f/results/r1" })
			helpers.assert_true(rawequal(over.begun, REQUEST))
		end)

		helpers.it("refuses with the reason and identifier of each failed admission", function()
			local cases = {
				{ "refuse:nil:failed", { remove = false, parsed = { REQUEST } } },
				{ "refuse:r2:unknown_step", { parsed = { nil, "unknown_step", "r2" } } },
				{ "refuse:r1:busy", { busy = true, parsed = { REQUEST } } },
				{ "refuse:r1:duplicate_request", { parsed = { REQUEST },
					exists = { ["/f/request"] = true, ["/f/results/r1"] = true } } },
				{ "refuse:r1:failed", { parsed = { REQUEST }, make_dir = false } },
			}
			for _, case in ipairs(cases) do
				local over = case[2]
				over.exists = over.exists or { ["/f/request"] = true }
				local s, log = driven(over)
				helpers.assert_eq(s:handle(), false, case[1])
				helpers.assert_eq(log[#log], case[1])
				helpers.assert_nil(over.begun, case[1])
			end
			local s, log = driven({ exists = { ["/f/request"] = true }, parsed = { REQUEST } })
			s.run = {}
			helpers.assert_eq(s:handle(), false)
			helpers.assert_eq(log[#log], "refuse:r1:busy")
		end)

		helpers.it("does nothing without a request file", function()
			local s, log = driven()
			helpers.assert_eq(s:handle(), false)
			helpers.assert_eq(log, { "exists:/f/request" })
		end)
	end)
end

local function running()
	return { dir = "/f/results/r1", request = { request_id = "r1" }, started_at = "then", started_ms = 1000,
		verdicts = { a = "pass", b = "fail", c = "pass" }, order = { "a", "b", "c" } }
end

--- Registers cases of "field run core: steps and done".
local function step_cases()
	helpers.it("holds the turn's timer on the run until it fires", function()
		local s, _, _, timers = driven()
		local run, ran = { timers = {} }, 0
		s:next_turn(run, function() ran = ran + 1 end)
		helpers.assert_eq(timers[1].ms, 0)
		helpers.assert_eq(run.timers[timers[1].handle], true)
		helpers.assert_eq(ran, 0)
		timers[1].fn()
		helpers.assert_eq(ran, 1)
		helpers.assert_eq(next(run.timers), nil)
	end)

	helpers.it("continues on a port that hands back no timer", function()
		local s, _, _, timers = driven({ no_handle = true })
		local run, ran = { timers = {} }, false
		s:next_turn(run, function() ran = true end)
		timers[1].fn()
		helpers.assert_true(ran)
		helpers.assert_eq(next(run.timers), nil)
	end)

	helpers.it("runs the steps from the given index, one turn apart, then the guard", function()
		local over = {}
		local s, log, _, timers = driven(over)
		s.run = { timers = {}, request = { steps = { "a", "b", "c" } } }
		s:advance(2)
		helpers.assert_eq(log, { "step:2:b" })
		over.continue()
		helpers.assert_eq(log, { "step:2:b" })
		timers[1].fn()
		over.continue()
		timers[2].fn()
		helpers.assert_eq(log, { "step:2:b", "step:3:c", "guard:4" })
	end)

	helpers.it("stops an abandoned or absent run at its next step", function()
		local over = {}
		local s, log, _, timers = driven(over)
		s.run = { timers = {}, request = { steps = { "a", "b" } } }
		s:advance(1)
		s.run.abandoned = true
		over.continue()
		timers[1].fn()
		helpers.assert_eq(log, { "step:1:a" })
		s.run = nil
		s:advance(1)
		helpers.assert_eq(log, { "step:1:a" })
	end)
end

--- Registers cases of "field run core: steps and done".
local function done_cases()
	helpers.it("publishes the done document, frees the session and tells the observer", function()
		local finished = {}
		local over = { after_finish = function(run) finished[#finished + 1] = run end }
		local s, log, lines = driven(over)
		local run = running()
		s.run = run
		helpers.assert_eq(s:finish(), true)
		local done = over.done
		helpers.assert_eq(Json.encode(done.order), '["a","b","c"]')
		done.order = nil
		helpers.assert_eq(done, { schema = 1, request_id = "r1", pid = 7, interrupted = false, started_at = "then",
			finished_at = "now", elapsed_ms = 500, verdicts = run.verdicts, counts = { pass = 2, fail = 1 } })
		helpers.assert_eq(log, { "done:/f/results/r1/done.json", "remove:/f/running" })
		helpers.assert_nil(s.run)
		helpers.assert_eq(over.notified, { run, "finished", { request_id = "r1", interrupted = false }, "/f/results/r1" })
		helpers.assert_eq(lines, { "success|t|Field run r1 finished." })
		helpers.assert_eq(finished, { run })
	end)

	helpers.it("logs a done marker that was not written", function()
		local s, _, lines = driven({ done_written = false })
		s.run = running()
		helpers.assert_eq(s:finish(), false)
		helpers.assert_eq(lines, { "error|t|Field run r1 finished, but its done marker was not written." })
	end)
end

--- Registers the "field run core: steps and done" cases.
local function describe_steps_and_done()
	helpers.describe("field run core: steps and done", function()
		step_cases()
		done_cases()
	end)
end

return function(contract_helpers)
	helpers = contract_helpers
	describe_requests_and_names()
	describe_construction()
	describe_start()
	describe_requests()
	describe_steps_and_done()
end
