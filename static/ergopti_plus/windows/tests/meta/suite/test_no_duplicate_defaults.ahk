; tests/meta/suite/test_no_duplicate_defaults.ahk

; ==============================================================================
; MODULE: Duplicate Defaults Test
; DESCRIPTION:
; Heuristic scan for the same constant value being declared under the same name.
; ==============================================================================

#Requires AutoHotkey v2.0

_MetaListAhkFilesDups(Dir) {
	Files := []
	TempFile := A_Temp . "\meta_dir_dups.txt"
	try FileDelete(TempFile)
	RunWait('cmd /c dir /b /s /a-d "' . Dir . '" > "' . TempFile . '"', , "Hide")
	try {
		Raw := FileRead(TempFile)
	} catch {
		return Files
	}
	for Line in StrSplit(Raw, "`n", "`r") {
		Line := Trim(Line)
		if (Line = "")
			continue
		Line := StrReplace(Line, "\", "/")
		if !(Line ~= "i)\.ahk$")
			continue
		if (Line ~= "i)/tests/")
			continue
		Files.Push(Line)
	}
	return Files
}

; Runs inside its test: scanning the tree at registration taxed every runner boot.
_MetaDuplicateDefaultsResult() {
	SplitPath(A_ScriptDir, , &_DriverRootRaw)
	DriverRoot := StrReplace(_DriverRootRaw, "\", "/") . "/"
	; A fresh empty container is state, not a default that can drift: the AI
	; graph and its off port (ai/graph_off.ahk) each start their own.
	Whitelist := Map(
		"0", true, "1", true, "true", true, "false", true,
		'""', true, "300", true, "100", true, "50", true,
		"Map()", true
	)
	Seen := Map()
	for Sub in ["modules", "platform", "core", "settings", "menu", "tray", "ai", "apps", "diagnostics", "gestures", "hotstrings", "onboarding", "keyboard", "layouts", "metrics", "shortcuts", "tap_hold", "updater"] {
		for AbsPath in _MetaListAhkFilesDups(StrReplace(DriverRoot . Sub, "/", "\")) {
			try {
				Body := FileRead(StrReplace(AbsPath, "/", "\"))
			} catch {
				continue
			}
			NormRoot := StrReplace(DriverRoot, "\", "/")
			Rel := SubStr(StrReplace(AbsPath, "\", "/"), StrLen(NormRoot) + 1)
			Pos := 1
			; A default is declared at the top level, at the start of its line; an
			; indented `global X := v` is a function resetting runtime state, and
			; counting those booked the two former duplicates.
			while RegExMatch(Body, "m)^global\s+(\w+)\s*:=\s*([^\r\n;]+)", &M, Pos) {
				VarName := Trim(M[1])
				VarVal  := Trim(M[2])
				if (!Whitelist.Has(VarVal)) {
					Key := VarName . "=" . VarVal
					if (!Seen.Has(Key))
						Seen[Key] := []
					AlreadyThere := false
					for F in Seen[Key] {
						if (F = Rel) {
							AlreadyThere := true
							break
						}
					}
					if (!AlreadyThere)
						Seen[Key].Push(Rel)
				}
				Pos := M.Pos + StrLen(M[0])
				if (Pos <= 1)
					break
			}
		}
	}
	DupCount := 0
	Report := ""
	Duplicates := Map()
	for Key, Files in Seen {
		if (Files.Length > 1) {
			DupCount++
			FileList := ""
			for F in Files
				FileList .= F . ", "
			Duplicates[Key] := SubStr(FileList, 1, -2)
			Report .= "`n    " . Key . " declared in: " . Duplicates[Key]
		}
	}

	; The result used to be an EMPTY function registered under a title that
	; interpolated the count — "scan complete (2 duplicates)" — so the number was
	; visible in the run and asserted by nothing. It could not fail whatever it
	; found, and OutputDebug is not read by CI.
	;
	; Admitted duplicates, each named with its reason; the list only shrinks. A
	; count of 2 until 2026-11-22, when both turned out to be function-scope
	; resets (CapsWordEnabled, OneShotShiftEnabled) the scan no longer reads as
	; declarations. A named ledger fails on a new duplicate and on a fixed one
	; alike, where the count let one pay for the other.
	DuplicateLedger := Map()

	; The scan must have looked at something. A dir listing that returns nothing
	; — a moved tree, a failed RunWait — would otherwise report zero duplicates
	; and pass.
	Assert(Seen.Count > 50,
		"the constant scan found only " . Seen.Count . " global declaration(s) across infra/ and "
		. "modules/ — the file listing is broken, so a duplicate count of " . DupCount
		. " means nothing")
	for Key, Files in Duplicates
		Assert(DuplicateLedger.Has(Key),
			"new duplicated constant default " . Key . " declared in: " . Files
			. ". The same value under the same name in two files is exactly how two copies "
			. "drift apart; keep one declaration. All duplicates:" . Report)
	for Key, Reason in DuplicateLedger
		Assert(Duplicates.Has(Key),
			Key . " is no longer duplicated; remove it from DuplicateLedger (" . Reason . ").")
}
Test("meta duplicate defaults: no new duplicated constant", _MetaDuplicateDefaultsResult)
