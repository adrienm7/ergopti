; ai/engine/api/parser.ahk

; ==============================================================================
; MODULE: LLM Output Parser (AHK)
; DESCRIPTION:
; Mirrors macos/ai/engine/api/parser.lua — turns raw model text into insertable
; predictions (to_type / nw / chunks). Without this layer, /api/chat responses
; that carry TAIL_CORRECTED / NEXT_WORDS tags never become tooltip slots.
; ==============================================================================

#Requires AutoHotkey v2.0






; =======================================
; =======================================
; ======= 1/ Cleanup & Extraction =======
; =======================================
; =======================================

/**
 * Removes XML-style thinking segments from model output.
 * Handles both <think>…</think> (DeepSeek / Qwen3) and <thinking>…</thinking>
 * (Claude extended-thinking / some Ollama bridges). Uses non-greedy .*? so that
 * when multiple blocks appear only the content between matching tags is stripped,
 * not everything from the first opening tag to the last closing tag.
 * @param {string} text
 * @returns {string}
 */
LLM_Parser_StripThinking(text, streaming := false) {
	if (Type(text) != "String")
		return ""
	out := text
	; Strip <thinking>…</thinking> first (longer tag — no overlap with <think>).
	; The s) flag makes . match newlines; .*? stops at the FIRST </thinking>.
	out := RegExReplace(out, "si)<thinking>.*?</thinking>\s*", "")
	; Strip any unclosed </thinking> remnant (truncated model output).
	out := RegExReplace(out, "i)</thinking>\s*", "")
	; Strip <think>…</think> (DeepSeek / Qwen3 short tag).
	out := RegExReplace(out, "si)<think>.*?</think>\s*", "")
	; Strip any unclosed </think> remnant.
	out := RegExReplace(out, "i)</think>\s*", "")
	; An unfinished block is private too, including when a response is truncated.
	out := RegExReplace(out, "si)<think(?:ing)?>.*$", "")
	; While streaming, keep a partial opening tag out of the selectable preview.
	if streaming {
		for tag in ["<think>", "<thinking>"] {
			Loop StrLen(tag) - 1 {
				prefix := SubStr(tag, 1, A_Index)
				if (StrLen(out) >= StrLen(prefix) && StrLower(SubStr(out, StrLen(out) - StrLen(prefix) + 1)) == prefix)
					out := SubStr(out, 1, StrLen(out) - StrLen(prefix))
			}
		}
	}
	return out
}

/**
 * Splits batch output on === separators (macOS Parser.split_blocks).
 * @param {string} raw
 * @returns {Array}
 */
; max_count (default 0 = unlimited) caps output to prevent a hallucinating
; model from allocating memory for thousands of === separators before the
; caller's slots.Length guard fires (llm-split-batch-no-cap fix).
LLM_Parser_SplitBlocks(raw, max_count := 0) {
	blocks := []
	work := raw . "==="
	pos := 1
	while RegExMatch(work, "s)(.*?)===", &m, pos) {
		piece := Trim(m[1], " `t`r`n")
		if (piece != "")
			blocks.Push(piece)
		pos := m.Pos + m.Len
		if (max_count > 0 and blocks.Length >= max_count)
			break
	}
	if (blocks.Length == 0 and raw != "")
		blocks.Push(Trim(raw, " `t`r`n"))
	return blocks
}

_LLM_Parser_Trim(s) {
	return Trim(s, " `t`r`n")
}

/** Removes every blank at both ends, no-break ones included. */
_LLM_Parser_TrimSpacing(Text) {
	Blanks := "[\s" . Chr(0x00A0) . Chr(0x202F) . "]+"
	return RegExReplace(Text, "^" . Blanks . "|" . Blanks . "\z", "")
}

/** Removes the blanks, periods and ellipses at both ends of a continuation. */
_LLM_Parser_StripPadding(Text) {
	Padding := "[\s.…" . Chr(0x00A0) . Chr(0x202F) . "]+"
	return RegExReplace(Text, "^" . Padding . "|" . Padding . "\z", "")
}

/**
 * Reduces a word to what tells it from another: no case, no punctuation, and
 * none of the no-break spaces and guillemets French typing sticks to it.
 * @param {String} Word A run without breakable spaces.
 * @returns {String} Empty for punctuation alone.
 */
_LLM_Parser_BareWord(Word) {
	return StrLower(RegExReplace(Word, "[[:punct:][:cntrl:]«»" . Chr(0x00A0) . Chr(0x202F) . "]", ""))
}

_LLM_Parser_CleanModelOutput(text) {
	if (Type(text) != "String")
		return ""
	out := text
	out := RegExReplace(out, "\*\*", "")
	out := RegExReplace(out, Chr(96), "")
	out := RegExReplace(out, '"', "")
	out := RegExReplace(out, "i)</?[a-z][a-z0-9:_-]*(?:\s+[^<>]*?)?\s*/?>", "")
	out := RegExReplace(out, "i)^Voici la suite\s*:?\s*", "")
	out := RegExReplace(out, "i)^Je propose\s*:?\s*", "")
	out := RegExReplace(out, "i)^Suite finale\s*[:.\-]*\s*", "")
	out := RegExReplace(out, "i)</body>\s*</html>", "")
	out := RegExReplace(out, "i)^SUITE\s*:\s*", "")
	out := RegExReplace(out, "i)\[TAIL_CORRECTED\]", "TAIL_CORRECTED:")
	out := RegExReplace(out, "i)\[NEXT_WORDS\]", "NEXT_WORDS:")
	out := RegExReplace(out, "i)TAIL_CORRECTED\s*:", "TAIL_CORRECTED:")
	out := RegExReplace(out, "i)NEXT_WORDS\s*:", "NEXT_WORDS:")
	out := RegExReplace(out, "im)(^|\n)(NEXT)\s*:", "$1NEXT_WORDS:")
	; A rewrite prompt's tag, in whatever case or bracket form the model wrote it
	out := RegExReplace(out, "i)\[REWRITE\]", "REWRITE:")
	out := RegExReplace(out, "i)REWRITE\s*:", "REWRITE:")
	; Strip NUL bytes and other non-printable ASCII control characters (but keep \t, \n, \r)
	out := RegExReplace(out, "[\x00-\x08\x0B\x0C\x0E-\x1F]", "")
	return out
}

_LLM_Parser_EnforceWordLimits(text, max_w) {
	if !(max_w is Number) or max_w <= 0
		return RegExReplace(text, "\s+$", "")
	count := 0
	rebuilt := ""
	pos := 1
	while RegExMatch(text, "\S+\s*", &m, pos) {
		count += 1
		if (count > max_w)
			break
		rebuilt .= m[0]
		pos := m.Pos + m.Len
	}
	return RegExReplace(rebuilt, "\s+$", "")
}

_LLM_Parser_ApplyFrenchTypography(s) {
	s := StrReplace(s, "'", "’")
	s := RegExReplace(s, " ([?!;])", " $1")
	s := RegExReplace(s, " :", " :")
	s := StrReplace(s, "« ", "«" . Chr(0x00A0))
	return StrReplace(s, " »", Chr(0x00A0) . "»")
}

