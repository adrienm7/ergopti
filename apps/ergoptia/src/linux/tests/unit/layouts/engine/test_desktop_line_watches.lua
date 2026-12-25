--- tests/unit/layouts/engine/test_desktop_line_watches.lua

--- ==============================================================================
--- MODULE: Desktop Line Watches Contract (Linux)
--- DESCRIPTION:
--- What the KDE and Hyprland watches promise alike: one call per event line
--- whatever the chunking, no event read out of a line cut short, one log line
--- that says which step failed, and every native handle closed exactly once.
--- Their own cases follow the shared ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logged = require("tests.support.layouts.engine.logged_module")
local Stage = require("tests.support.layouts.engine.line_watch_stage")

local KINDS = { KDE = Stage.KDE, Hyprland = Stage.HYPRLAND }
local KDE, HYPRLAND = "layouts.engine.kde_layout_watch", "layouts.engine.hyprland_reload_watch"
local THIS_FILE = "test_desktop_line_watches.lua:"

--- Asserts a call raises for its caller: the message names the misuse and where it is.
local function assert_misuse(call, expected)
	local called, problem = pcall(call)
	helpers.assert_eq(called, false, expected)
	helpers.assert_contains(tostring(problem), expected)
	helpers.assert_contains(tostring(problem), THIS_FILE, "the caller's line is named")
end

