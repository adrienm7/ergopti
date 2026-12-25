--- _shared/tests/lua/diagnostics/test_progress_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Test Progress Behaviour
--- DESCRIPTION:
--- The boundaries and refusals of the shared progress line that the replayed
--- vectors do not reach: each rejected argument and its message, the remainder
--- split, the clamps at the end of a plan and the slot filling of the template.
--- ==============================================================================

--- The plan split, the refusals and the remaining time.
local function plan_cases(helpers, Progress, raises)
	helpers.describe("test progress: behaviour", function()
		helpers.it("splits the remainder over the first steps only", function()
			helpers.assert_eq(Progress.even_plan(10, 4), { 3, 3, 2, 2 })
			helpers.assert_eq(Progress.even_plan(8, 4), { 2, 2, 2, 2 })
			helpers.assert_eq(Progress.even_plan(0, 1), { 0 })
		end)

		helpers.it("refuses a total that is not whole milliseconds", function()
			for _, total in ipairs({ -1, 1.5, "5" }) do
				raises("test progress: the total must be whole milliseconds", Progress.even_plan, total, 1)
			end
		end)

		helpers.it("refuses a step count below one or fractional", function()
			for _, count in ipairs({ 0, -1, 1.5, "2" }) do
				raises("test progress: a plan needs at least one step", Progress.even_plan, 1000, count)
			end
		end)

		helpers.it("refuses a plan or a position the line cannot be computed from", function()
			raises("a plan needs at least one step", Progress.remaining_ms, {}, 0, 0)
			raises("a plan needs at least one step", Progress.remaining_ms, "x", 0, 0)
			raises("a planned duration is negative", Progress.remaining_ms, { 5, -1 }, 0, 0)
			raises("a planned duration is negative", Progress.remaining_ms, { "5" }, 0, 0)
			for _, done in ipairs({ -1, 0.5, "0" }) do
				raises("bad step count", Progress.remaining_ms, { 5 }, done, 0)
			end
			for _, elapsed in ipairs({ -1, "0" }) do
				raises("bad elapsed time", Progress.remaining_ms, { 5 }, 0, elapsed)
			end
			helpers.assert_eq(Progress.remaining_ms({ 0 }, 0, 0), 0, "a zero step and a zero elapsed are admitted")
		end)

		helpers.it("counts the current step's leftover, never below zero, plus the steps not started", function()
			local plan = { 1000, 2000, 4000 }
			helpers.assert_eq(Progress.remaining_ms(plan, 0, 400), 6600)
			helpers.assert_eq(Progress.remaining_ms(plan, 0, 1500), 6000)
			helpers.assert_eq(Progress.remaining_ms(plan, 1, 500), 5500)
			helpers.assert_eq(Progress.remaining_ms(plan, 2, 0), 4000)
			helpers.assert_eq(Progress.remaining_ms(plan, 3, 0), 0)
			helpers.assert_eq(Progress.remaining_ms(plan, 4, 0), 0)
		end)
	end)
end

--- The seconds shown and the filled template.
local function line_cases(helpers, Progress, raises)
	helpers.describe("test progress: the line", function()
		helpers.it("rounds the seconds up, shows at least one while a step remains and zero once done", function()
			helpers.assert_eq(Progress.seconds_left({ 1000 }, 0, 0), 1)
			helpers.assert_eq(Progress.seconds_left({ 1001 }, 0, 0), 2)
			helpers.assert_eq(Progress.seconds_left({ 1000 }, 0, 5000), 1)
			helpers.assert_eq(Progress.seconds_left({ 1000 }, 1, 0), 0)
			helpers.assert_eq(Progress.seconds_left({ 1000 }, 2, 0), 0)
			raises("bad elapsed time", Progress.seconds_left, { 1000 }, 1, -1)
			raises("bad step count", Progress.seconds_left, { 1000 }, 1.5, 0)
		end)

		helpers.it("names the current step for a plan of several, only the time for one", function()
			local keys = {}
			local function translate(key)
				keys[#keys + 1] = key
				return "{1}/{2}/{3}"
			end
			helpers.assert_eq(Progress.text(translate, { 3000, 3000 }, 0, 0), "1/2/6")
			helpers.assert_eq(Progress.text(translate, { 3000, 3000 }, 2, 0), "2/2/0", "a finished plan names its last step")
			helpers.assert_eq(Progress.text(translate, { 3000 }, 0, 0), "3/{2}/{3}")
			helpers.assert_eq(keys, { "test_progress.step_left", "test_progress.step_left", "test_progress.left" })
		end)

		helpers.it("leaves a slot it has no value for as written and returns one value", function()
			local function translate() return "{0} {1} {9} {x}" end
			helpers.assert_eq(Progress.text(translate, { 2000 }, 0, 0), "{0} 2 {9} {x}")
			helpers.assert_eq(select("#", Progress.text(translate, { 2000 }, 0, 0)), 1)
		end)

		helpers.it("refuses a missing or empty template, naming its key", function()
			raises("test progress: no text for test_progress.left", Progress.text, function() return "" end, { 1 }, 0, 0)
			raises("test progress: no text for test_progress.step_left", Progress.text, function() return nil end,
				{ 1, 1 }, 0, 0)
		end)
	end)
end

return function(helpers)
	local Progress = require("diagnostics.engine.test_progress")
	local unpack = table.unpack or unpack

	local function raises(fragment, fn, ...)
		local args = { n = select("#", ...), ... }
		local err = helpers.assert_throws(function() fn(unpack(args, 1, args.n)) end)
		helpers.assert_contains(tostring(err), fragment)
	end

	plan_cases(helpers, Progress, raises)
	line_cases(helpers, Progress, raises)
end
