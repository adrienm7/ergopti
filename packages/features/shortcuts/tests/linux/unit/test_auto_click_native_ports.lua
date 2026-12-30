--- tests/unit/shortcuts/test_auto_click_native_ports.lua

--- ==============================================================================
--- MODULE: Anti-Sleep Auto-Clicker Native Ports (Linux)
--- DESCRIPTION:
--- Runs shortcuts/engine/actions/auto_click.lua with its own session ports and
--- only the desktop services doubled: the focus query, the secure field
--- detector, logind, the screen vision service and xdotool. What the user sees:
--- where the click goes, when the screen is left alone, and why a run is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")
local SystemCommands = require("core.process.engine.system_commands")

local MODULE = "shortcuts.engine.actions.auto_click"
local REPLACED = {
	"core.logger.engine.shim", "core.events.timer_scheduler", "platform.focus.x11_focus",
	"platform.focus.secure_field_detector", "platform.system.vision.screen_vision",
	"platform.system.vision.session", "platform.system.vision.png_codec",
	"platform.system.vision.tesseract_ocr", "settings.engine.paths",
}

--- A logger that keeps what each level was told.
local function recording_logger(lines, tag)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error", "debug" }) do
		logger[level] = function(module, message, ...)
			tag.name = module
			lines[#lines + 1] = level .. " " .. string.format(message, ...)
		end
	end
	return logger
end

--- The desktop doubles one case drives.
local function desktop()
	local state = {
		lines = {}, tag = {}, timers = {}, cancelled = {}, spawns = {}, problems = {}, scans = {},
		window = 7, app_id = "Code", secure = false, lock_answer = { ok = true, stdout = "no\n" },
		env = { XDG_SESSION_TYPE = "x11" }, answer_lock = true, spawn_refused = false,
	}
	state.modules = {
		["core.logger.engine.shim"] = recording_logger(state.lines, state.tag),
		["core.events.timer_scheduler"] = {
			every = function(seconds, fn)
				state.timers[#state.timers + 1] = { seconds = seconds, fn = fn }
				return #state.timers
			end,
			cancel = function(handle) state.cancelled[#state.cancelled + 1] = handle end,
		},
		["platform.focus.x11_focus"] = {
			query = function() return state.window end,
			window_class = function(window) return window == 7 and state.app_id or nil end,
		},
		["platform.focus.secure_field_detector"] = { isSecureField = function()
			if state.secure == "raises" then error("atspi") end
			return state.secure
		end },
		["platform.system.vision.screen_vision"] = { scan_window = function(window, request, callback)
			state.scans[#state.scans + 1] = { window = window, request = request, answer = callback }
		end },
		["platform.system.vision.session"] = { service = function()
			return { report_problem = function(part) state.problems[#state.problems + 1] = part end }
		end },
		["platform.system.vision.png_codec"] = { decode_gray = function(bytes) return { bytes = bytes } end },
		["platform.system.vision.tesseract_ocr"] = { available = function() return true end },
		["settings.engine.paths"] = { get_config_dir = function() return "/nonexistent/ergopti" end },
	}
	return state
end

--- Loads a private copy of the module over the doubles and runs `body`.
local function with_module(body)
	local state = desktop()
	local saved = {}
	for _, name in ipairs(REPLACED) do
		saved[name] = package.loaded[name]
		package.loaded[name] = state.modules[name]
	end
	local ShellRunner = require("core.process.adapters.shell_runner")
	ShellRunner._set_async_runner(function(program, args, options, callback)
		local spawn = { program = program, args = args, options = options, callback = callback }
		state.spawns[#state.spawns + 1] = spawn
		if state.spawn_refused then return nil, "refused" end
		if program == "/bin/sh" and state.answer_lock then callback(state.lock_answer) end
		return {}
	end)
	SystemCommands._set_available(function(name, question)
		if question == "has" then return state.missing ~= name end
	end)
	local real_getenv = os.getenv
	os.getenv = function(name)
		if name == "XDG_SESSION_TYPE" or name == "WAYLAND_DISPLAY" then return state.env[name] end
		return real_getenv(name)
	end
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE), state) end)
	os.getenv = real_getenv
	SystemCommands._set_available(nil)
	ShellRunner._reset_async_runner()
	for _, name in ipairs(REPLACED) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

local PLAN = {
	auto_click = true, allowed_apps = { "code" }, templates = {},
	text_targets = { { id = "allow", variants = { "Allow" }, max_distance = 1 } },
}

--- A scan answer holding one text hit.
local function found()
	return { image = { width = 100, height = 50, scale = 1, frame = { x = 10, y = 20 } },
		hits = {}, text_hits = { { id = "allow", x = 40, y = 10, width = 20, height = 10 } } }
end

local function tick(state) state.timers[#state.timers].fn() end

local function logged(state, needle)
	local count = 0
	for _, line in ipairs(state.lines) do
		if line:find(needle, 1, true) then count = count + 1 end
	end
	return count
end

helpers.describe("auto-clicker native ports (Linux)", function()
	helpers.it("clicks the found target once with xdotool and puts the pointer back", function()
		with_module(function(AutoClick, state)
			helpers.assert_eq(AutoClick.clicks(), 0, "nothing clicked before the start")
			helpers.assert_eq(AutoClick.running(), false)
			local changes = 0
			AutoClick.on_change(function() changes = changes + 1 end)
			helpers.assert_eq(AutoClick.start(PLAN), true)
			helpers.assert_eq(AutoClick.running(), true)
			helpers.assert_eq(state.problems, { "capture", "ocr" })
			helpers.assert_eq(state.timers[1].seconds, Timings.sec("keep_awake", "auto_click_tick_ms"))
			helpers.assert_eq(logged(state, "info Auto-click started: 0 image(s), 1 text target(s)."), 1)
			tick(state)
			helpers.assert_eq(#state.scans, 1)
			helpers.assert_eq(state.scans[1].window, 7)
			helpers.assert_eq(state.scans[1].request.templates, {})
			helpers.assert_eq(state.scans[1].request.ocr.layout, "sparse")
			helpers.assert_eq(state.scans[1].request.ocr.locale,
				require("core.i18n.engine.locale").current_locale())
			state.scans[1].answer(found())
			local click = state.spawns[#state.spawns]
			helpers.assert_eq(click.program, SystemCommands.path("xdotool"))
			helpers.assert_eq(click.args, { "mousemove", "60", "35", "click", "1", "mousemove", "restore" })
			helpers.assert_eq(click.options.timeout_ms, Timings.ms("keep_awake", "auto_click_tick_ms"))
			helpers.assert_eq(AutoClick.clicks(), 1)
			helpers.assert_eq(changes, 1, "the menu redraws its counter")
			click.callback({ ok = true })
			helpers.assert_eq(logged(state, "xdotool click failed"), 0)
			click.callback({ ok = false, error = "exit code 1" })
			helpers.assert_eq(logged(state, "warn xdotool click failed: exit code 1."), 1)
		end)
	end)

	helpers.it("tells the log once that a run was stopped", function()
		with_module(function(AutoClick, state)
			AutoClick.start(PLAN)
			helpers.assert_eq(logged(state, "Auto-click stopped."), 0)
			AutoClick.stop()
			AutoClick.stop()
			helpers.assert_eq(logged(state, "info Auto-click stopped."), 1)
		end)
	end)

	helpers.it("asks logind whether the session is locked, one question at a time", function()
		with_module(function(AutoClick, state)
			state.answer_lock = false
			AutoClick.start(PLAN)
			tick(state)
			helpers.assert_eq(#state.scans, 0, "an unanswered lock state counts as locked")
			tick(state)
			helpers.assert_eq(#state.spawns, 1, "the first question is still pending")
			local probe = state.spawns[1]
			helpers.assert_eq(probe.program, "/bin/sh")
			local loginctl = SystemCommands.path("loginctl")
			helpers.assert_eq(probe.args, { "-c", loginctl .. " show-session \"$(" .. loginctl .. " show-user "
				.. "\"$USER\" -p Display --value)\" -p LockedHint --value" })
			helpers.assert_eq(probe.options.timeout_ms, Timings.ms("keep_awake", "auto_click_tick_ms"))
			probe.callback({ ok = true, stdout = " no \n" })
			state.answer_lock = true
			tick(state)
			helpers.assert_eq(#state.spawns, 2, "the answered question is asked again")
			helpers.assert_eq(#state.scans, 1, "an unlocked session is looked at")
		end)
	end)

end)

helpers.describe("auto-clicker lock and secure fields (Linux)", function()
	helpers.it("leaves a locked or unreadable session alone", function()
		for _, answer in ipairs({ { ok = true, stdout = "yes\n" }, { ok = false, stdout = "no" },
			{ ok = true }, { ok = false } }) do
			with_module(function(AutoClick, state)
				state.lock_answer = answer
				AutoClick.start(PLAN)
				tick(state)
				helpers.assert_eq(#state.scans, 0, tostring(answer.ok) .. " " .. tostring(answer.stdout))
			end)
		end
	end)

	helpers.it("a logind question that cannot start locks, and is asked again", function()
		with_module(function(AutoClick, state)
			AutoClick.start(PLAN)
			tick(state)
			state.scans[1].answer(found())
			helpers.assert_eq(AutoClick.clicks(), 1)
			state.spawn_refused = true
			tick(state)
			helpers.assert_eq(#state.scans, 1, "the lock state is unknown: no scan")
			local asked = #state.spawns
			tick(state)
			helpers.assert_eq(#state.spawns, asked + 1)
		end)
	end)

	helpers.it("never looks at a password field, nor when the detector fails", function()
		for _, secure in ipairs({ true, "raises" }) do
			with_module(function(AutoClick, state)
				state.secure = secure
				AutoClick.start(PLAN)
				tick(state)
				helpers.assert_eq(#state.scans, 0, tostring(secure))
				state.secure = false
				tick(state)
				helpers.assert_eq(#state.scans, 1, "an ordinary field is looked at")
			end)
		end
	end)

end)

helpers.describe("auto-clicker native runs and refusals (Linux)", function()
	helpers.it("does nothing without a focused window", function()
		with_module(function(AutoClick, state)
			state.window = nil
			AutoClick.start(PLAN)
			tick(state)
			helpers.assert_eq(#state.scans, 0)
			helpers.assert_eq(logged(state, "debug Auto-click waits: reason=no_foreground_window."), 1)
			helpers.assert_eq(state.tag.name, "shortcuts.engine.actions.auto_click", "the log names its module")
		end)
	end)

	helpers.it("a click xdotool cannot be started for is not counted", function()
		with_module(function(AutoClick, state)
			AutoClick.start(PLAN)
			tick(state)
			state.spawn_refused = true
			state.scans[1].answer(found())
			helpers.assert_eq(AutoClick.clicks(), 0)
		end)
	end)

	helpers.it("a stopped run cancels its timer and ignores the late scan", function()
		with_module(function(AutoClick, state)
			helpers.assert_eq(AutoClick.start(PLAN), true)
			helpers.assert_eq(AutoClick.start(PLAN), true, "a second start keeps the run")
			helpers.assert_eq(#state.timers, 1)
			tick(state)
			helpers.assert_eq(AutoClick.stop(), true)
			helpers.assert_eq(state.cancelled, { 1 })
			helpers.assert_eq(AutoClick.running(), false)
		end)
	end)

end)

helpers.describe("auto-clicker refusals (Linux)", function()
	helpers.it("refuses a plan without the auto-click switch, checking nothing", function()
		with_module(function(AutoClick, state)
			local started, reason = AutoClick.start({ auto_click = false, templates = {}, text_targets = {} })
			helpers.assert_eq(started, false)
			helpers.assert_eq(reason, "auto_click_off")
			helpers.assert_eq(state.problems, {})
			helpers.assert_eq(#state.timers, 0)
		end)
	end)

	helpers.it("names no OCR problem for a plan of images only", function()
		with_module(function(AutoClick, state)
			AutoClick.start({ auto_click = true, allowed_apps = { "code" }, templates = {}, text_targets = {} })
			helpers.assert_eq(state.problems, { "capture" })
		end)
	end)

	helpers.it("is refused under Wayland and without xdotool, with the reason", function()
		local cases = {
			{ env = { XDG_SESSION_TYPE = "wayland" }, reason = "auto_click_wayland" },
			{ env = { XDG_SESSION_TYPE = "tty", WAYLAND_DISPLAY = "wayland-0" }, reason = "auto_click_wayland" },
			{ env = { XDG_SESSION_TYPE = "x11", WAYLAND_DISPLAY = "" }, missing = "xdotool",
				reason = "auto_click_tool_missing" },
			{ env = {} },
		}
		for _, case in ipairs(cases) do
			with_module(function(AutoClick, state)
				state.env, state.missing = case.env, case.missing
				helpers.assert_eq(AutoClick.unavailable_reason(), case.reason)
				helpers.assert_eq(AutoClick.auto_click_available(), case.reason == nil)
				local started, reason = AutoClick.start(PLAN)
				helpers.assert_eq(started, case.reason == nil)
				helpers.assert_eq(reason, case.reason)
				if case.reason then
					helpers.assert_eq(logged(state, "warn Auto-click refused: reason=" .. case.reason .. "."), 1)
				end
			end)
		end
	end)

	helpers.it("a reset stops the run, forgets the clicks and the unlocked state", function()
		with_module(function(AutoClick, state)
			AutoClick.start(PLAN)
			tick(state)
			state.scans[1].answer(found())
			helpers.assert_eq(AutoClick.clicks(), 1)
			AutoClick._reset()
			helpers.assert_eq(AutoClick.running(), false)
			helpers.assert_eq(state.cancelled, { 1 })
			helpers.assert_eq(AutoClick.clicks(), 0)
			state.answer_lock = false
			AutoClick.start(PLAN)
			tick(state)
			helpers.assert_eq(#state.scans, 1, "locked again until logind answers")
		end)
	end)
end)

helpers.describe("auto-clicker scan and bound ports (Linux)", function()
	helpers.it("hands the scan the plan's readable library images", function()
		with_module(function(AutoClick, state)
			local path = os.tmpname()
			local file = assert(io.open(path, "wb"))
			file:write("PNG")
			file:close()
			AutoClick.start({ auto_click = true, allowed_apps = { "code" }, text_targets = {},
				templates = { { id = "a", path = path, threshold = 0.9 } } })
			tick(state)
			os.remove(path)
			local templates = state.scans[1].request.templates
			helpers.assert_eq(#templates, 1)
			helpers.assert_eq(templates[1].image, { bytes = "PNG" })
		end)
	end)

	helpers.it("runs bound ports without asking the session for its tools", function()
		with_module(function(AutoClick, state)
			state.missing = "xdotool"
			local counted = {}
			AutoClick._set_ports({
				foreground = function() return { window = 7, app_id = "code" } end,
				state = function() return { locked = false, paused = false, secure_field = false } end,
				scan = function(_, _, callback) callback(found()) end,
				click = function() return true end,
				now_ms = function() return 1000 end,
				log = function() end,
				on_click = function(count, target) counted[#counted + 1] = count .. " " .. target end,
			})
			helpers.assert_eq(AutoClick.start(PLAN), true)
			helpers.assert_eq(state.problems, {})
			tick(state)
			helpers.assert_eq(counted, { "1 allow" })
			helpers.assert_eq(AutoClick.clicks(), 1)
		end)
	end)

	helpers.it("a reset also forgets what a held library had cached", function()
		with_module(function(AutoClick)
			local held, changes = AutoClick.library(), 0
			AutoClick.on_change(function() changes = changes + 1 end)
			AutoClick._reset()
			held.changed()
			helpers.assert_eq(changes, 0)
		end)
	end)
end)
