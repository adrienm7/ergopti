--- tests/unit/hotstrings/engine/template/test_providers_edges.lua

--- ==============================================================================
--- MODULE: Template Provider Boundaries (Linux)
--- DESCRIPTION:
--- The limits of each provider against the fake system: the locale variables
--- in their order, the battery chosen, every answer of a personal file, what
--- each source is handed, the deadline to the millisecond and its diagnostics.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local Fakes = require("tests.support.template_fakes")
local Providers = require("hotstrings.engine.template.providers")

--- Fetches one provider from the fake system.
local function fetch(name, argument, overrides)
	local sources = Fakes.sources(overrides)
	local values = Providers.fetch({ { name = name, argument = argument } }, {
		limits = { file_max_bytes = 4096 }, deadline_ms = 1500, now_ms = function() return 0 end, deps = sources })
	return values[name .. ":" .. (argument or "")]
end

--- The locale tag of an environment.
local function locale(environment)
	return fetch("locale", nil, { getenv = function(name) return environment[name] end })
end

--- The battery charge of a fake power-supply directory.
--- @param supplies table name -> { type, capacity }
--- @param order table Names as the directory lists them.
local function battery(supplies, order)
	return fetch("battery", nil, {
		list_directory = function(path) return path == "/sys/class/power_supply" and order or {} end,
		read_small = function(path)
			local name, leaf = path:match("^/sys/class/power_supply/([^/]+)/(%a+)$")
			return name and supplies[name] and supplies[name][leaf]
		end,
	})
end

helpers.describe("template provider boundaries (hotstring-templates)", function()
	helpers.it("takes the locale from LC_ALL, then LC_MESSAGES, then LANG (hotstring-templates)", function()
		helpers.assert_eq(locale({ LC_ALL = "de_DE", LC_MESSAGES = "it_IT", LANG = "fr_FR" }), { value = "de-DE" })
		helpers.assert_eq(locale({ LC_ALL = "", LC_MESSAGES = "it_IT", LANG = "fr_FR" }), { value = "it-IT" })
		helpers.assert_eq(locale({ LANG = "de_AT@euro" }), { value = "de-AT" })
		helpers.assert_eq(locale({ LANG = "eo" }), { value = "eo" })
		helpers.assert_eq(locale({ LC_ALL = "C.UTF-8", LANG = "fr_FR" }), { reason = "unavailable" })
		helpers.assert_eq(locale({ LANG = "POSIX" }), { reason = "unavailable" })
		helpers.assert_eq(locale({ LC_ALL = 7, LANG = "fr_CA.UTF-8" }), { value = "fr-CA" })
	end)

	helpers.it("takes the first battery by name that states a charge (hotstring-templates)", function()
		local supplies = {
			AC = { type = "Mains\n", capacity = "1\n" },
			BAT0 = { type = "Battery\n", capacity = "unknown\n" },
			BAT1 = { type = "Battery\n", capacity = "  042\n" },
			BAT2 = { type = "Battery\n", capacity = "9\n" },
			UPS = { type = "USB Battery\n", capacity = "77\n" },
		}
		helpers.assert_eq(battery(supplies, { "UPS", "BAT2", "BAT1", "BAT0", "AC" }), { value = "42" })
		helpers.assert_eq(battery(supplies, { "UPS", "AC" }), { reason = "unavailable" })
		helpers.assert_eq(battery({ BAT0 = { type = "Battery\n" } }, { "BAT0" }), { reason = "unavailable" })
		helpers.assert_eq(battery({ BAT0 = { capacity = "50" } }, { "BAT0" }), { reason = "unavailable" })
	end)

	helpers.it("reads a personal file by the real path of the folder and of the file (hotstring-templates)", function()
		local read
		local entry = fetch("file", "a.txt", {
			realpath = function(path) return ({ ["/config"] = "/real", ["/real/a.txt"] = "/real/sub/a.txt" })[path] end,
			read_file = function(path, max_bytes) read = { path, max_bytes }; return "body", "ok" end,
		})
		helpers.assert_eq(entry, { value = "body" })
		helpers.assert_eq(read, { "/real/sub/a.txt", 4096 })
	end)

	helpers.it("gives the reason a personal file cannot be typed (hotstring-templates)", function()
		helpers.assert_eq(fetch("file", "a", { realpath = function() return nil end }), { reason = "unavailable" })
		helpers.assert_eq(fetch("file", "a", { read_file = function() return nil, "absent" end }), { reason = "not_found" })
		helpers.assert_eq(fetch("file", "a", { read_file = function() return "partial", "error" end }),
			{ reason = "unavailable" })
		helpers.assert_eq(fetch("file", "a", { read_file = function() return nil, "ok" end }), { reason = "unavailable" })
		helpers.assert_eq(fetch("file", "a", { read_file = function() return "", "ok" end }), { value = "" })
	end)

	helpers.it("reports the user, the host, the language and the clipboard only when it has them (hotstring-templates)", function()
		helpers.assert_eq(fetch("user", nil, { getenv = function(name) return name == "LOGNAME" and "bob" or nil end }),
			{ value = "bob" })
		helpers.assert_eq(fetch("user", nil, { getenv = function() return "" end }), { reason = "unavailable" })
		helpers.assert_eq(fetch("host", nil, { read_small = function() return nil end }), { reason = "unavailable" })
		helpers.assert_eq(fetch("host", nil, { read_small = function() return "my host \r\n" end }), { value = "my host" })
		for _, answer in ipairs({ "", 7 }) do
			helpers.assert_eq(fetch("lang", nil, { language = function() return answer end }), { reason = "unavailable" })
		end
		helpers.assert_eq(fetch("clipboard", nil, { clipboard = { read_checked = function() return false, "stale" end } }),
			{ reason = "unavailable" })
		helpers.assert_eq(fetch("title", nil, { focused = function() return {} end }), { reason = "unavailable" })
		helpers.assert_eq(fetch("app", nil, { focused = function() return { appId = 3 } end }), { reason = "unavailable" })
	end)
end)

