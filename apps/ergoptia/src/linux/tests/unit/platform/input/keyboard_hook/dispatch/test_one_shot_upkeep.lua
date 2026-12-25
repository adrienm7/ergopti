--- tests/unit/platform/input/keyboard_hook/dispatch/test_one_shot_upkeep.lua

--- ==============================================================================
--- MODULE: What Keeps An Armed One-Shot Shift, And What Lets Its Engine Go
--- DESCRIPTION:
--- An armed Shift lasts only while every captured keyboard and mouse is the one it
--- was armed with and the virtual keyboard is at rest. Withdrawn once its key was
--- spent, its engine is let go only through the very ports it was installed with.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S, SHIFT, ARM = 30, 31, 42, "one_shot_shift"
local BROKER = "platform.input.modifier_broker"

local function lookalike(original) return function(...) return original(...) end end

--- Arms Shift from a combination on A, then runs `body(session, engine)`.
--- @param options table { next_key?(session), before?(session) }
local function armed(options, body)
	local session
	-- An engine answers the same rows until they are acknowledged.
	local held = {}
	local engine = Engines.new({ release_all = function() return held end, process = function(_, code, value)
		if code ~= A then return code == S and value == 1 and options.next_key and options.next_key(session) or nil end
		if value ~= 1 then return {} end
		local frame = Engines.step(nil, {}, { fresh = false, run = function(callback) return callback(ARM, "pair") end })
		frame.owned = true
		return {}, ARM, "pair", frame
	end })
	Dispatch.session({ engine = engine, start = { onClick = true }, on_tap = function() return ARM end, before = function(s)
		session = s
		if options.before then options.before(s) end
	end }, function(s)
		s.type({ A, 1, 5000 })
		assert(s.armed and s.armed.current(), "the combination arms Shift")
		body(s, engine)
	end)
end

