--- tools/build/gen-process-prediction-corpus.lua

--- ==============================================================================
--- MODULE: process_prediction Cross-Driver Golden Generator
--- DESCRIPTION:
--- Generates the cross-driver golden corpus for the LLM semantic-diff parser
--- (process_prediction) by running the SHARED Lua implementation
--- (common/ai/engine/api/parser_core.lua) — the canonical source after the parser lift — as
--- the oracle over a curated set of input vectors. The emitted corpus
--- (the AI package's process_prediction_vectors.json, which `npm run gen` mounts
--- into the shared corpus folder) is consumed by both
--- the macOS Lua suite and the AHK suite, which assert their parser produces the
--- same PHYSICAL output (deletes / to_type / nw / has_corrections / disable_bold)
--- for each vector. The `chunks` field is tooltip-display-only and is computed
--- differently per driver, so it is deliberately NOT part of the parity contract.
---
--- USAGE:
---     lua tools/build/gen-process-prediction-corpus.lua
--- ==============================================================================

--- Repo root, derived from THIS script's own path.
---
--- Both paths below used to be absolute — "D:/Documents/GitHub/ergopti/…", one
--- maintainer's checkout. The generator therefore could not run on any other
--- machine or in CI: it would either fail to require the shared parser or, worse,
--- write its corpus to a directory that does not exist. The root is reached from
--- the script's folder, so a relative invocation works from any directory too.
--- @return string Repo root, relative when the script path is, no trailing slash.
local function repo_root()
	local src = debug.getinfo(1, "S").source
	if src:sub(1, 1) == "@" then src = src:sub(2) end
	src = src:gsub("\\", "/")
	-- src is <root>/tools/build/gen-process-prediction-corpus.lua, or the bare
	-- file name when it is run from its own folder
	local folder = src:match("^(.*)/[^/]*$") or "."
	return folder .. "/../.."
end

local ROOT = repo_root()

-- Resolve the repo's common so the shared modules resolve regardless of cwd.
local SHARED_LUA = ROOT .. "/apps/ergoptia/src/common"
package.path = SHARED_LUA .. "/?.lua;" .. SHARED_LUA .. "/?/init.lua;" .. package.path

local parser = require("ai.engine.api.parser_core")

local E_ACUTE = string.char(0xC3, 0xA9)
local HAN = string.char(0xE6, 0xBC, 0xA2)
local NO_BREAK_SPACE = string.char(0xC2, 0xA0)
local NARROW_NO_BREAK_SPACE = string.char(0xE2, 0x80, 0xAF)
local UTF8_WINDOW_AFTER = "aa" .. E_ACUTE .. "a/aa" .. HAN:rep(8) .. "aaa"
local UTF8_WINDOW_TAIL = HAN .. UTF8_WINDOW_AFTER
local UTF8_WINDOW_CORRECTED = "d" .. UTF8_WINDOW_AFTER

-- Longer than one text the parser compares (parser_limits.json), as a context of
-- several thousand characters is; the accents make a cut fall inside a letter.
local LONG_CONTEXT = ("été après été, il pleut. "):rep(200)
local MEDIUM_CONTEXT = ("été après été, il pleut. "):rep(140)

