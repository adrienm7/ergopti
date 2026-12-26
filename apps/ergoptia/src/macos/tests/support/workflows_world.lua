--- tests/support/workflows_world.lua

--- ==============================================================================
--- MODULE: macOS Workflow Test World
--- DESCRIPTION:
--- Stands in for every driver service the macOS workflow module loads by name,
--- so a test runs a stored workflow through the module's own default wiring
--- and reads what each service received.
---
--- FEATURES & RATIONALE:
--- 1. The module is initialized without overrides: what it does with the real
---    service names is what a test observes.
--- 2. The shared data files are read from the real tree; every other file lives
---    in the world.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local M = {}

M.CONFIG_DIR = "/cfg/ergopti"
M.CACHE_DIR = "/cache/vision"
M.WORKFLOWS_PATH = M.CONFIG_DIR .. "/workflows.json"

-- Reloaded per world, so they capture the world's logger and services.
local RELOADED = { "shortcuts.engine.workflows", "shortcuts.engine.workflows.owner",
	"shortcuts.engine.workflows.runner", "shortcuts.engine.workflows.effects",
	"shortcuts.engine.workflows.screen", "shortcuts.engine.workflows.step_value" }

local FRAME = { x = 10, y = 20, width = 100, height = 50 }

--- The stubs of the services, by the module name the driver asks for.
--- @param world table
--- @return table name -> stub
local function services(world)
	local function record(list, entry) world[list][#world[list] + 1] = entry end
	local vision = {
		capture_window = function(window, done) world.captured = window; done(world.image, world.capture_reason) end,
		capture_region = function(rect, done) record("regions", rect); done(world.image, world.capture_reason) end,
		match = function(image, templates, options, done)
			record("matches", { image = image, templates = templates, options = options })
			done(world.hits, {})
		end,
		recognize_text = function(image, options, done)
			record("reads", { image = image, options = options })
			done(world.words, world.ocr_reason)
		end,
		recognize_file = function(path, options, done)
			record("reads", { path = path, options = options })
			done(world.words, world.ocr_reason)
		end,
		find_text = function(words, targets)
			record("searches", { words = words, targets = targets })
			return world.text_hits
		end,
	}
	local actions = {
		send_vocabulary = function() return world.vocabulary end,
		send_input_value = function(action, combo) record("sent", { action, combo }); return world.sends end,
		type_text = function(text) record("typed", text); return world.types end,
		get_action_parameter_spec = function(action) return action == "valued" and "text" or nil end,
		validate_action_parameter = function(_, value) return value ~= "bad" end,
		execute_single = function(action, binding)
			record("executed", { action = action, binding = binding })
			return world.executes
		end,
		run_menu_command = function(reference) record("menu", reference); return world.menu_ran end,
	}
	return {
		["core.process.adapters.shell_runner"] = { run = function(program, args, on_done)
			record("runs", { program = program, args = args })
			if world.start_refused then
				on_done(false)
				return false
			end
			local answer = world.answers[program]
			if answer ~= false then on_done(not answer or answer.ok, (answer or { out = "hello" }).out) end
			return true, world.handle
		end },
		["core.events.timer_scheduler"] = {
			after = function(seconds, fn)
				local timer = { seconds = seconds, fn = fn, live = true }
				record("timers", timer)
				return timer
			end,
			cancel = function(timer) timer.live = false end,
		},
		["core.fs.adapters.file_system"] = {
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
		},
		["settings.engine.paths"] = { get_config_dir = function() return M.CONFIG_DIR end },
		["gestures.engine.actions"] = actions,
		["clipboard.adapters.clipboard"] = {
			read = function() return world.clipboard end,
			write = function(text) record("copied", text); return world.copies end,
		},
		["shortcuts.adapters.mouse_control"] = {
			setPos = function(x, y) record("moves", { x, y }); return world.moves_ok end,
			getMonitorBounds = function(index)
				world.monitor = index
				return { left = 100, top = 200, right = 1540, bottom = 1100 }
			end,
		},
		["platform.input.synthetic_click"] = { click = function(x, y, button, count)
			record("clicks", { x, y, button, count })
			return world.clicks_ok
		end },
		["core.ui.engine.notifications"] = { notify = function(text, subtitle, level)
			record("notices", { text = text, subtitle = subtitle, level = level })
			return world.notifies
		end },
		["platform.focus.window_info"] = { frontmost_application = function() return world.front end },
		["core.i18n.engine.i18n"] = { get = function(key) return key .. "|{1}|{2}|{3}|{4}" end },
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

local function new_world()
	local world = {
		files = {}, lines = {}, answers = {}, handle = { terminate = function() end },
		sends = true, types = true, copies = true, notifies = true, menu_ran = true, clicks_ok = true,
		clipboard = "clip", front = { bundle_id = "com.apple.Safari" }, window = 77,
		image = { source = M.CACHE_DIR .. "/capture_1.png", scale = 2, frame = FRAME },
		hits = {}, words = {}, text_hits = {}, services = 0, clock = 0,
	}
	for _, list in ipairs({ "runs", "timers", "sent", "typed", "executed", "menu", "copied", "moves", "clicks",
		"notices", "regions", "matches", "reads", "searches" }) do
		world[list] = {}
	end
	local file = assert(io.open(helpers.shared("shortcuts/data/actions/send_keys.json"), "rb"))
	world.vocabulary = assert(Json.decode(file:read("*a"))); file:close()
	return world
end

--- Stores the workflows the module reads.
--- @param world table
--- @param steps table
--- @param extra table|nil Other fields of the workflow (images).
function M.store(world, steps, extra)
	local workflow = { id = "wf_1", name = "Mine", origin = "local", steps = Json.array(steps) }
	for key, value in pairs(extra or {}) do workflow[key] = value end
	world.files[M.WORKFLOWS_PATH] = Json.encode({ schema_version = 1, workflows = Json.array({ workflow }) })
end

--- Runs a test body with a fresh module wired to the world's services.
--- @param body function fn(Workflows, world)
function M.with(body)
	local world = new_world()
	local logger = {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(_, format, ...)
			world.lines[#world.lines + 1] = level .. ": " .. format:format(...)
		end
	end
	local stubs = services(world)
	stubs["core.logger.engine.logger"] = logger
	stubs["core.logger.engine.shim"] = logger
	local saved = {}
	for name, stub in pairs(stubs) do saved[name], package.loaded[name] = package.loaded[name], stub end
	for _, name in ipairs(RELOADED) do saved[name], package.loaded[name] = package.loaded[name], nil end
	local ok, message = pcall(function()
		local Workflows = require("shortcuts.engine.workflows")
		body(Workflows, world)
		Workflows.stop()
	end)
	for name in pairs(stubs) do package.loaded[name] = saved[name] end
	for _, name in ipairs(RELOADED) do package.loaded[name] = saved[name] end
	if not ok then error(message, 0) end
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

return M
