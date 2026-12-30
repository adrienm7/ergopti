--- tests/unit/gestures/engine/engine/test_running_owners.lua

--- ==============================================================================
--- MODULE: Pausing, Stopping and Settling What Actions Started
--- DESCRIPTION:
--- A pause or a stop reaches every process the actions own, succeeds only when
--- each one acknowledged it, and a settlement listener hears once, after the
--- last of them. A pending window switch blocks a binding change until it has
--- been withdrawn.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local WORKFLOWS, KEEP_AWAKE = "shortcuts.engine.workflows", "shortcuts.engine.keep_awake"

--- One recorded settlement owner: its answers, what it was told and its listener.
local function owner_port(state)
	state.calls = {}
	local function note(name, value) state.calls[#state.calls + 1] = { name, value } end
	return {
		set_paused = function(value) note("paused", value); return state.refuses ~= true end,
		stop = function() note("stop"); return state.refuses ~= true end,
		when_settled = function(callback)
			if state.no_listener then return false end
			state.settle = callback
			return true
		end,
		has_pending = function() return state.pending == true end,
		invalidate = function()
			note("invalidate")
			if state.withdraws then state.pending = false end
			return state.invalidates == true
		end,
		run = function(binding, done) note("run", binding); state.done = done; return "started" end,
		abort_all = function() note("abort") end,
	}
end

--- Runs a case with every owner recorded.
--- @param body function(world, ports) ports.commands, programs, windows, workflows, awake
local function with_owners(options, body)
	local states = { commands = {}, programs = {}, windows = {}, workflows = {}, awake = {} }
	local ports = {}
	for name, state in pairs(states) do ports[name] = owner_port(state) end
	options.modules = {
		["gestures.engine.user_actions"] = ports.commands,
		["gestures.engine.program_owner"] = { new = function() return ports.programs end },
		["shortcuts.adapters.window_switch"] = { new = function() return ports.windows end },
	}
	options.late = { [WORKFLOWS] = ports.workflows, [KEEP_AWAKE] = ports.awake }
	World.run(options, function(world)
		if options.no_workflows then package.loaded[WORKFLOWS] = nil end
		if options.no_awake then package.loaded[KEEP_AWAKE] = nil end
		body(world, states)
	end)
end

--- The names of the calls an owner received.
local function called(state)
	local names = {}
	for _, call in ipairs(state.calls) do names[#names + 1] = call[1] end
	return names
end

helpers.describe("owners: pausing and stopping", function()
	helpers.it("pauses every owner and aborts running workflows, resume leaves them", function()
		with_owners({}, function(world, s)
			helpers.assert_eq(world.M.set_program_paused(true), true)
			helpers.assert_eq(called(s.commands), { "paused" })
			helpers.assert_eq(s.commands.calls[1][2], true)
			helpers.assert_eq(called(s.workflows), { "abort" })
			helpers.assert_eq(called(s.awake), { "paused" })
			helpers.assert_eq(called(s.programs), { "paused" })
			helpers.assert_eq(world.M.set_program_paused(false), true)
			helpers.assert_eq(called(s.workflows), { "abort" }, "a resume aborts nothing")
		end)
	end)

	for _, refusing in ipairs({ "commands", "awake", "programs" }) do
		helpers.it("is not paused nor stopped while " .. refusing .. " refuses", function()
			with_owners({}, function(world, s)
				s[refusing].refuses = true
				helpers.assert_eq(world.M.set_program_paused(true), false)
				helpers.assert_eq(world.M.stop_programs(), false)
			end)
		end)
	end

	helpers.it("stops every owner, with or without workflows and keep-awake", function()
		with_owners({}, function(world, s)
			helpers.assert_eq(world.M.stop_programs(), true)
			helpers.assert_eq(called(s.commands), { "stop" })
			helpers.assert_eq(called(s.workflows), { "stop" })
			helpers.assert_eq(called(s.awake), { "stop" })
			helpers.assert_eq(called(s.programs), { "stop" })
		end)
		with_owners({ no_workflows = true, no_awake = true }, function(world)
			helpers.assert_eq(world.M.stop_programs(), true)
			helpers.assert_eq(world.M.set_program_paused(true), true)
		end)
	end)

	helpers.it("answers for itself before any program was owned", function()
		with_owners({ no_init = true, no_workflows = true, no_awake = true }, function(world, s)
			helpers.assert_eq(world.M.set_program_paused(true), true)
			helpers.assert_eq(world.M.set_program_paused("yes"), false)
			s.commands.refuses = true
			helpers.assert_eq(world.M.stop_programs(), false)
			helpers.assert_eq(#s.programs.calls, 0)
			s.commands.refuses = false
			helpers.assert_eq(world.M.stop_programs(), true)
		end)
	end)

	helpers.it("refuses a second start while an earlier owner does not stop", function()
		for _, name in ipairs({ "programs", "windows" }) do
			with_owners({}, function(world, s)
				s[name].refuses = true
				helpers.assert_eq(world.M.init({ enabled = false, persist = false }), false, name)
				s[name].refuses = false
				helpers.assert_true(world.M.init({ enabled = false, persist = false }) ~= false)
			end)
		end
	end)
end)

helpers.describe("owners: settlement listeners", function()
	helpers.it("hears once, after the commands, the programs and keep-awake settled", function()
		with_owners({}, function(world, s)
			local heard = 0
			helpers.assert_eq(world.M.when_programs_settled(function() heard = heard + 1 end), true)
			helpers.assert_eq(heard, 0)
			s.commands.settle()
			s.awake.settle()
			helpers.assert_eq(heard, 0, "the programs still run")
			s.programs.settle()
			helpers.assert_eq(heard, 1)
			s.programs.settle()
			helpers.assert_eq(heard, 1)
			World.assert_quiet(world)
		end)
	end)

	helpers.it("waits for the commands and keep-awake when the programs settled first", function()
		with_owners({}, function(world, s)
			local heard = 0
			world.M.when_programs_settled(function() heard = heard + 1 end)
			s.programs.settle()
			s.commands.settle()
			helpers.assert_eq(heard, 0)
			s.awake.settle()
			helpers.assert_eq(heard, 1)
		end)
	end)

	helpers.it("hears at once when nothing has to settle", function()
		with_owners({ no_init = true, no_awake = true }, function(world, s)
			s.commands.settle = nil
			local heard = 0
			helpers.assert_eq(world.M.when_programs_settled(function() heard = heard + 1 end), true)
			s.commands.settle()
			helpers.assert_eq(heard, 1)
		end)
	end)

	helpers.it("refuses a listener one owner cannot keep, or no listener at all", function()
		for _, name in ipairs({ "commands", "awake", "programs" }) do
			with_owners({}, function(world, s)
				s[name].no_listener = true
				helpers.assert_eq(world.M.when_programs_settled(function() end), false, name)
			end)
		end
		with_owners({}, function(world)
			helpers.assert_eq(world.M.when_programs_settled("no"), false)
		end)
	end)

	helpers.it("logs a listener that raises", function()
		with_owners({ no_init = true, no_awake = true }, function(world, s)
			world.M.when_programs_settled(function() error("menu gone") end)
			s.commands.settle()
			helpers.assert_eq(World.count(world, "error", "Program settlement listener failed."), 1)
		end)
	end)
end)

helpers.describe("owners: the window switch", function()
	helpers.it("answers for itself before any switch was asked", function()
		with_owners({ no_init = true }, function(world)
			helpers.assert_eq(world.M.set_window_switch_paused(true), true)
			helpers.assert_eq(world.M.set_window_switch_paused("x"), false)
			helpers.assert_eq(world.M.window_switches_pending(), false)
			helpers.assert_eq(world.M.stop_window_switches(), true)
			local heard = 0
			helpers.assert_eq(world.M.when_window_switches_settled(function() heard = heard + 1 end), true)
			helpers.assert_eq(heard, 1)
			helpers.assert_eq(world.M.when_window_switches_settled(function() error("x") end), true)
			helpers.assert_eq(world.M.when_window_switches_settled(1), false)
		end)
	end)

	helpers.it("creates the owners at the first request before any init", function()
		with_owners({ no_init = true }, function(world, s)
			helpers.assert_eq(world.M.run_window_switch("tap_3"), "started")
			helpers.assert_eq(world.M.run_program("tap_3"), "started")
			helpers.assert_eq(called(s.windows), { "run" })
			helpers.assert_eq(called(s.programs), { "run" })
		end)
	end)

	helpers.it("starts the bound switch and relays the owner's answers", function()
		with_owners({}, function(world, s)
			local done = function() end
			helpers.assert_eq(world.M.run_window_switch("tap_3", done), "started")
			helpers.assert_eq(s.windows.done, done)
			helpers.assert_eq(world.M.execute_action("alt_tab_monitor", "tap_4"), true)
			helpers.assert_eq(s.windows.calls[2], { "run", "tap_4" })
			world.M.execute_action("run_program", "tap_5")
			helpers.assert_eq(s.programs.calls[#s.programs.calls], { "run", "tap_5" })
			helpers.assert_eq(world.M.set_window_switch_paused(true), true)
			s.windows.refuses = true
			helpers.assert_eq(world.M.set_window_switch_paused(true), false)
			helpers.assert_eq(world.M.stop_window_switches(), false)
			s.windows.pending = true
			helpers.assert_eq(world.M.window_switches_pending(), true)
			local listener = function() end
			helpers.assert_eq(world.M.when_window_switches_settled(listener), true)
			helpers.assert_eq(s.windows.settle, listener)
		end)
	end)

	helpers.it("withdraws a pending switch before a binding changes, or refuses the change", function()
		with_owners({}, function(world, s)
			s.windows.pending = true
			helpers.assert_eq(world.M.set_action("tap_3", "enter"), false, "not withdrawn")
			s.windows.invalidates = true
			helpers.assert_eq(world.M.set_action("tap_3", "enter"), false, "still pending")
			s.windows.withdraws = true
			helpers.assert_eq(world.M.set_action("tap_3", "enter"), true)
			helpers.assert_eq(world.M.get_action("tap_3"), "enter")
		end)
	end)
end)
