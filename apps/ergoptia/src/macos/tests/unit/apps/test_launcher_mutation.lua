--- tests/unit/apps/test_launcher_mutation.lua

--- ==============================================================================
--- MODULE: AppLauncher Adapter Mutation Guards
--- DESCRIPTION:
--- Exact program names, redacted diagnostics, native argv, launch outcomes and
--- process lookup of apps/adapters/launcher.lua over recording ports.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "apps.adapters.launcher", "core.logger.engine.logger", "core.process.adapters.shell_runner",
	"platform.focus.running_application" }

--- Runs a scenario against a fresh launcher over recording ports.
--- @param options table|nil application, spawn, by_name.
--- @param scenario function fn(launcher, world)
local function with_launcher(options, scenario)
	options = options or {}
	helpers.with_fresh_modules(MODULES, function()
		local original_hs = rawget(_G, "hs")
		local world = { lines = {}, spawns = {}, lookups = {} }
		local logger = {}
		for _, level in ipairs({ "info", "warn", "error", "debug" }) do
			logger[level] = function(scope, text, ...)
				world.lines[#world.lines + 1] = { level, scope, string.format(text, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(path, argv, done)
			local spawn = { path = path, argv = argv, done = done, started = 0 }
			world.spawns[#world.spawns + 1] = spawn
			if options.spawn_error then error(options.spawn_error(path, argv), 0) end
			return { start = function()
				spawn.started = spawn.started + 1
				if options.start_result ~= nil then return options.start_result end
				return true
			end }
		end }
		package.loaded["platform.focus.running_application"] = { by_name = function(name)
			world.lookups[#world.lookups + 1] = name
			return options.by_name(name)
		end }
		_G.hs = { application = options.application or {} }
		local ok, failure = xpcall(function()
			scenario(require("apps.adapters.launcher"), world)
		end, debug.traceback)
		_G.hs = original_hs
		if not ok then error(failure, 0) end
	end)
end

local SCOPE = "apps.adapters.launcher"





-- ================================
-- ================================
-- ======= 1/ Program Names =======
-- ================================
-- ================================

helpers.describe("launcher program_name", function()
	helpers.it("names paths, identifiers and URI schemes exactly", function()
		with_launcher(nil, function(launcher)
			local cases = {
				{ "/Applications/Safari.app", "Safari.app" },
				{ "/Applications/Safari.app///", "Safari.app" },
				{ "  /usr/local/bin/tool  ", "tool" },
				{ '"/opt/Tool Name"', "Tool Name" },
				{ "Safari", "Safari" },
				{ "com.apple.Safari", "com.apple.Safari" },
				{ "https://example.com/a?q=1", "https:" },
				{ "mailto:someone@example.com", "mailto:" },
				{ "x-apple.systempreferences:com.apple.Privacy", "x-apple.systempreferences:" },
				{ "web+v2:payload", "web+v2:" },
				-- A single letter before the colon is a drive or a name, not a scheme.
				{ "a:b", "a:b" },
				{ "/tmp/note: final", "note: final" },
				{ "1x:foo", "1x:foo" },
				{ "", "unknown" },
				{ "   ", "unknown" },
				{ "/", "unknown" },
				{ 42, "42" },
				{ "/Applications/FuZ", "FuZ" },
				{ "/opt/Z", "Z" },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(launcher.program_name(case[1]), case[2], tostring(case[1]))
			end
			helpers.assert_eq(launcher.program_name(nil), "unknown")
			helpers.assert_eq(launcher.program_name(false), "unknown")
		end)
	end)
end)





-- =========================
-- =========================
-- ======= 2/ Launch =======
-- =========================
-- =========================

helpers.describe("launcher launch", function()
	helpers.it("leaves a native error untouched when no target was given", function()
		with_launcher({ application = {
			launchOrFocus = function() error("Zone refused", 0) end,
		} }, function(launcher, world)
			launcher.launch(nil)
			helpers.assert_eq(world.lines, { { "error", SCOPE, "Launch of 'unknown' failed: Zone refused." } })
		end)
	end)

	helpers.it("reports an accepted name launch once and never tries the bundle id", function()
		local names, bundles = {}, {}
		with_launcher({ application = {
			launchOrFocus = function(name) names[#names + 1] = name; return true end,
			launchOrFocusByBundleID = function(id) bundles[#bundles + 1] = id; return true end,
		} }, function(launcher, world)
			helpers.assert_eq(launcher.launch("/Applications/Safari.app"), true)
			helpers.assert_eq(names, { "/Applications/Safari.app" })
			helpers.assert_eq(bundles, {})
			helpers.assert_eq(world.lines, { { "info", SCOPE, "Launched 'Safari.app'." } })
		end)
	end)

	helpers.it("requires an exact true from both native launches", function()
		local bundles = {}
		with_launcher({ application = {
			launchOrFocus = function() return "yes" end,
			launchOrFocusByBundleID = function(id) bundles[#bundles + 1] = id; return 1 end,
		} }, function(launcher, world)
			helpers.assert_eq(launcher.launch("com.example.app"), false)
			helpers.assert_eq(bundles, { "com.example.app" })
			helpers.assert_eq(world.lines,
				{ { "warn", SCOPE, "No application accepted the launch of 'com.example.app'." } })
		end)
	end)

	helpers.it("accepts the bundle-id fallback", function()
		with_launcher({ application = {
			launchOrFocus = function() return false end,
			launchOrFocusByBundleID = function(id) return id == "com.example.app" end,
		} }, function(launcher, world)
			helpers.assert_eq(launcher.launch("com.example.app"), true)
			helpers.assert_eq(world.lines, { { "info", SCOPE, "Launched 'com.example.app'." } })
		end)
	end)

	helpers.it("refuses without raising when the bundle-id API is absent", function()
		with_launcher({ application = { launchOrFocus = function() return false end } }, function(launcher, world)
			helpers.assert_eq(launcher.launch("Ghost"), false)
			helpers.assert_eq(world.lines, { { "warn", SCOPE, "No application accepted the launch of 'Ghost'." } })
		end)
	end)

	helpers.it("hides every occurrence of the target in a native error", function()
		local target = "/Users/x/My (secret) file.app"
		with_launcher({ application = {
			launchOrFocus = function(path) error(path .. " then " .. path .. " end", 0) end,
		} }, function(launcher, world)
			helpers.assert_eq(launcher.launch(target), false)
			helpers.assert_eq(world.lines, { { "error", SCOPE,
				"Launch of 'My (secret) file.app' failed: My (secret) file.app then My (secret) file.app end." } })
		end)
	end)

	helpers.it("keeps the error text when the target is empty or missing", function()
		with_launcher({ application = {
			launchOrFocus = function() error("native refused", 0) end,
		} }, function(launcher, world)
			helpers.assert_eq(launcher.launch(""), false)
			helpers.assert_eq(launcher.launch(nil), false)
			helpers.assert_eq(world.lines, {
				{ "error", SCOPE, "Launch of 'unknown' failed: native refused." },
				{ "error", SCOPE, "Launch of 'unknown' failed: native refused." },
			})
		end)
	end)
end)





-- ========================================
-- ========================================
-- ======= 3/ Launch With Arguments =======
-- ========================================
-- ========================================

helpers.describe("launcher launchWithArgs", function()
	helpers.it("passes the exact argv and counts only the program arguments", function()
		with_launcher(nil, function(launcher, world)
			helpers.assert_eq(launcher.launchWithArgs("/Applications/T.app", { "a", 7, "c d" }), nil)
			helpers.assert_eq(#world.spawns, 1)
			helpers.assert_eq(world.spawns[1].path, "/usr/bin/open")
			helpers.assert_eq(world.spawns[1].argv, { "-a", "/Applications/T.app", "--args", "a", "7", "c d" })
			helpers.assert_eq(world.spawns[1].started, 1)
			helpers.assert_eq(world.lines, { { "info", SCOPE, "Launched 'T.app' with 3 argument(s)." } })
		end)
	end)

	helpers.it("wraps a scalar or missing argument into one argv element", function()
		with_launcher(nil, function(launcher, world)
			launcher.launchWithArgs("Safari", 5)
			launcher.launchWithArgs("Safari", nil)
			launcher.launchWithArgs("Safari", {})
			helpers.assert_eq(world.spawns[1].argv, { "-a", "Safari", "--args", "5" })
			helpers.assert_eq(world.spawns[2].argv, { "-a", "Safari", "--args", "" })
			helpers.assert_eq(world.spawns[3].argv, { "-a", "Safari", "--args" })
			helpers.assert_eq(world.lines[1][3], "Launched 'Safari' with 1 argument(s).")
			helpers.assert_eq(world.lines[2][3], "Launched 'Safari' with 1 argument(s).")
			helpers.assert_eq(world.lines[3][3], "Launched 'Safari' with 0 argument(s).")
		end)
	end)

	helpers.it("logs only a non-zero exit of the native task", function()
		with_launcher(nil, function(launcher, world)
			launcher.launchWithArgs("Safari", "x")
			world.spawns[1].done(0)
			helpers.assert_eq(#world.lines, 1)
			world.spawns[1].done(3)
			helpers.assert_eq(world.lines[2], { "error", SCOPE,
				"Launch of 'Safari' with arguments failed: open exited with status 3." })
		end)
	end)

	helpers.it("reports a task that does not start, and nothing as launched", function()
		for _, result in ipairs({ false, "started" }) do
			with_launcher({ start_result = result }, function(launcher, world)
				launcher.launchWithArgs("Safari", "x")
				helpers.assert_eq(#world.lines, 1)
				helpers.assert_eq(world.lines[1][1], "error")
				helpers.assert_true(world.lines[1][3]:find("^Launch of 'Safari' with arguments failed: ") ~= nil,
					world.lines[1][3])
				helpers.assert_true(world.lines[1][3]:find("open task did not start%.$") ~= nil, world.lines[1][3])
			end)
		end
	end)

	helpers.it("hides longer arguments whole, then the target, ignoring empty ones", function()
		with_launcher({ spawn_error = function() return "bad ab / abcd / abcd ran /x/T.app" end },
			function(launcher, world)
				launcher.launchWithArgs("/x/T.app", { "ab", "abcd", "" })
				helpers.assert_eq(world.lines, { { "error", SCOPE,
					"Launch of 'T.app' with arguments failed: bad <argument> / <argument> / <argument> ran T.app." } })
			end)
	end)

	helpers.it("hides a scalar argument of a raising launch", function()
		with_launcher({ spawn_error = function() return "cannot use 12345 now" end }, function(launcher, world)
			launcher.launchWithArgs("Safari", 12345)
			helpers.assert_eq(world.lines, { { "error", SCOPE,
				"Launch of 'Safari' with arguments failed: cannot use <argument> now." } })
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 4/ Process Check =======
-- ================================
-- ================================

helpers.describe("launcher isRunning", function()
	helpers.it("answers from the running-application lookup", function()
		local app = {}
		with_launcher({ by_name = function(name) if name == "Finder" then return app end end },
			function(launcher, world)
				helpers.assert_eq(launcher.isRunning("Finder"), true)
				helpers.assert_eq(launcher.isRunning("Ghost"), false)
				helpers.assert_eq(world.lookups, { "Finder", "Ghost" })
				helpers.assert_eq(world.lines, {})
			end)
	end)

	helpers.it("answers false and logs a failed lookup", function()
		with_launcher({ by_name = function() error("lookup broke", 0) end }, function(launcher, world)
			helpers.assert_eq(launcher.isRunning("Fin\"der"), false)
			helpers.assert_eq(world.lines,
				{ { "error", SCOPE, 'isRunning(): error checking "Fin\\"der" — lookup broke' } })
		end)
	end)
end)
