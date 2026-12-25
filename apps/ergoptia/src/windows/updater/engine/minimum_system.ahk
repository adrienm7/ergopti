; updater/engine/minimum_system.ahk

; ==============================================================================
; MODULE: Updater / Minimum System of a Release
; DESCRIPTION:
; Reads the oldest system a release runs on from its notes and compares it with
; the running one, so an installed version neither offers nor installs a release
; this PC cannot run. On Windows that system is the WebView2 Runtime. The line is
; written at publication from _shared/updater/data/minimum_system.json.
;
; FEATURES & RATIONALE:
; 1. Port of _shared/updater/engine/minimum_system.lua; both, with the page port,
;    replay _shared/updater/data/minimum_system_vectors.json.
; 2. Offered as before when unsure: a release without the line, a name this
;    version does not know and a missing runtime (which every window reports on
;    its own) withhold nothing.
; ==============================================================================

; The name of this driver's system in the line, read by every version already
; installed: never renamed (test-minimum-system.cjs pins it).
global MINIMUM_SYSTEM_NAME := "WebView2"





; ===================================
; ===================================
; ======= 1/ Reading the Line =======
; ===================================
; ===================================

; Reads the floors a release's notes state.
; @param Text {String} Release notes: Markdown, HTML or escaped HTML.
; @returns {Map} Version by name, empty when the notes state none.
MinimumSystem_Parse(Text) {
	Floors := Map()
	; The label opens its line or its paragraph: a sentence that quotes it does not count
	if !(Text is String) || !RegExMatch(Text, "(?:^|[\r\n>]|&gt;)Minimum system:([^\r\n<&]*)", &Line)
		return Floors
	; The page's feed reader escapes the dots as Markdown
	for _, Entry in StrSplit(StrReplace(Line[1], "\"), ",")
		if RegExMatch(Entry, "^\s*([A-Za-z0-9]+) ([0-9]+[.0-9]*)\s*\z", &Stated)
			Floors[Stated[1]] := Stated[2]
	return Floors
}





; ========================================
; ========================================
; ======= 2/ Comparing the Systems =======
; ========================================
; ========================================

; Whether a dotted version is below another, missing parts counting as zero.
; @param Current {String}
; @param Minimum {String}
; @returns {Boolean}
_MinimumSystem_IsBelow(Current, Minimum) {
	Left := StrSplit(Current, "."), Right := StrSplit(Minimum, ".")
	loop Max(Left.Length, Right.Length) {
		; "2..1" has an empty part, which counts as zero too.
		A := Integer("0" . (A_Index <= Left.Length ? Left[A_Index] : ""))
		B := Integer("0" . (A_Index <= Right.Length ? Right[A_Index] : ""))
		if (A < B)
			return true
		if (A > B)
			return false
	}
	return false
}

; Why this system cannot run a release; nothing when it can or nothing says so.
; @param Floors {Map} What MinimumSystem_Parse read.
; @param Name {String} The system's name in the line.
; @param Current {String} The running version, "" when it cannot be read.
; @returns {Map|String} Map("name", …, "minimum", …, "current", …), or "".
MinimumSystem_Refusal(Floors, Name, Current) {
	if !RegExMatch(Current, "^[0-9]+[.0-9]*\z") || !Floors.Has(Name)
		return
	if !_MinimumSystem_IsBelow(Current, Floors[Name])
		return
	return Map("name", Name, "minimum", Floors[Name], "current", Current)
}
