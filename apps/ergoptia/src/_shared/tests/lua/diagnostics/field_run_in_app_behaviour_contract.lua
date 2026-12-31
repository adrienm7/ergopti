--- _shared/tests/lua/diagnostics/field_run_in_app_behaviour_contract.lua

--- ==============================================================================
--- MODULE: In-App Field Run Behaviour
--- DESCRIPTION:
--- The shared in-app run at its own seams: which steps it leaves out and why,
--- each admission refusal, the run a dead driver left behind, its reported
--- done document and the methods installed on a driver's session.
--- ==============================================================================

-- Set by the entry point below, before any case is registered.
local helpers

local InApp = require("diagnostics.engine.field_run.in_app")

local Json = require("core.text.engine.json")

local ISO = "2026-01-02T03:04:05Z"

--- A logger recording formatted lines.
local function recorder()
	local lines = {}
	local logger = {}
	for _, severity in ipairs({ "info", "warn", "error" }) do
		logger[severity] = function(tag, fmt, ...) lines[#lines + 1] = severity .. "|" .. tag .. "|" .. fmt:format(...) end
	end
	return logger, lines
end

--- A session double whose ports record every call.
local function session(over)
	over = over or {}
	local calls = {}
	local result
	result = {
		active = true,
		spec = { steps = { { id = "a", kind = "field_check" }, { id = "g", kind = "guided" } },
			deadline_seconds = { default = 300 } },
		ports = {
			iso_now = function() return ISO end,
			exists = function(path) calls[#calls + 1] = "exists:" .. path; return over.exists == true end,
			make_dir = function(path) calls[#calls + 1] = "make_dir:" .. path; return over.make_dir ~= false end,
		},
		results_dir = function(_, id) return "/r/" .. id end,
		begin = function(_, request, dir, observer)
			calls[#calls + 1] = "begin"
			result.begun = { request = request, dir = dir, observer = observer }
		end,
	}
	return result, calls
end

local function options(calls, over)
	local result = { busy = false, valid_id = function() return true end,
		log = function(id) calls[#calls + 1] = "log:" .. id end }
	for key, value in pairs(over or {}) do result[key] = value end
	return result
end

--- Registers the "in-app field run: selection and admission" cases.
local function describe_admission()
	helpers.describe("in-app field run: selection and admission", function()
		helpers.it("runs the field check steps and lists each other step with its reason", function()
			local run, left = InApp.select({
				{ id = "one", kind = "field_check" },
				{ id = "signed", kind = "field_check", signed_app = true },
				{ id = "guide", kind = "guided" },
				{ id = "boot", kind = "reload" },
				{ id = "ai", kind = "download" },
				{ id = "two", kind = "field_check" },
			})
			helpers.assert_eq(run, { { id = "one", kind = "field_check" }, { id = "two", kind = "field_check" } })
			helpers.assert_eq(left, {
				{ step = "signed", reason = "needs_collector" }, { step = "guide", reason = "needs_person" },
				{ step = "boot", reason = "needs_collector" }, { step = "ai", reason = "needs_collector" },
			})
			helpers.assert_eq(InApp.PREFIX, "app-")
		end)

		helpers.it("begins the run with its identifier, folder, deadline and observer", function()
			local s, calls = session()
			local observer = {}
			local run = InApp.submit(s, observer, options(calls))
			local id = "app-20260102T030405Z"
			helpers.assert_eq(run, { request_id = id, dir = "/r/" .. id, steps = { { id = "a", kind = "field_check" } },
				not_run = { { step = "g", reason = "needs_person" } } })
			helpers.assert_eq(calls, { "exists:/r/" .. id, "make_dir:/r/" .. id, "log:" .. id, "begin" })
			helpers.assert_eq(s.begun.request, { request_id = id, steps = { { id = "a", kind = "field_check" } },
				deadline_seconds = 300 })
			helpers.assert_eq(s.begun.dir, "/r/" .. id)
			helpers.assert_true(rawequal(s.begun.observer, observer))
		end)

		helpers.it("refuses with its reason and begins nothing", function()
			local cases = {
				{ "inactive", function(s) s.active = false end },
				{ "busy", function(s) s.run = {} end },
				{ "busy", function(s) s.pending = 1 end },
				{ "busy", nil, { busy = true } },
				{ "duplicate_request", nil, nil, { exists = true } },
				{ "failed", nil, nil, { make_dir = false } },
			}
			for _, case in ipairs(cases) do
				local s, calls = session(case[4])
				if case[2] then case[2](s) end
				local run, reason = InApp.submit(s, {}, options(calls, case[3]))
				helpers.assert_nil(run, case[1])
				helpers.assert_eq(reason, case[1])
				helpers.assert_nil(s.begun, case[1])
				for _, call in ipairs(calls) do helpers.assert_true(call:sub(1, 3) ~= "log", case[1]) end
			end
		end)

		helpers.it("raises when the identifier breaks the shared rule", function()
			local s, calls = session()
			local seen
			local err = helpers.assert_throws(function()
				InApp.submit(s, {}, options(calls, { valid_id = function(id) seen = id; return false end }))
			end)
			helpers.assert_contains(tostring(err), "field run: the in-app request id breaks the shared rule")
			helpers.assert_eq(seen, "app-20260102T030405Z")
			helpers.assert_eq(calls, {})
		end)

		helpers.it("tells an observer with the event's arguments and reports one that raises", function()
			local got, failed = nil, {}
			local run = { observer = { step_started = function(a, b) got = { a, b } end,
				finished = function() error("boom", 0) end, step_recorded = 5 } }
			local function on_error(event, err) failed[#failed + 1] = event .. ":" .. err end
			InApp.notify(run, "step_started", on_error, 1, "s")
			helpers.assert_eq(got, { 1, "s" })
			InApp.notify(run, "finished", on_error)
			InApp.notify(run, "step_recorded", on_error)
			InApp.notify(nil, "finished", on_error)
			InApp.notify({}, "finished", on_error)
			helpers.assert_eq(failed, { "finished:boom" })
		end)
	end)
end

local FILES = { accepted = "accepted.json", done = "done.json", results = "results" }

local ROOT = "/f/results"

local DIR = ROOT .. "/app-2"

local ACCEPTED = { steps = { "a", "b", "c" } }

--- Finds the interrupted run in a folder described by its documents.
local function find(world)
	local ports = {
		list = function(dir)
			if dir == ROOT then return world.runs or { "app-1", "app-2", "collector", "app-0" } end
			helpers.assert_eq(dir, DIR)
			return world.present
		end,
		read = function(path) return world.files[path] end,
	}
	return InApp.interrupted_run(ports, ROOT, FILES, function(value) return value end)
end

local function world(done, present, extra)
	local result = { files = { [DIR .. "/accepted.json"] = ACCEPTED, [DIR .. "/done.json"] = done },
		present = present or { "01_a.json", "accepted.json" } }
	for key, value in pairs(extra or {}) do result[key] = value end
	return result
end

--- Registers cases of "in-app field run: the run a dead driver left".
local function finding_cases()
	helpers.it("finds the latest in-app run with no done file, stopped at the first step without a result", function()
		helpers.assert_eq(find(world()), { request_id = "app-2", dir = DIR, index = 2, step = "b", total = 3,
			kind = "lost", reason = "no_teardown" })
	end)

	helpers.it("has nothing to tell without an in-app folder, a list or accepted steps", function()
		helpers.assert_nil(find(world(nil, nil, { runs = { "collector", "xapp-3" } })))
		helpers.assert_nil(InApp.interrupted_run({ list = function() return nil end }, ROOT, FILES, nil))
		local broken = world()
		broken.files[DIR .. "/accepted.json"] = "text"
		helpers.assert_nil(find(broken))
		broken.files[DIR .. "/accepted.json"] = { steps = "a" }
		helpers.assert_nil(find(broken))
	end)

	helpers.it("has nothing to tell for a finished, reported, quiet or unreadable done file", function()
		helpers.assert_nil(find(world({ interrupted = false })))
		helpers.assert_nil(find(world({ interrupted = true, reported = true })))
		helpers.assert_nil(find(world("unreadable")))
		helpers.assert_nil(find(world({ interrupted = true, cause = { kind = "cancelled" } })))
		local undecodable = world("garbage")
		local ports = { list = function(dir) return dir == ROOT and { "app-2" } or {} end,
			read = function(path) return undecodable.files[path] end }
		helpers.assert_nil(InApp.interrupted_run(ports, ROOT, FILES,
			function(value) if type(value) == "table" then return value end end))
	end)

	helpers.it("takes its cause from the done file and the step its teardown named", function()
		local done = { interrupted = true, cause = { kind = "reload", reason = "config", step = "c" } }
		helpers.assert_eq(find(world(done)), { request_id = "app-2", dir = DIR, index = 3, step = "c", total = 3,
			kind = "reload", reason = "config", done = done })
		for _, named in ipairs({ "none", "zz", 3 }) do
			local run = find(world({ interrupted = true, cause = { kind = "quit", reason = "x", step = named } }))
			helpers.assert_eq({ run.index, run.step }, { 2, "b" }, tostring(named))
		end
		local bare = find(world({ interrupted = true }))
		helpers.assert_eq({ bare.kind, bare.reason }, { "lost", "no_teardown" })
		local partial = find(world({ interrupted = true, cause = {} }))
		helpers.assert_eq({ partial.kind, partial.reason }, { "lost", "no_teardown" })
	end)

	-- The Windows finder (FieldRun_InterruptedRun) replays the same cases.
	helpers.it("a done file that names no step points at none, whatever the accepted file holds", function()
		local cases = { { nil, 1, "a" }, { { kind = "quit" }, 1, "a" }, { { kind = "quit", step = 3 }, 1, "a" },
			{ { kind = "quit", step = "3" }, 1, "a" }, { { kind = "quit", step = "" }, 2, "" } }
		for position, case in ipairs(cases) do
			local damaged = world(case[1] and { interrupted = true, cause = case[1] }, {})
			damaged.files[DIR .. "/accepted.json"] = { steps = { "a", "", 3 } }
			local run = find(damaged)
			helpers.assert_eq({ run.index, run.step }, { case[2], case[3] }, "case " .. position)
		end
	end)
end

--- Registers cases of "in-app field run: the run a dead driver left".
local function reporting_cases()
	helpers.it("names no step when every accepted one has its result", function()
		local run = find(world(nil, { "01_a.json", "02_b.json", "03_c.json" }))
		helpers.assert_nil(run.index)
		helpers.assert_nil(run.step)
		local listless = world()
		listless.present = nil
		helpers.assert_eq(find(listless).step, "a")
	end)

	helpers.it("marks the run's own done document reported, keeping its order", function()
		local empty = {}
		local done = { interrupted = true, order = { "a" }, pid = 3 }
		helpers.assert_eq(InApp.reported_done({ done = done }, { empty_array = empty }),
			{ interrupted = true, order = { "a" }, pid = 3, reported = true })
		helpers.assert_nil(done.reported, "the read document is not changed")
		for _, order in ipairs({ {}, "x", false }) do
			local document = InApp.reported_done({ done = { order = order or nil } }, { empty_array = empty })
			helpers.assert_true(rawequal(document.order, empty))
		end
	end)

	helpers.it("builds a done document for a run that has none", function()
		local empty = {}
		local base = { schema = 1, pid = 9, finished_at = ISO, empty_array = empty }
		local document = InApp.reported_done({ request_id = "app-2", kind = "lost", reason = "no_teardown", step = "b" },
			base)
		helpers.assert_eq(document, { schema = 1, request_id = "app-2", pid = 9, interrupted = true,
			cause = { kind = "lost", reason = "no_teardown", step = "b" }, finished_at = ISO, verdicts = {}, order = {},
			reported = true })
		helpers.assert_true(rawequal(document.order, empty))
		helpers.assert_eq(InApp.reported_done({ request_id = "app-2" }, base).cause.step, "none")
	end)
end

--- Registers the "in-app field run: the run a dead driver left" cases.
local function describe_interrupted_run()
	helpers.describe("in-app field run: the run a dead driver left", function()
		finding_cases()
		reporting_cases()
	end)
end

--- Registers the "in-app field run: taking the interrupted run" cases.
local function describe_taking()
	helpers.describe("in-app field run: taking the interrupted run", function()
		local spec = { schema = 1, files = { accepted = "accepted.json", done = "done.json", results = "results" } }
		local DIR = "/f/results/app-2"

		local function take(write, over, pid)
			local files = { [DIR .. "/accepted.json"] = '{"steps":["a"]}' }
			for key, value in pairs(over or {}) do files[key] = value end
			local logger, lines = recorder()
			local written = {}
			local run = InApp.take_interrupted({ spec = spec, folder = "/f", pid = pid, ports = {
				list = function(dir) return dir == "/f/results" and { "app-2" } or {} end,
				read = function(path) return files[path] end,
				write = function(path, text) written[path] = text; return write(path, text) end,
				iso_now = function() return ISO end,
			} }, Json, logger, "t")
			return run, written, lines
		end

		helpers.it("writes the reported done file once and warns where the run stopped", function()
			local run, written, lines = take(function() return true end)
			helpers.assert_eq(run.step, "a")
			local text = written[DIR .. "/done.json"]
			helpers.assert_eq(text:sub(-1), "\n")
			helpers.assert_contains(text, '"order":[]')
			local document = Json.decode(text)
			helpers.assert_eq({ document.reported, document.pid, document.schema, document.finished_at },
				{ true, 0, 1, ISO })
			helpers.assert_eq(lines, { "warn|t|In-app field run app-2 was cut short at step a (lost: no_teardown)." })
		end)

		helpers.it("stamps a started session's process id", function()
			local _, written = take(function() return true end, nil, 31)
			helpers.assert_eq(Json.decode(written[DIR .. "/done.json"]).pid, 31)
		end)

		helpers.it("logs a done file it could not write, returning the run all the same", function()
			for _, write in ipairs({ function() return false end, function() error("disk") end, function() return 1 end }) do
				local run, _, lines = take(write)
				helpers.assert_eq(run.request_id, "app-2")
				helpers.assert_eq(lines[1], "error|t|The interrupted field run app-2 could not be marked reported.")
				helpers.assert_eq(#lines, 2)
			end
		end)

		helpers.it("treats an undecodable or non-text file as unreadable", function()
			for _, content in ipairs({ "{", 5 }) do
				local run, written = take(function() return true end, { [DIR .. "/accepted.json"] = content })
				helpers.assert_nil(run)
				helpers.assert_eq(written, {})
			end
			local run = take(function() return true end, { [DIR .. "/done.json"] = "{" })
			helpers.assert_nil(run)
		end)
	end)
end

--- Registers the "in-app field run: installed methods" cases.
local function describe_installed_methods()
	helpers.describe("in-app field run: installed methods", function()
		local function installed(busy)
			local logger, lines = recorder()
			local cancelled = {}
			local Session = {}
			Session.__index = Session
			local ids = {}
			InApp.install(Session, { busy = function() return busy end,
				valid_id = function(self, id) ids[#ids + 1] = { self, id }; return true end,
				cancel = function(self, run) cancelled[#cancelled + 1] = { self, run } end, logger = logger, log = "t" })
			local s = session()
			return setmetatable(s, Session), lines, cancelled, ids
		end

		helpers.it("submits with the driver's busy and identifier rules and logs the request", function()
			local s, lines, _, ids = installed(false)
			local run = s:submit_in_app({})
			helpers.assert_eq(run.request_id, "app-20260102T030405Z")
			helpers.assert_true(rawequal(ids[1][1], s))
			helpers.assert_eq(ids[1][2], run.request_id)
			helpers.assert_eq(lines, { "info|t|In-app field run app-20260102T030405Z requested from the menu." })
			local other = installed(true)
			helpers.assert_eq({ other:submit_in_app({}) }, { nil, "busy" })
		end)

		helpers.it("cancels only a running in-app run", function()
			local s, lines, cancelled = installed(false)
			helpers.assert_eq(s:cancel_in_app(), false)
			s.run = { request = { request_id = "x" } }
			helpers.assert_eq(s:cancel_in_app(), false, "a collector's run has no observer")
			s.run = { request = { request_id = "x" }, observer = {}, abandoned = true }
			helpers.assert_eq(s:cancel_in_app(), false)
			helpers.assert_eq(cancelled, {})
			helpers.assert_eq(lines, {})
			s.run = { request = { request_id = "x" }, observer = {} }
			helpers.assert_eq(s:cancel_in_app(), true)
			helpers.assert_true(rawequal(cancelled[1][1], s) and rawequal(cancelled[1][2], s.run))
			helpers.assert_eq(lines, { "info|t|In-app field run x cancelled by the person." })
		end)

		helpers.it("logs an observer that raises through the session", function()
			local s, lines = installed(false)
			local got
			s:notify({ observer = { finished = function(value) got = value end } }, "finished", 4)
			helpers.assert_eq(got, 4)
			s:notify({ observer = { finished = function() error("boom", 0) end } }, "finished")
			helpers.assert_eq(lines, { "error|t|The field run observer raised on finished: boom" })
		end)
	end)
end

return function(contract_helpers)
	helpers = contract_helpers
	describe_admission()
	describe_interrupted_run()
	describe_taking()
	describe_installed_methods()
end
