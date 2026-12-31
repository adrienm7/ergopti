--- tests/unit/layouts/engine/emulation/test_x11_layout_reapply_owner.lua

--- ==============================================================================
--- MODULE: X11 Layout Re-Apply, Owner Limits And Native Ports (Linux)
--- DESCRIPTION:
--- test_x11_layout_reapply.lua replays the desktop taking the keyboard back.
--- These cases hold the owner to its limits: one read and one re-apply at a
--- time, a budget counted to the millisecond, a worker line of bounded length,
--- every end reported once with its reason, and the exact worker, timer and
--- display the daemon gives it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logged = require("tests.support.layouts.engine.logged_module")

local NAME = "layouts.engine.emulation.x11_layout_reapply"
local HELD = 'xkb_symbols "pc+bepo+inet(evdev)" { };'
local TAKEN = 'xkb_symbols "pc+us+inet(evdev)" { };'

--- An owner whose worker, reads, timers and re-applies wait for the test.
--- @param overrides table|nil Replaced collaborators.
--- @return table stage
local function stage_of(overrides)
	local stage = { now = 0, spawned = {}, reads = {}, timers = {}, reapplies = {}, settled = false, cancels = 0 }
	local Reapply = Logged.load(NAME)
	-- The module asks for the logger when an owner is made, not when it loads.
	local logger, logged = Logged.logger()
	local deps = {
		settle_ms = 750, window_ms = 60000, read_timeout_ms = 5000,
		now_ms = function() return stage.now end, display = function() return ":5" end,
		command = function() return "worker", { "one" } end,
		start_process = function(program, args, options, on_done)
			if program == "xkbcomp" then
				stage.reads[#stage.reads + 1] = { args = args, options = options, answer = on_done }
				return { started = true }
			end
			stage.spawned[#stage.spawned + 1] = { program = program, args = args, options = options, exit = on_done }
			return { started = true, is_settled = function() return stage.settled end,
				cancel = function() stage.cancels = stage.cancels + 1 end }
		end,
		after = function(ms, fn)
			local timer = { ms = ms, fire = fn, cancels = 0 }
			stage.timers[#stage.timers + 1] = timer
			return function() timer.cancels = timer.cancels + 1 end
		end,
		reapply = function(on_done) stage.reapplies[#stage.reapplies + 1] = on_done; return true end,
	}
	for name, value in pairs(overrides or {}) do deps[name] = value end
	stage.logged, stage.deps, stage.Reapply = logged, deps, Reapply
	stage.new = function() return Logged.with({ ["core.logger.engine.shim"] = logger }, function() return Reapply.new(deps) end) end
	stage.owner = stage.new()
	stage.feed = function(text, kind) stage.spawned[1].options.on_output(text, kind or "stdout") end
	stage.settle = function() stage.feed("keymap\n"); stage.timers[#stage.timers].fire() end
	stage.read = function(keymap) stage.reads[#stage.reads].answer({ ok = true, stdout = keymap }) end
	return stage
end

--- A stage already watching bepo.
local function watching(overrides)
	local stage = stage_of(overrides)
	helpers.assert_eq(stage.owner.arm("bepo"), true)
	stage.feed("ready\n")
	helpers.assert_eq(stage.owner.status(), "watching")
	return stage
end

--- Asserts the owner stopped, once, with a reason that names a cause.
local function assert_stopped(stage, cause, message)
	helpers.assert_eq({ stage.owner.status(), stage.owner.layout() }, { "stopped" }, message)
	helpers.assert_eq(#stage.logged.warn, 1, message)
	local reason = stage.logged.warn[1]:match("%((.*)%)%.$")
	helpers.assert_true(reason ~= nil and reason ~= "", tostring(message) .. ": a reason is given")
	if cause then
		helpers.assert_contains(reason, cause, message)
		helpers.assert_true(#reason > #cause, "the failed step is named beside its cause: " .. reason)
	end
end

local function keymaps()
	helpers.it("reads the layouts out of the symbols name alone", function()
		local Reapply = Logged.load(NAME)
		for keymap, held in pairs({
			['xkb_symbols   "bepo"'] = true, ['xkb_symbols "pc+bepo(afnor)"'] = true, ['xkb_symbols "pc+bepo:2"'] = true,
			['xkb_symbols "pc+us" { }; xkb_types "bepo"'] = false, ['xkb_symbols ""'] = false,
			['xkb_geometry "bepo"'] = false, ['xkb_symbols "pc+us(bepo)"'] = false,
		}) do
			helpers.assert_eq(Reapply.keymap_holds(keymap, "bepo"), held, keymap)
		end
		helpers.assert_eq(Reapply.keymap_holds(nil, "bepo"), false)
	end)
end

local function collaborators()
	helpers.it("names the collaborator it lacks", function()
		local stage = stage_of()
		local function refused(name, value)
			local previous = stage.deps[name]
			stage.deps[name] = value
			local called, problem = pcall(stage.new)
			stage.deps[name] = previous
			helpers.assert_eq(called, false, name)
			return tostring(problem)
		end
		for _, name in ipairs({ "settle_ms", "window_ms", "read_timeout_ms" }) do
			for _, value in ipairs({ 0, -1, "750", false }) do helpers.assert_contains(refused(name, value), "invalid " .. name) end
		end
		for _, name in ipairs({ "now_ms", "start_process", "command", "display", "after", "reapply" }) do
			helpers.assert_contains(refused(name, false), "missing " .. name)
		end
		stage.deps.settle_ms = 0.5
		helpers.assert_eq(stage.new().status(), "idle", "any positive delay is a delay")
		local called, problem = pcall(stage.Reapply.new, nil)
		helpers.assert_eq(called, false)
		helpers.assert_contains(tostring(problem), "needs its collaborators")
	end)

	helpers.it("needs a layout to keep, and starts one bounded worker for it", function()
		local stage = stage_of()
		helpers.assert_eq({ stage.owner.status(), stage.owner.reapplies() }, { "idle", 0 })
		for _, id in ipairs({ "", 7 }) do
			local called, problem = pcall(stage.owner.arm, id)
			helpers.assert_eq(called, false)
			helpers.assert_contains(tostring(problem), "needs a layout id")
		end
		helpers.assert_eq(#stage.spawned, 0)
		helpers.assert_eq(stage.owner.arm("bepo"), true)
		helpers.assert_eq({ stage.owner.status(), stage.owner.layout() }, { "starting", "bepo" })
		helpers.assert_eq(stage.owner.arm("ergol"), true)
		helpers.assert_eq(#stage.spawned, 1)
		local worker = stage.spawned[1]
		helpers.assert_eq({ worker.program, worker.args }, { "worker", { "one" } })
		helpers.assert_eq({ worker.options.capture_tail, worker.options.max_output_bytes }, { true, 4096 })
		helpers.assert_eq(worker.options.owner, "x11-layout-reapply-watch")
	end)

	helpers.it("stops for the session when the worker cannot run", function()
		for name, case in pairs({
			command = { { command = function() error("no interpreter", 0) end }, "no interpreter", 0 },
			raised = { { start_process = function() error("EAGAIN", 0) end }, nil, 0 },
			absent = { { start_process = function() return nil end }, nil, 0 },
			refused = { { start_process = function() return { started = false, is_settled = function() return false end,
				cancel = function(operation) operation.cancelled = true end } end }, nil, 0 },
		}) do
			local stage = stage_of(case[1])
			helpers.assert_eq(stage.owner.arm("bepo"), false, name)
			assert_stopped(stage, case[2], name)
			helpers.assert_eq(stage.owner.arm("bepo"), false, name .. ": a stopped owner never starts again")
		end
		local ended = stage_of({ start_process = function(_, _, _, on_done)
			on_done({ stderr = "no display" })
			return { started = true, is_settled = function() return true end }
		end })
		helpers.assert_eq(ended.owner.arm("bepo"), false, "a worker that ended while it started watches nothing")
		assert_stopped(ended, "no display")
		local operation = { started = false, cancels = 0 }
		function operation:is_settled() return false end
		function operation:cancel() self.cancels = self.cancels + 1 end
		stage_of({ start_process = function() return operation end }).owner.arm("bepo")
		helpers.assert_eq(operation.cancels, 1, "a refused worker that may still run is ended")
	end)
end

local function worker_lines()
	helpers.it("bounds a partial worker line and reads its output only", function()
		local stage = watching()
		stage.feed("keymap\n", "stderr")
		helpers.assert_eq(#stage.timers, 0)
		stage.feed(string.rep("k", 64))
		helpers.assert_eq(stage.owner.status(), "watching")
		stage.feed("k")
		assert_stopped(stage)
		local burst = watching()
		burst.feed("noise\nkeymap\n")
		assert_stopped(burst)
		burst.feed("keymap\n")
		helpers.assert_eq(#burst.timers, 0, "nothing is read after the end")
		local blank = watching()
		blank.feed("\n")
		assert_stopped(blank, nil, "an empty line is no event")
	end)

	helpers.it("takes one readiness", function()
		local stage = watching()
		stage.feed("ready\n")
		assert_stopped(stage)
	end)

	helpers.it("says why the worker ended", function()
		--- The reason given for a worker that ended with this result.
		local function reason_of(result, name)
			local stage = watching()
			stage.settled = true
			stage.spawned[1].exit(result)
			assert_stopped(stage, nil, name)
			stage.spawned[1].exit(result)
			helpers.assert_eq({ #stage.logged.warn, stage.cancels }, { 1, 0 }, name)
			return stage.logged.warn[1]:match("%((.*)%)%.$")
		end
		-- The worker's own words stand apart, without their last blank.
		local ended = reason_of({ stderr = "X gone \n" }, "worded"):match("^(.*%a)%W+X gone$")
		helpers.assert_type(ended, "string")
		for name, result in pairs({ silent = { stderr = "" }, lost = "killed", odd = { stderr = 7 } }) do
			helpers.assert_eq(reason_of(result, name), ended, name .. ": a silent worker is given no words")
		end
	end)

	helpers.it("ends the worker and its timer in silence when asked", function()
		local stage = watching()
		stage.feed("keymap\n")
		stage.owner.shutdown()
		stage.owner.shutdown()
		helpers.assert_eq({ stage.owner.status(), stage.cancels, stage.timers[1].cancels, #stage.logged.warn }, { "stopped", 1, 1, 0 })
		stage.timers[1].fire()
		helpers.assert_eq(#stage.reads, 0, "a timer that fired late reads nothing")
		local idle = stage_of()
		idle.owner.shutdown()
		helpers.assert_eq(idle.owner.arm("bepo"), false)
		helpers.assert_eq(#idle.spawned, 0)
	end)
end

local function lost_timer()
	helpers.it("cancels a settle timer once, even when the next one could not start", function()
		local cancels = 0
		local starts = 0
		local stage = watching({ after = function()
			starts = starts + 1
			if starts == 2 then error("no timer left", 0) end
			return function() cancels = cancels + 1 end
		end })
		stage.feed("keymap\n")
		helpers.assert_true(not pcall(stage.feed, "keymap\n"))
		stage.owner.shutdown()
		helpers.assert_eq({ starts, cancels }, { 2, 1 })
	end)
end

local function reads()
	helpers.it("restarts the settle timer on each event and reads the keymap once", function()
		local stage = watching()
		stage.feed("keymap\nkeymap\n")
		helpers.assert_eq({ stage.timers[1].cancels, stage.timers[2].cancels, stage.timers[1].ms }, { 1, 0, 750 })
		stage.timers[2].fire()
		stage.settle()
		helpers.assert_eq(stage.timers[2].cancels, 0, "a timer that fired is not canceled")
		helpers.assert_eq(#stage.reads, 1, "one read at a time")
		helpers.assert_eq(stage.reads[1].args, { "-xkb", ":5", "-" })
		helpers.assert_eq(stage.reads[1].options,
			{ owner = "x11-layout-reapply-read", timeout_ms = 5000, max_output_bytes = 1048576 })
		stage.read(HELD)
		stage.settle()
		helpers.assert_eq(#stage.reads, 2, "the next burst is read again")
		helpers.assert_eq(#stage.reapplies, 0)
	end)

	helpers.it("stops without a display to read", function()
		for name, display in pairs({ unset = false, empty = "" }) do
			local stage = watching({ display = function() return display end })
			stage.settle()
			assert_stopped(stage, nil, name)
			helpers.assert_eq(#stage.reads, 0)
		end
	end)

	helpers.it("stops when the keymap cannot be read", function()
		for name, case in pairs({ failed = { { ok = false, error = "exit 1", stdout = HELD }, "exit 1" },
			empty = { { ok = true, error = "no output" }, "no output" }, lost = { "killed", "killed" } }) do
			local stage = watching()
			stage.settle()
			stage.reads[1].answer(case[1])
			assert_stopped(stage, case[2], name)
			helpers.assert_eq(stage.cancels, 1, name)
			helpers.assert_eq(#stage.reapplies, 0, name)
		end
		for name, answer in pairs({ raised = function() error("EAGAIN", 0) end, refused = function() return nil end }) do
			local stage = watching()
			stage.deps.start_process = answer
			stage.settle()
			assert_stopped(stage, nil, name)
		end
	end)

	helpers.it("ignores the answer of a read made for another layout, or after the end", function()
		local stage = watching()
		stage.settle()
		stage.owner.arm("ergol")
		stage.read(TAKEN)
		helpers.assert_eq(#stage.reapplies, 0)
		stage.settle()
		helpers.assert_eq(#stage.reads, 2, "the read is over: the next burst reads for ergol")
		stage.owner.shutdown()
		stage.read(TAKEN)
		helpers.assert_eq({ #stage.reapplies, #stage.logged.warn }, { 0, 0 })
	end)
end

local function reapplies()
	helpers.it("waits for a re-apply before it reads again, and stops when it failed", function()
		local stage = watching()
		stage.settle()
		stage.read(TAKEN)
		helpers.assert_eq({ #stage.reapplies, stage.owner.reapplies() }, { 1, 1 })
		stage.settle()
		helpers.assert_eq(#stage.reads, 1, "its own upload is still under way")
		helpers.assert_eq(Logged.counts(stage.logged, "info", "start", "success"), { 1, 1, 0 })
		stage.reapplies[1](true)
		helpers.assert_eq({ stage.owner.status(), #stage.logged.success, #stage.logged.error }, { "watching", 1, 0 })
		stage.settle()
		stage.read(TAKEN)
		stage.reapplies[2](false, "not_loaded")
		assert_stopped(stage)
		helpers.assert_eq(#stage.logged.error, 1)
		helpers.assert_contains(stage.logged.error[1], "not_loaded")
		stage.reapplies[2](false, "late")
		helpers.assert_eq(#stage.logged.error, 1, "an answer after the end is ignored")
	end)

	helpers.it("stops when the layout manager refuses, unless it already answered", function()
		local refused = watching({ reapply = function() return false end })
		refused.settle()
		refused.read(TAKEN)
		assert_stopped(refused)
		helpers.assert_eq(#refused.logged.error, 1)
		local answered = watching({ reapply = function(done) done(false, "busy"); return false end })
		answered.settle()
		answered.read(TAKEN)
		assert_stopped(answered)
		helpers.assert_eq(#answered.logged.error, 1, "one failure, one line")
	end)

	helpers.it("counts three re-applies within the window, to the millisecond", function()
		for _, case in ipairs({ { 59999, "stopped", 3 }, { 60000, "watching", 4 } }) do
			local stage = watching()
			for round, now in ipairs({ 0, 1, 2, case[1] }) do
				stage.now = now
				stage.settle()
				stage.read(TAKEN)
				if stage.reapplies[round] then stage.reapplies[round](true) end
			end
			helpers.assert_eq({ stage.owner.status(), stage.owner.reapplies() }, { case[2], case[3] }, tostring(case[1]))
			if case[2] == "stopped" then helpers.assert_contains(stage.logged.warn[1], "4 times within 60000 ms") end
		end
	end)
end

--- Runs the production owner over a fake libuv and process adapter.
local function with_native(body)
	local seen = { timers = {}, spawned = {}, interpreter = "/opt/luajit" }
	local uv = {
		exepath = function() return seen.interpreter end, os_getpid = function() return 4242 end,
		new_timer = function()
			local timer = { events = {}, closing = false }
			function timer:start(ms, again, fn) self.ms, self.again, self.fire = ms, again, fn end
			function timer:stop() self.events[#self.events + 1] = "stop" end
			function timer:close() self.closing = true; self.events[#self.events + 1] = "close" end
			function timer:is_closing() return self.closing end
			seen.timers[#seen.timers + 1] = timer
			return timer
		end,
	}
	local real_getenv = os.getenv
	os.getenv = function(name) if name == "DISPLAY" then return seen.display end return real_getenv(name) end
	seen.display = ":7"
	local Reapply = Logged.load(NAME)
	local ok, problem = pcall(Logged.with, {
		luv = uv, ["_generated.native_runtime"] = { x11 = "libX11.so.6" },
		["core.fs.engine.paths"] = { driver_root = function() return "/driver" end },
		["core.logger.engine.monotonic"] = { now_ms = function() return 0 end },
		["core.process.adapters.owned_process"] = { start = function(program, args, options, on_done)
			seen.spawned[#seen.spawned + 1] = { program = program, args = args, options = options, answer = on_done }
			return { started = true, is_settled = function() return true end }
		end },
		["layouts.engine.emulation.number_row_live"] = { apply_stored = function(on_done) seen.applied = on_done; return true end },
	}, function() body(Reapply, seen) end)
	os.getenv = real_getenv
	if not ok then error(problem, 0) end
end

local function production()
	helpers.it("runs the shipped worker, reads this display and re-applies the stored rows", function()
		with_native(function(Reapply, seen)
			helpers.assert_eq({ Reapply._shared_status(), Reapply._shared_reapplies() }, { "idle", 0 })
			Reapply.shutdown()
			helpers.assert_eq(Reapply.arm("bepo"), true)
			local worker = seen.spawned[1]
			helpers.assert_eq({ worker.program, worker.args }, { "/opt/luajit",
				{ "/driver/layouts/adapters/x11_keymap_watch_worker.lua", "libX11.so.6", "4242" } })
			worker.options.on_output("ready\nkeymap\n", "stdout")
			helpers.assert_eq({ seen.timers[1].ms, seen.timers[1].again }, { 750, 0 }, "one shot after the settle delay")
			seen.timers[1].fire()
			helpers.assert_eq(seen.timers[1].events, { "close" }, "a fired timer is released")
			local read = seen.spawned[2]
			helpers.assert_eq({ read.program, read.args[2], read.options.timeout_ms }, { "xkbcomp", ":7", 5000 })
			read.answer({ ok = true, stdout = TAKEN })
			helpers.assert_eq(Reapply._shared_reapplies(), 1)
			seen.applied(true, nil, nil, nil)
			helpers.assert_eq(Reapply._shared_status(), "watching")
			helpers.assert_eq(Reapply.arm("ergol"), true)
			helpers.assert_eq(#seen.spawned, 2, "one owner for the session")
			worker.options.on_output("keymap\nkeymap\n", "stdout")
			helpers.assert_eq(seen.timers[2].events, { "stop", "close" }, "a restarted timer is stopped and released")
			seen.timers[3].closing = true
			Reapply.shutdown()
			helpers.assert_eq(seen.timers[3].events, {}, "a timer already closing is left alone")
			helpers.assert_eq(Reapply._shared_status(), "stopped")
			Reapply._reset_for_test()
			helpers.assert_eq(Reapply._shared_status(), "idle")
		end)
	end)

	helpers.it("loads the rows again each time the desktop takes the keyboard back", function()
		with_native(function(Reapply, seen)
			local logger, logged = Logged.logger()
			Logged.with({ ["core.logger.engine.shim"] = logger }, function() Reapply.arm("bepo") end)
			seen.spawned[1].options.on_output("ready\n", "stdout")
			for round = 1, 2 do
				seen.spawned[1].options.on_output("keymap\n", "stdout")
				seen.timers[round].fire()
				seen.spawned[round + 1].answer({ ok = true, stdout = TAKEN })
				seen.applied(true, nil, nil, nil)
				helpers.assert_eq({ Reapply._shared_reapplies(), #logged.success }, { round, round })
			end
		end)
	end)

	helpers.it("runs no worker without its own interpreter", function()
		with_native(function(Reapply, seen)
			seen.interpreter = nil
			local logger, logged = Logged.logger()
			Logged.with({ ["core.logger.engine.shim"] = logger }, function() helpers.assert_eq(Reapply.arm("bepo"), false) end)
			helpers.assert_eq(#seen.spawned, 0)
			helpers.assert_contains(logged.warn[1], "interpreter")
		end)
	end)

	helpers.it("names the installer's own code when the stored rows could not be loaded", function()
		for _, case in ipairs({ { "live_apply_failed", "stale_keymap", "stale_keymap" }, { "busy", nil, "busy" } }) do
			with_native(function(Reapply, seen)
				local logger, logged = Logged.logger()
				local errors = logged.error
				Logged.with({ ["core.logger.engine.shim"] = logger }, function() Reapply.arm("bepo") end)
				seen.spawned[1].options.on_output("ready\nkeymap\n", "stdout")
				seen.timers[1].fire()
				seen.spawned[2].answer({ ok = true, stdout = TAKEN })
				seen.applied(false, case[1], "detail", case[2])
				helpers.assert_eq(Reapply._shared_status(), "stopped")
				helpers.assert_eq(#errors, 1)
				helpers.assert_contains(errors[1], case[3])
			end)
		end
	end)
end

helpers.describe("X11 layout re-apply: keymaps", keymaps)
helpers.describe("X11 layout re-apply: collaborators", collaborators)
helpers.describe("X11 layout re-apply: worker lines", worker_lines)
helpers.describe("X11 layout re-apply: a lost timer", lost_timer)
helpers.describe("X11 layout re-apply: reads", reads)
helpers.describe("X11 layout re-apply: re-applies", reapplies)
helpers.describe("X11 layout re-apply: production", production)
