--- tests/support/workflows_world.lua

--- ==============================================================================
--- MODULE: Linux Workflow Test World
--- DESCRIPTION:
--- Stands in for every daemon service the Linux workflow module loads by name,
--- so a test runs a stored workflow through the module's own default wiring
--- and reads what each service received.
---
--- FEATURES & RATIONALE:
--- 1. The module is initialized without overrides: what it does with the real
---    service names is what a test observes.
--- 2. Every stub records its call and answers from the world's settings, so a
---    test changes one answer and reads the outcome.
--- ==============================================================================

local Json = require("core.text.engine.json")

local M = {}

M.CONFIG_DIR = "/cfg/ergopti"
M.CACHE_DIR = "/cache/ergopti"
M.WORKFLOWS_PATH = M.CONFIG_DIR .. "/workflows.json"

-- Reloaded per world, so they capture the world's logger and services.
local RELOADED = { "shortcuts.engine.workflows", "shortcuts.engine.workflows.owner",
	"shortcuts.engine.workflows.runner", "shortcuts.engine.workflows.effects",
	"shortcuts.engine.workflows.screen", "shortcuts.engine.workflows.step_value" }

local IMAGE = { width = 40, height = 40, pixels = {}, scale = 1, frame = { x = 100, y = 50, width = 40, height = 40 } }

--- The stubs of the services, by the module name the driver asks for.
--- @param world table
--- @return table name -> stub
local function services(world)
	local function record(list, entry) world[list][#world[list] + 1] = entry end
	local vision = {
		capture_window = function(window, done) world.captured = window; done(world.image, world.capture_reason) end,
		capture_screen = function(done) world.screens = world.screens + 1; done(world.image, world.capture_reason) end,
		match = function(image, templates, options, done)
			record("matches", { image = image, templates = templates, options = options })
			done(world.hits, world.refusals)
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
	return {
		["core.process.adapters.shell_runner"] = { run_async = function(program, args, options, callback)
			record("runs", { program = program, args = args, options = options, callback = callback })
			if world.spawn_refusal then return nil, world.spawn_refusal end
			local answer = world.answers[program]
			if answer ~= false then callback(answer or { ok = true, stdout = "hello\r\n\n" }) end
			return world.handle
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
			cache = function(name) record("caches", name); return M.CACHE_DIR .. "/" .. name end,
		},
		["shortcuts.engine.manager"] = {
			send_vocabulary = function() return world.vocabulary end,
			action_handlers = function()
				return { send_shortcut = function(binding, combo)
					record("sent", { binding = binding, combo = combo })
					return world.sends
				end }
			end,
			insert_text = function(text) record("typed", text); return world.types end,
		},
		["gestures.engine.manager"] = {
			is_runnable = function(action) return action ~= "unavailable" end,
			get_action_parameter_spec = function(action) return action == "valued" and "text" or nil end,
			validate_action_parameter = function(_, value) return value ~= "bad" end,
			execute_action = function(action, binding)
				record("executed", { action = action, binding = binding })
				return action ~= "failing"
			end,
			region_screenshot_command = function(path) return "draw " .. path end,
		},
		["menu.ui.command"] = { run = function(reference) record("menu", reference); return world.menu_ran end },
		["clipboard.adapters.clipboard"] = {
			read_checked = function() return world.clipboard_readable, world.clipboard end,
			write = function(text) record("copied", text); return world.copies end,
		},
		["platform.focus.application_notifier"] = { send = function(text, options)
			record("notices", { text = text, options = options })
			return world.notifies
		end },
		["platform.focus.window_info"] = { getFocused = function() return { appId = world.app_id } end },
		["core.i18n.engine.i18n"] = { get = function(key) return key .. "|{1}|{2}|{3}|{4}" end },
		["platform.system.vision.session"] = { service = function() return vision end },
		["platform.focus.x11_focus"] = { query = function() return world.window end },
		["platform.system.vision.png_codec"] = {
			decode_gray = function(bytes, pixels_max)
				record("decodes", { bytes = bytes, pixels_max = pixels_max })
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

local function new_world()
	local world = {
		files = {}, lines = {}, answers = {}, handle = { cancel = function() end },
		sends = true, types = true, copies = true, notifies = true, menu_ran = true,
		clipboard_readable = true, clipboard = "clip", app_id = "org.mozilla.Firefox",
		window = "0x2a", image = IMAGE, hits = {}, words = {}, text_hits = {}, screens = 0, clock = 0,
	}
	for _, list in ipairs({ "runs", "timers", "caches", "sent", "typed", "executed", "menu", "copied", "notices",
		"matches", "reads", "searches", "decodes" }) do
		world[list] = {}
	end
	local file = assert(io.open(require("core.fs.engine.paths").shared("shortcuts/data/actions/send_keys.json"), "rb"))
	world.vocabulary = assert(Json.decode(file:read("*a"))); file:close()
	return world
end

--- Stores the workflows the module reads.
--- @param world table
--- @param steps table
--- @param extra table|nil Other fields of the workflow (images, origin).
function M.store(world, steps, extra)
	local workflow = { id = "wf_1", name = "Mine", origin = "local", steps = Json.array(steps) }
	for key, value in pairs(extra or {}) do workflow[key] = value end
	world.files[M.WORKFLOWS_PATH] = Json.encode({ schema_version = 1, workflows = Json.array({ workflow }) })
end

--- Runs a test body with a fresh module wired to the world's services.
--- @param session string|nil XDG_SESSION_TYPE.
--- @param body function fn(Workflows, world)
function M.with(session, body)
	local world = new_world()
	local logger = {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(_, format, ...)
			world.lines[#world.lines + 1] = level .. ": " .. format:format(...)
		end
	end
	local stubs = services(world)
	stubs["core.logger.engine.shim"] = logger
	local saved = {}
	for name, stub in pairs(stubs) do saved[name], package.loaded[name] = package.loaded[name], stub end
	for _, name in ipairs(RELOADED) do saved[name], package.loaded[name] = package.loaded[name], nil end
	local getenv, rename = os.getenv, os.rename
	os.getenv = function(name)
		if name == "XDG_SESSION_TYPE" then return session or "x11" end
		return getenv(name)
	end
	os.rename = function(from, to)
		if world.rename_refused then return nil, "rename refused" end
		world.files[to], world.files[from] = world.files[from], nil
		return true
	end
	local ok, message = pcall(function()
		local Workflows = require("shortcuts.engine.workflows")
		Workflows.init()
		body(Workflows, world)
		Workflows.stop()
	end)
	os.getenv, os.rename = getenv, rename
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
