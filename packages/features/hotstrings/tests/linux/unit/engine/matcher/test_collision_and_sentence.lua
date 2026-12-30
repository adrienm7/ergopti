--- tests/unit/hotstrings/engine/matcher/test_collision_and_sentence.lua

--- ==============================================================================
--- MODULE: Collision Report, Chain And Sentence Language (shared)
--- DESCRIPTION:
--- What the collision report refuses, counts and abbreviates, how a chain of
--- expansions becomes one edit, and where the words already typed release an
--- entry a typed language keeps out.
--- ==============================================================================

local helpers = require("tests.helpers")
local Collisions = require("hotstrings.engine.matcher.collisions")
local Cascade = require("hotstrings.engine.matcher.cascade")
local Sentence = require("hotstrings.engine.matcher.sentence_language")

local function record(fields)
	local out = { trigger = "ab", output = "one", label = "g.a", priority = 0, order = 1 }
	for key, value in pairs(fields or {}) do out[key] = value end
	return out
end

local function refused(records, needle)
	local ok, failure = pcall(Collisions.detect, records)
	helpers.assert_eq(ok, false, "expected a refusal")
	helpers.assert_contains(tostring(failure), needle)
end

helpers.describe("shared.collisions: the records it refuses", function()
	helpers.it("names the first malformed record", function()
		refused("x", "records must be a table")
		for _, broken in ipairs({ { trigger = 1 }, { trigger = "" }, { output = 1 }, { label = 1 },
			{ priority = "1" }, { order = "1" } }) do
			refused({ record(), record(broken) }, "record 2 is malformed")
		end
		refused({ false }, "record 1 is malformed")
	end)
end)

