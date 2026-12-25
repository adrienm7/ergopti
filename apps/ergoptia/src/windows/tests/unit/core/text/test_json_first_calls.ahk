; tests/unit/core/text/test_json_first_calls.ahk

; ==============================================================================
; MODULE: JSON First Calls
; DESCRIPTION:
; What the JSON codec counts and knows in a process that has read nothing yet, and
; what a refusal says of the function that met it, which a crash report shows.
; ==============================================================================

#Requires AutoHotkey v2.0

_JsFc_FreshProcess() {
	global _DriverDir, TEST_NATIVE_SETTLE_TIMEOUT_MS
	Path := A_Temp . "\json_fresh_process_" . ProcessExist() . "_" . A_TickCount . ".txt"
	Run('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\core\json_fresh_process_body.ahk" "' . Path . '"', , "Hide", &ChildPid)
	try {
		if ProcessWaitClose(ChildPid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
			throw Error("The JSON child did not end within its bound.")
		AssertEqual("first: containers=0 document_passes=0 document_units=0 string_units=0 `n"
			. "known 1: 0`nknown 2: 0`nknown 3: 0`n"
			. "then: containers=2 document_passes=1 document_units=18 string_units=5 `n"
			. "read: 1xyz`n", FileExist(Path) ? FileRead(Path, "UTF-8") : "no report")
	} finally {
		if ProcessExist(ChildPid)
			ProcessClose(ChildPid)
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("json accounting: a process that read nothing has counted nothing and knows no root", _JsFc_FreshProcess)

_JsFc_RefusalOwner() {
	for Row in [["[1 2]", "_JsonParseArray"], ['{"a"}', "_JsonParseObject"], ["tru", "_JsonParseBool"], ["1 2", "JsonParse"],
		["", "_JsonParseValue"], ['"a', "_JsonParseString"]] {
		try JsonParse(Row[1])
		catch as Err {
			AssertEqual(Row[2], Err.What, "the function that met the fault of " . Row[1])
			continue
		}
		throw Error("accepted: " . Row[1])
	}
	try JsonObjectMemberSpans('{"a":{}}', ["b"])
	catch as Err {
		AssertEqual("JSON object has no selected member.", Err.Message)
		AssertEqual("b", Err.Extra, "the key is named")
		AssertEqual("JsonObjectMemberSpans", Err.What)
	}
}
Test("json refusals: an error names the function that met the fault", _JsFc_RefusalOwner)