-- The curated input vectors. Each exercises a distinct path of the algorithm.
-- full_text is the whole buffer; tail_text is its trailing slice; block is the
-- raw model output. min/max are the word limits the caller resolves.
local VECTORS = {
	{
		id = "unicode_distinct_word_overlap",
		description = "An accented prefix fragment is not an overlapping whole word.",
		full_text = "hello café", tail_text = "hello café",
		block = "TAIL_CORRECTED: hello café\nNEXT_WORDS: caféine tomorrow", min_words = 1, max_words = 0,
	},
	{
		id = "unicode_complete_word_overlap",
		description = "A complete repeated non-ASCII word is counted and removed consistently.",
		full_text = "hello é", tail_text = "hello é",
		block = "TAIL_CORRECTED: hello é\nNEXT_WORDS: é tomorrow", min_words = 1, max_words = 0,
	},
	{
		id = "unicode_repeated_word_other_case",
		description = "A repeated word is removed when only the case of an accented letter differs.",
		full_text = "une École", tail_text = "une École",
		block = "TAIL_CORRECTED: une École\nNEXT_WORDS: école maternelle", min_words = 1, max_words = 0,
	},
	{
		id = "unicode_raw_repeated_word_other_case",
		description = "A raw answer repeating the typed word in another case adds only the new words.",
		full_text = "une École", tail_text = "une École",
		block = "école maternelle", min_words = 1, max_words = 0,
	},
	{
		id = "unicode_raw_nonapostrophe_join",
		description = "A closing double quotation mark does not suppress a word separator.",
		full_text = "hello”", tail_text = "hello”",
		block = "then left", min_words = 1, max_words = 0,
	},
	{
		id = "unicode_advanced_nonapostrophe_join",
		description = "A nonapostrophe UTF-8 suffix requires the normal next-word separator.",
		full_text = "hello”", tail_text = "hello”",
		block = "TAIL_CORRECTED: hello”\nNEXT_WORDS: then left", min_words = 1, max_words = 0,
	},
	{
		id = "unicode_raw_em_dash_prefix",
		description = "A leading em dash is not a bullet or ellipsis byte prefix.",
		full_text = "hello", tail_text = "hello",
		block = "— completion", min_words = 1, max_words = 0,
	},
	{
		id = "unicode_advanced_currency_prefix",
		description = "A leading euro sign survives complete-character padding removal.",
		full_text = "hello", tail_text = "hello",
		block = "TAIL_CORRECTED: hello\nNEXT_WORDS: € completion", min_words = 1, max_words = 0,
	},
	{
		id = "unicode_raw_ligature_suffix",
		description = "The final byte of a ligature is not an ellipsis to strip.",
		full_text = "hello", tail_text = "hello",
		block = "completion æ", min_words = 1, max_words = 0,
	},
	{
		id = "unicode_advanced_ligature_suffix",
		description = "Advanced output preserves a final ligature as valid UTF-8.",
		full_text = "hello", tail_text = "hello",
		block = "TAIL_CORRECTED: hello\nNEXT_WORDS: completion æ", min_words = 1, max_words = 0,
	},
	{
		id = "basic_completion_no_tags",
		description = "Plain completion with no TAIL_CORRECTED/NEXT_WORDS tags.",
		full_text = "je suis ", tail_text = "je suis ",
		block = "content de vous voir", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_full_tail_correction",
		description = "Advanced format, whole tail word corrected, then new words.",
		full_text = "je envoit", tail_text = "je envoit",
		block = "TAIL_CORRECTED: je envoie\nNEXT_WORDS: ce mail", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_tail_unchanged_only_new",
		description = "Advanced format, tail matches exactly, only new words follow.",
		full_text = "bonjour comment", tail_text = "bonjour comment",
		block = "TAIL_CORRECTED: bonjour comment\nNEXT_WORDS: allez vous", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_partial_intra_word",
		description = "Advanced format, intra-word correction (messieu -> messieurs).",
		full_text = "bonjour messieu", tail_text = "bonjour messieu",
		block = "TAIL_CORRECTED: bonjour messieurs\nNEXT_WORDS: ravi", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_word_cap_two",
		description = "max_words=2 truncates the NEXT_WORDS continuation.",
		full_text = "je ", tail_text = "je ",
		block = "TAIL_CORRECTED: je\nNEXT_WORDS: suis tres content de vous", min_words = 1, max_words = 2,
	},
	{
		id = "advanced_empty_next_words",
		description = "Advanced format with empty NEXT_WORDS — only the correction.",
		full_text = "je envoit", tail_text = "je envoit",
		block = "TAIL_CORRECTED: je envoie\nNEXT_WORDS: ", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_only_narrow_no_break_space",
		description = "A correction that adds only a narrow no-break space offers nothing to type.",
		full_text = "il est", tail_text = "il est",
		block = "TAIL_CORRECTED: il est" .. NARROW_NO_BREAK_SPACE .. "\nNEXT_WORDS:est", min_words = 1, max_words = 0,
	},
	{
		id = "advanced_only_no_break_space_after_blank",
		description = "Nor does one that would erase the typed space to put a no-break space there.",
		full_text = "il est ", tail_text = "il est ",
		block = "TAIL_CORRECTED: il est" .. NO_BREAK_SPACE .. "\nNEXT_WORDS:est", min_words = 1, max_words = 0,
	},
	{
		id = "raw_only_narrow_no_break_space",
		description = "A raw answer left with only a no-break space once the typed word is removed offers nothing.",
		full_text = "il est", tail_text = "il est",
		block = "est" .. NARROW_NO_BREAK_SPACE .. "]", min_words = 1, max_words = 0,
	},
	{
		id = "empty_block_discarded",
		description = "Empty model output is discarded (nil).",
		full_text = "hello", tail_text = "hello",
		block = "", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_suffix_append",
		description = "Tail correction appends a suffix to the last word (cat -> cats).",
		full_text = "the cat", tail_text = "the cat",
		block = "TAIL_CORRECTED: the cats\nNEXT_WORDS: are here", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_accented_intra_word",
		description = "Accented intra-word correction (prefere -> préfère).",
		full_text = "je prefere", tail_text = "je prefere",
		block = "TAIL_CORRECTED: je préfère\nNEXT_WORDS: ce choix", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_apostrophe_insert",
		description = "Correction inserts a typographic apostrophe (l envoie -> l'envoie).",
		full_text = "je l envoie", tail_text = "je l envoie",
		block = "TAIL_CORRECTED: je l'envoie\nNEXT_WORDS: demain", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_typed_apostrophe_kept",
		description = "A typed straight apostrophe is the same word as the typographic one of the answer: nothing is erased.",
		full_text = "c'est bien", tail_text = "c'est bien",
		block = "TAIL_CORRECTED: c'est bien\nNEXT_WORDS: d'accord", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_typed_apostrophe_correction",
		description = "A correction after a typed straight apostrophe erases the wrong word only.",
		full_text = "j'ai vu l'eua", tail_text = "j'ai vu l'eua",
		block = "TAIL_CORRECTED: j'ai vu l'eau\nNEXT_WORDS: couler", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_word_limit_spares_typed_words",
		description = "The word limit cuts the added words, never the typed words the answer repeats.",
		full_text = "je vois le chat noir", tail_text = "je vois le chat noir",
		block = "TAIL_CORRECTED: je vois le chat noir\nNEXT_WORDS: qui dort ici", min_words = 1, max_words = 2,
	},
	{
		id = "advanced_guillemets_spacing",
		description = "The spaces inside French quotation marks are no-break ones.",
		full_text = "il dit", tail_text = "il dit",
		block = "TAIL_CORRECTED: il dit\nNEXT_WORDS: « oui » demain", min_words = 1, max_words = 15,
	},
	{
		id = "raw_trailing_no_break_space",
		description = "An untagged answer does not type the no-break space it ends with.",
		full_text = "la", tail_text = "la",
		block = "la chat\194\160", min_words = 1, max_words = 15,
	},
	{
		id = "raw_leading_no_break_space",
		description = "An untagged answer brings one space before its first word, whatever blank it starts with.",
		full_text = "je vois", tail_text = "je vois",
		block = "\194\160le chat", min_words = 1, max_words = 15,
	},
	{
		id = "raw_repeated_word_after_guillemet",
		description = "A typed word stuck to a guillemet by a no-break space is recognized when the answer repeats it.",
		full_text = "il dit «\194\160bon", tail_text = "il dit «\194\160bon",
		block = "bon courage", min_words = 1, max_words = 15,
	},
	{
		id = "rewrite_no_break_edges",
		description = "A rewrite starts and ends on its own words, not on the no-break spaces around the answer.",
		full_text = "Bonjour. Je vais la", tail_text = "Je vais la",
		block = "REWRITE: \194\160Je vais là\194\160", min_words = 1, max_words = 15,
	},
	{
		id = "rewrite_blank_kept_first",
		description = "A rewrite that keeps the last words only does not start with the blank before them.",
		full_text = "le chta noir", tail_text = "le chta noir",
		block = "REWRITE: \194\160noir", min_words = 1, max_words = 15,
	},
	{
		id = "raw_guillemets_typed_with_plain_spaces",
		description = "A quotation typed with plain spaces is recognized in a reply whose spaces do not break.",
		full_text = "Il a dit « Bonjour »", tail_text = "Il a dit « Bonjour »",
		block = "« Bonjour » et il part", min_words = 1, max_words = 15,
	},
	{
		id = "raw_guillemets_typed_with_narrow_spaces",
		description = "A quotation typed with narrow no-break spaces is recognized too.",
		full_text = "Il a dit «\226\128\175Bonjour\226\128\175»", tail_text = "Il a dit «\226\128\175Bonjour\226\128\175»",
		block = "« Bonjour » et il part", min_words = 1, max_words = 15,
	},
	{
		id = "raw_guillemets_typed_without_spaces",
		description = "A quotation typed without spaces is recognized, its closing guillemet included.",
		full_text = "Il a dit «Bonjour»", tail_text = "Il a dit «Bonjour»",
		block = "« Bonjour » et il part", min_words = 1, max_words = 15,
	},
	{
		id = "raw_opening_guillemet_typed",
		description = "A guillemet just typed is not opened a second time.",
		full_text = "Il a dit «", tail_text = "Il a dit «",
		block = "« Bonjour » et il part", min_words = 1, max_words = 15,
	},
	{
		id = "raw_guillemets_around_an_apostrophe",
		description = "A quoted word with a typed straight apostrophe is recognized.",
		full_text = "Il boit « l'eau »", tail_text = "Il boit « l'eau »",
		block = "« l'eau » du puits", min_words = 1, max_words = 15,
	},
	{
		id = "raw_question_mark_typed_with_a_plain_space",
		description = "A question typed with a plain space before its mark is recognized.",
		full_text = "Tu viens ?", tail_text = "Tu viens ?",
		block = "Tu viens ? Oui", min_words = 1, max_words = 15,
	},
	{
		id = "raw_mark_the_text_lacks",
		description = "A mark the typed word lacks is added, with its French space.",
		full_text = "Bonjour", tail_text = "Bonjour",
		block = "Bonjour ! Entre", min_words = 1, max_words = 15,
	},
	{
		id = "raw_word_of_the_next_sentence",
		description = "A word of the last sentence that opens a new one is no repetition.",
		full_text = "Voici le chat !", tail_text = "Voici le chat !",
		block = "Chat noir en vue", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_multi_word_change",
		description = "A whole word is replaced (beau -> froid) then new words.",
		full_text = "il fait beau", tail_text = "il fait beau",
		block = "TAIL_CORRECTED: il fait froid\nNEXT_WORDS: ce matin", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_overlap_dup_word",
		description = "tc tail and nw head share a word — the overlap must be stripped.",
		full_text = "je vais", tail_text = "je vais",
		block = "TAIL_CORRECTED: je vais\nNEXT_WORDS: vais manger", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_punctuation_next",
		description = "NEXT_WORDS begins with punctuation (no space inserted before it).",
		full_text = "bonjour", tail_text = "bonjour",
		block = "TAIL_CORRECTED: bonjour\nNEXT_WORDS: , comment allez", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_long_buffer_window",
		description = "Buffer longer than the 60-char context window; correction near the end.",
		full_text = "this is a fairly long buffer of context exceeding sixty chars here weater",
		tail_text = "here weater",
		block = "TAIL_CORRECTED: here weather\nNEXT_WORDS: today", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_utf8_url_window",
		description = "A byte-long URL with accents and CJK keeps codepoint deletion units.",
		full_text = "https://segment/segment/segment/" .. UTF8_WINDOW_TAIL,
		tail_text = UTF8_WINDOW_TAIL,
		block = "TAIL_CORRECTED: " .. UTF8_WINDOW_CORRECTED .. "\nNEXT_WORDS: next",
		min_words = 1, max_words = 15,
	},
	{
		id = "advanced_append_only_no_change",
		description = "Tail matches exactly across several words; only an append.",
		full_text = "the cat sat", tail_text = "the cat sat",
		block = "TAIL_CORRECTED: the cat sat\nNEXT_WORDS: on the mat", min_words = 1, max_words = 15,
	},
	{
		id = "basic_next_prefix_stripped",
		description = "Basic (no tags): a leading NEXT: label is stripped.",
		full_text = "hello ", tail_text = "hello ",
		block = "NEXT: world how are you", min_words = 1, max_words = 15,
	},
	{
		id = "advanced_word_cap_one",
		description = "max_words=1 keeps a single new word.",
		full_text = "je ", tail_text = "je ",
		block = "TAIL_CORRECTED: je\nNEXT_WORDS: suis tres content", min_words = 1, max_words = 1,
	},
	{
		id = "rewrite_whole_sentence",
		description = "A rewrite replaces its span, from its first word, and appends nothing.",
		full_text = "Bonjour Marc. ok pr jd 14h, jenv le doc av",
		tail_text = "ok pr jd 14h, jenv le doc av",
		block = "REWRITE: Ok pour jeudi 14 h, je t'envoie le document avant.", min_words = 1, max_words = 5,
	},
	{
		id = "rewrite_minimal_suffix",
		description = "A rewrite that keeps the sentence start erases only from its first change.",
		full_text = "je sui la", tail_text = "je sui la",
		block = "REWRITE: je suis là", min_words = 1, max_words = 5,
	},
	{
		id = "rewrite_keeps_trailing_space",
		description = "A rewrite of a finished sentence keeps the typed trailing space.",
		full_text = "Salut. ok pr jd. ", tail_text = "ok pr jd. ",
		block = "REWRITE: Ok pour jeudi.", min_words = 1, max_words = 5,
	},
	{
		id = "rewrite_bracket_tag_lowercase",
		description = "A lower-case or bracketed rewrite tag is normalised; next words are ignored.",
		full_text = "Hi\nthx 4 ur help", tail_text = "thx 4 ur help",
		block = "[rewrite] Thanks for your help!\nNEXT_WORDS: see you", min_words = 1, max_words = 5,
	},
	{
		id = "rewrite_unchanged_is_nil",
		description = "A rewrite identical to its span offers nothing.",
		full_text = "tout va bien", tail_text = "tout va bien",
		block = "REWRITE: tout va bien", min_words = 1, max_words = 5,
	},
	{
		id = "rewrite_span_not_suffix_is_nil",
		description = "A span that is not the end of the context is refused, never guessed.",
		full_text = "ok pr jd 14h", tail_text = "ok pr",
		block = "REWRITE: Ok pour", min_words = 1, max_words = 5,
	},
	{
		id = "empty_tail_label_then_more_lines",
		description = "An empty TAIL_CORRECTED never takes the NEXT_WORDS line as its value.",
		full_text = "il est", tail_text = "il est",
		block = "TAIL_CORRECTED:\nNEXT_WORDS: là\nfoo", min_words = 1, max_words = 0,
	},
	{
		id = "empty_tail_label_then_comment",
		description = "An empty TAIL_CORRECTED never types the comment on the line below.",
		full_text = "il est", tail_text = "il est",
		block = "TAIL_CORRECTED:\nIl est déjà correct.\nNEXT_WORDS: là", min_words = 1, max_words = 0,
	},
	{
		id = "empty_rewrite_label_then_comment",
		description = "An empty REWRITE never replaces the text with the comment below it.",
		full_text = "il est", tail_text = "il est",
		block = "REWRITE:\nRien à changer.\nfin", min_words = 1, max_words = 0,
	},
	{
		id = "long_context_corrected",
		description = "A long context does not keep its last word from being corrected.",
		full_text = LONG_CONTEXT .. "je vai", tail_text = "je vai",
		block = "TAIL_CORRECTED: je vais\nNEXT_WORDS: au marché", min_words = 1, max_words = 0,
	},
	{
		id = "long_context_continued",
		description = "A long context is continued by a plain answer, without the word it repeats.",
		full_text = LONG_CONTEXT .. "je vais", tail_text = "je vais",
		block = "vais au marché", min_words = 1, max_words = 0,
	},
	{
		id = "long_context_rewritten",
		description = "The end of a long context is rewritten as the end of a short one.",
		full_text = LONG_CONTEXT .. "je va bien", tail_text = "je va bien",
		block = "REWRITE: je vais bien", min_words = 1, max_words = 0,
	},
	{
		id = "medium_context_long_correction",
		description = "A correction of a whole sentence is compared with the end of the context alone.",
		full_text = MEDIUM_CONTEXT .. "je vais au marché avec Paul et sa soeur demain matin a dix heure",
		tail_text = "a dix heure",
		block = "TAIL_CORRECTED: je vais au marché avec Paul et sa soeur demain matin a dix heures\nNEXT_WORDS: précises",
		min_words = 1, max_words = 0,
	},
}




