--- tests/unit/diagnostics/engine/field_run/test_field_run_session_transcript.lua

--- ==============================================================================
--- MODULE: Field Run Session Transcript (macOS)
--- DESCRIPTION:
--- What a session writes, removes and logs when it starts, admits or refuses a
--- request, closes an interrupted run and stops.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.field_run_transcript")

local FOLDER = Fixture.FOLDER
local lines = Fixture.lines

--- A step that never answers, so the run stays open.
local function hanging(_, world) world.runners.alpha = function() end end

helpers.describe("field run requests", function()
	helpers.it("reads only its own request file from the watched folder", function()
		local _, world = Fixture.started(hanging)
		world.put("request.json", { schema = 1, request_id = "r1", steps = { "alpha" } })
		for _, paths in ipairs({ "text", {}, { 5 }, { FOLDER .. "/other-request.json" }, { FOLDER .. "/done.json" } }) do
			world.deliver(paths)
			world.advance(0)
		end
		helpers.assert_eq(world.events, {})
		world.deliver({ FOLDER .. "/x", FOLDER .. "/request.json" })
		world.advance(0)
		helpers.assert_eq(world.events[1], "remove request.json")
	end)

	helpers.it("ignores a second ring while one is pending and every ring after a stop", function()
		local session, world = Fixture.started(hanging)
		world.put("request.json", { schema = 1, request_id = "r1", steps = { "alpha" } })
		world.deliver({ FOLDER .. "/request.json" })
		world.deliver({ FOLDER .. "/request.json" })
		helpers.assert_eq(world.armed, 1)
		session:stop()
		local count = #world.events
		world.deliver({ FOLDER .. "/request.json" })
		world.advance(0)
		helpers.assert_eq({ world.armed, #world.events }, { 1, count })
	end)

	helpers.it("records a refusal with its reason and, when it had one, its identifier", function()
		local _, world = Fixture.started()
		world.put("request.json", { schema = 1, request_id = "r1", steps = { "ghost" } })
		world.deliver({ FOLDER .. "/request.json" })
		world.advance(0)
		helpers.assert_eq(world.events, { "remove request.json", "warn Field run request r1 refused: unknown_step.",
			"write refused.json" })
		helpers.assert_eq(world.json("refused.json"), { schema = 1, request_id = "r1", reason = "unknown_step" })
	end)

	helpers.it("says so when the refusal cannot be written", function()
		local _, world = Fixture.started(function(_, w) w.refuse_write = "refused" end)
		world.put("request.json", "junk")
		world.deliver({ FOLDER .. "/request.json" })
		world.advance(0)
		helpers.assert_eq(lines(world.events, "error"),
			{ "error Field run file " .. FOLDER .. "/refused.json could not be written: false." })
	end)

	helpers.it("ends each written document with one newline", function()
		local _, world = Fixture.started()
		world.put("request.json", "junk")
		world.deliver({ FOLDER .. "/request.json" })
		world.advance(0)
		local text = world.files[FOLDER .. "/refused.json"]
		helpers.assert_eq(text:sub(-2), "}\n")
	end)
end)

helpers.describe("field run start", function()
	helpers.it("closes the run a reload cut short and says so", function()
		local _, world = Fixture.started()
		world.put("running.json", { schema = 1, request_id = "old" })
		local session = Fixture.load(world.events)
		session.new({ spec = session.validate(Fixture.declaration()), folder = FOLDER, pid = 9,
			ports = world.ports }):start()
		helpers.assert_eq(lines(world.events, "warn"),
			{ "warn Field run old was cut short by a reload; closed as interrupted." })
		helpers.assert_eq(world.json("results/old/done.json"), { schema = 1, request_id = "old", pid = 9,
			interrupted = true, finished_at = "T1000", verdicts = {}, order = {} })
		helpers.assert_nil(world.files[FOLDER .. "/running.json"])
	end)

	helpers.it("leaves an existing done marker alone and drops an unreadable running marker", function()
		for _, case in ipairs({ { { request_id = "old" }, true, 0 }, { "junk", false, 1 }, { { request_id = 5 }, false, 1 },
			{ { request_id = "a b" }, false, 1 } }) do
			local events = {}
			local FieldRun = Fixture.load(events)
			local world = Fixture.world(events)
			world.put("running.json", case[1])
			if case[2] then world.put("results/old/done.json", "kept") end
			FieldRun.new({ spec = FieldRun.validate(Fixture.declaration()), folder = FOLDER, pid = 9,
				ports = world.ports }):start()
			helpers.assert_eq(#lines(events, "warn"), case[3])
			if case[3] == 1 then
				helpers.assert_eq(lines(events, "warn")[1],
					"warn An unreadable running marker was left by an earlier field run; removed.")
			end
			helpers.assert_eq(world.files[FOLDER .. "/results/old/done.json"], case[2] and "kept" or nil)
			helpers.assert_nil(world.files[FOLDER .. "/running.json"])
		end
	end)

	helpers.it("refuses a folder it cannot create and a watcher it cannot start", function()
		for _, case in ipairs({
			{ function(_, w) w.refuse_dir = "results" end,
				"the field run folder could not be created: " .. FOLDER },
			{ function(_, w) w.no_watcher = true end, "the field run folder watcher was not constructed" },
			{ function(_, w) w.watch_start = false end, "the field run folder watcher did not start" },
		}) do
			local ok, message = pcall(Fixture.started, case[1])
			helpers.assert_eq({ ok, message }, { false, case[2] })
		end
	end)
end)

helpers.describe("field run stop", function()
	helpers.it("closes a running run with its cause and withdraws the readiness file", function()
		for _, case in ipairs({
			{ { kind = "quit", reason = "user" }, "quit", "user", "quit", "user" },
			{ { kind = "bad kind" }, "redacted", "unknown", "redacted", "no reason" },
			{ nil, "unknown", "unknown", "teardown", "no reason" },
		}) do
			local session, world = Fixture.started(hanging)
			world.request({ "alpha" })
			for index = #world.events, 1, -1 do world.events[index] = nil end
			helpers.assert_eq(session:stop(case[1]), true)
			helpers.assert_eq(world.events, { "cancel 45", "write results/r1/done.json", "remove running.json",
				"warn Field run r1 cut short by a " .. case[4] .. " (" .. case[5]
					.. ") during step 'alpha'; closed as interrupted.",
				"watch stop", "remove ready.json" })
			local done = world.json("results/r1/done.json")
			helpers.assert_eq(done.cause, { kind = case[2], reason = case[3], step = "alpha" })
			helpers.assert_eq({ done.interrupted, done.request_id, done.pid, done.started_at },
				{ true, "r1", 7, "T1000" })
		end
	end)

	helpers.it("cancels a pending request and closes nothing twice", function()
		local session, world = Fixture.started(hanging)
		world.put("request.json", { schema = 1, request_id = "r1", steps = { "alpha" } })
		world.deliver({ FOLDER .. "/request.json" })
		session:stop()
		session:stop()
		helpers.assert_eq(lines(world.events, "cancel"), { "cancel 0" })
		helpers.assert_eq(lines(world.events, "write"), {})
		helpers.assert_eq(lines(world.events, "watch stop"), { "watch stop" })
	end)

	helpers.it("keeps a watcher that would not stop and says what it answered", function()
		for _, case in ipairs({ { "raise", "stuck" }, { false, "false" } }) do
			local session, world = Fixture.started()
			world.watch_stop = case[1]
			helpers.assert_eq(session:stop(), false)
			helpers.assert_eq(lines(world.events, "error"),
				{ "error The field run folder watcher could not stop: " .. case[2] .. "." })
			helpers.assert_true(session.watcher ~= nil)
		end
	end)
end)

helpers.describe("field run owner", function()
	local function owner()
		local events = {}
		local FieldRun = Fixture.load(events)
		local world = Fixture.world(events)
		world.ports.read_declaration = function() return require("core.text.engine.json").encode(Fixture.declaration()) end
		world.ports.installed_folder = function() return FOLDER end
		world.ports.pid = function() return 31 end
		return FieldRun, world, events
	end

	helpers.it("starts only for a developer clone, once", function()
		local FieldRun, world, events = owner()
		for _, root in ipairs({ 5, "relative" }) do
			helpers.assert_eq(FieldRun.start({ root = root, pid = 1, ports = world.ports }), false)
		end
		helpers.assert_eq(FieldRun.start(nil), false)
		helpers.assert_eq(events[1], "info Field run unavailable: this runtime is not in developer source mode.")
		helpers.assert_eq(FieldRun.start({ root = "/clone", pid = 1, ports = world.ports }), true)
		helpers.assert_eq(lines(events, "start"), { "start Starting the developer field run watcher…" })
		helpers.assert_eq(lines(events, "success"), { "success Developer field run watcher ready." })
		helpers.assert_eq(FieldRun.current().folder, FOLDER)
		local ok, message = pcall(function() FieldRun.start({ root = "/clone", ports = world.ports }) end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(message:match("transcript%.lua:%d+: the field run already has an owner$") ~= nil, message)
	end)

	helpers.it("reports why it could not start and keeps no owner", function()
		local FieldRun, world, events = owner()
		world.ports.read_declaration = function() return nil end
		helpers.assert_eq(FieldRun.start({ root = "/clone", pid = 1, ports = world.ports }), false)
		local function says(line, prefix)
			helpers.assert_true(line:sub(1, #prefix) == prefix and line:match("the declaration could not be read%.$") ~= nil,
				line)
		end
		says(lines(events, "error")[1], "error The developer field run watcher could not start: ")
		helpers.assert_nil(FieldRun.current())
		helpers.assert_nil(FieldRun.start_in_app({ ports = world.ports }))
		says(lines(events, "error")[2], "error The in-app field run session could not start: ")
	end)
end)