_LLM_Parser_LastWord(s) {
	if RegExMatch(s, "([\w’']+)[\s  ]*$", &m)
		return m[1]
	return ""
}

; The transport/word limits do not bound a single model word or a diff grid.
; Load the canonical resource policy once; malformed shipped policy fails closed.
_LLM_Parser_DiffWithinLimits(Original, Corrected) {
	global _SharedDir
	static Limits := 0
	if !(Limits is Map) {
		Candidate := JsonParse(FSReadStrict(_SharedDir . "\ai\data\parser_limits.json"))
		for Name in ["max_operand_bytes", "max_grid_cells"] {
			if !(Candidate is Map) || !Candidate.Has(Name) || !(Candidate[Name] is Integer) || Candidate[Name] < 1
				throw ValueError("Invalid shared parser limit: " . Name)
		}
		Limits := Candidate
	}
	OriginalBytes := StrPut(Original, "UTF-8") - 1
	CorrectedBytes := StrPut(Corrected, "UTF-8") - 1
	; UTF-8 byte counts upper-bound both AHK code units and Lua character counts.
	return OriginalBytes <= Limits["max_operand_bytes"] && CorrectedBytes <= Limits["max_operand_bytes"]
		&& (OriginalBytes + 1) * (CorrectedBytes + 1) <= Limits["max_grid_cells"]
}

_LLM_Parser_CharLev(a, b) {
	m := StrLen(a)
	n := StrLen(b)
	; AHK arrays are 1-based and reject index 0, so the classic 0..n Levenshtein
	; rows are shifted by +1: array slot k holds the value for DP column k-1.
	; (The previous port used 0-based indices — prev[0]/curr[0] — which threw
	; "Invalid index" on every call where both strings were non-empty, i.e. on
	; every real advanced-format prediction; it also indexed `a` by the inner
	; loop variable instead of the outer one, mismatching the chars being compared.)
	prev := []
	Loop n + 1
		prev.Push(A_Index - 1)          ; prev[k] = k-1  → DP prev[0..n]
	Loop m {
		i := A_Index
		curr := [i]                     ; curr[1] = i  → DP curr[0] (first column)
		Loop n {
			j := A_Index
			cost := (SubStr(a, i, 1) = SubStr(b, j, 1)) ? 0 : 1
			curr.Push(Min(prev[j + 1] + 1, curr[j] + 1, prev[j] + cost))
		}
		prev := curr
	}
	return prev[n + 1]
}






; ===============================================
; ===============================================
; ======= 1.1) Two-tier token diff (port) =======
; ===============================================
; ===============================================
; Faithful AHK port of the shared Lua parser's token-level diff
; (_shared/ai/engine/api/parser_core.lua: get_chars / tokenize / token_sub_cost /
; token_diff_ops). These drive the intra-word physical injection so the AHK
; driver deletes only the changed characters instead of retyping whole words.
; UTF-8 chars are iterated one codepoint at a time (BMP — French accents — only).

; Split a string into an array of characters (one per codepoint).
_LLM_Parser_GetChars(s) {
	chars := []
	Loop Parse, s
		chars.Push(A_LoopField)
	return chars
}

/**
 * Applies the existing tokenizer word convention to one complete character.
 * @param {String} Char Character or empty string.
 * @returns {Boolean} True for nonspacing Unicode, ASCII word, or apostrophe.
 */
_LLM_Parser_IsWordCharacter(Char) {
	if (Char = Chr(0x00A0) or Char = Chr(0x202F))
		return false
	; The typographic apostrophe is one of the characters past ASCII
	return Char ~= "^[\w']$" or Ord(Char) >= 128
}

; Tokenize into semantic elements: words (type 1), whitespace runs (type 2) and
; single punctuation chars (type 3). Typographic apostrophes bind to the word.
_LLM_Parser_Tokenize(s) {
	tokens := []
	current := ""
	current_type := 0
	Loop Parse, s {
		c := A_LoopField
		if (c ~= "\s" or c = Chr(0x00A0) or c = Chr(0x202F))
			tokenType := 2
		else if _LLM_Parser_IsWordCharacter(c)
			tokenType := 1
		else
			tokenType := 3
		if (tokenType = 3) {
			if (current != "")
				tokens.Push(current)
			tokens.Push(c)
			current := ""
			current_type := 0
		} else if (tokenType = current_type) {
			current .= c
		} else {
			if (current != "")
				tokens.Push(current)
			current := c
			current_type := tokenType
		}
	}
	if (current != "")
		tokens.Push(current)
	return tokens
}

; Cost of putting one token in the place of another it does not resemble.
_LLM_Parser_UnrelatedCost() => 1000

; Cost of substituting two tokens: 0 if equal, the unrelated cost across types or beyond a 40%
; edit-distance threshold (so unrelated words are never "corrected" into each
; other), else the raw char-level Levenshtein distance.
_LLM_Parser_TokenSubCost(t1, t2) {
	if (t1 == t2)
		return 0
	type1 := _LLM_Parser_IsSpacingToken(t1) ? 2 : ((t1 ~= "[\w" . Chr(0x2019) . "']") ? 1 : 3)
	type2 := _LLM_Parser_IsSpacingToken(t2) ? 2 : ((t2 ~= "[\w" . Chr(0x2019) . "']") ? 1 : 3)
	if (type1 != type2)
		return _LLM_Parser_UnrelatedCost()
	c1 := _LLM_Parser_GetChars(t1)
	c2 := _LLM_Parser_GetChars(t2)
	n1 := c1.Length
	n2 := c2.Length
	; matrix[i][j] for DP indices 0..n1 x 0..n2, stored 1-based at (i+1, j+1).
	matrix := []
	Loop n1 + 1 {
		row := []
		Loop n2 + 1
			row.Push(0)
		matrix.Push(row)
	}
	Loop n1 + 1
		matrix[A_Index][1] := A_Index - 1
	Loop n2 + 1
		matrix[1][A_Index] := A_Index - 1
	Loop n1 {
		i := A_Index
		Loop n2 {
			j := A_Index
			cost := (c1[i] == c2[j]) ? 0 : 1
			matrix[i + 1][j + 1] := Min(matrix[i][j + 1] + 1, matrix[i + 1][j] + 1, matrix[i][j] + cost)
		}
	}
	dist := matrix[n1 + 1][n2 + 1]
	max_len := Max(n1, n2)
	threshold := Max(1, Floor(max_len * 0.4))
	if (dist > threshold)
		return _LLM_Parser_UnrelatedCost()
	return dist
}

/**
 * Tests whether a token holds spacing only, no-break spaces included.
 * @param {String} Token
 * @returns {Boolean}
 */
_LLM_Parser_IsSpacingToken(Token) {
	return (Token ~= "^[\s" . Chr(0x00A0) . Chr(0x202F) . "]+$") > 0
}