-- ==================================
-- ==================================
-- ======= 1/ JSON serialisation ====
-- ==================================
-- ==================================

-- Escape a Lua string into a JSON string body (no surrounding quotes).
local function json_escape(s)
	s = s:gsub("\\", "\\\\")
	s = s:gsub('"', '\\"')
	s = s:gsub("\n", "\\n")
	s = s:gsub("\r", "\\r")
	s = s:gsub("\t", "\\t")
	return s
end

local function jstr(s) return '"' .. json_escape(tostring(s)) .. '"' end
local function jbool(b) return b and "true" or "false" end

-- Serialise the PHYSICAL parity fields of a prediction result (or nil) into a
-- JSON object laid out as the formatting gate keeps it, so a run over unchanged
-- inputs leaves the committed corpus as it is. chunks are intentionally excluded
-- (display-only, per-driver).
local function serialize_expected(pred)
	if pred == nil then
		return '{ "is_nil": true }'
	end
	return string.format(
		'{\n\t\t\t\t"is_nil": false,\n\t\t\t\t"deletes": %d,\n\t\t\t\t"to_type": %s,\n\t\t\t\t"nw": %s,\n'
			.. '\t\t\t\t"has_corrections": %s,\n\t\t\t\t"disable_bold": %s\n\t\t\t}',
		tonumber(pred.deletes) or 0,
		jstr(pred.to_type or ""),
		jstr(pred.nw or ""),
		jbool(pred.has_corrections and true or false),
		jbool(pred.disable_bold and true or false))
