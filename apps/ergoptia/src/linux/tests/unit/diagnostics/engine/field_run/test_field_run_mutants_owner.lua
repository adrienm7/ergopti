--- tests/unit/diagnostics/engine/field_run/test_field_run_mutants_owner.lua

--- ==============================================================================
--- MODULE: Field Run Owner Edges (Linux)
--- DESCRIPTION:
--- The daemon's start, its defaults and failures, and its native ports over a
--- libuv double and a private folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")
local Logged = require("tests.support.diagnostics.field_run_logged")
local World = require("tests.support.diagnostics.field_run_world")

local count = Logged.count

local function temporary(body)
	local uv = require("luv")
	local root = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/field-run-XXXXXX"))
	local ok, err = pcall(body, root)
	os.execute("rm -rf -- " .. require("core.text.engine.utils_core").shell_quote(root))
	if not ok then error(err, 0) end
end

local function dev_root(root)
	return setmetatable({ root = function() return root end },
		{ __index = require("core.lifecycle.engine.dev_source") })
end

helpers.describe("field run start behaviour", function()
	helpers.it("logs a ready session and keeps the declaration it was given", function()
		local module, lines = Logged.load()
		local spec = World.shipped()
		local session = assert(module.start({ pid = 1, spec = spec, folder = World.FOLDER, ports = World.world().ports }))
		helpers.assert_eq(session.spec == spec, true)
		helpers.assert_eq(count(lines, "start", "Starting the field run session…"), 1)
		helpers.assert_eq(count(lines, "success", "Field run session ready."), 1)
	end)

	helpers.it("loads the shipped declaration and the developer folder by default", function()
		local module = Logged.load()
		Doubles.with({ ["core.lifecycle.engine.dev_source"] = dev_root("/clone") }, nil, function()
			local session = assert(module.start({ pid = 1, ports = World.world().ports }))
			helpers.assert_eq(session.spec.guard_step, World.linux_steps().guard_step)
			helpers.assert_eq(session.folder, "/clone/" .. session.spec.clone_folder)
		end)
	end)

	helpers.it("answers why without a shared tree or a run folder", function()
		local module, lines = Logged.load()
		Doubles.with({ ["core.fs.engine.paths"] = { shared_root = function() return nil end } }, nil, function()
			local session, why = module.start({ pid = 1, ports = World.world().ports })
			helpers.assert_nil(session)
			helpers.assert_eq(why, "the shared tree is missing")
		end)
		helpers.assert_eq(count(lines, "error", "The field run session could not start: the shared tree is missing."), 1)
		local spec = World.shipped()
		spec.installed_folder = { base = "FIELD_RUN_UNSET_BASE", segments = { "x" } }
		Doubles.with({ ["core.lifecycle.engine.dev_source"] = dev_root(nil) }, nil, function()
			local session, why = module.start({ pid = 1, spec = spec, ports = World.world().ports })
			helpers.assert_nil(session)
			helpers.assert_eq(why, "FIELD_RUN_UNSET_BASE is not set")
		end)
	end)

	helpers.it("hands over the in-app run the previous daemon died under", function()
		local module = Logged.load()
		local w = World.world()
		local results = World.FOLDER .. "/results"
		w.files[results .. "/app-1/accepted.json"] = '{"steps":["field_composer"]}'
		w.ports.list = function(path) return path == results and { "app-1" } or {} end
		assert(module.start({ pid = 1, spec = World.shipped(), folder = World.FOLDER, ports = w.ports }))
		local run = module.take_interrupted_in_app()
		helpers.assert_eq({ run.request_id, run.step, run.kind }, { "app-1", "field_composer", "lost" })
	end)
end)

