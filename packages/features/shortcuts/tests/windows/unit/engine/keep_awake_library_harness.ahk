; tests/unit/shortcuts/engine/keep_awake_library_harness.ahk

; ==============================================================================
; MODULE: Anti-Sleep Library Window Harness (Windows)
; DESCRIPTION:
; Runs one scenario of the library window against a configuration folder of its
; own, a page that records the scripts it receives, and recorders for the log
; and the tray rebuild. Dialogs and screen vision answers are replaced per
; scenario with _TKWH_Replace, and everything is put back afterwards. The screen
; vision worker never starts: on a real Windows it is a program that would stay
; open under every later test.
; ==============================================================================

#Requires AutoHotkey v2.0

class _TKWH_Page {
	Scripts := []
	Closed := 0

	Eval(Js) {
		this.Scripts.Push(Js)
	}

	Close() {
		this.Closed += 1
		return "closed"
	}
}

_TKWH_Replace(State, Fn, Body) {
	Fn.DefineProp("Call", {Call: Body})
	State.Replaced.Push(Fn)
}

_TKWH_Log(State, Level) {
	return (Self, Tag, Message, Args*) => State.Logs.Push(Level . " " . Tag . ": " . Format(Message, Args*))
}

_TKWH_Logged(State, Line) {
	for Logged in State.Logs
		if (Logged == Line)
			return true
	return false
}

_TKWH_Doc() {
	return Map("version", 1, "active", "one", "presets", [
		_TKPV_Preset("id", "one"),
		_TKPV_Preset("id", "two", "texts", [_TKPV_Text("id", "word")],
			"images", [_TKPV_Image("id", "shared"), _TKPV_Image("id", "gone", "file", "gone.png")])])
}

_TKWH_Run(Scenario) {
	global _ConfigDir
	SavedConfig := _ConfigDir, SavedDoc := AutoClickOwner.doc, SavedRefusal := AutoClickOwner.last_refusal
	SavedHost := KeepAwakeLibraryOwner.host, SavedData := KeepAwakeLibraryOwner.data
	Root := A_Temp . "\ergopti-kal-" . A_TickCount . "-" . Random(100000, 999999)
	State := {Root: Root, Images: Root . "\auto_click\images", Index: Root . "\auto_click\presets.json",
		Logs: [], Replaced: [], Rebuilds: 0, VisionStarts: 0, Page: _TKWH_Page()}
	try {
		DirCreate(State.Images)
		_ConfigDir := Root . "\"
		AutoClickOwner.doc := _TKWH_Doc()
		AutoClickOwner.last_refusal := ""
		_TKWH_Replace(State, LoggerWarn, _TKWH_Log(State, "warn"))
		_TKWH_Replace(State, LoggerError, _TKWH_Log(State, "error"))
		_TKWH_Replace(State, LoggerInfo, _TKWH_Log(State, "info"))
		_TKWH_Replace(State, RebuildTrayMenu, (Self, *) => State.Rebuilds += 1)
		_TKWH_Replace(State, AutoClickVision, (Self) => State.VisionStarts += 1)
		Scenario.Call(State)
	} finally {
		for Fn in State.Replaced
			Fn.DeleteProp("Call")
		_ConfigDir := SavedConfig, AutoClickOwner.doc := SavedDoc, AutoClickOwner.last_refusal := SavedRefusal
		KeepAwakeLibraryOwner.host := SavedHost, KeepAwakeLibraryOwner.data := SavedData
		DirDelete(Root, true)
	}
}

; The payload of one script the page received, which must call Name when it exists.
_TKWH_Payload(Script, Name) {
	Prefix := "if(window." . Name . ") window." . Name . "("
	AssertEqual(Prefix, SubStr(Script, 1, StrLen(Prefix)), "the page function " . Name)
	AssertEqual(")", SubStr(Script, -1))
	return JsonParse(SubStr(Script, StrLen(Prefix) + 1, -1))
}

; A PNG's eight signature bytes, then Tail.
_TKWH_Png(Tail := "") {
	Bytes := Buffer(8 + StrLen(Tail))
	NumPut("UInt", 0x474E5089, "UInt", 0x0A1A0A0D, Bytes)
	loop parse Tail
		NumPut("UChar", Ord(A_LoopField), Bytes, 7 + A_Index)
	return Bytes
}

_TKWH_WriteBytes(Path, Bytes) {
	Handle := FileOpen(Path, "w")
	Handle.RawWrite(Bytes, Bytes.Size)
	Handle.Close()
}

_TKWH_Base64(Path) => CryptoBase64Encode(FileRead(Path, "RAW"))

_TKWH_Count(Pattern) {
	Count := 0
	loop files Pattern
		Count += 1
	return Count
}
