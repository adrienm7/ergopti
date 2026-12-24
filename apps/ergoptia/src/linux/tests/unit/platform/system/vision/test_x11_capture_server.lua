--- tests/unit/platform/system/vision/test_x11_capture_server.lua

--- ==============================================================================
--- MODULE: Reading Pixels From An X Server
--- DESCRIPTION:
--- The capture's own libxcb transport over a scripted X server: which screen's
--- root it reads, how it turns the server's rows into gray pixels, what each
--- refusal of the server becomes, and that every reply it was given is
--- released.
--- ==============================================================================

-- Only LuaJIT, which the driver runs on, has the native calls this file models.
if not pcall(require, "ffi") then return end

local helpers = require("tests.helpers")
local Xcb = require("tests.support.platform.system_xcb")

local ROOT, OTHER_ROOT, WINDOW = 11, 22, 4242

--- Weighs the channels apart, so that swapped ones show.
local function gray(red, green, blue) return red * 10000 + green * 100 + blue end

--- A picture whose byte tells its row, its column and its channel (blue first).
local function picture(depth, stride)
	return { depth = depth, stride = stride, bytes = function(row, column, channel)
		if channel == 3 then return 255 end
		return row * 10 + column + channel * 20
	end }
end

--- A server with one screen, one 3 by 2 window at (100, 50) and its pixels.
local function server(changes)
	local out = { screens = { ROOT }, windows = { [ROOT] = { 0, 0, 2, 1 }, [WINDOW] = { 100, 50, 3, 2 } },
		images = { [WINDOW] = picture(24, 12), [ROOT] = picture(32, 8) } }
	for key, value in pairs(changes or {}) do out[key] = value end
	return out
end

--- Runs a body over a private capture module bound to a scripted server.
--- @param body function (Capture, seen, bound, reason)
local function with_server(described, body)
	local Capture = helpers.fresh_module("platform.system.vision.x11_capture")
	local scripted, seen = Xcb.new(described)
	local loaded = package.loaded.ffi
	package.loaded.ffi = scripted
	local ok, failure = pcall(function() body(Capture, seen, Capture.bind()) end)
	package.loaded.ffi = loaded
	if not ok then error(failure, 0) end
end

--- Checks a refused capture and that nothing the server gave is kept.
local function assert_refused(described, target, expected, promise)
	with_server(described, function(Capture, seen)
		local image, reason = Capture.capture(target, gray)
		helpers.assert_nil(image, promise)
		helpers.assert_eq(reason, expected, promise)
		helpers.assert_eq(seen.released, seen.replies, promise .. ": every reply and error is released")
	end)
end

helpers.describe("x11 server: binding libxcb", function()
	helpers.it("loads the library under its development or its runtime name", function()
		with_server(server(), function(Capture, seen, bound, reason)
			helpers.assert_eq(bound, true)
			helpers.assert_nil(reason)
			helpers.assert_eq(Capture.has_transport(), true)
			helpers.assert_eq(seen.loaded, { "xcb" })
			helpers.assert_eq(seen.connected, 0, "no connection before a capture")
		end)
		with_server(server({ libraries = { ["libxcb.so.1"] = true } }), function(Capture, seen, bound)
			helpers.assert_eq(bound, true)
			helpers.assert_eq(seen.loaded, { "xcb", "libxcb.so.1" })
			helpers.assert_true(Capture.capture({ window = WINDOW }, gray) ~= nil, "and captures with it")
		end)
	end)

	helpers.it("says what is missing", function()
		with_server(server({ libraries = {} }), function(Capture, _, bound, reason)
			helpers.assert_eq(bound, false)
			helpers.assert_eq(reason, "libxcb is not installed")
			helpers.assert_eq(Capture.has_transport(), false)
			helpers.assert_eq({ Capture.capture({ window = WINDOW }, gray) }, { nil, "capture_unavailable" })
			helpers.assert_eq({ Capture.window_frame(WINDOW) }, { nil, "capture_unavailable" })
		end)
		with_server(server({ cdef_error = "declaration specifier expected" }), function(_, _, bound, reason)
			helpers.assert_eq(bound, false)
			helpers.assert_eq(reason, "ffi.cdef failed: declaration specifier expected")
		end)
		with_server(server({ cdef_error = "attempt to redefine 'xcb_connect'" }), function(_, _, bound)
			helpers.assert_eq(bound, true, "a second copy of the module declares the same functions again")
		end)
	end)

	helpers.it("needs the FFI", function()
		local Capture = helpers.fresh_module("platform.system.vision.x11_capture")
		local loaded, preload = package.loaded.ffi, package.preload.ffi
		package.loaded.ffi, package.preload.ffi = nil, function() error("no FFI in this interpreter") end
		local bound, reason = Capture.bind()
		package.loaded.ffi, package.preload.ffi = loaded, preload
		helpers.assert_eq(bound, false)
		helpers.assert_eq(reason, "LuaJIT FFI unavailable")
	end)
end)

