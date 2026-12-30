--- tests/unit/hotstrings/engine/matcher/test_matcher_rule_edges.lua

--- ==============================================================================
--- MODULE: Edges Of The Shared Matching Rules
--- DESCRIPTION:
--- Boundaries the other matcher tests do not reach: where a programming error is
--- reported, characters at the limits of their encoding, what a chain remembers,
--- the order of a collision report and where a longer hotstring is searched.
--- ==============================================================================

local helpers = require("tests.helpers")
local Cascade = require("hotstrings.engine.matcher.cascade")
local Collisions = require("hotstrings.engine.matcher.collisions")
local Delay = require("hotstrings.engine.matcher.delay_rules")
local Plan = require("hotstrings.engine.matcher.injection_plan")
local Reminder = require("hotstrings.engine.matcher.reminder")
local Longer = require("hotstrings.engine.matcher.longer_match")
local Sentence = require("hotstrings.engine.matcher.sentence_language")
local SuffixIndex = require("hotstrings.engine.matcher.suffix_index")
local Scope = require("hotstrings.engine.matcher.terminator_scope")
local Candidates = require("hotstrings.engine.matcher.candidates")
local Catalogue = require("layouts.engine.layers.terminators_catalogue")

local HERE = "test_matcher_rule_edges.lua"

--- A refusal must point at the line that made the faulty call.
local function reported_here(body)
	local ok, failure = pcall(body)
	helpers.assert_eq(ok, false, "expected a refusal")
	helpers.assert_contains(tostring(failure), HERE)
end

helpers.describe("shared matcher: a misuse is reported at its caller", function()
	helpers.it("names the faulty line of every refused argument", function()
		reported_here(function() Delay.within_expansion_delay({}, 1, -1) end)
		reported_here(function() Delay.within_expansion_delay({}, 1, 0, 0) end)
		reported_here(function() Delay.complex_delay_multiplier(true, true, 1, 0, 1) end)
		reported_here(function() Delay.complex_delay_multiplier(true, true, 1, 1, -1) end)
		reported_here(function() Delay.idle_resets_word(0, 1, -1, 0) end)
		reported_here(function() Delay.idle_resets_word(0, 1, 1, -1) end)
		reported_here(function() Plan.erase_count(1) end)
		reported_here(function() Plan.erase_count({ trigger_len = -1, event_len = 1 }) end)
		reported_here(function() Plan.erase_count({ trigger_len = 1, event_len = -1 }) end)
		reported_here(function() Plan.erase_count({ trigger_len = 1, event_len = 1 }) end)
		reported_here(function() Plan.erase_count({ trigger_len = 1, event_len = 1, event_on_screen = true }) end)
		reported_here(function() Plan.build(1) end)
		reported_here(function() Plan.build({}) end)
		reported_here(function() Collisions.detect(1) end)
		reported_here(function() Collisions.detect({ 1 }) end)
		reported_here(function() Reminder.new({}) end)
		reported_here(function()
			Reminder.new({ entries = print, generation = print, now_ms = print, defer = print })
		end)
	end)

	helpers.it("says which argument is wrong", function()
		local ok, failure = pcall(Plan.erase_count,
			{ path = "sideways", trigger_len = 1, event_len = 1, event_on_screen = true })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(failure, "path must be 'auto' or 'terminator', got sideways")
		ok, failure = pcall(Reminder.new, {})
		helpers.assert_contains(failure, "the hotstring reminder needs the entries port")
		ok, failure = pcall(Scope.builtin_state_leaves, "text")
		helpers.assert_contains(failure, "word-delimiter leaves need a decoded configuration")
	end)

	helpers.it("accepts an event of no characters", function()
		helpers.assert_eq(Plan.erase_count({ path = "auto", trigger_len = 2, event_len = 0,
			event_on_screen = false }), 2)
	end)
end)

