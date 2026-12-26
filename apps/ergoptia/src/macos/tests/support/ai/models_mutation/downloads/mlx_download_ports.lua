--- tests/support/ai/models_mutation/downloads/mlx_download_ports.lua

--- ==============================================================================
--- MODULE: MLX Download Port Fakes
--- DESCRIPTION:
--- The ports the MLX downloader reaches, answering through the hooks of one world
--- and journaling each effect. The timer and task fakes keep the contracts of
--- their adapters: a handle lives while handle.timer is set, and only a settled
--- stop clears it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json    = require("core.text.engine.json")
local State   = require("tests.support.ai.models_mutation.downloads.mlx_download_state")

local M = {}

local LOG_TAG    = "menu_llm.mlx"
local render     = State.render
local render_all = State.render_all

--- Adds the logger: every line, and every guarded boundary by its label.
--- @param world table
--- @param modules table Module name to fake.
local function add_logger(world, modules)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			local prefix = tag == LOG_TAG and "" or "[" .. tostring(tag) .. "] "
			world.event("log " .. level .. ": " .. prefix .. string.format(message, ...))
		end
	end
	logger.callback = function(tag, label, callback, ...)
		helpers.assert_eq(tag, LOG_TAG, "every guarded boundary logs under the download tag")
		world.labels[#world.labels + 1] = label
		world.answer("before " .. tostring(label))
		if type(callback) ~= "function" then
			world.event("log error: Callback '" .. tostring(label) .. "' is not callable.")
			return false, "not callable"
		end
		local results = table.pack(xpcall(callback, function(err)
			-- The source position of an error is no part of its message.
			return (tostring(err):gsub("^[^\n]-%.lua:%d+: ", ""))
		end, ...))
		if not results[1] then
			world.event("log error: Callback '" .. tostring(label) .. "' raised.")
		end
		world.answer("after " .. tostring(label))
		return table.unpack(results, 1, results.n)
	end
	modules["core.logger.engine.logger"] = logger
end

--- Adds the locale and the notifications.
--- @param world table
--- @param modules table Module name to fake.
local function add_messages(world, modules)
	modules["core.i18n.engine.i18n"] = {
		get = function(key)
			local takes_name = key:match("_body$") or key == "mlx.model_ready"
			return world.answer("text " .. key, "<" .. key .. (takes_name and " %s>" or ">"))
		end,
		format = function(key, ...) return "<" .. key .. " " .. render_all(...) .. ">" end,
	}
	modules["core.ui.engine.notifications"] = {
		notify = function(...) return world.event("notify " .. render_all(...), true) end,
	}
end

--- Adds the timer scheduler.
--- @param world table
--- @param modules table Module name to fake.
local function add_timers(world, modules)
	modules["core.events.timer_scheduler"] = {
		after = function(delay, callback)
			local handle = { delay = delay, callback = callback, timer = {}, observers = {} }
			world.timers[#world.timers + 1] = handle
			return world.event("timer arm " .. tostring(delay), handle, true)
		end,
		cancel = function(handle)
			local settled = world.event("timer cancel " .. tostring(handle.delay), true)
			if settled == true then handle.timer = nil end
			return settled
		end,
		onSettled = function(handle, observer)
			handle.observers[#handle.observers + 1] = observer
			return world.event("timer observe " .. tostring(handle.delay), true)
		end,
	}
end

--- Adds the native tasks.
--- @param world table
--- @param modules table Module name to fake.
local function add_tasks(world, modules)
	modules["core.process.adapters.task_lifecycle"] = {
		native = function(label, path, on_done, on_stream, args)
			local kind = path == "/usr/bin/tail" and "tail" or "launcher"
			local task = { kind = kind, running = false }
			--- Ends the task with one exit code and its last output.
			function task.finish(code, stdout, stderr)
				task.running = false
				return on_done(code, stdout, stderr)
			end
			--- Streams one chunk.
			function task.emit(stdout, stderr) return on_stream(task, stdout, stderr) end
			function task.terminate(self)
				helpers.assert_eq(self, task, "a signal addresses its own task")
				return world.event("task terminate " .. kind, task)
			end
			function task.isRunning(self)
				helpers.assert_eq(self, task, "a probe addresses its own task")
				return world.answer("running " .. kind, task.running)
			end
			world.tasks[#world.tasks + 1] = task
			return world.event("task new " .. render_all(label, path)
				.. (args and " | " .. table.concat(args, " ") or ""), task)
		end,
		start = function(task, label)
			task.running = true
			return world.event("task start " .. render_all(task.kind, label), true)
		end,
	}
end

--- Adds the file system and the JSON codec.
--- @param world table
--- @param modules table Module name to fake.
local function add_files(world, modules)
	local files = world.files
	modules["core.fs.adapters.file_system"] = {
		classify_no_follow = function(path)
			return world.answer("classify " .. path, files[path] and { mode = "file" } or nil,
				files[path] and "ok" or "absent")
		end,
		read_with_status = function(path)
			return world.answer("read " .. path, files[path], files[path] and "ok" or "absent")
		end,
		remove_if_unchanged = function(path, expected)
			helpers.assert_eq(expected.status, "ok")
			if files[path] ~= expected.content then return false end
			local removed, detail, receipt, retry = world.event("remove unchanged " .. path, true)
			if removed == true then files[path] = nil end
			return removed, detail, receipt, retry
		end,
	}
	modules["core.fs.adapters.json_codec"] = {
		decode = function(raw)
			local value = Json.decode(raw)
			if value == nil then return nil, "invalid JSON" end
			return world.answer("decode", value, nil)
		end,
	}
end

--- Adds the network policy and the network admission.
--- @param world table
--- @param modules table Module name to fake.
local function add_network(world, modules)
	modules["ai.engine.api.network_env"] = {
		managed_http_prelude = function(label)
			return world.answer("prelude", "echo prelude " .. tostring(label), nil)
		end,
		uses_managed_transport = function() return world.answer("transport", true, nil) end,
	}
	modules["ai.engine.api.opaque_network_admission"] = {
		refusal_exit_code = 78,
		new = function()
			return {
				push = function(stderr) world.answer("admission push", stderr) end,
				finish = function(code) return world.answer("admission finish", nil, code) end,
			}
		end,
		report = function(receipt, capabilities)
			return world.event("admission report " .. render_all(receipt, capabilities), nil)
		end,
	}
end

--- Adds the progress window.
--- @param world table
--- @param modules table Module name to fake.
local function add_window(world, modules)
	modules["updater.ui.download_window"] = {
		session_id = function() return world.answer("session_id", world.session) end,
		is_active = function() return world.answer("is_active", world.window_active) end,
		show = function(options)
			world.window = options
			world.session = world.session + 1
			world.window_active = true
			return world.event("window show " .. render(options), true)
		end,
		update = function(...) return world.event("window update " .. render_all(...), true) end,
		complete = function(...) return world.event("window complete " .. render_all(...), true) end,
		focus = function() return world.event("window focus", true) end,
	}
end

--- Builds every port over one world.
--- @param world table
--- @return table modules Module name to fake.
function M.build(world)
	local modules = {}
	add_logger(world, modules)
	add_messages(world, modules)
	add_timers(world, modules)
	add_tasks(world, modules)
	add_files(world, modules)
	add_network(world, modules)
	if world.plan.window ~= false then add_window(world, modules) end
	return modules
end

return M
