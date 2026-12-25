--- tests/unit/layouts/adapters/input_source/test_input_source_switch_refusals.lua

--- ==============================================================================
--- MODULE: Input Source Switch — every way a reading or a switch fails
--- DESCRIPTION:
--- A pause, a resume and a quit all wait on the switch's callback: each failure
--- must reach it exactly once, with the reason the menu shows, and leave the
--- switcher ready for the next request.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.input_source_switch_fixture")
local Switch = require("layouts.adapters.input_source_switch")

local printed, READS = Fixture.printed, Fixture.READS
local FAILED = { ok = false, error = "exit code 1" }
local GNOME_LIST, KDE_LIST = "[('xkb', 'fr')]", "([('fr', '', 'French')],)"

--- Answers the pending commands of one selection in order.
--- @param id string The layout asked for.
--- @param backend string
--- @param results table One result per command.
--- @param kxkbrc any
--- @return table outcome { ok, detail, code }, table lines The commands that ran.
local function select_with(id, backend, results, kxkbrc)
	local port, pending = Fixture.manual_port(backend, kxkbrc)
	local switcher = Switch.new(port)
	local record, calls = Fixture.recorder()
	switcher.select(id, record)
	for index, result in ipairs(results) do
		if result == "nothing" then result = nil end
		pending[index].done(result)
	end
	helpers.assert_eq(#calls, 1, "the caller hears exactly once")
	helpers.assert_eq(switcher.is_settled(), true, "nothing is left in flight")
	local lines = {}
	for index, command in ipairs(pending) do lines[index] = command.line end
	return calls[1], lines
end

local function readings()
	helpers.it("ends the switch at the first reading that fails, with its reason", function()
		for _, case in ipairs({
			{ "gnome", { FAILED }, "gsettings failed: exit code 1" },
			{ "gnome", { printed("junk") }, "the GNOME input sources are unreadable" },
			{ "gnome", { printed(GNOME_LIST), FAILED }, "gsettings failed: exit code 1" },
			{ "gnome", { printed(GNOME_LIST), printed(nil) }, "the GNOME recent input sources are unreadable" },
			{ "kde", { FAILED }, "gdbus failed: exit code 1" },
			{ "kde", { printed("junk") }, "the KDE keyboard layouts are unreadable" },
			{ "kde", { printed(KDE_LIST) }, "kxkbrc is unreadable", false },
			{ "kde", { printed(KDE_LIST) }, "the KDE keyboard daemon and kxkbrc list different layouts", "[Layout]\nLayoutList=us\n" },
			{ "kde", { printed(KDE_LIST), FAILED }, "gdbus failed: exit code 1" },
			{ "kde", { printed(KDE_LIST), printed("junk") }, "the active KDE keyboard layout is unreadable" },
			{ "x11", { FAILED }, "setxkbmap failed: exit code 1" },
			{ "x11", { printed("model: pc105\n") }, "the X11 layouts are unreadable" },
			{ "x11", { "nothing" }, "setxkbmap failed: nil" },
			{ "x11", { "timeout" }, "setxkbmap failed: timeout" },
		}) do
			local outcome, lines = select_with("fr", case[1], case[2], case[4])
			helpers.assert_eq(outcome, { n = 3, false, case[3] }, case[3])
			local expected = {}
			for index = 1, #case[2] do expected[index] = READS[case[1]][index] end
			helpers.assert_eq(lines, expected, "no command after the failed one")
		end
	end)
end

local function switching()
	helpers.it("reports a switch command that fails with its own error", function()
		local outcome = select_with("fr", "x11", { printed("layout: fr\n"), FAILED })
		helpers.assert_eq(outcome, { n = 3, false, "setxkbmap failed: exit code 1" })
		outcome = select_with("fr", "kde", { printed(KDE_LIST), printed("(uint32 0,)"), FAILED })
		helpers.assert_eq(outcome, { n = 3, false, "gdbus failed: exit code 1" })
		outcome = select_with("fr", "kde", { printed(KDE_LIST), printed("(uint32 0,)"), printed(nil) })
		helpers.assert_eq(outcome, { n = 3, false, "gdbus refused the switch: " }, "a silent daemon did not switch")
	end)

	helpers.it("names the missing GNOME extension only for the errors of a missing one", function()
		local missing = "org.freedesktop.DBus.Error.UnknownMethod"
		for _, case in ipairs({
			{ missing, "gnome_extension_missing" }, { "Error: " .. missing .. ": none\n", "gnome_extension_missing" },
			{ missing:gsub("%.", "-"), nil }, { nil, nil }, { true, nil },
		}) do
			local outcome = select_with("xkb:fr", "gnome", { printed(GNOME_LIST), printed(GNOME_LIST),
				{ ok = false, error = "exit code 1", stderr = case[1] } })
			helpers.assert_eq(outcome[1], false)
			helpers.assert_eq(outcome[3], case[2], tostring(case[1]))
			if case[2] then
				helpers.assert_contains(outcome[2], "needs a new login after an install or an update")
				helpers.assert_contains(outcome[2], " (gdbus failed: exit code 1)")
			else
				helpers.assert_eq(outcome[2], "gdbus failed: exit code 1")
			end
		end
	end)
end

local function commands()
	helpers.it("hears a command once, however often it answers", function()
		local port, pending = Fixture.manual_port("x11")
		local switcher = Switch.new(port)
		local record, calls = Fixture.recorder()
		switcher.refresh(record)
		pending[1].done(printed("layout: us\n"))
		pending[1].done(printed("layout: fr\n"))
		helpers.assert_eq(calls, { { n = 1, true } })
		helpers.assert_eq(switcher.choices()[1].id, "us")
		helpers.assert_eq(switcher.is_settled(), true)
	end)

	helpers.it("reports a command that could not start, once, even when it answers late", function()
		local late
		local switcher = Switch.new({ kde_config = function() end, backend = function() return "x11" end,
			run = function(_, _, done) late = done; return false end })
		local record, calls = Fixture.recorder()
		switcher.select("fr", record)
		late(printed("layout: fr\n"))
		helpers.assert_eq(calls, { { n = 3, false, "setxkbmap could not start" } })
	end)

	helpers.it("ends the switch when the GNOME command itself cannot start, and takes the next one", function()
		local answers, started = { printed(GNOME_LIST), printed(GNOME_LIST) }, true
		local switcher = Switch.new({ backend = function() return "gnome" end, kde_config = function() end,
			run = function(_, args, on_done)
				if args[1] ~= "get" then return started and on_done(printed("(true,)")) == nil end
				on_done(table.remove(answers, 1))
				return true
			end })
		local record, calls = Fixture.recorder()
		started = false
		switcher.select("xkb:fr", record)
		helpers.assert_eq(calls, { { n = 3, false, "gdbus could not start" } })
		helpers.assert_eq(switcher.is_settled(), true)
		answers, started = { printed(GNOME_LIST), printed(GNOME_LIST) }, true
		switcher.select("xkb:fr", record)
		helpers.assert_eq(calls[2][1], true)
	end)

	helpers.it("keeps the answer of a command that finished before it was said to start", function()
		local switcher = Switch.new({ kde_config = function() end, backend = function() return "x11" end,
			run = function(_, _, done) done(printed("layout: us\n")) return false end })
		local record, calls = Fixture.recorder()
		switcher.refresh(record)
		helpers.assert_eq(calls, { { n = 1, true } })
	end)
end

--- Checks a refusal and that it is blamed on the caller, this file.
local function assert_blames_caller(needle, fn, ...)
	local ok, err = pcall(fn, ...)
	helpers.assert_eq(ok, false, needle)
	helpers.assert_contains(tostring(err), needle)
	helpers.assert_true(tostring(err):find("test_input_source_switch_refusals", 1, true) ~= nil,
		"the caller's line is the one to fix: " .. tostring(err))
end

local function misuse()
	helpers.it("refuses an incomplete port at the caller's line", function()
		local complete = { "backend", "run", "kde_config" }
		local function refused(port)
			assert_blames_caller("needs a port with backend, run and kde_config", function() return (Switch.new(port)) end)
		end
		refused(nil)
		refused("port")
		for _, missing in ipairs(complete) do
			local port = {}
			for _, name in ipairs(complete) do port[name] = name ~= missing and function() end or nil end
			refused(port)
		end
	end)

	helpers.it("refuses a switch or a listener it could not honour", function()
		local switcher = Switch.new((Fixture.manual_port("x11")))
		for _, id in ipairs({ "", 5, false }) do
			assert_blames_caller("a layout id is required", function() switcher.select(id, function() end) return nil end)
		end
		assert_blames_caller("a layout id is required", function() switcher.select(nil, function() end) return nil end)
		assert_blames_caller("a completion callback is required", function() switcher.select("fr", "done") return nil end)
		assert_blames_caller("a settlement listener is required", function() switcher.when_settled("done") return nil end)
		helpers.assert_eq(switcher.is_settled(), true)
		helpers.assert_eq(switcher.backend(), "x11")
	end)
end

helpers.describe("input source switch: failed readings", readings)
helpers.describe("input source switch: failed switches", switching)
helpers.describe("input source switch: command answers", commands)
helpers.describe("input source switch: misuse", misuse)

return true