helpers.describe("shared.collisions: who wins and what is listed", function()
	helpers.it("ranks by length, priority then registration order", function()
		local report = Collisions.detect({
			record({ label = "g.late", output = "two", order = 2 }),
			record({ label = "g.early", order = 1 }),
		})
		helpers.assert_eq(report.overrides[1].winner, "g.early")
		helpers.assert_eq(report.overrides[1].reason, "order")
		report = Collisions.detect({
			record({ label = "g.low", order = 1 }),
			record({ label = "g.high", output = "two", order = 2, priority = 5 }),
		})
		helpers.assert_eq(report.overrides[1].winner, "g.high")
		helpers.assert_eq(report.overrides[1].reason, "priority")
		report = Collisions.detect({
			record({ label = "g.low", order = 1 }),
			record({ label = "me", output = "two", order = 2, priority = 5, personal = true }),
		})
		helpers.assert_eq(report.overrides[1].reason, "personal")
		report = Collisions.detect({
			record({ label = "me2", order = 1, personal = true }),
			record({ label = "me", output = "two", order = 2, priority = 5, personal = true }),
		})
		helpers.assert_eq(report.overrides[1].reason, "priority")
	end)

	helpers.it("names each losing section once and only real conflicts", function()
		local report = Collisions.detect({
			record({ label = "w" }),
			record({ label = "w", output = "two", order = 2 }),
			record({ label = "same", order = 3 }),
			record({ label = "l", output = "two", order = 4 }),
			record({ label = "l", output = "three", order = 5 }),
		})
		helpers.assert_eq(#report.overrides, 1)
		helpers.assert_eq(table.concat(report.overrides[1].losers, "|"), "l")
		helpers.assert_eq(#Collisions.detect({ record(), record({ label = "x", order = 2 }) }).overrides, 0)
	end)

	helpers.it("keeps apart completion kinds and exact case pairs", function()
		local function count(second)
			second.output, second.label, second.order = "two", "x", 2
			return #Collisions.detect({ record({ exact = true }), record(second) }).overrides
		end
		helpers.assert_eq(count({ trigger = "AB", exact = true }), 0)
		helpers.assert_eq(count({ trigger = "AB" }), 1)
		helpers.assert_eq(count({ exact = true }), 1)
		helpers.assert_eq(count({ auto = true }), 0)
	end)

	helpers.it("reports the longest entry an identity rule hides", function()
		local report = Collisions.detect({
			record({ trigger = "xabc", output = "xabc", label = "mask" }),
			record({ trigger = "abc", output = "long", label = "l", order = 2 }),
			record({ trigger = "bc", output = "short", label = "s", order = 3 }),
			record({ trigger = "abc", output = "better", label = "b", order = 4, priority = 2 }),
		})
		helpers.assert_eq(#report.masks, 1)
		helpers.assert_eq(report.masks[1].hidden, "abc")
		helpers.assert_eq(report.masks[1].hidden_label, "b")
		helpers.assert_eq(report.masks[1].label, "mask")
	end)

	helpers.it("sees an identity through its case unless the entry is exact", function()
		local function masks(mask)
			mask.label = "mask"
			return #Collisions.detect({ record(mask), record({ trigger = "b", label = "s", order = 2 }) }).masks
		end
		helpers.assert_eq(masks({ trigger = "ab", output = "AB" }), 1)
		helpers.assert_eq(masks({ trigger = "ab", output = "AB", exact = true }), 0)
		helpers.assert_eq(masks({ trigger = "ab", output = "ab", exact = true }), 1)
		helpers.assert_eq(masks({ trigger = "ab", output = "ab", auto = true }), 0)
	end)
end)

helpers.describe("shared.collisions: the log line", function()
	local function report(count)
		local records = {}
		for index = 1, count do
			local trigger = "t" .. string.char(96 + index)
			records[#records + 1] = record({ trigger = trigger, label = "w", order = 2 * index })
			records[#records + 1] = record({ trigger = trigger, label = "l", output = "two", order = 2 * index + 1 })
		end
		records[#records + 1] = record({ trigger = "zz", output = "zz", label = "m", order = 90 })
		records[#records + 1] = record({ trigger = "z", output = "last", label = "h", order = 91 })
		return Collisions.detect(records)
	end

	helpers.it("names three items and counts the rest", function()
		helpers.assert_eq(Collisions.format(report(1)),
			"Hotstring collisions: 1 overridden, 1 masked; 'ta' w wins over l (order); 'zz' m masks 'z' h (mask).")
		helpers.assert_eq(Collisions.format(report(4)),
			"Hotstring collisions: 4 overridden, 1 masked; 'ta' w wins over l (order); 'tb' w wins over l (order); "
				.. "'tc' w wins over l (order); +2 more.")
		helpers.assert_eq(Collisions.format(report(1), 1),
			"Hotstring collisions: 1 overridden, 1 masked; 'ta' w wins over l (order); +1 more.")
		helpers.assert_nil(Collisions.format({ overrides = {}, masks = {} }))
		helpers.assert_nil((Collisions.report({ record() })))
	end)

	helpers.it("adapts only usable public mappings", function()
		local records = Collisions.records_from_mappings({
			{ trigger = "", replacement = "x" }, { trigger = 1, replacement = "x" },
			{ trigger = "a", replacement = 1 }, { trigger = "a", replacement = "x", is_private = true },
			{ trigger = "a", replacement = "x", priority = "3", personal_source = {} },
			{ trigger = "b", replacement = "y", auto_expand = true },
		})
		helpers.assert_eq(#records, 2)
		helpers.assert_eq(records[1].priority, 3)
		helpers.assert_eq(records[1].personal, true)
		helpers.assert_eq(records[1].label, "")
		helpers.assert_eq(records[1].auto, false)
		helpers.assert_eq(records[1].order, 5)
		helpers.assert_eq(records[2].priority, 0)
		helpers.assert_eq(records[2].personal, false)
		helpers.assert_eq(records[2].auto, true)
		helpers.assert_eq(records[2].exact, false)
	end)
end)

local function chars(text) return Cascade.codepoints(text) end

local function resolve(first, steps, fields)
	local seen = {}
	local spec = { buffer = chars("x é ab"), max_arrows = 5, first = first,
		pick = function(vcps, vtimes, terminator, stable)
			seen[#seen + 1] = { text = table.concat(vcps), times = vtimes, terminator = terminator, stable = stable }
			return steps[#seen]
		end }
	for key, value in pairs(fields or {}) do spec[key] = value end
	return Cascade.resolve(spec), seen
end

local function step(key, erase, text, fields)
	local out = { key = key, backspace_count = erase, replacement = text, trigger_length = erase }
	for name, value in pairs(fields or {}) do out[name] = value end
	return out
end

helpers.describe("shared.cascade: one net edit for a chain", function()
	helpers.it("splits text into whole characters, a truncated one included", function()
		helpers.assert_eq(table.concat(chars("aé€𝄞"), "|"), "a|é|€|𝄞")
		helpers.assert_eq(table.concat(chars("\128a"), "|"), "\128|a")
		helpers.assert_eq(table.concat(chars("a\226\130"), "|"), "a|\226\130")
		helpers.assert_eq(#chars(""), 0)
	end)

	helpers.it("answers nil when the first step has no successor", function()
		helpers.assert_nil((resolve(step("a", 2, "cd"), {})))
	end)

	helpers.it("folds a chain into one edit of the untouched text", function()
		local net, seen = resolve(step("a", 2, "cdé"), { step("b", 2, "Z") })
		helpers.assert_eq(seen[1].text, "x é cdé")
		helpers.assert_eq(seen[1].stable, 4)
		helpers.assert_eq(net.stable, 4)
		helpers.assert_eq(net.backspace_count, 2)
		helpers.assert_eq(net.replacement, "cZ")
		helpers.assert_eq(net.steps, 2)
		helpers.assert_nil(net.terminator)
	end)

	helpers.it("shrinks the untouched prefix when a later step erases into it", function()
		local net = resolve(step("a", 2, "c"), { step("b", 3, "Q") })
		helpers.assert_eq(net.stable, 2)
		helpers.assert_eq(net.backspace_count, 4)
		helpers.assert_eq(net.replacement, "Q")
		net = resolve(step("a", 2, "c"), { step("b", 99, "Q") })
		helpers.assert_eq(net.stable, 0)
		helpers.assert_eq(net.replacement, "Q")
	end)

	helpers.it("carries the end character through and leaves it out of the text", function()
		local net, seen = resolve(step("a", 2, "cd", { terminator = " " }), { step("b", 3, "Z") })
		helpers.assert_eq(seen[1].text, "x é cd ")
		helpers.assert_eq(seen[1].terminator, " ")
		helpers.assert_eq(net.replacement, "Z")
		helpers.assert_eq(net.terminator, " ")
	end)

end)

helpers.describe("shared.cascade: times and where a chain stops", function()
	helpers.it("stamps what it produced and keeps the typed times", function()
		local _, seen = resolve(step("a", 2, "c"), {}, { times = { 1, 2, 3, 4, 5, 6 }, stamp = "now" })
		helpers.assert_eq(seen[1].times[4], 4)
		helpers.assert_eq(seen[1].times[5], "now")
		helpers.assert_eq(#seen[1].times, 5)
		_, seen = resolve(step("a", 2, "c"), {})
		helpers.assert_eq(seen[1].times[4], false)
		helpers.assert_eq(seen[1].times[5], false)
	end)

	helpers.it("stops at a repeated spec, a refusing gate, a final link and the arrow bound", function()
		local net = resolve(step("a", 1, "c"), { step("b", 1, "d"), step("a", 1, "e") })
		helpers.assert_eq(net.replacement, "d")
		helpers.assert_eq(net.steps, 2)
		helpers.assert_nil((resolve(step("a", 1, "c"), { step("b", 1, "d", { admit = function() return 1 end }) })))
		net = resolve(step("a", 1, "c"), { step("b", 1, "d", { admit = function() return true end,
			final_result = true }), step("c", 1, "e") })
		helpers.assert_eq(net.steps, 2)
		helpers.assert_eq(net.final_result, true)
		local final, seen = resolve(step("a", 1, "c", { final_result = true }), { step("b", 1, "d") })
		helpers.assert_nil(final)
		helpers.assert_eq(#seen, 0)
		net = resolve(step("a", 1, "c"), { step("b", 1, "d"), step("c", 1, "e"), step("d", 1, "f") },
			{ max_arrows = 3 })
		helpers.assert_eq(net.steps, 3)
		helpers.assert_eq(net.replacement, "e")
		helpers.assert_true(not net.final_result)
	end)
end)

helpers.describe("shared.sentence_language: where the words typed release an entry", function()
	local function releases(before, conflicts) return Sentence.releases(before, conflicts or { "en" }) end

	helpers.it("needs two different words, or one right before the trigger", function()
		helpers.assert_eq(releases("dans une "), true)
		helpers.assert_eq(releases("le "), true)
		helpers.assert_eq(releases("dans Vegas "), false)
		helpers.assert_eq(releases("dans dans Vegas "), false)
		helpers.assert_eq(releases("dans Vegas une "), true)
		helpers.assert_eq(releases(""), false)
	end)

	helpers.it("lets a word of the entry's language rule the others out", function()
		helpers.assert_eq(releases("dans une with "), false)
		helpers.assert_eq(releases("with dans une "), false)
		-- « on » is in both, so it says nothing.
		helpers.assert_eq(releases("dans une on "), true)
	end)

	helpers.it("ignores a word in capitals and reads a new sentence alone", function()
		helpers.assert_eq(releases("DANS UNE "), false)
		helpers.assert_eq(releases("Dans Une "), true)
		for _, mark in ipairs({ ".", "!", "?", "…", ":", ";", "(", ")", "«", "»", "“", "”", "\"", "\n", "\r", "\t" }) do
			helpers.assert_eq(releases("dans une " .. mark .. " "), false, "after " .. mark)
			helpers.assert_eq(releases(mark .. " dans une "), true, "behind " .. mark)
		end
		helpers.assert_eq(releases("dans une, "), true)
	end)

	helpers.it("reads accented words and keeps signs out of them", function()
		helpers.assert_eq(releases("très déjà "), true)
		helpers.assert_eq(releases("dans×une "), true)
		helpers.assert_eq(releases("dans÷une "), true)
		helpers.assert_eq(releases("dans€une "), true)
		-- The letters the trigger ends are not a word yet.
		helpers.assert_eq(releases("dans"), false)
	end)

	helpers.it("reads the last words only, and never the cut start of a long text", function()
		helpers.assert_eq(releases("dans une " .. string.rep("zz ", 12)), true)
		helpers.assert_eq(releases("dans une " .. string.rep("zz ", 13)), false)
		-- Past 400 bytes the text is cut: the word there may lack its start.
		helpers.assert_eq(releases(" dans" .. string.rep(",", 395)), true)
		helpers.assert_eq(releases(" dans" .. string.rep(",", 396)), false)
		helpers.assert_eq(releases("dans " .. string.rep(" ", 396) .. "une "), true)
	end)
end)
