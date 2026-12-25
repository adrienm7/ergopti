--- tests/unit/hotstrings/engine/matcher/test_offered_rows.lua

--- ==============================================================================
--- MODULE: What the Preview Bubble Offers (shared)
--- DESCRIPTION:
--- The rows the bubble lists at the caret and the longer hotstrings one key away
--- from taking back a shorter one, read through a predicate that stands for the
--- engine's own.
--- ==============================================================================

local helpers = require("tests.helpers")
local Candidates = require("hotstrings.engine.matcher.candidates")
local AppGate = require("hotstrings.engine.matcher.app_gate")

local function chars(text)
	local out = {}
	for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = char end
	return out
end

local function entry(trigger, fields)
	local mapping = { trigger = trigger, tlen = #chars(trigger), auto_expand = true,
		replacement = "<" .. trigger .. ">" }
	for key, value in pairs(fields or {}) do mapping[key] = value end
	return mapping
end

--- Accepts an entry whose trigger the characters end with; `refused` refuses it,
--- `identity` answers that it only types back its own letters.
local function fires(mapping, cps, count, boundary)
	if mapping.identity then return nil, nil, true end
	if mapping.refused or (mapping.needs_boundary and not boundary) then return nil end
	local tail = table.concat(cps, "", math.max(1, count - mapping.tlen + 1), count)
	if tail:lower() ~= mapping.trigger:lower() then return nil end
	return mapping.typed or mapping.replacement
end

