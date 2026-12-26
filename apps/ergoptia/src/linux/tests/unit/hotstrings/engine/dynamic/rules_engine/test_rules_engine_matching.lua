--- tests/unit/hotstrings/engine/dynamic/rules_engine/test_rules_engine_matching.lua

--- ==============================================================================
--- MODULE: Dynamic Rule Matching
--- DESCRIPTION:
--- Which registered rule answers a buffer: registration refusals, the word
--- boundary, the section guard, a failing resolver and the date rules.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("hotstrings.engine.dynamic.core")

--- Runs a case over an empty registry and leaves it empty.
local function case(name, body)
	helpers.it(name, function()
		Core.reset_rules()
		Core.set_resolver_error_reporter(nil)
		local ok, failure = pcall(body)
		Core.reset_rules()
		Core.set_resolver_error_reporter(nil)
		if not ok then error(failure, 0) end
	end)
end

local function says(text) return function() return text end end

helpers.describe("dynamic rules: registration", function()
	case("admits a valid rule and refuses the rest", function()
		helpers.assert_eq(Core.add_rule("é", "s", says("x")), true)
		helpers.assert_eq(Core.add_rule("ab", "s", says("x"), true), true)
		helpers.assert_eq(Core.add_rule("ab", "s", says("x"), false), true)
		for _, bad in ipairs({ { 1, "s", says("x") }, { "a", 1, says("x") }, { "a", "s", "x" },
			{ "a", "s", says("x"), "yes" }, { "", "s", says("x") }, { "\255", "s", says("x") } }) do
			helpers.assert_eq(Core.add_rule(bad[1], bad[2], bad[3], bad[4]), false)
		end
		local rules = Core.get_rules()
		helpers.assert_eq(#rules, 3)
		helpers.assert_eq(rules[1].suffix, "é")
		helpers.assert_eq(rules[2].require_word_boundary, true)
		helpers.assert_eq(rules[3].require_word_boundary, false)
		Core.reset_rules()
		helpers.assert_eq(#Core.get_rules(), 0)
	end)

	case("accepts a reporter function or none", function()
		helpers.assert_eq(Core.set_resolver_error_reporter(print), true)
		helpers.assert_eq(Core.set_resolver_error_reporter(nil), true)
		helpers.assert_eq(Core.set_resolver_error_reporter("x"), false)
	end)
end)

helpers.describe("dynamic rules: word boundary", function()
	helpers.it("admits a bare trigger only at a word start", function()
		local allows = Core.word_boundary_allows
		helpers.assert_eq(allows("dt", "dt", true), true)
		helpers.assert_eq(allows("dt", "dt", false), false)
		helpers.assert_eq(allows("dt", "dt"), false)
		helpers.assert_eq(allows("a dt", "dt"), true)
		helpers.assert_eq(allows("adt", "dt"), false)
		helpers.assert_eq(allows("édt", "dt"), false)
		helpers.assert_eq(allows("é dt", "dt"), true)
		helpers.assert_eq(allows("7dt", "dt"), false)
		helpers.assert_eq(allows("a@n", "@n"), true)
		helpers.assert_eq(allows("dta", "dt", true), false)
		helpers.assert_eq(allows("dt", "", true), false)
		helpers.assert_eq(allows(1, "dt", true), false)
		helpers.assert_eq(allows("dt", nil, true), false)
		helpers.assert_eq(allows("\128dt", "dt", true), false)
		helpers.assert_eq(allows("", "", true), false)
	end)
end)

helpers.describe("dynamic rules: matching", function()
	case("answers the first rule whose suffix ends the buffer", function()
		Core.add_rule("@ab", "one", says("1"))
		Core.add_rule("b", "two", says("2"))
		local match = Core.match_buffer("x@ab", "g")
		helpers.assert_eq(match.result, "1")
		helpers.assert_eq(match.rule.section, "one")
		helpers.assert_eq(Core.match_buffer("@ab", "g").result, "1")
		helpers.assert_eq(Core.match_buffer("ab", "g").result, "2")
		helpers.assert_nil(Core.match_buffer("@abc", "g"))
		helpers.assert_nil(Core.match_buffer("a", "g"))
		helpers.assert_nil(Core.match_buffer(nil, "g"))
		helpers.assert_eq(Core.preview("ab", "g"), "2")
		helpers.assert_nil(Core.preview("zz", "g"))
		helpers.assert_nil(Core.preview(nil, "g"))
	end)

	case("skips a rule its section or boundary refuses, or that answers nothing", function()
		Core.add_rule("dt", "empty", says(""))
		Core.add_rule("dt", "number", says(4))
		Core.add_rule("dt", "off", says("off"))
		Core.add_rule("dt", "bounded", says("bounded"), true)
		Core.add_rule("dt", "free", says("free"), false)
		local asked = {}
		local function enabled(group, section)
			asked[#asked + 1] = group .. ":" .. section
			return section ~= "off"
		end
		helpers.assert_eq(Core.match_buffer("adt", "g", enabled).result, "free")
		helpers.assert_eq(Core.match_buffer("a dt", "g", enabled).result, "bounded")
		helpers.assert_eq(Core.match_buffer("dt", "g", enabled, true).result, "bounded")
		helpers.assert_eq(Core.preview("dt", "g", enabled, true), "bounded")
		helpers.assert_eq(Core.preview("dt", "g", enabled, false), "free")
		helpers.assert_eq(asked[1], "g:empty")
		local count = #asked
		Core.match_buffer("zz", "g", enabled)
		helpers.assert_eq(#asked, count, "the guard is asked only for a matching suffix")
	end)
end)

helpers.describe("dynamic rules: failing resolvers", function()
	local function boom() error("boom") end

	case("reports a failure once and still tries the next rule", function()
		local reports = {}
		Core.set_resolver_error_reporter(function(rule, failure)
			reports[#reports + 1] = { rule.section, tostring(failure) }
			return true
		end)
		Core.add_rule("a", "bad", boom)
		Core.add_rule("a", "good", says("ok"))
		helpers.assert_eq(Core.match_buffer("a", "g").result, "ok")
		helpers.assert_eq(Core.match_buffer("a", "g").result, "ok")
		helpers.assert_eq(#reports, 1)
		helpers.assert_eq(reports[1][1], "bad")
		helpers.assert_contains(reports[1][2], "boom")
	end)

	case("asks a declining reporter once, then logs", function()
		for _, reporter in ipairs({ function() return "yes" end, function() error("no") end }) do
			local calls = 0
			Core.reset_rules()
			Core.set_resolver_error_reporter(function() calls = calls + 1; return reporter() end)
			Core.add_rule("a", "bad", boom)
			helpers.assert_nil(Core.match_buffer("a", "g"))
			helpers.assert_nil(Core.match_buffer("a", "g"))
			helpers.assert_eq(calls, 1)
			helpers.assert_eq(Core.get_rules()[1].resolver_error_reported, true)
		end
	end)

	case("logs a failure without a reporter and keeps matching", function()
		Core.add_rule("a", "bad", function() error({}) end)
		helpers.assert_nil(Core.match_buffer("a", "g"))
		helpers.assert_eq(Core.get_rules()[1].resolver_error_reported, true)
	end)
end)

helpers.describe("dynamic rules: literal suffixes", function()
	case("matches punctuation as typed", function()
		Core.add_rule("a.", "s", says("x"))
		helpers.assert_nil(Core.match_buffer("ab", "g"))
		helpers.assert_eq(Core.match_buffer("a.", "g").result, "x")
	end)
end)

helpers.describe("dynamic rules: what the log keeps", function()
	--- Runs `body` over a fresh engine whose log lines are collected.
	local function logged(body)
		local lines = {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "warn", "error" }) do
			logger[level] = function(_, fmt, ...) lines[#lines + 1] = string.format(fmt, ...) end
		end
		local fresh = helpers.load_module_with_dependency("hotstrings.engine.dynamic.core",
			"core.logger.engine.shim", logger)
		body(fresh, lines)
	end

	helpers.it("warns about a refused rule", function()
		logged(function(fresh, lines)
			fresh.add_rule(1, "s", says("x"))
			fresh.add_rule("", "s", says("x"))
			helpers.assert_eq(#lines, 2)
		end)
	end)

	helpers.it("states sizes and withholds the content of a failure", function()
		logged(function(fresh, lines)
			fresh.add_rule("ab", "bad", function() error("secret", 0) end)
			fresh.add_rule("ab", "object", function() error({}) end)
			fresh.match_buffer("ab", "g")
			helpers.assert_eq(lines[1],
				"Dynamic resolver failed in section 'bad' (2-byte suffix; 6-byte failure content withheld).")
			helpers.assert_contains(lines[2], "0-byte failure content")
		end)
	end)

	helpers.it("logs a failure only when the reporter does not take it", function()
		logged(function(fresh, lines)
			fresh.set_resolver_error_reporter(function() return true end)
			fresh.add_rule("a", "bad", function() error("x") end)
			fresh.match_buffer("a", "g")
			helpers.assert_eq(#lines, 0)
			fresh.reset_rules()
			fresh.set_resolver_error_reporter(function() return "yes" end)
			fresh.add_rule("a", "bad", function() error("x") end)
			fresh.match_buffer("a", "g")
			helpers.assert_eq(#lines, 2)
			helpers.assert_contains(lines[1], "reporter failed for section 'bad'")
		end)
	end)
end)

--- The lines the engine logs while `body` runs, at each level.
local function logged(body)
	local Logger = require("core.logger.engine.shim")
	local lines, originals = {}, { debug = Logger.debug, info = Logger.info, error = Logger.error }
	for level in pairs(originals) do
		Logger[level] = function(tag, fmt, ...)
			lines[#lines + 1] = { level = level, tag = tag, text = string.format(fmt, ...) }
		end
	end
	local ok, failure = pcall(body)
	for level, original in pairs(originals) do Logger[level] = original end
	if not ok then error(failure, 0) end
	return lines
end

--- The one line `body` logs, checked for its level and the words it must hold.
local function one_line(body, level, words)
	local lines = logged(body)
	helpers.assert_eq(#lines, 1)
	helpers.assert_eq(lines[1].level, level)
	helpers.assert_eq(lines[1].tag, "dynamic_hotstrings.shared")
	for _, word in ipairs(words) do helpers.assert_contains(lines[1].text, word) end
end

helpers.describe("dynamic rules: the journal", function()
	case("names a registered rule and the clearing of all of them", function()
		one_line(function() Core.add_rule("zz", "section_a", says("x")) end, "debug", { "zz", "section_a" })
		one_line(function() Core.reset_rules() end, "debug", { "cleared" })
	end)

	case("tells which reporter is in force and refuses another type", function()
		one_line(function() Core.set_resolver_error_reporter(print) end, "debug", { "installed" })
		one_line(function() Core.set_resolver_error_reporter(nil) end, "debug", { "direct logger" })
		one_line(function() Core.set_resolver_error_reporter(42) end, "error", { "got number" })
	end)

	case("names the magic key the date rules were registered for", function()
		for _, trigger in ipairs({ { nil, "'★'" }, { ";", "';'" } }) do
			local lines = logged(function() Core.register_date_rules(trigger[1], function() return os.date("*t") end) end)
			helpers.assert_eq(lines[#lines].level, "info")
			helpers.assert_contains(lines[#lines].text, trigger[2])
		end
	end)
end)
