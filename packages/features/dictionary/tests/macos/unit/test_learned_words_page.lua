--- tests/unit/dictionary/test_learned_words_page.lua

--- The page of the learned words: the shared contract, and its window on macOS.
require("tests.lua.dictionary.learned_session_contract")
require("tests.lua.dictionary.learned_window_contract")({
	bridge = function(host) return host.spec.bridge end,
	doubles = function(host)
		return {
			["core.ui.adapters.file_panel"] = { save_file = function(_, name)
				host.offered = name
				return host.path
			end, choose_file = function(_, kind)
				host.kind = kind
				return host.path
			end },
			["dictionary.engine.dictionary_layer"] = { settings = function() return host.settings end },
		}
	end,
})
