--- tests/unit/platform/system/vision/test_tesseract_output.lua

--- ==============================================================================
--- MODULE: What Tesseract Prints, What It Is Asked With
--- DESCRIPTION:
--- The words and boxes read from its table, the languages read from its list
--- and those chosen for an interface language, and the picture written for it,
--- which is reported as written only when the disk took all of it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("tests.support.platform.system_files")
local Paths = require("core.fs.engine.paths")
local Ocr = require("platform.system.vision.tesseract_ocr")

local HEADER = "level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext\n"

--- One row of the table.
local function row(level, confidence, text) return level .. "\t1\t2\t3\t4\t5\t60\t70\t80\t90\t" .. confidence .. "\t" .. text .. "\n" end

--- The words' texts, joined.
local function texts(words)
	local out = {}
	for index, word in ipairs(words) do out[index] = word.text end
	return table.concat(out, ",")
end

helpers.describe("tesseract output: words", function()
	helpers.it("reads a word with its box, its confidence and its line", function()
		helpers.assert_eq(Ocr.parse_tsv(HEADER .. row(5, "87.5", " Autoriser ")), {
			{ text = "Autoriser", x = 60, y = 70, width = 80, height = 90, confidence = 0.875, line = "2.3.4" },
		})
	end)

	helpers.it("keeps words only: rows of words, with a text and a confidence", function()
		local text = HEADER .. row(4, "90", "a-line") .. row(6, "90", "deeper") .. row(5, "0", "zero") .. row(5, "-1", "none")
			.. row(5, "unknown", "garbled") .. row(5, "90", "  ") .. "5\t1\t2\t3\t4\t5\t60\t70\t80\t90\t95\n" .. row(5, "90", "last")
		helpers.assert_eq(texts(Ocr.parse_tsv(text)), "zero,last", "a confidence of 0 is one, -1 is none")
		helpers.assert_eq(texts(Ocr.parse_tsv(row(5, "90", "first") .. row(5, "90", "second"))), "second", "the first row is the header")
		helpers.assert_eq(#Ocr.parse_tsv(""), 0)
		local refusal = helpers.assert_throws(function() Ocr.parse_tsv(nil) end, "no text")
		helpers.assert_contains(tostring(refusal), "the TSV output is a string")
	end)
end)

helpers.describe("tesseract output: languages", function()
	helpers.it("reads the installed languages, without the script detector", function()
		helpers.assert_eq(Ocr.parse_languages('List of available languages in "/usr/share" (3):\neng\r\n fra \nosd\n  \n'), { "eng", "fra" })
		helpers.assert_eq(Ocr.parse_languages(""), {})
	end)

	helpers.it("asks for the interface language, then English, as far as they are installed", function()
		local cases = {
			{ "fr", { "eng", "fra" }, "fra+eng" }, { "en", { "eng", "fra" }, "eng" }, { "fr", { "eng" }, "eng" },
			{ "fr", { "fra", "deu" }, "fra" }, { "fr", { "deu", "spa" }, "deu+spa" }, { "xx", { "eng", "fra" }, "eng" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Ocr.languages_for(case[1], case[2]), case[3], case[1] .. " among " .. table.concat(case[2], ","))
		end
		helpers.assert_nil(Ocr.languages_for("fr", {}), "no language is installed")
		local refusal = helpers.assert_throws(function() Ocr.languages_for("fr", nil) end, "no list")
		helpers.assert_contains(tostring(refusal), "the installed languages are a list")
	end)

	helpers.it("reads the shared language table and leaves no file open", function()
		local shared
		helpers.assert_eq(Files.watch({}, function() shared = Ocr.language_table() end), 0)
		helpers.assert_eq(shared.fallback, "en")
		helpers.assert_eq(shared.languages.fr.tesseract, "fra")
	end)

	helpers.it("stops on a language table that is no JSON", function()
		local path, original = os.tmpname(), Paths.shared
		local file = assert(io.open(path, "wb"))
		file:write("{ broken")
		file:close()
		Paths.shared = function() return path end
		local ok, refusal = pcall(Ocr.language_table)
		Paths.shared = original
		os.remove(path)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(tostring(refusal), "ocr_languages.json is not valid JSON")
	end)
end)

helpers.describe("tesseract output: the picture it reads", function()
	local image = { width = 3, height = 2, pixels = { 0, 10, 255, 1, 2, 3 } }

	helpers.it("writes the gray pixels as a binary PGM", function()
		local path = os.tmpname()
		local ok, reason
		local open = Files.watch({}, function() ok, reason = Ocr.write_pgm(image, path) end)
		local file = assert(io.open(path, "rb"))
		local bytes = file:read("*a")
		file:close()
		os.remove(path)
		helpers.assert_eq(ok, true)
		helpers.assert_nil(reason)
		helpers.assert_eq(open, 0)
		helpers.assert_eq(bytes, "P5\n3 2\n255\n\0\10\255\1\2\3")
	end)

	helpers.it("(ocr-full-disk) says when the picture is not written, or not whole", function()
		local ok, reason = Ocr.write_pgm(image, "/nonexistent/capture.pgm")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "/nonexistent/capture.pgm")
		for _, call in ipairs({ "write", "first write", "close" }) do
			local path = os.tmpname()
			local open = Files.watch({ full = call }, function() ok, reason = Ocr.write_pgm(image, path) end)
			os.remove(path)
			helpers.assert_eq(ok, false, "a disk full at the " .. call)
			helpers.assert_eq(reason, "No space left on device", call)
			helpers.assert_eq(open, 0, call)
		end
	end)
end)