end




-- ===================================
-- ===================================
-- ======= 2/ Generate + write =======
-- ===================================
-- ===================================

local lines = {}
table.insert(lines, "{")
table.insert(lines, '\t"$schema": "./process_prediction_vectors.schema.json",')
table.insert(lines, '\t"description": "Cross-driver golden corpus for the LLM semantic-diff parser (process_prediction). Generated from the shared Lua oracle by tools/build/gen-process-prediction-corpus.lua. Parity contract = physical fields only (deletes/to_type/nw/has_corrections/disable_bold); chunks are display-only and excluded.",')
table.insert(lines, '\t"version": 1,')
table.insert(lines, '\t"vectors": [')

for idx, v in ipairs(VECTORS) do
	local pred = parser.process_prediction(v.full_text, v.tail_text, v.block,
		{ min_words = v.min_words, max_words = v.max_words })
	local obj = {}
	table.insert(obj, '\t\t{')
	table.insert(obj, '\t\t\t"id": ' .. jstr(v.id) .. ',')
	table.insert(obj, '\t\t\t"description": ' .. jstr(v.description) .. ',')
	table.insert(obj, '\t\t\t"full_text": ' .. jstr(v.full_text) .. ',')
	table.insert(obj, '\t\t\t"tail_text": ' .. jstr(v.tail_text) .. ',')
	table.insert(obj, '\t\t\t"block": ' .. jstr(v.block) .. ',')
	table.insert(obj, '\t\t\t"min_words": ' .. tostring(v.min_words) .. ',') -- config-key-literal-ok: a corpus field name
	table.insert(obj, '\t\t\t"max_words": ' .. tostring(v.max_words) .. ',') -- config-key-literal-ok: a corpus field name
	table.insert(obj, '\t\t\t"expected": ' .. serialize_expected(pred))
	table.insert(obj, '\t\t}' .. (idx < #VECTORS and "," or ""))
	table.insert(lines, table.concat(obj, "\n"))

	-- Human-readable summary to stderr so it never pollutes the JSON file.
	if pred == nil then
		io.stderr:write(string.format("  %-32s -> nil (discarded)\n", v.id))
	else
		io.stderr:write(string.format("  %-32s -> deletes=%d to_type=%q nw=%q\n",
			v.id, tonumber(pred.deletes) or 0, pred.to_type or "", pred.nw or ""))
	end
end

table.insert(lines, "\t]")
table.insert(lines, "}")

-- The package owns the corpus: the copy in the shared corpus folder is a mount
-- that `npm run gen` rewrites from here.
local OUT = ROOT .. "/packages/services/ai/tests/common/unit/process_prediction_vectors.json"
local fh = assert(io.open(OUT, "wb"))
-- A full disk must fail the run, not leave a cut corpus behind a success report.
assert(fh:write(table.concat(lines, "\n") .. "\n"))
assert(fh:close())
io.stderr:write("\nWrote " .. #VECTORS .. " vectors to " .. OUT .. "\n")
io.stderr:write("Run npm run gen to copy it to the drivers.\n")
