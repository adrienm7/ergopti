--- common/dictionary/engine/words/grammar/accented_verbs.lua

--- ==============================================================================
--- MODULE: Words In Context, A Verb Typed Without Its Accent (Shared)
--- DESCRIPTION:
--- « yo esta aquí » is « yo estoy aquí »: the endings read « esta » as
--- « estar » and make it « esto », a word but no form of that verb; with its
--- accent left out, « esta » is « está », whose own line tells the person.
--- Conjugations:judge() calls it (WordEngine's Conjugations.accentedForms()).
---
--- FEATURES & RATIONALE:
--- 1. Only when the endings read the typed word as a verb, no verb's own line
---    holds it, and none holds a form the endings give: « wir ware » stays
---    « waren », that the endings make.
--- 2. Only an accent left out: « ich wüssten » keeps its « ü ».
--- 3. A form that is already the person's is the accent's alone to write:
---    « lui e » is « è », no form to change.
--- ==============================================================================

local U = require("dictionary.engine.words.util")

local M = {}

local function add(state, form)
	if state.has[form] then return end
	state.has[form] = true
	state.list[#state.list + 1] = form
end

--- Whether a verb's own line holds one of these forms.
local function is_listed(language, forms)
	for _, form in ipairs(forms) do
		if language.verbs[form] ~= nil then return true end
	end
	return false
end

--- Puts in place of the forms the endings gave those of the verbs that differ from the typed word by an accent left
--- out, when there are any.
--- @param conjugations table The Conjugations that judge the word.
--- @param asked table What Conjugations:asked_by() answers: its person and mood.
--- @param state table What Conjugations:forms_for() answered for the typed word.
function M.mend(conjugations, language, vocabulary, asked, typed, state)
	if state.agrees or not state.is_held or language.verbs[typed] ~= nil or is_listed(language, state.list) then return end
	local letters = conjugations.letters
	local found = { has = {}, list = {} }
	vocabulary:each_folded(letters:fold(typed), function(place)
		local other = vocabulary:word(place)
		local whole = language.verbs[other]
		if other == typed or whole == nil or not U.keeps_accents(letters, typed, other) then return end
		local own = { has = {}, list = {} }
		for _, line in ipairs(whole) do conjugations:forms_of(line, asked.person, asked.mood, other, "", own) end
		if not own.agrees then
			for _, form in ipairs(own.list) do add(found, form) end
		end
	end, 0)
	if #found.list > 0 then state.list, state.has = found.list, found.has end
end

return M
