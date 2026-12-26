--- tests/unit/diagnostics/engine/field_run/test_guided_behaviour.lua

--- ==============================================================================
--- MODULE: Developer Field Run, Guided Steps Behaviour
--- DESCRIPTION:
--- The declaration refusals at their bounds, the observation rule case by case
--- and the runner's exact ports traffic: the prompt written, the answer files
--- removed, the deadline boundary and one finish per step.
--- ==============================================================================

local helpers = require("tests.helpers")
local Guided = require("diagnostics.engine.field_run.guided")
local Json = require("core.text.engine.json")

local function copy(source, changes)
	local result = {}
	for key, value in pairs(source) do result[key] = value end
	for key, value in pairs(changes or {}) do
		if value == "nil" then result[key] = nil else result[key] = value end
	end
	return result
end

local function refused(fn, arg, fragment)
	local ok, err = pcall(fn, arg)
	helpers.assert_eq(ok, false, fragment)
	helpers.assert_contains(tostring(err), fragment)
end

local SECTION = { prompt = "prompt.json", answer = "answer_1.json", poll_seconds = 1 }
local OBSERVE = { id = "s", mode = "observe", gesture = "Press it", gesture_seconds = 10, deadline_seconds = 30,
	check = "c", ["until"] = { condition = "rises", steps = { "n" } } }
local ATTEST = { id = "s", mode = "attest", gesture = "Look", gesture_seconds = 10, deadline_seconds = 30 }

helpers.describe("guided declaration: bounds", function()
	helpers.it("accepts the minimal section and refuses each missing part", function()
		Guided.validate_section(SECTION)
		refused(Guided.validate_section, nil, "the guided section is missing")
		for _, key in ipairs({ "prompt", "answer" }) do
			for _, bad in ipairs({ "nil", "a/b", "", 3 }) do
				refused(Guided.validate_section, copy(SECTION, { [key] = bad }),
					"guided." .. key .. " must be a plain file name")
			end
		end
		for _, bad in ipairs({ "nil", 0, 1.5, "2" }) do
			refused(Guided.validate_section, copy(SECTION, { poll_seconds = bad }),
				"poll_seconds must be a positive integer")
		end
	end)

	helpers.it("accepts both modes at the minimum bound", function()
		Guided.validate_step(OBSERVE)
		Guided.validate_step(ATTEST)
		Guided.validate_step(copy(ATTEST, { check = "c" }))
		Guided.validate_step(copy(OBSERVE, { ["until"] = { condition = "rises", steps = { "a_1" },
			steady = { "b" } } }))
	end)

	helpers.it("refuses each malformed step by name", function()
		refused(Guided.validate_step, copy(ATTEST, { mode = "other" }), "guided step s has an unknown mode")
		for _, bad in ipairs({ "nil", "  ", 4 }) do
			refused(Guided.validate_step, copy(ATTEST, { gesture = bad }), "says no gesture")
		end
		local bounds = "needs gesture_seconds of at least 10 and a deadline 20 s beyond it"
		for _, changes in ipairs({ { gesture_seconds = 9 }, { gesture_seconds = 10.5 }, { gesture_seconds = "nil" },
			{ deadline_seconds = 29 } }) do
			refused(Guided.validate_step, copy(ATTEST, changes), bounds)
		end
		refused(Guided.validate_step, copy(ATTEST, { check = 1 }), "names a check that is not a name")
		refused(Guided.validate_step, copy(ATTEST, { ["until"] = {} }), "attests and so observes nothing")
		refused(Guided.validate_step, copy(OBSERVE, { check = "nil" }), "observes no check")
		for _, bad in ipairs({ "nil", { condition = "falls", steps = { "n" } }, { condition = "rises" },
			{ condition = "rises", steps = {} }, { condition = "rises", steps = { "N" } },
			{ condition = "rises", steps = { "1a" } }, { condition = "rises", steps = { 3 } } }) do
			refused(Guided.validate_step, copy(OBSERVE, { ["until"] = bad }), "needs until =")
		end
		refused(Guided.validate_step, copy(OBSERVE, { ["until"] = { condition = "rises", steps = { "n" },
			steady = {} } }), "has a steady list")
	end)
end)

