--- tests/unit/platform/input/keyboard_hook/dispatch/test_one_shot_lease.lua

--- ==============================================================================
--- MODULE: A One-Shot Shift Armed By A Key Combination
--- DESCRIPTION:
--- A combination may arm Shift for the next key. The right to arm lives only
--- inside its own action callback, on the genuine press that caused it, and the
--- arm holds only while that keyboard, that engine and the output stay the same.
--- An arm withdrawn before use costs nothing; one withdrawn while its key is
--- being written ends the capture, and the engine is let go only when nothing it
--- owned is still down.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local KEY_A, KEY_S, SHIFT = 30, 31, 42
local ARM = "one_shot_shift"
local HOLD, LIFT = { code = SHIFT, value = 1, holder = "shot" }, { code = SHIFT, value = 0, holder = "shot" }

--- Runs a combination on A whose action arms Shift.
--- @param options table { tap?, on_tap?, frame?, answers?, fields?, keyboards?, before?, next_key? }
---   `next_key(session, code, value)` answers the engine for the keys after A.
--- @param body function (session, engine)
local function combination(options, body)
	local session
	local released = {}
	local answers = options.answers or {}
	answers.release_all = answers.release_all or function() return released end
	answers.process = function(_, code, value)
		if code ~= KEY_A then return options.next_key and options.next_key(session, code, value) or nil end
		if value ~= 1 then return {} end
		local frame = Engines.step(nil, {}, { fresh = false, run = function(callback) return callback(ARM, "pair") end })
		for name, field in pairs(options.frame or {}) do frame[name] = field end
		frame.owned = true
		return {}, options.tap or ARM, "pair", frame
	end
	local engine = Engines.new(answers, options.fields)
	Dispatch.session({ engine = engine, keyboards = options.keyboards, before = function(s)
		session = s
		if options.before then options.before(s) end
	end, on_tap = function(...)
		if options.on_tap then return options.on_tap(session, ...) end
		return ARM
	end }, function(s)
		s.type({ KEY_A, 1, 5000 })
		body(s, engine)
	end)
end

--- Whether Shift is armed, by the hook's own refusal of a second arm.
local function armed(s)
	local accepted, reason = s.hook.arm_action_one_shot()
	return not accepted and reason:find("already", 1, true) ~= nil
end

helpers.describe("one-shot lease: arming", function()
	helpers.it("arms at the time of the press that caused it", function()
		combination({}, function(s)
			assert_eq(s.armed.at_ms, 5)
			assert_eq({ s.armed.current(), armed(s), s.hook.isRunning() }, { true, true, true })
			assert_eq(s.hook.capture_input_owner(), nil, "no right to arm outlives the callback")
		end)
	end)

	helpers.it("arms from a press the hook buffered, inside an ordered journal", function()
		local engine = Engines.buffering(KEY_A, function(token)
			local step = Engines.step(token, {}, { tap = ARM, run = function(callback) return callback(ARM, "pair") end })
			return {}, nil, nil, Engines.journal({ step })
		end)
		Dispatch.session({ engine = engine, on_tap = function() return ARM end }, function(s)
			s.type({ KEY_A, 1, 5000 })
			assert_eq({ s.armed and s.armed.at_ms, s.hook.isRunning() }, { 5, true })
		end)
	end)

	helpers.it("arms nothing for another answer, action or tap", function()
		local cases = {
			["the action refuses"] = { on_tap = function() return nil end },
			["the action asks for another"] = { on_tap = function() return "copy" end },
			["the action fails"] = { on_tap = function() error("action died") end },
			["the frame runs another action"] = { frame = { run = function(callback) return callback("copy", "pair") end } },
			["the frame fails"] = { frame = { run = function() error("engine fault") end } },
			["the tap is another"] = { tap = "copy", frame = { run = function(callback) return callback(ARM, "pair") end } },
		}
		for name, case in pairs(cases) do
			combination(case, function(s)
				assert_eq(s.armed, nil, name)
				assert_eq({ s.hook.isRunning(), armed(s) }, { true, false }, name)
			end)
		end
	end)

	helpers.it("gives the right to arm to that action alone", function()
		for tap, granted in pairs({ [ARM] = true, copy = false }) do
			local lease
			combination({ tap = tap, on_tap = function(s) lease = s.hook.capture_input_owner(); return tap end }, function() end)
			assert_eq(lease ~= nil, granted, tap)
		end
	end)

	helpers.it("gives no right for a press whose origin is unproved", function()
		local function altered(field, value)
			return function(s)
				s.on.reader.event_view = function(base, receipt) local view = base(receipt); view[field] = value; return view end
			end
		end
		local cases = { source = altered("source", "/dev/x"), origin = altered("origin", "replay"),
			receipt = function(s) s.on.reader.event_view = function() return nil end end,
			issuer = function(s) s.on.issuer.capture_input_owner = function() return nil end end }
		for name, before in pairs(cases) do
			combination({ before = before }, function(s) assert_eq(s.armed, nil, name) end)
		end
	end)

	helpers.it("arms nothing when the lease is not granted or went stale", function()
		combination({ before = function(s) s.on.issuer.capture_input_guard = function() return nil end end }, function(s)
			assert_eq(s.armed, nil)
		end)
		combination({ before = function(s) s.on.issuer.capture_input_guard = function() return function() return false end end end }, function(s)
			assert_eq(s.armed, nil, "a guard that already refuses")
		end)
		combination({ before = function(s) s.on.issuer.arm_one_shot = function() return false end end }, function(s)
			assert_eq(armed(s), false)
		end)
	end)
end)

