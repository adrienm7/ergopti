--- tests/unit/hotstrings/engine/template/test_template_providers.lua

--- ==============================================================================
--- MODULE: Hotstring Template Providers (Linux)
--- DESCRIPTION:
--- Every provider of the template contract against the fake operating system:
--- the value it returns and the reason it gives when the system cannot answer
--- (the clipboard, the selection with its terminal rule, the browser address
--- through the AT-SPI child, the window, the battery, the personal folder and
--- its real-path rule).
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.support.template_fakes")

local Providers = require("hotstrings.engine.template_providers")

--- Fetches one provider.
--- @param name string
--- @param argument string|nil
--- @param overrides table|nil Source overrides.
--- @return table entry `{ value }` or `{ reason }`
--- @return table calls
local function fetch(name, argument, overrides)
	local sources, calls = Fakes.sources(overrides)
	local values = Providers.fetch({ { name = name, argument = argument } }, {
		limits = { file_max_bytes = 65536 }, deadline_ms = 1500, now_ms = function() return 0 end, deps = sources })
	return values[name .. ":" .. (argument or "")], calls
end

helpers.describe("template providers: values (hotstring-templates)", function()
	helpers.it("reads the clipboard, the window, the user, the host and the language (hotstring-templates)", function()
		helpers.assert_eq(fetch("clipboard").value, "https://docs.google.com/spreadsheets/d/1AbC_dEf-9/edit#gid=0")
		helpers.assert_eq(fetch("title").value, "notes.txt - Editor")
		helpers.assert_eq(fetch("app").value, "org.example.Editor")
		helpers.assert_eq(fetch("user").value, "ada")
		helpers.assert_eq(fetch("host").value, "workstation")
		helpers.assert_eq(fetch("lang").value, "fr")
		helpers.assert_eq(fetch("locale").value, "fr-FR")
	end)

	helpers.it("takes the first battery's charge and refuses a machine without one (hotstring-templates)", function()
		helpers.assert_eq(fetch("battery").value, "87")
		helpers.assert_eq(fetch("battery", nil, { list_directory = function() return { "AC" } end }).reason, "unavailable")
	end)

	helpers.it("refuses the C locale and an unset one (hotstring-templates)", function()
		helpers.assert_eq(fetch("locale", nil, { getenv = function(name) return name == "LANG" and "C" or nil end }).reason, "unavailable")
		helpers.assert_eq(fetch("locale", nil, { getenv = function() return nil end }).reason, "unavailable")
		helpers.assert_eq(fetch("locale", nil, { getenv = function(name) return name == "LC_ALL" and "pt_BR.UTF-8@x" or nil end }).value, "pt-BR")
	end)

	helpers.it("keeps the clipboard history out: no Linux system keeps one (hotstring-templates)", function()
		helpers.assert_eq(fetch("clipboard_history", "1").reason, "not_supported")
	end)

	helpers.it("reads a personal field and names the reason when it cannot (hotstring-templates)", function()
		helpers.assert_eq(fetch("pi", "first_name").value, "value of first_name")
		helpers.assert_eq(fetch("pi", "first_name", { personal_field = function() return nil, "unavailable" end }).reason, "unavailable")
		helpers.assert_eq(fetch("pi", "iban", { personal_field = function() return nil, "not_found" end }).reason, "not_found")
	end)

	helpers.it("reports a source that raises as unavailable without its message (hotstring-templates)", function()
		local Logger = require("core.logger.engine.shim")
		local original, logged = Logger.error, {}
		Logger.error = function(_, format, ...) logged[#logged + 1] = string.format(format, ...) end
		local entry = fetch("title", nil, { focused = function() error("leaks /secret/path", 0) end })
		Logger.error = original
		helpers.assert_eq(entry.reason, "unavailable")
		helpers.assert_eq(#logged, 1)
		helpers.assert_eq(logged[1]:find("secret", 1, true), nil, "the error text is not logged")
	end)

	helpers.it("asks each source once however often a template names it (hotstring-templates)", function()
		local sources, calls = Fakes.sources()
		Providers.fetch({ { name = "clipboard" }, { name = "clipboard" } }, { limits = {}, deadline_ms = 1500,
			now_ms = function() return 0 end, deps = sources })
		helpers.assert_eq(#calls, 1)
	end)
end)

helpers.describe("template providers: the selection (hotstring-templates)", function()
	helpers.it("reads PRIMARY without a keystroke and treats an empty one as nothing selected (hotstring-templates)", function()
		helpers.assert_eq(fetch("selection").value, "selected words")
		local empty = fetch("selection", nil, { clipboard = { has_primary_reader = function() return true end,
			read_primary = function() return false, "", "empty" end } })
		helpers.assert_eq(empty.value, "", "an empty selection is a value; the template decides")
	end)

	helpers.it("copies and restores only where no PRIMARY reader exists (hotstring-templates)", function()
		local copied = fetch("selection", nil, { clipboard = { has_primary_reader = function() return false end,
			read_selection = function() return true, "copied words" end } })
		helpers.assert_eq(copied.value, "copied words")
		local none = fetch("selection", nil, { clipboard = { has_primary_reader = function() return false end,
			read_selection = function() return false, "", "no_selection" end } })
		helpers.assert_eq(none.value, "")
		local failed = fetch("selection", nil, { clipboard = { has_primary_reader = function() return false end,
			read_selection = function() return false, "", "copy_chord_failed" end } })
		helpers.assert_eq(failed.reason, "unavailable")
	end)

	helpers.it("never sends Ctrl+C to a terminal (hotstring-templates)", function()
		local pressed = false
		local entry = fetch("selection", nil, { is_terminal = function() return true end,
			clipboard = { has_primary_reader = function() return false end,
				read_selection = function() pressed = true; return true, "x" end } })
		helpers.assert_eq(entry.reason, "not_supported")
		helpers.assert_eq(pressed, false)
	end)
end)

helpers.describe("template providers: the browser address (hotstring-templates)", function()
	local BrowserUrl = require("platform.focus.browser_url")

	--- Runs the reader against a canned child output.
	--- @param output string|nil
	--- @param ok boolean|nil
	--- @return string|nil url
	--- @return string|nil reason
	--- @return string command
	local function read(output, ok)
		local command
		local url, reason = BrowserUrl.read(1500, { run = function(composed)
			command = composed
			return ok ~= false, output
		end })
		return url, reason, command
	end

	helpers.it("returns the address of the visible page (hotstring-templates)", function()
		local url, _, command = read("URL:https://example.org/a?b=c\n")
		helpers.assert_eq(url, "https://example.org/a?b=c")
		helpers.assert_true(command:find("timeout -s KILL 2s", 1, true) ~= nil, "the child is killed at the deadline")
		helpers.assert_true(command:find("browser_url_worker.lua", 1, true) ~= nil)
		local Timings = require("core.timing.engine.timings")
		helpers.assert_true(command:find(string.format("browser_url_worker.lua' %d %d ", Timings.count("hotstrings", "atspi_browser_walk_max_depth"),
			Timings.count("hotstrings", "atspi_browser_walk_max_nodes")), 1, true) ~= nil, "the child receives the registry walk limits")
	end)

	helpers.it("gives an honest reason for every way it cannot (hotstring-templates)", function()
		helpers.assert_eq(select(2, read("NONE:not_browser\n")), "no_browser_url")
		helpers.assert_eq(select(2, read("NONE:no_document\n")), "no_browser_url")
		helpers.assert_eq(select(2, read("NONE:no_bus\n")), "permission_missing")
		helpers.assert_eq(select(2, read("NONE:unsupported\n")), "not_supported")
		helpers.assert_eq(select(2, read("", false)), "unavailable", "a killed or failed child")
		helpers.assert_eq(select(2, read("garbage")), "unavailable")
	end)

	helpers.it("the real AT-SPI child starts, answers within the deadline and never invents an address (hotstring-templates)", function()
		-- Without a desktop (this suite) the child can only say it cannot: the
		-- point is that the file runs and prints one documented line.
		local url, reason = BrowserUrl.read(3000)
		helpers.assert_nil(url, "no browser window is active in a test run")
		local known = { no_browser_url = true, permission_missing = true, not_supported = true, unavailable = true }
		helpers.assert_true(known[reason] == true, "an honest reason: " .. tostring(reason))
	end)

	helpers.it("the provider forwards the reason (hotstring-templates)", function()
		local entry = fetch("url", nil, { browser_url = function() return nil, "permission_missing" end })
		helpers.assert_eq(entry.reason, "permission_missing")
	end)
end)

helpers.describe("template providers: the personal folder (hotstring-templates)", function()
	helpers.it("reads a file below the folder by its real path (hotstring-templates)", function()
		helpers.assert_eq(fetch("file", "notes/greeting.txt").value, "hello from a file")
	end)

	helpers.it("refuses a missing file, a link out of the folder, an oversize or non-UTF-8 file (hotstring-templates)", function()
		helpers.assert_eq(fetch("file", "absent.txt", { realpath = function(path) return path == "/config" and path or nil end }).reason, "not_found")
		helpers.assert_eq(fetch("file", "x.txt", { realpath = function(path) return path == "/config" and path or "/etc/hosts" end }).reason, "unavailable")
		helpers.assert_eq(fetch("file", "big.txt", { read_file = function() return nil, "too_large" end }).reason, "unavailable")
		helpers.assert_eq(fetch("file", "bin.txt", { read_file = function() return "\255\254", "ok" end }).reason, "unavailable")
		helpers.assert_eq(fetch("file", "x.txt", { realpath = function() return "/config-evil/x" end }).reason, "unavailable",
			"a sibling folder that merely starts with the same name is outside")
	end)
end)
