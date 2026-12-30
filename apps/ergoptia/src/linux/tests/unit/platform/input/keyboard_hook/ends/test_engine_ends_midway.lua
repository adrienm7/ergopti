--- tests/unit/platform/input/keyboard_hook/ends/test_engine_ends_midway.lua

--- ==============================================================================
--- MODULE: An Engine That Leaves Or Ends In One Of Its Own Calls
--- DESCRIPTION:
--- The tap-hold engine may be taken out, or end the capture, while the hook asks
--- it something. What it hands back then is nobody's, no time passes for it any
--- more, and a key it had taken belongs to the hand from its next press on.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S, CTRL, BUTTON, WHEEL = 30, 31, 29, 0x110, 8
local DROPPED = { Dispatch.EV_SYN, 3, 0 }

--- Runs a session whose engine answers one port, once armed, by `ending(s)`
--- first; the port then returns `rows`.
local function ending_in(port, rows, ending, body)
	local session
	local engine = Engines.new({ [port] = function()
		if not session or not session.armed then return {} end
		session.armed = false
		ending(session)
		return rows
	end }, { has_combinations = false })
	Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE }, start = { onPointerEvent = true } }, function(s)
		session = s
		body(s, engine)
	end)
end

local function takes_engine_out(s) s.hook.set_remapper(nil) end

helpers.describe("keyboard hook: an engine taken out as it answers", function()
	helpers.it("releases nothing any more, and says so", function()
		ending_in("release_all", { { code = S, value = 0, holder = "h" } }, takes_engine_out, function(s)
			s.type({ A, 1 })
			local told = #s.physical
			s.armed = true
			assert_eq({ s.hook.release_remapped(), #s.physical - told }, { false, 0 })
		end)
	end)

	helpers.it("leaves the press it was answering to the hand", function()
		ending_in("process", { { code = S, value = 1, holder = "h" } }, takes_engine_out, function(s)
			s.armed = true
			s.type({ A, 1 }, { A, 0 })
			assert_eq({ s.wire, s.hook.isRunning() }, { { "30:1", "30:0" }, true })
		end)
	end)

	helpers.it("swallows the release of a press it had taken, and that release alone", function()
		for _, answering in ipairs({ "process", "tick" }) do
			local session, armed
			local function leave() if armed then armed = false; takes_engine_out(session) end end
			local engine = Engines.new({
				process = function() if answering == "process" then leave() end; return {} end,
				tick = function() if answering == "tick" then leave() end; return {} end,
			}, { has_combinations = false })
			Dispatch.session({ engine = engine }, function(s)
				session = s
				s.type({ A, 1 })
				armed = true
				s.type({ A, 0 })
				s.type({ A, 1 }, { A, 0 })
				assert_eq({ s.wire, s.hook.isRunning() }, { { "30:1", "30:0" }, true }, answering)
			end)
		end
	end)

	helpers.it("types nothing for the time that passed", function()
		ending_in("tick", { { code = S, value = 1, holder = "h" } }, takes_engine_out, function(s)
			s.type({ A, 1 })
			s.armed = true
			s.hook.pump()
			assert_eq(s.wire, { "30:1", "30:0" }, "only the hand's own key, lifted with the capture")
		end)
	end)

	helpers.it("asks no more for a keymap it was about to select", function()
		Dispatch.session(nil, function(s)
			local asked = 0
			s.on.layout.inverse_table = function(inverse_table, ...) s.hook.set_remapper(nil); return inverse_table(...) end
			s.hook.refresh_capture("qwerty", function() return true end, function() asked = asked + 1; return true end)
			assert_eq(asked, 0)
		end)
	end)
end)

helpers.describe("keyboard hook: a capture ended by the engine as the mouse moves", function()
	helpers.it("lets no more time pass for the engine", function()
		for _, event in ipairs({ { Dispatch.EV_KEY, BUTTON, 1 }, { Dispatch.EV_REL, WHEEL, 1 } }) do
			local at_end
			ending_in("activity", nil, function(s) at_end = Engines.count(s.engine, "tick"); s.hook.stop() end, function(s, engine)
				s.type({ A, 1 })
				s.engine, s.armed = engine, true
				s.mouse(event)
				assert_eq({ s.armed, s.hook.isRunning(), Engines.count(engine, "tick") }, { false, false, at_end }, "event " .. event[2])
			end)
		end
	end)
end)

helpers.describe("keyboard hook: an engine taken out as its capture ends", function()
	helpers.it("leaves the key it had taken to the next capture", function()
		local session
		local engine = Engines.new({ process = function(_, code) return code == A and {} or nil end }, { has_combinations = false })
		Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE }, start = { onPointerEvent = function()
			session.hook.set_remapper(nil)
		end } }, function(s)
			session = s
			s.type({ A, 1 })
			s.hook.stop()
			s.hook.start(s.start)
			s.type({ A, 1 }, { A, 0 })
			assert_eq(s.wire, { "30:1", "30:0" })
		end)
	end)

	helpers.it("names no keyboard for a key it still owed after an emergency", function()
		local sources = {}
		local engine = Engines.new({ release_all = function() return { { code = CTRL, value = 0, holder = "late" } } end }, { has_combinations = false })
		Dispatch.session({ engine = engine, start = { onPhysical = function(_, _, _, _, source) sources[#sources + 1] = source end } }, function(s)
			s.hook.emergency_stop("the output failed")
			sources = {}
			s.hook.release_remapped()
			for _, source in ipairs(sources) do assert_eq(source:find(Dispatch.KEYBOARD, 1, true), nil, source) end
			assert_eq(#sources > 0, true)
		end)
	end)
end)

helpers.describe("keyboard hook: a home row key that waits as an emergency ends the capture", function()
	helpers.it("is told once the home row is switched off, though events were lost", function()
		Dispatch.session({ start = { onDesync = function() error("no window", 0) end } }, function(s)
			s.hook.set_home_row(Dispatch.HOME_ROW)
			s.type({ A, 1 })
			s.keyboard(DROPPED)
			assert_eq({ s.hook.isRunning(), #s.physical }, { false, 0 })
			s.hook.set_home_row(nil)
			assert_eq({ s.first(s.physical), s.wire }, { { A }, {} })
		end)
	end)
end)
