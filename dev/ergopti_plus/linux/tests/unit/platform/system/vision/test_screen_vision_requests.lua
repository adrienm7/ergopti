--- tests/unit/platform/system/vision/test_screen_vision_requests.lua

--- ==============================================================================
--- MODULE: What Screen Vision Answers
--- DESCRIPTION:
--- Each request hands its target to the capture as it was given, tags the
--- picture with the display's scale, and answers once with a result or the
--- reason there is none. A scan reads text only when a text is looked for, and
--- a picked image file becomes a whole PNG or a reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local Box = require("tests.support.platform.system_shell_box")
local Vision = require("tests.support.platform.system_vision")
local Matcher = require("shortcuts.engine.keep_awake.auto_click_matcher")
local Shell = require("core.process.adapters.shell_runner")
local Timings = require("core.timing.engine.timings")

local MATCHING = { threshold = 0.9, scales = { 1 }, coarse_min_px = 6, coarse_margin = 0.15, coarse_candidates = 8,
	display_scales = { 1, 1.25, 1.5, 1.75, 2, 2.5, 3 } }

--- Runs a body over a started service whose display scale is 1.5.
local function started(world, body, variables)
	Vision.with_service(world, function(Service, seen, log)
		Service.init(Vision.session(variables, 1.5))
		body(Service, seen, log)
	end)
end