helpers.describe("shared matcher: chains and characters at their limits", function()
	helpers.it("splits at the first lead byte of each encoded length", function()
		helpers.assert_eq(#Cascade.codepoints("\224\160\128a"), 2)
		helpers.assert_eq(#Cascade.codepoints("\240\144\128\128a"), 2)
		helpers.assert_eq(#Cascade.codepoints("\192a"), 1)
		helpers.assert_eq(#Cascade.codepoints("\223\191a"), 2)
	end)

	helpers.it("remembers every spec of the chain and stamps the carried end character", function()
		local steps = {
			{ key = "b", backspace_count = 1, replacement = "c" },
			{ key = "b", backspace_count = 1, replacement = "d" },
		}
		local times, asked = nil, 0
		local net = Cascade.resolve({ buffer = { "a" }, max_arrows = 9, stamp = 7,
			first = { key = "a", backspace_count = 1, replacement = "b", terminator = " " },
			pick = function(_, vtimes)
				asked = asked + 1
				times = times or { (table.unpack or unpack)(vtimes) }
				return steps[asked]
			end })
		helpers.assert_eq(net.steps, 2)
		helpers.assert_eq(#times, 2)
		helpers.assert_eq(times[2], 7)
	end)
end)

helpers.describe("shared matcher: the order of the collision report", function()
	local function record(trigger, output, label, fields)
		local out = { trigger = trigger, output = output, label = label, priority = 0, order = 1 }
		for key, value in pairs(fields or {}) do out[key] = value end
		return out
	end

	helpers.it("lists overrides and masks by trigger, then by winner", function()
		local records, order = {}, 0
		local function add(trigger, output, label, fields)
			order = order + 1
			local entry = record(trigger, output, label, fields)
			entry.order = order
			records[#records + 1] = entry
		end
		for _, trigger in ipairs({ "mm", "cc", "xx", "aa" }) do
			add(trigger, "1", "w")
			add(trigger, "2", "l")
		end
		add("cc", "3", "v", { auto = true })
		add("cc", "4", "l", { auto = true })
		for _, trigger in ipairs({ "qzz", "bzz", "nzz" }) do add(trigger, trigger, "m") end
		add("zz", "hidden", "h")
		local report = Collisions.detect(records)
		local seen = {}
		for _, item in ipairs(report.overrides) do seen[#seen + 1] = item.trigger .. ":" .. item.winner end
		helpers.assert_eq(table.concat(seen, " "), "aa:w cc:v cc:w mm:w xx:w")
		seen = {}
		for _, item in ipairs(report.masks) do seen[#seen + 1] = item.trigger end
		helpers.assert_eq(table.concat(seen, " "), "bzz nzz qzz")
	end)
end)

helpers.describe("shared matcher: where a longer hotstring is searched", function()
	local function entry(trigger, fields)
		local mapping = { trigger = trigger, tlen = #trigger, auto_expand = true, priority = 0 }
		for key, value in pairs(fields or {}) do mapping[key] = value end
		return mapping
	end

	local function expected(entries, short, typed, covered, boundary)
		local cps = {}
		for char in typed:gmatch(".") do cps[#cps + 1] = char end
		return Longer.expected({}, function(visit)
			for _, mapping in ipairs(entries) do visit(mapping) end
		end, short, cps, covered, boundary)
	end

	helpers.it("finds it wherever it sits in the catalogue", function()
		local short = entry("ab")
		for position = 1, 9 do
			local entries = {}
			for index = 1, 9 do entries[index] = entry("q" .. index .. "rs") end
			table.insert(entries, position, entry("abc"))
			helpers.assert_eq(expected(entries, short, "ab", 2, true), true, "position " .. position)
		end
	end)

	helpers.it("reads a trigger made of pattern characters as written", function()
		local short = entry("a(")
		helpers.assert_eq(expected({ short, entry("a(b") }, short, "a(", 2, true), true)
		local dot = entry("a.")
		helpers.assert_eq(expected({ dot, entry("axb") }, dot, "a.", 2, true), false)
	end)

	helpers.it("sees an occurrence that overlaps the first one", function()
		local short, word = entry("aa"), entry("aaab", { is_word = true })
		helpers.assert_eq(expected({ short, word }, short, "aaa", 2, true), true)
	end)

	helpers.it("lets a dropped catalogue be collected", function()
		local probe = setmetatable({}, { __mode = "v" })
		do
			local catalogue, mapping = {}, entry("abc")
			probe[1] = mapping
			Longer.expected(catalogue, function(visit) visit(mapping) end, entry("ab"), { "a", "b" }, 2, true)
		end
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_nil(probe[1])
	end)
end)

helpers.describe("shared matcher: a retired catalogue", function()
	helpers.it("lets a bucket that was searched be collected", function()
		local Matcher = require("hotstrings.engine.matcher")
		local probe = setmetatable({}, { __mode = "v" })
		do
			local bucket = { { trigger = "a", tlen = 1, replacement = "b", auto_expand = true } }
			probe[1] = bucket
			Matcher.best_match_at({ "a" }, { a = bucket }, 1, true, true)
		end
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_nil(probe[1], "a reload must not keep the retired catalogue")
	end)
end)

helpers.describe("shared matcher: single keys, words and delimiters", function()
	helpers.it("offers what a single typed character completes", function()
		local rows = Candidates.at(function() return "out" end, { a = { { trigger = "a", auto_expand = true } } },
			{ "a" }, true)
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq(rows[1].fires, true)
	end)

	helpers.it("reads single letters as words and a text of exactly the read length whole", function()
		helpers.assert_eq(Sentence.releases("è ", { "en" }), true)
		helpers.assert_eq(Sentence.releases("È ", { "en" }), true)
		helpers.assert_eq(Sentence.releases("dans" .. string.rep(",", 396), { "en" }), true)
		helpers.assert_eq(Sentence.releases("dans UNE ", { "en" }), false)
	end)

	helpers.it("walks back over text that starts inside a character", function()
		local index = SuffixIndex.new({ { trigger = "\128a" }, { trigger = "ba" }, { trigger = "ca" },
			{ trigger = "da" }, { trigger = "ea" } })
		helpers.assert_eq(#SuffixIndex.candidates(index, "\128a"), 1)
	end)

	helpers.it("leaves the user's own delimiters out of the shipped defaults", function()
		table.insert(Catalogue, { key = "mine", custom = true, default_enabled = true, consume = true })
		local defaults, consume = Scope.defaults(), Scope.consume_defaults()
		table.remove(Catalogue)
		helpers.assert_nil(defaults.mine)
		helpers.assert_nil(consume.mine)
	end)
end)
