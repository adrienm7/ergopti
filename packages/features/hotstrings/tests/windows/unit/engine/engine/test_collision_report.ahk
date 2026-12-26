; tests/unit/hotstrings/engine/engine/test_collision_report.ahk

; ==============================================================================
; MODULE: Hotstring collision report (hotstring-collision-report)
; DESCRIPTION:
; Replays the shared collision_report_vectors.json corpus through the Windows
; port of the collision report (matcher/collisions.ahk), then registers specs in
; the real HSE registry and checks the line the driver logs once per load. The
; same corpus runs on Linux and macOS (test_collision_report.lua).
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Shared vectors ==========
; ====================================
; ====================================

_HCR_Corpus() {
	Path := A_ScriptDir . "\..\..\_shared\tests\corpus\hotstrings\collision_report_vectors.json"
	if !FileExist(Path)
		throw Error("shared corpus not found at '" . Path . "'")
	return JsonParse(FileRead(Path, "UTF-8"))
}

_HCR_JoinLosers(Losers) {
	Text := ""
	for Index, Label in Losers
		Text .= (Index > 1 ? "|" : "") . Label
	return Text
}

_HCR_VectorsBody() {
	Vectors := _HCR_Corpus()["vectors"]
	AssertTrue(Vectors.Length >= 10, "collision_report_vectors.json must hold its vectors")
	Failures := ""
	for Vector in Vectors {
		Report := HSE_CollisionDetect(Vector["records"])
		Expected := Vector["expected"]
		Line := HSE_CollisionFormat(Report)
		if !(Line == Expected["line"])
			Failures .= "`n" . Vector["id"] . ": line [" . Line . "] instead of [" . Expected["line"] . "]"
		if (Report["overrides"].Length != Expected["overrides"].Length)
			Failures .= "`n" . Vector["id"] . ": " . Report["overrides"].Length . " override(s)"
		else
			for Index, O in Expected["overrides"] {
				Got := Report["overrides"][Index]
				if !(Got["trigger"] == O["trigger"] and Got["winner"] == O["winner"]
						and _HCR_JoinLosers(Got["losers"]) == _HCR_JoinLosers(O["losers"])
						and Got["reason"] == O["reason"])
					Failures .= "`n" . Vector["id"] . ": override " . Index . " differs"
			}
		if (Report["masks"].Length != Expected["masks"].Length)
			Failures .= "`n" . Vector["id"] . ": " . Report["masks"].Length . " mask(s)"
		else
			for Index, M in Expected["masks"] {
				Got := Report["masks"][Index]
				if !(Got["trigger"] == M["trigger"] and Got["label"] == M["label"]
						and Got["hidden"] == M["hidden"] and Got["hidden_label"] == M["hidden_label"])
					Failures .= "`n" . Vector["id"] . ": mask " . Index . " differs"
			}
	}
	AssertEqual("", Failures, "collision report vectors")
}
Test("collision report: the shared collision_report_vectors.json corpus (hotstring-collision-report)",
	(*) => _AHK04_RunIsolated(_HCR_VectorsBody))





; ====================================
; ====================================
; ======= 2/ Live registry ===========
; ====================================
; ====================================

; Registers the emoji and the abbreviation behind one magic-key trigger, and a
; private phone prefix twice, then reads the line the driver would log.
_HCR_RegistryBody() {
	HSE_RegistryClear()
	try {
		HSE_RegisterFromTomlFlags(false, "*", "ordi★", "ordinateur",
			Map("TimeActivationSeconds", 0, "Category", "french_magickey", "Section", "abbreviations_everyday"))
		HSE_RegisterFromTomlFlags(true, "*C", "ordi★", "💻",
			Map("TimeActivationSeconds", 0, "Category", "french_magickey", "Section", "text_expansion_emojis"))
		HSE_RegisterFromTomlFlags(true, "*C", "0612", "0612345678",
			Map("TimeActivationSeconds", 0, "Category", "dynamichotstrings", "Section", "phoneprefixes", "IsPrivate", true))
		HSE_RegisterFromTomlFlags(true, "*C", "0612", "0699999999",
			Map("TimeActivationSeconds", 0, "Category", "dynamichotstrings", "Section", "other", "IsPrivate", true))
		Line := HSE_CollisionFormat(HSE_CollisionDetect(HSE_CollisionRecordsFromRegistry()))
		AssertTrue(InStr(Line, "'ordi★' french_magickey.abbreviations_everyday wins over "
			. "french_magickey.text_expansion_emojis (order)", true) > 0, "the shadowed emoji is reported: " . Line)
		AssertTrue(!InStr(Line, "0612"), "a private trigger is never logged: " . Line)
	} finally {
		HSE_RegistryClear()
	}
}
Test("collision report: the live registry line (hotstring-collision-report)",
	(*) => _AHK04_RunIsolated(_HCR_RegistryBody))
