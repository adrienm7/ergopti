; tests/unit/apps/test_app_picker_descriptions.ahk

; ==============================================================================
; MODULE: App Picker File Descriptions (Windows)
; DESCRIPTION:
; What apps/engine/picker.ahk answers for an executable whose version resource
; is there but lacks one of its parts, on damaged copies of a real one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

; The offset of a UTF-16 key of the version resource in Bytes, 0 when absent.
_APV_Find(Bytes, Key) {
	loop (Bytes.Size - 2 * StrLen(Key)) // 2 {
		Start := (A_Index - 1) * 2
		if NumGet(Bytes, Start, "UShort") == Ord(Key) && StrGet(Bytes.Ptr + Start, StrLen(Key), "UTF-16") == Key
			return Start
	}
	return 0
}

; @param Key {String} The key whose block is damaged.
; @param Damage {Func} (Bytes, Offset of the key) => changes the block.
_APV_Reads(Key, Damage, Expected) {
	Path := TestLongTemp() . "\ergopti_apv_" . A_ScriptHwnd . "_" . A_TickCount . ".exe"
	Bytes := FileRead(A_AhkPath, "RAW")
	Offset := _APV_Find(Bytes, Key)
	AssertTrue(Offset > 0, "the executable has a " . Key)
	Damage.Call(Bytes, Offset)
	try {
		File := FileOpen(Path, "w")
		File.RawWrite(Bytes, Bytes.Size)
		File.Close()
		AssertEqual(Expected, AppPicker_FileDescription(Path))
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
_APV_Rename(Bytes, Offset) => NumPut("UShort", Ord("X"), Bytes, Offset)
; A block starts with its length, then the length of its value, then its type.
_APV_ValueLength(Length, Bytes, Offset) => NumPut("UShort", Length, Bytes, Offset - 4)

Test("app picker descriptions: a resource without a language has no description (bundled-apps)",
	_APV_Reads.Bind("Translation", _APV_Rename, ""))
Test("app picker descriptions: a language cut in half has no description (bundled-apps)",
	_APV_Reads.Bind("Translation", _APV_ValueLength.Bind(2), ""))
Test("app picker descriptions: a resource without a description has none (bundled-apps)",
	_APV_Reads.Bind("FileDescription", _APV_Rename, ""))
Test("app picker descriptions: an empty description is none (bundled-apps)",
	_APV_Reads.Bind("FileDescription", _APV_ValueLength.Bind(0), ""))

_APV_Whole() {
	Description := AppPicker_FileDescription(A_AhkPath)
	AssertTrue(StrLen(Description) > 1)
	_APV_Reads("FileDescription", (*) => 0, Description)
}
Test("app picker descriptions: an untouched copy says the same (bundled-apps)", _APV_Whole)