/**
 * Prices the text a correction leaves out before it starts. The model was asked
 * to repeat the tail, so leaving out a part of the tail costs as much as erasing
 * it; the text before the tail is always kept, at no cost.
 * @param {Array} Tokens Tokens of the text.
 * @param {String} Tail End of the text the model was asked to correct; "" for all of it.
 * @returns {Array} Prices, slot k + 1 for k tokens kept before the correction.
 */
_LLM_Parser_KeptTextPrices(Tokens, Tail) {
	TailStart := 0
	if (Tail != "") {
		; Spacing is not compared: the caller rebuilds the tail from its words.
		TailTokens := 0
		for _, Token in _LLM_Parser_Tokenize(Tail)
			TailTokens += _LLM_Parser_IsSpacingToken(Token) ? 0 : 1
		TailStart := Tokens.Length
		while (TailStart > 0 and TailTokens > 0) {
			if !_LLM_Parser_IsSpacingToken(Tokens[TailStart])
				TailTokens -= 1
			TailStart -= 1
		}
		if (TailTokens > 0)
			TailStart := 0
	}
	Prices := [0]
	for Kept, Token in Tokens
		Prices.Push(Prices[Kept] + (Kept > TailStart ? _LLM_Parser_GetChars(Token).Length : 0))
	return Prices
}

/**
 * Lists the places where the correction may start with a token the text does not
 * hold there: not where its first word would stick to a typed word, and not after
 * the last word, where it would repeat that word instead of correcting it.
 * @param {Array} Tokens Tokens of the text.
 * @param {String} FirstCorrected First token of the correction.
 * @returns {Array} Flags, slot k + 1 for k tokens kept before the correction.
 */
_LLM_Parser_InsertionPlaces(Tokens, FirstCorrected) {
	LastText := Tokens.Length
	while (LastText > 0 and _LLM_Parser_IsSpacingToken(Tokens[LastText]))
		LastText -= 1
	StartsWithWord := _LLM_Parser_IsWordCharacter(SubStr(FirstCorrected, 1, 1))
	Places := []
	Loop Tokens.Length + 1 {
		Kept := A_Index - 1
		if (LastText = 0) {
			Places.Push(Kept = Tokens.Length)
			continue
		}
		if (Kept >= LastText) {
			Places.Push(false)
			continue
		}
		AfterWord := Kept > 0 and _LLM_Parser_IsWordCharacter(SubStr(Tokens[Kept], 1, 1))
		Places.Push(!(StartsWithWord and (AfterWord or _LLM_Parser_IsSpacingToken(Tokens[Kept + 1]))))
	}
	return Places
}

/**
 * Prices the replacement of one typed token by one corrected token.
 * @param {Map} Grid See _LLM_Parser_TokenDiffOps.
 * @param {Integer} i Typed token.
 * @param {Integer} j Corrected token.
 * @param {Boolean} StartsHere Receives whether the correction starts on this token.
 * @returns {Integer} Value of the alignment through this pair.
 */
_LLM_Parser_PairValue(Grid, i, j, &StartsHere) {
	Typed := Grid["tokens1"][i]
	Corrected := Grid["tokens2"][j]
	Cost := _LLM_Parser_TokenSubCost(Typed, Corrected)
	Before := Grid["cells"][i][j]
	Start := Grid["starts"][i]
	; Only a shared token, or a word resembling a word, proves where it starts.
	StartsHere := j = 1 and Start <= Before and (Typed == Corrected
		or (Cost < _LLM_Parser_UnrelatedCost()
			and _LLM_Parser_IsWordCharacter(SubStr(Typed, 1, 1))
			and _LLM_Parser_IsWordCharacter(SubStr(Corrected, 1, 1))))
	return (StartsHere ? Start : Before) + Cost * Grid["unit"]
}

/**
 * Fills Grid["cells"], stored 1-based at (i + 1, j + 1). A cell holds
 * cost * unit - kept, where kept counts the tokens left untouched before the
 * correction: at equal cost, the alignment that keeps the most text wins.
 * @param {Map} Grid See _LLM_Parser_TokenDiffOps.
 */
_LLM_Parser_FillAlignment(Grid) {
	; Above any reachable value, and far from the 64-bit limit.
	Unreachable := 1 << 50
	Cells := Grid["cells"]
	Loop Grid["tokens1"].Length + 1 {
		Slot := A_Index
		Start := Grid["places"][Slot] ? Grid["starts"][Slot] : Unreachable
		Erased := Slot > 1 ? Cells[Slot - 1][1] + Grid["lengths1"][Slot - 1] * Grid["unit"] : Unreachable
		Cells.Push([Min(Start, Erased)])
	}
	for j, Length in Grid["lengths2"]
		Cells[1].Push(Cells[1][j] + Length * Grid["unit"])
	for i, Length1 in Grid["lengths1"] {
		for j, Length2 in Grid["lengths2"] {
			Pair := _LLM_Parser_PairValue(Grid, i, j, &StartsHere)
			Cells[i + 1].Push(Min(Cells[i][j + 1] + Length1 * Grid["unit"],
				Cells[i + 1][j] + Length2 * Grid["unit"], Pair))
		}
	}
}

/**
 * Walks the filled alignment back from its end to the start of the correction.
 * @param {Map} Grid See _LLM_Parser_TokenDiffOps.
 * @param {Integer} Kept Receives the tokens left untouched before the correction.
 * @param {Boolean} Anchored Receives whether it starts on a token of the text.
 * @returns {Array} Operations in reading order.
 */
_LLM_Parser_WalkAlignment(Grid, &Kept, &Anchored) {
	Cells := Grid["cells"]
	i := Grid["tokens1"].Length
	j := Grid["tokens2"].Length
	Ops := []
	Anchored := false
	Loop {
		if (j = 0 and Grid["places"][i + 1] and Cells[i + 1][1] = Grid["starts"][i + 1])
			break
		if (j > 0 and i > 0) {
			Typed := Grid["tokens1"][i]
			Corrected := Grid["tokens2"][j]
			if (Cells[i + 1][j + 1] = _LLM_Parser_PairValue(Grid, i, j, &StartsHere)) {
				Ops.InsertAt(1, Map("type", Typed == Corrected ? "equal" : "sub", "t1", Typed, "t2", Corrected))
				i -= 1
				j -= 1
				if StartsHere {
					Anchored := true
					break
				}
				continue
			}
		}
		if (j = 0 or (i > 0
				and Cells[i + 1][j + 1] = Cells[i][j + 1] + Grid["lengths1"][i] * Grid["unit"])) {
			Ops.InsertAt(1, Map("type", "del", "t1", Grid["tokens1"][i]))
			i -= 1
		} else {
			Ops.InsertAt(1, Map("type", "ins", "t2", Grid["tokens2"][j]))
			j -= 1
		}
	}
	Kept := i
	return Ops
}

