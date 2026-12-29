--- tests/unit/gestures/engine/engine/test_reading_lifecycle.lua

--- ==============================================================================
--- MODULE: A Reader Lost, Refused or Owned Elsewhere
--- DESCRIPTION:
--- A returned touchpad is announced once and no longer looked for, a lost one
--- is listed at its interval only, a reader whose close failed is left alone
--- until a retry succeeds, and another owner of the settings holds both the
--- start and the stop.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local FINDER = "gestures.adapters.touchpad_finder"
local READER = "platform.input.evdev_reader"
local DECODER = "gestures.engine.mt_decoder"
local DETECTOR = "gestures.engine.tap_detector"
local OWNER = "settings.engine.preferences.program_binding_transaction"
local RESCAN_SEC = require("core.timing.engine.timings").sec("gestures", "touchpad_rescan_ms")

--- A recorded touchpad, reader and decoder around a fresh manager.
--- @param overrides table Fields replacing the model's defaults.
--- @param body function(world, state)
local function with_pad(overrides, body)
	local state = { opens = 0, closes = 0, drains = 0, lists = 0, status = "ok", clock = 100,
		pad = { path = "/dev/input/event9", name = "Pad", max_fingers = 5 }, resolution = { 12, 14 } }
	for name, value in pairs(overrides or {}) do state[name] = value end
	local reader = {
		TOUCHPAD = "touchpad",
		open = function() state.opens = state.opens + 1; return true end,
		close = function()
			state.closes = state.closes + 1
			if state.close_refusal then return false, state.close_refusal end
			return true
		end,
		drain = function() state.drains = state.drains + 1; return 0, state.status end,
	}
	if state.reader_without_close then reader.close = nil end
	reader.abs_info = state.abs_info
	local late = {
		[FINDER] = {
			find = function() return state.pad end,
			list = function() state.lists = state.lists + 1; return { state.pad } end,
			read_resolution = function() return state.resolution[1], state.resolution[2] end,
			read_axes = function() return "axes" end,
		},
		[READER] = reader,
		[DECODER] = { new = function(options)
			state.units = options.units_per_mm
			return { feed = function() end, resync = function() return true end,
				live = function() end, touching = function() return false end }
		end },
		[DETECTOR] = { units_per_mm = function()
			return state.fallback and state.fallback[1], state.fallback and state.fallback[2]
		end },
	}
	World.run({ late = late, init = { now_sec = function() return state.clock end } }, function(world)
		body(world, state)
	end)
end

helpers.describe("reading: a pad that came back", function()
	helpers.it("announces it once and stops looking for it", function()
		with_pad(nil, function(world, state)
			helpers.assert_true(world.M.enable())
			helpers.assert_true(world.M.start_reading())
			state.status = "closed"
			world.M.pump()
			state.status = "ok"
			state.clock = state.clock + RESCAN_SEC
			world.M.pump()
			helpers.assert_true(world.M.is_reading(), "found again")
			helpers.assert_true(world.M.stop_reading())
			state.clock = state.clock + RESCAN_SEC
			world.M.pump()
			helpers.assert_eq(world.M.is_reading(), false, "a stop the user asked for stays")
			helpers.assert_true(world.M.start_reading())
			helpers.assert_eq(World.count(world, "info", "A touchpad is back"), 1)
		end)
	end)

	helpers.it("lists the devices once per interval", function()
		with_pad(nil, function(world, state)
			helpers.assert_true(world.M.enable())
			helpers.assert_true(world.M.start_reading())
			state.status = "fatal"
			world.M.pump()
			state.pad = nil
			state.clock = state.clock + RESCAN_SEC
			world.M.pump()
			world.M.pump()
			helpers.assert_eq(state.lists, 1)
			state.clock = state.clock + RESCAN_SEC
			world.M.pump()
			helpers.assert_eq(state.lists, 2)
		end)
	end)
end)

