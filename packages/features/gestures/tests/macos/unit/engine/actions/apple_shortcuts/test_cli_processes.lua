--- tests/unit/gestures/engine/actions/apple_shortcuts/test_cli_processes.lua

--- ==============================================================================
--- MODULE: Bounded Runs of the Command-Line Tool (macOS)
--- DESCRIPTION:
--- The processes the command-line transport starts for the owner: their
--- arguments, their byte limit and deadline, and what each end tells the owner
--- and the run.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local ID = "11111111-1111-1111-1111-111111111111"
local LISTING = "Resize (" .. ID .. ")\n"
local OWNED = { "shortcuts.adapters.apple_shortcuts_cli", "shortcuts.adapters.apple_shortcuts_native",
	"core.process.adapters.shell_runner", "core.events.timer_scheduler" }

--- One controlled process.
local function process(world, executable, args, done, chunk, environment, private)
	local task = { executable = executable, args = args, private = private, environment = environment, settled = false,
		starts = 0, stops = 0, chunk = function(out, err) return chunk(nil, out, err) end }
	function task.start()
		task.starts = task.starts + 1
		if world.on_start then world.on_start(task) end
		return world.start_answer
	end
	function task.terminate() task.stops = task.stops + 1; return true end
	function task.isSettled() return task.settled end
	function task.onSettled() return true end
	function task.exit(code, out, err) task.settled = true; done(code, out, err) end
	return task
end

