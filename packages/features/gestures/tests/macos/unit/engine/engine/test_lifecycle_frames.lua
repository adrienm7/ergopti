--- tests/unit/gestures/engine/engine/test_lifecycle_frames.lua

--- ==============================================================================
--- MODULE: Gesture Touch Frames
--- DESCRIPTION:
--- What one raw touch frame does between the trackpad and the engine: which
--- frames are ignored, what is logged once, how the capture stamp is passed on
--- and what a failed frame triggers.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.unit.gestures.engine.engine.lifecycle_harness")

local function finger(x, y) return { absoluteVector = { position = { x = x, y = y } } } end

local function started(scenario)
	H.run({}, function(gestures, ctx)
		helpers.assert_eq(gestures.start(), true)
		scenario(gestures, ctx)
	end)
end

local function counts() return require("gestures.engine.frame_evidence").counts() end





-- ============================
-- ============================
-- ======= 1/ Admission =======
-- ============================
-- ============================

helpers.describe("touch frame admission", function()
	helpers.it("hands the touches and their capture stamp to the engine", function()
		started(function(_, ctx)
			local touches = { finger(1, 2) }
			H.frame(ctx, 42, touches, 12.5)
			helpers.assert_eq(#ctx.frames, 1)
			helpers.assert_true(ctx.frames[1].touches == touches)
			helpers.assert_eq(ctx.frames[1].stamp, 12.5)
			helpers.assert_eq(counts().stamped, 1)
			helpers.assert_eq(counts().unstamped, 0)
			helpers.assert_eq(H.traced(ctx, "engine.emergency_reset"), 0)
		end)
	end)

	helpers.it("ignores frames while suspended and while switched off", function()
		started(function(gestures, ctx)
			gestures.suspend()
			H.frame(ctx, 42, { finger(1, 2) }, 1)
			helpers.assert_eq(#ctx.frames, 0)
			gestures.resume()
			H.frame(ctx, 42, { finger(1, 2) }, 2)
			helpers.assert_eq(#ctx.frames, 1)
		end)
	end)

	helpers.it("ignores a frame of a watcher that has been replaced", function()
		started(function(_, ctx)
			local old = ctx.callbacks[42]
			ctx.wakes[1].callback(11)
			old(nil, { finger(1, 2) }, 1, nil)
			helpers.assert_eq(#ctx.frames, 0)
			H.frame(ctx, 42, { finger(1, 2) }, 2)
			helpers.assert_eq(#ctx.frames, 1)
		end)
	end)

	helpers.it("ignores a frame whose token is no longer the watcher's", function()
		started(function(_, ctx)
			_G.ERGOPTI_TOUCH_WATCHER_TOKENS[42] = { committed = true }
			H.frame(ctx, 42, { finger(1, 2) }, 1)
			helpers.assert_eq(#ctx.frames, 0)
		end)
	end)

	helpers.it("ignores a frame once the feature is switched off behind a kept watcher", function()
		started(function(gestures, ctx)
			ctx.ctl.watcher_stop = "stuck"
			helpers.assert_eq(gestures.stop(), false)
			helpers.assert_eq(gestures.is_enabled(), false)
			H.frame(ctx, 42, { finger(1, 2) }, 1)
			helpers.assert_eq(#ctx.frames, 0)
		end)
	end)

	helpers.it("resets the scroll blocker after a frame the engine could not take", function()
		started(function(_, ctx)
			ctx.ctl.process = "throw"
			H.frame(ctx, 42, { finger(1, 2) }, 1)
			helpers.assert_eq(H.traced(ctx, "engine.emergency_reset"), 1)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ What Is Logged =======
-- =================================
-- =================================

helpers.describe("first frame and touch sessions", function()
	helpers.it("announces the first frame that has a finger, with its position", function()
		started(function(_, ctx)
			H.frame(ctx, 42, {}, 1)
			H.frame(ctx, 42, nil, 2)
			helpers.assert_eq(_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME, false)
			H.frame(ctx, 42, { finger(3, 4), finger(8, 9) }, 3)
			helpers.assert_eq(_G.ERGOPTI_GESTURES_RECEIVED_FIRST_FRAME, true)
			H.frame(ctx, 42, { finger(5, 6) }, 4)
			helpers.assert_eq(H.logged(ctx, "success",
				"FIRST RAW TOUCH FRAME received! device=42, frame#=3, touches=2, first_pos=(3.0,4.0)."), 1)
			helpers.assert_eq(H.logged(ctx, "success", "FIRST RAW TOUCH FRAME"), 1)
		end)
	end)

	for _, case in ipairs({ { "a touch without position", { {} } }, { "a false touch", { false } } }) do
		helpers.it("announces " .. case[1] .. " as unplaced", function()
			started(function(_, ctx)
				H.frame(ctx, 42, case[2], 1)
				helpers.assert_eq(H.logged(ctx, "success", "first_pos=(-1.0,-1.0)"), 1)
			end)
		end)
	end

	helpers.it("logs one line per touch session, with the frame number", function()
		started(function(_, ctx)
			H.frame(ctx, 42, { finger(1, 1), finger(2, 2) }, 1)
			H.frame(ctx, 42, { finger(1, 1) }, 2)
			helpers.assert_eq(H.logged(ctx, "debug", "Touch session started"), 1)
			helpers.assert_eq(H.logged(ctx, "debug", "Touch session started on device=42 (frame 1, touches=2)."), 1)
			H.frame(ctx, 42, {}, 3)
			H.frame(ctx, 42, { finger(1, 1) }, 4)
			helpers.assert_eq(H.logged(ctx, "debug", "(frame 4, touches=1)."), 1)
			H.frame(ctx, 42, nil, 5)
			H.frame(ctx, 42, { finger(1, 1) }, 6)
			helpers.assert_eq(H.logged(ctx, "debug", "(frame 6, touches=1)."), 1)
		end)
	end)

	for _, case in ipairs({ { "no stamp", nil, "nil" }, { "a NaN stamp", 0 / 0, "nan" },
		{ "a text stamp", "late", "late" } }) do
		helpers.it("times a frame with " .. case[1] .. " at delivery and says so once", function()
			started(function(_, ctx)
				H.frame(ctx, 42, { finger(1, 1) }, case[2])
				H.frame(ctx, 42, { finger(1, 1) }, case[2])
				helpers.assert_eq(#ctx.frames, 2)
				helpers.assert_eq(ctx.frames[1].stamp, false)
				helpers.assert_eq(counts().unstamped, 2)
				local expected = "Touch frame from device=42 has no capture timestamp ("
				helpers.assert_eq(H.logged(ctx, "error", expected), 1)
				if case[3] ~= "nan" then
					helpers.assert_eq(H.logged(ctx, "error", expected .. case[3]
						.. "); gesture timing uses delivery time."), 1)
				end
			end)
		end)
	end
end)