helpers.describe("reading: a close that failed", function()
	helpers.it("drains nothing until a retry closes the reader", function()
		with_pad({ close_refusal = "busy" }, function(world, state)
			helpers.assert_true(world.M.start_reading())
			helpers.assert_eq(world.M.stop_reading(), false)
			helpers.assert_eq(world.M.pump(), 0)
			helpers.assert_eq(state.drains, 0)
			state.close_refusal = nil
			helpers.assert_true(world.M.stop_reading())
			helpers.assert_true(world.M.start_reading(), "the refusal is forgotten")
			helpers.assert_eq(state.opens, 2)
		end)
	end)

	helpers.it("says that a reader without a close cannot be stopped", function()
		with_pad({ reader_without_close = true }, function(world)
			helpers.assert_true(world.M.start_reading())
			helpers.assert_eq(world.M.stop_reading(), false)
			helpers.assert_eq(World.count(world, "error",
				"Touchpad stop is not acknowledged: reader close is unavailable."), 1)
		end)
	end)

	helpers.it("closes nothing when nothing is read", function()
		with_pad(nil, function(world, state)
			helpers.assert_true(world.M.stop_reading())
			helpers.assert_eq(state.closes, 0)
		end)
	end)
end)

helpers.describe("reading: another owner of the settings", function()
	helpers.it("holds the start and the stop until it is done", function()
		with_pad(nil, function(world, state)
			local pending = true
			package.loaded[OWNER] = { pending = function() return pending end, owns = function() return false end }
			helpers.assert_eq(world.M.start_reading(), false)
			helpers.assert_eq(state.opens, 0)
			helpers.assert_eq(world.M.set_mode("swipe_3_up", "incremental"), false)
			pending = false
			helpers.assert_true(world.M.start_reading())
			pending = true
			helpers.assert_eq(world.M.stop_reading(), false)
			helpers.assert_eq(state.closes, 0)
			helpers.assert_true(world.M.is_reading())
		end)
	end)
end)

helpers.describe("reading: what a pad cannot answer", function()
	for _, case in ipairs({ { "one axis of resolution", { 12 }, { 30, 31 }, { x = 30, y = 31 }, 0 },
		{ "one axis of size", {}, { 30 }, nil, 1 } }) do
		helpers.it("does not measure millimeters from " .. case[1], function()
			with_pad({ resolution = case[2], fallback = case[3] }, function(world, state)
				helpers.assert_true(world.M.start_reading())
				helpers.assert_eq(state.units, case[4])
				helpers.assert_eq(World.count(world, "warn", "reports no MT axes"), case[5])
				helpers.assert_eq(World.count(world, "warn", "reports no resolution"), 1)
			end)
		end)
	end

	helpers.it("reads a pad whose registers it can only half query", function()
		with_pad({ abs_info = function() return { maximum = 1, value = 0 } end }, function(world)
			helpers.assert_true(world.M.start_reading())
			helpers.assert_eq(World.count(world, "warn", "the reader cannot query multitouch registers"), 1)
		end)
	end)

	helpers.it("swipes once with a scale on one axis only", function()
		World.run({ late = { [READER] = { TOUCHPAD = "touchpad",
			drain = function(callback) callback({ type = 3, code = 0 }); return 1, "ok" end } } }, function(world)
			world.M._test_begin_reading({ feed = function() return { fingers = 3, direction = "up" } end }, 10, nil)
			helpers.assert_true(world.M.set_action("swipe_3_up", "ctrl_a"))
			helpers.assert_true(world.M.enable())
			helpers.assert_eq(world.M.pump(), 1)
			helpers.assert_eq(#world.pressed, 1)
		end)
	end)

	helpers.it("answers no event while the reader module cannot load", function()
		World.run({}, function(world)
			world.M._test_begin_reading({ feed = function() end })
			local loaded, preload = package.loaded[READER], package.preload[READER]
			package.loaded[READER] = nil
			package.preload[READER] = function() error("not installed", 0) end
			local ok, drained = pcall(world.M.pump)
			package.preload[READER], package.loaded[READER] = preload, loaded
			helpers.assert_eq({ ok, drained }, { true, 0 })
		end)
	end)

	helpers.it("names an unnamed reader when it is lost", function()
		World.run({ late = { [READER] = { TOUCHPAD = "touchpad", close = function() return true end,
			drain = function() return 0, "closed" end } } }, function(world)
			world.M._test_begin_reading({ feed = function() end })
			world.M.pump()
			helpers.assert_eq(World.count(world, "warn", "Touchpad the touchpad lost (drain closed)"), 1)
		end)
	end)
end)