local function listed(rows)
	local out = {}
	for _, row in ipairs(rows) do
		out[#out + 1] = row.trigger .. (row.fires and "*" or "") .. (row.blocked and "!" or "")
			.. (row.by_magic and "★" or "")
	end
	return table.concat(out, " ")
end

helpers.describe("shared.preview_candidates: every hotstring considered at the caret", function()
	local function at(bucket, typed, boundary, limit)
		return Candidates.at(fires, { b = bucket }, chars(typed), boundary, limit)
	end

	helpers.it("shows nothing for an empty text or a letter no trigger ends with", function()
		helpers.assert_eq(#at({ entry("ab") }, "", true), 0)
		helpers.assert_eq(#at({ entry("ab") }, "az", true), 0)
		helpers.assert_eq(listed(at({ entry("ab") }, "aB", true)), "ab*")
	end)

	helpers.it("marks the one that fires and strikes through the refused ones", function()
		local rows = at({ entry("xab", { refused = true }), entry("ab"), entry("b") }, "xab", true)
		helpers.assert_eq(listed(rows), "xab! ab* b")
		helpers.assert_eq(rows[1].replacement, "<xab>")
		helpers.assert_eq(rows[2].blocked, false)
	end)

	helpers.it("never calls an end-character entry the one that fires", function()
		helpers.assert_eq(listed(at({ entry("ab", { auto_expand = false }), entry("b") }, "ab", true)), "ab b*")
	end)

	helpers.it("lets an immediate identity rule hide the winner below it", function()
		helpers.assert_eq(listed(at({ entry("ab", { identity = true }), entry("b") }, "ab", true)), "ab! b")
		local waiting = entry("ab", { identity = true, auto_expand = false })
		helpers.assert_eq(listed(at({ waiting, entry("b") }, "ab", true)), "ab! b*")
	end)

	helpers.it("passes on whether the text starts a word", function()
		local bucket = { entry("ab", { needs_boundary = true }) }
		helpers.assert_eq(listed(at(bucket, "ab", true)), "ab*")
		helpers.assert_eq(listed(at(bucket, "ab", false)), "ab!")
	end)

	helpers.it("stops at the number of rows the bubble has room for", function()
		local bucket = { entry("xab"), entry("ab"), entry("b") }
		helpers.assert_eq(listed(at(bucket, "xab", true, 2)), "xab* ab")
		helpers.assert_eq(listed(at(bucket, "xab", true, 0)), "")
		helpers.assert_eq(listed(at(bucket, "xab", true)), "xab* ab b")
	end)

	helpers.it("leaves out entirely what the application blocks", function()
		local bucket = { entry("xab", { refused = true }), entry("ab"),
			entry("b", { refused = true, is_private = true }) }
		AppGate.set_personal_only(true)
		local rows = at(bucket, "xab", true)
		AppGate.set_personal_only(false)
		-- The predicate accepts « ab » here; the refused shipped one is dropped.
		helpers.assert_eq(listed(rows), "ab* b!")
	end)

	helpers.it("carries what a display needs to know about each entry", function()
		local mapping = entry("ab", { typed = "Typed", has_key_tokens = true, group = "g", section = "s",
			personal_source = { id = "file-7" }, is_private = true, field = "iban" })
		local row = at({ mapping }, "ab", true)[1]
		helpers.assert_eq(row.replacement, "Typed")
		helpers.assert_eq(row.has_key_tokens, true)
		helpers.assert_eq(row.group, "g")
		helpers.assert_eq(row.section, "s")
		helpers.assert_eq(row.personal_source_id, "file-7")
		helpers.assert_eq(row.is_private, true)
		helpers.assert_eq(row.field, "iban")
		helpers.assert_nil(at({ entry("ab") }, "ab", true)[1].personal_source_id)
	end)
end)

helpers.describe("shared.preview_candidates: what a longer hotstring can still take back", function()
	local MAGIC = "★"

	local function over(buckets, typed, covered, magic, limit)
		return Candidates.over(fires, buckets, { cps = chars(typed), covered = covered, boundary = true }, magic, limit)
	end

	helpers.it("offers the one the magic key completes, then the one an end character does", function()
		local buckets = {
			["★"] = { entry("cab★") },
			b = { entry("cab", { auto_expand = false }) },
		}
		local raw = { cps = chars("cab"), covered = 2, boundary = true }
		local rows = Candidates.over(fires, buckets, raw, MAGIC)
		helpers.assert_eq(listed(rows), "cab★*★ cab*")
		helpers.assert_eq(rows[1].by_magic, true)
		helpers.assert_eq(rows[2].by_magic, false)
		helpers.assert_eq(#raw.cps, 3)
		helpers.assert_eq(listed(Candidates.over(fires, buckets, raw, nil)), "cab*")
		-- An end-character entry is not the magic key's to complete.
		buckets["★"] = { entry("cab★", { auto_expand = false }) }
		helpers.assert_eq(listed(Candidates.over(fires, buckets, raw, MAGIC)), "cab*")
	end)

	helpers.it("offers an end-character entry typed whole", function()
		local buckets = { b = { entry("cab", { auto_expand = false }) } }
		helpers.assert_eq(listed(over(buckets, "cab", 2)), "cab*")
		helpers.assert_eq(listed(over({ b = { entry("cab") } }, "cab", 2)), "")
	end)

	helpers.it("never offers an entry shorter than what the shorter one covers", function()
		local buckets = { b = { entry("ab", { auto_expand = false }) } }
		helpers.assert_eq(listed(over(buckets, "cab", 3)), "")
		helpers.assert_eq(listed(over(buckets, "cab", 2)), "ab*")
	end)

	helpers.it("offers only the first that the engine accepts", function()
		local buckets = { b = { entry("xcab", { auto_expand = false }), entry("cab", { auto_expand = false }),
			entry("ab", { auto_expand = false }) } }
		helpers.assert_eq(listed(over(buckets, "cab", 2)), "cab*")
	end)

	helpers.it("offers nothing past a word to protect or the room of the bubble", function()
		local buckets = { b = { entry("cab", { auto_expand = false, identity = true }),
			entry("ab", { auto_expand = false }) } }
		helpers.assert_eq(listed(over(buckets, "cab", 2)), "")
		local plain = { b = { entry("cab", { auto_expand = false }) } }
		helpers.assert_eq(listed(over(plain, "cab", 2, nil, 0)), "")
		helpers.assert_eq(listed(over(plain, "cab", 2, nil, 1)), "cab*")
		helpers.assert_eq(listed(over({}, "cab", 2, MAGIC)), "")
	end)
end)
