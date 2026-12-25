--- tests/unit/ai/adapters/test_runtime_host_children_and_loopback.lua

--- ==============================================================================
--- MODULE: Local Runtime Host Children, Loopback And Timers
--- DESCRIPTION:
--- Pins the shell line of a spawned runtime, its line streaming, the pinning of
--- every native task, terminate/kill/pid, the loopback status mapping and the
--- timer cancellation.
--- ==============================================================================

local helpers = require("tests.helpers")

local SCOPE = { "ai.adapters.runtime_host", "core.logger.engine.logger", "core.process.adapters.task_lifecycle",
	"core.network.adapters.http_client", "core.events.timer_scheduler", "core.timing.engine.timings" }

local function with_host(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { tasks = {}, terminated = {}, start_result = true, construct = true, logs = {}, clients = {} }
		local logger = helpers.make_logger_stub()
		logger.info = function(_, format, ...) world.logs[#world.logs + 1] = string.format(format, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.process.adapters.task_lifecycle"] = {
			native = function(label, path, done, chunk_or_args, args)
				if not world.construct then return nil end
				local task = { label = label, path = path, done = done }
				if type(chunk_or_args) == "function" then task.chunk, task.args = chunk_or_args, args
				else task.args = chunk_or_args end
				function task:pid() return world.pid end
				world.tasks[#world.tasks + 1] = task
				return task
			end,
			start = function(task, label)
				task.start_label = label
				local result = world.start_result
				if type(result) == "function" then return result(task) end
				return result
			end,
			terminate = function(task, label)
				world.terminated[#world.terminated + 1] = { task, label }
				return "accepted"
			end,
		}
		package.loaded["core.network.adapters.http_client"] = {
			new = function(options)
				local client = { options = options }
				client.get = function(url, headers, callback) client.url, client.headers, client.callback = url, headers, callback end
				client.post = function(url, headers, body, callback)
					client.url, client.headers, client.body, client.callback = url, headers, body, callback
				end
				world.clients[#world.clients + 1] = client
				return client
			end,
		}
		package.loaded["core.events.timer_scheduler"] = {
			after = function(seconds, fn) world.after = { seconds, fn }; return "handle" end,
			cancel = function(handle) world.cancelled = handle end,
		}
		package.loaded["ai.adapters.runtime_host"] = nil
		-- load_with_stubs drops the timing registry, so the module is required again over the fake one.
		helpers.load_with_stubs("ai.adapters.runtime_host")
		package.loaded["core.timing.engine.timings"] = { ms = function(group, key) return group .. ":" .. key end }
		package.loaded["ai.adapters.runtime_host"] = nil
		local host = require("ai.adapters.runtime_host")
		world.logs = {}
		logger.info = function(_, format, ...) world.logs[#world.logs + 1] = string.format(format, ...) end
		body(host, world)
	end)
end

local function pinned(host, task) return host._active_tasks[task] == true end

local function answer(world, result)
	world.clients[#world.clients].callback(result)
end

helpers.describe("runtime host child processes", function()
	helpers.it("builds one exec line: prelude, sorted exports, quoted program and arguments", function()
		with_host(function(host, world)
			local handle, err = host.spawn({ label = "server", command = "/opt/my server", arguments = { "--port", 8080, "a'b" },
				environment = { B_2 = "two words", A = 1 }, prelude = "set -e; " }, function() end)
			helpers.assert_nil(err)
			helpers.assert_true(handle ~= nil)
			local task = world.tasks[1]
			helpers.assert_eq(task.path, "/bin/bash")
			helpers.assert_eq(task.label, "server")
			helpers.assert_eq(task.start_label, "server")
			helpers.assert_eq(task.args[1], "-c")
			helpers.assert_eq(task.args[2],
				"set -e; export A='1'; export B_2='two words'; exec '/opt/my server' '--port' '8080' 'a'\\''b'")
			helpers.assert_eq(#task.args, 2)
			helpers.assert_eq(world.logs, { "Started server." })
			helpers.assert_true(pinned(host, task))
		end)
	end)

	helpers.it("labels a child by its command and runs without arguments or environment", function()
		with_host(function(host, world)
			host.spawn({ command = "/bin/x" }, function() end)
			helpers.assert_eq(world.tasks[1].label, "/bin/x")
			helpers.assert_eq(world.tasks[1].args[2], "exec '/bin/x'")
			helpers.assert_eq(world.logs, { "Started /bin/x." })
		end)
	end)

	helpers.it("refuses an environment name that is not an identifier", function()
		with_host(function(host, world)
			for _, name in ipairs({ "1X", "A B", "A-B", "" }) do
				local handle, err = host.spawn({ command = "/bin/x", environment = { [name] = "v" } }, function() end)
				helpers.assert_nil(handle)
				helpers.assert_eq(err, "invalid environment name " .. name)
			end
			helpers.assert_eq(#world.tasks, 0)
			helpers.assert_true(host.spawn({ command = "/bin/x", environment = { _a1 = "v" } }, function() end) ~= nil)
		end)
	end)

	helpers.it("splits both streams into lines, strips CR and keeps streaming after a raising receiver", function()
		with_host(function(host, world)
			local lines = {}
			host.spawn({ command = "/bin/x" }, function() end, function(line, stream)
				lines[#lines + 1] = stream .. "=" .. line
				if line == "boom" then error("refused") end
			end)
			local task = world.tasks[1]
			helpers.assert_eq(task.chunk(task, "par", "err1\r\n"), true)
			helpers.assert_eq(task.chunk(task, "tial\r\nboom\nnext\n", ""), true)
			helpers.assert_eq(task.chunk(task, nil, "e2\n\ne3\n"), true)
			helpers.assert_eq(lines, { "stderr=err1", "stdout=partial", "stdout=boom", "stdout=next",
				"stderr=e2", "stderr=", "stderr=e3" })
		end)
	end)

	helpers.it("accepts chunks when no line receiver was given", function()
		with_host(function(host, world)
			host.spawn({ command = "/bin/x" }, function() end)
			helpers.assert_eq(world.tasks[1].chunk(nil, "a\n", "b\n"), true)
		end)
	end)
end)

helpers.describe("runtime host child retirement", function()
	helpers.it("unpins on completion and reports the exit status once, even if the receiver raises", function()
		with_host(function(host, world)
			local exits = {}
			host.spawn({ command = "/bin/x" }, function(status) exits[#exits + 1] = status; error("refused") end)
			local task = world.tasks[1]
			task.done(7, "out", "err")
			helpers.assert_eq(exits, { 7 })
			helpers.assert_true(not pinned(host, task))
		end)
	end)

	helpers.it("reports a task that cannot be created or started, without pinning it", function()
		with_host(function(host, world)
			world.construct = false
			local handle, err = host.spawn({ command = "/bin/x" }, function() end)
			helpers.assert_nil(handle)
			helpers.assert_eq(err, "the task could not be created")
			helpers.assert_nil(next(host._active_tasks))
			world.construct, world.start_result = true, function(task)
				helpers.assert_true(pinned(host, task), "the task is pinned before it starts")
				return false
			end
			handle, err = host.spawn({ command = "/bin/x" }, function() end)
			helpers.assert_nil(handle)
			helpers.assert_eq(err, "the task did not start")
			helpers.assert_nil(next(host._active_tasks))
			helpers.assert_eq(world.logs, {})
		end)
	end)

	helpers.it("terminates the exact task and reads its pid", function()
		with_host(function(host, world)
			local handle = host.spawn({ label = "srv", command = "/bin/x" }, function() end)
			helpers.assert_eq(handle.terminate(), "accepted")
			helpers.assert_eq(world.terminated, { { world.tasks[1], "srv" } })
			world.pid = 321
			helpers.assert_eq(handle.pid(), 321)
			world.pid = "no"
			helpers.assert_nil(handle.pid())
			world.tasks[1].pid = function() error("refused") end
			helpers.assert_nil(handle.pid())
			helpers.assert_eq(handle.kill(), false)
			helpers.assert_eq(#world.tasks, 1)
		end)
	end)

	helpers.it("kills the exact pid through a pinned /bin/kill until it completes", function()
		with_host(function(host, world)
			local handle = host.spawn({ label = "srv", command = "/bin/x" }, function() end)
			world.pid = "321"
			helpers.assert_eq(handle.kill(), false, "a non numeric pid is not killed")
			world.pid = 321
			helpers.assert_eq(handle.kill(), true)
			local killer = world.tasks[2]
			helpers.assert_eq(killer.path, "/bin/kill")
			helpers.assert_eq(killer.label, "srv kill")
			helpers.assert_eq(killer.start_label, "srv kill")
			helpers.assert_eq(killer.args, { "-KILL", "321" })
			helpers.assert_true(pinned(host, killer))
			killer.done(0)
			helpers.assert_true(not pinned(host, killer))
		end)
	end)

	helpers.it("reports a kill that cannot be created or started", function()
		with_host(function(host, world)
			local handle = host.spawn({ command = "/bin/x" }, function() end)
			world.pid = 5
			world.construct = false
			helpers.assert_eq(handle.kill(), false)
			world.construct, world.start_result = true, false
			helpers.assert_eq(handle.kill(), false)
			helpers.assert_true(not pinned(host, world.tasks[2]))
		end)
	end)
end)

helpers.describe("runtime host loopback and timers", function()
	for _, method in ipairs({ "probe", "post" }) do
		helpers.it("maps every unusable " .. method .. " answer to status 0", function()
			with_host(function(host, world)
				local seen = {}
				local function on_result(status, body) seen[#seen + 1] = { status, body }; error("refused") end
				if method == "probe" then host.probe("http://127.0.0.1:1/x", on_result)
				else host.post("http://127.0.0.1:1/x", "{}", on_result) end
				local client = world.clients[1]
				helpers.assert_eq(client.url, "http://127.0.0.1:1/x")
				helpers.assert_eq(client.options.timeout_ms, "llm:owned_runtime_"
					.. (method == "probe" and "probe" or "request") .. "_timeout_ms")
				if method == "post" then
					helpers.assert_eq(client.headers, { ["Content-Type"] = "application/json" })
					helpers.assert_eq(client.body, "{}")
				else
					helpers.assert_eq(client.headers, {})
				end
				answer(world, { status = 200, body = "ok" })
				answer(world, { status = "204" })
				answer(world, { status = -1, body = "b" })
				answer(world, { status = "x" })
				answer(world, "text")
				helpers.assert_eq(seen[1], { 200, "ok" })
				helpers.assert_eq(seen[2][1], 204)
				helpers.assert_eq(seen[3], { 0, "b" })
				helpers.assert_eq(seen[4][1], 0)
				helpers.assert_eq(seen[5][1], 0)
				helpers.assert_nil(seen[5][2])
			end)
		end)
	end

	helpers.it("arms one timer and cancels the exact handle", function()
		with_host(function(host, world)
			local fn = function() end
			local cancel = host.after(3, fn)
			helpers.assert_eq(world.after[1], 3)
			helpers.assert_true(world.after[2] == fn)
			helpers.assert_nil(world.cancelled)
			cancel()
			helpers.assert_eq(world.cancelled, "handle")
		end)
	end)
end)

return true