--- Starts a session on the daemon's ports, with libuv calls replaced.
local function with_ports(replaced, body)
	local module = Logged.load()
	temporary(function(root)
		local uv = setmetatable({}, { __index = require("luv") })
		local session
		Doubles.with({ luv = uv }, nil, function()
			session = assert(module.start({ pid = 1, spec = World.shipped(), folder = root .. "/run" }))
		end)
		for name, value in pairs(replaced) do uv[name] = value end
		local ok, err = pcall(body, session.ports, root)
		for name in pairs(replaced) do uv[name] = nil end
		session:stop()
		if not ok then error(err, 0) end
	end)
end

helpers.describe("field run native port edges", function()
	helpers.it("arms a one-shot timer with no delay for a past deadline", function()
		local armed
		with_ports({ new_timer = function()
			return { start = function(_, ms, again) armed = { ms, again } end, is_closing = function() return true end }
		end }, function(ports)
			ports.after(-5, function() end)
			helpers.assert_eq(armed, { 0, 0 })
		end)
	end)

	helpers.it("says when the system gives no inotify handle", function()
		with_ports({ new_fs_event = function() return nil end }, function(ports, root)
			local watcher, why = ports.watch(root, function() end)
			helpers.assert_nil(watcher)
			helpers.assert_eq(why, "no inotify handle")
		end)
	end)

	helpers.it("ignores a folder event that names nothing", function()
		local notify
		with_ports({ new_fs_event = function()
			return { start = function(_, _, _, callback) notify = callback; return true end,
				stop = function() end, close = function() end }
		end }, function(ports, root)
			local names = {}
			assert(ports.watch(root, function(name) names[#names + 1] = tostring(name) end))
			notify(nil, nil)
			notify(nil, "a")
			helpers.assert_eq(names, { "a" })
		end)
	end)

	helpers.it("writes through a staging file", function()
		with_ports({}, function(ports, root)
			local path = root .. "/doc.json"
			assert(require("luv").fs_mkdir(path .. ".tmp", 448))
			helpers.assert_eq(ports.write(path, "text"), false)
			helpers.assert_eq(ports.exists(path), false)
		end)
	end)

	helpers.it("reads the configuration the settings owner names", function()
		with_ports({}, function(ports, root)
			local config = root .. "/named.toml"
			ports.write(config, "a = 1")
			Doubles.with({ ["settings.engine.paths"] = { config = function(name)
				helpers.assert_eq(name, "config.toml")
				return config
			end } }, nil, function()
				helpers.assert_eq(ports.config_bytes(), "a = 1")
			end)
		end)
	end)
end)

helpers.describe("field run native port handles", function()
	helpers.it("closes the folder watch it could not start, and the one it is told to", function()
		local calls = {}
		local function called(name) return function() calls[#calls + 1] = name end end
		local answer = { nil, "ENOSPC" }
		with_ports({ new_fs_event = function()
			return { start = function() return answer[1], answer[2] end, stop = called("stop"), close = called("close") }
		end }, function(ports, root)
			local watcher, why = ports.watch(root, function() end)
			helpers.assert_eq({ watcher, why, calls }, { nil, "ENOSPC", { "close" } })
			answer, calls = { true }, {}
			watcher = ports.watch(root, function() end)
			helpers.assert_eq(calls, {})
			helpers.assert_eq(watcher.close(), true)
			helpers.assert_eq(calls, { "stop", "close" })
		end)
	end)

	helpers.it("stops and closes a timer it cancels, once", function()
		with_ports({}, function(ports)
			local calls, closing = {}, false
			local timer = { is_closing = function() return closing end,
				stop = function() calls[#calls + 1] = "stop" end,
				close = function() calls[#calls + 1] = "close"; closing = true end }
			ports.cancel(timer)
			ports.cancel(timer)
			helpers.assert_eq(calls, { "stop", "close" })
		end)
	end)

	helpers.it("reads the time of the call, not of the loop's last turn", function()
		local loop_time, real_time = 100, 100
		with_ports({ update_time = function() loop_time = real_time end, now = function() return loop_time end },
			function(ports)
				helpers.assert_eq(ports.now_ms(), 100)
				real_time = 450
				helpers.assert_eq(ports.now_ms(), 450)
			end)
	end)
end)