helpers.describe("guided observation", function()
	helpers.it("reads the leading number of each value shape", function()
		for _, case in ipairs({ { 7, 7 }, { "12", 12 }, { "4:mouseMoved", 4 }, { "delivered:2", 2 },
			{ "my_count:8", 8 }, { "none", false }, { "a1:2", false } }) do
			helpers.assert_eq(Guided.leading_number(case[1]) or false, case[2], tostring(case[1]))
		end
		helpers.assert_nil(Guided.leading_number(nil))
	end)

	helpers.it("indexes only well-formed report steps", function()
		local item = { id = "a", state = "info", value = "1" }
		helpers.assert_eq(Guided.steps_of({ steps = { item, "x", { id = 3 } } }), { a = item })
		for _, bad in ipairs({ "x", {}, { steps = "x" } }) do helpers.assert_eq(Guided.steps_of(bad), {}) end
		helpers.assert_eq(Guided.steps_of(nil), {})
	end)

	local function observe(steps, before, now, steady)
		local observed, codes = Guided.observe({ steps = steps, steady = steady }, before, now)
		return observed, table.concat(codes, ",")
	end
	local function v(value, state) return { value = value, state = state or "info" } end

	helpers.it("needs every named count strictly above its baseline", function()
		helpers.assert_eq(observe({ "a" }, { a = v("2") }, { a = v("3") }), true)
		helpers.assert_eq(observe({ "a" }, { a = v("2") }, { a = v("2") }), false)
		helpers.assert_eq(observe({ "a" }, { a = v("2") }, { a = v("1") }), false)
		helpers.assert_eq(observe({ "a" }, {}, { a = v("1") }), true)
		helpers.assert_eq(observe({ "a" }, {}, { a = v("0") }), false)
		helpers.assert_eq(observe({ "a" }, {}, {}), false)
		helpers.assert_eq(observe({ "a" }, { a = v("none") }, { a = v("1") }), true)
		helpers.assert_eq(observe({ "a", "b" }, {}, { a = v("1") }), false)
		helpers.assert_eq(observe({ "a", "b" }, {}, { a = v("1"), b = v("1") }), true)
	end)

	helpers.it("takes a new failure as the outcome, not one already in the baseline", function()
		helpers.assert_eq(observe({ "a", "b" }, {}, { a = v("0", "fail") }), true)
		helpers.assert_eq(observe({ "a" }, { a = v("0", "info") }, { a = v("0", "fail") }), true)
		helpers.assert_eq(observe({ "a" }, { a = v("0", "fail") }, { a = v("0", "fail") }), false)
		helpers.assert_eq(observe({ "a" }, { a = v("0", "fail") }, { a = v("1", "fail") }), true)
	end)

	helpers.it("names each steady count that rose, in the declared order", function()
		local observed, codes = observe({ "a" }, { b = v("1"), c = v("1"), d = v("1") },
			{ a = v("1"), b = v("2"), c = v("1"), d = v("5") }, { "d", "c", "b" })
		helpers.assert_eq(observed, true)
		helpers.assert_eq(codes, "rose_d,rose_b")
	end)
end)

