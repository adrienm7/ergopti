--- tests/unit/dictionary/test_learned_words_page.lua

--- The page of the learned words: the shared contract, and its window on Linux.
local helpers = require("tests.helpers")
require("tests.lua.dictionary.learned_session_contract")(helpers)

local REPLACED = { "core.ui.ui.session_window", "dictionary.engine.learned_words_window", "dictionary.engine.learned_owner",
	"core.ui.ui.async_dialog", "core.fs.adapters.file_system", "dictionary.engine.dictionary_settings" }

--- Runs body(host) with the window's collaborators recorded.
local function with_window(body)
	local saved = {}
	for _, name in ipairs(REPLACED) do saved[name] = package.loaded[name] end
	local host = { path = "/home/me/words.txt", written = true, settings = { autocorrect = false, completion = true } }
	package.loaded["core.ui.ui.session_window"] = {
		new = function(spec)
			host.spec = spec
			return { open = function(_, create) host.owner = create() return true end,
				send = function(_, _, state) host.pushed = state end }
		end,
		page = function(_, bridge) return { bridge_name = bridge } end,
	}
	package.loaded["dictionary.engine.learned_owner"] = {
		is_initialized = function() return host.started ~= false end, is_ready = function() return true end,
		limits = function() return { shortest = 3, longest = 40, export_file = "learned-words.txt" } end, state = function() return "kept" end,
		list = function() return { { word = "zorblax", times = 3 } } end,
	}
	package.loaded["core.ui.ui.async_dialog"] = { choose_path = function(_, options, on_answer)
		host.offered = options.start
		on_answer(host.path)
	end }
	package.loaded["dictionary.engine.dictionary_settings"] = { current = function() return host.settings end }
	package.loaded["core.fs.adapters.file_system"] = { write = function(path, text)
		host.file = { path, text }
		return host.written
	end }
	package.loaded["dictionary.engine.learned_words_window"] = nil
	local ok, detail = xpcall(function() body(host, require("dictionary.engine.learned_words_window")) end, debug.traceback)
	for _, name in ipairs(REPLACED) do package.loaded[name] = saved[name] end
	if not ok then error(detail, 0) end
end

helpers.describe("the window of the learned words (learned-words-page)", function()
	helpers.it("opens the page and says whether words are being learned", function()
		with_window(function(host, Window)
			helpers.assert_eq(Window.open(), true)
			helpers.assert_eq({ host.spec.app_id, host.spec.receive }, { "learned_words", "receiveLearnedWords" })
			helpers.assert_eq(Window.bridge_name, require("core.ui.ui.webkit_host").APP_BRIDGES.learned_words)
			helpers.assert_eq(host.owner.session:handle("ready").learning, true)
			host.settings.completion = false
			helpers.assert_eq(host.owner.session:handle("ready").learning, false)
		end)
	end)

	helpers.it("writes the words where the user chose, and says how it ended", function()
		with_window(function(host, Window)
			Window.open()
			local session = host.owner.session
			local function export()
				host.pushed, host.file = nil, nil
				session:handle({ action = "export", session = session.token })
				return host.pushed and host.pushed.notice
			end
			helpers.assert_eq(export(), "exported")
			helpers.assert_eq(host.file, { "/home/me/words.txt", "zorblax\t3\n" })
			helpers.assert_true(host.offered:find(".txt", 1, true) ~= nil, "a text file is offered")
			host.written = false
			helpers.assert_eq(export(), "export_failed")
			host.path = nil
			helpers.assert_nil(export(), "a dialog closed says nothing")
			helpers.assert_nil(host.file)
		end)
	end)

	helpers.it("stays closed until the words are started", function()
		with_window(function(host, Window)
			host.started = false
			helpers.assert_eq(Window.open(), false)
			helpers.assert_nil(host.owner)
		end)
	end)
end)
