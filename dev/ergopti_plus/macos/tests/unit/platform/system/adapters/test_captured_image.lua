--- tests/unit/platform/system/adapters/test_captured_image.lua

--- ==============================================================================
--- MODULE: Captured Image Tests
--- DESCRIPTION:
--- A captured image counts as copied only when the pasteboard proves it, and as
--- encoded only when there is text; every refusal says which step failed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.system.screen_capture"
local FILE = "/tmp/capture.png"
local raises, nothing = World.raises, World.nothing

--- Runs body while the global `hs` is exactly this value.
local function with_native(native, body)
	World.with_adapter(MODULE, {}, function(capture)
		_G.hs = native
		body(capture)
	end)
end

--- A pasteboard that works, with some of its calls replaced; false removes one.
--- @return table native
--- @return table state The change count and the image it holds.
local function pasteboard(changes)
	local state = { count = 0 }
	local calls = {
		imageFromPath = function(path) return { path = path } end,
		changeCount = function() return state.count end,
		writeObjects = function(image) state.count, state.image = state.count + 1, image; return true end,
		readImage = function() return state.image end,
	}
	for name, call in pairs(changes or {}) do calls[name] = call or nil end
	return { image = { imageFromPath = calls.imageFromPath }, pasteboard = calls }, state
end

--- Answers each value in turn; a function is called for its answer.
local function in_turn(...)
	local answers, turn = { ... }, 0
	return function()
		turn = turn + 1
		local answer = answers[turn]
		if type(answer) == "function" then return answer() end
		return answer
	end
end

--- Asserts that a copy is refused for this reason.
local function assert_refused(native, reason, promise, authorized, path)
	with_native(native, function(capture)
		local copied, detail = capture.copy_image_file_to_clipboard(path or FILE, authorized)
		helpers.assert_eq(copied, false, promise)
		helpers.assert_eq(detail, reason, promise .. ": the reason")
	end)
end

helpers.describe("captured image: the clipboard's state", function()
	helpers.it("counts only a real change count", function()
		for _, case in ipairs({ { 0, 0 }, { 12, 12 }, { -1, nil }, { 1.5, nil }, { "3", nil }, { nothing, nil } }) do
			local answer = case[1]
			with_native(pasteboard({ changeCount = type(answer) == "function" and answer or function() return answer end }),
				function(capture)
					local count, detail = capture.clipboard_change_count()
					helpers.assert_eq(count, case[2], "change count " .. tostring(answer))
					helpers.assert_eq(detail, case[2] == nil and "changeCount returned an invalid count" or nil, "its reason")
				end)
		end
	end)

	helpers.it("tells an empty clipboard from an unreadable one", function()
		local cases = {
			{ function() return {} end, true, nil }, { nothing, false, nil }, { function() return false end, false, nil },
			{ raises, nil, "native refusal" }, { false, nil, "hs.pasteboard.readImage is unavailable" },
		}
		for _, case in ipairs(cases) do
			with_native(pasteboard({ readImage = case[1] }), function(capture)
				local present, detail = capture.clipboard_has_image()
				helpers.assert_eq(present, case[2], "whether an image is there")
				helpers.assert_eq(detail, case[3], "why it is unknown")
			end)
		end
		with_native({}, function(capture)
			helpers.assert_eq({ capture.clipboard_change_count() }, { nil, "hs.pasteboard is unavailable" }, "no pasteboard")
		end)
	end)
end)

helpers.describe("captured image: copying it", function()
	helpers.it("copies when the caller still allows it, from the first change count on", function()
		for _, authorized in ipairs({ false, function() return true end }) do
			local native, state = pasteboard()
			with_native(native, function(capture)
				helpers.assert_eq({ capture.copy_image_file_to_clipboard(FILE, authorized or nil) }, { true }, "copied")
				helpers.assert_eq(state.image, { path = FILE }, "the file's image is on the clipboard")
			end)
		end
	end)

	helpers.it("writes nothing once the caller withdraws", function()
		for _, authorized in ipairs({ raises, nothing, function() return false end, function() return "yes" end }) do
			local native, state = pasteboard()
			assert_refused(native, "capture no longer authorized", "a withdrawn capture", authorized)
			helpers.assert_nil(state.image, "the clipboard was left alone")
		end
	end)

	helpers.it("refuses a path that names no file", function()
		for _, path in ipairs({ "", 7 }) do
			assert_refused(pasteboard(), "path must be a non-empty string", "path " .. tostring(path), nil, path)
		end
	end)

	helpers.it("says which native step is missing or failed", function()
		local no_image = pasteboard()
		no_image.image = nil
		assert_refused(no_image, "hs.image is unavailable", "no image loader")
		local cases = {
			{ { imageFromPath = false }, "hs.image.imageFromPath is unavailable" },
			{ { writeObjects = false }, "hs.pasteboard.writeObjects is unavailable" },
			{ { changeCount = false }, "hs.pasteboard.changeCount is unavailable" },
			{ { imageFromPath = raises }, "image load raised: native refusal" },
			{ { imageFromPath = nothing }, "the capture file holds no readable image" },
			{ { imageFromPath = function() return false end }, "the capture file holds no readable image" },
			{ { writeObjects = raises }, "writeObjects raised: native refusal" },
			{ { writeObjects = nothing }, "writeObjects returned nil" },
			{ { changeCount = in_turn(4, raises) }, "native refusal" },
			{ { changeCount = in_turn(4, 4) }, "the pasteboard change count did not advance" },
			{ { changeCount = in_turn(4, 3) }, "the pasteboard change count did not advance" },
			{ { readImage = nothing }, "the pasteboard holds no image after the write" },
			{ { readImage = raises }, "native refusal" },
		}
		for _, case in ipairs(cases) do assert_refused(pasteboard(case[1]), case[2], case[2]) end
	end)
end)

helpers.describe("captured image: encoding it", function()
	helpers.it("answers base64 text without any line break", function()
		local encoded
		with_native({ base64 = { encode = function(data) encoded = data; return "QUJD\nREVG\r\n" end } }, function(capture)
			helpers.assert_eq({ capture.encode_base64("ABCDEF") }, { "QUJDREVG" }, "one line")
			helpers.assert_eq(encoded, "ABCDEF", "the image's own bytes")
		end)
	end)

	helpers.it("says why there is no text", function()
		local cases = {
			{ raises, "base64 encoding raised: native refusal" }, { nothing, "base64 encoding returned no text" },
			{ function() return "" end, "base64 encoding returned no text" },
			{ function() return 7 end, "base64 encoding returned no text" }, { nil, "hs.base64.encode is unavailable" },
		}
		for index = 1, 5 do
			with_native({ base64 = { encode = cases[index][1] } }, function(capture)
				helpers.assert_eq({ capture.encode_base64("ABC") }, { nil, cases[index][2] }, cases[index][2])
				for _, data in ipairs({ "", 7 }) do
					helpers.assert_eq({ capture.encode_base64(data) }, { nil, "image data must be a non-empty string" },
						"nothing to encode")
				end
			end)
		end
	end)
end)
