; tests/fixtures/platform_child_app_identity.ahk

; ==============================================================================
; MODULE: Application Identity Fixture
; DESCRIPTION:
; Loads platform/system/app_identity.ahk over a recorder for shell32, so the
; process identity is never changed.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\app_identity.ahk

global Answer := 0

DllCall(Name, A*) {
	global Answer
	Out("set " . Name . " " . A[1] . " " . A[2] . " " . A[3])
	return Answer
}
Set() {
	global Answer
	Out(AppIdentity_SetProcess("fr.example.child"))
	Answer := 5
	Saved := []
	try AppIdentity_SetProcess("fr.example.child")
	catch OSError
		Saved.Push("OSError")
	for Line in Saved
		Out(Line)
}

ChildMain(Map("set", Set))
