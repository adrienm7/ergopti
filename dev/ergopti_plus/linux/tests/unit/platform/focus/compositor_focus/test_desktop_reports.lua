--- tests/unit/platform/focus/compositor_focus/test_desktop_reports.lua

--- ==============================================================================
--- MODULE: Desktop focus worker, its reports
--- DESCRIPTION:
--- The worker that owns the focus name on the session bus, against a bus and a
--- desktop the test plays: who may report, what a report becomes on stdout,
--- what a refused one leaves behind, and what the worker asks GNOME Shell and
--- KWin about their reporter.
--- ==============================================================================

-- The worker is LuaJIT FFI: plain Lua has nothing to run it with.
if not pcall(require, "ffi") then return end

local helpers = require("tests.helpers")
local GDBus = require("tests.support.platform.compositor_focus_gdbus")
local Focus = helpers.fresh_module("platform.focus.compositor_focus")
local Worker = helpers.fresh_module("platform.focus.compositor_focus_worker")

local GNOME, KDE = "org.gnome.Shell", "org.kde.KWin"
local SHELL = ":1.5"
local LIVENESS_MS, SILENCE_MS = 1000, 5000
local DENIED = Focus.BUS_NAME .. ".Error.Denied: only the desktop shell may report focus"
local INVALID = Focus.BUS_NAME .. ".Error.Invalid: "

--- GNOME Shell's answer about the extension: its dictionary's state.
local function extension_info(state, kind)
	return function(world)
		local entries = { uuid = GDBus.variant(world, "s", "x"), state = state and GDBus.variant(world, kind or "d", state) }
		return "(a{sv})", { GDBus.variant(world, "a{sv}", entries) }
	end
end

--- The daemon exits and the worker notices: the one ending that is no failure.
local function leave(world)
	world.native.parent_pid = 1
	GDBus.elapse(world, LIVENESS_MS)
end