--- Whether the arm still holds: for the engine, then for the next key.
local function holds(s)
	local current = s.armed.current()
	s.type({ S, 1 })
	return { current, s.cleared == nil, s.wire[#s.wire] }
end

helpers.describe("one-shot upkeep: the captured devices", function()
	--- Gives the reader leases whose observer and state a case can turn off.
	local function with_leases(s, slot, off)
		s.keyboards, s.pointers = { Dispatch.KEYBOARD, Dispatch.SECOND }, { Dispatch.MOUSE }
		local mine = {}
		s.on.reader.capture_source_owner = function(base, asked)
			local lease, observer = base(asked)
			if asked ~= slot then return lease, observer end
			if lease then mine[lease] = true end
			return lease, observer and function(...) return off.observer ~= true and observer(...) end
		end
		s.on.reader.source_owner_current = function(base, lease, ...)
			if mine[lease] and off.lease then return false end
			return base(lease, ...)
		end
		s.on.reader.reconcile_sources = nil
	end

	helpers.it("keep the arm while they are all there", function()
		armed({ before = function(s) with_leases(s, Dispatch.SECOND_SLOT, {}) end }, function(s)
			assert_eq(holds(s), { true, true, "31:1" })
		end)
	end)

	helpers.it("void it when another keyboard or the mouse is no longer the same", function()
		for _, case in ipairs({ { Dispatch.SECOND_SLOT, "observer" }, { Dispatch.SECOND_SLOT, "lease" }, { Dispatch.MOUSE_SLOT, "observer" } }) do
			local off = {}
			armed({ before = function(s) with_leases(s, case[1], off) end }, function(s)
				off[case[2]] = true
				assert_eq(holds(s), { false, false, "31:1" }, case[1] .. " " .. case[2])
			end)
		end
	end)
end)

helpers.describe("one-shot upkeep: the virtual keyboard", function()
	helpers.it("voids the arm while a key is lifted on it", function()
		armed({}, function(s)
			local broker = require(BROKER).for_channel(s.writer)
			local owner = {}
			assert(broker.edge(owner, SHIFT, 1, s.writer.emit).ok)
			assert_eq(s.armed.current(), true, "a held key is no obstacle")
			assert(broker.handoff(SHIFT, "suspended", s.writer.emit).ok)
			assert_eq(s.armed.current(), false)
			assert(broker.handoff(SHIFT, "restored", s.writer.emit).ok)
			assert_eq(s.armed.current(), true)
			assert(broker.edge(owner, SHIFT, 0, s.writer.emit).ok)
		end)
	end)
end)

helpers.describe("one-shot upkeep: another keymap or another mouse", function()
	--- Changes the keymap; whether it was applied, and whether it was loaded.
	local function refreshed(s)
		local loaded = false
		local applied = s.hook.refresh_capture("azerty", function()
			loaded, s.map = true, s.map + 1
			return s.hook.set_layout("azerty")
		end, function() return true end)
		return { applied, loaded }
	end

	helpers.it("clears the arm first, and does without the change when it cannot", function()
		armed({}, function(s)
			assert_eq({ refreshed(s), s.cleared, s.hook.isRunning() }, { { true, true }, 1, true })
			s.cleared = nil
			local _, reason = s.hook.arm_action_one_shot()
			assert_eq((reason or ""):find("already", 1, true), nil, "a new arm would not meet the old one")
			s.type({ S, 1 })
			assert_eq({ s.cleared, s.wire[#s.wire] }, { nil, "31:1" }, "the arm is not withdrawn twice")
		end)
		armed({}, function(s)
			s.on.issuer.clear_input_arm = function() return false end
			assert_eq({ refreshed(s), s.hook.isRunning() }, { { false, false }, true })
		end)
	end)

	helpers.it("ends the capture when the arm was spent already", function()
		armed({}, function(s)
			s.owner_state = "consumed"
			assert_eq({ refreshed(s), s.hook.isRunning() }, { { false, false }, false })
		end)
	end)

	helpers.it("clears the arm when a mouse comes, with a keyboard listed or not, and never for the same devices", function()
		for _, listed in ipairs({ true, false }) do
			armed({}, function(s)
				local keyboards = s.keyboards
				for _, came in ipairs({ false, true }) do
					s.keyboards, s.pointers = listed and keyboards or {}, came and { Dispatch.MOUSE } or {}
					for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end
					assert_eq({ s.cleared, s.hook.isRunning() }, { came and 1 or nil, true })
				end
			end)
		end
	end)
end)

helpers.describe("one-shot upkeep: letting the engine go", function()
	--- Withdraws an arm as its key is spent, `alter(session)` having run then,
	--- and removes the engine.
	--- @return table { engine removed, retirement acknowledged }
	local function removed(alter)
		local result
		local allowed, undo = true, nil
		armed({ before = function(s)
			s.on.issuer.capture_input_guard = function() return function() return allowed end end
		end, next_key = function(s)
			s.owner_state, allowed = "consumed", false
			undo = alter and alter(s)
			return {}
		end }, function(s, engine)
			s.type({ S, 1 })
			assert_eq(s.hook.isRunning(), false)
			result = { s.hook.set_remapper(nil), Engines.count(engine, "ack_retirement") > 0 }
			if undo then undo() end
		end)
		return result
	end

	--- Replaces one field, and returns how to put it back.
	local function replacing(owner, name)
		local original = owner[name]
		owner[name] = type(original) == "function" and lookalike(original) or setmetatable({}, { __index = original })
		return function() owner[name] = original end
	end

	helpers.it("is done through the ports it was installed with", function()
		assert_eq(removed(), { true, true })
	end)

	helpers.it("is refused once one of them was replaced", function()
		local cases = {
			["a port of the hook"] = function(s) return replacing(s.hook, "arm_one_shot") end,
			["a port of the writer"] = function(s) return replacing(s.writer, "transaction_emit") end,
			["a port of the output custody"] = function(s) return replacing(require(BROKER).for_channel(s.writer), "view") end,
			["the custody's directory"] = function() return replacing(require(BROKER), "for_channel") end,
			["the writer"] = function() return replacing(package.loaded, "platform.input.uinput_writer") end,
			["the custody module"] = function() return replacing(package.loaded, BROKER) end,
			["the hook"] = function() return replacing(package.loaded, "platform.input.keyboard_hook") end,
			["the reader"] = function() return replacing(package.loaded, "platform.input.evdev_reader") end,
		}
		for name, alter in pairs(cases) do
			assert_eq(removed(alter), { false, false }, name)
		end
	end)
end)