/**
 * Aligns the end of a text with its correction. The correction may leave out the
 * start of the text, which is then kept. The place where it starts is part of the
 * alignment, so a replaced word is always reported as erased, never mistaken for
 * text the model left out. Mirrors token_diff_ops in the shared Lua parser.
 * @param {String} orig The original text.
 * @param {String} corr The corrected text.
 * @param {String} tail End of the text the model was asked to correct; "" for all of it.
 * @param {Boolean} is_rewrite True when the whole text is replaced: the start is free.
 * @param {Array} KeptTokens Receives the tokens of the kept text.
 * @param {Boolean} Ambiguous Receives true when the correction left out a part of the
 *        tail and starts with a word that tells nowhere where it belongs.
 * @returns {Array} Maps { type: "equal"|"del"|"ins"|"sub", t1?, t2? } after the kept text.
 */
_LLM_Parser_TokenDiffOps(orig, corr, tail, is_rewrite, &KeptTokens, &Ambiguous) {
	tokens1 := _LLM_Parser_Tokenize(orig)
	tokens2 := _LLM_Parser_Tokenize(corr)
	KeptTokens := tokens1
	Ambiguous := false
	if (tokens2.Length = 0)
		return []

	Lengths := [[], []]
	for Side, Tokens in [tokens1, tokens2] {
		for _, Token in Tokens
			Lengths[Side].Push(_LLM_Parser_GetChars(Token).Length)
	}
	Unit := tokens1.Length + 1
	Prices := _LLM_Parser_KeptTextPrices(tokens1, tail)
	Places := _LLM_Parser_InsertionPlaces(tokens1, tokens2[1])
	Starts := []
	for Slot, Price in Prices {
		Starts.Push(is_rewrite ? 0 : Price * Unit - (Slot - 1))
		if is_rewrite
			Places[Slot] := true
	}
	Grid := Map("tokens1", tokens1, "tokens2", tokens2, "lengths1", Lengths[1], "lengths2", Lengths[2],
		"unit", Unit, "starts", Starts, "places", Places, "cells", [])
	_LLM_Parser_FillAlignment(Grid)
	Ops := _LLM_Parser_WalkAlignment(Grid, &Kept, &Anchored)
	KeptTokens := []
	Loop Kept
		KeptTokens.Push(tokens1[A_Index])
	Ambiguous := !is_rewrite and !Anchored and Prices[Kept + 1] > 0
	return Ops
}

; Extract the word tokens (letters / digits / apostrophes) of a string, used to
; detect and strip tc/nw overlap using the same complete tokens as removal.
_LLM_Parser_WordTokens(text) {
	words := []
	for _, Token in _LLM_Parser_Tokenize(text) {
		if _LLM_Parser_IsWordCharacter(SubStr(Token, 1, 1))
			words.Push(Token)
	}
	return words
}

; Character-level prefix/suffix isolation of two words into equal/insert chunks
; (display only — feeds disable_bold). Mirrors the Lua intra_word_diff.
_LLM_Parser_IntraWordDiff(w1, w2) {
	c1 := _LLM_Parser_GetChars(w1)
	c2 := _LLM_Parser_GetChars(w2)
	p_len := 0
	while (p_len < c1.Length and p_len < c2.Length and c1[p_len + 1] == c2[p_len + 1])
		p_len += 1
	s_len := 0
	while (s_len < (c1.Length - p_len) and s_len < (c2.Length - p_len) and c1[c1.Length - s_len] == c2[c2.Length - s_len])
		s_len += 1
	prefix := ""
	mid := ""
	suffix := ""
	Loop c2.Length {
		if (A_Index <= p_len)
			prefix .= c2[A_Index]
		else if (A_Index <= c2.Length - s_len)
			mid .= c2[A_Index]
		else
			suffix .= c2[A_Index]
	}
	chunks := []
	if (prefix != "")
		chunks.Push(Map("type", "equal", "text", prefix))
	if (mid != "")
		chunks.Push(Map("type", "insert", "text", mid))
	if (suffix != "")
		chunks.Push(Map("type", "equal", "text", suffix))
	return chunks
}






; ========================================
; ========================================
; ======= 2/ Core Processing Logic =======
; ========================================
; ========================================

/**
 * Parses one model block into a prediction Map (macOS process_prediction).
 * Returns "" when the block should count as a failed variant.
 *
 * Crash firewall: the actual parsing lives in _LLM_Parser_ProcessPredictionImpl
 * and is invoked here under try/catch. ProcessPrediction runs deep inside the
 * async poll / SetTimer callbacks of the prediction engine, where AHK SWALLOWS
 * any thrown exception — a crash on adversarial model output (an unexpected
 * token shape the prefix/suffix anchor loops did not anticipate) would silently
 * abort the variant with zero diagnostics. Catching here degrades such an edge
 * crash to a failed variant WITH a warning log line instead of a silent swallow.
 *
 * @param {string} full_text - Capped context buffer.
 * @param {string} tail_text - Last N words of the buffer.
 * @param {string} block - Raw model output for one prediction.
 * @param {number} min_words
 * @param {number} max_words
 * @returns {Map|""} { to_type, nw, deletes, chunks, has_corrections, disable_bold }
 */
LLM_Parser_ProcessPrediction(full_text, tail_text, block, min_words := 1, max_words := 15) {
	try {
		return _LLM_Parser_ProcessPredictionImpl(full_text, tail_text, block, min_words, max_words)
	} catch as err {
		; Snippet of the offending block so the log carries enough context to
		; reproduce the edge input that tripped the parser.
		snippet := (Type(block) = "String") ? SubStr(block, 1, 120) : Type(block)
		try LoggerWarn("LLM.parser", "ProcessPrediction crashed on model output — variant dropped: {1} | block: «{2}».", err.Message, snippet)
		return ""
	}
}

/**
 * Internal implementation of LLM_Parser_ProcessPrediction — see that function
 * for the contract. Kept private so the public entry point can wrap it in the
 * crash firewall (the async callbacks that drive it swallow thrown errors).
 *
 * @param {string} full_text
 * @param {string} tail_text
 * @param {string} block
 * @param {number} min_words
 * @param {number} max_words
 * @returns {Map|""}
 */
