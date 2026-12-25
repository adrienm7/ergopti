--- tests/unit/platform/system/adapters/vision/test_service_answers.lua

--- ==============================================================================
--- MODULE: Screen Vision Answer Tests
--- DESCRIPTION:
--- What each call asks of the worker and what the caller receives, including the
--- lists a sparse answer leaves out.
--- ==============================================================================

local helpers = require("tests.helpers")
local Vision = require("tests.support.platform.system_vision")

local FRAME = { x = 10, y = 20, width = 300, height = 200 }
local IMAGE = { ok = true, width = 600, height = 400, scale = 2, frame = FRAME }
local WORD = { text = "Allow", x = 1, y = 2, width = 3, height = 4, confidence = 1, line = "1" }
local TARGET = { id = "allow", variants = { "Allow" }, max_distance = 0 }

--- Asks one call of a started service and answers it.
--- @return table request What the worker was asked.
--- @return table answers What the caller received.
local function ask(name, arguments, answer)
	local request, answers
	Vision.with_started({}, function(service, state)
		local callback
		callback, answers = Vision.collector()
		arguments[#arguments + 1] = callback
		service[name](table.unpack(arguments))
		state.answer(answer)
		request = state.requests[1]
	end)
	return request, answers
end

local function with_fields(base, changes)
	local copy = {}
	for name, value in pairs(base) do copy[name] = value end
	for name, value in pairs(changes) do copy[name] = value end
	return copy
end

helpers.describe("vision answers: captures and imports", function()
	helpers.it("describe the captured image and name its file", function()
		for name, target in pairs({ capture_window = { "window_id", 77 }, capture_region = { "rect", FRAME } }) do
			local request, answers = ask(name, { target[2] }, IMAGE)
			helpers.assert_eq(request, { op = "capture", [target[1]] = target[2], out_path = answers[1][1].source }, name)
			helpers.assert_eq(with_fields(answers[1][1], { source = "file" }),
				{ width = 600, height = 400, scale = 2, frame = FRAME, source = "file" }, name .. ": the image")
		end
	end)

	helpers.it("give an imported image's size", function()
		local request, answers = ask("import_image", { "/a.heic", "/b.png" }, IMAGE)
		helpers.assert_eq(request, { op = "import", path = "/a.heic", out_path = "/b.png" }, "the conversion")
		helpers.assert_eq(answers, { { { width = 600, height = 400 } } }, "the size alone")
		local _, refused = ask("import_image", { "/a.txt", "/b.png" }, { ok = false, reason = "image_unreadable" })
		helpers.assert_eq(refused, { { nil, "image_unreadable" } }, "a file that is no image")
	end)
end)

helpers.describe("vision answers: matches and text", function()
	local TEMPLATES = { { id = "a", path = "/a.png" }, { id = "b", path = "/b.png" } }

	helpers.it("give the hits and the refused templates", function()
		local request, answers = ask("match", { { source = "/s.png" }, TEMPLATES, { threshold = 1 } },
			{ ok = true, hits = { { id = "a" } }, refused = { b = "too_large" } })
		helpers.assert_eq(request, { op = "match", source = "/s.png", templates = TEMPLATES, options = { threshold = 1 } },
			"the request")
		helpers.assert_eq(answers, { { { { id = "a" } }, { b = "too_large" } } }, "both lists")
		local _, sparse = ask("match", { { source = "/s.png" }, TEMPLATES, {} }, { ok = true })
		helpers.assert_eq(sparse, { { {}, {} } }, "an answer without lists")
		local _, refused = ask("match", { { source = "/s.png" }, TEMPLATES, {} }, { ok = false, reason = "capture_failed" })
		helpers.assert_eq(refused, { { {}, { a = "capture_failed", b = "capture_failed" } } }, "every template is refused")
	end)

	helpers.it("give the words of an image or of a file", function()
		for name, source in pairs({ recognize_text = { source = "/s.png" }, recognize_file = "/s.png" }) do
			local request, answers = ask(name, { source, { layout = "block" } }, { ok = true, words = { WORD } })
			helpers.assert_eq(request, { op = "ocr", source = "/s.png", ocr = { layout = "block" } }, name)
			helpers.assert_eq(answers, { { { WORD } } }, name .. ": the words")
			local _, empty = ask(name, { source, {} }, { ok = true })
			helpers.assert_eq(empty, { { {} } }, name .. ": an image without text")
			local _, refused = ask(name, { source, {} }, { ok = false, reason = "ocr_language" })
			helpers.assert_eq(refused, { { nil, "ocr_language" } }, name .. ": a refusal")
		end
	end)
end)

helpers.describe("vision answers: a window scan", function()
	helpers.it("reads text only for a text target", function()
		local ocr = { layout = "sparse" }
		local request, answers = ask("scan_window", { 77, { templates = { { id = "a" } }, options = { threshold = 1 },
			text_targets = { TARGET }, ocr = ocr } }, with_fields(IMAGE, { hits = { { id = "a" } }, refused = { b = "x" },
			words = { WORD }, text_reason = "partial" }))
		helpers.assert_eq(request, { op = "scan", window_id = 77, templates = { { id = "a" } }, options = { threshold = 1 },
			ocr = ocr }, "one request")
		local result = answers[1][1]
		helpers.assert_eq(result.image, { width = 600, height = 400, scale = 2, frame = FRAME }, "an image without a file")
		helpers.assert_eq({ result.hits, result.refused, result.text_reason }, { { { id = "a" } }, { b = "x" }, "partial" },
			"the worker's lists and its text reason")
		helpers.assert_eq({ #result.text_hits, result.text_hits[1].id }, { 1, "allow" }, "the target found in the words")
		for _, targets in ipairs({ false, {} }) do
			local plain = ask("scan_window", { 77, { ocr = ocr, text_targets = targets or nil } }, IMAGE)
			helpers.assert_eq(plain, { op = "scan", window_id = 77, templates = {} }, "no text is read without a target")
		end
	end)

	helpers.it("completes a sparse answer and forwards a refusal", function()
		local _, sparse = ask("scan_window", { 77, { text_targets = { TARGET }, ocr = {} } }, IMAGE)
		local result = sparse[1][1]
		helpers.assert_eq({ result.hits, result.refused, result.text_hits }, { {}, {}, {} }, "three empty lists")
		local _, refused = ask("scan_window", { 77, {} }, { ok = false, reason = "window_gone" })
		helpers.assert_eq(refused, { { nil, "window_gone" } }, "a refused scan")
	end)
end)

helpers.describe("vision answers: what works now", function()
	local UNKNOWN = { capture = { ok = false, reason = "capture_unavailable" },
		region = { ok = false, reason = "capture_unavailable" }, ocr = { ok = false, reason = "ocr_failed" } }

	helpers.it("is unknown until the worker says it, then kept", function()
		Vision.with_started({}, function(service, state, reported)
			helpers.assert_eq(service.availability(), UNKNOWN, "nothing is known yet")
			local callback, answers = Vision.collector()
			service.refresh_availability(callback)
			helpers.assert_eq(state.requests, { { op = "availability" } }, "the question")
			state.answer({ ok = true, capture = { ok = true }, ocr = { ok = false, reason = "ocr_language" } })
			local known = { capture = { ok = true }, region = { ok = true }, ocr = { ok = false, reason = "ocr_language" } }
			helpers.assert_eq(answers, { { known } }, "a region needs what a window needs")
			helpers.assert_eq(service.availability(), known, "kept for the next readers")
			local lines, text = reported()
			helpers.assert_eq(lines, { "info " .. Vision.MODULE }, "one line")
			helpers.assert_contains(text, "capture ready", "what works")
			helpers.assert_contains(text, "ocr ocr_language", "why the rest does not")
		end)
	end)

	helpers.it("gives one reason to everything when the worker is refused", function()
		Vision.with_started({}, function(service, state, reported)
			service.refresh_availability()
			state.answer({ ok = false, reason = "worker_down" })
			local refused = { ok = false, reason = "worker_down" }
			helpers.assert_eq(service.availability(), { capture = refused, region = refused, ocr = refused }, "nothing works")
			local _, text = reported()
			helpers.assert_contains(text, "capture worker_down", "the capture's reason")
			service.refresh_availability()
			state.answer({ ok = true, capture = { ok = false, reason = "denied" }, ocr = { ok = true } })
			_, text = reported()
			helpers.assert_contains(text, "capture denied, ocr ready", "each part apart")
		end)
	end)
end)
