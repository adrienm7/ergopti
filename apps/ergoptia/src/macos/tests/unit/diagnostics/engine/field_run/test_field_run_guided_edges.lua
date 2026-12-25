--- tests/unit/diagnostics/engine/field_run/test_field_run_guided_edges.lua

--- ==============================================================================
--- MODULE: Guided Step Edges (macOS)
--- DESCRIPTION:
--- Each refusal names the declaration's reader, a late port answer after the
--- step settled changes nothing, a skip wins over any observation and each
--- turn of the step is logged.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULE = "diagnostics.engine.field_run.guided"
local HERE = "^.-test_field_run_guided_edges%.lua:%d+: "

local function observe_step(extra)
	local step = { id = "g", mode = "observe", gesture = "Swipe", gesture_seconds = 30, deadline_seconds = 120,
		check = "taps", ["until"] = { condition = "rises", steps = { "count" } } }
	for key, value in pairs(extra or {}) do step[key] = value end
	return step
end

--- Runs body over a fresh module with a logger that records its lines.
local function fresh(body)
	helpers.with_stub_scope({ "core.logger.engine.logger", MODULE }, function()
		local lines, logger = {}, {}
		for _, level in ipairs({ "info", "warn" }) do
			logger[level] = function(_, format, ...) lines[#lines + 1] = level .. " " .. string.format(format, ...) end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded[MODULE] = nil
		body(require(MODULE), lines)
	end)
end

--- A recording context: timers run by hand, the check answers when told.
local function context()
	local world = { now = 0, timers = {}, cancels = 0, files = {}, checks = {}, finished = {}, active = true }
	local ports = {
		now_ms = function() return world.now end,
		after = function(_, fn) world.timers[#world.timers + 1] = fn; return fn end,
		cancel = function() world.cancels = world.cancels + 1 end,
		remove = function(path) world.files[path] = nil end,
		write = function(path, text) world.files[path] = text; return true end,
		read = function(path)
			if world.files[path] == nil then return nil, "absent" end
			return world.files[path], world.status or "ok"
		end,
	}
	world.ctx = { ports = ports, prompt_path = "/p", answer_path = "/a", request_id = "r", schema = 1,
		poll_seconds = 2, active = function() return world.active end,
		run_check = function(_, callback) world.checks[#world.checks + 1] = callback end }
	world.finish = function(verdict, codes) world.finished[#world.finished + 1] = verdict .. " " .. table.concat(codes, ",") end
	function world.tick() table.remove(world.timers, 1)() end
	function world.answer(value) world.files["/a"] = Json.encode({ step = "g", answer = value }) end
	return world
end

helpers.describe("guided step: refusals point at the declaration's reader", function()
	helpers.it("raises each refusal two calls above the validator", function()
		fresh(function(Guided)
			local rows = {
				{ "section", nil }, { "section", { prompt = "a/b" } }, { "section", { prompt = "p", answer = "a" } },
				{ "step", observe_step({ mode = "x" }) }, { "step", observe_step({ gesture = " " }) },
				{ "step", observe_step({ gesture_seconds = 1 }) }, { "step", observe_step({ check = 5 }) },
				{ "step", observe_step({ check = false }) }, { "step", observe_step({ ["until"] = { condition = "x" } }) },
				{ "step", observe_step({ ["until"] = { condition = "rises", steps = { "c" }, steady = 3 } }) },
				{ "step", observe_step({ mode = "attest" }) },
			}
			for index, row in ipairs(rows) do
				local validate = row[1] == "section" and Guided.validate_section or Guided.validate_step
				local function reader() validate(row[2]) end
				local function loader() reader() end
				local ok, message = pcall(function() loader() end)
				helpers.assert_eq(ok, false, "row " .. index)
				helpers.assert_true(message:match(HERE) ~= nil, "row " .. index .. ": " .. message)
			end
		end)
	end)

	helpers.it("reads a leading number from a number or a tagged count only", function()
		fresh(function(Guided)
			helpers.assert_eq({ Guided.leading_number(2.5), Guided.leading_number("taps:7x"), Guided.leading_number(nil),
				Guided.leading_number("x") }, { 2.5, 7 })
		end)
	end)

	helpers.it("counts a first value of one as a rise from nothing", function()
		fresh(function(Guided)
			local observed = Guided.observe({ steps = { "c" } }, {}, { c = { value = 1 } })
			helpers.assert_eq(observed, true)
		end)
	end)
end)

helpers.describe("guided step: what settles once", function()
	helpers.it("logs the wait, a dropped answer and the verdict", function()
		fresh(function(Guided, lines)
			local world = context()
			Guided.run({ id = "g", mode = "attest", gesture = "Tap", gesture_seconds = 30 }, world.ctx, world.finish)
			world.answer("maybe")
			world.tick()
			world.answer("skip")
			world.tick()
			helpers.assert_eq(lines, { "info Guided step 'g' waits up to 30 s for the person's gesture.",
				"warn Guided step 'g' dropped an answer for another step or outside pass, fail, skip.",
				"info Guided step 'g' settled: skip (skipped_by_person)." })
			helpers.assert_eq(world.finished, { "skip skipped_by_person" })
			helpers.assert_eq(world.cancels, 0)
		end)
	end)

	helpers.it("ignores an answer file that did not read as present", function()
		fresh(function(Guided)
			local world = context()
			world.status = "unreadable"
			Guided.run({ id = "g", mode = "attest", gesture = "Tap", gesture_seconds = 30 }, world.ctx, world.finish)
			world.answer("pass")
			world.tick()
			helpers.assert_eq(world.finished, {})
		end)
	end)

	helpers.it("stops silently when the run is gone, and stays stopped", function()
		fresh(function(Guided)
			local world = context()
			Guided.run(observe_step(), world.ctx, world.finish)
			world.checks[1]("pass", {}, { steps = {} })
			world.active = false
			world.tick()
			helpers.assert_eq({ world.finished, world.files["/p"], #world.timers }, { {}, nil, 0 })
		end)
	end)

	helpers.it("lets a skip win before any observation", function()
		fresh(function(Guided)
			local world = context()
			Guided.run(observe_step(), world.ctx, world.finish)
			world.checks[1]("pass", {}, { steps = {} })
			world.answer("skip")
			world.tick()
			helpers.assert_eq(world.finished, { "skip skipped_by_person" })
			helpers.assert_eq({ #world.checks, #world.timers }, { 1, 0 }, "a skip asks for no observation")
		end)
	end)

	helpers.it("drops a baseline and an attestation check that answer twice", function()
		fresh(function(Guided)
			local world = context()
			Guided.run(observe_step(), world.ctx, world.finish)
			world.checks[1]("pass", {}, { steps = {} })
			world.checks[1]("pass", {}, { steps = {} })
			world.tick()
			world.checks[2]("pass", {}, { steps = { { id = "count", value = 1 } } })
			helpers.assert_eq(world.finished, { "pass gesture_observed" })
			world.checks[1]("pass", {}, { steps = {} })
			helpers.assert_eq(world.files["/p"], nil)
			local attest = context()
			Guided.run({ id = "g", mode = "attest", gesture = "Tap", gesture_seconds = 30, check = "taps" }, attest.ctx,
				attest.finish)
			attest.answer("pass")
			attest.tick()
			attest.checks[1]("pass", { "c" })
			attest.checks[1]("fail", {})
			helpers.assert_eq(attest.finished, { "pass attested_pass,c" })
		end)
	end)
end)
