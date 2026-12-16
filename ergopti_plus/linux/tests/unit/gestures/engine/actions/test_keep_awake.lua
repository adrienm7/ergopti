--- tests/unit/gestures/engine/actions/test_keep_awake.lua

--- ==============================================================================
--- MODULE: Session Idle Inhibitor Regression (Linux)
--- DESCRIPTION:
--- Acquisition requires the inhibited child marker, failed launches never
--- announce success, and cancellation keeps custody until native settlement.
--- A real libuv child proves the private stdin lifetime without touching logind.
--- ==============================================================================

local helpers = require("tests.helpers")
local KeepAwake = require("shortcuts.engine.keep_awake")

--- A controlled process and scheduler with independently delivered settlement.
--- @param timings table|nil Timings port in place of the shared registry.
--- @return table fixture
local function fixture(timings)
	local f = { notices = {}, launches = 0, running = true, settled = false, present = true, now = 0, sessions = {} }
	local op = { started = true }
	function op:is_running() return f.running end
	function op:is_settled() return f.settled end
	function op:on_settled(fn) f.on_settled = fn; if f.settled then fn() end; return true end
	function op:cancel() f.cancelled = true; return f.settled end
	local input = {}
	function input:cancel() f.input_closed = true; return true end
	f.owner = KeepAwake.new({
		has_command = function(name) helpers.assert_eq(name, "systemd-inhibit"); return f.present end,
		pipe = function() return input end,
		start = function(name, args, options)
			helpers.assert_eq(name, "systemd-inhibit")
			helpers.assert_eq(args[1], "--what=idle")
			helpers.assert_eq(options.stdin_owner, input)
			f.launches, f.options = f.launches + 1, options
			return op
		end,
		scheduler = {
			every = function(seconds, fn) f.poll_seconds, f.poll = seconds, fn; return { armed = true } end,
			cancel = function() return not f.refuse_timer end,
		},
		notify = function(key) f.notices[#f.notices + 1] = key end,
		now_ms = function() return f.now end,
		record_session = function(duration_ms) f.sessions[#f.sessions + 1] = duration_ms; return true end,
		timings = timings,
	})
	function f.finish() f.settled, f.running = true, false; f.on_settled() end
	return f
end

helpers.describe("Linux idle inhibition (linux-keep-awake)", function()
	helpers.it("linux-keep-awake: fragmented acquisition receipt then toggle retains physical cleanup", function()
		local f = fixture()
		helpers.assert_true(f.owner.toggle())
		helpers.assert_eq(f.owner.is_active(), false)
		helpers.assert_eq(#f.notices, 0, "launch alone proves no inhibition")
		f.options.on_output("ERGOPTI_", "stdout")
		f.options.on_output("INHIBITED\n", "stdout")
		helpers.assert_true(f.owner.is_active())
		helpers.assert_eq(f.notices, { "keepawake.started" })
		helpers.assert_eq(f.owner.toggle(), false, "native retirement remains pending")
		helpers.assert_true(f.cancelled and f.input_closed)
		local settled = false
		helpers.assert_true(f.owner.when_settled(function() settled = true end))
		helpers.assert_eq(settled, false)
		f.owner.toggle()
		helpers.assert_eq(f.launches, 1, "another toggle cannot create a second inhibitor")
		f.finish()
		helpers.assert_true(settled)
		helpers.assert_eq(f.owner.is_active(), false)
		helpers.assert_eq(f.notices[2], "shortcuts.keep_awake_ended")
		helpers.assert_true(f.owner.stop())
	end)

	-- The maintainer's decision of 2026-11-14: a pause stops keep-awake and the
	-- resume gives it back as it was, as on Windows and macOS. Before, Linux
	-- stopped it at pause and left it off (paused-keepawake-restore).
	helpers.it("(paused-keepawake-restore) the resume restarts a keep-awake that ran at the pause", function()
		local f = fixture()
		helpers.assert_true(f.owner.toggle())
		f.options.on_output("ERGOPTI_INHIBITED\n", "stdout")
		helpers.assert_true(f.owner.is_active())
		f.owner.set_paused(true)
		helpers.assert_true(f.cancelled, "the pause stops the inhibitor")
		f.finish()
		helpers.assert_eq(f.owner.is_active(), false)
		f.settled, f.running = false, true
		helpers.assert_true(f.owner.set_paused(false))
		helpers.assert_eq(f.launches, 2, "the resume starts the inhibitor again")
		f.options.on_output("ERGOPTI_INHIBITED\n", "stdout")
		helpers.assert_true(f.owner.is_active())
		f.owner.toggle()
		f.finish()
		local off = fixture()
		off.owner.set_paused(true)
		helpers.assert_true(off.owner.set_paused(false))
		helpers.assert_eq(off.launches, 0, "a keep-awake off at the pause stays off")
	end)

	-- KMD-3 (decided by the maintainer on 2026-11-11): a finished session is the
	-- day's awake_ms, as on Windows and macOS; an unconfirmed one credits nothing.
	helpers.it("linux-awake-definition: a released session credits its confirmed time", function()
		local f = fixture()
		f.now = 1000
		helpers.assert_true(f.owner.toggle())
		f.now = 4000
		f.options.on_output("ERGOPTI_INHIBITED\n", "stdout")
		f.now = 64000
		f.owner.toggle()
		helpers.assert_eq(f.sessions, {}, "nothing is credited before native retirement")
		f.finish()
		helpers.assert_eq(f.sessions, { 60000 }, "from the confirmed inhibition to the release")
		local refused = fixture()
		helpers.assert_true(refused.owner.toggle())
		refused.owner.toggle()
		refused.finish()
		helpers.assert_eq(refused.sessions, {}, "a session never confirmed is no keep-awake time")
	end)

	helpers.it("linux-keep-awake: missing tool or refused acquisition never reports active", function()
		local f = fixture()
		f.present = false
		helpers.assert_eq(f.owner.toggle(), false)
		helpers.assert_eq(f.launches, 0)
		f.present = true
		helpers.assert_true(f.owner.toggle())
		for _ = 1, 5 do f.poll() end
		helpers.assert_true(f.cancelled)
		helpers.assert_eq(f.owner.is_active(), false)
		f.finish()
		for _, key in ipairs(f.notices) do helpers.assert_eq(key, "notify.keep_awake_failed") end
	end)

	-- SNU-14: the poll (1 s) and the ready bound (5 s) were driver literals.
	helpers.it("(snu-14) the inhibitor's poll and ready bound are the shared [keep_awake] timings", function()
		local reads = {}
		local values = { inhibitor_poll_ms = 250, inhibitor_ready_timeout_ms = 750 }
		local function read(section, key)
			helpers.assert_eq(section, "keep_awake")
			reads[key] = true
			return assert(values[key], key)
		end
		local f = fixture({ ms = read, sec = function(section, key) return read(section, key) / 1000 end })
		helpers.assert_true(f.owner.toggle())
		helpers.assert_eq(f.poll_seconds, 0.25, "the poll follows the registry")
		f.poll()
		f.poll()
		helpers.assert_true(not f.cancelled, "still within the registry's ready bound")
		f.poll()
		helpers.assert_true(f.cancelled, "the ready bound is the registry's")
		helpers.assert_eq(f.notices, { "notify.keep_awake_failed" })
		helpers.assert_true(reads.inhibitor_poll_ms and reads.inhibitor_ready_timeout_ms)
		f.finish()
	end)

	helpers.it("linux-keep-awake: a refused timer retirement retains the owner after process exit", function()
		local f = fixture()
		helpers.assert_true(f.owner.toggle())
		f.refuse_timer = true
		helpers.assert_eq(f.owner.stop(), false)
		local settled = false
		f.owner.when_settled(function() settled = true end)
		f.finish()
		helpers.assert_eq(settled, false)
		f.refuse_timer = false
		helpers.assert_true(f.owner.stop())
		helpers.assert_true(settled)
	end)

	helpers.it("linux-keep-awake: autonomous process failures report refusal and never orphan a timer", function()
		local f = fixture()
		f.settled = true
		helpers.assert_eq(f.owner.toggle(), false)
		helpers.assert_eq(f.poll, nil, "an already retired child cannot own a repeating timer")
		helpers.assert_eq(f.notices, { "notify.keep_awake_failed" })
		f = fixture()
		helpers.assert_true(f.owner.toggle())
		f.finish()
		helpers.assert_eq(f.notices, { "notify.keep_awake_failed" })
		helpers.assert_true(f.owner.stop())
	end)

	helpers.it("linux-keep-awake: real child holds until its daemon-owned pipe closes", function()
		local uv = require("luv")
		local Process = require("core.process.adapters.owned_process")
		local operation, input, active, sessions = nil, nil, false, {}
		local owner = KeepAwake.new({
			-- Its own sink: the metrics sampler is process-wide, and a session
			-- credited there would outlive this case (KMD-3).
			record_session = function(duration_ms) sessions[#sessions + 1] = duration_ms; return true end,
			has_command = function() return true end,
			start = function(_, args, options, callback)
				input = options.stdin_owner
				operation = Process.start("sh", { "-c", args[#args] }, options, callback)
				return operation
			end,
			notify = function(key) if key == "keepawake.started" then active = true end end,
		})
		local function await(predicate)
			local deadline = uv.hrtime() + 3000000000
			while not predicate() and uv.hrtime() < deadline do uv.run("nowait"); uv.sleep(1) end
			return predicate()
		end
		local ok, err = pcall(function()
			helpers.assert_true(owner.toggle())
			helpers.assert_true(await(function() return active end), "real child acknowledged inhibition")
			helpers.assert_true(operation:is_running())
			input:cancel() -- The same EOF an exited daemon delivers, without a signal.
			helpers.assert_true(await(function() return operation:is_settled() end), "EOF retires the real child")
		end)
		owner.stop()
		await(function() return not operation or operation:is_settled() end)
		uv.run("nowait")
		if not ok then error(err, 0) end
		helpers.assert_eq(#sessions, 1, "the released real session is credited once")
	end)

	helpers.it("linux-keep-awake: the action is offered through the actual catalogue handler", function()
		local row = require("_generated.action_catalogue").actions.activity_simulation
		helpers.assert_true(row ~= nil)
		helpers.assert_eq(row.requires, { "tool:systemd-inhibit" })
		local previous, calls = package.loaded["shortcuts.engine.keep_awake"], 0
		package.loaded["shortcuts.engine.keep_awake"] = { toggle = function() calls = calls + 1; return true end }
		local ok, err = pcall(require("gestures.engine.system_actions").HANDLERS.activity_simulation)
		package.loaded["shortcuts.engine.keep_awake"] = previous
		helpers.assert_true(ok, tostring(err))
		helpers.assert_eq(calls, 1)
	end)

	helpers.it("linux-keep-awake: shutdown waits for inhibitor settlement and pause releases it", function()
		local manager = helpers.load_module("gestures.engine.manager")
		local previous, stopped, listener = package.loaded["shortcuts.engine.keep_awake"], 0, nil
		package.loaded["shortcuts.engine.keep_awake"] = {
			stop = function() stopped = stopped + 1; return false end,
			-- The pause releases it through its pause port, which stops it.
			set_paused = function(paused)
				helpers.assert_eq(paused, true)
				stopped = stopped + 1
				return false
			end,
			when_settled = function(fn) listener = fn; return true end,
		}
		local ok, err = pcall(function()
			helpers.assert_eq(manager.set_program_paused(true), false)
			helpers.assert_eq(manager.stop_programs(), false)
			helpers.assert_eq(stopped, 2)
			local done = false
			helpers.assert_true(manager.when_programs_settled(function() done = true end))
			helpers.assert_eq(done, false)
			listener()
			helpers.assert_true(done)
		end)
		package.loaded["shortcuts.engine.keep_awake"] = previous
		manager.set_program_paused(false)
		if not ok then error(err, 0) end
	end)
end)

-- SNU-12 (decided by the maintainer on 2026-11-21): every end of a running
-- session shows one short notice with the key the three OS share, a pause
-- while off shows none, and the daemon's own exit stays silent. Before, Linux
-- said « disabled » at its exit too, under a key of its own.
helpers.describe("keep-awake end notice (snu-12-2026-11-21)", function()
	helpers.it("replays the shared end notice vectors", function()
		local json = require("core.text.engine.json")
		local path = helpers.driver_root() .. "/../_shared/tests/corpus/shortcuts/keep_awake_end_notice_vectors.json"
		local file = assert(io.open(path, "r"), "keep-awake end notice vectors not found")
		local data = assert(json.decode(file:read("*a")))
		file:close()
		local replayed = 0
		for _, case in ipairs(data.cases) do
			local applies = false
			for _, driver in ipairs(case.drivers) do applies = applies or driver == "linux" end
			if applies then
				local f = fixture()
				if case.active then
					helpers.assert_true(f.owner.toggle())
					f.options.on_output("ERGOPTI_INHIBITED\n", "stdout")
					helpers.assert_true(f.owner.is_active(), case.id .. ": the session runs")
				end
				f.notices = {}
				if case.cause == "toggle" then
					f.owner.toggle()
				elseif case.cause == "pause" then
					f.owner.set_paused(true)
				elseif case.cause == "exit" then
					f.owner.stop({ quiet = true })
				else
					error("unknown keep-awake end cause: " .. tostring(case.cause))
				end
				if case.active then f.finish() end
				helpers.assert_eq(#f.notices, case.notices, case.id .. ": notices shown at the end")
				for _, key in ipairs(f.notices) do
					helpers.assert_eq(key, data.key, case.id .. ": the notice is the shared end key")
				end
				replayed = replayed + 1
			end
		end
		helpers.assert_eq(replayed, 4, "every Linux case of the shared vectors is replayed")
	end)

	helpers.it("the daemon's exit releases the inhibitor without the end notice", function()
		local source = helpers.read_module_source("shortcuts.engine.keep_awake")
		helpers.assert_true(source ~= nil and source:find("_owner.stop({ quiet = true })", 1, true) ~= nil,
			"M.stop, the daemon's exit path, must end the session quietly")
	end)
end)