_LLM_Parser_ProcessPredictionImpl(full_text, tail_text, block, min_words := 1, max_words := 15) {
	if (Type(block) != "String" or StrLen(Trim(block)) == 0)
		return ""
	full_text := (Type(full_text) = "String") ? full_text : ""
	tail_text := (Type(tail_text) = "String") ? tail_text : ""
	; The answer is written with typographic apostrophes. A typed straight one is
	; the same word, not a mistake to erase: only what is compared is unified, the
	; erased text is still named as it was typed.
	typed_text := full_text
	full_text := StrReplace(full_text, "'", Chr(0x2019))
	tail_text := StrReplace(tail_text, "'", Chr(0x2019))
	block := _LLM_Parser_CleanModelOutput(block)

	; A rewrite answers a rewrite prompt (ai/engine/prediction/rewrite.ahk): it replaces the
	; whole tail span the caller sent and never appends next words. The cleaner
	; above normalised every spelling of the tag to this exact one.
	is_rewrite := InStr(block, "REWRITE:", true) > 0
	is_advanced := (is_rewrite or InStr(block, "TAIL_CORRECTED") or InStr(block, "NEXT_WORDS"))

	if is_advanced {
		tc := ""
		nw := ""
		; Only spaces of the label's own line are skipped: an empty value must not
		; take the next line, which holds another label or a comment of the model.
		if is_rewrite {
			if RegExMatch(block, "REWRITE:\h*(.*?)(?:\r?\n|$)", &m)
				tc := _LLM_Parser_Trim(m[1])
		} else {
			if RegExMatch(block, "i)TAIL_CORRECTED\s*:\h*(.*?)(?:\r?\n|$)", &m)
				tc := _LLM_Parser_Trim(m[1])
			if RegExMatch(block, "i)NEXT_WORDS\s*:\h*(.*?)(?:\r?\n|$)", &m)
				nw := _LLM_Parser_Trim(m[1])
		}
		; The cleaner above already took every quotation mark out.
		tc := RegExReplace(tc, "\s*\]$", "")
		nw := RegExReplace(nw, "\s*\]$", "")
		if !_LLM_Parser_DiffWithinLimits("", tc) || !_LLM_Parser_DiffWithinLimits("", nw) {
			try LoggerWarn("LLM.parser", "Prediction refused: model text exceeds the shared parser resource limits.")
			return ""
		}
		tc := _LLM_Parser_ApplyFrenchTypography(tc)
		nw := _LLM_Parser_StripPadding(_LLM_Parser_ApplyFrenchTypography(nw))
		; The rewritten sentence starts and ends on its own words: blanks of the answer are noise
		if is_rewrite
			tc := _LLM_Parser_TrimSpacing(tc)
		; Word limits constrain the continuation only. The corrected text repeats the
		; words the model was sent: cut to a limit shorter than them, the missing ones
		; would be read as words to erase. The shared byte and grid limits below bound
		; it, one long word included, and refuse a runaway answer whole.
		if !is_rewrite {
			nw := _LLM_Parser_EnforceWordLimits(nw, max_words)
			if (nw = "")
				return ""
		}
		if (tc = "" and nw != "")
			tc := _LLM_Parser_Trim(RegExReplace(tail_text, '^"', ""))
		if (tc = "" and nw = "")
			return ""

		if !_LLM_Parser_DiffWithinLimits(full_text, tc) || !_LLM_Parser_DiffWithinLimits("", nw) {
			try LoggerWarn("LLM.parser", "Prediction refused: correction exceeds the shared diff resource limits.")
			return ""
		}

		; A rewrite legitimately replaces the last word ("jd" becomes "jeudi"), so
		; the stale-snapshot guard only protects continuations.
		orig_last := _LLM_Parser_LastWord(full_text)
		tc_last := _LLM_Parser_LastWord(tc)
		if (!is_rewrite and orig_last != "" and tc_last != "") {
			max_len := Max(StrLen(orig_last), StrLen(tc_last))
			dist := _LLM_Parser_CharLev(StrLower(orig_last), StrLower(tc_last))
			if (max_len > 0 and dist >= max_len)
				return ""
		}

		; --- Faithful port of the shared Lua advanced path (intra-word token diff) ---
		normalized_full := full_text
		tc_norm := tc

		; Match the user's trailing spaces so we never cut mid-word.
		if RegExMatch(normalized_full, "([\s" . Chr(0x00A0) . Chr(0x202F) . "]+)$", &mts) {
			if !(tc_norm ~= "[\s" . Chr(0x00A0) . Chr(0x202F) . "]$")
				tc_norm .= mts[1]
		}

		; Strip overlap between the tail of tc_norm and the head of nw (dup words).
		tc_words := _LLM_Parser_WordTokens(tc_norm)
		nw_words := _LLM_Parser_WordTokens(nw)
		overlap_words := 0
		Loop Min(tc_words.Length, nw_words.Length) {
			ii := A_Index
			matched := true
			Loop ii {
				jj := A_Index
				if (StrLower(tc_words[tc_words.Length - ii + jj]) != StrLower(nw_words[jj])) {
					matched := false
					break
				}
			}
			if matched
				overlap_words := ii
		}
		nw_norm := nw
		if (overlap_words > 0) {
			nw_toks := _LLM_Parser_Tokenize(nw_norm)
			words_skipped := 0
			slice_idx := 1
			Loop nw_toks.Length {
				ti := A_Index
				if _LLM_Parser_IsWordCharacter(SubStr(nw_toks[ti], 1, 1))
					words_skipped += 1
				if (words_skipped = overlap_words) {
					slice_idx := ti + 1
					break
				}
			}
			rem := ""
			Loop nw_toks.Length {
				if (A_Index >= slice_idx)
					rem .= nw_toks[A_Index]
			}
			nw_norm := RegExReplace(rem, "^[\s" . Chr(0x00A0) . Chr(0x202F) . "]+", "")
		}

		; Space handling between tc_norm and nw_norm.
		last_char := SubStr(tc_norm, -1)
		first_char := SubStr(nw_norm, 1, 1)
		needs_space := !(last_char ~= "[\s'" . Chr(0x2019) . "\-]" or last_char = Chr(0x00A0) or last_char = Chr(0x202F) or first_char ~= "[\s.,;)}%\]]" or nw_norm = "")
		if needs_space
			nw_norm := " " . nw_norm

		; Sliding window of the buffer context, snapped to a word boundary.
		nf_len := StrLen(normalized_full)
		window_size := Min(nf_len, Max(60, StrLen(tc_norm) + 30))
		if is_rewrite {
			; The rewrite replaces exactly the span the caller sent. It must be a
			; suffix of the context, or the erase count would not match the text.
			tail_len := StrLen(tail_text)
			if (tail_len == 0 or tail_len > nf_len
					or !(SubStr(normalized_full, nf_len - tail_len + 1) == tail_text)) {
				try LoggerWarn("LLM.parser", "Rewrite refused: the rewritten span is not the end of the context.")
				return ""
			}
			orig_context := tail_text
			window_size := nf_len
		} else {
			orig_context := SubStr(normalized_full, nf_len - window_size + 1)
		}
		if (window_size < nf_len and !(orig_context ~= "^[\s" . Chr(0x00A0) . Chr(0x202F) . "]")) {
			snap := RegExMatch(orig_context, "[\s" . Chr(0x00A0) . Chr(0x202F) . "]")
			if (snap)
				orig_context := SubStr(orig_context, snap)
		}

		; 1. Diff strictly against TAIL_CORRECTED.
		if !_LLM_Parser_DiffWithinLimits(orig_context, tc_norm) {
			try LoggerWarn("LLM.parser", "Prediction refused: normalized correction exceeds the shared diff resource limits.")
			return ""
		}
		; A no-break space the model put before its correction corrects nothing.
		correction := is_rewrite ? tc_norm
			: RegExReplace(tc_norm, "^[\s" . Chr(0x00A0) . Chr(0x202F) . "]+", "")
		ops := _LLM_Parser_TokenDiffOps(orig_context, correction, tail_text, is_rewrite, &kept_tokens, &ambiguous)
		if ambiguous {
			try LoggerWarn("LLM.parser", "Prediction refused: nothing tells which typed words the correction replaces.")
			return ""
		}

		; 2. The kept tokens are the context the model did not repeat: they stay on
		; screen and only serve to resolve the anchor. A rewrite keeps nothing: the
		; span starts where the sentence starts, so a replaced first word must
		; really be erased.
		if is_rewrite {
			while (kept_tokens.Length > 0)
				ops.InsertAt(1, Map("type", "del", "t1", kept_tokens.Pop()))
		}
		while (ops.Length > 0 and ops[1]["type"] = "ins" and _LLM_Parser_IsSpacingToken(ops[1]["t2"]))
			ops.RemoveAt(1)

		; 3. Append NEXT_WORDS strictly as downstream insertions.
		if (nw_norm != "") {
			for ti2, tk in _LLM_Parser_Tokenize(nw_norm)
				ops.Push(Map("type", "ins", "t2", tk))
		}

		if (ops.Length = 0)
			return ""

		; 4. Locate the first actual change in the alignment.
		first_change_idx := -1
		for oi, op in ops {
			if (op["type"] != "equal") {
				first_change_idx := oi
				break
			}
		}

		; Context matched perfectly; the model only appended words. A rewrite
		; identical to its span offers nothing.
		if (first_change_idx = -1 and is_rewrite)
			return ""
		if (first_change_idx = -1)
			return Map("deletes", 0, "to_type", "", "nw", nw_norm, "has_corrections", false, "chunks", [], "disable_bold", false)

		; 5. Physical injection (intra-word prefix optimization on the first sub).
		true_deletes := 0
		true_to_type := ""
		Loop ops.Length {
			pidx := A_Index
			if (pidx < first_change_idx)
				continue
			op := ops[pidx]
			if (pidx = first_change_idx and op["type"] = "sub") {
				c1 := _LLM_Parser_GetChars(op["t1"])
				c2 := _LLM_Parser_GetChars(op["t2"])
				p_len := 0
				while (p_len < c1.Length and p_len < c2.Length and c1[p_len + 1] == c2[p_len + 1])
					p_len += 1
				true_deletes += (c1.Length - p_len)
				Loop c2.Length {
					if (A_Index > p_len)
						true_to_type .= c2[A_Index]
				}
			} else {
				ty := op["type"]
				if (ty = "equal") {
					true_deletes += StrLen(op["t1"])
					true_to_type .= op["t2"]
				} else if (ty = "del") {
					true_deletes += StrLen(op["t1"])
				} else if (ty = "ins") {
					true_to_type .= op["t2"]
				} else if (ty = "sub") {
					true_deletes += StrLen(op["t1"])
					true_to_type .= op["t2"]
				}
			}
		}

		; Safety circuit breaker against massive unprompted deletions. A rewrite
		; may erase its whole span, which the caller chose; nothing else.
		max_allowed_dels := is_rewrite ? StrLen(orig_context) : Max(20, StrLen(tc_norm) + 10)
		if (true_deletes > max_allowed_dels)
			return ""
		if (RegExReplace(true_to_type, "[\s\.…]", "") = "")
			return ""

		; 6. Visual ops → display_nw / has_corrections / disable_bold.
		first_op := ops[first_change_idx]
		needs_anchor := false
		if (first_op["type"] = "del") {
			needs_anchor := true
		} else if (first_op["type"] = "sub") {
			vc1 := _LLM_Parser_GetChars(first_op["t1"])
			vc2 := _LLM_Parser_GetChars(first_op["t2"])
			if (vc1.Length > 0 and vc2.Length > 0 and vc1[1] != vc2[1])
				needs_anchor := true
		} else if (first_op["type"] = "ins") {
			if (first_op["t2"] ~= "^[\w" . Chr(0x2019) . "']")
				needs_anchor := true
		}

		visual_ops := []
		if (needs_anchor and first_change_idx = 1 and kept_tokens.Length > 0) {
			anchor_text := ""
			ak := kept_tokens.Length
			while (ak >= 1) {
				stk := kept_tokens[ak]
				anchor_text := stk . anchor_text
				if (stk ~= "[\w" . Chr(0x2019) . "']" or Ord(stk) >= 128)
					break
				ak -= 1
			}
			visual_ops.Push(Map("type", "equal", "t1", anchor_text, "t2", anchor_text))
		} else if (needs_anchor) {
			ak := first_change_idx - 1
			while (ak >= 1) {
				visual_ops.InsertAt(1, ops[ak])
				; ops[ak] may be an "ins" op (t2 only, no t1) — guard the key access
				; and skip empty tokens so Ord() never sees an absent value.
				atk := ops[ak].Has("t1") ? ops[ak]["t1"] : ""
				if (atk != "" and (atk ~= "[\w" . Chr(0x2019) . "']" or Ord(atk) >= 128))
					break
				ak -= 1
			}
		}
		Loop ops.Length {
			if (A_Index >= first_change_idx)
				visual_ops.Push(ops[A_Index])
		}

		; Boundary where strictly-new (orange) words begin.
		last_anchor_idx := 0
		bk := visual_ops.Length
		while (bk >= 1) {
			vop := visual_ops[bk]
			if (vop["type"] != "ins") {
				t1v := vop.Has("t1") ? vop["t1"] : ""
				if (RegExReplace(t1v, "[\s" . Chr(0x00A0) . Chr(0x202F) . "]", "") != "") {
					last_anchor_idx := bk
					break
				}
			}
			bk -= 1
		}
		nw_start_idx := visual_ops.Length + 1
		if (last_anchor_idx > 0) {
			anchor_op := visual_ops[last_anchor_idx]
			; A word erased after its replacement leaves only new words behind it.
			already_replaced := last_anchor_idx > 1 and visual_ops[last_anchor_idx - 1]["type"] = "ins"
			if (anchor_op["type"] = "del" and !already_replaced) {
				found_word := false
				cj := last_anchor_idx + 1
				while (cj <= visual_ops.Length) {
					vj := visual_ops[cj]
					vt2 := vj.Has("t2") ? vj["t2"] : ""
					if (vj["type"] = "ins" and vt2 ~= "[\w" . Chr(0x2019) . "']") {
						found_word := true
					} else if (found_word and !(vt2 ~= "[\w" . Chr(0x2019) . "']")) {
						nw_start_idx := cj
						break
					}
					cj += 1
				}
				if (!found_word)
					nw_start_idx := visual_ops.Length + 1
			} else {
				nw_start_idx := last_anchor_idx + 1
				while (nw_start_idx <= visual_ops.Length) {
					vop := visual_ops[nw_start_idx]
					vt2 := vop.Has("t2") ? vop["t2"] : ""
					if (vop["type"] = "equal" and vt2 ~= "^[\s" . Chr(0x00A0) . Chr(0x202F) . "]+$")
						nw_start_idx += 1
					else
						break
				}
			}
		} else {
			nw_start_idx := 1
		}
		if is_rewrite
			nw_start_idx := visual_ops.Length + 1

		display_nw := ""
		Loop visual_ops.Length {
			if (A_Index >= nw_start_idx) {
				vop := visual_ops[A_Index]
				display_nw .= vop.Has("t2") ? vop["t2"] : ""
			}
		}

		; Drop the NW ops from the chunk source.
		kept := []
		Loop visual_ops.Length {
			if (A_Index < nw_start_idx)
				kept.Push(visual_ops[A_Index])
		}
		visual_ops := kept

		; Build + merge UI chunks (needed for has_corrections + disable_bold).
		raw_chunks := []
		has_corr := false
		for vi, op in visual_ops {
			ty := op["type"]
			if (ty = "equal") {
				raw_chunks.Push(Map("type", "equal", "text", op.Has("t2") ? op["t2"] : ""))
			} else if (ty = "ins") {
				has_corr := true
				raw_chunks.Push(Map("type", "insert", "text", op["t2"]))
			} else if (ty = "sub") {
				has_corr := true
				; A "sub" op always carries both tokens, but guard the key access
				; and skip empty tokens so Ord() never operates on an absent value.
				w1 := op.Has("t1") ? op["t1"] : ""
				w2 := op.Has("t2") ? op["t2"] : ""
				is_word1 := (w1 != "") and ((w1 ~= "[\w" . Chr(0x2019) . "']") or (Ord(w1) >= 128))
				is_word2 := (w2 != "") and ((w2 ~= "[\w" . Chr(0x2019) . "']") or (Ord(w2) >= 128))
				if (is_word1 and is_word2) {
					for si, sc in _LLM_Parser_IntraWordDiff(w1, w2)
						raw_chunks.Push(sc)
				} else {
					raw_chunks.Push(Map("type", "insert", "text", w2))
				}
			} else if (ty = "del") {
				has_corr := true
			}
		}

		chunks := []
		for ci, c in raw_chunks {
			if (chunks.Length > 0 and chunks[chunks.Length]["type"] = c["type"])
				chunks[chunks.Length]["text"] := chunks[chunks.Length]["text"] . c["text"]
			else
				chunks.Push(Map("type", c["type"], "text", c["text"]))
		}

		; Clear orphaned gray chunks; trip the safety guard on silent deletions.
		only_equals := true
		for ci2, c in chunks {
			if (c["type"] != "equal") {
				only_equals := false
				break
			}
		}
		if (only_equals and !is_rewrite) {
			chunks := []
			if (true_deletes > 0) {
				appended_len := StrLen(true_to_type)
				if (true_deletes > 10 or appended_len = 0)
					return ""
			}
		}

		disable_bold := (chunks.Length > 0 and chunks[chunks.Length]["type"] = "insert" and (display_nw ~= "\S") > 0)

		typed_context := SubStr(typed_text, StrLen(typed_text) - StrLen(orig_context) + 1)
		if is_rewrite
			return _LLM_Parser_ErasingRecord(typed_context, true_deletes, true_to_type,
				"", has_corr, chunks, disable_bold, true)
		; A correction that replaces typed text names it the same way: the window
		; diffed above is an exact suffix of the context, and the operations cover
		; it from the first change to its end.
		if (true_deletes > 0)
			return _LLM_Parser_ErasingRecord(typed_context, true_deletes, true_to_type,
				display_nw, has_corr, chunks, disable_bold, false)

		return Map(
			"deletes", true_deletes,
			"to_type", true_to_type,
			"nw", display_nw,
			"has_corrections", has_corr,
			"chunks", chunks,
			"disable_bold", disable_bold,
			"rewrite", false
		)
	}

	; Basic / line mode (macOS parser.lua else branch)
	nw := Trim(block)
	if RegExMatch(nw, "([^\r\n]+)", &line)
		nw := line[1]
	nw := RegExReplace(nw, "i)^\[?NEXT\]?\s*:?\s*", "")
	nw := RegExReplace(nw, "i)^SUITE\s*:\s*", "")
	nw := RegExReplace(nw, "i)^Suite finale\s*[:.\-]*\s*", "")
	if !_LLM_Parser_DiffWithinLimits("", nw) || !_LLM_Parser_DiffWithinLimits("", full_text) {
		try LoggerWarn("LLM.parser", "Prediction refused: raw text exceeds the shared parser resource limits.")
		return ""
	}
	nw := RegExReplace(nw, "^[-•*]+\s*", "")
	nw := _LLM_Parser_ApplyFrenchTypography(_LLM_Parser_StripPadding(nw))
	if (InStr(nw, "www.") or InStr(nw, "http") or InStr(nw, "</"))
		return ""

	; Strip buffer suffix overlap (last 20 words window)
	full_words := []
	pos := 1
	while RegExMatch(full_text, "(\S+)", &m, pos) {
		full_words.Push(m[1])
		pos := m.Pos + m.Len
	}
	nw_words := []
	pos := 1
	while RegExMatch(nw, "(\S+)", &m, pos) {
		nw_words.Push(m[1])
		pos := m.Pos + m.Len
	}
	start_idx := Max(1, full_words.Length - 19)
	loop (full_words.Length - start_idx + 1) {
		i := start_idx + A_Index - 1
		buf_suffix_count := full_words.Length - i + 1
		if (buf_suffix_count <= nw_words.Length) {
			match := true
			loop buf_suffix_count {
				bw := _LLM_Parser_BareWord(full_words[i + A_Index - 1])
				if !(bw == _LLM_Parser_BareWord(nw_words[A_Index])) or bw == "" {
					match := false
					break
				}
			}
			if match {
				remaining := []
				loop (nw_words.Length - buf_suffix_count)
					remaining.Push(nw_words[buf_suffix_count + A_Index])
				nw := ""
				for _, w in remaining
					nw .= (nw = "" ? w : " " w)
				break
			}
		}
	}

	nw := RegExReplace(nw, "\s*\]$", "")
	nw := RegExReplace(nw, "\s+$", "")
	nw := _LLM_Parser_EnforceWordLimits(nw, max_words)
	if (nw = "")
		return ""

	to_type := nw
	deletes := 0
	; Spaced against the character before the caret, from the full text: the tail
	; is rebuilt from words and never keeps the space the user just typed.
	before_caret := full_text != "" ? full_text : tail_text
	if (to_type != "" and before_caret != "") {
		t_last := SubStr(before_caret, -1)
		is_space := (t_last ~= "\s" or t_last = " " or t_last = " ")
		is_apos := (t_last ~= "['’]")
		type_start := SubStr(to_type, 1, 1)
		if (!is_space and !is_apos and !(type_start ~= "[\s.,;?!]")) {
			to_type := " " to_type
			nw := " " nw
		} else if (is_space and RegExMatch(to_type, "^\s+")) {
			to_type := RegExReplace(to_type, "^\s+", "")
			nw := RegExReplace(nw, "^\s+", "")
		}
	}

	if RegExReplace(to_type, "[\s\.…]", "") = ""
		return ""

	word_count := 0
	pos := 1
	while RegExMatch(to_type, "\S+", &m, pos) {
		word_count += 1
		pos := m.Pos + m.Len
	}
	if (word_count < min_words)
		return ""

	return Map(
		"deletes", deletes,
		"to_type", to_type,
		"nw", nw,
		"has_corrections", false,
		"chunks", [],
		"disable_bold", false
	)
}