helpers.describe("template provider sources and deadline (hotstring-templates)", function()
	helpers.it("hands each selection source what it needs (hotstring-templates)", function()
		local emit, sleep, asked, got = function() end, function() end, nil, nil
		local entry = fetch("selection", nil, {
			emit_combo = emit, sleep_ms = sleep,
			focused = function() return { appId = "term.app" } end,
			is_terminal = function(app_id) asked = app_id; return false end,
			clipboard = { has_primary_reader = function() return false end,
				read_selection = function(...) got = { ... }; return true, "s" end },
		})
		helpers.assert_eq(entry, { value = "s" })
		helpers.assert_eq(asked, "term.app")
		helpers.assert_true(got[1] == emit and got[2] == sleep, "the copy gets the chord and the pause")
	end)

	helpers.it("treats a failed PRIMARY read as nothing selected (hotstring-templates)", function()
		helpers.assert_eq(fetch("selection", nil, { clipboard = { has_primary_reader = function() return true end,
			read_primary = function() return false, "error text" end } }), { value = "" })
	end)

	helpers.it("gives the browser the time left and stops at the deadline exactly (hotstring-templates)", function()
		local times, asked = { 1000, 1040, 1100, 1099 }, {}
		local function now() return table.remove(times, 1) end
		local sources = Fakes.sources({ browser_url = function(left) asked[#asked + 1] = left; return "u" .. left end })
		local values
		local lines = Seams.logs(function()
			values = Providers.fetch({ { name = "url" }, { name = "app" }, { name = "url", argument = "x" } },
				{ limits = {}, deadline_ms = 100, now_ms = now, deps = sources })
		end)
		helpers.assert_eq(values["url:"], { value = "u60" })
		helpers.assert_eq(values["app:"], { reason = "cancelled" })
		helpers.assert_eq(values["url:x"], { value = "u1" })
		helpers.assert_eq(asked, { 60, 1 })
		helpers.assert_eq(Seams.level(lines, "warn"), { "The template deadline passed before 'app' was read." })
	end)

	helpers.it("answers an absent source without reporting a fault (hotstring-templates)", function()
		local cases = {
			{ "file", "a", { realpath = function() return nil end } },
			{ "host", nil, { read_small = function() return nil end } },
		}
		for _, case in ipairs(cases) do
			local lines = Seams.logs(function() fetch(case[1], case[2], case[3]) end)
			helpers.assert_eq(Seams.level(lines, "error"), {}, case[1])
		end
	end)

	helpers.it("reads no file for a variable it has no source for (hotstring-templates)", function()
		local entry
		Seams.logs(function() entry = fetch("weather", "notes/greeting.txt") end)
		helpers.assert_eq(entry, { reason = "unavailable" })
	end)

	helpers.it("logs under its own name (hotstring-templates)", function()
		helpers.assert_eq(Seams.tags(function() fetch("weather") end), { "hotstrings.engine.template.providers" })
	end)

	helpers.it("reports a variable it has no source for (hotstring-templates)", function()
		local entry
		local lines = Seams.logs(function() entry = fetch("weather") end)
		helpers.assert_eq(entry, { reason = "unavailable" })
		helpers.assert_eq(Seams.level(lines, "error"), { "The source of 'weather' raised." })
	end)
end)