helpers.describe("one-shot lease: withdrawn before use", function()
	helpers.it("is cleared by a key of another keyboard, which is typed as itself", function()
		combination({ keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, KEY_S, 1 })
			s.hook.pump()
			assert_eq({ s.cleared, s.wire, s.hook.isRunning(), armed(s) }, { 1, { "31:1" }, true, false })
		end)
	end)

	helpers.it("is cleared once its guard refuses, and kept while it agrees", function()
		local allowed = true
		combination({ before = function(s) s.on.issuer.capture_input_guard = function() return function() return allowed end end end }, function(s)
			s.type({ KEY_S, 1 })
			assert_eq({ s.cleared, armed(s) }, { nil, true })
			allowed = false
			s.type({ KEY_S, 0 })
			assert_eq({ s.cleared, armed(s), s.wire }, { 1, false, { "31:1", "31:0" } })
		end)
	end)

	helpers.it("is forgotten without being cleared once it expired", function()
		combination({}, function(s)
			s.owner_state = nil
			s.type({ KEY_S, 1 })
			assert_eq({ s.cleared, armed(s), s.wire }, { nil, false, { "31:1" } })
		end)
	end)
end)

helpers.describe("one-shot lease: spent, then a key of another keyboard", function()
	helpers.it("ends the capture without telling the engine that time passed", function()
		combination({ keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s, engine)
			s.owner_state = "consumed"
			local ticks = Engines.count(engine, "tick")
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, KEY_S, 1 })
			s.hook.pump()
			assert_eq({ s.hook.isRunning(), Engines.count(engine, "tick") - ticks }, { false, 0 })
		end)
	end)
end)

helpers.describe("one-shot lease: spent by the next key", function()
	--- The engine's answer to S: Shift around it, consuming the arm.
	local function spending(after)
		return function(s, code, value)
			if code ~= KEY_S or value ~= 1 then return {} end
			s.owner_state = "consumed"
			if after then after(s) end
			return { HOLD, { code = KEY_S, value = 1, holder = "shot" }, LIFT }
		end
	end

	helpers.it("writes the shifted key and is over when the engine says so", function()
		combination({ next_key = spending() }, function(s)
			s.on_wire = function(code, value) if code == SHIFT and value == 0 then s.owner_state = nil end end
			s.type({ KEY_S, 1 })
			assert_eq(s.wire, { "42:1", "31:1", "42:0" })
			assert_eq({ s.hook.isRunning(), armed(s) }, { true, false })
		end)
	end)

	helpers.it("ends the capture when its guard refuses while the key is being written", function()
		for _, place in ipairs({ "decision", "first key" }) do
			local allowed = true
			combination({ next_key = spending(function() if place == "decision" then allowed = false end end), before = function(s)
				s.on.issuer.capture_input_guard = function() return function() return allowed end end
			end }, function(s, engine)
				s.on_wire = function() if place == "first key" then allowed = false end end
				local closed = Engines.count(engine, "end_delivery")
				s.type({ KEY_S, 1 })
				assert_eq(s.hook.isRunning(), false, place)
				assert_eq(s.wire, place == "decision" and {} or { "42:1", "42:0" }, place .. ": Shift does not stay down")
				assert_eq(Engines.count(engine, "end_delivery") - closed, place == "decision" and 0 or 1, place)
			end)
		end
	end)

	helpers.it("still writes a release once the guard refuses", function()
		local allowed = true
		combination({ next_key = function(s, code, value)
			if code ~= KEY_S or value ~= 1 then return {} end
			s.owner_state = "consumed"
			return { { code = KEY_S, value = 1, physical = true }, { tap = "copy" }, { code = KEY_S, value = 0, physical = true } }
		end, on_tap = function(_, action)
			if action == "copy" then allowed = false end
			return ARM
		end, before = function(s) s.on.issuer.capture_input_guard = function() return function() return allowed end end end }, function(s)
			s.type({ KEY_S, 1 })
			assert_eq({ s.wire[1], s.wire[2], #s.wire }, { "31:1", "31:0", 2 })
		end)
	end)
end)

helpers.describe("one-shot lease: letting the engine go afterwards", function()
	--- Withdraws a consumed arm after `alter`, then uninstalls the engine.
	local function uninstalled(alter)
		local allowed, result = true, nil
		local function other() return {} end
		combination({ fields = { configure = other, set_tap_holds_enabled = other, take_custody = other }, next_key = function(s)
			s.owner_state, allowed = "consumed", false
			return {}
		end, before = function(s) s.on.issuer.capture_input_guard = function() return function() return allowed end end end }, function(s, engine)
			if alter then alter(s, engine) end
			s.type({ KEY_S, 1 })
			assert_eq(s.hook.isRunning(), false)
			result = { s.hook.set_remapper(nil), Engines.count(engine, "ack_retirement") > 0 }
		end)
		return result
	end

	helpers.it("settles what an unchanged engine held", function()
		assert_eq(uninstalled(), { true, true })
	end)

	helpers.it("settles nothing for an engine or a hook whose ports changed", function()
		for _, name in ipairs({ "process", "tick", "activity", "activate", "begin_delivery", "end_delivery", "output_holder",
			"configure", "set_tap_holds_enabled", "take_custody" }) do
			assert_eq(uninstalled(function(_, engine)
				local original = engine[name]
				engine[name] = function(...) return original(...) end
			end), { false, false }, name)
		end
	end)
end)
