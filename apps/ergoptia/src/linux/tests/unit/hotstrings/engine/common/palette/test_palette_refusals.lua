--- tests/unit/hotstrings/engine/common/palette/test_palette_refusals.lua

--- ==============================================================================
--- MODULE: Palette and Typed Word Refusals
--- DESCRIPTION:
--- What a host reads when it wires the palette, the choice list or the typed
--- word memory wrongly, the rows two groups never share and what the memory
--- does with text typed before it was told to forget.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("hotstrings.engine.catalogue.palette_session")
local Catalogue = require("hotstrings.engine.catalogue.palette_catalogue")
local Ports = require("hotstrings.engine.catalogue.palette_ports")
local Choice = require("hotstrings.engine.catalogue.choice_session")
local TypedWord = require("hotstrings.engine.catalogue.typed_word")
local Timings = require("core.timing.engine.timings")

local KEEP = Timings.ms("hotstrings", "editor_typed_word_keep_ms")
local THIS_FILE = "test_palette_refusals%.lua:%d+: "

--- The error a wrong call raises, which must point at the caller's own line.
local function raised_here(message, call)
	local ok, err = pcall(call)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(err):match(THIS_FILE .. message:gsub("%p", "%%%0") .. "$") ~= nil, tostring(err))
end

--- Every port a palette session needs.
local function ports()
	local value = {}
	for _, name in ipairs({ "entries", "categories", "keys", "clipboard", "history", "remember", "insert",
		"copy", "edit", "share", "create", "pause", "cancel" }) do
		value[name] = function() return {} end
	end
	return value
end

helpers.describe("common palette: who wired it wrongly", function()
	helpers.it("names the line that opened a session or shared a row without what it needs", function()
		raised_here("The hotstring palette needs its ports.", function() Session.new("ports") end)
		local value = ports()
		value.keys = nil
		raised_here("The hotstring palette needs its keys port.", function() Session.new(value) end)
		value = ports()
		value.query = 1
		raised_here("The palette's opening filter is not text.", function() Session.new(value) end)
		raised_here("A shared hotstring needs a trigger and an output.", function() Session.share_line(1, "b") end)
		raised_here("A shared hotstring needs a trigger and an output.", function() Session.share_line("a", 1) end)
		raised_here("The palette catalogue needs the mappings and the category label port.",
			function() Catalogue.build({}, "label") end)
		raised_here("The hotstring palette host lacks mappings.", function() Ports.new({}, {}) end)
	end)

	helpers.it("names the choice list port that is missing", function()
		local err = helpers.assert_throws(function()
			Choice.new({ lines = { "a" }, chosen = print, cancelled = print })
		end)
		helpers.assert_contains(err, "a choice needs its keys port")
	end)

	helpers.it("reports a cancelled choice as soon as the page cancels it", function()
		local cancelled = 0
		local session = Choice.new({ lines = { "a" }, keys = function() return {} end, chosen = print,
			cancelled = function() cancelled = cancelled + 1 end })
		session:handle({ action = "cancel", session = session.token })
		helpers.assert_eq(cancelled, 1)
	end)

	helpers.it("names the line that asked the typed word memory for something unknown", function()
		raised_here("typed_word.new(): now_ms must be a function", function() TypedWord.new({ after = print }) end)
		local memory = TypedWord.new({ now_ms = function() return 1 end, after = function() end })
		raised_here("typed_word:leave(): unknown caret there", function() memory:leave("a", false, "there", 1) end)
	end)
end)

helpers.describe("common palette: rows and page messages", function()
	helpers.it("keeps two hotstrings whose group, section and trigger only read alike when joined", function()
		for _, pair in ipairs({
			{ { group = "ab", section = "c", trigger = "t" }, { group = "a", section = "bc", trigger = "t" } },
			{ { group = "g", section = "s", trigger = "xt" }, { group = "g", section = "sx", trigger = "t" } },
		}) do
			for _, mapping in ipairs(pair) do mapping.output = "o" end
			helpers.assert_eq(#(Catalogue.build(pair, function() return "l" end)), 2)
		end
	end)

	helpers.it("ignores a message that is no table and refuses everything after a cancellation", function()
		local session = Session.new(ports())
		session:handle("ready")
		for _, payload in ipairs({ 3, true, "insert" }) do
			helpers.assert_eq({ session:handle(payload) }, { nil, false })
		end
		helpers.assert_eq({ session:handle(nil) }, { nil, false })
		session:handle({ action = "cancel", session = session.token })
		helpers.assert_eq({ session:handle("ready") }, { nil, false })
	end)

	helpers.it("passes a host's raised error on unchanged", function()
		local value = ports()
		value.entries = function() return { { id = "h1", trigger = "a", output = "b" } } end
		value.insert = function() error("broken port", 0) end
		local session = Session.new(value)
		session:handle("ready")
		local ok, err = pcall(session.handle, session, { action = "insert", id = "h1", session = session.token })
		helpers.assert_eq({ ok, err }, { false, "broken port" })
	end)

	helpers.it("closes after a shared line is written, and stays open when it is not", function()
		for _, written in ipairs({ true, false }) do
			local value = ports()
			value.entries = function() return { { id = "h1", trigger = "a", output = "b" } } end
			value.share = function() return written end
			local session = Session.new(value)
			session:handle("ready")
			local _, close = session:handle({ action = "share", id = "h1", session = session.token })
			helpers.assert_eq(close, written)
		end
	end)
end)

--- A typed word memory over a clock the test moves.
local function memory(tick)
	local clock, timers = { now = 1000 }, {}
	local value = TypedWord.new({ now_ms = function()
		local now = clock.now
		clock.now = now + (clock.step or tick or 0)
		return now
	end, after = function(delay, fn) timers[#timers + 1] = { delay = delay, fn = fn } end })
	return value, clock, timers
end

helpers.describe("common typed word: forgetting and deleting", function()
	helpers.it("never continues a forgotten word with what is typed next", function()
		local value, clock = memory()
		value:leave("secret", false, "here", 1000)
		value:forget()
		clock.now = 1001
		helpers.assert_eq(value:find("s", false, 1001), "s")
	end)

	helpers.it("never asks for a negative delay when the time runs out while it arms", function()
		local value, clock, timers = memory()
		clock.now, clock.step = 1000 + KEEP - 1, 2
		value:leave("mot", false, "here", 1000)
		helpers.assert_eq(timers[1].delay, 0)
	end)

	helpers.it("deletes a word where nothing but punctuation was typed", function()
		local value = memory()
		value:delete_word(" . ", false, 1000)
		helpers.assert_nil(value:find("", false, nil))
	end)

	helpers.it("dates the word left after a deletion by what was just typed", function()
		local value, clock = memory()
		value:leave("one ", false, "here", 1000)
		clock.now = 5000
		value:delete_word("mutated", false, 5000)
		clock.now = 1000 + KEEP
		helpers.assert_eq(value:find("", false, nil), "one")
	end)
end)