--- Makes a request and returns its one answer.
local function answer(request, ...)
	local arguments, answers = { ... }, {}
	arguments[#arguments + 1] = function(...) answers[#answers + 1] = { ... } end
	request(unpack(arguments))
	helpers.assert_eq(#answers, 1, "one answer")
	return unpack(answers[1])
end

local PART, RECT = { x = 1, y = 2, width = 3, height = 4 }, { x = 5, y = 6, width = 7, height = 8 }

helpers.describe("screen vision requests: captures", function()
	helpers.it("captures the target it was given, at the display's scale", function()
		local cases = {
			{ "capture_window", { 7 }, { window = 7 } }, { "capture_window_part", { 7, PART }, { window = 7, part = PART } },
			{ "capture_region", { RECT }, { rect = RECT } }, { "capture_screen", {}, { root = true } },
		}
		for _, case in ipairs(cases) do
			started({}, function(Service, seen)
				local image, reason = answer(Service[case[1]], unpack(case[2]))
				helpers.assert_eq(image.target, case[3], case[1])
				helpers.assert_eq(image.display_scale, 1.5, case[1])
				helpers.assert_nil(reason, case[1])
				helpers.assert_true(seen.gray == Matcher.gray, "with the shared rounding")
			end)
			started({ capture_refusal = "capture_refused" }, function(Service)
				helpers.assert_eq({ answer(Service[case[1]], unpack(case[2])) }, { nil, "capture_refused" }, case[1])
			end)
			started({}, function(Service, seen)
				helpers.assert_eq({ answer(Service[case[1]], unpack(case[2])) }, { nil, "capture_no_x_display" }, case[1])
				helpers.assert_eq(#seen.captures, 0, case[1] .. " asks nothing of a display that is not there")
			end, {})
		end
	end)

	helpers.it("reads windows but no region of the screen under Wayland", function()
		local wayland = { DISPLAY = ":0", XDG_SESSION_TYPE = "wayland" }
		started({}, function(Service, seen)
			helpers.assert_true(answer(Service.capture_window, 7) ~= nil)
			helpers.assert_true(answer(Service.capture_window_part, 7, PART) ~= nil)
			helpers.assert_eq({ answer(Service.capture_region, RECT) }, { nil, "capture_wayland_region" })
			helpers.assert_eq({ answer(Service.capture_screen) }, { nil, "capture_wayland_region" })
			helpers.assert_eq(#seen.captures, 2)
		end, wayland)
	end)

	helpers.it("answers a window's frame, or why there is none", function()
		started({}, function(Service)
			helpers.assert_eq(Service.window_frame(7), { x = 1, y = 2, width = 3, height = 4 })
			helpers.assert_eq({ Service.window_frame(9) }, { nil, "no_foreground_window" })
		end)
		started({}, function(Service) helpers.assert_eq({ Service.window_frame(7) }, { nil, "capture_no_x_display" }) end, {})
	end)
end)

--- A picture of distinct dark spots on a light ground.
local function scene(width, height, spot)
	local rows = {}
	for y = 1, height do
		rows[y] = {}
		for x = 1, width do
			local inside = x > spot.x and x <= spot.x + spot.width and y > spot.y and y <= spot.y + spot.height
			rows[y][x] = inside and ((x - spot.x) * 7 + (y - spot.y) * 13) % 5 * 40 or 200
		end
	end
	return Matcher.from_rows(rows)
end

local BUTTON = scene(12, 6, { x = 0, y = 0, width = 12, height = 6 })
local FLAT = Matcher.from_rows({ { 9, 9 }, { 9, 9 } })

helpers.describe("screen vision requests: images", function()
	local screen = scene(40, 20, { x = 20, y = 8, width = 12, height = 6 })

	helpers.it("answers the images found, in their order, and those that cannot match", function()
		started({}, function(Service)
			local hits, refused = answer(Service.match, screen, { { id = "flat", image = FLAT }, { id = "first", image = BUTTON },
				{ id = "second", image = BUTTON } }, MATCHING)
			helpers.assert_eq({ #hits, hits[1].id, hits[2].id, hits[1].x, hits[1].y }, { 2, "first", "second", 20, 8 })
			helpers.assert_eq(refused, { flat = "template_uniform" })
			hits, refused = answer(Service.match, scene(40, 20, { x = 0, y = 0, width = 0, height = 0 }), { { id = "first", image = BUTTON } }, MATCHING)
			helpers.assert_eq({ hits, refused }, { {}, {} }, "an image that is not there is neither")
		end)
	end)

	helpers.it("holds each image to its own threshold, else to the common one", function()
		local worn = scene(40, 20, { x = 20, y = 8, width = 12, height = 6 })
		for index = 1, #worn.pixels, 3 do worn.pixels[index] = 90 end
		started({}, function(Service)
			local function found(template_threshold, common)
				local options = { threshold = common }
				for key, value in pairs(MATCHING) do options[key] = options[key] or value end
				return #(answer(Service.match, worn, { { id = "b", image = BUTTON, threshold = template_threshold } }, options))
			end
			helpers.assert_eq({ found(0.99, 0.3), found(nil, 0.3), found(0.3, 0.99), found(nil, 0.99) }, { 0, 1, 1, 0 })
		end)
	end)

	helpers.it("resizes an image from the scale it was captured at to the picture's", function()
		started({}, function(Service)
			screen.display_scale = 1.5
			local function found(capture_scale)
				return #(answer(Service.match, screen, { { id = "b", image = BUTTON, capture_scale = capture_scale } }, MATCHING))
			end
			helpers.assert_eq({ found(1.5), found(1), found(nil) }, { 1, 0, 1 })
			screen.display_scale = nil
		end)
	end)
end)

local WORDS = { { text = "ÉTAPE", x = 2, y = 3, width = 10, height = 6, confidence = 0.9, line = "1.1.1" } }
local STEP = { id = "step", variants = { "etape" }, max_distance = 0 }

helpers.describe("screen vision requests: text", function()
	helpers.it("hands the picture or the file to the recognition", function()
		local options = { layout = "block", locale = "fr" }
		for _, request in ipairs({ "recognize_text", "recognize_file" }) do
			started({ words = WORDS }, function(Service, seen)
				helpers.assert_eq({ answer(Service[request], "a source", options) }, { WORDS }, request)
				helpers.assert_eq(seen.readings, { { source = "a source", options = options } }, request)
			end)
			started({ no_ocr = true }, function(Service, seen)
				helpers.assert_eq({ answer(Service[request], "a source", options) }, { nil, "ocr_engine_missing" }, request)
				helpers.assert_eq(#seen.readings, 0, request)
			end)
		end
	end)

	helpers.it("finds a text target whatever its case and accents", function()
		started({}, function(Service)
			local hits = Service.find_text(WORDS, { STEP, { id = "other", variants = { "autre" }, max_distance = 0 } })
			helpers.assert_eq({ #hits, hits[1].id, hits[1].x, hits[1].y }, { 1, "step", 2, 3 })
		end)
	end)

	helpers.it("scans a window for images, and for text only when one is looked for", function()
		local ocr = { layout = "sparse", locale = "fr" }
		started({ words = WORDS }, function(Service, seen)
			local result = answer(Service.scan_window, 7, { templates = { { id = "flat", image = FLAT } }, options = MATCHING,
				text_targets = { STEP }, ocr = ocr })
			helpers.assert_eq({ result.image.target, result.hits, #result.text_hits, result.text_reason }, { { window = 7 }, {}, 1 })
			helpers.assert_eq(seen.readings, { { source = result.image, options = ocr } })
			for _, targets in ipairs({ false, {} }) do
				result = answer(Service.scan_window, 7, { options = MATCHING, text_targets = targets or nil, ocr = ocr })
				helpers.assert_eq({ result.hits, result.text_hits, result.refused, result.image.target }, { {}, {}, {}, { window = 7 } })
			end
			helpers.assert_eq(#seen.readings, 1, "no text to look for, no recognition")
		end)
		started({}, function(Service)
			local result = answer(Service.scan_window, 7, { options = MATCHING, text_targets = { STEP }, ocr = ocr })
			helpers.assert_eq({ result.text_hits, result.text_reason, result.refused }, { {}, "ocr_failed", {} }, "why no text was read")
		end)
		started({ capture_refusal = "capture_refused" }, function(Service, seen)
			helpers.assert_eq({ answer(Service.scan_window, 7, { options = MATCHING, text_targets = { STEP } }) }, { nil, "capture_refused" })
			helpers.assert_eq(#seen.readings, 0)
		end)
	end)
end)




-- =========================================
-- =========================================
-- ======= 2/ Importing an image ===========
-- =========================================
-- =========================================

local WHOLE = [[printf 'image\111\105\116\104\256\102\140\202' > "${out#PNG32:}"]]
local CONVERTS = "for out; do :; done; " .. WHOLE

--- Imports a file with a scripted child and returns its answer.
--- @param run function (args) -> the child's result, or nil and a refusal.
--- @return table outcome { path, reason, program, options, log }
local function import(run)
	local outcome = {}
	started({}, function(Service, _, log)
		local lines = #log
		Shell._set_async_runner(function(program, args, options, callback)
			outcome.program, outcome.options = program, options
			local result, refusal = run(args)
			if not result then return nil, refusal end
			callback(result)
			return { cancel = function() return true end, on_settled = function() return true end }
		end)
		local ok, failure = pcall(function() outcome.path, outcome.reason = answer(Service.import_image, "/in file.gif", "/out.png") end)
		Shell._reset_async_runner()
		if not ok then error(failure, 0) end
		outcome.log, outcome.said = log[lines + 1] and log[lines + 1].level, log[lines + 1] and log[lines + 1].text
	end)
	return outcome
end

helpers.describe("screen vision requests: importing an image", function()
	helpers.it("runs one bounded shell and answers the file or a reason", function()
		local passed
		local done = import(function(args) passed = args; return { ok = true, code = 0 } end)
		helpers.assert_eq({ done.path, done.program, done.options }, { "/out.png", "/bin/sh",
			{ timeout_ms = Timings.ms("screen_vision", "ocr_timeout_ms") } })
		helpers.assert_eq({ passed[1], passed[4], passed[5], #passed }, { "-c", "/in file.gif", "/out.png", 5 })
		local cases = {
			{ { ok = false, code = 3, error = "exit code 3" }, "import_tool_missing" },
			{ { ok = false, code = 1, error = "exit code 1" }, "import_failed", "warn" },
			{ { ok = false, error = "timeout" }, "import_failed", "warn" }, { nil, "import_failed" },
		}
		for index = 1, 4 do
			local outcome = import(function() return cases[index][1], "spawn failed" end)
			helpers.assert_nil(outcome.path)
			helpers.assert_eq({ outcome.reason, outcome.log }, { cases[index][2], cases[index][3] }, "import " .. index)
			local failure = cases[index][3] and cases[index][1].error
			helpers.assert_eq(outcome.said, failure and "The image could not be converted to PNG: " .. failure .. "." or nil)
		end
	end)

	helpers.it("converts the first frame, stripped, with either ImageMagick name", function()
		local script
		import(function(args) script = args[2]; return { ok = true } end)
		--- Runs the script with the given tools.
		local function convert(programs)
			local seen = {}
			Box.open(programs, function(box)
				seen.code = box:run(script, { "/in file.gif", box.out }, {})
				seen.picture, seen.calls = Box.read(box.out), box.calls()
				for index, line in ipairs(seen.calls) do seen.calls[index] = line:gsub(box.out:gsub("%p", "%%%0"), "OUT") end
			end)
			return seen
		end
		for _, tool in ipairs({ "magick", "convert" }) do
			local seen = convert({ [tool] = CONVERTS })
			helpers.assert_eq({ seen.code, seen.calls }, { 0, { tool .. " /in file.gif[0] -strip PNG32:OUT" } })
			helpers.assert_eq(seen.picture:sub(1, 5), "image")
			helpers.assert_eq(convert({ [tool] = "exit 7" }).code, 1, tool .. " fails")
			for _, body in ipairs({ "for out; do :; done; printf part > \"${out#PNG32:}\"", "exit 0" }) do
				seen = convert({ [tool] = body })
				helpers.assert_eq(seen.code, 1, tool .. " says it succeeded without a whole PNG")
				helpers.assert_nil(seen.picture, "no partial PNG enters the library")
			end
		end
		helpers.assert_eq(#convert({ magick = CONVERTS, convert = CONVERTS }).calls, 1, "one conversion")
		helpers.assert_eq(convert({}).code, 3, "no ImageMagick")
	end)
end)
