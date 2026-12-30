--- tests/unit/core/fs/engine/watchers/test_file_watchers_arming.lua

--- ==============================================================================
--- MODULE: File Watcher Arming
--- DESCRIPTION:
--- Which native watchers start() arms and in which order, what it publishes in
--- _G.script_watchers, how it backs out when one of the optional-topology
--- watchers refuses, and how the config source is reported to its owner.
---
--- WHY: a start that claims success with a watcher missing disables auto-reload
--- for one tree until the next boot; a refusal that leaves a native watcher
--- running, or that drops a foreign owner from the root, leaks it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.file_watcher_self_write_fixture")

local CONFIG = "/cfg/hs/config.toml"





-- =================================
-- =================================
-- ======= 1/ Native Doubles =======
-- =================================
-- =================================

--- Prepares recording pathwatcher doubles, leaving start() to the scenario.
--- @param body function Receives the world.
local function with_native(body)
	local world = { paths = {}, watch = {}, stopped = {}, logs = {}, make = {}, start_result = {}, stop_result = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "warn", "error" }) do
		logger[level] = function(_, format, ...)
			world.logs[#world.logs + 1] = { level = level, text = string.format(format, ...) }
		end
	end
	Fixture.with_watchers(function(fixture)
		fixture.set_clock(100)
		hs.fs.pathToAbsolute = function(path)
			if world.unresolved == path then error("denied") end
			return path
		end
		hs.timer.doAfter = function(_, callback)
			world.fire = callback
			return { stop = function() end }
		end
		hs.pathwatcher.new = function(path, callback)
			world.paths[#world.paths + 1], world.watch[path] = path, callback
			if world.make[path] then return world.make[path]() end
			local watcher = {}
			function watcher:start()
				if world.start_result[path] ~= nil then return world.start_result[path] end
				return self
			end
			function watcher:stop()
				world.stopped[#world.stopped + 1] = path
				return world.stop_result[path]
			end
			return watcher
		end
		_G.script_watchers = nil
		world.logs, world.set_clock = {}, fixture.set_clock
		function world.start(overrides)
			local context = {
				hotstrings_dir = "/hot/", base_dir = "/app/", personal_hotstrings_dir = "/mine//",
				personal_info_path = "/info/me.toml", shared_source_dir = "/clone/_shared",
				config_source = { path = CONFIG, on_change = function() end },
			}
			for key, value in pairs(overrides or {}) do context[key] = value end
			return require("core.fs.engine.file_watchers").start(context)
		end
		--- Returns the levels logged since the last call.
		function world.levels()
			local seen = {}
			for index, entry in ipairs(world.logs) do seen[index] = entry.level end
			world.last_text = world.logs[#world.logs] and world.logs[#world.logs].text
			world.logs = {}
			return table.concat(seen, ",")
		end
		body(world)
	end, { logger = logger })
end





-- ================================
-- ================================
-- ======= 2/ Armed Surface =======
-- ================================
-- ================================

local ALL_PATHS = { "/hot/", "/mine", "/info/me.toml", "/cfg/hs", "/app/", "/clone/_shared" }

helpers.describe("file watcher armed surface", function()
	helpers.it("arms every root in order and stops them in reverse", function()
		with_native(function(world)
			helpers.assert_eq(world.start(), true)
			helpers.assert_eq(world.levels(), "debug", "a healthy start raises no warning")
			helpers.assert_eq(world.paths, ALL_PATHS)
			helpers.assert_eq(_G.script_watchers[1]:stop(), true)
			helpers.assert_eq(world.stopped,
				{ "/clone/_shared", "/app/", "/cfg/hs", "/info/me.toml", "/mine", "/hot/" })
			helpers.assert_eq(_G.script_watchers[1]:stop(), true)
			helpers.assert_eq(#world.stopped, 6, "a settled watcher is not stopped twice")
		end)
	end)

	helpers.it("arms two roots for a context that names nothing else", function()
		with_native(function(world)
			helpers.assert_eq(require("core.fs.engine.file_watchers").start({
				hotstrings_dir = "/hot", base_dir = "/app",
			}), true)
			helpers.assert_eq(world.paths, { "/hot", "/app" })
		end)
	end)

	helpers.it("adds itself after the owners already pinned", function()
		with_native(function(world)
			local foreign = {}
			local roots = { foreign }
			_G.script_watchers = roots
			helpers.assert_eq(world.start(), true)
			helpers.assert_eq(rawequal(_G.script_watchers, roots), true)
			helpers.assert_eq(#roots, 2)
			helpers.assert_eq(rawequal(roots[1], foreign), true)
			helpers.assert_type(roots[2].stop, "function")
		end)
	end)

	helpers.it("refuses a malformed owner root before touching the system", function()
		with_native(function(world)
			for _, malformed in ipairs({ "watchers", false }) do
				_G.script_watchers = malformed
				helpers.assert_eq(world.start(), false)
				helpers.assert_eq(_G.script_watchers, malformed)
				helpers.assert_eq(world.paths, {})
				helpers.assert_eq(world.levels(), "error")
			end
		end)
	end)
end)

helpers.describe("file watcher native candidates", function()
	helpers.it("accepts the userdata watcher Hammerspoon returns", function()
		with_native(function(world)
			local calls = {}
			local native = assert(io.tmpfile())
			assert(native:close())
			debug.setmetatable(native, { __index = {
				start = function(self) calls[#calls + 1] = "start"; return self end,
				stop = function() calls[#calls + 1] = "stop" end,
			} })
			world.make["/hot/"] = function() return native end
			helpers.assert_eq(world.start(), true)
			helpers.assert_eq(_G.script_watchers[1]:stop(), true)
			helpers.assert_eq(calls, { "start", "stop" })
		end)
	end)

	helpers.it("treats a watcher whose methods cannot be read as malformed", function()
		with_native(function(world)
			world.make["/hot/"] = function()
				return setmetatable({}, { __index = function() error(true, 0) end })
			end
			helpers.assert_eq(world.start(), false)
			helpers.assert_eq(world.paths, { "/hot/" })
			helpers.assert_eq(world.levels(), "error")
			helpers.assert_contains(world.last_text, "malformed watcher")
		end)
	end)

	helpers.it("warns and continues when the personal tree is unavailable", function()
		with_native(function(world)
			world.make["/mine"] = function() error("folder vanished") end
			helpers.assert_eq(world.start(), true)
			helpers.assert_eq(world.paths, ALL_PATHS)
			helpers.assert_eq(world.logs[1].level, "warn")
			helpers.assert_contains(world.logs[1].text, "folder vanished")
			helpers.assert_eq(#world.logs, 2)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Refused Start =======
-- ================================
-- ================================

helpers.describe("file watcher refused start", function()
	for index, path in ipairs(ALL_PATHS) do
		for _, mode in ipairs({ "construction", "activation" }) do
			if not (path == "/mine" and mode == "construction") then
				helpers.it("backs out when " .. path .. " refuses its " .. mode, function()
					with_native(function(world)
						local foreign = {}
						_G.script_watchers = { foreign }
						if mode == "construction" then world.make[path] = function() return nil end
						else world.start_result[path] = false end
						local checks = 0
						helpers.assert_eq(world.start({
							config_source = { path = CONFIG, on_change = function() checks = checks + 1 end },
						}), false)
						helpers.assert_eq(#world.paths, index, "nothing is built after the refusal")
						local expected = {}
						for position = mode == "activation" and index or index - 1, 1, -1 do
							expected[#expected + 1] = ALL_PATHS[position]
						end
						helpers.assert_eq(world.stopped, expected)
						helpers.assert_eq(#_G.script_watchers, 1, "a settled refusal publishes no owner")
						helpers.assert_eq(checks, 0, "the config owner is not told of a start that failed")
						helpers.assert_eq(world.levels():match("[^,]+$"), "error")
					end)
				end)
			end
		end
	end

	helpers.it("reports and pins the cleanup a rollback could not finish", function()
		with_native(function(world)
			world.start_result["/app/"], world.stop_result["/hot/"] = false, false
			helpers.assert_eq(world.start(), false)
			helpers.assert_eq(world.levels(), "debug,error,error,error")
			helpers.assert_eq(#_G.script_watchers, 1)
			helpers.assert_eq(_G.script_watchers[1]:stop(), false)
			world.stop_result["/hot/"] = nil
			helpers.assert_eq(_G.script_watchers[1]:stop(), true)
			helpers.assert_eq(world.stopped,
				{ "/app/", "/cfg/hs", "/info/me.toml", "/mine", "/hot/", "/hot/", "/hot/" })
		end)
	end)

	for _, case in ipairs({
		{ "a string", CONFIG }, { "false", false },
		{ "no path", { on_change = function() end } },
		{ "a numeric path", { path = 7, on_change = function() end } },
		{ "an empty path", { path = "", on_change = function() end } },
		{ "a callback that is not a function", { path = CONFIG, on_change = {} } },
	}) do
		helpers.it("backs out on a config source with " .. case[1], function()
			with_native(function(world)
				helpers.assert_eq(world.start({ config_source = case[2] }), false)
				helpers.assert_eq(world.levels(), "error")
				helpers.assert_eq(world.paths, { "/hot/", "/mine", "/info/me.toml" })
				helpers.assert_eq(world.stopped, { "/info/me.toml", "/mine", "/hot/" })
				helpers.assert_nil(_G.script_watchers)
			end)
		end)
	end
end)





-- ================================
-- ================================
-- ======= 4/ Config Source =======
-- ================================
-- ================================

helpers.describe("file watcher config source", function()
	helpers.it("is checked once the owner is published, then once per batch", function()
		with_native(function(world)
			local seen = {}
			helpers.assert_eq(world.start({ config_source = { path = CONFIG, on_change = function(...)
				seen[#seen + 1] = { pinned = #(_G.script_watchers or {}), arguments = select("#", ...) }
			end } }), true)
			helpers.assert_eq(seen, { { pinned = 1, arguments = 0 } })
			world.levels()
			world.watch["/cfg/hs"]({ "/cfg/hs/other.toml", CONFIG, CONFIG })
			helpers.assert_eq(#seen, 2)
			helpers.assert_eq(world.levels(), "", "a delivered change is not an error")
			world.watch["/cfg/hs"]({ "/cfg/hs/other.toml" })
			world.watch["/cfg/hs"]({})
			helpers.assert_eq(#seen, 2)
		end)
	end)

	helpers.it("is told of every change in its folder when its identity is unproved", function()
		with_native(function(world)
			local changes = 0
			world.unresolved = CONFIG
			helpers.assert_eq(world.start({ config_source = { path = CONFIG,
				on_change = function() changes = changes + 1 end } }), true)
			world.watch["/cfg/hs"]({ "/cfg/hs/other.toml" })
			helpers.assert_eq(changes, 2)
		end)
	end)

	helpers.it("logs an owner that raises, at arming and on a change, and keeps watching", function()
		with_native(function(world)
			helpers.assert_eq(world.start({ config_source = { path = CONFIG,
				on_change = function() error("proof store closed") end } }), true)
			helpers.assert_eq(world.levels(), "debug,error")
			helpers.assert_contains(world.last_text, "proof store closed")
			world.watch["/cfg/hs"]({ CONFIG })
			helpers.assert_eq(world.levels(), "error")
			helpers.assert_contains(world.last_text, "proof store closed")
			world.set_clock(200)
			world.watch["/app/"]({ "/app/a.lua" })
			helpers.assert_type(world.fire, "function", "the source watchers still work")
		end)
	end)

	helpers.it("is watched by its own name when it has no folder", function()
		with_native(function(world)
			helpers.assert_eq(world.start({ config_source = { path = "config.toml", on_change = function() end } }), true)
			helpers.assert_eq(world.paths[4], "config.toml")
		end)
	end)
end)

return true
