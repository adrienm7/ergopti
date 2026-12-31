--- tests/unit/platform/focus/compositor_focus/test_source.lua

--- ==============================================================================
--- MODULE: Pushed focus source, its worker and its limits
--- DESCRIPTION:
--- The daemon's end of a focus worker: which records it admits, the command
--- and the bounds it gives the worker, what each ending leaves as the answer,
--- and the one line it logs when a session has no focus report.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("tests.support.platform.module_files")
local Focus = helpers.fresh_module("platform.focus.compositor_focus")

local READY = '{"kind":"ready"}\n'
local FOCUS = '{"kind":"focus","class":"kitty","title":"notes","pid":7,"id":"17"}\n'
local WINDOW = { class = "kitty", title = "notes", pid = 7, id = "17" }

--- Runs a body with modules replaced, then puts them back.
local function with_modules(doubles, body)
	local previous = {}
	for name, double in pairs(doubles) do previous[name], package.loaded[name] = package.loaded[name] or false, double end
	local ok, failure = pcall(body)
	for name in pairs(doubles) do package.loaded[name] = previous[name] or nil end
	if not ok then error(failure, 0) end
end

--- A logger that counts the lines of each level.
local function counting_logger()
	local logger = helpers.make_logger_stub()
	local lines = { info = {}, warn = {} }
	for level, kept in pairs(lines) do
		logger[level] = function(tag, template, ...)
			helpers.assert_eq(tag, "platform.focus.compositor_focus", "each line names its module")
			kept[#kept + 1] = template:format(...)
		end
	end
	return logger, lines
end

--- A worker process the test speaks for.
local function fake_worker(operation)
	local worker = { operation = operation or { started = true }, cancelled = 0 }
	local state = worker.operation
	state.is_running = state.is_running or function() return not worker.settled end
	state.is_settled = state.is_settled or function() return worker.settled == true end
	state.cancel = state.cancel or function()
		worker.cancelled, worker.settled = worker.cancelled + 1, true
		return true
	end
	function worker.start(executable, arguments, options, exited)
		worker.executable, worker.arguments, worker.options, worker.exited = executable, arguments, options, exited
		return worker.operation
	end
	function worker.say(text) worker.options.on_output(text, "stdout") end
	return worker
end

--- Runs a body with a started source of one family.
local function with_source(family, body, worker)
	worker = worker or fake_worker()
	local logger, lines = counting_logger()
	with_modules({ ["core.logger.engine.shim"] = logger }, function()
		local source = Focus.new({ family = family, start_process = worker.start,
			command = function() return "/bin/lua", { "worker.lua" }, "/driver" end })
		body(source, worker, lines)
	end)
end




-- ======================================
-- ======================================
-- ======= 1/ Records ===================
-- ======================================
-- ======================================

helpers.describe("focus source: the desktops it knows", function()
	helpers.it("(wayland-desktop-focus) only the two desktop services may report", function()
		helpers.assert_eq({ Focus.is_desktop_service("org.gnome.Shell"), Focus.is_desktop_service("org.kde.KWin"),
			Focus.is_desktop_service("org.example.Shell"), Focus.is_desktop_service(nil) }, { true, true, false, false })
	end)

	helpers.it("(wayland-desktop-focus) a session that names no desktop has no family", function()
		helpers.assert_eq({ Focus.desktop_family(nil) == nil, Focus.desktop_family(5) == nil }, { true, true })
		helpers.assert_eq(Focus.desktop_family("sway:KDE"), "kde", "a later name counts")
	end)

	helpers.it("(wayland-desktop-focus) a source is made for a known family only", function()
		for _, options in ipairs({ {}, { family = "sway" }, "gnome" }) do
			local ok, failure = pcall(Focus.new, options)
			helpers.assert_eq(ok, false)
			helpers.assert_true(failure:find("compositor focus needs a GNOME, KDE or COSMIC family", 1, true) ~= nil, failure)
		end
		helpers.assert_eq(pcall(Focus.new), false, "no option at all is refused too")
	end)
end)

--- A focus record with some fields changed.
local function focus(changes)
	local record = { kind = "focus", class = "c", title = "t", id = "1" }
	for name, value in pairs(changes) do record[name] = value end
	return record
end

helpers.describe("focus source: the records it admits", function()
	for _, case in ipairs({
		{ "a readiness without a version", { kind = "ready" }, "ready", {} },
		{ "the first protocol version", { kind = "ready", protocol = 1 }, "ready", { protocol = 1 } },
		{ "the last protocol version", { kind = "ready", protocol = 1000 }, "ready", { protocol = 1000 } },
		{ "a clear", { kind = "clear" }, "clear" },
		{ "a script's state", { kind = "script", loaded = false, answered = true }, "script",
			{ loaded = false, answered = true } },
		{ "an extension's state", { kind = "extension", state = "unknown", silent = true }, "extension",
			{ state = "unknown", silent = true } },
		{ "an extension GNOME Shell did not answer for", { kind = "extension", state = "unanswered", silent = false }, "extension",
			{ state = "unanswered", silent = false } },
		{ "a window without a process", focus({}), "focus", { class = "c", title = "t", id = "1" } },
		{ "the first process id", focus({ pid = 1 }), "focus", { class = "c", title = "t", id = "1", pid = 1 } },
		{ "the last process id", focus({ pid = 2147483647 }), "focus",
			{ class = "c", title = "t", id = "1", pid = 2147483647 } },
	}) do
		helpers.it("(wayland-desktop-focus) admits " .. case[1], function()
			local kind, window = Focus.parse_record(case[2])
			helpers.assert_eq({ kind, window }, { case[3], case[4] })
		end)
	end

	for name, record in pairs({
		["no record"] = "ready", ["no kind"] = {}, ["protocol 0"] = { kind = "ready", protocol = 0 },
		["protocol 1001"] = { kind = "ready", protocol = 1001 }, ["a protocol text"] = { kind = "ready", protocol = "1" },
		["a script without its answer"] = { kind = "script", loaded = true },
		["a script without its state"] = { kind = "script", answered = true },
		["an extension without a state"] = { kind = "extension", silent = true, state = "guess" },
		["an extension with a text for silence"] = { kind = "extension", state = "active", silent = "no" },
		["another kind with a window"] = focus({ kind = "blur" }), ["a class that is no text"] = focus({ class = 1 }),
		["a title that is no text"] = focus({ title = 1 }), ["an id that is no text"] = focus({ id = 1 }),
		["an empty id"] = focus({ id = "" }), ["a process text"] = focus({ pid = "7" }),
		["process 0"] = focus({ pid = 0 }), ["process -1"] = focus({ pid = -1 }), ["process 1.5"] = focus({ pid = 1.5 }),
		["a process id past 31 bits"] = focus({ pid = 2147483648 }),
	}) do
		helpers.it("(wayland-desktop-focus) refuses " .. name, function()
			helpers.assert_eq(Focus.parse_record(record), nil)
		end)
	end
end)




-- ======================================
-- ======================================
-- ======= 2/ Worker Command ============
-- ======================================
-- ======================================

helpers.describe("focus source: the worker it starts", function()
	local ROOT = "/opt/driver"

	--- Starts a source with its own command, in a made-up installation.
	local function start_installed(family, installation)
		local worker = fake_worker()
		local logger, lines = counting_logger()
		local started
		with_modules({
			luv = { exepath = function() return installation.executable end, os_getpid = function() return 4321 end },
			["core.fs.engine.paths"] = { driver_root = function() return ROOT end,
				shared_root = function() return installation.shared end },
			["core.timing.engine.timings"] = { ms = function(section, name)
				return section == "adapters" and name == "desktop_focus_silence_ms" and 6000 or nil
			end },
			["_generated.native_runtime"] = { optional = { wayland_client = installation.wayland } },
			["core.logger.engine.shim"] = logger,
			["core.process.adapters.owned_process"] = { start = worker.start },
		}, function() started = Focus.new({ family = family }).start() end)
		return started, worker, lines
	end
	local INSTALLED = { executable = "/bin/luajit", shared = "/opt/shared", wayland = "libwayland-client.so.9" }

	for _, case in ipairs({
		{ "gnome", { ROOT .. Files.below_driver("platform.focus.compositor_focus_worker"), "org.gnome.Shell", "4321", "/opt/shared", "6000" } },
		{ "kde", { ROOT .. Files.below_driver("platform.focus.compositor_focus_worker"), "org.kde.KWin", "4321", "/opt/shared", "6000" } },
		{ "cosmic", { ROOT .. Files.below_driver("platform.focus.cosmic_toplevel_worker"), "libwayland-client.so.9", "4321",
			"/opt/shared" } },
	}) do
		helpers.it("(wayland-desktop-focus) " .. case[1] .. ": the driver's own interpreter and worker", function()
			local started, worker = start_installed(case[1], INSTALLED)
			helpers.assert_eq(started, true)
			helpers.assert_eq({ worker.executable, worker.arguments, worker.options.cwd }, { "/bin/luajit", case[2], ROOT })
		end)
	end

	for _, case in ipairs({
		{ "gnome", "native interpreter identity unavailable", { shared = "/opt/shared" } },
		{ "gnome", "shared Lua library unavailable", { executable = "/bin/luajit" } },
		{ "cosmic", "libwayland-client unnamed", { executable = "/bin/luajit", shared = "/opt/shared" } },
	}) do
		helpers.it("(wayland-desktop-focus) no worker is started with the " .. case[2], function()
			local started, worker, lines = start_installed(case[1], case[3])
			helpers.assert_eq({ started, worker.executable }, { false, nil })
			helpers.assert_eq(#lines.warn, 1, "the session is told once")
			helpers.assert_true(lines.warn[1]:find(case[2], 1, true) ~= nil, "with the reason: " .. lines.warn[1])
		end)
	end

	helpers.it("(wayland-desktop-focus) the worker is owned, bounded and keeps the end of its output", function()
		with_source("gnome", function(source, worker)
			source.start()
			local options = worker.options
			helpers.assert_eq({ options.owner, options.capture_tail, options.cwd }, { "compositor-focus", true, "/driver" })
			helpers.assert_eq(options.max_output_bytes,
				require("ai.engine.policy.process_limits").defaults().max_output_bytes, "the shared output bound")
		end)
	end)
end)




-- ======================================
-- ======================================
-- ======= 3/ States ====================
-- ======================================
-- ======================================

helpers.describe("focus source: the states of its worker", function()
	helpers.it("(wayland-desktop-focus) each state is named and owns the answer while it lasts", function()
		with_source("kde", function(source, worker)
			local seen = {}
			local function note() seen[#seen + 1] = { source.status(), source.is_active() } end
			note(); source.start(); note(); worker.say(READY); note(); worker.exited({}); note(); source.stop(); note()
			helpers.assert_eq(seen, { { "idle", false }, { "starting", true }, { "ready", true }, { "failed", true },
				{ "stopped", false } })
			helpers.assert_eq(source.family(), "kde")
		end)
	end)

	helpers.it("(wayland-desktop-focus) what a caller does to its answer stays with the caller", function()
		with_source("gnome", function(source, worker)
			source.start()
			worker.say(READY .. FOCUS)
			source.snapshot().title = "changed"
			helpers.assert_eq(source.snapshot(), WINDOW)
		end)
	end)

	helpers.it("(wayland-desktop-focus) only the worker's stdout is read", function()
		with_source("gnome", function(source, worker)
			source.start()
			worker.options.on_output("a warning of a library\n", "stderr")
			worker.say(READY)
			helpers.assert_eq(source.status(), "ready")
		end)
	end)

	helpers.it("(wayland-desktop-focus) a line may grow to its bound and no further", function()
		with_source("gnome", function(source, worker)
			source.start()
			worker.say(READY .. (" "):rep(8192))
			helpers.assert_eq(source.status(), "ready", "8192 bytes may still be a record")
			worker.say(" ")
			helpers.assert_eq(source.status(), "failed")
		end)
	end)

	helpers.it("(wayland-desktop-focus) the lines after a failure are not read", function()
		with_source("kde", function(source, worker, lines)
			source.start()
			worker.say(READY .. "broken\n" .. '{"kind":"script","loaded":true,"answered":true}\n')
			worker.say("broken\n")
			worker.exited({ stderr = "late" })
			helpers.assert_eq({ source.status(), source.script_state(), #lines.warn, worker.cancelled }, { "failed", nil, 1, 1 })
		end)
	end)

	helpers.it("(wayland-desktop-focus) a second start is refused by name", function()
		with_source("gnome", function(source)
			source.start()
			local ok, failure = pcall(source.start)
			helpers.assert_eq(ok, false)
			helpers.assert_true(failure:find("compositor focus source already started", 1, true) ~= nil, failure)
		end)
	end)
end)




-- ======================================
-- ======================================
-- ======= 4/ Endings ===================
-- ======================================
-- ======================================

helpers.describe("focus source: a worker that does not serve", function()
	helpers.it("(wayland-desktop-focus) one that cannot be dispatched is a failure, said once", function()
		for _, start in ipairs({ function() error("no fork", 0) end, function() end,
			function() return { started = false } end, function() return { started = 1 } end }) do
			local worker = fake_worker()
			worker.start = start
			with_source("gnome", function(source, _, lines)
				helpers.assert_eq({ source.start(), source.status(), #lines.warn }, { false, "failed", 1 })
			end, worker)
		end
	end)

	helpers.it("(wayland-desktop-focus) one that ends while it starts did not start", function()
		local worker = fake_worker()
		local start = worker.start
		function worker.start(executable, arguments, options, exited)
			exited({ stderr = "refused" })
			return start(executable, arguments, options, exited)
		end
		with_source("gnome", function(source) helpers.assert_eq(source.start(), false) end, worker)
	end)

	helpers.it("(wayland-desktop-focus) its last words are the reason, whatever it leaves", function()
		for _, case in ipairs({ { { stderr = "the name is taken \n\n" }, ": the name is taken)" }, { { stderr = "" }, "exited)" },
			{ { stderr = 5 }, "exited)" }, { "gone", "exited)" } }) do
			with_source("gnome", function(source, worker, lines)
				source.start()
				worker.settled = true
				worker.exited(case[1])
				helpers.assert_eq(#lines.warn, 1)
				helpers.assert_true(lines.warn[1]:find(case[2], 1, true) ~= nil, lines.warn[1])
				helpers.assert_eq(worker.cancelled, 0, "a worker that ended is not cancelled")
			end)
		end
	end)

	helpers.it("(wayland-desktop-focus) a stopped source says nothing of its worker's end", function()
		with_source("gnome", function(source, worker, lines)
			source.start()
			source.stop()
			worker.exited({ stderr = "killed" })
			helpers.assert_eq({ source.status(), #lines.warn }, { "stopped", 0 })
		end)
	end)

	helpers.it("(wayland-desktop-focus) stop answers whether the worker is settled", function()
		with_source("gnome", function(source, worker)
			helpers.assert_eq(source.stop(), true, "nothing was started")
			helpers.assert_eq(worker.cancelled, 0)
		end)
		for _, case in ipairs({ { false, true, true, 1 }, { false, false, false, 1 }, { true, false, true, 0 } }) do
			local worker = fake_worker({ started = true })
			worker.settled = case[1]
			worker.operation.cancel = function() worker.cancelled = worker.cancelled + 1; return case[2] end
			with_source("gnome", function(source)
				source.start()
				helpers.assert_eq({ source.stop(), worker.cancelled }, { case[3], case[4] })
			end, worker)
		end
	end)
end)




-- ======================================
-- ======================================
-- ======= 5/ What It Logs ==============
-- ======================================
-- ======================================

local Identifiers = require("core.text._generated.identifiers")
local APP, NAME = Identifiers.app.display_name, Identifiers.product_names.app .. " focus"

--- One extension record as the worker writes it.
local function extension(state, silent)
	return ('{"kind":"extension","state":"%s","silent":%s}\n'):format(state, tostring(silent == true))
end

--- The lines a started source logs for what its worker says.
local function logged(family, ...)
	local kept
	local said = { ... }
	with_source(family, function(source, worker, lines)
		source.start()
		for _, text in ipairs(said) do worker.say(text) end
		kept = lines
	end)
	return kept
end

helpers.describe("focus source: the line of its start and of its failure", function()
	helpers.it("(wayland-desktop-focus) says whose reports it hears, and where", function()
		local cosmic = '{"kind":"ready","protocol":2}\n'
		for _, case in ipairs({ { "gnome", READY, "GNOME Shell focus reports on " .. Focus.BUS_NAME },
			{ "kde", cosmic, "KWin focus reports on " .. Focus.BUS_NAME },
			{ "cosmic", cosmic, "cosmic-comp focus reports on zcosmic_toplevel_info_v1 version 2" } }) do
			helpers.assert_eq(logged(case[1], case[2]), { info = { "Listening for " .. case[3] .. "." }, warn = {} })
		end
	end)

	helpers.it("(wayland-desktop-focus) says why there is none", function()
		local function unavailable(reason)
			return { "GNOME Shell focus reports unavailable (" .. reason .. ") — per-application rules are inactive for this session." }
		end
		for _, case in ipairs({ { "malformed worker record", "broken\n" }, { "malformed worker record", "\n" },
			{ "duplicate worker readiness", READY .. READY }, { "focus report before readiness", FOCUS },
			{ "worker line exceeds its bound", (" "):rep(8193) } }) do
			helpers.assert_eq(logged("gnome", case[2]).warn, unavailable(case[1]))
		end
		helpers.assert_true(logged("kde", READY .. extension("active")).warn[1]:find("(extension record off GNOME)", 1, true) ~= nil)
		local worker = fake_worker()
		worker.start = function() end
		with_source("gnome", function(source, _, lines)
			source.start()
			helpers.assert_eq(lines.warn, unavailable("worker dispatch refused"))
		end, worker)
		local logger, lines = counting_logger()
		with_modules({ ["core.logger.engine.shim"] = logger }, function()
			Focus.new({ family = "gnome", command = function() error("no interpreter", 0) end }).start()
		end)
		helpers.assert_eq(lines.warn, unavailable("worker command unavailable: no interpreter"))
	end)

	helpers.it("(wayland-desktop-focus) says nothing of a dispatch its owner stopped", function()
		local worker, session = fake_worker(), nil
		worker.start = function() session.stop() end
		with_source("gnome", function(source, _, lines)
			session = source
			helpers.assert_eq({ source.start(), source.status(), lines.warn }, { false, "stopped", {} })
		end, worker)
	end)
end)

helpers.describe("focus source: the line of the desktop's own script", function()
	helpers.it("(text-automation-visible) says whether KWin runs it, and where to enable it", function()
		helpers.assert_eq(logged("kde", READY, '{"kind":"script","loaded":true,"answered":true}\n').info[2], "KWin runs the " .. NAME .. " script.")
		for answered, state in pairs({ [true] = "not_loaded", [false] = "unanswered" }) do
			local lines = logged("kde", READY, '{"kind":"script","loaded":false,"answered":' .. tostring(answered) .. "}\n")
			helpers.assert_eq({ #lines.info, lines.warn }, { 1, { "KWin does not run the " .. NAME .. " script (" .. state
				.. "): the focused application stays unknown, so per-application rules and the password-app list cannot apply. Enable '"
				.. NAME .. "' in System Settings > Window Management > KWin Scripts." } })
		end
	end)

	helpers.it("(gnome-focus-extension) says what keeps the extension silent, once, and that it recovered, once", function()
		local uuid = Focus.GNOME_EXTENSION_UUID
		for problem, hint in pairs({
			absent = "GNOME Shell has not loaded the extension " .. uuid
				.. ": log out and back in after an install, otherwise reinstall " .. APP .. " outside Flatpak",
			inactive = "the extension is installed but disabled: enable it in the Extensions app or with 'gnome-extensions enable " .. uuid .. "'",
			out_of_date = "GNOME Shell refuses the extension for this Shell version: update " .. APP .. ", then log out and back in",
			error = "GNOME Shell failed to load the extension: 'gnome-extensions info " .. uuid .. "' and the gnome-shell journal name the error",
			silent = "GNOME Shell sent no report although its name was taken: log out and back in so the Shell loads the installed extension",
		}) do
			local state = problem == "silent" and "active" or problem
			local record = extension(state, problem == "silent")
			local lines = logged("gnome", READY, record, record, FOCUS, FOCUS)
			helpers.assert_eq(lines.warn, { "GNOME Shell's " .. NAME .. " extension sends no focus report (" .. problem .. ", state " .. state .. "): "
				.. hint .. ". Per-application rules, the password-app list and the layout switch stay inactive until it does." })
			helpers.assert_eq({ #lines.info, lines.info[2] },
				{ 2, "GNOME Shell's " .. NAME .. " extension reports focus again (after " .. problem .. ")." })
		end
	end)

	helpers.it("(gnome-focus-extension) says that it is there, and no recovery without a problem", function()
		local lines = logged("gnome", READY, extension("active"), FOCUS)
		helpers.assert_eq({ lines.warn, #lines.info, lines.info[2] }, { {}, 2, "GNOME Shell reports the " .. NAME .. " extension active." })
	end)

	helpers.it("(gnome-focus-extension) names no problem of a source that failed", function()
		with_source("gnome", function(source, worker)
			source.start()
			worker.say(READY .. extension("absent"))
			helpers.assert_eq(source.extension_problem(), "absent")
			worker.say("broken\n")
			helpers.assert_eq(source.extension_problem(), nil)
		end)
	end)
end)

helpers.describe("focus source: output that comes after the end", function()
	helpers.it("(wayland-desktop-focus) is not even decoded", function()
		for name, ending in pairs({ stopped = function(source) source.stop() end, failed = function(_, worker) worker.say("broken\n") end }) do
			local worker, decoded = fake_worker(), 0
			local source = Focus.new({ family = "kde", start_process = worker.start,
				command = function() return "/bin/lua", { "worker.lua" }, "/driver" end,
				decode = function() decoded = decoded + 1; return nil end })
			source.start()
			ending(source, worker)
			local before = decoded
			worker.say(READY)
			helpers.assert_eq({ decoded, source.status() }, { before, name }, name)
		end
	end)
end)
