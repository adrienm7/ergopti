--- common/tests/lua/dictionary/system_languages_contract.lua

--- ==============================================================================
--- MODULE: Languages Of The Computer Contract (Shared)
--- DESCRIPTION:
--- A choice of languages means the same on every system: macOS and Linux replay
--- common/tests/corpus/dictionary/system_languages_vectors.json here, Windows in
--- test_system_languages.ahk. And the word engine is given those languages.
--- ==============================================================================

return function(helpers)
	local Json = require("core.text.engine.json")
	local SystemLanguages = require("dictionary.engine.system_languages")
	local NativePath = require("core.fs.engine.native_path")
	local shared = debug.getinfo(1, "S").source:gsub("^@", "")
	for _ = 1, 4 do shared = assert(NativePath.dirname(shared)) end
	local handle = assert(io.open(shared .. "/tests/corpus/dictionary/system_languages_vectors.json", "rb"))
	local document = assert(Json.decode(handle:read("*a")))
	handle:close()

	--- The text of a file of the dictionary data.
	local function data(name)
		local file = assert(io.open(shared .. "/dictionary/data/" .. name, "rb"))
		local text = file:read("*a")
		file:close()
		return text
	end

	helpers.describe("languages of the computer", function()
		helpers.it("a computer in a language without words is corrected in none", function()
			local Service = require("dictionary.engine.words.service")
			local Keys = require("dictionary.engine.words.data.keys")
			local words = Service.new({ charset = data("charset.txt"), rules = data("context.toml"), keys = Keys.of_rows({}) })
			local offered = SystemLanguages.resolved(SystemLanguages.of_the_system(), { "sv-SE" }, document.with_words)
			words:set_languages(offered, {})
			for _, typed in ipairs({ "bonjuor", "teh", "jag har" }) do
				helpers.assert_eq(words:correct(typed, "auto", " "), nil, typed)
			end
		end)

		helpers.it("a choice means the languages of the shared cases", function()
			helpers.assert_true(#document.cases > 0)
			for _, case in ipairs(document.cases) do
				helpers.assert_eq(SystemLanguages.resolved(case.chosen, case.locales, document.with_words), case.languages, case.name)
			end
		end)

		helpers.it("knows a choice that follows the computer", function()
			helpers.assert_eq(SystemLanguages.follows(SystemLanguages.of_the_system()), true)
			helpers.assert_eq(SystemLanguages.follows({ "fr" }), false)
			helpers.assert_eq(SystemLanguages.follows({}), false)
		end)
	end)
end
