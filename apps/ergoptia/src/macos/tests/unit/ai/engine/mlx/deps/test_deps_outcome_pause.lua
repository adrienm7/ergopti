--- tests/unit/ai/engine/mlx/deps/test_deps_outcome_pause.lua

--- ==============================================================================
--- MODULE: MLX Bootstrap Outcome Pause Tests
--- DESCRIPTION:
--- A pause may land inside any native call the end of the installer makes. The
--- outcome is then neither published nor answered until the resume, and at most
--- the effect already admitted may follow.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.mlx_launch_fixture")
local scenario = Fixture.scenario

local REMOVED = "wrapper.remove:" .. Fixture.WRAPPER
local MARKER = Fixture.MARKER
local start_real_sync = Fixture.start_real_sync
local retry_after_failure = Fixture.retry_after_failure

--- Pauses inside the first caller's answer of an announced success, then
--- resumes: one caller is still waiting behind the window's closing delay.
local function success_with_a_waiting_caller(world, late)
	local task = start_real_sync(world)
	helpers.assert_true(world.checker.install_for_selection(function(ok) late[#late + 1] = ok end))
	world.on.callback = function() world.on.callback = nil; world.pause() end
	Fixture.install_files(world)
	helpers.assert_eq(task.finish(0, MARKER), false)
	world.publish_pause()
	helpers.assert_true(world.resume())
	helpers.assert_eq(late, {}, "the answer waits for the replayed close")
end

--- Asserts that the paused outcome was neither published nor answered.
local function assert_unpublished(world)
	helpers.assert_eq(world.checker.get_state(), "pending", "the outcome waits for the resume")
	helpers.assert_eq(world.results, {}, "no caller is answered while paused")
end

--- Pauses during the n-th question about who owns the window, and hands the
--- window to another operation when asked.
local function pause_on_ownership_read(world, nth, taken_over)
	local reads = 0
	world.on.session_id = function()
		reads = reads + 1
		if reads ~= nth then return end
		world.pause()
		if taken_over then world.window.session = world.window.session + 1 end
	end
end





-- ====================================
-- ====================================
-- ======= 1/ Paused Effects ==========
-- ====================================
-- ====================================

helpers.describe("MLX bootstrap success interrupted by a pause", function()
	for _, row in ipairs({
		{ effect = "set_step", journal = { REMOVED, "set_step:mlx.deps_step_ready" } },
		{ effect = "set_progress", journal = { REMOVED, "set_step:mlx.deps_step_ready", "set_progress:100" } },
		{ effect = "timer.start", journal = { REMOVED, "set_step:mlx.deps_step_ready", "set_progress:100" } },
	}) do
		helpers.it("stops a success at a pause raised by " .. row.effect, scenario(nil, function(world)
			local task = start_real_sync(world)
			local timers = #world.timers
			world.on[row.effect] = function() world.on[row.effect] = nil; world.pause() end
			helpers.assert_eq(task.finish(0, MARKER), false)
			helpers.assert_eq(world.journal, row.journal)
			helpers.assert_eq(#world.timers, timers + (row.effect == "timer.start" and 1 or 0))
			assert_unpublished(world)
		end))
	end

	helpers.it("stops a success at a pause raised by the immediate close", scenario(nil, function(world)
		local task = start_real_sync(world)
		world.refuse_timer = true
		world.on.hide = function() world.pause() end
		helpers.assert_eq(task.finish(0, MARKER), false)
		helpers.assert_eq(world.journal[#world.journal], "hide")
		assert_unpublished(world)
	end))

	helpers.it("stops the silent path at a pause raised by its close", scenario(nil, function(world)
		local task = retry_after_failure(world)
		world.on.hide = function() world.pause() end
		helpers.assert_eq(task.finish(0), false)
		helpers.assert_eq(world.journal, { REMOVED, "hide" })
		assert_unpublished(world)
	end))

	helpers.it("keeps its claim on a window whose silent close was interrupted", scenario(nil, function(world)
		local task = retry_after_failure(world)
		world.on.hide = function() world.on.hide = nil; world.pause() end
		task.finish(0)
		world.publish_pause()
		world.clear()
		helpers.assert_true(world.resume())
		helpers.assert_eq(world.count("set_step"), 1, "the replayed install continues in the same window")
	end))

	helpers.it("announces no fallback for a delay a pause refused", scenario(nil, function(world)
		local task = start_real_sync(world)
		world.on["timer.start"] = function()
			world.on["timer.start"] = nil
			world.pause()
			world.window.session = world.window.session + 1
		end
		helpers.assert_eq(task.finish(0, MARKER), false)
		helpers.assert_eq(world.traced("debug",
			"Immediate hide skipped: the progress window now belongs to another operation."), false)
	end))
end)

helpers.describe("MLX bootstrap failure interrupted by a pause", function()
	for _, row in ipairs({
		{ effect = "is_active", journal = { REMOVED } },
		{ effect = "show", journal = { REMOVED, "show:mlx.deps_failed" } },
		{ effect = "session_id", journal = { REMOVED, "show:mlx.deps_failed" } },
	}) do
		helpers.it("stops a failure at a pause raised by " .. row.effect, scenario(nil, function(world)
			helpers.assert_true(world.select())
			world.clear()
			world.on[row.effect] = function() world.on[row.effect] = nil; world.pause() end
			helpers.assert_eq(world.tasks[1].finish(1), false)
			helpers.assert_eq(world.journal, row.journal)
			assert_unpublished(world)
			-- The window was not claimed: the replayed launch leaves it alone.
			world.publish_pause()
			world.clear()
			helpers.assert_true(world.resume())
			helpers.assert_eq(#world.tasks, 2, "the interrupted install is replayed")
			helpers.assert_eq(world.count("append_log"), 0)
		end))
	end

	helpers.it("stops a failure at a pause raised by the error it shows", scenario(nil, function(world)
		local task = start_real_sync(world)
		world.on.set_error = function() world.pause() end
		helpers.assert_eq(task.finish(1), false)
		helpers.assert_eq(world.count("set_error"), 1)
		assert_unpublished(world)
		helpers.assert_nil(world.checker.get_failure_cause())
	end))
end)

helpers.describe("MLX bootstrap outcome paused before any effect", function()
	helpers.it("clears a failed probe reported while the install was paused", scenario(nil, function(world)
		helpers.assert_true(world.select())
		world.pause()
		world.tasks[1].finish(143)
		Fixture.with_remove(Fixture.removed, function() world.checker.invalidate_runtime(Fixture.IMPORT_CAUSE) end)
		helpers.assert_eq(world.checker.get_failure_cause().kind, "import_failed")
		world.publish_pause()
		helpers.assert_true(world.resume())
		world.tasks[2].finish(0)
		helpers.assert_true(world.checker.is_ready())
		helpers.assert_nil(world.checker.get_failure_cause(), "the replayed install replaced the broken runtime")
		helpers.assert_nil(world.checker.get_failure_message())
	end))

	for _, row in ipairs({
		{ label = "before the ready step", nth = 1, code = 0, stdout = MARKER, prepare = start_real_sync },
		{ label = "before the immediate close", nth = 2, code = 0, stdout = MARKER, prepare = start_real_sync,
			refuse_timer = true, seen = { "set_step:mlx.deps_step_ready", "set_progress:100" } },
		{ label = "before the silent close", nth = 1, code = 0, prepare = retry_after_failure },
		{ label = "in a window just taken over", nth = 1, code = 0, stdout = MARKER, prepare = start_real_sync,
			taken_over = true },
		{ label = "in a window taken over on the silent path", nth = 1, code = 0, prepare = retry_after_failure,
			taken_over = true },
	}) do
		helpers.it("stops at a pause raised while its window is identified, " .. row.label, scenario(nil, function(world)
			local task = row.prepare(world)
			world.refuse_timer = row.refuse_timer
			pause_on_ownership_read(world, row.nth, row.taken_over)
			helpers.assert_eq(task.finish(row.code, row.stdout), false)
			local expected = { REMOVED }
			for _, entry in ipairs(row.seen or {}) do expected[#expected + 1] = entry end
			helpers.assert_eq(world.journal, expected)
			assert_unpublished(world)
		end))
	end

	for _, code in ipairs({ 0, 1 }) do
		helpers.it("announces no result when its last output raised the pause, exit " .. code, scenario(nil, function(world)
			local task = start_real_sync(world)
			world.on.set_progress = function() world.pause() end
			helpers.assert_eq(task.finish(code, MARKER .. "DEPS_SYNCED\n"), false)
			helpers.assert_eq(world.logged("success"), {})
			helpers.assert_eq(world.logged("error"), {})
			assert_unpublished(world)
		end))
	end

	helpers.it("ignores an exit that arrives after the pause", scenario(nil, function(world)
		helpers.assert_true(world.select())
		helpers.assert_eq(world.pause(), false, "the pause waits for the process")
		helpers.assert_eq(world.tasks[1].terminations, 1)
		helpers.assert_eq(world.tasks[1].finish(1, "", "Terminated\n"), false)
		assert_unpublished(world)
		helpers.assert_eq(world.count("show"), 0, "a stopped process is not a failed one")
		helpers.assert_true(world.owner.pause())
	end))
end)





-- ====================================
-- ====================================
-- ======= 2/ Waiting Callers =========
-- ====================================
-- ====================================

helpers.describe("MLX bootstrap callers left waiting by a pause", function()
	helpers.it("promises no ready runtime once its repair was asked for", scenario(nil, function(world)
		local late = {}
		success_with_a_waiting_caller(world, late)
		helpers.assert_eq(world.select({ repair = true }), false, "the closing install still holds the lock")
		world.timers[#world.timers]:fire()
		helpers.assert_eq(late, {}, "the runtime about to be rebuilt is not announced as ready")
		world.files[Fixture.VENV] = "directory"
		helpers.assert_true(world.select({ repair = true }))
		world.tasks[2].finish(0)
		helpers.assert_eq(late, { true })
	end))

	helpers.it("answers the waiting caller when the replayed close runs", scenario(nil, function(world)
		local late = {}
		success_with_a_waiting_caller(world, late)
		-- Selecting the ready runtime again must not disturb the pending answer.
		helpers.assert_true(world.select())
		helpers.assert_eq(world.results, { true, true })
		world.timers[#world.timers]:fire()
		helpers.assert_eq(world.count("hide"), 1)
		helpers.assert_eq(late, { true })
		helpers.assert_eq(world.results, { true, true })
	end))

	for _, code in ipairs({ 0, 1 }) do
		helpers.it("answers the remaining callers after the resume, exit " .. code, scenario(nil, function(world)
			helpers.assert_true(world.select())
			local late = {}
			helpers.assert_true(world.checker.install_for_selection(function(ok) late[#late + 1] = ok end))
			world.on.callback = function() world.on.callback = nil; world.pause() end
			if code == 0 then Fixture.install_files(world) end
			helpers.assert_eq(world.tasks[1].finish(code), false)
			helpers.assert_eq(world.results, { code == 0 })
			helpers.assert_eq(late, {}, "the pause landed before this caller's turn")
			world.publish_pause()
			helpers.assert_true(world.resume())
			helpers.assert_eq(late, { code == 0 })
			helpers.assert_eq(world.results, { code == 0 }, "the first caller is not answered twice")
			helpers.assert_eq(#world.tasks, 1, "a finished install is not run again")
		end))
	end
end)





-- ====================================
-- ====================================
-- ======= 3/ Revoked Admission =======
-- ====================================
-- ====================================

-- ScriptControl closes admission before it asks an owner to stop, so the
-- two can be apart. The read that closes it here is every read in turn:
-- whichever one it is, at most the effect it had just admitted may follow.
local OUTCOMES = {
	{ name = "announced success", code = 0, stdout = MARKER, prepare = start_real_sync },
	{ name = "announced success without a delay", code = 0, stdout = MARKER, refuse_timer = true, prepare = start_real_sync },
	{ name = "silent success", code = 0, stdout = "", prepare = retry_after_failure },
	{ name = "failure in its own window", code = 1, stdout = "", prepare = start_real_sync },
	{ name = "failure without a window", code = 1, stdout = "", prepare = function(world)
		helpers.assert_true(world.select())
		world.clear()
		return world.tasks[1]
	end },
}

--- Runs one outcome and closes admission right after its n-th read.
local function run_outcome(outcome, close_at)
	local seen = { reads = 0, after = 0 }
	scenario(nil, function(world)
		local task = outcome.prepare(world)
		world.refuse_timer = outcome.refuse_timer
		world.on.admission = function()
			seen.reads = seen.reads + 1
			if seen.reads ~= close_at then return end
			-- This read still answers "admitted"; the next one does not.
			local paused = world.paused
			world.journal[#world.journal + 1] = "closed"
			world.on.admission = function() world.paused = true end
			world.paused = paused
		end
		seen.returned = task.finish(outcome.code, outcome.stdout)
		seen.answered = #world.results
		seen.state = world.checker.get_state()
		local closed = false
		for _, entry in ipairs(world.journal) do
			if closed then seen.after = seen.after + 1 end
			if entry == "closed" then closed = true end
		end
		seen.closed = closed
		seen.last = world.journal[#world.journal]
	end)()
	return seen
end

helpers.describe("MLX bootstrap outcome under a revoked admission", function()
	for _, outcome in ipairs(OUTCOMES) do
		helpers.it("admits at most one more effect during: " .. outcome.name, function()
			local total = run_outcome(outcome, -1).reads
			helpers.assert_true(total > 3, "the outcome re-reads admission between its effects")
			for close_at = 1, total do
				local seen = run_outcome(outcome, close_at)
				helpers.assert_true(seen.closed, "read " .. close_at .. " exists")
				helpers.assert_true(seen.after <= 1, string.format(
					"%d effects followed the admission closed at read %d of %d", seen.after, close_at, total))
				-- The native callback's answer says whether the outcome was delivered.
				helpers.assert_eq(seen.returned, seen.answered == 1, "closed at read " .. close_at)
			end
		end)
	end
end)
