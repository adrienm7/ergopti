--- tests/meta/corpus/test_corpus_dynamic_hotstrings_prefix.lua

--- ==============================================================================
--- MODULE: Dynamic Hotstrings Prefix Corpus Consumer (Hammerspoon)
--- DESCRIPTION:
--- Loads the shared cross-driver corpus from
--- _shared/tests/corpus/dynamic_hotstrings/prefix_vectors.json and validates
--- it against the shared reference implementation itself
--- (_shared/hotstrings/engine/dynamic/core.lua) — the same module macOS's
--- rules_engine.lua delegates to at runtime. Pinning the corpus against the
--- reference (rather than a driver-local reimplementation) proves the corpus
--- itself is correct; the AHK half in
--- windows/tests/meta/test_corpus_dynamic_hotstrings_prefix.ahk pins its own
--- reimplementation (CountDynamicSection) against the same corpus.
--- ==============================================================================

local helpers = require("tests.helpers")
local DynamicHotstrings = require("hotstrings.engine.dynamic.core")




-- ========================================
-- ========================================
-- ======= 1/ Corpus file loading =========
-- ========================================
-- ========================================

local corpus_path = helpers.shared("tests/corpus/dynamic_hotstrings/prefix_vectors.json")

local function read_corpus()
	local fh = io.open(corpus_path, "r")
	if not fh then
		return nil, "cannot open corpus at " .. corpus_path
	end
	local raw = fh:read("*a")
	fh:close()
	local ok, corpus = pcall(hs.json.decode, raw)
	if not ok then return nil, "JSON parse error: " .. tostring(corpus) end
	return corpus, nil
end

local corpus, corpus_err = read_corpus()




-- ============================================
-- ============================================
-- ======= 2/ Corpus integrity ================
-- ============================================
-- ============================================

helpers.describe("dynamic hotstrings prefix corpus (macOS): shared reference matches every vector", function()
	helpers.it("corpus file is readable and parseable", function()
		helpers.assert_true(corpus ~= nil, corpus_err or "corpus must parse")
		helpers.assert_true(type(corpus.prefix_count_vectors) == "table" and #corpus.prefix_count_vectors > 0,
			"corpus must contain at least one prefix_count_vector")
		helpers.assert_true(type(corpus.spaced_prefix_vectors) == "table" and #corpus.spaced_prefix_vectors > 0,
			"corpus must contain at least one spaced_prefix_vector")
	end)




	-- ============================================
	-- ======= 3/ compute_prefix_counts parity =====
	-- ============================================

	helpers.it("compute_prefix_counts matches every prefix_count_vector", function()
		if not corpus then return end
		for _, v in ipairs(corpus.prefix_count_vectors) do
			local result = DynamicHotstrings.compute_prefix_counts(v.phone, v.fphone, v.ssn, v.iban)
			helpers.assert_eq(result.phoneprefixes, v.expected.phoneprefixes,
				"[" .. v.id .. "] phoneprefixes")
			helpers.assert_eq(result.ssnprefixes, v.expected.ssnprefixes,
				"[" .. v.id .. "] ssnprefixes")
			helpers.assert_eq(result.ibanprefixes, v.expected.ibanprefixes,
				"[" .. v.id .. "] ibanprefixes")
		end
	end)




	-- ============================================
	-- ======= 4/ spaced_prefix parity =============
	-- ============================================

	helpers.it("spaced_prefix matches every spaced_prefix_vector", function()
		if not corpus then return end
		for _, v in ipairs(corpus.spaced_prefix_vectors) do
			local result = DynamicHotstrings.spaced_prefix(v.spaced, v.raw_count)
			helpers.assert_eq(result, v.expected, "[" .. v.id .. "] spaced_prefix")
		end
	end)




	-- ==================================================
	-- ======= 5/ international_prefix parity ===========
	-- ==================================================

	helpers.it("international_prefix matches every international_prefix_vector", function()
		helpers.assert_true(type(corpus) == "table" and type(corpus.international_prefix_vectors) == "table"
			and #corpus.international_prefix_vectors > 0, "corpus must contain international_prefix_vectors")
		for _, v in ipairs(corpus.international_prefix_vectors) do
			helpers.assert_eq(DynamicHotstrings.international_prefix(v.phone, v.plain_count), v.expected,
				"[" .. v.id .. "] international_prefix")
		end
	end)




	-- ==================================================
	-- ======= 6/ completes_phone parity ================
	-- ==================================================

	-- The first-boot example number registers no typing completion: « 6000 »
	-- became « 0600000000 » (maintainer report of 2026-12-06).
	helpers.it("completes_phone matches every placeholder_phone_vector", function()
		helpers.assert_true(type(corpus) == "table" and type(corpus.placeholder_phone_vectors) == "table"
			and #corpus.placeholder_phone_vectors > 0, "corpus must contain placeholder_phone_vectors")
		for _, v in ipairs(corpus.placeholder_phone_vectors) do
			helpers.assert_eq(DynamicHotstrings.completes_phone(v.value, v.field), v.completes,
				"[" .. v.id .. "] completes_phone")
		end
	end)
end)