--- A world of in-memory ports with a clock that only the test moves.
local function world(options)
	local w = { files = {}, removed = {}, writes = {}, timers = {}, cancelled = {}, now = 1000, checks = {},
		results = {}, active = true }
	w.ports = {
		write = function(path, text)
			w.writes[#w.writes + 1] = { path = path, text = text }
			return options.written ~= false
		end,
		read = function(path)
			local text = w.files[path]
			if text == nil then return nil, "absent" end
			return text, "ok"
		end,
		remove = function(path)
			w.removed[#w.removed + 1] = path
			w.files[path] = nil
		end,
		after = function(seconds, callback)
			w.timers[#w.timers + 1] = { seconds = seconds, callback = callback }
			return "timer" .. #w.timers
		end,
		cancel = function(handle) w.cancelled[#w.cancelled + 1] = handle end,
		now_ms = function() return w.now end,
	}
	w.ctx = { prompt_path = "P", answer_path = "A", request_id = "r1", schema = 3, poll_seconds = 2,
		active = function() return w.active end, ports = w.ports,
		run_check = function(check, callback)
			w.checks[#w.checks + 1] = check
			local answer = table.remove(options.reports, 1) or options.last
			callback(answer[1], answer[2], answer[3])
		end }
	w.run = function(step)
		Guided.run(step, w.ctx, function(verdict, codes, report)
			w.results[#w.results + 1] = { verdict = verdict, codes = table.concat(codes, ","), report = report }
		end)
	end
	--- Fires the latest timer.
	w.tick = function() w.timers[#w.timers].callback() end
	w.answer = function(step_id, answer) w.files.A = Json.encode({ step = step_id, answer = answer }) end
	return w
end

local function counted(n, verdict, codes)
	return { verdict or "pass", codes or {}, { steps = { { id = "n", state = "info", value = tostring(n) } } } }
end

helpers.describe("guided run: observe", function()
	helpers.it("reads the baseline, writes the exact prompt and polls at the period", function()
		local w = world({ reports = { counted(1) }, last = counted(1) })
		w.files.A = "stale"
		w.run(OBSERVE)
		helpers.assert_eq(w.removed, { "A" })
		helpers.assert_eq(w.checks, { "c" })
		helpers.assert_eq(w.writes[1].path, "P")
		helpers.assert_eq(w.writes[1].text:sub(-1), "\n")
		helpers.assert_eq(Json.decode(w.writes[1].text), { schema = 3, request_id = "r1", step = "s", mode = "observe",
			gesture = "Press it", seconds = 10, answers = { "skip" } })
		helpers.assert_eq(w.timers[1].seconds, 2)
	end)

	helpers.it("settles with the check's verdict and codes, removes both files and finishes once", function()
		local final = counted(2, "pass", { "k" })
		local w = world({ reports = { counted(1), final } })
		w.run(OBSERVE)
		w.tick()
		helpers.assert_eq(w.results, { { verdict = "pass", codes = "gesture_observed,k", report = final[3] } })
		helpers.assert_eq(w.removed, { "A", "P", "A" })
		helpers.assert_eq(#w.timers, 1)
	end)

	helpers.it("waits until the deadline exactly, then asks for a person", function()
		local w = world({ reports = {}, last = counted(1) })
		w.run(OBSERVE)
		w.now = 10999
		w.tick()
		helpers.assert_eq(#w.results, 0)
		helpers.assert_eq(#w.timers, 2)
		w.now = 11000
		w.tick()
		helpers.assert_eq(w.results[1].verdict, "needs_person")
		helpers.assert_eq(w.results[1].codes, "gesture_not_observed_10s")
	end)

	helpers.it("ignores an answer other than skip while observing", function()
		local w = world({ reports = {}, last = counted(1) })
		w.run(OBSERVE)
		w.answer("s", "pass")
		w.tick()
		helpers.assert_eq(#w.results, 0)
		w.answer("s", "skip")
		w.tick()
		helpers.assert_eq(w.results[1].verdict, "skip")
		helpers.assert_eq(w.results[1].codes, "skipped_by_person")
		helpers.assert_eq(#w.checks, 2, "the skip runs no further check")
	end)

	helpers.it("fails an unwritten prompt without scheduling a poll", function()
		local baseline = counted(1)
		local w = world({ reports = { baseline }, written = false })
		w.run(OBSERVE)
		helpers.assert_eq(w.results, { { verdict = "fail", codes = "prompt_unwritten", report = baseline[3] } })
		helpers.assert_eq(#w.timers, 0)
	end)

	helpers.it("removes the prompt and stays silent once the run is abandoned", function()
		local w = world({ reports = {}, last = counted(1) })
		w.run(OBSERVE)
		w.active = false
		w.tick()
		helpers.assert_eq(#w.results, 0)
		helpers.assert_eq(w.removed, { "A", "P" })
		helpers.assert_eq(#w.checks, 1)
	end)
end)

helpers.describe("guided run: attest", function()
	local function attest(options, step)
		local w = world(options)
		w.run(step or ATTEST)
		return w
	end

	helpers.it("offers the three answers and runs no check before one", function()
		local w = attest({ reports = {} })
		helpers.assert_eq(Json.decode(w.writes[1].text).answers, { "pass", "fail", "skip" })
		helpers.assert_eq(#w.checks, 0)
		w.tick()
		helpers.assert_eq(#w.results, 0)
		helpers.assert_eq(#w.timers, 2)
	end)

	helpers.it("settles a person's answer without a check", function()
		for _, answer in ipairs({ "pass", "fail" }) do
			local w = attest({ reports = {} })
			w.answer("s", answer)
			w.tick()
			helpers.assert_eq(w.results, { { verdict = answer, codes = "attested_" .. answer } })
		end
	end)

	helpers.it("drops a foreign, unknown or malformed answer and waits", function()
		local w = attest({ reports = {} })
		for _, text in ipairs({ Json.encode({ step = "t", answer = "pass" }),
			Json.encode({ step = "s", answer = "yes" }), "{", "3" }) do
			w.files.A = text
			w.tick()
		end
		helpers.assert_eq(#w.results, 0)
		helpers.assert_eq(#w.timers, 5)
		helpers.assert_eq(w.files.A, nil, "a read answer is consumed")
	end)

	helpers.it("names no answer at the deadline", function()
		local w = attest({ reports = {} })
		w.now = 11000
		w.tick()
		helpers.assert_eq(w.results, { { verdict = "needs_person", codes = "no_answer_10s" } })
	end)

	helpers.it("keeps a fail answer over passing evidence and fails a pass over other evidence", function()
		local step = copy(ATTEST, { check = "c" })
		local w = attest({ reports = { counted(1, "pass", { "e" }) } }, step)
		w.answer("s", "fail")
		w.tick()
		helpers.assert_eq(w.results[1].verdict, "fail")
		helpers.assert_eq(w.results[1].codes, "attested_fail,e")
		w = attest({ reports = { counted(1, "skip", { "e" }) } }, step)
		w.answer("s", "pass")
		w.tick()
		helpers.assert_eq(w.results[1].verdict, "fail")
		helpers.assert_eq(w.results[1].codes, "attested_pass,e,evidence_skip")
	end)
end)