helpers.describe("x11 server: connecting", function()
	helpers.it("reads the root of the display's default screen", function()
		for screen, root in pairs({ [0] = ROOT, [1] = OTHER_ROOT, [5] = OTHER_ROOT }) do
			local described = server({ screens = { ROOT, OTHER_ROOT }, screen = screen })
			described.images[OTHER_ROOT], described.windows[OTHER_ROOT] = picture(24, 8), { 0, 0, 2, 1 }
			with_server(described, function(Capture, seen)
				helpers.assert_true(Capture.capture({ rect = { x = 0, y = 0, width = 2, height = 1 } }, gray) ~= nil)
				helpers.assert_eq(seen.images[1].drawable, root, "screen " .. screen .. " of two")
			end)
		end
	end)

	helpers.it("closes a connection it cannot use", function()
		for expected, changes in pairs({ [0] = { refused = "nothing" }, [1] = { refused = "broken" } }) do
			with_server(server(changes), function(Capture, seen)
				helpers.assert_eq({ Capture.capture({ window = WINDOW }, gray) }, { nil, "capture_unavailable" })
				helpers.assert_eq(seen.disconnected, expected, "refused with " .. changes.refused)
			end)
		end
		with_server(server({ screens = {} }), function(Capture, seen)
			helpers.assert_eq({ Capture.capture({ window = WINDOW }, gray) }, { nil, "capture_unavailable" })
			helpers.assert_eq(seen.disconnected, 1, "a server with no screen")
		end)
	end)

	helpers.it("keeps one connection until it breaks or the service stops", function()
		with_server(server(), function(Capture, seen)
			for _ = 1, 2 do helpers.assert_true(Capture.capture({ window = WINDOW }, gray) ~= nil) end
			helpers.assert_eq({ seen.connected, seen.disconnected }, { 1, 0 })
			seen.healthy = false
			helpers.assert_eq({ Capture.capture({ window = WINDOW }, gray) }, { nil, "capture_unavailable" }, "the server is gone")
			seen.healthy = true
			helpers.assert_true(Capture.capture({ window = WINDOW }, gray) ~= nil, "the server is back")
			helpers.assert_eq({ seen.connected, seen.disconnected }, { 3, 2 }, "the broken connection and the refused one are closed")
			Capture.close()
			Capture.close()
			helpers.assert_eq(seen.disconnected, 3, "closed once")
		end)
	end)
end)

helpers.describe("x11 server: a window's pixels", function()
	helpers.it("asks for the whole window's colours and reads them blue first", function()
		with_server(server(), function(Capture, seen)
			local image = assert(Capture.capture({ window = WINDOW }, gray))
			helpers.assert_eq(seen.images, { { format = 2, drawable = WINDOW, x = 0, y = 0, width = 3, height = 2, planes = 0xFFFFFFFF } })
			helpers.assert_eq(image, { width = 3, height = 2, scale = 1, frame = { x = 100, y = 50, width = 3, height = 2 },
				pixels = { gray(40, 20, 0), gray(41, 21, 1), gray(42, 22, 2), gray(50, 30, 10), gray(51, 31, 11), gray(52, 32, 12) } })
			helpers.assert_eq(seen.released, seen.replies, "every reply is released")
		end)
	end)

	helpers.it("passes over what the server adds at the end of each row", function()
		for _, stride in ipairs({ 16, 24 }) do
			with_server(server({ images = { [WINDOW] = picture(32, stride) } }), function(Capture)
				local image = assert(Capture.capture({ window = WINDOW }, gray))
				helpers.assert_eq(#image.pixels, 6)
				helpers.assert_eq(image.pixels[4], gray(50, 30, 10), "the second row starts after " .. stride .. " bytes")
			end)
		end
	end)

	helpers.it("names each refusal of the server", function()
		assert_refused(server({ images = {} }), { window = WINDOW }, "capture_refused", "no pixels")
		assert_refused(server(), { window = 9 }, "no_foreground_window", "a window that closed")
		assert_refused(server({ windows = { [WINDOW] = { 1, 1, 3, 2, closed = true } } }), { window = WINDOW },
			"no_foreground_window", "a window that closed between two questions")
		assert_refused(server({ images = { [WINDOW] = picture(16, 12) } }), { window = WINDOW }, "capture_unsupported_visual",
			"16 bits per pixel")
		local short = picture(24, 12)
		short.length = 23
		assert_refused(server({ images = { [WINDOW] = short } }), { window = WINDOW }, "capture_unsupported_visual", "a byte short")
	end)

	helpers.it("answers the frame of a window", function()
		with_server(server(), function(Capture, seen)
			helpers.assert_eq(Capture.window_frame(WINDOW), { x = 100, y = 50, width = 3, height = 2 })
			helpers.assert_eq({ Capture.window_frame(9) }, { nil, "no_foreground_window" })
			helpers.assert_eq(seen.released, seen.replies)
			seen.healthy = false
			helpers.assert_eq({ Capture.window_frame(WINDOW) }, { nil, "capture_unavailable" })
		end)
	end)
end)
