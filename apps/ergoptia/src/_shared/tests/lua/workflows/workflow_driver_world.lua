--- _shared/tests/lua/workflows/workflow_driver_world.lua

--- ==============================================================================
--- MODULE: Workflow Driver Test World
--- DESCRIPTION:
--- Stands in for every service the macOS or Linux workflow module loads by
--- name, so a test runs a stored workflow through the module's own default
--- wiring and reads what each service received.
---
--- FEATURES & RATIONALE:
--- 1. The module is initialized without overrides: what it does with the real
---    service names is what a test observes.
--- 2. One world for both drivers: the same settings and lists, so one contract
---    can hold both to the same behavior.
--- 3. The shared data files are read from the real tree; every other file
---    lives in the world.
--- ==============================================================================

local Json = require("core.text.engine.json")

local M = {}

M.CONFIG_DIR = "/cfg/ergopti"
M.CACHE_DIR = "/cache/ergopti"
M.WORKFLOWS_PATH = M.CONFIG_DIR .. "/workflows.json"
--- A PNG header, as a workflow embeds it (only its bytes matter here).
M.PNG = "iVBORw0KGgoAAAA="

local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }
local LISTS = { "runs", "timers", "caches", "sent", "typed", "executed", "menu", "copied", "moves", "clicked",
	"notices", "regions", "matches", "reads", "searches", "decodes", "tags" }
-- Reloaded per world, so they capture the world's logger and services.
local RELOADED = { "shortcuts.engine.workflows", "shortcuts.engine.workflows.owner",
	"shortcuts.engine.workflows.runner", "shortcuts.engine.workflows.effects",
	"shortcuts.engine.workflows.screen", "shortcuts.engine.workflows.step_value" }
local FRAME = { x = 100, y = 50, width = 40, height = 40 }
local BUTTONS = { ["1"] = "left", ["2"] = "middle", ["3"] = "right" }

