; tests/fixtures/platform_child_probes.ahk

; ==============================================================================
; MODULE: Diagnostics Probe Fixture
; DESCRIPTION:
; Loads the diagnostics probes alone over a registry that may hold a proxy script
; and processor counters Windows refuses.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\diagnostics\ui\healthcheck\probes.ahk

global Known := true, Refused := ""

RegRead(Key, Name) {
	Out("read " . Key . " " . Name)
	if !Known
		throw OSError(2, "RegRead")
	return "  http://pac/x.pac "
}
DllCall(Name, *) {
	A_LastError := 5
	return Name != Refused
}

Script() {
	global Known
	Out("<" . _HC_PacUrl() . ">")
	Known := false
	Out("<" . _HC_PacUrl() . ">")
}
Counters() {
	global Refused
	for Name in ["GetSystemTimes", "GetProcessTimes"] {
		Refused := Name
		try _HC_CpuTimes()
		catch OSError as Err
			Out(Err.What . " " . Err.Extra . " " . Err.Number)
	}
}

ChildMain(Map("script", Script, "counters", Counters))
