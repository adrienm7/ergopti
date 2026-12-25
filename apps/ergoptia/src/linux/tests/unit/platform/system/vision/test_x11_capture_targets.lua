--- tests/unit/platform/system/vision/test_x11_capture_targets.lua

--- ==============================================================================
--- MODULE: What Part Of The Screen A Capture Reads
--- DESCRIPTION:
--- A window, a part of it that never reaches outside it, the whole screen or a
--- rectangle: the rectangle asked of the transport and the frame the image
--- carries, and what an impossible target becomes. The connection is opened
--- when a capture needs it and closed once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.system_session")

local ROOT, WINDOW = 1, 4242

local function gray(red) return red end

--- A transport over one 40 by 20 window at (100, 50) of a 640 by 480 screen.
--- @return table transport Its calls are counted in transport.seen.
local function transport()
	local seen = { connects = 0, disconnects = 0, reads = {}, asked = 0 }
	return {
		seen = seen,
		connect = function() seen.connects = seen.connects + 1; return not seen.refuses end,
		disconnect = function() seen.disconnects = seen.disconnects + 1; if seen.raises then error("already closed") end end,
		healthy = function() return not seen.broken end,
		root = function() return ROOT end,
		geometry = function(window)
			seen.asked = seen.asked + 1
			if window == ROOT and not seen.no_root then return 0, 0, 640, 480 end
			if window == WINDOW then return 100, 50, 40, 20 end
			return nil
		end,
		image = function(drawable, x, y, width, height)
			seen.reads[#seen.reads + 1] = { drawable, x, y, width, height }
			if seen.refusal then return nil, seen.refusal end
			return { "pixels" }
		end,
	}
end

--- Binds a private capture module to a new transport.
--- @return table Capture, table seen, table log
local function bound()
	local Capture, log = Session.load_with_log("platform.system.vision.x11_capture")
	local double = transport()
	helpers.assert_eq(Capture.bind(double), true)
	return Capture, double.seen, log
end

helpers.describe("capture targets: what is read", function()
	helpers.it("reads each target from its drawable and says where it stood", function()
		local part = function(x, y, width, height) return { window = tostring(WINDOW), part = { x = x, y = y, width = width, height = height } } end
		local cases = {
			{ { window = WINDOW }, { WINDOW, 0, 0, 40, 20 }, { 100, 50 }, "a window" },
			{ part(5, 6, 10, 4), { WINDOW, 5, 6, 10, 4 }, { 105, 56 }, "a part inside the window" },
			{ part(-3, -2, 10, 8), { WINDOW, 0, 0, 7, 6 }, { 100, 50 }, "a part that starts before the window" },
			{ part(35, 15, 10, 10), { WINDOW, 35, 15, 5, 5 }, { 135, 65 }, "a part that ends after the window" },
			{ part(39, 19, 1, 1), { WINDOW, 39, 19, 1, 1 }, { 139, 69 }, "the window's last pixel" },
			{ { root = true }, { ROOT, 0, 0, 640, 480 }, { 0, 0 }, "the whole screen" },
			{ { rect = { x = 7, y = 8, width = 9, height = 10 } }, { ROOT, 7, 8, 9, 10 }, { 7, 8 }, "a rectangle of the screen" },
		}
		for _, case in ipairs(cases) do
			local Capture, seen = bound()
			local image, reason = Capture.capture(case[1], gray)
			local _, _, _, width, height = unpack(case[2])
			helpers.assert_nil(reason, case[4])
			helpers.assert_eq(seen.reads, { case[2] }, case[4])
			helpers.assert_eq(image, { width = width, height = height, pixels = { "pixels" }, scale = 1,
				frame = { x = case[3][1], y = case[3][2], width = width, height = height } }, case[4])
		end
	end)

	helpers.it("reads nothing for a target that is empty or gone", function()
		local cases = {
			{ { window = WINDOW, part = { x = 40, y = 0, width = 5, height = 5 } }, "capture_empty" },
			{ { window = WINDOW, part = { x = 0, y = 20, width = 5, height = 5 } }, "capture_empty" },
			{ { rect = { x = 0, y = 0, width = 0, height = 5 } }, "capture_empty" },
			{ { rect = { x = 0, y = 0, width = 5, height = 0 } }, "capture_empty" },
			{ { window = 9 }, "no_foreground_window" }, { { window = 0 }, "no_foreground_window" },
			{ { window = "0" }, "no_foreground_window" }, { { window = "none" }, "no_foreground_window" },
		}
		for index, case in ipairs(cases) do
			local Capture, seen = bound()
			helpers.assert_eq({ Capture.capture(case[1], gray) }, { nil, case[2] }, "target " .. index)
			helpers.assert_eq(#seen.reads, 0, "target " .. index)
			local id = case[1].window and tonumber(case[1].window)
			helpers.assert_eq(seen.asked, id and id ~= 0 and 1 or 0, "the server is asked about a window only, target " .. index)
		end
		local Capture, seen = bound()
		seen.no_root = true
		helpers.assert_eq({ Capture.capture({ root = true }, gray) }, { nil, "capture_unavailable" }, "a server that lost its root")
		seen.refusal = "capture_refused"
		helpers.assert_eq({ Capture.capture({ window = WINDOW }, gray) }, { nil, "capture_refused" }, "the transport's own reason")
	end)

	helpers.it("answers a window's frame, or why there is none", function()
		local Capture, seen = bound()
		helpers.assert_eq(Capture.window_frame(tostring(WINDOW)), { x = 100, y = 50, width = 40, height = 20 })
		for _, window in ipairs({ 0, "0", 9, "none" }) do
			local asked = seen.asked
			helpers.assert_eq({ Capture.window_frame(window) }, { nil, "no_foreground_window" }, "window " .. window)
			helpers.assert_eq(seen.asked - asked, window == 9 and 1 or 0, "window " .. window)
		end
		helpers.assert_eq({ Capture.window_frame(nil) }, { nil, "no_foreground_window" }, "no window has the focus")
	end)

	helpers.it("needs a target and the shared rounding", function()
		local Capture = bound()
		for expected, call in pairs({
			["a capture needs a window or a rectangle"] = function() Capture.capture(nil, gray) end,
			["a capture needs the shared gray rounding"] = function() Capture.capture({ window = WINDOW }) end,
		}) do
			helpers.assert_contains(tostring(helpers.assert_throws(call, expected)), expected)
		end
		local refusal = helpers.assert_throws(function() Capture.capture({}, gray) end, "a target that names nothing")
		helpers.assert_contains(tostring(refusal), "a capture needs a window or a rectangle")
	end)
end)

helpers.describe("capture targets: the connection", function()
	helpers.it("opens at the first capture, is logged, and is closed once", function()
		local Capture, seen, log = bound()
		helpers.assert_eq(Capture.has_transport(), true)
		Capture.close()
		helpers.assert_eq({ seen.connects, seen.disconnects, #log }, { 0, 0, 0 }, "nothing was open")
		Capture.capture({ window = WINDOW }, gray)
		Capture.window_frame(WINDOW)
		helpers.assert_eq({ seen.connects, log.levels(), log[1].tag }, { 1, "success", "platform.system.vision.x11_capture" })
		Capture.close()
		Capture.close()
		helpers.assert_eq({ seen.disconnects, log.levels() }, { 1, "success,info" })
		Capture.capture({ window = WINDOW }, gray)
		helpers.assert_eq(seen.connects, 2, "the next capture connects again")
	end)

	helpers.it("replaces a broken connection even when closing it fails", function()
		local Capture, seen = bound()
		Capture.capture({ window = WINDOW }, gray)
		seen.broken, seen.raises = true, true
		helpers.assert_true(Capture.capture({ window = WINDOW }, gray) ~= nil)
		helpers.assert_eq({ seen.connects, seen.disconnects }, { 2, 1 })
		seen.refuses = true
		helpers.assert_eq({ Capture.capture({ window = WINDOW }, gray) }, { nil, "capture_unavailable" })
		seen.broken, seen.refuses = false, false
		Capture.capture({ window = WINDOW }, gray)
		helpers.assert_eq(seen.connects, 4, "a refused connection is not kept")
		seen.raises = true
		Capture.close()
		helpers.assert_eq(seen.disconnects, 3, "a close that fails stops nothing")
	end)

	helpers.it("closes the connection of a transport it replaces", function()
		local Capture, first = bound()
		Capture.bind(transport())
		helpers.assert_eq(first.disconnects, 0, "it was never opened")
		Capture, first = bound()
		Capture.capture({ window = WINDOW }, gray)
		first.raises = true
		local second = transport()
		helpers.assert_eq(Capture.bind(second), true)
		helpers.assert_eq(first.disconnects, 1)
		Capture.capture({ window = WINDOW }, gray)
		helpers.assert_eq({ first.connects, second.seen.connects }, { 1, 1 }, "the new transport opens its own")
	end)

	helpers.it("has no transport before one is bound", function()
		local Capture = Session.load_with_log("platform.system.vision.x11_capture")
		helpers.assert_eq(Capture.has_transport(), false)
		Capture.close()
		helpers.assert_eq({ Capture.capture({ window = WINDOW }, gray) }, { nil, "capture_unavailable" })
		helpers.assert_eq({ Capture.window_frame(WINDOW) }, { nil, "capture_unavailable" })
	end)
end)
