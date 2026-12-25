--- tests/unit/layouts/adapters/input_source/test_input_source_switch_listing.lua

--- ==============================================================================
--- MODULE: Input Source Switch — the listing, its order and its settlement
--- DESCRIPTION:
--- What the menu shows of each desktop, when a listing counts as changed, and
--- when the shutdown's settlement listeners run while readings and switches
--- overlap.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.layouts.adapters.input_source_switch_fixture")
local Switch = require("layouts.adapters.input_source_switch")

local printed = Fixture.printed

--- Refreshes once and answers its reads.
--- @return boolean changed
local function refresh(switcher, pending, texts)
	local changed
	local first = #pending
	switcher.refresh(function(value) changed = value end)
	for index, text in ipairs(texts) do pending[first + index].done(printed(text)) end
	return changed
end

local function shown()
	helpers.it("ticks the active layout of each desktop, and none when it is unknown", function()
		local kde = "([('fr', '', 'French'), ('us', '', '')],)"
		for _, case in ipairs({
			{ "gnome", { "[('xkb', 'fr'), ('xkb', 'us')]", "[('xkb', 'us')]" }, {
				{ id = "xkb:fr", label = "fr", active = false }, { id = "xkb:us", label = "us", active = true } } },
			{ "gnome", { "[('xkb', 'fr')]", "@a(ss) []" }, { { id = "xkb:fr", label = "fr", active = false } } },
			{ "kde", { kde, "(uint32 1,)" }, {
				{ id = "fr", label = "French", active = false }, { id = "us", label = "us", active = true } } },
			{ "x11", { "layout: fr,us\nvariant: bepo,\n" }, {
				{ id = "fr(bepo)", label = "fr(bepo)", active = false }, { id = "us", label = "us", active = false } } },
		}) do
			local port, pending = Fixture.manual_port(case[1])
			local switcher = Switch.new(port)
			helpers.assert_eq(refresh(switcher, pending, case[2]), true)
			helpers.assert_eq(switcher.choices(), case[3], case[1])
		end
	end)

	helpers.it("reports a change of any one thing the menu shows, and nothing else", function()
		local port, pending = Fixture.manual_port("kde")
		local switcher = Switch.new(port)
		for _, step in ipairs({
			{ true, "([('fr', '', 'French'), ('us', '', 'English')],)", 0, "first reading" },
			{ false, "([('fr', '', 'French'), ('us', '', 'English')],)", 0, "same reading" },
			{ true, "([('fr', '', 'French'), ('us', '', 'English')],)", 1, "another active layout" },
			{ true, "([('fr', '', 'French'), ('us', '', 'American')],)", 1, "another label" },
			{ true, "([('fr', '', 'French'), ('gb', '', 'American')],)", 1, "another layout under the same label" },
			{ true, "([('fr', '', 'French')],)", 1, "a layout less" },
			{ true, "([],)", 0, "no layout left" },
		}) do
			helpers.assert_eq(refresh(switcher, pending, { step[2], "(uint32 " .. step[3] .. ",)" }), step[1], step[4])
		end
	end)
end

local function stale()
	helpers.it("ignores a reading overtaken by a switch and then by a newer reading", function()
		local port, pending = Fixture.manual_port("x11")
		local switcher = Switch.new(port)
		local old_changed
		switcher.refresh(function(value) old_changed = value end)
		switcher.select("us", function() end)
		pending[2].done(printed("layout: us\n"))
		pending[3].done(printed(""))
		switcher.refresh()
		pending[4].done(printed("layout: us,fr\n"))
		pending[1].done(printed("layout: de\n"))
		helpers.assert_eq(old_changed, false)
		helpers.assert_eq(#switcher.choices(), 2, "the newest reading stays")
	end)

	helpers.it("warns about a refused reading but not about an overtaken one", function()
		local Logged, counts = Fixture.load_logged()
		local port, pending = Fixture.manual_port("x11")
		local switcher = Logged.new(port)
		switcher.refresh()
		switcher.refresh()
		pending[1].done({ ok = false, error = "late" })
		helpers.assert_eq(counts, { warn = 0, error = 0 })
		pending[2].done({ ok = false, error = "refused" })
		helpers.assert_eq(counts, { warn = 1, error = 0 }, "a refresh without a callback is no error")
	end)
end

local function settlement()
	helpers.it("holds its listeners while a switch runs alone", function()
		local port, pending = Fixture.manual_port("x11")
		local switcher = Switch.new(port)
		local events = {}
		switcher.select("fr", function() events[#events + 1] = "switched" end)
		switcher.when_settled(function() events[#events + 1] = "settled" end)
		helpers.assert_eq(switcher.is_settled(), false)
		helpers.assert_eq(events, {})
		pending[1].done(printed("layout: fr\n"))
		pending[2].done(printed(""))
		helpers.assert_eq(events, { "switched", "settled" })
	end)

	helpers.it("runs a listener at once when idle, and one it registers after it", function()
		local switcher = Switch.new((Fixture.manual_port("x11")))
		local events = {}
		switcher.when_settled(function()
			events[#events + 1] = "first begins"
			switcher.when_settled(function() events[#events + 1] = "second" end)
			events[#events + 1] = "first ends"
		end)
		helpers.assert_eq(events, { "first begins", "first ends", "second" })
	end)

	helpers.it("survives a callback that raises, reports it and goes on", function()
		local Logged, counts = Fixture.load_logged()
		local port, pending = Fixture.manual_port("x11")
		local switcher = Logged.new(port)
		local settled = 0
		local function fail() error("caller's bug") end
		local function succeed() settled = settled + 1 end
		switcher.when_settled(succeed)
		switcher.refresh(succeed)
		pending[1].done(printed("layout: fr\n"))
		switcher.select("fr", succeed)
		pending[2].done(printed("layout: fr\n"))
		pending[3].done(printed(""))
		helpers.assert_eq(counts, { warn = 0, error = 0 }, "healthy callbacks report nothing")
		switcher.refresh(fail)
		pending[4].done(printed("layout: fr\n"))
		helpers.assert_eq(counts.error, 1, "a refresh callback")
		switcher.select("fr", fail)
		pending[5].done(printed("layout: fr\n"))
		pending[6].done(printed(""))
		helpers.assert_eq(counts.error, 2, "a switch callback")
		switcher.when_settled(fail)
		helpers.assert_eq(counts.error, 3, "a settlement listener")
		switcher.when_settled(succeed)
		helpers.assert_eq(settled, 4, "the switcher still settles")
	end)
end

helpers.describe("input source switch: shown layouts", shown)
helpers.describe("input source switch: stale readings", stale)
helpers.describe("input source switch: settlement", settlement)

return true