local function record(world, list, entry) world[list][#world[list] + 1] = entry end

--- The screen vision service both drivers call.
local function vision_of(world)
	local function read(entry, done)
		record(world, "reads", entry)
		done(world.words, world.ocr_reason)
	end
	return {
		capture_window = function(window, done) world.captured = window; done(world.image, world.capture_reason) end,
		capture_screen = function(done) world.screens = world.screens + 1; done(world.image, world.capture_reason) end,
		capture_region = function(rect, done) record(world, "regions", rect); done(world.image, world.capture_reason) end,
		match = function(image, templates, options, done)
			record(world, "matches", { image = image, templates = templates, options = options })
			done(world.hits, {})
		end,
		recognize_text = function(image, options, done) read({ image = image, options = options }, done) end,
		recognize_file = function(path, options, done) read({ path = path, options = options }, done) end,
		find_text = function(words, targets)
			record(world, "searches", { words = words, targets = targets })
			return world.text_hits
		end,
	}
end

local function timer_service(world)
	return {
		after = function(seconds, fn)
			local timer = { seconds = seconds, fn = fn, live = true }
			record(world, "timers", timer)
			return timer
		end,
		cancel = function(timer) timer.live = false end,
	}
end

--- The answer a program gets: the world's for it, false to leave it running.
local function answer_of(world, program) return world.answers[program] end

local function linux_services(world, vision)
	return {
		["core.process.adapters.shell_runner"] = { run_async = function(program, args, options, callback)
			record(world, "runs", { program = program, args = args, options = options })
			if world.start_refused then return nil, "no such program" end
			local answer = answer_of(world, program)
			if answer ~= false then callback(answer or { ok = true, stdout = "hello\r\n\n" }) end
			return world.handle
		end },
		["core.fs.adapters.file_system"] = {
			read_with_status = function(path)
				if world.files[path] == nil then return nil, "absent" end
				return world.files[path], "ok"
			end,
			write = function(path, bytes)
				if world.write_refused then return false end
				world.files[path] = bytes
				return true
			end,
		},
		["settings.engine.paths"] = {
			config = function(name) return M.CONFIG_DIR .. "/" .. name end,
			cache = function(name) record(world, "caches", name); return M.CACHE_DIR .. "/" .. name end,
		},
		["shortcuts.engine.manager"] = {
			send_vocabulary = function() return world.vocabulary end,
			action_handlers = function()
				return { send_shortcut = function(_, combo) record(world, "sent", combo); return world.sends end }
			end,
			insert_text = function(text) record(world, "typed", text); return world.types end,
		},
		["gestures.engine.manager"] = {
			is_runnable = function(action) return action ~= "unavailable" end,
			get_action_parameter_spec = function(action) return action == "valued" and "text" or nil end,
			validate_action_parameter = function(_, value) return value ~= "bad" end,
			execute_action = function(action, binding)
				record(world, "executed", { action = action, binding = binding })
				return world.executes
			end,
			region_screenshot_command = function(path) return "draw " .. path end,
		},
		["menu.ui.command"] = { run = function(reference) record(world, "menu", reference); return world.menu_ran end },
		["clipboard.adapters.clipboard"] = {
			read_checked = function() return world.readable, world.clipboard end,
			write = function(text) record(world, "copied", text); return world.copies end,
		},
		["platform.focus.application_notifier"] = { send = function(text, options)
			record(world, "notices", { text = text, level = options.level, private = options.private })
			return world.notifies
		end },
		["platform.focus.window_info"] = { getFocused = function() return { appId = world.app_id } end },
		["platform.system.vision.session"] = { service = function() return vision end },
		["platform.focus.x11_focus"] = { query = function() return world.window end },
		["platform.system.vision.png_codec"] = {
			decode_gray = function(bytes, pixels_max)
				record(world, "decodes", { bytes = bytes, pixels_max = pixels_max })
				if world.decode_reason then return nil, world.decode_reason end
				return { width = 3, height = 5 }
			end,
			encode_gray = function(image)
				world.encoded = image
				if world.encode_reason then return nil, world.encode_reason end
				return "PNGBYTES"
			end,
		},
		["core.i18n.engine.locale"] = { current_locale = function() return "xx" end },
		["core.logger.engine.monotonic"] = { now_ms = function() world.clock = world.clock + 1; return world.clock end },
	}
end

local function macos_files(world)
	return {
		read_with_status = function(path)
			if world.files[path] ~= nil then return world.files[path], "ok" end
			if path:find("_shared", 1, true) and not world.shared_unreadable then
				local file = assert(io.open(path, "rb"))
				local text = world.shared_text or file:read("*a")
				file:close()
				return text, "ok"
			end
			return nil, "absent"
		end,
		write = function(path, bytes)
			if world.write_refused then return false, "disk full" end
			world.files[path] = bytes
			return true
		end,
	}
end

local function macos_actions(world)
	return {
		send_vocabulary = function() return world.vocabulary end,
		send_input_value = function(action, combo)
			if action ~= "send_shortcut" then return false end
			record(world, "sent", combo)
			return world.sends
		end,
		type_text = function(text) record(world, "typed", text); return world.types end,
		get_action_parameter_spec = function(action) return action == "valued" and "text" or nil end,
		validate_action_parameter = function(_, value) return value ~= "bad" end,
		execute_single = function(action, binding)
			record(world, "executed", { action = action, binding = binding })
			return world.executes
		end,
		run_menu_command = function(reference) record(world, "menu", reference); return world.menu_ran end,
	}
end

local function macos_services(world, vision)
	return {
		["core.process.adapters.shell_runner"] = { run = function(program, args, on_done)
			record(world, "runs", { program = program, args = args })
			if world.start_refused then
				on_done(false)
				return false
			end
			local answer = answer_of(world, program)
			if answer ~= false then on_done(not answer or answer.ok, (answer or { stdout = "hello" }).stdout) end
			return true, world.handle
		end },
		["core.fs.adapters.file_system"] = macos_files(world),
		["settings.engine.paths"] = { get_config_dir = function() return M.CONFIG_DIR end },
		["gestures.engine.actions"] = macos_actions(world),
		["clipboard.adapters.clipboard"] = {
			read = function() if world.readable then return world.clipboard end end,
			write = function(text) record(world, "copied", text); return world.copies end,
		},
		["shortcuts.adapters.mouse_control"] = {
			setPos = function(x, y) record(world, "moves", { x, y }); return world.moves_ok end,
			getMonitorBounds = function(index)
				world.monitor = index
				return { left = 100, top = 200, right = 1540, bottom = 1100 }
			end,
		},
		["platform.input.synthetic_click"] = { click = function(x, y, button, count)
			record(world, "clicked", { x, y, button, count })
			return world.clicks_ok
		end },
		["core.ui.engine.notifications"] = { notify = function(text, _, level)
			record(world, "notices", { text = text, level = level })
			return world.notifies
		end },
		["platform.focus.window_info"] = { frontmost_application = function()
			return world.app_id and { bundle_id = world.app_id } or nil
		end },
		["platform.system.vision.session"] = {
			service = function() world.services = world.services + 1; return vision end,
			cache_dir = function() return M.CACHE_DIR end,
		},
		["platform.system.auto_click_ports"] = { ports = function() return {
			foreground = function() return world.window and { window = world.window } or nil end,
			languages = function() return { "xx-XX" } end,
			now_ms = function() world.clock = world.clock + 1; return world.clock end,
		} end },
	}
end

--- The world's settings before a test changes one, and its empty records.
local function new_world(shared_path)
	local world = {
		files = {}, lines = {}, answers = {}, handle = { cancel = function() end, terminate = function() end },
		sends = true, types = true, copies = true, notifies = true, menu_ran = true, executes = true,
		moves_ok = true, clicks_ok = true, readable = true, clipboard = "clip", app_id = "org.mozilla.Firefox",
		window = 77, hits = {}, words = {}, text_hits = {}, screens = 0, services = 0, clock = 0,
		image = { source = M.CACHE_DIR .. "/capture_1.png", width = 40, height = 40, scale = 1, frame = FRAME },
	}
	for _, list in ipairs(LISTS) do world[list] = {} end
	local file = assert(io.open(shared_path("shortcuts/data/actions/send_keys.json"), "rb"))
	world.vocabulary = assert(Json.decode(file:read("*a"))); file:close()
	return world
end

--- Stands the world's services in for the real ones.
--- @return function restore
local function install(stubs)
	local saved = {}
	for name, stub in pairs(stubs) do saved[name], package.loaded[name] = package.loaded[name], stub end
	for _, name in ipairs(RELOADED) do saved[name], package.loaded[name] = package.loaded[name], nil end
	return function()
		for name in pairs(stubs) do package.loaded[name] = saved[name] end
		for _, name in ipairs(RELOADED) do package.loaded[name] = saved[name] end
	end
end

--- The environment and the atomic rename the Linux module takes from Lua itself.
--- @return function restore
local function install_linux_os(world)
	local getenv, rename = os.getenv, os.rename
	os.getenv = function(name)
		if name == "XDG_SESSION_TYPE" then return world.session or "x11" end
		return getenv(name)
	end
	os.rename = function(from, to)
		if world.rename_refused then return nil, "rename refused" end
		world.files[to], world.files[from] = world.files[from], nil
		return true
	end
	return function() os.getenv, os.rename = getenv, rename end
end

--- Builds the runner of test bodies of one driver.
--- @param driver string "linux" or "macos".
--- @param shared_path function Driver resolver for a path under _shared/.
--- @return function with(body): runs body(Workflows, world) over a fresh module.
function M.driver(driver, shared_path)
	return function(body)
		local world = new_world(shared_path)
		local logger = {}
		for _, level in ipairs(LEVELS) do
			logger[level] = function(tag, format, ...)
				record(world, "tags", tag)
				record(world, "lines", level .. ": " .. format:format(...))
			end
		end
		local services = driver == "linux" and linux_services or macos_services
		local stubs = services(world, vision_of(world))
		stubs["core.events.timer_scheduler"] = timer_service(world)
		stubs["core.i18n.engine.i18n"] = { get = function(key) return key .. "|{1}|{2}|{3}|{4}" end }
		stubs["core.logger.engine.shim"] = logger
		if driver == "macos" then stubs["core.logger.engine.logger"] = logger end
		local restore = install(stubs)
		local restore_os = driver == "linux" and install_linux_os(world) or function() end
		local ok, message = pcall(function()
			local Workflows = require("shortcuts.engine.workflows")
			body(Workflows, world)
			Workflows.stop()
		end)
		restore_os()
		restore()
		if not ok then error(message, 0) end
	end
end

--- Stores the workflow the module reads, under the id wf_1.
--- @param world table
--- @param steps table
--- @param extra table|nil Other fields of the workflow (images).
function M.store(world, steps, extra)
	local workflow = { id = "wf_1", name = "Mine", origin = "local", steps = Json.array(steps) }
	for key, value in pairs(extra or {}) do workflow[key] = value end
	world.files[M.WORKFLOWS_PATH] = Json.encode({ schema_version = 1, workflows = Json.array({ workflow }) })
end

--- Stores the workflow and runs it.
function M.run(helpers, world, Workflows, steps, extra)
	M.store(world, steps, extra)
	helpers.assert_eq(Workflows.run({ id = "wf_1" }), true)
end

--- The step failure the last notice told, or nil: { path, kind, reason }.
--- @param world table
--- @return table|nil
function M.failure(world)
	local notice = world.notices[#world.notices]
	local path, kind, reason = tostring(notice and notice.text):match(
		"^workflows%.notice%.failed|Mine|([^|]+)|workflows%.step%.([%w_]+)|.-|workflows%.reason%.([%w_]+)")
	if not path then return nil end
	return { path = path, kind = kind, reason = reason }
end

--- Renames the stored workflow through the module's store and reads it back.
--- @return table store, table doc The saved document, for a second save.
function M.save_renamed(helpers, world, Workflows)
	M.store(world, {})
	local doc = Json.decode_lossless(world.files[M.WORKFLOWS_PATH])
	doc.workflows[1].name = "Renamed"
	local store = Workflows.owner().store
	helpers.assert_eq(store.save(doc), true)
	helpers.assert_eq(Workflows.choices()[1].label, "Renamed")
	return store, doc
end

--- Asserts that the capture step failed with one reason and typed nothing.
function M.assert_capture_failure(helpers, world, reason, row)
	helpers.assert_eq(M.failure(world), { path = "1", kind = "capture", reason = reason }, row)
	helpers.assert_eq(#world.typed, 0, row)
end

--- Whether the log holds one line.
function M.logged(world, wanted)
	for _, line in ipairs(world.lines) do if line == wanted then return true end end
	return false
end

--- The programs started, each as one command line.
function M.commands(world)
	local out = {}
	for index, run in ipairs(world.runs) do out[index] = run.program .. " " .. table.concat(run.args, " ") end
	return out
end

--- The clicks made, as { x, y, button, count }, whichever way the driver clicks.
function M.clicks(world)
	local out = {}
	for _, click in ipairs(world.clicked) do out[#out + 1] = click end
	for _, run in ipairs(world.runs) do
		local args = run.args
		if run.program == "xdotool" and args[4] == "click" then
			out[#out + 1] = { tonumber(args[2]), tonumber(args[3]), BUTTONS[args[7]], tonumber(args[6]) }
		end
	end
	return out
end

return M