--- Runs a worker for GNOME through some steps, then lets the daemon exit.
local function run_gnome(steps, options)
	options = options or {}
	options.service, options.owner = GNOME, options.owner or SHELL
	options.services = options.services or { GetExtensionInfo = extension_info(1) }
	options.steps = steps
	steps[#steps + 1] = leave
	return GDBus.new(options).run()
end

--- What the worker printed after its readiness and the extension's state.
local function reported(world)
	helpers.assert_true(world.ok, tostring(world.result))
	local after = {}
	for index = 3, #world.records do after[#after + 1] = world.records[index] end
	return after
end

local function called(world)
	local names = {}
	for index, call in ipairs(world.calls) do names[index] = call.method end
	return names
end




-- ======================================
-- ======================================
-- ======= 1/ Admission =================
-- ======================================
-- ======================================

helpers.describe("desktop focus worker: one report's arguments", function()
	helpers.it("(wayland-desktop-focus) admits every value up to its bound", function()
		local class, title, id = ("c"):rep(256), ("t"):rep(2048), ("i"):rep(128)
		helpers.assert_eq(Worker.activation_record(class, title, "2147483647", id),
			{ kind = "focus", class = class, title = title, pid = 2147483647, id = id })
		helpers.assert_eq(Worker.activation_record("", "", "1", "{Az-0_9}"),
			{ kind = "focus", class = "", title = "", pid = 1, id = "{Az-0_9}" })
	end)

	for _, case in ipairs({
		{ "a class that is no text", { 5, "t", "1", "9" }, "malformed argument" },
		{ "a NUL in the title", { "c", "t\0u", "1", "9" }, "malformed argument" },
		{ "a class that starts with a NUL", { "\0c", "t", "1", "9" }, "malformed argument" },
		{ "an oversized class", { ("c"):rep(257), "t", "1", "9" }, "oversized argument" },
		{ "an oversized title", { "c", ("t"):rep(2049), "1", "9" }, "oversized argument" },
		{ "an oversized id", { "c", "t", "1", ("i"):rep(129) }, "oversized argument" },
		{ "an empty id", { "c", "t", "1", "" }, "malformed window id" },
		{ "an id with a space", { "c", "t", "1", "9 " }, "malformed window id" },
		{ "a process id past its bound", { "c", "t", "2147483648", "9" }, "malformed process id" },
		{ "a process id with a leading zero", { "c", "t", "07", "9" }, "malformed process id" },
	}) do
		helpers.it("(wayland-desktop-focus) refuses " .. case[1], function()
			local record, reason = Worker.activation_record(unpack(case[2]))
			helpers.assert_eq({ record == nil, reason }, { true, case[3] })
		end)
	end
end)




-- ======================================
-- ======================================
-- ======= 2/ Reports ===================
-- ======================================
-- ======================================

helpers.describe("desktop focus worker: the reports of the session", function()
	helpers.it("(wayland-desktop-focus) the desktop's reports become lines, in order", function()
		local answers = {}
		local world = run_gnome({ function(world)
			answers[1] = GDBus.report(world, SHELL, "Activated", { "kitty", "notes", "2468", "17" })
			answers[2] = GDBus.report(world, SHELL, "Activated", { "", "", "", "18" })
			answers[3] = GDBus.report(world, SHELL, "Cleared")
		end })
		helpers.assert_eq(reported(world), { { kind = "focus", class = "kitty", title = "notes", pid = 2468, id = "17" },
			{ kind = "focus", class = "", title = "", id = "18" }, { kind = "clear" } })
		helpers.assert_eq(answers, { "accepted", "accepted", "accepted" })
		helpers.assert_eq(world.object_path, Focus.OBJECT_PATH, "on the object the desktop files call")
	end)

	helpers.it("(wayland-desktop-focus) nobody but the desktop's current owner is heard", function()
		for _, case in ipairs({
			{ "another client", ":1.99", SHELL }, { "no sender", nil, SHELL }, { "an empty sender", "", SHELL },
			{ "a desktop that is gone", SHELL, false }, { "no sender and an empty owner", nil, "" },
		}) do
			local answer
			local world = run_gnome({ function(world)
				world.owner = case[3]
				answer = GDBus.report(world, case[2], "Activated", { "kitty", "notes", "1", "17" })
			end })
			helpers.assert_eq(reported(world), {}, case[1] .. " prints nothing")
			helpers.assert_eq(answer, DENIED, case[1])
		end
	end)

	helpers.it("(wayland-desktop-focus) a refused report of the desktop clears the last window", function()
		for _, case in ipairs({
			{ "unknown method", "Guessed", {} },
			{ "unknown method", "Activated", { "kitty", "notes", "17" } },
			{ "malformed window id", "Activated", { "kitty", "notes", "1", "a b" } },
		}) do
			local answer
			local world = run_gnome({ function(world) answer = GDBus.report(world, SHELL, case[2], case[3]) end })
			helpers.assert_eq(reported(world), { { kind = "clear" } }, case[1])
			helpers.assert_eq(answer, INVALID .. case[1])
		end
	end)

	helpers.it("(wayland-desktop-focus) the worker gives back all it took from the bus", function()
		local world = run_gnome({ function(world)
			GDBus.report(world, SHELL, "Activated", { "kitty", "notes", "2468", "17" })
			world.owner = false
			GDBus.report(world, SHELL, "Cleared")
		end })
		helpers.assert_eq({ world.ok, world.result, world.native.stderr }, { true, true, "" }, "a daemon's exit is no failure")
		helpers.assert_eq(world.leaked, {}, "every value is released once")
		helpers.assert_eq(world.unfreed_errors, 0, "every error is freed")
		helpers.assert_eq({ world.bus.released, world.node.released, world.loop.released }, { 1, 1, 1 })
		helpers.assert_eq(world.native.unfreed_callbacks, 0, "every C callback is freed")
	end)
end)




-- ======================================
-- ======================================
-- ======= 3/ GNOME Shell ===============
-- ======================================
-- ======================================

helpers.describe("desktop focus worker: what it asks GNOME Shell", function()
	helpers.it("(wayland-desktop-focus) one name for itself, then the extension's state", function()
		local world = run_gnome({ function(world) GDBus.report(world, SHELL, "Cleared") end })
		helpers.assert_true(world.ok, tostring(world.result))
		local bus = { name = "org.freedesktop.DBus", path = "/org/freedesktop/DBus", interface = "org.freedesktop.DBus" }
		local function request(target, method, arguments, kind)
			return { name = target.name, path = target.path, interface = target.interface, method = method,
				arguments = arguments, kind = kind, flags = 1, timeout = 500 }
		end
		helpers.assert_eq(world.calls, {
			-- DBUS_NAME_FLAG_DO_NOT_QUEUE is 4.
			request(bus, "RequestName", { Focus.BUS_NAME, 4 }, "(su)"),
			request({ name = GNOME, path = "/org/gnome/Shell", interface = "org.gnome.Shell.Extensions" }, "GetExtensionInfo",
				{ Focus.GNOME_EXTENSION_UUID }, "(s)"),
			request(bus, "GetNameOwner", { GNOME }, "(s)"),
		}, "every call is bounded and starts no service")
	end)

	helpers.it("(gnome-focus-extension) each answer is named after readiness", function()
		for _, case in ipairs({
			{ extension_info(1), "active" }, { extension_info(4), "out_of_date" }, { extension_info(5), "absent" },
			{ extension_info(7), "inactive" }, { extension_info(nil), "absent" }, { extension_info("1", "s"), "absent" },
			{ function() return "(b)", { true } end, "unanswered" }, { function() end, "unanswered" },
		}) do
			local world = run_gnome({}, { services = { GetExtensionInfo = case[1] } })
			helpers.assert_eq(world.records, { { kind = "ready" }, { kind = "extension", state = case[2], silent = false } })
			helpers.assert_eq(world.leaked, {}, "the answer is released: " .. case[2])
		end
	end)

	helpers.it("(gnome-focus-extension) a silent GNOME Shell is asked once more, a heard one is not", function()
		local fired = {}
		local silent = run_gnome({ function(world)
			GDBus.report(world, ":1.99", "Cleared")
			fired[1] = GDBus.elapse(world, SILENCE_MS)
			helpers.assert_true(world.loop.running, "a silence is no failure")
			fired[2] = GDBus.elapse(world, SILENCE_MS)
		end })
		helpers.assert_eq(reported(silent), { { kind = "extension", state = "active", silent = true } },
			"a refused caller is no report")
		helpers.assert_eq(fired, { 1, 0 }, "the bound is waited for once")

		local heard = run_gnome({ function(world)
			GDBus.report(world, SHELL, "Cleared")
			GDBus.elapse(world, SILENCE_MS)
		end })
		helpers.assert_eq(reported(heard), { { kind = "clear" } })
		helpers.assert_eq(called(heard), { "RequestName", "GetExtensionInfo", "GetNameOwner" })
	end)

	helpers.it("(gnome-focus-extension) the monitor needs its reader and its writer", function()
		local function nothing() end
		for _, pair in ipairs({ { nil, nothing }, { nothing, nil } }) do
			local ok, failure = pcall(Worker.new_extension_monitor, pair[1], pair[2])
			helpers.assert_eq(ok, false)
			helpers.assert_true(failure:find("extension monitor needs a reader and a writer", 1, true) ~= nil, failure)
		end
	end)
end)




-- ======================================
-- ======================================
-- ======= 4/ KWin ======================
-- ======================================
-- ======================================

--- Runs a worker for KWin whose isScriptLoaded gives these answers in turn.
--- @param answers table Array of { type, value } or false for no answer.
--- @param refuses boolean|nil Whether KWin refuses to read its settings again.
--- @return table world
local function run_kwin(answers, refuses)
	local function done() return "()", {} end
	return GDBus.new({ service = KDE, owner = SHELL, steps = { function(world)
		world.fired = GDBus.elapse(world, SILENCE_MS)
		leave(world)
	end }, services = {
		unloadScript = function() return "(b)", { true } end, start = done, reconfigure = not refuses and done or function() end,
		isScriptLoaded = function()
			local answer = table.remove(answers, 1)
			if answer then return answer[1], { answer[2] } end
		end,
	} }).run()
end

helpers.describe("desktop focus worker: what it asks KWin", function()
	local LOADED, NOT_LOADED = { "(b)", true }, { "(b)", false }
	local ASKED = { "RequestName", "unloadScript", "start", "isScriptLoaded" }
	local RETRIED = { "RequestName", "unloadScript", "start", "isScriptLoaded", "reconfigure", "start", "isScriptLoaded" }
	for _, case in ipairs({
		{ "a script that runs", { LOADED }, true, true, ASKED },
		{ "a script found once KWin rereads its settings", { NOT_LOADED, LOADED }, true, true, RETRIED },
		{ "a script KWin does not run", { NOT_LOADED, NOT_LOADED }, false, true, RETRIED },
		{ "a KWin that stops answering", { NOT_LOADED, false }, false, false, RETRIED },
		{ "a KWin that never answers", { false }, false, false, ASKED },
		{ "an answer that says nothing against the script", { { "()" } }, true, true, ASKED },
	}) do
		helpers.it("(text-automation-visible) " .. case[1], function()
			local world = run_kwin(case[2])
			helpers.assert_true(world.ok, tostring(world.result))
			helpers.assert_eq(world.records, { { kind = "ready" },
				{ kind = "script", loaded = case[3], answered = case[4] } })
			helpers.assert_eq(called(world), case[5])
			helpers.assert_eq({ world.leaked, world.unfreed_errors }, { {}, 0 })
			helpers.assert_eq(world.fired, 0, "KWin has no silence to wait for")
		end)
	end

	helpers.it("(text-automation-visible) a KWin that refuses to read its settings again is still asked", function()
		local world = run_kwin({ NOT_LOADED, NOT_LOADED }, true)
		helpers.assert_eq({ world.ok, called(world), world.leaked, world.unfreed_errors }, { true, RETRIED, {}, 0 })
	end)

	helpers.it("(text-automation-visible) the script is reloaded and asked for by its package's name", function()
		local world = run_kwin({ NOT_LOADED, LOADED })
		local scripting = { "org.kde.KWin", "/Scripting", "org.kde.kwin.Scripting" }
		local seen = {}
		for index = 2, #world.calls do
			local call = world.calls[index]
			seen[#seen + 1] = { call.name, call.path, call.interface, call.method, call.arguments[1] }
		end
		local function expected(target, method, argument) return { target[1], target[2], target[3], method, argument } end
		helpers.assert_eq(seen, {
			expected(scripting, "unloadScript", Worker.KWIN_SCRIPT_ID), expected(scripting, "start"),
			expected(scripting, "isScriptLoaded", Worker.KWIN_SCRIPT_ID),
			expected({ "org.kde.KWin", "/KWin", "org.kde.KWin" }, "reconfigure"), expected(scripting, "start"),
			expected(scripting, "isScriptLoaded", Worker.KWIN_SCRIPT_ID),
		})
	end)
end)
