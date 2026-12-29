--- tests/unit/dictionary/test_learned_words_page.lua

--- The page of the learned words: the shared contract, and its window on Linux.
require("tests.lua.dictionary.learned_session_contract")
require("tests.lua.dictionary.learned_window_contract")({
	-- The manager opens a page only for the bridge its host names.
	bridge = function(_, window)
		return window.bridge_name == require("core.ui.ui.webkit_host").APP_BRIDGES.learned_words and window.bridge_name
	end,
	doubles = function(host)
		return {
			["core.ui.ui.async_dialog"] = { choose_path = function(_, options, on_answer)
				host.offered = options.start
				on_answer(host.path)
			end },
			["dictionary.engine.dictionary_settings"] = { current = function() return host.settings end },
		}
	end,
})
