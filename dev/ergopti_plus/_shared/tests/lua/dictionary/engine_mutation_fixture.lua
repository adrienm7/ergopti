--- _shared/tests/lua/dictionary/engine_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Dictionary Engine Mutation Fixture
--- DESCRIPTION:
--- The engine over synthetic dictionaries, the languages in use and the
--- expected decisions shared by the dictionary engine mutation contracts.
--- ==============================================================================

--- @param helpers table The driver's test helpers.
--- @return table fixture
return function(helpers)
	local Dictionary = require("dictionary.engine")
	local Fixture = require("tests.lua.dictionary.dictionary_fixture")
	local F = { Dictionary = Dictionary, Fixture = Fixture }

	function F.raises(callback, message) Fixture.raises(helpers, callback, message) end

	--- An engine over synthetic dictionaries (language → sections).
	function F.engine_with(dictionaries, overrides)
		local languages = {}
		for language in pairs(dictionaries) do languages[#languages + 1] = language end
		table.sort(languages)
		local engine
		Fixture.with_files(Fixture.data_files(dictionaries), function(root)
			engine = Dictionary.new({ data_dir = root, languages = languages, constants = Fixture.constants(overrides),
				read_file = Fixture.read })
		end)
		return engine
	end

	--- The languages in use: `guards` defaults to the candidates.
	function F.active(candidates, guards)
		return { candidates = candidates, guards = guards or candidates, autocorrect = true }
	end
	F.EN, F.BOTH = F.active({ "en" }), F.active({ "en", "fr" })

	--- Asserts that the engine changes nothing, for `reason`.
	function F.assert_nothing(reason, result, actual_reason)
		helpers.assert_eq({ result = result, reason = actual_reason }, { reason = reason })
	end

	function F.correction(output, erase, kind, language)
		return { output = output, erase = erase, kind = kind, language = language,
			category = "test_category", section = "test_correction" }
	end
	function F.completion(output, erase, suffix, language)
		return { output = output, erase = erase, suffix = suffix, language = language,
			category = "test_category", section = "test_completion", accept_label_key = "test.accept" }
	end
	return F
end
