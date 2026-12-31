--- tests/unit/apps/test_dialogs_strings_mutation.lua

--- ==============================================================================
--- MODULE: Linux Bundled App Dialogs and Strings Tests
--- DESCRIPTION:
--- Pins apps/dialogs.lua (the exact host words of each dialog, cancel against
--- failure, the real shell receipt) and apps/strings.lua (locale fallback,
--- placeholders and refusals) on real files.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dialogs = require("apps.dialogs")
local Strings = require("apps.strings")
local quote = require("core.text.engine.utils_core").shell_quote
local APP = require("core.text._generated.identifiers").product_names.app

local function work_dir()
	local pipe = assert(io.popen(helpers.program("mktemp") .. " -d"))
	local dir = pipe:read("*l")
	pipe:close()
	return dir
end

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	file:write(text)
	file:close()
end

local function with_dir(body)
	local dir = work_dir()
	local ok, err = pcall(body, dir)
	os.execute("rm -rf " .. quote(dir))
	if not ok then error(err, 0) end
end





-- ===============================
-- ===============================
-- ======= 1/ Dialog words =======
-- ===============================
-- ===============================

--- A dialog owner over a recording runner.
local function recorded(answer, status)
	local lines = {}
	local state = { answer = answer or "typed\n", status = status or 0 }
	local dialogs = Dialogs.new({
		command = function() return "HOST" end,
		run = function(line)
			lines[#lines + 1] = line
			return state.answer, state.status
		end,
	})
	return dialogs, lines, state
end

local function line(words)
	local text = "HOST"
	for _, word in ipairs(words) do text = text .. " " .. quote(word) end
	return text .. " 2>/dev/null"
end

--- The words each dialog hands its host.
local function word_vectors()
helpers.it("passes exactly the entry's words, with and without options", function()
	local dialogs, lines = recorded()
	helpers.assert_eq(dialogs.entry("T", "x y"), "typed")
	helpers.assert_eq(dialogs.entry("T", "x", { hidden = true, initial = "i'", ok = "O", cancel = "C" }), "typed")
	helpers.assert_eq(lines, {
		line({ "--entry", "--no-markup", "--title=" .. APP .. " — T", "--text=x y", "--entry-text=" }),
		line({ "--entry", "--no-markup", "--title=" .. APP .. " — T", "--text=x", "--entry-text=i'", "--hide-text",
			"--ok-label=O", "--cancel-label=C" }),
	})
end)

helpers.it("passes exactly the question's and each message's words", function()
	local dialogs, lines = recorded()
	helpers.assert_eq(dialogs.question("T", "q"), true)
	helpers.assert_eq(dialogs.question("T", "q", "Y", "N"), true)
	for _, kind in ipairs({ "info", "warning", "error" }) do
		helpers.assert_eq(dialogs.message(kind, "T", "m"), true)
	end
	helpers.assert_eq(dialogs.message("info", "T", "m", "Y", "N"), true)
	local function message(kind, ...)
		local words = { "--" .. kind, "--no-markup", "--title=" .. APP .. " — T", "--text=m" }
		for _, word in ipairs({ ... }) do words[#words + 1] = word end
		return line(words)
	end
	helpers.assert_eq(lines, {
		line({ "--question", "--no-markup", "--title=" .. APP .. " — T", "--text=q" }),
		line({ "--question", "--no-markup", "--title=" .. APP .. " — T", "--text=q", "--ok-label=Y", "--cancel-label=N" }),
		message("info"), message("warning"), message("error"),
		message("info", "--ok-label=Y", "--cancel-label=N"),
	})
end)

helpers.it("refuses an unknown message kind before opening anything", function()
	local dialogs, lines = recorded()
	local ok, err = pcall(dialogs.message, "question", "T", "m")
	helpers.assert_eq(ok, false)
	helpers.assert_contains(err, "unknown message kind")
	helpers.assert_eq(lines, {})
end)
end


--- The chooser, the answers and the default host.
local function answer_vectors()
helpers.it("passes exactly the file chooser's words and treats an empty choice as none", function()
	local dialogs, lines, state = recorded("/f\n")
	helpers.assert_eq(dialogs.file("T"), "/f")
	helpers.assert_eq(dialogs.file("T", { filename = "/s/", filter = "*.x" }), "/f")
	helpers.assert_eq(lines, {
		line({ "--file-selection", "--title=" .. APP .. " — T" }),
		line({ "--file-selection", "--title=" .. APP .. " — T", "--filename=/s/", "--file-filter=*.x" }),
	})
	state.answer = "\n"
	helpers.assert_nil(dialogs.file("T"))
	state.status = 1
	state.answer = "/partial\n"
	helpers.assert_nil(dialogs.file("T"))
end)

helpers.it("removes only the final newline of an answer", function()
	local dialogs, _, state = recorded("a\nb\n\n")
	helpers.assert_eq(dialogs.entry("T", "x"), "a\nb\n")
	state.answer = "bare"
	helpers.assert_eq(dialogs.entry("T", "x"), "bare")
end)

helpers.it("reads status 1 as the user's cancel and any other failure as an error", function()
	local dialogs, _, state = recorded("partial\n", 1)
	helpers.assert_nil(dialogs.entry("T", "x"))
	helpers.assert_eq(dialogs.question("T", "x"), false)
	helpers.assert_eq(dialogs.message("info", "T", "x"), false)
	for _, status in ipairs({ 2, 69, 127 }) do
		state.status = status
		local ok, err = pcall(dialogs.entry, "T", "x")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "the native dialog could not open (status " .. status .. ")")
	end
end)

helpers.it("runs the app's own dialog host by default", function()
	local seen
	local previous = package.loaded["core.ui.ui.native_dialog"]
	package.loaded["core.ui.ui.native_dialog"] = { EXIT_CANCELLED = 1, command = function() return "OWNED" end }
	local ok, err = pcall(function()
		local module = helpers.fresh_module("apps.dialogs")
		module.new({ run = function(command) seen = command; return "", 0 end }).question("T", "q")
	end)
	package.loaded["core.ui.ui.native_dialog"] = previous
	if not ok then error(err, 0) end
	helpers.assert_eq(seen:sub(1, 6), "OWNED ")
end)
end


helpers.describe("Bundled app dialogs: host words", function()
	word_vectors()
	answer_vectors()
end)


helpers.describe("Bundled app dialogs: real shell receipt", function()
	--- A real host script standing in for the dialog window.
	local function host(dir, body)
		write(dir .. "/host", body)
		return Dialogs.new({ command = function() return "/bin/sh " .. quote(dir .. "/host") end })
	end

	helpers.it("returns the whole output and the child's own status", function()
		with_dir(function(dir)
			helpers.assert_eq(host(dir, "printf 'one\\ntwo\\n'; exit 0\n").entry("T", "x"), "one\ntwo")
			helpers.assert_eq(host(dir, "printf 'no newline'\n").entry("T", "x"), "no newline")
			helpers.assert_eq(host(dir, "exit 0\n").entry("T", "x"), "")
			helpers.assert_nil(host(dir, "printf 'late'; exit 1\n").entry("T", "x"))
			local ok, err = pcall(host(dir, "exit 42\n").entry, "T", "x")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "(status 42)")
		end)
	end)

	helpers.it("fails when the shell leaves no receipt", function()
		local dialogs = Dialogs.new({ command = function() return "exit 0;" end })
		local ok, err = pcall(dialogs.entry, "T", "x")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "(status nil)")
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Locale strings =======
-- =================================
-- =================================

helpers.describe("Bundled app strings", function()
	local function catalogues(dir)
		write(dir .. "/en.json", '{"a":"A {1} {2}","b":"B","only":"English","n":"{@app} {name} {3}","t":"T"}')
		write(dir .. "/fr.json", '{"a":"Ah {2}-{1}","b":"Bé","t":7}')
		write(dir .. "/de.json", "not json")
		write(dir .. "/it.json", "3")
		write(dir .. "/FR.json", '{"b":"upper"}')
		write(dir .. "/fra.json", '{"b":"long"}')
		write(dir .. "/x1.json", '{"b":"digit"}')
	end

	helpers.it("reads the locale, and English for a key it lacks", function()
		with_dir(function(dir)
			catalogues(dir)
			local get = Strings.load(dir, "fr")
			helpers.assert_eq(get("a", "x", 5), "Ah 5-x")
			helpers.assert_eq(get("b"), "Bé")
			helpers.assert_eq(get("only"), "English")
			helpers.assert_eq(get("t"), "T", "a non-text value falls back to English")
		end)
	end)

	helpers.it("reads English for no, unknown, unreadable or ill-formed locale codes", function()
		with_dir(function(dir)
			catalogues(dir)
			for _, locale in ipairs({ false, "en", "zz", "de", "it", "FR", "fra", "x1", "f", "" }) do
				helpers.assert_eq(Strings.load(dir, locale or nil)("b"), "B", tostring(locale))
			end
		end)
	end)

	helpers.it("fills numbered slots, keeps unfilled ones and names the product", function()
		with_dir(function(dir)
			catalogues(dir)
			local get = Strings.load(dir)
			helpers.assert_eq({ get("a", false) }, { "A false {2}" })
			helpers.assert_eq(get("a", "p%1", "q"), "A p%1 q")
			local app = require("core.text._generated.identifiers").product_names.app
			helpers.assert_eq(get("n"), app .. " {name} {3}")
		end)
	end)

	helpers.it("refuses a missing key, an unreadable English catalogue and a relative folder", function()
		with_dir(function(dir)
			catalogues(dir)
			local ok, err = pcall(Strings.load(dir, "fr"), "nowhere")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "missing locale key: nowhere")
			for _, content in ipairs({ false, "{", '"text"' }) do
				if content then write(dir .. "/en.json", content) else os.remove(dir .. "/en.json") end
				ok, err = pcall(Strings.load, dir, "fr")
				helpers.assert_eq(ok, false, tostring(content))
				helpers.assert_contains(err, "the English locale catalogue is unreadable: " .. dir .. "/en.json")
			end
		end)
		for _, folder in ipairs({ "locales", "", 3 }) do
			local ok, err = pcall(Strings.load, folder, "fr")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "the locales folder must be absolute")
		end
	end)
end)
