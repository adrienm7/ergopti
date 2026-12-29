--- tests/unit/shortcuts/lifecycle/test_keep_awake_mode.lua

--- ==============================================================================
--- MODULE: The anti-sleep mode's two halves (Linux)
--- DESCRIPTION:
--- Ctrl+M starts what the active preset asks for and stops it all again; a
--- pause takes both halves down and the resume gives each back; the inhibitor
--- is retired once, its notices and log lines say what happened, and a poll
--- left over from an ended session never touches the next one.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()

local function restore()
	put_back()
	package.loaded["shortcuts.engine.keep_awake"] = nil
end

--- The process, timer, notifier and auto-clicker the module reaches, recorded.
--- @param world table|nil { plan, auto_click_refusal, present }.
--- @return table KeepAwake, table seen
local function fixture(world)
	restore()
	world = world or {}
	local seen = { launches = {}, notices = {}, logs = {}, sessions = {}, polls = {}, cancels = 0, now = 0,
		clicking = false, clicker_starts = 0, clicker_stops = 0, present = world.present ~= false,
		plan = world.plan or { keep_awake = true, auto_click = false } }
	replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
		return function(_, message, ...) seen.logs[#seen.logs + 1] = level .. ": " .. string.format(message, ...) end
	end }))
	replace("core.i18n.engine.i18n", { get = function(key) return key end })
	replace("core.logger.engine.monotonic", { now_ms = function() return seen.now end })
	replace("core.process.adapters.owned_process", { start = function(name, args, options)
		local child = { started = world.refuse_start ~= true, settled = false, args = args, options = options, name = name }
		function child:is_running() return not self.settled end
		function child:is_settled() return self.settled end
		function child:on_settled(fn) self.listener = fn return true end
		function child:cancel() self.cancelled = true return false end
		function child:exit() self.settled = true self.listener() end
		seen.launches[#seen.launches + 1] = child
		return child
	end })
	replace("core.events.timer_scheduler", {
		every = function(_, fn) seen.polls[#seen.polls + 1] = fn return { armed = world.unarmed ~= true } end,
		cancel = function() seen.cancels = seen.cancels + 1 return true end,
	})
	replace("core.process.adapters.shell_runner", { has_command = function() return seen.present end })
	replace("platform.focus.application_notifier", { send = function(text) seen.notices[#seen.notices + 1] = text end })
	replace("metrics.engine.system.metrics", { record_awake_session = function(ms)
		seen.sessions[#seen.sessions + 1] = ms
		return world.refuse_credit ~= true
	end })
	replace("shortcuts.engine.actions.auto_click", {
		running = function() return seen.clicking end,
		active_plan = function() return seen.plan end,
		start = function()
			seen.clicker_starts = seen.clicker_starts + 1
			if world.auto_click_refusal then return false, world.auto_click_refusal end
			seen.clicking = true
			return true
		end,
		stop = function() seen.clicker_stops = seen.clicker_stops + 1 seen.clicking = false return true end,
	})
	package.loaded["shortcuts.engine.keep_awake"] = nil
	local KeepAwake = require("shortcuts.engine.keep_awake")
	--- The inhibitor child confirms it holds the lock.
	function seen.confirm() seen.launches[#seen.launches].options.on_output("ERGOPTI_INHIBITED\n", "stdout") end
	function seen.exit() seen.launches[#seen.launches]:exit() end
	return KeepAwake, seen
end

local function logged(seen, line)
	for _, each in ipairs(seen.logs) do if each == line then return true end end
	return false
end

helpers.describe("Linux anti-sleep mode: what Ctrl+M runs", function()
	helpers.it("(mutation-keep-awake) a keep-awake preset holds one named inhibitor and a second press ends it", function()
		local KeepAwake, seen = fixture()
		helpers.assert_eq(KeepAwake.toggle(), true)
		helpers.assert_eq(seen.launches[1].name, "systemd-inhibit")
		helpers.assert_eq(seen.launches[1].args[3], "--who=Ergopti")
		helpers.assert_eq(seen.clicker_starts, 0)
		seen.confirm()
		KeepAwake.toggle()
		helpers.assert_true(seen.launches[1].cancelled)
		helpers.assert_eq(seen.cancels, 1, "the stop retires the poll at once")
		helpers.assert_eq(#seen.launches, 1)
		seen.exit()
		helpers.assert_true(logged(seen, "info: Session idle inhibitor released."))
		helpers.assert_eq(seen.cancels, 1, "the poll is retired once")
		restore()
	end)

	helpers.it("(mutation-keep-awake) an auto-click only preset starts no inhibitor, and Ctrl+M stops it", function()
		local KeepAwake, seen = fixture({ plan = { keep_awake = false, auto_click = true } })
		helpers.assert_eq(KeepAwake.toggle(), true)
		helpers.assert_eq(seen.clicker_starts, 1)
		helpers.assert_eq(#seen.launches, 0)
		helpers.assert_eq(seen.notices, {})
		helpers.assert_eq(KeepAwake.toggle(), true)
		helpers.assert_eq(seen.clicker_stops, 1)
		helpers.assert_eq(seen.clicker_starts, 1, "the second press starts nothing")
		restore()
	end)

	helpers.it("(mutation-keep-awake) a preset that asks for nothing is refused with its notice", function()
		local KeepAwake, seen = fixture({ plan = { keep_awake = false, auto_click = false } })
		helpers.assert_eq(KeepAwake.toggle(), false)
		helpers.assert_eq(seen.notices, { "keepawake.preset_empty" })
		helpers.assert_eq(#seen.launches + seen.clicker_starts, 0)
		restore()
	end)

	helpers.it("(mutation-keep-awake) a refused auto-clicker says why and refuses the mode", function()
		local KeepAwake, seen = fixture({ plan = { keep_awake = true, auto_click = true },
			auto_click_refusal = "no_pointer" })
		helpers.assert_eq(KeepAwake.toggle(), false)
		helpers.assert_eq(#seen.launches, 1, "the keep-awake half still runs")
		helpers.assert_eq(seen.notices, { "keepawake.auto_click_refused" })
		helpers.assert_true(logged(seen, "warn: Auto-click did not start with the mode: reason=no_pointer."))
		restore()
	end)
end)

helpers.describe("Linux anti-sleep mode: pause and resume", function()
	helpers.it("(mutation-keep-awake) a pause stops both halves and the resume gives both back once", function()
		local KeepAwake, seen = fixture({ plan = { keep_awake = true, auto_click = true } })
		KeepAwake.toggle()
		seen.confirm()
		KeepAwake.set_paused(true)
		helpers.assert_eq(seen.clicker_stops, 1)
		helpers.assert_true(seen.launches[1].cancelled)
		seen.exit()
		helpers.assert_eq(KeepAwake.set_paused(false), true)
		helpers.assert_eq(seen.clicker_starts, 2)
		helpers.assert_eq(#seen.launches, 2)
		KeepAwake.set_paused(false)
		helpers.assert_eq(seen.clicker_starts, 2, "a second resume starts nothing")
		restore()
	end)

	-- The second pause found the inhibitor still stopping and the first resume
	-- had already dropped the wish, so keep-awake stayed off.
	helpers.it("(double-pause-keepawake) a second pause during the cleanup keeps the inhibitor wanted", function()
		local KeepAwake, seen = fixture()
		KeepAwake.toggle()
		seen.confirm()
		for _ = 1, 2 do
			KeepAwake.set_paused(true)
			KeepAwake.set_paused(false)
		end
		helpers.assert_eq(#seen.launches, 1, "nothing starts before the old child settled")
		seen.exit()
		helpers.assert_eq(#seen.launches, 2, "given back once")
		restore()
	end)

	helpers.it("(double-pause-keepawake) a pause still in force at settlement starts nothing", function()
		local KeepAwake, seen = fixture()
		KeepAwake.toggle()
		seen.confirm()
		KeepAwake.set_paused(true)
		KeepAwake.set_paused(false)
		KeepAwake.set_paused(true)
		seen.exit()
		helpers.assert_eq(#seen.launches, 1)
		KeepAwake.set_paused(false)
		helpers.assert_eq(#seen.launches, 2, "the last resume gives it back")
		restore()
	end)

	helpers.it("(mutation-keep-awake) only an inhibitor the resume cannot take back is reported", function()
		local line = "error: Keep-awake could not start again on resume."
		for _, present in ipairs({ true, false }) do
			local KeepAwake, seen = fixture()
			KeepAwake.toggle()
			seen.confirm()
			KeepAwake.set_paused(true)
			seen.present = present
			seen.exit()
			KeepAwake.set_paused(false)
			helpers.assert_eq(logged(seen, line), not present)
			restore()
		end
	end)
end)

helpers.describe("Linux anti-sleep mode: ownership and shutdown", function()
	helpers.it("(mutation-keep-awake) a pause and resume with the mode off start nothing", function()
		local KeepAwake, seen = fixture({ plan = { keep_awake = true, auto_click = true } })
		helpers.assert_eq(KeepAwake.set_paused(true), true, "no inhibitor yet")
		helpers.assert_eq(KeepAwake.set_paused(false), true)
		helpers.assert_eq(#seen.launches + seen.clicker_starts + seen.clicker_stops, 0)
		restore()
	end)

	helpers.it("(mutation-keep-awake) the first resume of a new inhibitor owner starts nothing", function()
		local KeepAwake, seen = fixture()
		local owner = KeepAwake.new()
		helpers.assert_eq(owner.set_paused(false), true)
		helpers.assert_eq(#seen.launches, 0)
		restore()
	end)

	helpers.it("(mutation-keep-awake) the module's shutdown and settlement wait for the child", function()
		local KeepAwake, seen = fixture()
		local early = false
		helpers.assert_eq(KeepAwake.when_settled(function() early = true end), true)
		helpers.assert_true(early, "nothing to wait for before any inhibitor")
		KeepAwake.toggle()
		seen.confirm()
		local settled = false
		helpers.assert_eq(KeepAwake.stop(), false)
		helpers.assert_eq(KeepAwake.when_settled(function() settled = true end), true)
		helpers.assert_eq(settled, false)
		seen.exit()
		helpers.assert_true(settled)
		helpers.assert_eq(seen.notices, { "keepawake.started" }, "leaving is silent")
		restore()
	end)
end)

helpers.describe("Linux anti-sleep mode: one inhibitor's life", function()
	helpers.it("(mutation-keep-awake) a session ended at once is credited zero, a refused credit is logged", function()
		local KeepAwake, seen = fixture({ refuse_credit = true })
		KeepAwake.toggle()
		seen.confirm()
		KeepAwake.toggle()
		seen.exit()
		helpers.assert_eq(seen.sessions, { 0 })
		helpers.assert_true(logged(seen, "warn: The keep-awake session was not credited to the metrics: false."))
		restore()
	end)

	helpers.it("(mutation-keep-awake) a child that cannot start is announced", function()
		local KeepAwake, seen = fixture({ refuse_start = true })
		helpers.assert_eq(KeepAwake.toggle(), false)
		helpers.assert_eq(seen.notices, { "notify.keep_awake_failed" })
		restore()
	end)

	helpers.it("(mutation-keep-awake) a poll that cannot be armed gives the inhibitor up", function()
		local KeepAwake, seen = fixture({ unarmed = true })
		helpers.assert_eq(KeepAwake.toggle(), false)
		helpers.assert_true(seen.launches[1].cancelled)
		helpers.assert_true(logged(seen, "error: Keep-awake refused: inhibitor observation could not start."))
		restore()
	end)

	helpers.it("(mutation-keep-awake) a late poll of an ended session leaves the next one alone", function()
		local KeepAwake, seen = fixture()
		KeepAwake.toggle()
		KeepAwake.toggle()
		seen.exit()
		KeepAwake.toggle()
		seen.confirm()
		seen.polls[1]()
		helpers.assert_true(not seen.launches[2].cancelled, "the new inhibitor keeps running")
		restore()
	end)

	helpers.it("(mutation-keep-awake) the built-in stdin pipe settles once and stays unsettled until canceled", function()
		local KeepAwake, seen = fixture()
		KeepAwake.toggle()
		local source = seen.launches[1].options.stdin_owner
		helpers.assert_eq(source:is_settled(), false, "the child's input is held open")
		helpers.assert_eq(source:can_close(), false)
		local calls = 0
		source:on_settled(function() calls = calls + 1 end)
		helpers.assert_eq(source:cancel(), true)
		helpers.assert_eq(source:cancel(), true)
		helpers.assert_eq(calls, 1)
		helpers.assert_eq(source:is_settled(), true)
		source.handle:close()
		restore()
	end)
end)
