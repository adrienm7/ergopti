--- tests/unit/shortcuts/test_ocr_capture_native_ports.lua

--- ==============================================================================
--- MODULE: OCR Capture Native Ports (Linux)
--- DESCRIPTION:
--- Runs shortcuts/engine/actions/ocr_capture.lua with its own ports and only
--- the desktop services doubled: the region cascade, tesseract, the clipboard
--- and the notifier. What the user sees after Ctrl+O, and what is left in the
--- temporary folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")

local MODULE = "shortcuts.engine.actions.ocr_capture"
local REPLACED = {
	"core.logger.engine.shim", "platform.system.region_capture", "platform.system.vision.tesseract_ocr",
	"platform.system.vision.session", "clipboard.adapters.clipboard", "platform.focus.application_notifier",
	"shortcuts.engine.actions.auto_click",
}

--- The desktop one case drives.
local function desktop()
	local state = { lines = {}, notices = {}, spawns = {}, problems = {}, wayland = false, copies = true }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(module, message, ...)
			state.log_module = module
			state.lines[#state.lines + 1] = level .. " " .. string.format(message, ...)
		end
	end
	local service = { report_problem = function(part) state.problems[#state.problems + 1] = part end }
	state.modules = {
		["core.logger.engine.shim"] = logger,
		["platform.system.region_capture"] = {
			is_wayland = function() return state.wayland end,
			select = function(ports, callback) state.cascade = { ports = ports, done = callback } end,
		},
		["platform.system.vision.tesseract_ocr"] = { recognize_file = function(path, options, callback)
			state.read = { path = path, options = options, done = callback }
		end },
		["platform.system.vision.session"] = { service = function() return service end },
		["clipboard.adapters.clipboard"] = { write = function(text)
			state.clipboard = text
			return state.copies
		end },
		["platform.focus.application_notifier"] = { send = function(body, options)
			state.notices[#state.notices + 1] = { body = body, level = options.level }
		end },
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
		state.spawns[#state.spawns + 1] = { program = program, args = args, options = options, callback = callback }
		if state.refusal then return nil, state.refusal end
		return {}
	end)
	local ok, err = pcall(function() body(helpers.fresh_module(MODULE), state) end)
	ShellRunner._reset_async_runner()
	for _, name in ipairs(REPLACED) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

local function text(key) return require("core.i18n.engine.i18n").get(key) end

local function exists(path) return require("luv").fs_stat(path) ~= nil end

--- Draws the region: the cascade writes its PNG and answers.
local function draw(state)
	local path = state.cascade.ports.destination
	local file = assert(io.open(path, "wb"))
	file:write("png")
	file:close()
	state.cascade.done(path)
	return path
end

helpers.describe("OCR capture region (Linux)", function()
	helpers.it("runs the cascade's script with the file, within the selection deadline", function()
		with_module(function(Capture, state)
			for _, wayland in ipairs({ true, false }) do
				state.wayland = wayland
				helpers.assert_eq(Capture.region_ports("/tmp/x.png").wayland, wayland)
			end
			local ports = Capture.region_ports("/tmp/x.png")
			helpers.assert_eq(ports.destination, "/tmp/x.png")
			local answer
			ports.run("slurp", "/tmp/x.png", function(result) answer = result end)
			local spawn = state.spawns[1]
			helpers.assert_eq(spawn.program, "/bin/sh")
			helpers.assert_eq(spawn.args, { "-c", "slurp", "ergopti-region", "/tmp/x.png" })
			helpers.assert_eq(spawn.options.timeout_ms, Timings.ms("screen_vision", "region_select_timeout_ms"))
			helpers.assert_nil(answer, "the answer is the process's")
			spawn.callback({ ok = true })
			helpers.assert_eq(answer, { ok = true })
			ports.log("warn", "region %s", "lost")
			helpers.assert_eq(state.lines, { "warn region lost" })
		end)
	end)

	helpers.it("answers a failure when the script cannot start", function()
		with_module(function(Capture, state)
			state.refusal = "spawn failed"
			local answer
			Capture.region_ports("/tmp/x.png").run("slurp", "/tmp/x.png", function(result) answer = result end)
			helpers.assert_eq(answer, { ok = false, error = "spawn failed" })
		end)
	end)

end)

helpers.describe("OCR capture private folder (Linux)", function()
	helpers.it("captures under TMPDIR, or /tmp without it", function()
		for _, case in ipairs({ { tmpdir = false, root = "/tmp" }, { tmpdir = true } }) do
			with_module(function(Capture, state)
				local root = case.root
				local scratch = os.tmpname()
				os.remove(scratch)
				os.execute("mkdir '" .. scratch .. "'")
				local real = os.getenv
				os.getenv = function(name)
					if name == "TMPDIR" then return case.tmpdir and scratch or nil end
					return real(name)
				end
				local ok, err = pcall(Capture.select_region, function() end)
				os.getenv = real
				helpers.assert_true(ok, tostring(err))
				local path = state.cascade.ports.destination
				helpers.assert_eq(path:match("^(.*)/ergopti%-ocr%.[^/]+/capture%.png$"), root or scratch)
				helpers.assert_eq(state.cascade.ports.wayland, false, "the native ports by default")
				Capture.remove_capture(path)
				os.execute("rm -rf '" .. scratch .. "'")
			end)
		end
	end)

	helpers.it("answers unavailable when the private folder cannot be created", function()
		with_module(function(Capture, state)
			local real = os.getenv
			os.getenv = function(name)
				if name == "TMPDIR" then return "/nonexistent/ergopti" end
				return real(name)
			end
			local path, reason, answered = nil, nil, 0
			local ok, err = pcall(Capture.select_region, function(p, r) path, reason, answered = p, r, answered + 1 end)
			os.getenv = real
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(answered, 1)
			helpers.assert_nil(path)
			helpers.assert_eq(reason, "capture_unavailable")
			helpers.assert_nil(state.cascade, "nothing is asked of the user")
			helpers.assert_eq(state.lines, { "error The private capture folder could not be created." })
		end)
	end)

	helpers.it("removes only a folder the capture created", function()
		with_module(function(Capture)
			local folder = os.tmpname()
			os.remove(folder)
			os.execute("mkdir '" .. folder .. "'")
			local file = assert(io.open(folder .. "/capture.png", "wb"))
			file:close()
			Capture.remove_capture(folder .. "/capture.png")
			helpers.assert_eq(exists(folder .. "/capture.png"), false)
			helpers.assert_eq(exists(folder), true, "a folder of someone else is left")
			os.execute("rmdir '" .. folder .. "'")
		end)
	end)
end)

helpers.describe("OCR capture from Ctrl+O (Linux)", function()
	helpers.it("reads the drawn region in the user's language and copies it", function()
		with_module(function(Capture, state)
			helpers.assert_eq(Capture.run(), true)
			local path = draw(state)
			helpers.assert_eq(state.read.path, path)
			helpers.assert_eq(state.read.options.layout, "block")
			helpers.assert_eq(state.read.options.locale, require("core.i18n.engine.locale").current_locale())
			state.read.done({ { text = "a", line = 1 }, { text = "b", line = 2 } })
			helpers.assert_eq(state.clipboard, "a\nb")
			helpers.assert_eq(exists(path), false, "the capture is removed")
			helpers.assert_eq(state.notices, {
				{ body = (text("ocr_capture.copied"):gsub("{1}", "2")), level = "info" },
			})
			helpers.assert_eq(state.lines, { "info OCR capture copied 2 line(s), 3 character(s)." })
			helpers.assert_eq(state.problems, {})
		end)
	end)

	helpers.it("says the capture failed when the clipboard refuses", function()
		with_module(function(Capture, state)
			state.copies = false
			Capture.run()
			draw(state)
			state.read.done({ { text = "a", line = 1 } })
			helpers.assert_eq(state.notices, { { body = text("ocr_capture.failed"), level = "error" } })
			helpers.assert_eq(state.lines, { "warn OCR capture failed: reason=clipboard_write_failed." })
		end)
	end)

	helpers.it("leaves a placeholder of a notice that carries no line count", function()
		with_module(function(Capture, state)
			local saved = package.loaded["core.i18n.engine.i18n"]
			package.loaded["core.i18n.engine.i18n"] = { get = function() return "Failed {1}" end }
			local ok, err = pcall(function()
				state.copies = false
				Capture.run()
				draw(state)
				state.read.done({ { text = "a", line = 1 } })
			end)
			package.loaded["core.i18n.engine.i18n"] = saved
			if not ok then error(err, 0) end
			helpers.assert_eq(state.notices, { { body = "Failed {1}", level = "error" } })
		end)
	end)

	helpers.it("turns a missing OCR engine into a tray row too", function()
		for _, case in ipairs({ { reason = "ocr_engine_missing", problems = { "ocr" } },
			{ reason = "ocr_timed_out", problems = {} } }) do
			with_module(function(Capture, state)
				Capture.run()
				draw(state)
				state.read.done(nil, case.reason)
				helpers.assert_eq(state.problems, case.problems)
				helpers.assert_eq(state.lines, { "warn OCR capture failed: reason=" .. case.reason .. "." })
			end)
		end
	end)

	helpers.it("logs a second Ctrl+O while the selection is open", function()
		with_module(function(Capture, state)
			Capture.run()
			helpers.assert_eq(Capture.run(), false)
			helpers.assert_eq(state.lines, { "info OCR capture refused: a selection is already open." })
			helpers.assert_eq(state.log_module, "shortcuts.engine.actions.ocr_capture", "the log names its module")
			Capture.remove_capture(state.cascade.ports.destination)
		end)
	end)
end)
