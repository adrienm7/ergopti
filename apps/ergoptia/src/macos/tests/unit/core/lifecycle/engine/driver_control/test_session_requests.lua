--- tests/unit/core/lifecycle/engine/driver_control/test_session_requests.lua

--- ==============================================================================
--- MODULE: Driver Control Session Requests
--- DESCRIPTION:
--- Runs a session over in-memory ports and pins what each refused start and
--- refused request returns, writes and logs.
---
--- FEATURES & RATIONALE:
--- 1. A request must be answered exactly once in the result file: the tool that
---    wrote it waits for that file and nothing else.
--- 2. A start that failed at any step must leave no session file: a tool would
---    write requests that nobody reads.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.core.lifecycle.driver_control_session")

local with_session, start, ring = Session.run, Session.start, Session.ring
local request_text, refused, assert_log = Session.request_text, Session.refused, Session.assert_log
local SPEC, FOLDER, SESSION = Session.SPEC, Session.FOLDER, Session.SESSION
local REQUEST, RESULT = Session.REQUEST, Session.RESULT

helpers.describe("driver control session: construction", function()
	local valid = { spec = SPEC, folder = FOLDER, pid = 1, request_reload = function() end, ports = {} }
	local absent = {}
	for _, case in ipairs({
		{ "spec", absent, "needs its declaration" }, { "spec", "spec", "needs its declaration" },
		{ "folder", absent, "needs its folder" }, { "folder", "", "needs its folder" },
		{ "pid", absent, "needs this process id" }, { "pid", "1", "needs this process id" }, { "pid", 0, "needs this process id" },
		{ "request_reload", absent, "needs the termination coordinator" },
		{ "request_reload", "reload", "needs the termination coordinator" },
	}) do
		helpers.it("refuses " .. case[1] .. " = " .. (case[2] == absent and "none" or '"' .. tostring(case[2]) .. '"'), function()
			with_session(function(_, _, DriverControl)
				local options = {}
				for key, value in pairs(valid) do options[key] = value end
				options[case[1]] = case[2] ~= absent and case[2] or nil
				local ok, err = pcall(DriverControl.new, options)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "driver control " .. case[3])
			end)
		end)
	end

	helpers.it("refuses options that are no table, and accepts the smallest process id", function()
		with_session(function(_, _, DriverControl)
			local ok, err = pcall(DriverControl.new, "options")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "driver control needs its declaration")
			helpers.assert_eq(DriverControl.new(valid).pid, 1)
		end)
	end)
end)