--- Loads the ports over recording process and timer layers.
--- @param body function fn(world) world = { Cli, ports, run, tasks, timers, canceled }.
local function with_ports(body)
	helpers.with_fresh_modules(OWNED, function()
		local world = { tasks = {}, timers = {}, canceled = {}, committed = true, start_answer = true,
			identity = { executable = "/usr/bin/shortcuts", token = "CLI" }, run = { max_bytes = 100, timeout_sec = 60 } }
		package.loaded["shortcuts.adapters.apple_shortcuts_native"] = { cli_identity = function() return world.identity end }
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(...)
			local task = process(world, ...)
			world.tasks[#world.tasks + 1] = task
			if world.on_construct then world.on_construct(task) end
			if world.refuse_construction then return nil end
			return task
		end }
		package.loaded["core.events.timer_scheduler"] = {
			after = function(delay, fn)
				if world.timer_error then error(world.timer_error) end
				local timer = { delay = delay, fn = fn }
				world.timers[#world.timers + 1] = timer
				if world.on_timer then world.on_timer() end
				return timer, world.committed
			end,
			cancel = function(timer) world.canceled[#world.canceled + 1] = timer end,
		}
		world.Cli = require("shortcuts.adapters.apple_shortcuts_cli")
		world.ports = world.Cli.ports(function() return world.run end)

		--- Starts one listing; world.answers collects what the owner is told.
		function world.query(changes)
			local request = { nonce = 4, operation = "discover", limit = 100, timeout = 20 }
			for key, value in pairs(changes or {}) do request[key] = value end
			world.answers = {}
			world.handle = world.ports.query(request, function(...) world.answers[#world.answers + 1] = table.pack(...) end)
			return world.handle, world.tasks[#world.tasks]
		end

		--- Builds one run of the shortcut; world.results collects its successes.
		function world.invoke(arguments, executable)
			world.results = {}
			local scalar = Json.encode({ version = 1, executable = executable or "/usr/bin/shortcuts",
				arguments = Json.array(arguments or { "run", ID }) })
			return world.ports.invoke(scalar, function() end, function(success)
				world.results[#world.results + 1] = success
			end), world.tasks[#world.tasks]
		end
		body(world)
	end)
end

helpers.describe("the ports of the command-line tool (macOS)", function()
	helpers.it("qualify the tool while it is in place, and hand its identity on", function()
		with_ports(function(world)
			helpers.assert_eq(world.ports.qualified("discovery"), true)
			helpers.assert_eq(world.ports.identity(), world.identity)
			world.identity = nil
			helpers.assert_eq(world.ports.qualified("discovery"), false)
			helpers.assert_nil(world.ports.identity())
		end)
	end)

	helpers.it("blame the caller that gives no run to read", function()
		with_ports(function(world)
			local ok, message = pcall(function() world.Cli.ports(nil) end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(message:find("test_cli_processes.lua:%d+: .*current_run must be a function") ~= nil, message)
		end)
	end)
end)

helpers.describe("a listing for the owner (macOS)", function()
	helpers.it("is a private process whose reply answers the request", function()
		with_ports(function(world)
			local handle, task = world.query()
			helpers.assert_eq({ task.executable, task.args, task.private }, { "/usr/bin/shortcuts", { "list", "--show-identifiers" }, true })
			helpers.assert_eq(handle.start(), true)
			helpers.assert_eq(world.timers[1].delay, 20)
			helpers.assert_eq(task.chunk(LISTING:sub(1, 9), ""), true)
			task.exit(0, LISTING:sub(10), "")
			local answer = world.answers[1]
			helpers.assert_eq({ #world.answers, answer[1], answer[3] }, { 1, 0, "" })
			local reply = Json.decode_lossless(answer[2])
			helpers.assert_eq({ reply.nonce, reply.operation, reply.rows[1].id }, { 4, "discover", ID })
			helpers.assert_eq(world.canceled, { world.timers[1] }, "the deadline is over with the process")
			helpers.assert_eq(handle.isSettled(), true)
		end)
	end)

	helpers.it("keeps the rows of a discovery only, and lends copies", function()
		with_ports(function(world)
			helpers.assert_eq(world.Cli.observed_rows(), {})
			local handle, task = world.query()
			handle.start()
			task.exit(0, LISTING, "")
			world.Cli.observed_rows()[1].name = "changed"
			helpers.assert_eq(world.Cli.observed_rows(), { { id = ID, name = "Resize" } })
			handle, task = world.query({ operation = "revalidate", id = ID })
			handle.start()
			task.exit(0, "Renamed (" .. ID .. ")\n", "")
			helpers.assert_eq(world.Cli.observed_rows()[1].name, "Resize")
		end)
	end)

	helpers.it("answers a failure and no reply for any fault of the process", function()
		for label, case in pairs({
			["exit code"] = { 3, function(task) task.exit(3, LISTING, "") end },
			["unreadable"] = { 1, function(task) task.exit(0, "Resize", "") end },
			["too long"] = { 1, function(task) task.exit(0, LISTING .. string.rep("\n", 101 - #LISTING), "") end },
			["too late"] = { 1, function(task, world) world.timers[1].fn(); task.exit(0, LISTING, "") end },
		}) do
			with_ports(function(world)
				local handle, task = world.query()
				handle.start()
				case[2](task, world)
				helpers.assert_eq(world.answers, { { case[1], nil, "", n = 3 } }, label)
				helpers.assert_eq(world.Cli.observed_rows(), {}, label)
			end)
		end
	end)
end)

helpers.describe("the bounds of a process (macOS)", function()
	helpers.it("are required, positive numbers", function()
		with_ports(function(world)
			for label, changes in pairs({ ["limit text"] = { limit = "5" }, ["limit 0"] = { limit = 0 },
				["timeout text"] = { timeout = "5" }, ["timeout 0"] = { timeout = 0 } }) do
				helpers.assert_nil((world.query(changes)), label)
			end
			helpers.assert_eq(#world.tasks, 0)
			helpers.assert_true((world.query({ limit = 1, timeout = 0.5 })) ~= nil)
		end)
	end)

	helpers.it("count both streams, and stop the tool one byte after the limit", function()
		with_ports(function(world)
			local handle, task = world.query()
			handle.start()
			helpers.assert_eq(task.chunk(string.rep("a", 60), string.rep("b", 40)), true)
			helpers.assert_eq({ task.chunk(nil, ""), task.stops }, { true, 0 })
			helpers.assert_eq({ task.chunk("c", nil), task.stops }, { false, 1 })
			task.exit(15, "", "")
			helpers.assert_eq(world.answers[1][1], 15)
		end)
	end)

	helpers.it("hold while the process is being built", function()
		with_ports(function(world)
			world.on_construct = function(task) world.kept = task.chunk(string.rep("a", 101), "") end
			helpers.assert_true((world.query()) ~= nil)
			helpers.assert_eq(world.kept, false)
		end)
	end)

	helpers.it("arm no deadline for a process that did not start or is already over", function()
		with_ports(function(world)
			world.start_answer = false
			helpers.assert_eq(world.query().start(), false)
			world.start_answer = 1
			helpers.assert_eq(world.query().start(), false)
			world.start_answer = true
			world.on_start = function(task) task.exit(0, LISTING, "") end
			helpers.assert_eq(world.query().start(), true)
			helpers.assert_eq({ #world.timers, #world.canceled }, { 0, 0 })
		end)
	end)
end)

helpers.describe("the deadline of a process (macOS)", function()
	helpers.it("stop the tool when its deadline cannot be armed", function()
		for _, fault in ipairs({ "error", "refusal" }) do
			with_ports(function(world)
				if fault == "error" then world.timer_error = "no timer" else world.committed = false end
				local handle, task = world.query()
				helpers.assert_eq({ handle.start(), task.stops }, { false, 1 }, fault)
			end)
		end
	end)

	helpers.it("release a deadline armed while the process ended", function()
		with_ports(function(world)
			local handle, task = world.query()
			world.on_timer = function() task.exit(0, LISTING, "") end
			helpers.assert_eq(handle.start(), true)
			helpers.assert_eq(world.canceled, { world.timers[1] })
		end)
	end)

	helpers.it("stop the tool at the deadline, which is then no longer to cancel", function()
		with_ports(function(world)
			local handle, task = world.query()
			handle.start()
			world.timers[1].fn()
			helpers.assert_eq({ task.stops, #world.answers }, { 1, 0 })
			task.exit(15, "", "")
			helpers.assert_eq(world.canceled, {})
		end)
	end)

	helpers.it("cancel a deadline once, even when the process reports its end twice", function()
		with_ports(function(world)
			local handle, task = world.query()
			handle.start()
			task.exit(0, LISTING, "")
			task.exit(0, "", "")
			helpers.assert_eq(#world.canceled, 1)
		end)
	end)

	helpers.it("are nothing without a process", function()
		with_ports(function(world)
			world.refuse_construction = true
			helpers.assert_nil((world.query()))
			helpers.assert_nil((world.invoke()))
		end)
	end)
end)

helpers.describe("a run for the owner (macOS)", function()
	helpers.it("names the shortcut and only the files the run has", function()
		local INPUT = { "--input-path", "/tmp/in" }
		local OUTPUT = { "--output-path", "/tmp/out", "--output-type", "public.plain-text" }
		for _, case in ipairs({ { nil, nil, {} }, { "/tmp/in", nil, INPUT }, { nil, "/tmp/out", OUTPUT },
			{ "/tmp/in", "/tmp/out", { INPUT[1], INPUT[2], table.unpack(OUTPUT) } } }) do
			with_ports(function(world)
				world.run.input_path, world.run.output_path = case[1], case[2]
				local handle, task = world.invoke()
				helpers.assert_eq(task.args, { "run", ID, table.unpack(case[3]) })
				helpers.assert_eq({ handle.start(), world.timers[1].delay }, { true, 60 })
				helpers.assert_eq(handle.automationSettled(), false)
				task.exit(0, "", "")
				helpers.assert_eq({ handle.automationSettled(), world.results }, { true, { true } })
			end)
		end
	end)

	helpers.it("tells the run how the tool ended, and succeeds only on a clean end", function()
		for label, case in pairs({
			clean = { true, { 0, "note", false, false }, function(task) task.exit(0, "", "note") end },
			failed = { false, { 1, "Error", false, false }, function(task) task.exit(1, "", "Error") end },
			["too much"] = { false, { 0, "", true, false }, function(task) task.exit(0, string.rep("a", 101), "") end },
			["too late"] = { false, { 0, "", false, true }, function(task, world) world.timers[1].fn(); task.exit(0, "", "") end },
		}) do
			with_ports(function(world)
				local handle, task = world.invoke()
				handle.start()
				case[3](task, world)
				helpers.assert_eq(world.results, { case[1] }, label)
				local run = world.run
				helpers.assert_eq({ run.code, run.stderr, run.overflow, run.timed_out }, case[2], label)
			end)
		end
	end)

	helpers.it("is refused for any other program, before a process", function()
		with_ports(function(world)
			helpers.assert_nil((world.invoke(nil, "/bin/echo")))
			helpers.assert_nil((world.invoke({ "run" })))
			helpers.assert_nil((world.invoke({ "run", ID, "extra" })))
			helpers.assert_nil((world.invoke({ "view", ID })))
			helpers.assert_nil((world.invoke({ "run", "Resize" })))
			helpers.assert_nil(world.ports.invoke("not a program", function() end, function() end))
			world.run = nil
			helpers.assert_nil((world.invoke()))
			world.run = { timeout_sec = 60 }
			helpers.assert_nil((world.invoke()), "a run without a byte limit")
			helpers.assert_eq(#world.tasks, 0)
		end)
	end)
end)
