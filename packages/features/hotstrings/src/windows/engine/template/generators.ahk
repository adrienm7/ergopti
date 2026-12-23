; hotstrings/engine/template/generators.ahk

; ==============================================================================
; MODULE: Hotstring Template Random Texts
; DESCRIPTION:
; The AutoHotkey reader of _shared/hotstrings/engine/template/generators.lua: the
; texts drawn at random, `{password}`, `{short_id}` and `{hex_id}`.
;
; FEATURES & RATIONALE:
; 1. Every draw comes from env.SecureRandom, the cryptographic generator of
;    Windows; a failed one refuses the expansion, there is no weaker fallback.
; 2. A password holds a character of each class, then is shuffled.
;
; Pure: no logger, no clock, no I/O.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\util.ahk
#Include %A_LineFile%\..\tag_parser.ahk





; =======================
; =======================
; ======= 1/ Draw =======
; =======================
; =======================

; Whether a variable is drawn from the cryptographic generator.
; @param {String} Name
; @returns {Boolean}
HsTplIsRandomText(Name) {
	return Name == "password" || Name == "short_id" || Name == "hex_id"
}

; Draws one integer; a generator that fails refuses the expansion.
_HsTplDraw(Env, Name, Low, High) {
	Value := Env.SecureRandom.Call(Low, High)
	if !(Value is Integer)
		throw HsTplRefusal("provider_unavailable", , Name)
	return Value
}

; A random text of a registry alphabet.
; @param {Object} Registry From HsTplRegistry.
; @param {Object} Env The render env.
; @param {String} Name The variable, which names its alphabet.
; @param {Integer} Count Number of characters.
; @returns {String}
HsTplRandomText(Registry, Env, Name, Count) {
	Classes := []
	All := []
	for Alphabet in Registry.Data["alphabets"][Name] {
		Characters := HsTplChars(Alphabet)
		Classes.Push(Characters)
		All.Push(Characters*)
	}
	Out := []
	Loop Count {
		Source := Classes.Length > 1 && A_Index <= Classes.Length ? Classes[A_Index] : All
		Out.Push(Source[_HsTplDraw(Env, Name, 1, Source.Length)])
	}
	Index := Classes.Length > 1 ? Count : 1
	while (Index > 1) {
		Other := _HsTplDraw(Env, Name, 1, Index)
		Kept := Out[Index]
		Out[Index] := Out[Other]
		Out[Other] := Kept
		Index -= 1
	}
	return HsTplJoin(Out, 1, Count)
}
