; tests/unit/core/ui/pages/test_terminal_preview_steps.ahk

; ==============================================================================
; MODULE: The Preview Of A Terminal Output
; DESCRIPTION:
; One text planned by the native side, and every field of its answer judged before the
; plan is believed (terminal_preview_body.ahk). A line is what is given, then the calls
; in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class previewPiece {
	static Planned := "{cohort_complete=0 delivery_enabled=0 dispatchable=0 owner=7 plan_id=11 planner_status=1 sequence=9 token=8 unit_count=4 units=[{key_up=0 kind=1 repeat=0 utf16=97}{key_up=1 kind=1 repeat=0 utf16=97}{key_up=0 kind=1 repeat=0 utf16=98}{key_up=1 kind=1 repeat=0 utf16=98}]}"
	static Shape := "raised ValueError The terminal output preview ABI is invalid."
	static Guard := "raised ValueError The terminal output preview ownership or guard is invalid."
	static Recipe := "raised ValueError The preview differs from its canonical UTF-16 recipe."
	static TooLong := "raised ValueError The terminal output exceeds the owned neutral subset."
	static Checked := "require(0,Terminal output preview)"
	static Native := "ErgoptiNav_PreviewTerminalOutput<UInt64 UInt64 UInt64 UInt Ptr UInt Ptr Ptr UInt Int>"
}

; The text planned, by the native side or by a port.
_preview_Asked() {
	P := previewPiece
	return ["preview", P.Planned . " | peek(8,2,0) step(9,neutral) port(preview_terminal_output) export(ErgoptiNav_PreviewTerminalOutput) " . P.Native . " plan(7,8,9,2,ab,2,2048) " . P.Checked,
		"preview without peek1", "0 |",
		"preview without step1", 'raised MethodError This value of type "Integer" has no method named "Get". |',
		"preview without port1", P.Planned . " | export(ErgoptiNav_PreviewTerminalOutput) " . P.Native . " plan(7,8,9,2,ab,2,2048) " . P.Checked,
		"preview without export1", P.Planned . " | 0<UInt64 UInt64 UInt64 UInt Ptr UInt Ptr Ptr UInt Int> plan(7,8,9,2,ab,2,2048) " . P.Checked,
		"preview without plan1", P.Planned . " | " . P.Checked,
		"preview without require1", P.Planned . " |",
		"preview without peek1 raising", "raised Error no peek1 |",
		"preview without step1 raising", "raised Error no step1 |",
		"preview without port1 raising", "raised Error no port1 |",
		"preview without export1 raising", "raised Error no export1 |",
		"preview without plan1 raising", "raised Error no plan1 |",
		"preview without require1 raising", "raised Error no require1 |",
		"preview answered 1", P.Planned . " | require(1,Terminal output preview)",
		"preview answered 2", "0 |",
		"preview answered 3", P.Planned . " | require(3,Terminal output preview)",
		"preview answered 4", "0 |",
		"preview answered 5", P.Planned . " | require(5,Terminal output preview)",
		"preview answered 6", P.Planned . " | require(6,Terminal output preview)",
		"preview answered 7", P.Planned . " | require(7,Terminal output preview)",
		"preview answered 8", "0 |",
		"preview answered 9", P.Planned . " | require(9,Terminal output preview)",
		"preview answered text", "raised Error Terminal output preview returned a malformed ACK. |",
		"preview without port", P.Planned . " | peek(8,2,0) step(9,neutral) port(preview_terminal_output) export(ErgoptiNav_PreviewTerminalOutput) " . P.Native . " plan(7,8,9,2,ab,2,2048) " . P.Checked,
		"preview by a port", P.Planned . " | peek(8,2,Object) step(9,neutral) port(preview_terminal_output) plan(7,8,9,2,ab,2,2048) " . P.Checked,
		"preview by a port without peek1", "0 |",
		"preview by a port without step1", 'raised MethodError This value of type "Integer" has no method named "Get". |',
		"preview by a port without port1", P.Planned . " | export(ErgoptiNav_PreviewTerminalOutput) " . P.Native . " plan(7,8,9,2,ab,2,2048) " . P.Checked,
		"preview by a port without plan1", P.Planned . " | " . P.Checked,
		"preview by a port without require1", P.Planned . " |",
		"preview by a port without peek1 raising", "raised Error no peek1 |",
		"preview by a port without step1 raising", "raised Error no step1 |",
		"preview by a port without port1 raising", "raised Error no port1 |",
		"preview by a port without plan1 raising", "raised Error no plan1 |",
		"preview by a port without require1 raising", "raised Error no require1 |",
		"preview without output", P.TooLong . " | peek(8,2,0) step(9,neutral)",
		"preview of <> String", "{cohort_complete=0 delivery_enabled=0 dispatchable=0 owner=7 plan_id=11 planner_status=1 sequence=9 token=8 unit_count=0 units=[]} | peek(8,2,0) step(9,neutral) port(preview_terminal_output) export(ErgoptiNav_PreviewTerminalOutput) " . P.Native . " plan(7,8,9,2,,0,2048) " . P.Checked,
		"preview of <5> Integer", P.TooLong . " | peek(8,2,0) step(9,neutral)",
		"preview of <0> Integer", P.TooLong . " | peek(8,2,0) step(9,neutral)",
		"preview of 1024 letters", "71813 | " . P.Checked,
		"preview of 1025 letters", P.TooLong . " |"]
}

