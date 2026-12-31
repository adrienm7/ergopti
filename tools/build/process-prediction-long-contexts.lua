--- tools/build/process-prediction-long-contexts.lua

--- ==============================================================================
--- MODULE: Long Contexts Of The process_prediction Corpus
--- DESCRIPTION:
--- The input vectors whose context is longer than one text the parser compares
--- (parser_limits.json), as a context of several thousand characters is. The
--- accents make a cut fall inside a letter. gen-process-prediction-corpus.lua
--- adds them to its own.
--- ==============================================================================

local LONG_CONTEXT = ("été après été, il pleut. "):rep(200)
local MEDIUM_CONTEXT = ("été après été, il pleut. "):rep(140)

return {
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
