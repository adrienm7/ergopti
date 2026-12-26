--- tests/unit/platform/system/vision/test_tesseract_runs.lua

--- ==============================================================================
--- MODULE: Running Tesseract
--- DESCRIPTION:
--- The two children a recognition runs, each by its trusted path with a
--- deadline: the installed languages, asked once, then the recognition itself.
--- Every outcome is answered once with its reason, and the private picture is
--- removed as soon as the child settled.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("tests.support.platform.system_files")
local Session = require("tests.support.platform.system_session")
local Shell = require("core.process.adapters.shell_runner")
local Timings = require("core.timing.engine.timings")

local LANGUAGES = { ok = true, code = 0, stdout = "List (2):\neng\nfra\n" }
local WORDS = { ok = true, code = 0, stdout = "header\n5\t1\t1\t1\t1\t1\t2\t3\t4\t5\t90\tmot\n" }
local IMAGE = { width = 2, height = 1, pixels = { 7, 8 } }

--- Runs a body over a private OCR module and a scripted tesseract.
--- @param script table { languages, words = the results of its two children; refuse_languages, refuse_words = a refusal }
--- @param body function (Ocr, runs, log): runs hold { program, args, options, picture = the bytes of the file read }.
local function with_tesseract(script, body)
	local Ocr, log = Session.load_with_log("platform.system.vision.tesseract_ocr")
	local runs = {}
	Shell._set_async_runner(function(program, args, options, callback)
		local run = { program = program, args = args, options = options }
		runs[#runs + 1] = run
		local listing = args[1] == "--list-langs"
		local file = not listing and io.open(args[1], "rb")
		if file then run.picture = file:read("*a"); file:close() end
		local refusal = script[listing and "refuse_languages" or "refuse_words"]
		if refusal then return nil, refusal end
		callback(listing and (script.languages or LANGUAGES) or script.words or WORDS)
		return { cancel = function() return true end, on_settled = function() return true end }
	end)
	local ok, failure = xpcall(body, debug.traceback, Ocr, runs, log)
	Shell._reset_async_runner()
	if not ok then error(failure, 0) end
end

--- Recognises a file and records the order of what it is told.
--- @return table events "settled" and the answers { words, reason }.
local function recognize_file(Ocr, layout)
	local events = {}
	Ocr.recognize_file("/captures/region.png", { layout = layout or "block", locale = "fr" },
		function(words, reason) events[#events + 1] = { words = words and #words, reason = reason } end,
		function() events[#events + 1] = "settled" end)
	return events
end

helpers.describe("tesseract runs: availability and languages", function()
	helpers.it("is available when the machine has tesseract", function()
		local Ocr = require("platform.system.vision.tesseract_ocr")
		Session.with_programs({ "tesseract" }, function() end, function() helpers.assert_eq({ Ocr.available() }, { true }) end)
		Session.with_programs({}, function() end, function()
			helpers.assert_eq({ Ocr.available() }, { false, "ocr_engine_missing" })
		end)
	end)

	helpers.it("asks for the installed languages once", function()
		with_tesseract({}, function(Ocr, runs, log)
			local answers = {}
			for index = 1, 2 do Ocr.load_languages(function(names, reason) answers[index] = { names, reason } end) end
			helpers.assert_eq(answers, { { { "eng", "fra" } }, { { "eng", "fra" } } })
			helpers.assert_eq(runs, { { program = helpers.program("tesseract"), args = { "--list-langs" },
				options = { timeout_ms = Timings.ms("screen_vision", "ocr_timeout_ms") } } })
			helpers.assert_eq({ log.levels(), log[1].tag }, { "info", "platform.system.vision.tesseract_ocr" })
		end)
	end)

	helpers.it("asks again after a failure, with its reason meanwhile", function()
		local script = { languages = { ok = false, code = 1, error = "exit code 1" } }
		with_tesseract(script, function(Ocr, runs, log)
			local names, reason
			local function answer(...) names, reason = ... end
			Ocr.load_languages(answer)
			helpers.assert_nil(names)
			helpers.assert_eq({ reason, log.levels() }, { "ocr_engine_missing", "warn" })
			script.refuse_languages = "spawn failed"
			Ocr.load_languages(answer)
			helpers.assert_nil(names)
			helpers.assert_eq(reason, "spawn failed")
			script.languages, script.refuse_languages = nil, nil
			Ocr.load_languages(answer)
			helpers.assert_eq(names, { "eng", "fra" })
			helpers.assert_eq(#runs, 3)
		end)
	end)
end)

helpers.describe("tesseract runs: a recognition", function()
	helpers.it("asks for the table of words in the layout's segmentation", function()
		for layout, mode in pairs({ sparse = "11", block = "3" }) do
			with_tesseract({}, function(Ocr, runs, log)
				helpers.assert_eq(recognize_file(Ocr, layout), { "settled", { words = 1 } }, "the file is free before the answer")
				helpers.assert_eq(runs[2], { program = helpers.program("tesseract"),
					args = { "/captures/region.png", "stdout", "-l", "fra+eng", "--psm", mode, "tsv" },
					options = { timeout_ms = Timings.ms("screen_vision", "ocr_timeout_ms"),
						max_output_bytes = Timings.count("limits", "ocr_output_bytes") } }, layout)
				helpers.assert_eq(log.levels(), "info,start,success")
			end)
		end
		with_tesseract({}, function(Ocr, runs)
			local refusal = helpers.assert_throws(function() recognize_file(Ocr, "column") end, "an unknown layout")
			helpers.assert_contains(tostring(refusal), "the OCR layout is sparse or block")
			helpers.assert_eq(#runs, 0)
		end)
	end)

	helpers.it("answers each failure once, with its reason", function()
		local cases = {
			{ { words = { ok = false, code = 1, error = "exit code 1" } }, "ocr_failed", "info,start,error" },
			{ { words = { ok = false, error = "timeout", timed_out = true } }, "ocr_timeout", "info,start,error" },
			{ { refuse_words = "spawn failed" }, "ocr_failed", "info,start,error" },
			{ { languages = { ok = true, code = 0, stdout = "List (1):\nosd\n" } }, "ocr_language_missing", "info" },
			{ { languages = { ok = false, error = "timeout" } }, "ocr_engine_missing", "warn" },
			{ { refuse_languages = "no libuv" }, "no libuv", "" },
		}
		for index, case in ipairs(cases) do
			with_tesseract(case[1], function(Ocr, _, log)
				helpers.assert_eq(recognize_file(Ocr), { "settled", { reason = case[2] } }, "failure " .. index)
				helpers.assert_eq(log.levels(), case[3], "failure " .. index)
			end)
			with_tesseract(case[1], function(Ocr)
				local reason
				Ocr.recognize_file("/captures/region.png", { layout = "block" }, function(_, why) reason = why end)
				helpers.assert_eq(reason, case[2], "a caller that does not follow the file, failure " .. index)
			end)
		end
		with_tesseract({}, function(Ocr)
			local count
			Ocr.recognize_file("/captures/region.png", { layout = "block" }, function(words) count = #words end)
			helpers.assert_eq(count, 1, "nor does it need to on success")
		end)
	end)
end)

helpers.describe("tesseract runs: the private picture", function()
	helpers.it("is written where the session keeps private files and removed after", function()
		local base = os.tmpname()
		os.remove(base)
		assert(require("luv").fs_mkdir(base, 448))
		with_tesseract({}, function(Ocr, runs)
			local answers = {}
			Session.with_environment({ XDG_RUNTIME_DIR = base }, function()
				for index = 1, 2 do
					Ocr.recognize(IMAGE, { layout = "sparse", locale = "fr" }, function(words) answers[index] = #words end)
				end
			end)
			helpers.assert_eq(answers, { 1, 1 })
			local first, second = runs[2], runs[3]
			helpers.assert_eq(first.args[1]:match("^(.*)/ergopti%-ocr%-%d+%-1%.pgm$"), base)
			helpers.assert_eq(second.args[1]:match("^(.*)/ergopti%-ocr%-%d+%-2%.pgm$"), base, "two captures never share a file")
			helpers.assert_eq(first.picture, "P5\n2 1\n255\n\7\8")
			helpers.assert_nil(io.open(first.args[1], "rb"))
			helpers.assert_nil(io.open(second.args[1], "rb"))
		end)
		assert(os.remove(base))
	end)

	helpers.it("goes to a temporary file without a session folder, and is removed after a failure too", function()
		for _, runtime in ipairs({ false, "" }) do
			with_tesseract({ words = { ok = false, error = "exit code 1" } }, function(Ocr, runs)
				local reason
				Session.with_environment({ XDG_RUNTIME_DIR = runtime }, function()
					Ocr.recognize(IMAGE, { layout = "sparse" }, function(_, why) reason = why end)
				end)
				helpers.assert_eq(reason, "ocr_failed")
				helpers.assert_eq(runs[2].picture, "P5\n2 1\n255\n\7\8")
				helpers.assert_eq(runs[2].args[1]:sub(1, 5), "/tmp/")
				helpers.assert_nil(io.open(runs[2].args[1], "rb"))
			end)
		end
	end)

	helpers.it("(ocr-full-disk) is not read when it could not be written whole", function()
		with_tesseract({}, function(Ocr, runs, log)
			local reason, path
			local tmpname = os.tmpname
			os.tmpname = function() path = tmpname(); return path end
			Session.with_environment({ XDG_RUNTIME_DIR = false }, function()
				local ok, failure = pcall(Files.watch, { full = "write" }, function()
					Ocr.recognize(IMAGE, { layout = "sparse" }, function(_, why) reason = why end)
				end)
				os.tmpname = tmpname
				helpers.assert_true(ok, tostring(failure))
			end)
			helpers.assert_eq(reason, "ocr_failed")
			helpers.assert_eq(#runs, 0, "tesseract never reads half a capture")
			helpers.assert_eq(log.levels(), "error")
			helpers.assert_nil(io.open(path, "rb"), "what was written is removed")
		end)
	end)
end)
