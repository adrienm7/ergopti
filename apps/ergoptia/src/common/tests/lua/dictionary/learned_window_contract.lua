--- common/tests/lua/dictionary/learned_window_contract.lua

--- The window of the learned words of macOS and Linux: it opens the shared page once the
--- words are started, and its export writes the file the user chose.
local helpers = require("tests.helpers")

local WINDOW = "dictionary.engine.learned_words_window"

--- The collaborators every system has.
local function doubles(host)
	return {
		["core.ui.ui.session_window"] = {
			new = function(spec)
				host.spec = spec
				return { open = function(_, create) host.owner = create() return true end,
					send = function(_, _, state) host.pushed = state end }
			end,
			page = function(_, bridge) return { bridge_name = bridge } end,
		},
		["dictionary.engine.learned_owner"] = {
			is_initialized = function() return host.started ~= false end, is_ready = function() return true end,
			limits = function() return { shortest = 3, longest = 40, export_file = "learned-words.txt", import_most_bytes = 64 } end,
			state = function() return "kept" end, list = function() return { { word = "zorblax", times = 3 } } end,
			never = function() return {} end, text = function() return "zorblax\t3\n" end,
			bring = function(text)
				host.brought = text
				return "", { added = 1, raised = 0, never = 0, known = 0, refused = 0, full = 0 }
			end,
		},
		["core.fs.adapters.file_system"] = { write = function(path, text)
			host.file = { path, text }
			return host.written
		end, read_bounded = function(path, most)
			host.asked = { path, most }
			return host.text, host.status or "ok"
		end },
	}
end

--- Runs body(host, window) with the window's collaborators recorded.
--- @param system table What the contract below is given.
--- @param body function
local function run_with_window(system, body)
	local host = { path = "/home/me/words.txt", written = true, settings = { correct = "off", completion = true, learn = true } }
	local modules, saved = doubles(host), {}
	for name, module in pairs(system.doubles(host)) do modules[name] = module end
	-- Loaded again, so that none keeps a double after its case.
	for _, name in ipairs({ "dictionary.engine.learned_page", "dictionary.engine.choices", WINDOW }) do modules[name] = false end
	for name, module in pairs(modules) do
		saved[name] = package.loaded[name] or false
		package.loaded[name] = module or nil
	end
	local ok, detail = xpcall(function() body(host, require(WINDOW)) end, debug.traceback)
	for name, module in pairs(saved) do package.loaded[name] = module or nil end
	if not ok then error(detail, 0) end
end

--- @param system table { bridge = function(host, window) -> the page's bridge,
---   doubles = function(host) -> the collaborators of this system alone, by module }
return function(system)
	local function with_window(body) run_with_window(system, body) end

	helpers.describe("the window of the learned words (learned-words-page)", function()
		helpers.it("opens the page and says whether words are being learned", function()
			with_window(function(host, Window)
				helpers.assert_eq(Window.open(), true)
				helpers.assert_eq({ host.spec.app_id, host.spec.receive }, { "learned_words", "receiveLearnedWords" })
				helpers.assert_eq(system.bridge(host, Window), "learned_words_bridge")
				helpers.assert_eq(host.owner.session:handle("ready").learning, true)
				host.settings.learn = false
				helpers.assert_eq(host.owner.session:handle("ready").learning, false, "its switch is off")
				host.settings.learn, host.settings.completion = true, false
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

		helpers.it("reads the file the user chose, or says why it cannot", function()
			with_window(function(host, Window)
				Window.open()
				local session = host.owner.session
				local function import()
					host.pushed, host.brought = nil, nil
					session:handle({ action = "import", session = session.token })
					return host.pushed and host.pushed.notice
				end
				host.text = "été\t3\n"
				helpers.assert_eq(import(), "imported")
				helpers.assert_eq({ host.brought, host.asked }, { "été\t3\n", { "/home/me/words.txt", 64 } })
				host.text = "\255\254z\0"
				helpers.assert_eq({ import(), host.brought }, { "import_not_text" })
				host.text, host.status = nil, "too_large"
				helpers.assert_eq(import(), "import_too_big")
				host.status = "absent"
				helpers.assert_eq(import(), "import_failed")
				host.path = nil
				helpers.assert_nil(import(), "a dialog closed says nothing")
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
end
