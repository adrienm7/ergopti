--- tests/unit/ai/adapters/test_managed_ollama_daemon_transport_binding.lua

--- ==============================================================================
--- MODULE: Managed Daemon Transport Binding
--- DESCRIPTION:
--- Pins the ports handed to the shared lifecycle, the spawn arguments, the
--- preparation refusals, the callbacks delivered before a handle exists and the
--- bounded diagnostic and relay logging of the serve owner's stderr.
--- ==============================================================================

local helpers = require("tests.helpers")

local MAX = require("core.process.adapters.owned_program_runner").MAX_PROTOCOL_BYTES

local SCOPE = { "ai.adapters.managed_ollama_daemon", "core.process.adapters.shell_runner",
	"core.lifecycle.engine.core.managed_ollama_daemon_lifecycle", "core.logger.engine.logger" }

local REFUSAL = "Managed Ollama daemon admission refused: reason=protocol."

local function with_daemon(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { logs = {}, lifecycle_result = true, calls = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "warn" }) do
			logger[level] = function(_, format, ...) world.logs[#world.logs + 1] = level .. " " .. string.format(format, ...) end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.process.adapters.shell_runner"] = {
			spawn = function(...)
				world.spawn = table.pack(...)
				if world.on_spawn then world.on_spawn(world.spawn[3], world.spawn[4]) end
				if world.task_value ~= nil then return world.task_value or nil end
				local task = {}
				for _, name in ipairs({ "start", "terminate", "isSettled", "wasStartAttempted", "onSettled" }) do
					task[name] = function(...) world.calls[#world.calls + 1] = { name, ... }; return name end
				end
				if world.omit then task[world.omit] = nil end
				world.task = task
				return task
			end,
		}
		package.loaded["core.lifecycle.engine.core.managed_ollama_daemon_lifecycle"] = {
			new = function(task, nonce, ports, callbacks)
				world.lifecycle = { task = task, nonce = nonce, ports = ports, callbacks = callbacks }
				if not world.lifecycle_result then return nil, "state" end
				world.handle = { completed = {}, fed = {},
					complete = function(status, stdout) world.handle.completed[#world.handle.completed + 1] = { status, stdout } end,
					feed = function(chunk) world.handle.fed[#world.handle.fed + 1] = chunk end }
				return world.handle
			end,
		}
		package.loaded["ai.adapters.managed_ollama_daemon"] = nil
		body(helpers.load_with_stubs("ai.adapters.managed_ollama_daemon"), world)
	end)
end

local function prepare(daemon, world)
	world.callbacks = { on_ready = function() end }
	return daemon.prepare("exec serve", "nonce", world.callbacks)
end

local function session(body)
	with_daemon(function(daemon, world)
		prepare(daemon, world)
		body(world.spawn[3], function(stderr) world.spawn[4](nil, "", stderr) end, world)
	end)
end

helpers.describe("managed daemon preparation", function()
	helpers.it("spawns one owned private streaming shell", function()
		with_daemon(function(daemon, world)
			local handle, reason, partial = prepare(daemon, world)
			helpers.assert_true(handle == world.handle)
			helpers.assert_nil(reason)
			helpers.assert_nil(partial)
			helpers.assert_eq(world.spawn[1], "/bin/sh")
			helpers.assert_eq(world.spawn[2], { "-c", "exec serve" })
			helpers.assert_nil(world.spawn[5])
			helpers.assert_eq(world.spawn[6], true)
			helpers.assert_eq(world.spawn[7], true)
			helpers.assert_true(world.lifecycle.task == world.task)
			helpers.assert_eq(world.lifecycle.nonce, "nonce")
			helpers.assert_eq(world.lifecycle.ports.max_protocol_bytes, MAX)
		end)
	end)

	helpers.it("binds every port to the exact task and drops a foreign original", function()
		with_daemon(function(daemon, world)
			prepare(daemon, world)
			local ports = world.lifecycle.ports
			local cases = { start = "start", cancel = "terminate", is_settled = "isSettled",
				was_start_attempted = "wasStartAttempted" }
			for port, method in pairs(cases) do
				helpers.assert_eq(ports[port](world.task), method, port)
				helpers.assert_nil(ports[port]({}), port)
			end
			local observer = function() end
			helpers.assert_eq(ports.observe(world.task, observer), "onSettled")
			helpers.assert_true(world.calls[#world.calls][2] == observer)
			helpers.assert_nil(ports.observe({}, observer))
			helpers.assert_eq(#world.calls, 5)
		end)
	end)

	helpers.it("reads the caller's callbacks through and logs a released daemon", function()
		with_daemon(function(daemon, world)
			prepare(daemon, world)
			helpers.assert_true(world.lifecycle.callbacks.on_ready == world.callbacks.on_ready)
			world.lifecycle.callbacks.on_released({}, "dead_unpublished")
			helpers.assert_eq(world.logs, { "warn Owned Ollama daemon exited without publishing its port "
				.. "(dead_unpublished); released from the pause without a retirement receipt." })
		end)
	end)
end)

helpers.describe("managed daemon partial preparation", function()
	helpers.it("returns the partial task when a transport method is missing", function()
		for _, name in ipairs({ "start", "terminate", "isSettled", "wasStartAttempted", "onSettled" }) do
			with_daemon(function(daemon, world)
				world.omit = name
				local handle, reason, partial = prepare(daemon, world)
				helpers.assert_nil(handle, name)
				helpers.assert_eq(reason, "preparation")
				helpers.assert_true(partial == world.task)
				helpers.assert_nil(world.lifecycle)
			end)
		end
		with_daemon(function(daemon, world)
			world.task_value = false
			local handle, reason, partial = prepare(daemon, world)
			helpers.assert_nil(handle)
			helpers.assert_eq(reason, "preparation")
			helpers.assert_nil(partial)
		end)
	end)

	helpers.it("refuses a completion or output delivered while acquiring", function()
		for _, deliver in ipairs({ function(done) done(0, "", "") end, function(_, chunk) chunk(nil, "x", "") end }) do
			with_daemon(function(daemon, world)
				world.on_spawn = deliver
				local handle, reason, partial = prepare(daemon, world)
				helpers.assert_nil(handle)
				helpers.assert_eq(reason, "preparation")
				helpers.assert_true(partial == world.task)
				helpers.assert_nil(world.lifecycle)
			end)
		end
	end)

	helpers.it("returns the partial task when the lifecycle refuses it", function()
		with_daemon(function(daemon, world)
			world.lifecycle_result = false
			local handle, reason, partial = prepare(daemon, world)
			helpers.assert_nil(handle)
			helpers.assert_eq(reason, "preparation")
			helpers.assert_true(partial == world.task)
		end)
	end)

	helpers.it("ignores late output of a refused lifecycle and acknowledges early output", function()
		with_daemon(function(daemon, world)
			world.lifecycle_result = false
			local early
			world.on_spawn = function(_, chunk) early = chunk(nil, "x", "") end
			prepare(daemon, world)
			helpers.assert_eq(early, true)
		end)
		with_daemon(function(daemon, world)
			world.lifecycle_result = false
			prepare(daemon, world)
			world.spawn[3](0, "x", "")
			helpers.assert_eq(world.spawn[4](nil, "x", ""), true)
		end)
	end)

	helpers.it("feeds only real stdout and completes with status and remainder", function()
		with_daemon(function(daemon, world)
			prepare(daemon, world)
			local done, chunk = world.spawn[3], world.spawn[4]
			helpers.assert_eq(chunk(nil, "", ""), true)
			helpers.assert_eq(chunk(nil, nil, nil), true)
			helpers.assert_eq(chunk(nil, "frame\n", ""), true)
			helpers.assert_eq(world.handle.fed, { "frame\n" })
			done(3, "rest", "")
			helpers.assert_eq(world.handle.completed, { { 3, "rest" } })
		end)
	end)
end)

helpers.describe("managed daemon stderr diagnostics", function()
	helpers.it("logs a refusal split across chunks and completion only on a nonzero exit", function()
		session(function(done, stderr, world)
			stderr("Managed Ollama daemon admission ")
			done(1, "", "refused: reason=protocol.\n")
			helpers.assert_eq(world.logs, { "warn Managed Ollama daemon exited (status=1): " .. REFUSAL })
		end)
		session(function(done, stderr, world)
			stderr(REFUSAL .. "\n")
			done(0, "", "")
			helpers.assert_eq(world.logs, {})
		end)
		session(function(done, stderr, world)
			stderr(REFUSAL .. "\n")
			done(nil, "", "")
			helpers.assert_eq(world.logs, { "warn Managed Ollama daemon exited (status=nil): " .. REFUSAL })
		end)
	end)

	helpers.it("logs the refusal of a completion delivered while acquiring", function()
		with_daemon(function(daemon, world)
			world.on_spawn = function(done) done(1, "", REFUSAL) end
			prepare(daemon, world)
			helpers.assert_eq(world.logs, { "warn Managed Ollama daemon exited (status=1): " .. REFUSAL })
		end)
	end)

	helpers.it("keeps only the first 4096 bytes of diagnostics", function()
		session(function(done, stderr, world)
			stderr(string.rep("x", 4096 - #REFUSAL))
			stderr(REFUSAL)
			done(1, "", "")
			helpers.assert_eq(#world.logs, 1, "a refusal ending at byte 4096 is kept")
		end)
		session(function(done, stderr, world)
			stderr(string.rep("x", 4096 - #REFUSAL + 1))
			stderr(REFUSAL)
			done(1, "", "")
			helpers.assert_eq(world.logs, {}, "a refusal past byte 4096 is cut")
		end)
	end)
end)

helpers.describe("managed daemon relay lines", function()
	helpers.it("logs each relay event at its level, with its word", function()
		session(function(_, stderr, world)
			stderr("Managed Ollama proxy sign-in relay: started.\nManaged Ollama proxy sign-in relay: receipt_failed.\n"
				.. "Managed Ollama proxy sign-in relay: required basic.\n")
			helpers.assert_eq(world.logs, { "info Managed Ollama proxy sign-in relay: started.",
				"warn Managed Ollama proxy sign-in relay: receipt_failed.",
				"info Managed Ollama proxy sign-in relay: required basic." })
		end)
	end)

	helpers.it("logs only an exact relay line", function()
		session(function(_, stderr, world)
			stderr("prefix Managed Ollama proxy sign-in relay: started.\n"
				.. "Managed Ollama proxy sign-in relay: started. trailing\n\n")
			helpers.assert_eq(world.logs, {})
		end)
	end)

	helpers.it("bounds the pending relay line to its last 4096 bytes", function()
		local line = "Managed Ollama proxy sign-in relay: started.\n"
		session(function(_, stderr, world)
			stderr(string.rep("j", 5000))
			stderr("\n" .. line)
			helpers.assert_eq(world.logs, { "info Managed Ollama proxy sign-in relay: started." })
		end)
		session(function(_, stderr, world)
			-- The unterminated line keeps its start only while it fits the bound.
			local head = line:sub(1, -2)
			stderr("j\n" .. head)
			stderr(string.rep("j", 4096))
			stderr("\n")
			helpers.assert_eq(world.logs, {})
		end)
	end)
end)

helpers.describe("managed daemon observation receiver", function()
	helpers.it("refuses a task that is not a table", function()
		with_daemon(function(daemon)
			local receiver, reason = daemon.new(nil, string.rep("a", 32))
			helpers.assert_nil(receiver)
			helpers.assert_eq(reason, "protocol")
		end)
	end)
end)

return true