; One field of the answer is another.
_preview_Fields() {
	P := previewPiece
	return ["preview, other owner", P.Guard . " | " . P.Checked,
		"preview, other token", P.Guard . " | " . P.Checked,
		"preview, other sequence", P.Guard . " | " . P.Checked,
		"preview, other no plan", P.Guard . " | " . P.Checked,
		"preview, other plan", "{cohort_complete=0 delivery_enabled=0 dispatchable=0 owner=7 plan_id=1 planner_status=1 sequence=9 token=8 unit_count=4 units=[{key_up=0 kind=1 repeat=0 utf16=97}{key_up=1 kind=1 repeat=0 utf16=97}{key_up=0 kind=1 repeat=0 utf16=98}{key_up=1 kind=1 repeat=0 utf16=98}]} | " . P.Checked,
		"preview, other count", P.Guard . " | " . P.Checked,
		"preview, other reserve", P.Guard . " | " . P.Checked,
		"preview, other planner", P.Guard . " | " . P.Checked,
		"preview, other flag one", P.Guard . " | " . P.Checked,
		"preview, other flag two", P.Guard . " | " . P.Checked,
		"preview, other flag three", P.Guard . " | " . P.Checked,
		"preview, other flag four", P.Guard . " | " . P.Checked,
		"preview, other key of 0", P.Recipe . " | " . P.Checked,
		"preview, other scan of 0", P.Recipe . " | " . P.Checked,
		"preview, other letter of 0", P.Recipe . " | " . P.Checked,
		"preview, other kind of 0", P.Recipe . " | " . P.Checked,
		"preview, other direction of 0", P.Recipe . " | " . P.Checked,
		"preview, other first reserve of 0", P.Recipe . " | " . P.Checked,
		"preview, other second reserve of 0", P.Recipe . " | " . P.Checked,
		"preview, other key of 1", P.Recipe . " | " . P.Checked,
		"preview, other scan of 1", P.Recipe . " | " . P.Checked,
		"preview, other letter of 1", P.Recipe . " | " . P.Checked,
		"preview, other kind of 1", P.Recipe . " | " . P.Checked,
		"preview, other direction of 1", P.Recipe . " | " . P.Checked,
		"preview, other first reserve of 1", P.Recipe . " | " . P.Checked,
		"preview, other second reserve of 1", P.Recipe . " | " . P.Checked,
		"preview, other key of 2", P.Recipe . " | " . P.Checked,
		"preview, other scan of 2", P.Recipe . " | " . P.Checked,
		"preview, other letter of 2", P.Recipe . " | " . P.Checked,
		"preview, other kind of 2", P.Recipe . " | " . P.Checked,
		"preview, other direction of 2", P.Recipe . " | " . P.Checked,
		"preview, other first reserve of 2", P.Recipe . " | " . P.Checked,
		"preview, other second reserve of 2", P.Recipe . " | " . P.Checked,
		"preview, other key of 3", P.Recipe . " | " . P.Checked,
		"preview, other scan of 3", P.Recipe . " | " . P.Checked,
		"preview, other letter of 3", P.Recipe . " | " . P.Checked,
		"preview, other kind of 3", P.Recipe . " | " . P.Checked,
		"preview, other direction of 3", P.Recipe . " | " . P.Checked,
		"preview, other first reserve of 3", P.Recipe . " | " . P.Checked,
		"preview, other second reserve of 3", P.Recipe . " | " . P.Checked,
		"preview, other unit past the end", P.Planned . " | " . P.Checked,
		"preview, taken owner 0", P.Guard . " | " . P.Checked,
		"preview, taken token 0", P.Guard . " | " . P.Checked,
		"preview, taken sequence 0", P.Guard . " | " . P.Checked,
		"preview, taken owner 6", P.Guard . " | " . P.Checked,
		"preview, taken token 9", P.Guard . " | " . P.Checked,
		"preview, taken sequence 8", P.Guard . " | " . P.Checked,
		"preview, no owner", P.Guard . " | " . P.Checked,
		"preview, no token", P.Guard . " | " . P.Checked,
		"preview, no sequence", P.Guard . " | " . P.Checked]
}

; What is decoded.
_preview_Decoded() {
	P := previewPiece
	return ["decoded", P.Planned . " |",
		"decoded, head of 47", P.Shape . " |",
		"decoded, head of 49", P.Shape . " |",
		"decoded, units of 20479", P.Shape . " |",
		"decoded, units of 20481", P.Shape . " |",
		"decoded, text of 5", P.Shape . " |",
		"decoded, text of 7", P.Shape . " |",
		"decoded, no head", P.Shape . " |",
		"decoded, no units", P.Shape . " |",
		"decoded, no text", P.Shape . " |",
		"decoded, no taken", P.Shape . " |",
		"decoded, false head", P.Shape . " |",
		"decoded, false units", P.Shape . " |",
		"decoded, false text", P.Shape . " |",
		"decoded, length -1 Integer", P.Shape . " |",
		"decoded, length 1 Integer", P.Shape . " |",
		"decoded, length 3 Integer", P.Shape . " |",
		"decoded, length 2.0 Float", P.Shape . " |",
		"decoded, length 2 String", P.Shape . " |",
		"decoded, length below nothing", P.Shape . " |",
		"decoded, 1024 letters over", P.Shape . " |",
		"decoded, nothing taken", P.Guard . " |"]
}

_preview_All() {
	Expected := _preview_Asked()
	Expected.Push(_preview_Fields()*)
	Expected.Push(_preview_Decoded()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\terminal_preview_body.ahk"))
}
Test("terminal preview: a plan is believed only when each of its fields is the expected one (terminal-preview)", _preview_All)
