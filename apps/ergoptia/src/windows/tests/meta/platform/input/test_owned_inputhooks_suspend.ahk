; tests/meta/platform/input/test_owned_inputhooks_suspend.ahk
#Requires AutoHotkey v2.0

_OIH_SpaceOwnerReleaseStopsCaptureBeforeNextKey() {
	Body := _DriverFuncBody("SpaceTapHold")
	Assert(!InStr(Body, "InputHook(") and !InStr(Body, "ih.Wait()"),
		"Space must not swallow a chord into a delayed capture window")
}
Test("lifecycle: Space has no suppressing capture after immediate ownership", _OIH_SpaceOwnerReleaseStopsCaptureBeforeNextKey)
