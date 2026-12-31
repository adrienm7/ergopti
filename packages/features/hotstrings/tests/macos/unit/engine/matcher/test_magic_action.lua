--- tests/unit/hotstrings/engine/matcher/test_magic_action.lua

--- ==============================================================================
--- MODULE: What the Magic Key Fires
--- DESCRIPTION:
--- The action the magic key would take on a buffer, as the preview bubble and
--- the key itself read it: which hotstrings are tried, in what order, which one
--- wins and which rows may be shown.
--- ==============================================================================

local helpers = require("tests.helpers")
local Magic = require("hotstrings.engine.matcher.magic_action")

local NBSP, NNBSP = "\xC2\xA0", "\xE2\x80\xAF"

--- A mapping that writes `out`; nil `out` declines, `noop` changes nothing.
local function map(name, fields)
	local m = { trigger = name, out = name .. "!", tlen = #name, priority = 1 }
	for key, value in pairs(fields or {}) do m[key] = value end
	if m.declines then m.out = nil end
	return m
end
local function star(name, fields)
	local out = map(name, fields)
	out.auto, out.has_magic = true, true
	return out
end
local function literal(name, fields)
	local out = map(name, fields)
	out.auto, out.has_magic = true, false
	return out
end

--- An expander stand-in over explicit buckets.
--- @param spec table magic, star, bare_star, literal, bare_literal, tail (by tail char), terminator.
local function engine_of(spec)
	local calls = { fired = {}, terminator = {}, tails = {} }
	local registry = {
		mappings_for_star_tail = function(tail, buffer)
			if tail == "" then return spec.bare_star end
			calls.star_args = { tail, buffer }
			return spec.star
		end,
		is_terminator = function(key) return key == (spec.terminator or spec.magic or "★") end,
		mappings_for_tail = function(tail, buffer)
			calls.tails[#calls.tails + 1] = { tail, buffer }
			return spec.tail and spec.tail[tail]
		end,
	}
	if spec.literal or spec.bare_literal then
		registry.mappings_for_literal_magic_tail = function(tail)
			if tail == "" then return spec.bare_literal end
			return spec.literal
		end
	end
	return {
		state = { magic_key = spec.magic or "★" },
		registry = registry,
		group_active = function(m) return m.inactive ~= true end,
		would_fire = function(m, buffer)
			calls.fired[#calls.fired + 1] = { m.trigger, buffer }
			if m.noop then return nil, "typed", nil, true end
			return m.out, m.out and "typed:" .. m.trigger or nil, m.out and "repl:" .. m.trigger or nil
		end,
		terminator_match = function(m, buffer, chars, explicit)
			calls.terminator[#calls.terminator + 1] = { m.trigger, buffer, chars, explicit }
			if m.declines then return nil end
			return { covers = m.tlen + 1, eff_plain = m.out, typed_trigger = "typed:" .. m.trigger,
				eff_repl = "repl:" .. m.trigger, is_noop = m.noop == true }
		end,
	}, calls
end

local function names(list)
	local out = {}
	for index, action in ipairs(list) do out[index] = action.mapping.trigger end
	return out
end

helpers.describe("magic key: the uppercase of a letter key", function()
	helpers.it("answers the capital of a letter and nothing for any other key", function()
		helpers.assert_eq(Magic.cased_magic("a"), "A")
		helpers.assert_eq(Magic.cased_magic("é"), "É")
		helpers.assert_nil(Magic.cased_magic("★"))
		helpers.assert_nil(Magic.cased_magic("A"))
		helpers.assert_nil(Magic.cased_magic("ab"))
		helpers.assert_nil(Magic.cased_magic(""))
		helpers.assert_nil(Magic.cased_magic(nil))
		helpers.assert_nil(Magic.cased_magic(7))
	end)
end)

helpers.describe("magic key: refusals", function()
	helpers.it("answers nothing for a missing buffer, a bad predicate, no key or another key", function()
		local engine = engine_of({ star = { star("ab") } })
		helpers.assert_true(Magic.resolve(engine, "a") ~= nil)
		helpers.assert_nil(Magic.resolve(engine, nil))
		helpers.assert_nil(Magic.resolve(engine, "a", true))
		helpers.assert_nil(Magic.resolve(engine, "a", nil, "x"))
		engine.state.magic_key = ""
		helpers.assert_nil(Magic.resolve(engine, "a"))
		engine.state.magic_key = nil
		helpers.assert_nil(Magic.resolve(engine, "a"))
	end)

	helpers.it("answers nothing, and builds no buffer, when no hotstring can end here", function()
		local engine, calls = engine_of({})
		helpers.assert_nil(Magic.resolve(engine, "a"))
		helpers.assert_eq(#calls.fired, 0)
		helpers.assert_nil(Magic.resolve(engine_of({ star = { star("ab", { declines = true }) } }), "a"))
	end)
end)

helpers.describe("magic key: immediate hotstrings", function()
	helpers.it("lists what the key completes, by registry rank, the winner first", function()
		local engine, calls = engine_of({
			star = { star("s2", { registry_rank = 4 }), star("plain", { has_magic = false }) },
			bare_star = { star("b1", { registry_rank = 1 }), star("unranked") },
			literal = { literal("l3", { registry_rank = 3 }) },
			bare_literal = { literal("l2", { registry_rank = 2 }) },
		})
		engine.registry.mappings_for_star_tail = (function(inner)
			return function(tail, buffer)
				local bucket = inner(tail, buffer)
				if tail == "" then return bucket end
				bucket[2].has_magic = false
				return bucket
			end
		end)(engine.registry.mappings_for_star_tail)
		local result = Magic.resolve(engine, "xy")
		helpers.assert_eq(names(result.attempts), { "b1", "l2", "l3", "s2", "unranked" })
		helpers.assert_eq(names(result.candidates), { "b1", "l2", "l3", "s2", "unranked" })
		helpers.assert_eq(calls.star_args, { "y", "xy" })
		helpers.assert_eq(calls.fired[1][2], "xy★")
		local winner = result.winner
		helpers.assert_eq(winner.mapping.trigger, "b1")
		helpers.assert_eq(winner.kind, "star")
		helpers.assert_eq(winner.covers, 2)
		helpers.assert_eq(winner.eff_plain, "b1!")
		helpers.assert_eq(winner.typed, "typed:b1")
		helpers.assert_eq(winner.eff_repl, "repl:b1")
		helpers.assert_eq(winner.is_noop, false)
		helpers.assert_eq(winner.reachable, true)
		helpers.assert_eq(result.attempts[2].kind, "literal_auto")
	end)

	helpers.it("skips the hotstrings of a group that is off and the non-immediate ones", function()
		local engine = engine_of({
			star = { star("off", { inactive = true }), map("waits", { has_magic = true }), star("on") },
			literal = { literal("loff", { inactive = true }), map("lwaits"), star("magical"), literal("lon") },
		})
		helpers.assert_eq(names(Magic.resolve(engine, "a").attempts), { "on", "lon" })
	end)

	helpers.it("asks only the literal ones whether their timing still allows them", function()
		local engine = engine_of({ star = { star("s") }, literal = { literal("late"), literal("fresh") } })
		local asked = {}
		local result = Magic.resolve(engine, "a", function(m)
			asked[#asked + 1] = m.trigger
			return m.trigger == "fresh", 0.25
		end)
		helpers.assert_eq(asked, { "late", "fresh" })
		helpers.assert_eq(names(result.attempts), { "s", "fresh" })
		helpers.assert_eq(result.attempts[2].remaining_delay, 0.25)
		helpers.assert_nil(result.attempts[1].remaining_delay)
	end)

	helpers.it("completes an uppercase trigger with the capital of a letter key", function()
		local engine, calls = engine_of({ magic = "a", star = { star("s") } })
		Magic.resolve(engine, "x", nil, "A")
		helpers.assert_eq(calls.fired[1][2], "xA")
		Magic.resolve(engine, "x", nil, "a")
		helpers.assert_eq(calls.fired[2][2], "xa")
		Magic.resolve(engine, "x")
		helpers.assert_eq(calls.fired[3][2], "xa")
	end)

	helpers.it("spells a spaced punctuation key as the configured one", function()
		local engine, calls = engine_of({ magic = ";", star = { star("s") } })
		Magic.resolve(engine, "x", nil, NBSP .. ";")
		helpers.assert_eq(calls.fired[1][2], "x;")
	end)

	helpers.it("lets a mask block everything after it", function()
		local engine = engine_of({ star = { star("mask", { noop = true, registry_rank = 1 }),
			star("after", { registry_rank = 2 }) } })
		local result = Magic.resolve(engine, "a")
		helpers.assert_eq(names(result.attempts), { "mask" })
		helpers.assert_eq(result.attempts[1].is_noop, true)
		helpers.assert_nil(result.winner)
		helpers.assert_eq(names(result.candidates), {})
	end)
end)

helpers.describe("magic key: hotstrings that wait for an end character", function()
	helpers.it("lists what the key ends, with what each one covers", function()
		local engine, calls = engine_of({ tail = { b = { map("ab"), star("auto"), map("off", { inactive = true }),
			map("nope", { declines = true }) } } })
		local result = Magic.resolve(engine, "ab")
		helpers.assert_eq(calls.terminator[1], { "ab", "ab★", "★", true })
		helpers.assert_eq(calls.tails[1], { "b", "ab" })
		helpers.assert_eq(names(result.attempts), { "ab", "ab" })
		helpers.assert_eq(names(result.candidates), { "ab" })
		local winner = result.winner
		helpers.assert_eq(winner.kind, "autocorrect")
		helpers.assert_eq(winner.covers, 3)
		helpers.assert_eq(winner.eff_plain, "ab!")
		helpers.assert_eq(winner.typed, "typed:ab")
		helpers.assert_eq(winner.eff_repl, "repl:ab")
		helpers.assert_eq(winner.is_noop, false)
	end)

	helpers.it("ends nothing on an empty buffer or with a key that is no end character", function()
		local engine, calls = engine_of({ tail = { b = { map("ab") } } })
		helpers.assert_nil(Magic.resolve(engine, ""))
		local other = engine_of({ terminator = "!", tail = { b = { map("ab") } } })
		helpers.assert_nil(Magic.resolve(other, "ab"))
		helpers.assert_eq(#calls.tails, 0)
	end)

	-- Only the empty buffer is refused: any typed word, however spelled, is read.
	helpers.it("ends a hotstring on any typed word", function()
		for _, word in ipairs({ "mutated", "x" }) do
			local tail = word:sub(-1)
			local engine = engine_of({ magic = ";", tail = { [tail] = { map("t" .. tail) } } })
			local result = Magic.resolve(engine, word)
			helpers.assert_true(result ~= nil, "the key must end a hotstring after " .. word)
			helpers.assert_eq(result.winner.mapping.trigger, "t" .. tail)
		end
	end)

	helpers.it("tries a longer or higher-ranked one before the immediate one, a tie after it", function()
		local function order(end_fields)
			local engine = engine_of({ star = { star("au", { tlen = 3, priority = 5 }) },
				tail = { b = { map("en", end_fields) } } })
			local result = Magic.resolve(engine, "ab")
			return names(result.attempts), result.winner.mapping.trigger
		end
		local attempts, winner = order({ tlen = 4, priority = 1 })
		helpers.assert_eq(attempts, { "en", "au", "en" })
		helpers.assert_eq(winner, "en")
		attempts, winner = order({ tlen = 3, priority = 6 })
		helpers.assert_eq(winner, "en")
		attempts, winner = order({ tlen = 3, priority = 5 })
		helpers.assert_eq(attempts, { "au", "en" })
		helpers.assert_eq(winner, "au")
		attempts, winner = order({ tlen = 2, priority = 9 })
		helpers.assert_eq(winner, "au")
	end)

	helpers.it("shows the end-character rows first", function()
		local engine = engine_of({ star = { star("au") }, tail = { b = { map("en", { tlen = 1 }) } } })
		helpers.assert_eq(names(Magic.resolve(engine, "ab").candidates), { "en", "au" })
	end)
end)

helpers.describe("magic key: a space typed before a punctuation key", function()
	local function resolve(magic, space, event_chars, buffer)
		local shared = map("both" .. space, { registry_rank = 2 })
		local engine, calls = engine_of({ magic = magic, tail = {
			[space] = { shared }, b = { shared, map("word", { registry_rank = 1 }) },
		} })
		return Magic.resolve(engine, buffer or ("ab" .. space), nil, event_chars), calls
	end

	for _, magic in ipairs({ ";", ":" }) do
		for index, space in ipairs({ NBSP, NNBSP }) do
			helpers.it("finds the word before the space with key " .. magic .. " (space " .. index .. ")", function()
				local result, calls = resolve(magic, space)
				helpers.assert_eq(calls.tails[2], { "b", "ab" })
				helpers.assert_eq(names(result.attempts),
					{ "word", "both" .. space, "word", "both" .. space })
			end)
		end
	end

	helpers.it("does not for another key, a plain space, or a key typed with its own space", function()
		local result = resolve("★", NBSP)
		helpers.assert_eq(names(result.candidates), { "both" .. NBSP })
		result = resolve(";", " ")
		helpers.assert_eq(names(result.candidates), { "both " })
		result = resolve(";", NBSP, NBSP .. ";")
		helpers.assert_eq(names(result.candidates), { "both" .. NBSP })
	end)

	helpers.it("looks for nothing before a space that starts the buffer", function()
		local result, calls = resolve(";", NBSP, nil, NBSP)
		helpers.assert_eq(#calls.tails, 1)
		helpers.assert_eq(names(result.candidates), { "both" .. NBSP })
	end)
end)