--- Asserts one line was logged at a level, naming the step that failed and its cause.
local function assert_logged(logged, level, cause, message)
	helpers.assert_eq({ #logged.warn, #logged.error }, level == "warn" and { 1, 0 } or { 0, 1 }, message)
	local line = logged[level][1]
	local reason = line:match(": (.*)%.$")
	helpers.assert_contains(tostring(reason), cause, message)
	helpers.assert_true(#reason > #cause, "the failed step is named beside its cause: " .. line)
end

local function reading(name, kind)
	helpers.it(name .. ": calls back once per event line, however it is cut", function()
		local watch = Stage.watching(kind)
		helpers.assert_eq({ watch.started, watch.owner.status() }, { true, "watching" })
		for index = 1, #kind.event do watch.feed(kind.event:sub(index, index)) end
		helpers.assert_eq(watch.calls, 0, "no line before its newline")
		watch.feed("\n")
		helpers.assert_eq(watch.calls, 1)
		watch.feed(kind.other .. "\n\n" .. kind.event .. "\n" .. kind.event .. "\n")
		helpers.assert_eq(watch.calls, 3)
		helpers.assert_eq(Logged.counts(watch.logged, "start", "success", "info", "warn", "error"), { 1, 1, 3, 0, 0 },
			"one start, one end, one line per event")
	end)

	helpers.it(name .. ": reads a line up to its bound and drops a longer one to its newline", function()
		local watch = Stage.watching(kind)
		-- An event at the end of a partial line of exactly the bound is still read.
		local filler = string.rep("x", kind.bound - #kind.event)
		watch.feed(kind == Stage.KDE and filler .. kind.event or kind.event .. filler)
		watch.feed("\n")
		helpers.assert_eq(watch.calls, 1)
		watch.feed(kind.event .. string.rep("x", kind.bound - #kind.event + 1))
		helpers.assert_eq(#watch.logged.debug, kind == Stage.HYPRLAND and 1 or 0)
		watch.feed(kind.event .. "\n")
		helpers.assert_eq(watch.calls, 1, "neither half of a dropped line is an event")
		watch.feed(kind.event .. "\n")
		helpers.assert_eq(watch.calls, 2, "the next line is read again")
		-- The newline that ends a dropped line may come alone.
		watch.feed(string.rep("x", kind.bound + 1))
		watch.feed("\n")
		watch.feed(kind.event .. "\n")
		helpers.assert_eq(watch.calls, 3)
	end)

	helpers.it(name .. ": keeps watching when its owner fails, and stops inside a burst when it says so", function()
		local failing = Stage.watching(kind, function() error("the owner is busy", 0) end)
		failing.feed(kind.event .. "\n" .. kind.event .. "\n")
		helpers.assert_eq(failing.calls, 2)
		helpers.assert_eq(#failing.logged.error, 2)
		helpers.assert_contains(failing.logged.error[1], "the owner is busy")
		local ending = Stage.watching(kind, function(watch) watch.owner.shutdown() end)
		ending.feed(kind.event .. "\n" .. kind.event .. "\n")
		helpers.assert_eq(ending.calls, 1)
		helpers.assert_eq(ending.owner.status(), "stopped")
	end)
end

local function ending(name, kind)
	helpers.it(name .. ": closes each handle once, in order, and says nothing of a wanted end", function()
		local watch = Stage.watching(kind)
		watch.owner.shutdown()
		watch.owner.shutdown()
		helpers.assert_eq(watch.events, kind.closed)
		helpers.assert_eq(#watch.logged.info, 1, "the end is noted once")
		watch.feed(kind.event .. "\n")
		watch.stream.feed("late error")
		helpers.assert_eq(watch.calls, 0)
		helpers.assert_eq({ #watch.logged.warn, #watch.logged.error }, { 0, 0 })
	end)

	helpers.it(name .. ": leaves a handle that is already closing alone", function()
		local watch = Stage.watching(kind)
		watch.stream.closing = true
		watch.owner.shutdown()
		for _, event in ipairs(watch.events) do
			helpers.assert_true(event:sub(1, 7) == "process", event)
		end
		helpers.assert_eq(watch.owner.status(), "stopped")
	end)

	helpers.it(name .. ": reports a read error as an error and a closed stream as a warning", function()
		for _, case in ipairs({ { "error", "ECONNRESET" }, { "warn", "" } }) do
			local watch = Stage.watching(kind)
			watch.stream.feed(case[1] == "error" and case[2] or nil, nil)
			helpers.assert_eq(watch.owner.status(), "stopped")
			helpers.assert_eq(watch.events, kind.closed)
			assert_logged(watch.logged, case[1], case[2], case[1])
		end
	end)

	helpers.it(name .. ": stops when the stream refuses to be read", function()
		local events = {}
		local owner, _, logged, connect = kind.open(events, { read_start = function() error("EBUSY", 0) end })
		local started = owner.start(function() end)
		connect()
		helpers.assert_eq(started, kind == Stage.HYPRLAND, "Hyprland reads only once it is connected")
		helpers.assert_eq(owner.status(), "stopped")
		helpers.assert_eq(events, kind.closed)
		assert_logged(logged, "error", "EBUSY")
	end)

	helpers.it(name .. ": refuses to be misused", function()
		local owner = kind.open({})
		assert_misuse(function() owner.start(nil) end, "needs a handler")
		helpers.assert_eq(owner.status(), "idle", "a refused start starts nothing")
		owner.start(function() end)
		assert_misuse(function() owner.start(function() end) end, "already started")
	end)
end

local function kde()
	helpers.it("needs a spawn port", function()
		local Watch = Logged.load(KDE)
		assert_misuse(function() Watch.new(nil) end, "needs a spawn port")
		assert_misuse(function() Watch.new({ spawn = "gdbus" }) end, "needs a spawn port")
	end)

	helpers.it("follows a changed list of layouts too", function()
		local watch = Stage.watching(Stage.KDE)
		watch.feed("/Layouts: org.kde.KeyboardLayouts.layoutListChanged ()\n")
		-- What gdbus prints around the signal is not part of it.
		watch.feed("org.kde.KeyboardLayouts.layoutChanged\norg.kde.KeyboardLayouts.layoutChanged\n")
		helpers.assert_eq(watch.calls, 3)
		-- A signal of another interface that only resembles it is not one.
		watch.feed("/Layouts: org.kde.KeyboardLayouts-layoutChanged ()\n")
		helpers.assert_eq(watch.calls, 3)
	end)

	helpers.it("reports a monitor that raised, did not start or ended", function()
		for cause, spawn in pairs({
			["EMFILE"] = function() error("EMFILE", 0) end,
			["ENOENT"] = function() return nil, "ENOENT" end,
			-- The first cause is the one named.
			["code 127, signal 0"] = function(on_exit) on_exit(127, 0); return nil, "gone" end,
		}) do
			local Watch, logged = Logged.load(KDE)
			local owner = Watch.new({ spawn = spawn })
			helpers.assert_eq(owner.start(function() end), false)
			helpers.assert_eq(owner.status(), "stopped")
			assert_logged(logged, "error", cause)
		end
		local Watch, logged = Logged.load(KDE)
		local events, exit, during = {}, nil, nil
		local owner
		owner = Watch.new({ spawn = function(on_exit)
			exit, during = on_exit, owner.status()
			return { stdout = Stage.handle("stdout", events), process = Stage.handle("process", events) }
		end })
		owner.start(function() end)
		helpers.assert_eq(during, "starting")
		exit(1, 15)
		exit(1, 15)
		helpers.assert_eq(owner.status(), "stopped")
		helpers.assert_eq(events, Stage.KDE.closed)
		assert_logged(logged, "warn", "code 1, signal 15")
	end)

	helpers.it("ends a child that lost one of its handles", function()
		for _, kept in ipairs({ "stdout", "process" }) do
			local Watch = Logged.load(KDE)
			local events, child = {}, nil
			child = { stdout = Stage.handle("stdout", events), process = Stage.handle("process", events) }
			local owner = Watch.new({ spawn = function() return child end })
			owner.start(function() end)
			child[kept == "stdout" and "process" or "stdout"] = nil
			owner.shutdown()
			helpers.assert_eq(events, kept == "stdout" and { "stdout read_stop", "stdout close" }
				or { "process kill sigterm", "process close" })
		end
		local watch = Stage.watching(Stage.KDE)
		watch.owner.shutdown()
		local closing = Stage.handle("process", {}, { closing = true })
		local events = {}
		local Watch = Logged.load(KDE)
		local owner = Watch.new({ spawn = function() return { stdout = Stage.handle("stdout", events), process = closing } end })
		owner.start(function() end)
		owner.shutdown()
		helpers.assert_eq(events, { "stdout read_stop", "stdout close" })
	end)
end

--- Runs the production KDE watch over a fake libuv.
--- @param options table { present, process, problem }
--- @param body function body(Watch, logged, seen)
local function with_fake_gdbus(options, body)
	local seen = { events = {} }
	local shell_name, uv_name = "core.process.adapters.shell_runner", "luv"
	local shell, uv = package.loaded[shell_name], package.loaded[uv_name]
	local Watch, logged = Logged.load(KDE,
		{ ["core.process.engine.system_commands"] = { path = function(name) return "/trusted/" .. name end } })
	package.loaded[shell_name] = { has_command = function(...) seen.probe = { ... }; return options.present end }
	package.loaded[uv_name] = {
		new_pipe = function(ipc)
			seen.ipc = ipc
			seen.stdout = Stage.handle("stdout", seen.events)
			return seen.stdout
		end,
		spawn = function(program, spec, on_exit)
			seen.program, seen.spec, seen.exit = program, spec, on_exit
			return options.process and Stage.handle("process", seen.events) or nil, options.problem
		end,
	}
	local ok, problem = pcall(body, Watch, logged, seen)
	package.loaded[shell_name], package.loaded[uv_name] = shell, uv
	if not ok then error(problem, 0) end
end

local function production_kde()
	helpers.it("monitors the KDE keyboard object of the session bus, once", function()
		with_fake_gdbus({ present = true, process = true }, function(Watch, _, seen)
			helpers.assert_eq(Watch.status(), "idle")
			Watch.shutdown()
			helpers.assert_eq(Watch.start(function() end), true)
			helpers.assert_eq(seen.probe, { "gdbus", true }, "an alias or a function is no gdbus")
			helpers.assert_eq(seen.ipc, false)
			helpers.assert_eq(seen.program, "/trusted/gdbus")
			helpers.assert_eq(seen.spec.args,
				{ "monitor", "--session", "--dest", "org.kde.keyboard", "--object-path", "/Layouts" })
			helpers.assert_true(seen.spec.stdio[2] == seen.stdout, "its output is the pipe that is read")
			assert_misuse(function() Watch.start(function() end) end, "already started")
			helpers.assert_eq(Watch.status(), "watching")
			Watch.shutdown()
			helpers.assert_eq(Watch.status(), "stopped")
			helpers.assert_eq(seen.events, Stage.KDE.closed)
			Watch._reset_for_test()
			helpers.assert_eq(Watch.status(), "idle")
		end)
	end)

	helpers.it("names a missing gdbus, and closes the pipe of a refused spawn", function()
		with_fake_gdbus({ present = false }, function(Watch, logged, seen)
			helpers.assert_eq(Watch.start(function() end), false)
			helpers.assert_nil(seen.program)
			assert_logged(logged, "error", "gdbus is not installed")
		end)
		with_fake_gdbus({ present = true, problem = "EAGAIN" }, function(Watch, logged, seen)
			helpers.assert_eq(Watch.start(function() end), false)
			helpers.assert_eq(seen.events, { "stdout close" })
			assert_logged(logged, "error", "EAGAIN")
		end)
	end)
end

local function hyprland()
	helpers.it("finds the event socket of the running instance only", function()
		local Watch = Logged.load(HYPRLAND)
		local function socket(runtime, signature)
			return { Watch.socket_path(function(name)
				return ({ XDG_RUNTIME_DIR = runtime, HYPRLAND_INSTANCE_SIGNATURE = signature })[name]
			end) }
		end
		local NO_RUNTIME, NO_INSTANCE = "XDG_RUNTIME_DIR is not set", "HYPRLAND_INSTANCE_SIGNATURE is not set"
		helpers.assert_eq(socket("/run/user/1", "a.b_1"), { "/run/user/1/hypr/a.b_1/.socket2.sock" })
		for _, case in ipairs({ { nil, "abc", NO_RUNTIME }, { "", "abc", NO_RUNTIME }, { "/run", nil, NO_INSTANCE },
			{ "/run", "", NO_INSTANCE }, { "/run", "../abc", NO_INSTANCE }, { "/run", "/abc", NO_INSTANCE } }) do
			local answer = socket(case[1], case[2])
			helpers.assert_eq({ answer[1] == nil, answer[2] }, { true, case[3] }, tostring(case[2]))
		end
	end)

	helpers.it("needs both of its ports", function()
		local Watch = Logged.load(HYPRLAND)
		local function noop() end
		for _, ports in ipairs({ "none", { getenv = noop }, { new_pipe = noop } }) do
			assert_misuse(function() Watch.new(ports) end, "needs getenv and new_pipe ports")
		end
	end)

	helpers.it("reports each step of a connection that fails", function()
		local environment = function(name) return name == "XDG_RUNTIME_DIR" and "/run" or "abc" end
		local function raising(cause) return function() error(cause, 0) end end
		for name, case in pairs({
			raised_pipe = { raising("EMFILE"), "EMFILE", 0 },
			no_pipe = { function() return nil end, "nil", 0 },
			raised_connect = { { connect = raising("EBADF") }, "EBADF", 2 },
			-- A native connect may answer before it returns.
			refused_connect = { { connect = function(_, _, callback) callback("ENOENT") end }, "ENOENT", 2 },
		}) do
			local Watch, logged = Logged.load(HYPRLAND)
			local events = {}
			local owner = Watch.new({ getenv = environment, new_pipe = type(case[1]) == "function" and case[1]
				or function() return Stage.handle("pipe", events, case[1]) end })
			helpers.assert_eq(owner.start(function() end), false, name)
			helpers.assert_eq(owner.status(), "stopped", name)
			helpers.assert_eq(#events, case[3], name .. ": the pipe is closed")
			assert_logged(logged, "error", case[2], name)
			if name == "refused_connect" then
				helpers.assert_true(logged.error[1]:find("%a /run/hypr/abc/%.socket2%.sock .+ENOENT") ~= nil, "the socket, then its refusal")
			end
		end
		local Watch, logged = Logged.load(HYPRLAND)
		helpers.assert_eq(Watch.new({ getenv = function() return nil end, new_pipe = function() end }).start(function() end), false)
		helpers.assert_eq(#logged.error, 1)
	end)
end

local function production_hyprland()
	helpers.it("takes one answer to its connection", function()
		local watch = Stage.watching(Stage.HYPRLAND)
		watch.stream.on_connect("late refusal")
		helpers.assert_eq(watch.owner.status(), "watching")
		helpers.assert_eq(#watch.logged.error, 0)
	end)

	helpers.it("watches the session's socket through one libuv pipe, once", function()
		local Watch = Logged.load(HYPRLAND)
		local uv, real_getenv = package.loaded["luv"], os.getenv
		local pipe, ipc = Stage.handle("pipe", {}), nil
		package.loaded["luv"] = { new_pipe = function(flag) ipc = flag; return pipe end }
		os.getenv = function(name)
			return ({ XDG_RUNTIME_DIR = "/run", HYPRLAND_INSTANCE_SIGNATURE = "abc" })[name] or real_getenv(name)
		end
		local ok, problem = pcall(function()
			helpers.assert_eq(Watch.status(), "idle")
			Watch.shutdown()
			helpers.assert_eq(Watch.start(function() end), true)
			helpers.assert_eq({ pipe.path, ipc }, { "/run/hypr/abc/.socket2.sock", false })
			helpers.assert_eq(Watch.status(), "connecting")
			assert_misuse(function() Watch.start(function() end) end, "already started")
			Watch.shutdown()
			helpers.assert_eq({ Watch.status(), pipe.closing }, { "stopped", true })
			Watch._reset_for_test()
			helpers.assert_eq(Watch.status(), "idle")
		end)
		package.loaded["luv"], os.getenv = uv, real_getenv
		if not ok then error(problem, 0) end
	end)
end

for name, kind in pairs(KINDS) do
	helpers.describe("desktop line watch: reading (" .. name .. ")", function() reading(name, kind) end)
	helpers.describe("desktop line watch: ending (" .. name .. ")", function() ending(name, kind) end)
end
helpers.describe("KDE layout watch: its own cases", kde)
helpers.describe("KDE layout watch: production", production_kde)
helpers.describe("Hyprland reload watch: its own cases", hyprland)
helpers.describe("Hyprland reload watch: production", production_hyprland)
