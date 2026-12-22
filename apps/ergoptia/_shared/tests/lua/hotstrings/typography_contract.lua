--- _shared/tests/lua/hotstrings/typography_contract.lua

--- The shared typography rules (hotstrings/engine/dynamic/typography.lua) answer every
--- vector of _shared/tests/corpus/hotstrings/typography_vectors.json with the
--- shipped data. The AutoHotkey and TypeScript ports read the same file.
return function(helpers)
	local Json = require("core.text.engine.json")
	local Typography = require("hotstrings.engine.dynamic.typography")
	local Replay = require("tests.lua.hotstrings.typography_replay")
	local NativePath = require("core.fs.engine.native_path")
	local source = debug.getinfo(1, "S").source:gsub("^@", "")
	local shared = NativePath.dirname(assert(NativePath.dirname(assert(NativePath.dirname(assert(NativePath.dirname(source)))))))
	assert(shared, "the shared tree must enclose this contract")

	local function decode(path)
		local handle = assert(io.open(shared .. path, "rb"), "missing " .. path)
		local text = handle:read("*a")
		handle:close()
		return assert(Json.decode(text), path .. " is not JSON")
	end

	local rules = Typography.compile(decode("/hotstrings/data/typography.json"))
	local corpus = decode("/tests/corpus/hotstrings/typography_vectors.json")
	assert(#corpus.vectors > 0 and #corpus.neutral > 0 and #corpus.correct > 0, "the vector corpus must not be empty")

	helpers.describe("typography while typing", function()
		for _, vector in ipairs(corpus.vectors) do
			helpers.it(vector.name, function()
				helpers.assert_eq((Replay.run(Typography, rules, vector.typed, vector.settings)), vector.screen)
			end)
		end
		for _, group in ipairs({ "neutral", "correct" }) do
			for index, text in ipairs(corpus[group]) do
				helpers.it(group .. " text " .. index .. " never changes", function()
					helpers.assert_eq((Replay.run(Typography, rules, text)), text)
				end)
			end
		end

		helpers.it("shows in the first-run wizard what typing really gives", function()
			for language, profile in pairs(rules.data.languages) do
				helpers.assert_eq((Replay.run(Typography, rules, profile.example.typed, { language = language })),
					profile.example.shown, language)
				helpers.assert_eq((Replay.run(Typography, rules, profile.example.shown, { language = language })),
					profile.example.shown, language .. ": correct text never changes")
			end
			for _, code in ipairs(decode("/core/i18n/data/locale_order.json").order) do
				helpers.assert_true(rules.data.languages[code] ~= nil, "every interface language has rules: " .. code)
			end
		end)

		helpers.it("asks for the buffer only when a rule reads it", function()
			local engine = Typography.new(rules, { language = "fr", apostrophe = true, quotes = true,
				spaces = true, ellipsis = true, dashes = true })
			local reads = 0
			local function before()
				reads = reads + 1
				return "mot"
			end
			for letter in ("abcdefghijklmnopqrstuvwxyzéàç0123456789,-"):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
				helpers.assert_eq(engine:typed(letter, before, false, true), nil)
			end
			helpers.assert_eq(reads, 0, "a letter, a digit, a comma or a hyphen must not read the text")
			helpers.assert_eq(engine:typed("?", before, false, true).insert, "\226\128\175?")
			helpers.assert_eq(reads, 1)
		end)

		helpers.it("refuses an unknown language", function()
			helpers.assert_eq(pcall(Typography.new, rules, { language = "klingon" }), false)
		end)
	end)
end