/**
 * Builds the record of a prediction that erases typed text before typing: a
 * rewrite, or a correction of the last words. The accept step performs the
 * erasure, so the record names the exact text it removes.
 * The physical operations cover every character of the span from the first
 * change on, so the erased text is exactly the span's last ``Units`` code
 * units. The count reaching the accept step is in codepoints (one Backspace
 * per character, as the shared parser counts it); an erasure that would start
 * inside a surrogate pair takes the whole character and retypes its lead.
 * @param {String} Span The span the model answered, an exact suffix of the context.
 * @param {Integer} Units UTF-16 code units the diff erases from its end.
 * @param {String} ToType Text typed after the erasure.
 * @param {String} NextWords The continuation shown after the corrected tail.
 * @param {Integer} IsRewrite True for the answer to a rewrite prompt.
 * @returns {Map} The prediction record, with deleted_text and span.
 */
_LLM_Parser_ErasingRecord(Span, Units, ToType, NextWords, HasCorrections, Chunks, DisableBold, IsRewrite) {
	SpanLength := StrLen(Span)
	if (Units < 0 or Units > SpanLength)
		throw ValueError("A prediction cannot erase " . Units . " of its " . SpanLength . " span units.")
	DeletedText := (Units > 0) ? SubStr(Span, SpanLength - Units + 1) : ""
	FirstUnit := (DeletedText != "") ? Ord(SubStr(DeletedText, 1, 1)) : 0
	if (FirstUnit >= 0xDC00 and FirstUnit <= 0xDFFF and Units < SpanLength) {
		Lead := SubStr(Span, SpanLength - Units, 1)
		DeletedText := Lead . DeletedText
		ToType := Lead . ToType
	}
	return Map(
		"deletes", LLM_Rewrite_CodepointLength(DeletedText),
		"deleted_text", DeletedText,
		"span", Span,
		"to_type", ToType,
		"nw", NextWords,
		"has_corrections", HasCorrections,
		"chunks", Chunks,
		"disable_bold", DisableBold,
		"rewrite", IsRewrite ? true : false
	)
}

