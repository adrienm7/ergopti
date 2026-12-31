--- tests/unit/hotstrings/engine/dynamic/test_user_code_binding.lua

--- ==============================================================================
--- MODULE: Programmable Hotstrings Over The Daemon's Ports (Linux)
--- DESCRIPTION:
--- A user's rule requested, run from the daemon's zero-delay timer and handed to
--- the native input owner: what each question to that owner carries, a callback
--- that raises or is no longer wanted, a timer that refuses, and the files,
--- texts and notifications the driver uses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local FileSystem = require("core.fs.adapters.file_system")
local TimerScheduler = require("core.events.timer_scheduler")
local ConfigPaths = require("settings.engine.paths")
local Notifier = require("platform.focus.application_notifier")
local I18n = require("core.i18n.engine.i18n")
local Manifest = require("menu.engine.manifest_reader")

local MODULE = "hotstrings.engine.dynamic.user_code"
local PATH = "/cfg/personal_dynamic_hotstrings.lua"
local TIME_KEY = require("settings._generated.keys").KEY.HOTSTRINGS_DYNAMIC_USER_CODE_TIME_ACTIVATION_SECONDS

local SOURCE = [[return function(api)
	return { { id = "one", suffix = "@a", preview = api.platform,
		callback = function(context) return USER_CODE_PROBE(context) end } }
end]]