helpers.describe("driver control session: start", function()
	for _, case in ipairs({
		{ "the folder is not private", function(world) world.ports.private_dir = function() return false end end,
			"the control folder could not be made private: " .. FOLDER },
		{ "the owed completion cannot be written", function(world)
			world.files[RESULT] = '{"schema":1,"request_id":"r1","state":"requested","driver_pid":777,"successor_pid":777}\n'
			world.ports.write = function() return false end
		end, "the completion could not be written" },
		{ "the random source gives nothing", function(world) world.ports.random_hex = function() return nil end end,
			"the system random generator gave no token" },
		{ "the random source gives too little", function(world) world.ports.random_hex = function() return "ab" end end,
			"the system random generator gave no token" },
		{ "no watcher is constructed", function(world) world.ports.watch = function() return nil end end,
			"the control folder watcher was not constructed" },
		{ "the watcher is refused", function(world) world.ports.watch = function() return false end end,
			"the control folder watcher was not constructed" },
		{ "the watcher does not start", function(world) world.watcher.start = function() return true end end,
			"the control folder watcher did not start" },
		{ "the session file cannot be written", function(world) world.ports.write = function() return false end end,
			"the session file could not be written" },
	}) do
		helpers.it("raises that " .. case[1] .. ", and leaves no session behind", function()
			with_session(function(session, world)
				case[2](world)
				local ok, err = pcall(session.start, session)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err:sub(1, #case[3]), case[3], "the message comes first, with no position added")
				helpers.assert_contains(err, "stack traceback")
				helpers.assert_eq(session.active, false)
				helpers.assert_nil(world.files[SESSION])
				helpers.assert_eq(session:stop(), true, "the failed start left nothing to stop")
			end)
		end)
	end
end)

helpers.describe("driver control session: a start that is retired, repeated or owed", function()
	for _, case in ipairs({
		{ "construction", "watch", function(session, world)
			world.ports.watch = function() session:stop(); return world.watcher end
		end },
		{ "activation", "start", function(session, world)
			world.watcher.start = function(self) session:stop(); return self end
		end },
		{ "readiness publication", "write", function(session, world)
			world.ports.write = function(path, text) world.files[path] = text; session:stop(); return true end
		end },
	}) do
		helpers.it("raises that it was retired during " .. case[1], function()
			with_session(function(session, world)
				case[3](session, world)
				local ok, err = pcall(session.start, session)
				helpers.assert_eq(ok, false)
				local message = "the control session was retired during " .. case[1]
				helpers.assert_eq(err:sub(1, #message), message)
				helpers.assert_nil(world.files[SESSION])
			end)
		end)
	end

	helpers.it("completes the reload it owed, and writes nothing else before its session", function()
		with_session(function(session, world)
			session:start()
			helpers.assert_eq(world.private, FOLDER)
			helpers.assert_eq(world.watched, FOLDER)
			helpers.assert_eq(world.writes, 1, "a boot that owes nothing writes its session alone")
			assert_log(world)
		end)
		with_session(function(session, world)
			world.files[RESULT] = '{"schema":1,"request_id":"r1","state":"requested","driver_pid":777,"successor_pid":777}\n'
			session:start()
			helpers.assert_eq(world.files[RESULT],
				'{"schema":1,"request_id":"r1","state":"completed","driver_pid":777,"successor_pid":777}\n')
			assert_log(world, "success driver_control: Reload request completed after the controlled reload of pid 777.")
		end)
	end)

	helpers.it("blames the caller of a second start", function()
		with_session(function(session)
			session:start()
			local ok, err = pcall(function()
				session:start()
				return true
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "test_session_requests.lua:")
			helpers.assert_contains(err, "cannot be started twice")
		end)
	end)
end)

helpers.describe("driver control session: request outcomes", function()
	helpers.it("answers and serves two requests in turn, each on its own timer", function()
		with_session(function(session, world)
			start(session, world)
			for index, id in ipairs({ "r1", "r2" }) do
				local timer = ring(world, request_text(id))
				helpers.assert_eq(#world.reloads, index)
				helpers.assert_eq(#world.cancelled, index)
				helpers.assert_eq(rawequal(world.cancelled[index], timer), true, "a delivered timer is released")
				helpers.assert_eq(world.files[RESULT], string.format(
					'{"schema":1,"request_id":"%s","state":"requested","driver_pid":777,"successor_pid":777}\n', id))
			end
			assert_log(world, "info driver_control: Reload request r1 admitted", "Reload request r2 admitted")
			helpers.assert_eq(session:stop(), true)
			helpers.assert_eq(#world.cancelled, 2, "released timers are not cancelled again")
		end)
	end)

	helpers.it("queues one request at a time, and none once stopped", function()
		with_session(function(session, world)
			start(session, world)
			helpers.assert_eq(session:queue_request(), true)
			helpers.assert_eq(session:queue_request(), false)
			world.deliver({ REQUEST })
			helpers.assert_eq(#world.timers, 1)
			session:stop()
			helpers.assert_eq(session:queue_request(), false)
			helpers.assert_eq(#world.timers, 1)
		end)
	end)

	for _, case in ipairs({
		{ "accepted", function() return true end, true, nil, nil },
		{ "refused as busy", function() return false end, false, refused("r1", "busy"),
			"warn driver_control: Reload request r1 refused: another termination owns the driver." },
		{ "answered with something else", function() return "yes" end, false, refused("r1", "busy"),
			"another termination owns the driver." },
		{ "failed by a raising coordinator", function() error("coordinator missing") end, false, refused("r1", "failed"),
			"coordinator missing" },
		{ "accepted, then aborted at once", function(on_aborted) on_aborted(); return true end, false, refused("r1", "refused"),
			"warn driver_control: Reload request r1 aborted" },
	}) do
		helpers.it("reports a request " .. case[1], function()
			with_session(function(session, world)
				start(session, world)
				world.reload = case[2]
				world.files[REQUEST] = request_text("r1")
				helpers.assert_eq(session:handle(), case[3])
				helpers.assert_nil(world.files[REQUEST])
				if case[4] then helpers.assert_eq(world.files[RESULT], case[4]) end
				assert_log(world, "admitted", case[5])
			end)
		end)
	end
end)

helpers.describe("driver control session: refused requests", function()
	for _, case in ipairs({
		{ "a stale token", function() return request_text("r1", ("f"):rep(64)) end, refused("r1", "unauthenticated"), "unauthenticated" },
		{ "a text that is no request", function() return "reload" end, refused(nil, "malformed"), "malformed" },
		{ "an unreadable file", function(world)
			world.ports.read = function() return nil, "error" end
			return "anything"
		end, refused(nil, "malformed"), "malformed" },
	}) do
		helpers.it("consumes and refuses " .. case[1], function()
			with_session(function(session, world)
				start(session, world)
				world.files[REQUEST] = case[2](world)
				helpers.assert_eq(session:handle(), false)
				helpers.assert_nil(world.files[REQUEST])
				helpers.assert_eq(world.files[RESULT], case[3])
				helpers.assert_eq(#world.reloads, 0)
				assert_log(world, "warn driver_control: Reload request refused: " .. case[4])
			end)
		end)
	end

	helpers.it("refuses a request it cannot consume, which would run again", function()
		with_session(function(session, world)
			start(session, world)
			world.files[REQUEST] = request_text("r1")
			world.ports.remove = function() return false end
			helpers.assert_eq(session:handle(), false)
			helpers.assert_eq(#world.reloads, 0)
			helpers.assert_eq(world.files[RESULT], refused(nil, "failed"))
			assert_log(world, "could not be consumed")
		end)
	end)

	helpers.it("does nothing without a request file, or once stopped", function()
		with_session(function(session, world)
			start(session, world)
			helpers.assert_eq(session:handle(), false)
			helpers.assert_nil(world.files[RESULT])
			session:stop()
			world.files[REQUEST] = request_text("r1")
			helpers.assert_eq(session:handle(), false)
			helpers.assert_eq(world.files[REQUEST], request_text("r1"), "the request stays for the next driver")
			assert_log(world)
		end)
	end)

	helpers.it("logs a result that could not be written", function()
		with_session(function(session, world)
			start(session, world)
			world.ports.write = function() return false end
			world.files[REQUEST] = request_text("r1")
			helpers.assert_eq(session:handle(), true, "the reload was already decided")
			assert_log(world, "admitted", "could not be written: the result file could not be written.")
		end)
	end)
end)

return true
