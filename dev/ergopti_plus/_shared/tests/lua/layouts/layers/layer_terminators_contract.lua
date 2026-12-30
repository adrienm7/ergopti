--- _shared/tests/lua/layouts/layers/layer_terminators_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Terminators Contract
--- DESCRIPTION:
--- Which characters end a hotstring and which of them the expansion swallows:
--- the shipped catalogue, the events a keyboard delivers, the settings batches,
--- the user's own delimiters and the magic key. Every case runs on a private
--- copy of the module, whose state the drivers otherwise share.
--- ==============================================================================

local M = {}

local MODULE = "layouts.engine.layers.terminators"
local CATALOGUE = "layouts.engine.layers.terminators_catalogue"
local LOGGER = "core.logger.engine.shim"

local NBSP, NNBSP = "\194\160", "\226\128\175"
local STAR = "\226\152\133"
local ACUTE = "\204\129"

--- @return table logger A recorder of { level, tag, ... } with the shim's levels.
local function recorder()
	local logger = { lines = {} }
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "evidence", "warn", "error" }) do
		logger[level] = function(tag, format, ...)
			-- A format its arguments do not fit would lose the line in production,
			-- and an empty one says nothing.
			assert(string.format(format, ...) ~= "", "an empty log line")
			logger.lines[#logger.lines + 1] = { level, tag, ... }
		end
	end
	return logger
end

--- Loads a private copy of the module, everything it replaces put back.
--- @param catalogue table|nil Definitions to ship instead of the real ones.
--- @return table terminators
--- @return table lines What it logged since its load.
local function fresh(catalogue)
	local names, saved = { MODULE, CATALOGUE, LOGGER }, {}
	for _, name in ipairs(names) do saved[name], package.loaded[name] = package.loaded[name], nil end
	local logger = recorder()
	package.loaded[LOGGER], package.loaded[CATALOGUE] = logger, catalogue
	local ok, terminators = pcall(require, MODULE)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(terminators, 0) end
	return terminators, logger.lines
end

--- @return table levels The level of each logged line.
local function levels(lines)
	local out = {}
	for i, line in ipairs(lines) do out[i] = line[1] end
	return out
end

--- @return table answers { is_terminator, terminator_is_consumed } of an event.
local function answers(T, chars)
	return { T.is_terminator(chars), T.terminator_is_consumed(chars) }
end

local function register_catalogue(helpers)
	helpers.describe("terminators: the shipped catalogue", function()
		-- The menu lists the slots in this order; "-" is a separator.
		local rows = {
			{ "space", " ", true }, { "nbsp", NBSP }, { "nnbsp", NNBSP }, { "minus", "-" }, { "underscore", "_" }, "-",
			{ "tab", "\t", true }, { "enter", "\r", true, second = "\n" }, { "star", STAR, true, consume = true }, "-",
			{ "comma", ",", true }, { "semicolon", ";", true }, { "period", ".", true }, { "ellipsis", "\226\128\166" },
			{ "exclam", "!", true }, { "question", "?", true }, { "colon", ":", true }, "-",
			{ "parenright", ")" }, { "braceright", "}" }, { "bracketright", "]" }, { "anglebracketright", ">" }, "-",
			{ "apostrophe_typo", "\226\128\153" }, { "apostrophe_straight", "'" }, { "quote", '"' },
			{ "equal", "=" }, { "slash", "/" }, { "backslash", "\\" },
		}
		helpers.it("holds each slot in the order of the menu, with its default state", function()
			local expected = {}
			for i, row in ipairs(rows) do
				expected[i] = row == "-" and { label = "-", type = "separator" } or {
					key = row[1], chars = { row[2], row.second }, label_key = "terminators.label_" .. row[1],
					default_enabled = row[3] == true, consume = row.consume == true,
				}
			end
			local T = fresh()
			helpers.assert_eq(T.get_terminator_defs(), expected)
			helpers.assert_true(rawequal(T.get_terminator_defs(), T.TERMINATOR_DEFS))
		end)
		helpers.it("starts from those states", function()
			local T = fresh()
			for _, row in ipairs(rows) do
				if row ~= "-" then
					helpers.assert_eq({ T.is_terminator_enabled(row[1]), T.is_terminator_consume(row[1]) },
						{ row[3] == true, row.consume == true }, row[1])
					helpers.assert_eq(answers(T, row[2]), { row[3] == true, row.consume == true }, row[1])
				end
			end
			helpers.assert_eq(answers(T, "\n"), { true, false })
			helpers.assert_eq({ T.is_terminator_enabled("nope"), T.is_terminator_consume("nope") }, { false, false })
		end)
		helpers.it("reads a slot without flags as enabled and typed again, and skips text that is none", function()
			local not_text = {}
			local T = fresh({ { key = "a", chars = { "", not_text, "a" } }, { key = "bare" }, { type = "separator" }, { chars = { "z" } } })
			helpers.assert_eq({ T.is_terminator_enabled("a"), T.is_terminator_consume("a"), T.is_terminator_enabled("bare") },
				{ true, false, true })
			helpers.assert_eq(answers(T, "a"), { true, false })
			helpers.assert_eq(answers(T, ""), { false, false })
			helpers.assert_eq(answers(T, not_text), { false, false })
			helpers.assert_eq(answers(T, "z"), { false, false }, "a definition without a key is not a slot")
		end)
	end)
end

local function register_events(helpers)
	helpers.describe("terminators: the event a keyboard delivers", function()
		local rows = {
			-- { name, event, terminator, consumed }, the star consumed and enabled.
			{ "a letter", "x", false, false },
			{ "nothing", "", false, false },
			{ "a space composed with an accent", " " .. ACUTE, true, false },
			{ "a star composed with an accent is replayed whole", STAR .. ACUTE, true, false },
			{ "a letter before a terminator", "x:", false, false },
			{ "a letter before a star", "x" .. STAR, false, false },
			{ "a colon after a no-break space", NBSP .. ":", true, false },
			{ "a question mark after a narrow one", NNBSP .. "?", true, false },
			{ "a star after a no-break space", NBSP .. STAR, true, true },
			{ "a star after a narrow one", NNBSP .. STAR, true, true },
			{ "a letter after a no-break space", NBSP .. "x", false, false },
			{ "two characters after a no-break space", NBSP .. "x:", false, false },
			{ "a no-break space alone", NBSP, false, false },
			{ "a malformed event", "\128 ", false, false },
			{ "a truncated event", "x\194", false, false },
			{ "a terminator before malformed text", " \255", true, false },
			{ "a value that is not text", { " " }, false, false },
		}
		for _, row in ipairs(rows) do
			helpers.it(row[1], function() helpers.assert_eq(answers(fresh(), row[2]), { row[3], row[4] }) end)
		end

		helpers.it("reads whole characters whatever utf8 library the host offers", function()
			local host = rawget(_G, "utf8")
			local real = require("core.lifecycle.engine.compat.utf8")
			local calls = 0
			local counted = {
				offset = function(...) calls = calls + 1; return real.offset(...) end,
				len = function(...) calls = calls + 1; return real.len(...) end,
			}
			for _, case in ipairs({ { nil }, { true }, { { offset = counted.offset } }, { { len = counted.len } }, { counted, used = true } }) do
				rawset(_G, "utf8", case[1])
				local ok, T = pcall(fresh)
				rawset(_G, "utf8", host)
				helpers.assert_true(ok, tostring(T))
				calls = 0
				helpers.assert_eq(answers(T, NNBSP .. STAR), { true, true })
				helpers.assert_eq(calls > 0, case.used == true, "a complete host library is used, a partial one is not")
			end
		end)
	end)

	helpers.describe("terminators: the event of the magic key", function()
		local T = fresh()
		for _, key in ipairs({ ":", ";", "!", "?", "%", "\226\130\172" }) do
			helpers.it(key .. " with or without its French space", function()
				helpers.assert_eq({ T.matches_magic_event(key, key), T.matches_magic_event(NBSP .. key, key),
					T.matches_magic_event(NNBSP .. key, key) }, { true, true, true })
				helpers.assert_eq({ T.matches_magic_event("x" .. key, key), T.matches_magic_event(" " .. key, key),
					T.matches_magic_event(NBSP, key) }, { false, false, false })
			end)
		end
		helpers.it("any other key only as itself", function()
			helpers.assert_eq({ T.matches_magic_event(STAR, STAR), T.matches_magic_event(NBSP .. STAR, STAR),
				T.matches_magic_event("x", STAR) }, { true, false, false })
		end)
		helpers.it("never what is not text, nor an unset key", function()
			helpers.assert_eq({ T.matches_magic_event(5, 5), T.matches_magic_event(nil, STAR), T.matches_magic_event(STAR, nil),
				T.matches_magic_event("", ""), T.matches_magic_event(nil, nil) }, { false, false, false, false, false })
		end)
	end)
end

--- One settings batch: the function, its reader, and a key off by default.
local function register_batch(helpers, set_name, read_name)
	helpers.describe("terminators: " .. set_name, function()
		helpers.it("commits every change at once", function()
			local T, lines = fresh()
			helpers.assert_eq(T[set_name]({ minus = true, slash = true, star = false }), true)
			helpers.assert_eq({ T[read_name]("minus"), T[read_name]("slash"), T[read_name]("star"), T[read_name]("quote") },
				{ true, true, false, false })
			for _, line in ipairs(lines) do helpers.assert_eq({ line[1], line[3] }, { "debug", 3 }) end
			helpers.assert_eq(T[set_name]({}), true, "no change is a valid batch")
		end)
		local refused = {
			["changes that are no table"] = "minus", ["an unknown key"] = { minus = true, nope = true },
			["a key that is no text"] = { [1] = true, minus = true }, ["an empty key"] = { [""] = true, minus = true },
			["a state that is no boolean"] = { minus = true, slash = 1 },
		}
		for name, changes in pairs(refused) do
			helpers.it("refuses " .. name .. " and changes nothing", function()
				local T, lines = fresh()
				helpers.assert_eq(T[set_name](changes), false)
				helpers.assert_eq({ T[read_name]("minus"), T[read_name]("slash") }, { false, false })
				helpers.assert_eq(levels(lines), { "error" })
				helpers.assert_eq(lines[1][2], MODULE)
			end)
		end
		helpers.it("refuses to publish lookups it cannot rebuild", function()
			local T, lines = fresh({ { key = "a", chars = { "a" }, consume = false }, { key = "b", chars = { "b" }, default_enabled = false } })
			T.TERMINATOR_DEFS[1].chars = 5
			helpers.assert_eq(T[set_name]({ b = true }), false)
			helpers.assert_eq({ T[read_name]("b"), T.is_terminator("a"), T.is_terminator("b") }, { false, true, false })
			helpers.assert_eq(levels(lines), { "error" })
		end)
	end)
end

local function register_settings(helpers)
	register_batch(helpers, "set_terminators_enabled", "is_terminator_enabled")
	register_batch(helpers, "set_terminators_consume", "is_terminator_consume")
	helpers.describe("terminators: what a setting changes while typing", function()
		helpers.it("an enabled delimiter ends a hotstring, a disabled one does not", function()
			local T = fresh()
			helpers.assert_eq({ T.set_terminator_enabled("slash", true), T.set_terminator_enabled("star", false) }, { true, true })
			helpers.assert_eq({ answers(T, "/"), answers(T, STAR) }, { { true, false }, { false, false } })
			helpers.assert_eq(T.set_terminator_enabled("nope", true), false)
		end)
		helpers.it("a consumed delimiter is swallowed only while it is enabled", function()
			local T = fresh()
			T.set_terminators_consume({ comma = true, slash = true, star = false })
			helpers.assert_eq({ answers(T, ","), answers(T, "/"), answers(T, STAR) }, { { true, true }, { false, false }, { true, false } })
			T.set_terminator_enabled("slash", true)
			helpers.assert_eq(answers(T, "/"), { true, true })
			T.set_terminators_consume({ slash = false })
			helpers.assert_eq({ answers(T, ","), answers(T, "/") }, { { true, true }, { true, false } }, "the others keep their choice")
			helpers.assert_eq(T.TERMINATOR_DEFS[11].consume, false, "the shipped default stays what a reset returns to")
		end)
		helpers.it("a user's own delimiter keeps the choice in its record", function()
			local T = fresh()
			T.add_custom_terminator("mine", "x", "Mine", true)
			helpers.assert_eq(T.set_terminators_consume({ mine = false, comma = true }), false)
			helpers.assert_eq({ T.is_terminator_consume("mine"), T.is_terminator_consume("comma") }, { true, false })
			helpers.assert_eq(T.set_terminators_consume({ comma = true }), true)
		end)
	end)
end

local function register_custom_validation(helpers)
	helpers.describe("terminators: a candidate delimiter", function()
		local rows = {
			-- { name, reason, key, char, label, consume }
			{ "a key that is no text", "invalid_key", 5, "x", "X", true }, { "an empty key", "invalid_key", "", "x", "X", true },
			{ "no character", "invalid_character", "k", nil, "X", true }, { "an empty character", "invalid_character", "k", "", "X", true },
			{ "two characters", "invalid_character", "k", "xy", "X", true }, { "malformed text", "invalid_character", "k", "\194", "X", true },
			{ "a label that is no text", "invalid_label", "k", "x", 5, true }, { "an empty label", "invalid_label", "k", "x", "", true },
			{ "no choice of consumption", "invalid_consume", "k", "x", "X", nil },
			{ "a shipped key", "key_collision", "comma", "x", "X", true },
			{ "a shipped character", "character_collision", "k", "\n", "X", true },
			{ "another delimiter of the user", "character_collision", "k", "m", "X", true },
		}
		for _, row in ipairs(rows) do
			helpers.it("is refused for " .. row[1], function()
				local T, lines = fresh()
				T.add_custom_terminator("mine", "m", "Mine", false)
				local count, logged = #T.TERMINATOR_DEFS, #lines
				helpers.assert_eq({ T.validate_custom_terminator(row[3], row[4], row[5], row[6]) }, { false, row[2] })
				helpers.assert_eq(T.add_custom_terminator(row[3], row[4], row[5], row[6]), false)
				helpers.assert_eq({ #T.TERMINATOR_DEFS, #lines, lines[#lines][1] }, { count, logged + 1, "error" })
			end)
		end
		helpers.it("is one character, of any length in bytes", function()
			local T = fresh()
			for _, char in ipairs({ "x", "\195\169", "\226\130\172", "\240\159\154\128" }) do
				helpers.assert_eq({ T.validate_character(char) }, { true })
				helpers.assert_eq({ T.validate_custom_terminator("k", char, "X", false) }, { true })
			end
			helpers.assert_eq({ T.validate_character(5) }, { false, "invalid_character" })
		end)
	end)
end

local function register_custom_lifecycle(helpers)
	helpers.describe("terminators: a user's own delimiter", function()
		helpers.it("is added last, enabled, with its choice of consumption", function()
			local T, lines = fresh()
			local count = #T.TERMINATOR_DEFS
			helpers.assert_eq({ T.add_custom_terminator("mine", "x", "Mine", true), T.add_custom_terminator("other", "y", "Other", false) },
				{ true, true })
			helpers.assert_eq({ T.TERMINATOR_DEFS[count + 1], T.TERMINATOR_DEFS[count + 2], #T.TERMINATOR_DEFS }, {
				{ key = "mine", chars = { "x" }, label = "Mine", consume = true, default_enabled = true, custom = true },
				{ key = "other", chars = { "y" }, label = "Other", consume = false, default_enabled = true, custom = true }, count + 2 })
			helpers.assert_eq({ answers(T, "x"), answers(T, "y") }, { { true, true }, { true, false } })
			helpers.assert_eq({ T.is_terminator_enabled("mine"), T.is_terminator_consume("mine"), T.is_terminator_consume("other") },
				{ true, true, false })
			helpers.assert_eq(levels(lines), { "info", "info" })
		end)
		helpers.it("is updated in place and stays disabled", function()
			local T, lines = fresh()
			T.add_custom_terminator("mine", "x", "Mine", true)
			T.add_custom_terminator("other", "y", "Other", true)
			T.set_terminator_enabled("mine", false)
			local count = #T.TERMINATOR_DEFS
			helpers.assert_eq(T.add_custom_terminator("mine", "z", "Renamed", false), true)
			helpers.assert_eq({ T.TERMINATOR_DEFS[count - 1], #T.TERMINATOR_DEFS },
				{ { key = "mine", chars = { "z" }, label = "Renamed", consume = false, default_enabled = true, custom = true }, count })
			helpers.assert_eq({ T.is_terminator_enabled("mine"), T.is_terminator_consume("mine"), T.is_terminator("z") }, { false, false, false })
			T.set_terminator_enabled("mine", true)
			helpers.assert_eq({ answers(T, "z"), answers(T, "x") }, { { true, false }, { false, false } })
			helpers.assert_eq(levels(lines), { "info", "info", "debug", "debug", "debug" })
		end)
		helpers.it("may be saved again with the character it has", function()
			local T = fresh()
			T.add_custom_terminator("mine", "x", "Mine", true)
			helpers.assert_eq({ T.validate_custom_terminator("mine", "x", "Renamed", false) }, { true })
			helpers.assert_eq({ T.add_custom_terminator("mine", "x", "Renamed", false), T.terminator_is_consumed("x") }, { true, false })
		end)
		helpers.it("updated while enabled answers at once", function()
			local T = fresh()
			T.add_custom_terminator("mine", "x", "Mine", true)
			T.add_custom_terminator("mine", "z", "Mine", false)
			helpers.assert_eq({ answers(T, "z"), answers(T, "x") }, { { true, false }, { false, false } })
		end)
		helpers.it("is removed with its states, and only it", function()
			local T, lines = fresh()
			local shipped = #T.TERMINATOR_DEFS
			T.add_custom_terminator("mine", "x", "Mine", true)
			T.add_custom_terminator("other", "y", "Other", true)
			helpers.assert_eq(T.remove_custom_terminator("mine"), true)
			helpers.assert_eq({ #T.TERMINATOR_DEFS, T.TERMINATOR_DEFS[shipped + 1].key }, { shipped + 1, "other" })
			helpers.assert_eq({ answers(T, "x"), answers(T, "y") }, { { false, false }, { true, true } })
			helpers.assert_eq({ T.is_terminator_enabled("mine"), T.is_terminator_consume("mine") }, { false, false })
			helpers.assert_eq({ T.set_terminator_enabled("mine", true), T.set_terminators_consume({ mine = true }) }, { false, false },
				"a removed delimiter is unknown to the settings")
			helpers.assert_eq(levels(lines), { "info", "info", "info", "error", "error" })
		end)
		helpers.it("is told from another one when removed", function()
			local T = fresh()
			local shipped = #T.TERMINATOR_DEFS
			T.add_custom_terminator("mine", "x", "Mine", true)
			T.add_custom_terminator("other", "y", "Other", true)
			helpers.assert_eq({ T.remove_custom_terminator("nope"), T.remove_custom_terminator("other") }, { false, true })
			helpers.assert_eq({ #T.TERMINATOR_DEFS, T.TERMINATOR_DEFS[shipped + 1].key }, { shipped + 1, "mine" })
		end)
		helpers.it("a shipped or unknown delimiter is never removed", function()
			local T, lines = fresh()
			local count = #T.TERMINATOR_DEFS
			helpers.assert_eq({ T.remove_custom_terminator("comma"), T.remove_custom_terminator("nope"), T.remove_custom_terminator(nil) },
				{ false, false, false })
			helpers.assert_eq({ #T.TERMINATOR_DEFS, answers(T, ",") }, { count, { true, false } })
			helpers.assert_eq(levels(lines), { "warn", "warn", "warn" })
		end)
	end)
end

local function register_magic_key(helpers)
	helpers.describe("terminators: the magic key", function()
		helpers.it("takes the place of the star and stays consumed", function()
			local T, lines = fresh()
			helpers.assert_eq(T.update_magic_key("\194\167"), true)
			helpers.assert_eq({ answers(T, "\194\167"), answers(T, STAR), answers(T, ",") }, { { true, true }, { false, false }, { true, false } })
			helpers.assert_eq(lines, {})
		end)
		helpers.it("refuses what is not one character", function()
			local T, lines = fresh()
			helpers.assert_eq({ T.update_magic_key("ab"), T.update_magic_key(nil) }, { false, false })
			helpers.assert_eq(answers(T, STAR), { true, true })
			helpers.assert_eq(levels(lines), { "error", "error" })
		end)
		helpers.it("says so when the catalogue has no star", function()
			local T, lines = fresh({ { key = "a", chars = { "a" } } })
			helpers.assert_eq({ T.update_magic_key("x"), T.is_terminator("x"), T.is_terminator("a") }, { false, false, true })
			helpers.assert_eq(levels(lines), { "error" })
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	register_catalogue(helpers)
	register_events(helpers)
	register_settings(helpers)
	register_custom_validation(helpers)
	register_custom_lifecycle(helpers)
	register_magic_key(helpers)
end

return M
