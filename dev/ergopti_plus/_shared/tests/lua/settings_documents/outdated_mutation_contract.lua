--- _shared/tests/lua/settings_documents/outdated_mutation_contract.lua

--- ==============================================================================
--- MODULE: Outdated Configuration Entry Reports Contract
--- DESCRIPTION:
--- Pins the exact WARNING of each kind of outdated entry, the refusals of a
--- caller that names no entry, what a cleanup scan records, and the reason each
--- manifest check answers. The rule itself is replayed by outdated_contract.lua.
--- ==============================================================================

local Outdated = require("settings.engine.migration.outdated")
local SHIM = "core.logger.engine.shim"
local OFFERED = "config_outdated: Outdated configuration entry '%s' ignored (%s); it is offered for cleanup."
local BY_HAND = "config_outdated: Outdated configuration entry '%s' ignored (%s); the config cleanup "
	.. "cannot remove a quoted key or a list member, delete it from config.toml by hand."
local ELSEWHERE = "config_outdated: Outdated entry '%s' in '%s' ignored (%s); the config cleanup only covers "
	.. "config.toml, so fix or delete it in that file."

--- A sink recording the complete text of each WARNING.
local function recorder()
	local lines = {}
	return { warn = function(tag, format, ...) lines[#lines + 1] = tag .. ": " .. string.format(format, ...) end }, lines
end

--- Runs a body with a recording shared logger.
local function with_shared_logger(body)
	local sink, lines = recorder()
	local original = package.loaded[SHIM]
	package.loaded[SHIM] = sink
	local ok, detail = pcall(body)
	package.loaded[SHIM] = original
	if not ok then error(detail, 0) end
	return lines
end

--- @param helpers table Driver test API.
--- @return function The text of an error raised at a line of this contract.
local function raiser(helpers)
	return function(action)
		local message = tostring(helpers.assert_throws(action))
		local text = message:match("outdated_mutation_contract%.lua:%d+: (.*)$")
		helpers.assert_not_nil(text, "the error names the caller: " .. message)
		return text
	end
end

local function warning_cases(helpers)
	helpers.it("names the shared refusal details", function()
		helpers.assert_eq(Outdated.REFUSED, "its owner no longer accepts this value")
		helpers.assert_eq(Outdated.UNKNOWN_SLOT, "no keyboard slot of this build has this id")
	end)

	helpers.it("offers a bare path and asks for a hand edit of any other", function()
		Outdated.reset_for_tests()
		local sink, lines = recorder()
		for _, case in ipairs({
			{ { "shortcuts", "at-hash_1Z" }, "shortcuts.at-hash_1Z", OFFERED },
			{ "shortcuts.keys", "shortcuts.keys", OFFERED },
			{ { "shortcuts", "a b" }, 'shortcuts."a b"', BY_HAND },
			{ { "a b", "shortcuts" }, '"a b".shortcuts', BY_HAND },
			{ { "shortcuts", "a.b" }, 'shortcuts."a.b"', BY_HAND },
			{ { "groups", 2 }, "groups.2", BY_HAND },
			{ { "groups", true }, "groups.true", BY_HAND },
		}) do
			helpers.assert_eq(Outdated.report(case[1], "gone", sink), true)
			helpers.assert_eq(lines[#lines], case[3]:format(case[2], "gone"))
		end
		helpers.assert_eq(#lines, 7)
	end)

	helpers.it("explains an entry reported without a reason, through the shared logger", function()
		Outdated.reset_for_tests()
		local lines = with_shared_logger(function()
			helpers.assert_eq(Outdated.report({ "a" }), true)
			helpers.assert_eq(Outdated.report({ "a" }, "this build does not use it"), false)
			helpers.assert_eq(Outdated.report({ "a", "b c" }), true)
			helpers.assert_eq(Outdated.report({ "a" }, 5), true)
			helpers.assert_eq(Outdated.report_in_file("/cfg/layers.toml", { "a", "b c" }), true)
			helpers.assert_eq(Outdated.report_in_file("/cfg/layers.toml", { "a", "b c" }, "this build does not use it"), false)
		end)
		helpers.assert_eq(lines, {
			OFFERED:format("a", "this build does not use it"),
			BY_HAND:format('a."b c"', "this build does not use it"),
			OFFERED:format("a", "5"),
			ELSEWHERE:format('a."b c"', "/cfg/layers.toml", "this build does not use it"),
		})
	end)
end

local function identity_cases(helpers)
	local raised_here = raiser(helpers)
	helpers.it("reports from a freshly loaded module", function()
		local name = "settings.engine.migration.outdated"
		local original = package.loaded[name]
		package.loaded[name] = nil
		local ok, fresh = pcall(require, name)
		package.loaded[name] = original
		assert(ok, fresh)
		local sink, lines = recorder()
		helpers.assert_eq(fresh.report("a", "gone", sink), true)
		helpers.assert_eq(lines, { OFFERED:format("a", "gone") })
	end)

	helpers.it("keeps path, file and reason apart in an entry's identity", function()
		Outdated.reset_for_tests()
		local sink, lines = recorder()
		helpers.assert_eq(Outdated.report("ab", "c", sink), true)
		helpers.assert_eq(Outdated.report("a", "bc", sink), true)
		helpers.assert_eq(Outdated.report_in_file("ab", "c", "d", sink), true)
		helpers.assert_eq(Outdated.report_in_file("a", "bc", "d", sink), true)
		helpers.assert_eq(Outdated.report_in_file("a", "b", "cd", sink), true)
		helpers.assert_eq(#lines, 5)
		Outdated.reset_for_tests()
		helpers.assert_eq(Outdated.report("ab", "c", sink), true, "a fresh process warns again")
	end)

	helpers.it("raises at the reporting owner when no entry or file is named", function()
		local needs = "config_outdated: a path needs at least one segment"
		for _, path in ipairs({ "", {}, 5, false }) do
			helpers.assert_eq(raised_here(function() local first = Outdated.report(path, "x"); return first end), needs)
			helpers.assert_eq(raised_here(function()
				local first = Outdated.report_in_file("/f", path, "x"); return first
			end), needs)
		end
		for _, file in ipairs({ "", 5, false }) do
			helpers.assert_eq(raised_here(function()
				local first = Outdated.report_in_file(file, "a", "x"); return first
			end), "config_outdated: an entry outside config.toml needs its file")
		end
	end)
end

local function table_cases(helpers)
	local raised_here = raiser(helpers)
	helpers.it("reports a scalar and a list with their own reason, to the owner's logger", function()
		Outdated.reset_for_tests()
		local sink, lines = recorder()
		helpers.assert_nil(Outdated.settings_table(nil, { "absent" }, sink), "an absent table is not outdated")
		helpers.assert_nil(Outdated.settings_table(false, { "a" }, sink))
		helpers.assert_nil(Outdated.settings_table({ "x" }, { "b" }, sink))
		local settings = {}
		helpers.assert_true(rawequal(Outdated.settings_table(settings, { "c" }, sink), settings))
		helpers.assert_eq(lines, { OFFERED:format("a", "a table of settings is expected here"),
			OFFERED:format("b", "a list is not a table of settings") })
	end)

	helpers.it("splits a table into known and outdated entries", function()
		Outdated.reset_for_tests()
		local asked, marked = {}, {}
		local lines = with_shared_logger(function()
			local kept, outdated = Outdated.partition({ "gestures", "modes" },
				{ alpha = 1, zeta = 2, beta = 3, [0] = "zero", [true] = "flag", maybe = 4 },
				function(id, value)
					asked[id] = value
					if id == "alpha" then return true end
					if id == "maybe" then return "yes", "not a plain yes" end
					return false, id == "zeta" and "retired" or nil
				end,
				function(...) marked[#marked + 1] = { ... } end)
			helpers.assert_eq(kept, { alpha = 1 })
			helpers.assert_eq(outdated, { "0", "beta", "maybe", "true", "zeta" })
		end)
		table.sort(lines)
		local expected = {
			BY_HAND:format("gestures.modes.0", "not a text key"),
			BY_HAND:format("gestures.modes.true", "not a text key"),
			OFFERED:format("gestures.modes.beta", "this build does not use it"),
			OFFERED:format("gestures.modes.maybe", "not a plain yes"),
			OFFERED:format("gestures.modes.zeta", "retired"),
		}
		table.sort(expected)
		helpers.assert_eq(lines, expected)
		helpers.assert_eq(asked, { alpha = 1, zeta = 2, beta = 3, maybe = 4 }, "only a text key reaches the owner")
		helpers.assert_eq(marked, { { "gestures", "modes", "alpha" } })
	end)

	helpers.it("splits without a cleanup, and reports a whole list once", function()
		Outdated.reset_for_tests()
		helpers.assert_eq(Outdated.partition({ "a" }, { x = 1 }, function() return true end), { x = 1 })
		local lines = with_shared_logger(function()
			local kept, outdated = Outdated.partition({ "a" }, { "x" }, function() error("a list has no entry to judge") end)
			helpers.assert_eq({ kept, outdated }, { {}, {} })
		end)
		helpers.assert_eq(lines, { OFFERED:format("a", "a list is not a table of settings") })
		lines = with_shared_logger(function()
			local _, outdated = Outdated.partition({ "a" }, { [""] = 1 }, function() error("not a text key") end)
			helpers.assert_eq(outdated, { "" })
		end)
		helpers.assert_eq(lines, { BY_HAND:format('a.""', "not a text key") })
	end)

	helpers.it("raises at a caller that gives no path, table or owner", function()
		local function owner() return true end
		for _, prefix in ipairs({ "a", {} }) do
			helpers.assert_eq(raised_here(function() local kept = Outdated.partition(prefix, {}, owner); return kept end),
				"config_outdated.partition needs the table path as segments")
		end
		helpers.assert_eq(raised_here(function() local kept = Outdated.partition({ "a" }, "x", owner); return kept end),
			"config_outdated.partition needs a table")
		helpers.assert_eq(raised_here(function() local kept = Outdated.partition({ "a" }, {}, true); return kept end),
			"config_outdated.partition needs an is_known owner")
		helpers.assert_eq(raised_here(function() local scan = Outdated.collect_reports("x"); return scan end),
			"config_outdated.collect_reports needs a function")
	end)
end

local function scan_cases(helpers)
	helpers.it("feeds every open scan and closes each one alone", function()
		Outdated.reset_for_tests()
		local sink = recorder()
		local inner
		local outer = Outdated.collect_reports(function()
			Outdated.report("a", "x", sink)
			inner = Outdated.collect_reports(function() Outdated.report("b", "x", sink) end)
			Outdated.report("c", "x", sink)
		end)
		helpers.assert_eq(inner, { b = true })
		helpers.assert_eq(outer, { a = true, b = true, c = true })
		Outdated.report("d", "x", sink)
		helpers.assert_eq(outer, { a = true, b = true, c = true }, "a closed scan records nothing more")
	end)

	helpers.it("raises the collector's own failure with where it happened", function()
		local message = helpers.assert_throws(function()
			Outdated.collect_reports(function() error("collector failed", 0) end)
		end)
		helpers.assert_eq(message:match("^[^\n]*"), "collector failed")
		helpers.assert_contains(message, "stack traceback:")
	end)
end

local function manifest_cases(helpers)
	helpers.it("adopts the manifest's spelling of an enum value written in another case", function()
		local entry = { type = "enum", enum_values = { true, "Auto", "auto", "Dark" } }
		local canonical = Outdated.canonical_enum_value
		helpers.assert_eq(canonical(entry, "DARK"), "Dark")
		helpers.assert_eq(canonical(entry, "auto"), "auto", "an exact spelling is kept over an earlier twin")
		helpers.assert_eq(canonical(entry, "AUTO"), "Auto")
		helpers.assert_eq(canonical(entry, "light"), "light")
		helpers.assert_eq(canonical(entry, "TRUE"), "TRUE")
		helpers.assert_eq(canonical(entry, true), true)
		helpers.assert_eq(canonical({ type = "string", enum_values = { "Dark" } }, "DARK"), "DARK")
		helpers.assert_eq(canonical({ type = "enum" }, "DARK"), "DARK")
		helpers.assert_eq(canonical(nil, "DARK"), "DARK")
	end)

	helpers.it("answers why a value no longer fits", function()
		local function fits(...) return { Outdated.manifest_value_fits(...) } end
		local undeclared = { false, "no setting of this build declares it" }
		helpers.assert_eq(fits(nil, 1), undeclared)
		helpers.assert_eq(fits("entry", 1), undeclared)
		local elsewhere = { false, "this driver has no such setting" }
		helpers.assert_eq(fits({ type = "boolean", platforms = { "ahk", "linux" } }, true, "hs"), elsewhere)
		helpers.assert_eq(fits({ type = "boolean", platforms = {} }, true, "hs"), elsewhere)
		helpers.assert_eq(fits({ type = "boolean", platforms = { "ahk", "hs" } }, true, "hs"), { true })
		helpers.assert_eq(fits({ type = "boolean", platforms = { "ahk" } }, true), { true })
		helpers.assert_eq(fits({ type = "boolean" }, false, "hs"), { true })
		helpers.assert_eq(fits({ type = "boolean" }, 1), { false, "the value is not a boolean" })
		helpers.assert_eq(fits({ type = "number" }, 1), { true })
		helpers.assert_eq(fits({ type = "number" }, "1"), { false, "the value is not a number" })
		helpers.assert_eq(fits({ type = "string" }, 1), { true })
		helpers.assert_eq(fits({ type = "enum", enum_values = { "a", "b" } }, "b"), { true })
		helpers.assert_eq(fits({ type = "enum", enum_values = { "a", "b" } }, "B"),
			{ false, "'B' is no longer one of its values" })
		helpers.assert_eq(fits({ type = "enum" }, "B"), { true })
		helpers.assert_eq(fits({ type = "string", enum_values = { "a" } }, "B"), { true })
	end)

	helpers.it("asks the owner's rule instead of the declared type", function()
		local asked = {}
		local function accepts(value) asked[#asked + 1] = value; return value == "4", "not four" end
		helpers.assert_eq({ Outdated.manifest_value_fits({ type = "number" }, "4", "hs", accepts) }, { true, "not four" })
		helpers.assert_eq({ Outdated.manifest_value_fits({ type = "number" }, 5, "hs", accepts) }, { false, "not four" })
		helpers.assert_eq(asked, { "4", 5 })
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("outdated entries: warnings", function()
		warning_cases(helpers)
		identity_cases(helpers)
	end)

	helpers.describe("outdated entries: tables of settings", function()
		table_cases(helpers)
	end)

	helpers.describe("outdated entries: cleanup scans", function()
		scan_cases(helpers)
	end)

	helpers.describe("outdated entries: manifest values", function()
		manifest_cases(helpers)
	end)
end