--- Runs `body(module, world)` over recording ports and a fresh module.
--- @param world table|nil Switches: source, handle, cancel_answer.
local function with_binding(world, body)
	world = world or {}
	world.timers, world.cancelled, world.notices, world.writes, world.calls = {}, {}, {}, {}, {}
	if world.source == nil then world.source = SOURCE end
	local saved = {}
	local function patch(owner, name, value)
		saved[#saved + 1] = { owner, name, owner[name] }
		owner[name] = value
	end
	patch(FileSystem, "read_with_status", function(path)
		if path ~= PATH or world.source == false then return nil, "absent" end
		return world.source, "ok"
	end)
	patch(FileSystem, "write_if_unchanged", function(...)
		world.writes[#world.writes + 1] = { ... }
		return true
	end)
	patch(TimerScheduler, "after", function(delay, fn)
		local handle = world.handle
		if handle == nil then handle = { armed = true } end
		world.timers[#world.timers + 1] = { delay = delay, fn = fn, handle = handle }
		return handle
	end)
	patch(TimerScheduler, "cancel", function(handle)
		world.cancelled[#world.cancelled + 1] = handle
		if world.cancel_answer == nil then return true end
		return world.cancel_answer
	end)
	patch(ConfigPaths, "get_config_dir", function() return "/cfg" end)
	patch(Notifier, "send", function(text, options)
		world.notices[#world.notices + 1] = { text, options.level }
		return true
	end)
	patch(I18n, "get", function(key) return "text of " .. key end)
	patch(Manifest, "default_for", function(key) return key == TIME_KEY and 7 or nil end)

	local function called(name, ...) world.calls[#world.calls + 1] = { name, ... } end
	world.native = {
		capture = function(rule, seconds)
			called("capture", rule, seconds)
			return world.capture_value or { number = 1 }
		end,
		current = function(capture) called("current", capture); return world.current ~= false end,
		publication_current = function(capture)
			called("publication_current", capture)
			return world.publication_current ~= false
		end,
		publication_cached = function(capture)
			called("publication_cached", capture)
			return world.publication_cached ~= false
		end,
		commit = function(result, capture, rule, guard, publication)
			called("commit", result, capture, rule, guard, publication)
			if world.on_commit then world.on_commit(guard, publication) end
			return true
		end,
	}
	local previous = package.loaded[MODULE]
	package.loaded[MODULE] = nil
	local ok, failure = pcall(function() body(require(MODULE), world) end)
	package.loaded[MODULE] = previous
	USER_CODE_PROBE = nil
	for index = #saved, 1, -1 do saved[index][1][saved[index][2]] = saved[index][3] end
	if not ok then error(failure, 0) end
end

--- Starts the module on the native owner and turns the user's source on.
local function enabled(module, world)
	helpers.assert_eq(module.start(world.native), true)
	helpers.assert_eq((module.set_enabled(true)), true)
end

--- The calls of one native port.
local function calls_of(world, name)
	local found = {}
	for _, call in ipairs(world.calls) do
		if call[1] == name then found[#found + 1] = { unpack(call, 2) } end
	end
	return found
end

helpers.describe("programmable hotstrings over the daemon's ports", function()
	helpers.it("runs a requested rule from a zero-delay timer and commits its text", function()
		with_binding({}, function(module, world)
			enabled(module, world)
			local seen
			USER_CODE_PROBE = function(context) seen = context; return "typed" end
			helpers.assert_eq(module.request("x@a"), true)
			helpers.assert_eq(world.timers[1].delay, 0)
			helpers.assert_eq(seen, nil, "nothing runs inside the key")
			local capture, guard_answers = nil, {}
			world.on_commit = function(guard)
				guard_answers[1] = guard()
				world.current = false
				guard_answers[2] = guard()
				world.current = true
			end
			world.timers[1].fn()
			capture = calls_of(world, "capture")[1]
			helpers.assert_eq(capture[1].suffix, "@a")
			helpers.assert_eq(capture[2], 7, "the manifest interval until the user sets one")
			local commit = calls_of(world, "commit")[1]
			helpers.assert_eq(commit[1], "typed")
			helpers.assert_true(commit[2].execution_context == seen)
			helpers.assert_eq(commit[3].id, "one")
			helpers.assert_eq(type(commit[5].current), "function", "the publication travels with the commit")
			helpers.assert_eq(guard_answers, { true, false })
			helpers.assert_eq(calls_of(world, "current")[1][1], commit[2])
		end)
	end)

	helpers.it("captures with the interval the user chose", function()
		with_binding({}, function(module, world)
			enabled(module, world)
			helpers.assert_eq((module.set_time_activation(3)), true)
			module.request("@a")
			helpers.assert_eq(calls_of(world, "capture")[1][2], 3)
		end)
	end)

	helpers.it("asks the native owner before and while publishing", function()
		with_binding({}, function(module, world)
			enabled(module, world)
			USER_CODE_PROBE = function() return "typed" end
			local answers = {}
			world.on_commit = function(_, publication)
				answers[1], answers[2] = publication.current(), publication.cached()
				world.publication_current = false
				answers[3], answers[4] = publication.current(), publication.cached()
				world.publication_current, world.publication_cached = true, false
				answers[5], answers[6] = publication.current(), publication.cached()
			end
			module.request("@a")
			world.timers[1].fn()
			helpers.assert_eq(answers, { true, true, false, true, false, false })
			helpers.assert_eq(calls_of(world, "publication_current")[1][1], calls_of(world, "commit")[1][2])
			helpers.assert_eq(calls_of(world, "publication_cached")[1][1], calls_of(world, "commit")[1][2])
		end)
	end)

	helpers.it("reports a rule that raises as the user's script failing", function()
		with_binding({}, function(module, world)
			enabled(module, world)
			USER_CODE_PROBE = function() error("secret text") end
			module.request("@a")
			local lines = Seams.logs(function() world.timers[1].fn() end)
			helpers.assert_eq(Seams.level(lines, "warn"),
				{ "Programmable hotstring script failed (execution-failed; rule=one; content withheld)." })
			helpers.assert_eq(calls_of(world, "commit")[1][1], false)
			helpers.assert_eq(world.notices, { { "text of menu.hotstrings.user_code.error", "error" } })
		end)
	end)
end)

helpers.describe("programmable hotstrings: retired and refused work", function()
	helpers.it("does not run a rule whose moment has passed", function()
		with_binding({}, function(module, world)
			enabled(module, world)
			local runs = 0
			USER_CODE_PROBE = function() runs = runs + 1; return "late" end
			module.request("@a")
			world.current = false
			world.timers[1].fn()
			helpers.assert_eq(runs, 0)
			helpers.assert_eq(#calls_of(world, "commit"), 0)
			world.current = true
			helpers.assert_true(module.scope_snapshot() ~= nil, "the request is over, not left waiting")
		end)
	end)

	helpers.it("cancels the waiting timer when the work is retired", function()
		with_binding({}, function(module, world)
			enabled(module, world)
			local runs = 0
			USER_CODE_PROBE = function() runs = runs + 1 end
			module.request("@a")
			helpers.assert_eq(module.invalidate("focus"), true)
			helpers.assert_eq(world.cancelled, { world.timers[1].handle })
			world.timers[1].fn()
			helpers.assert_eq(runs, 0)
		end)
	end)

	helpers.it("does not call a cancellation done that the timer refused", function()
		for _, answer in ipairs({ false, "yes" }) do
			with_binding({ cancel_answer = answer }, function(module, world)
				enabled(module, world)
				module.request("@a")
				Seams.logs(function() helpers.assert_eq(module.invalidate("focus"), false, tostring(answer)) end)
			end)
		end
	end)

	helpers.it("refuses a request whose timer is not armed", function()
		for _, handle in ipairs({ { armed = false }, { armed = 1 }, true }) do
			with_binding({ handle = handle }, function(module, world)
				enabled(module, world)
				local accepted
				local lines = Seams.logs(function() accepted = module.request("@a") end)
				helpers.assert_eq(accepted, false)
				helpers.assert_contains(table.concat(Seams.level(lines, "error"), "\n"), "launch-refused")
			end)
		end
	end)

	helpers.it("has nothing to cancel for work retired before its timer exists", function()
		with_binding({}, function(module, world)
			enabled(module, world)
			world.capture_value = setmetatable({}, { __newindex = function(capture, key, value)
				rawset(capture, key, value)
				module.invalidate("focus lost while binding")
			end })
			helpers.assert_eq(module.request("@a"), false)
			helpers.assert_eq(world.cancelled, {})
			helpers.assert_true(module.preview("@a") ~= nil, "no cancellation is left owing")
		end)
	end)
end)

helpers.describe("programmable hotstrings: the source file", function()
	helpers.it("loads the source for this platform from the configuration folder", function()
		with_binding({}, function(module, world)
			helpers.assert_eq(module.source_path(), PATH)
			enabled(module, world)
			helpers.assert_eq(module.preview("@a").preview, "linux")
		end)
	end)

	helpers.it("warns about a source that does not load, under its own log name", function()
		with_binding({ source = "return 1" }, function(module, world)
			module.start(world.native)
			local Logger = require("core.logger.engine.shim")
			local original, tags = Logger.warn, {}
			Logger.warn = function(tag) tags[#tags + 1] = tag end
			local ok, answer = pcall(module.set_enabled, true)
			Logger.warn = original
			helpers.assert_true(ok, tostring(answer))
			helpers.assert_eq(answer, false)
			helpers.assert_eq(tags, { "hotstrings.engine.dynamic.user_code_core" })
			helpers.assert_eq(world.notices, { { "text of menu.hotstrings.user_code.error", "warning" } })
		end)
	end)

	helpers.it("creates the example only where there is no file", function()
		with_binding({ source = false }, function(module, world)
			helpers.assert_eq(module.create_example(), true)
			helpers.assert_eq(world.writes[1][1], PATH)
			helpers.assert_contains(world.writes[1][2], "return function(api)")
			helpers.assert_eq(world.writes[1][3], { status = "absent" })
		end)
	end)
end)