/**
 * True when accepting a parsed prediction leaves the sentence right.
 *
 * ``deletes`` counts characters the accept step must ERASE before typing
 * ``to_type``, because ``to_type`` is deliberately only the suffix that survives
 * that erasure — not the whole corrected tail. Typed without the erasure, it is
 * appended to the very characters it was meant to replace and the sentence
 * comes out garbled.
 *
 * The accept path erases what a record names: ``deleted_text``, the end of the
 * ``span`` the model answered, inside the same admission-guarded output
 * transaction that types the replacement (_LLM_Bridge_InjectionOptions,
 * "erase_before"), and only while that span still ends the typed text. A
 * record that counts an erasure without naming it cannot be applied, and is
 * refused: a missing correction is made by hand, a garbled sentence is not.
 * @param {Map} pred A record returned by LLM_Parser_ProcessPrediction.
 * @returns {Integer} 1 when the prediction erases nothing, or names what it erases.
 */
_LLM_Parser_IsPhysicallyInjectable(pred) {
	if !(pred is Map)
		return true
	deletes := pred.Has("deletes") ? pred["deletes"] : 0
	if (deletes <= 0)
		return true
	if (pred.Get("deleted_text", "") != "" and pred.Get("span", "") != "")
		return true
	try LoggerWarn("LLM.parser", "Dropping a correction that needs {1} character(s) erased and does not name them: typing it would append the fix to the typo instead of replacing it.", deletes)
	return false
}

/**
 * What the tooltip line of a parsed prediction reads, apart from what
 * accepting it types: the typed tail as the model corrected it (equal chunks
 * left as typed, insert chunks corrected), then the next words.
 * @param {Map} pred A record returned by LLM_Parser_ProcessPrediction.
 * @returns {Map} Map("chunks", [{type, text}], "nw", Text, "has_corrections", Flag).
 */
_LLM_Parser_DisplayOf(pred) {
	Chunks := []
	for , Chunk in pred.Get("chunks", [])
		Chunks.Push({ type: Chunk["type"], text: Chunk["text"] })
	return Map(
		"chunks", Chunks,
		"nw", pred.Get("nw", ""),
		"has_corrections", pred.Get("has_corrections", false) ? true : false,
		"disable_bold", pred.Get("disable_bold", false) ? true : false)
}

/**
 * Full post-API parse path — mirrors api_ollama.lua post_and_parse.
 * @param {VarRef} out_edits Receives Map(slot text → edit) for the slots that
 *     erase typed text, rewrites and corrections alike: Map("deletes",
 *     Codepoints, "deleted_text", Text, "span", Span, "rewrite", Flag). The
 *     slots stay plain strings, so the tooltip and the dedup keep their
 *     shape; the edit travels beside them.
 * @param {VarRef} out_displays Receives Map(slot text → what the tooltip line
 *     reads): Map("chunks", [{type, text}], "nw", NextWords, "has_corrections",
 *     Flag). A slot's text is only what accepting it types; the typed tail it
 *     corrects and the split between correction and next words exist nowhere
 *     else, so they travel beside the slots like the edits.
 * @returns {Array} Slot strings (to_type) ready for the tooltip.
 */
LLM_Parser_ParseResponse(raw, full_text, tail_text, min_words, max_words, is_batch, n_predictions, &out_stats := "", &out_edits := "", &out_displays := "") {
	out_edits := Map()
	out_displays := Map()
	raw := LLM_Parser_StripThinking(raw)
	if (raw = "")
		return []
	stats := LLM_ApiCommon_NewDedupStats()
	slots := []
	if is_batch {
		; Pass n_predictions as the hard cap so a hallucinating model cannot
		; generate thousands of === separators and saturate memory before the
		; slots.Length guard ever fires (llm-split-batch-no-cap fix).
		for _, block in LLM_Parser_SplitBlocks(raw, n_predictions) {
			if (slots.Length >= n_predictions)
				break
			pred := LLM_Parser_ProcessPrediction(full_text, tail_text, block, min_words, max_words)
			if (pred != "" and _LLM_Parser_IsPhysicallyInjectable(pred))
				LLM_ApiCommon_InsertPrediction(slots, pred, stats, true)
		}
	} else {
		pred := LLM_Parser_ProcessPrediction(full_text, tail_text, raw, min_words, max_words)
		if (pred != "" and _LLM_Parser_IsPhysicallyInjectable(pred))
			LLM_ApiCommon_InsertPrediction(slots, pred, stats, true)
	}
	if IsSet(out_stats)
		out_stats := stats
	out := []
	for _, p in slots {
		text := _LLM_ApiCommon_PredText(p)
		out.Push(text)
		if (p is Map and text != "")
			out_displays[text] := _LLM_Parser_DisplayOf(p)
		if (p is Map and p.Has("deleted_text") and p.Has("span"))
			out_edits[text] := Map(
				"deletes", p["deletes"],
				"deleted_text", p["deleted_text"],
				"span", p["span"],
				"rewrite", p.Get("rewrite", false) == true)
	}
	return out
}
