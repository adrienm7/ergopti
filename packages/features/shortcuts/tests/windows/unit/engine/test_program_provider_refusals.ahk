; tests/unit/shortcuts/engine/test_program_provider_refusals.ahk

; ==============================================================================
; MODULE: Program Provider Refusal Tests
; DESCRIPTION:
; A refused receipt answers false, and nothing else, at the step that reads it:
; the callers above would also absorb a raise or a truthy answer, so each step is
; asked directly. The ports are the session tests' stand-ins.
; ==============================================================================

#Requires AutoHotkey v2.0

_PPF_Test(Name, Body) {
	Test("program provider refusals: " . Name . " (program-provider-refusals)", Body)
}

_PPF_Identity() {
	World := _PPS_World(["a.exe"])
	for Label, Receipt in Map(
		"no token", Map("kind", "file", "readable", 1, "executable", 1),
		"an empty token", Map("kind", "file", "token", "", "readable", 1, "executable", 1),
		"an unknown kind", Map("kind", "socket", "token", "t"),
		"rights that are no flags", _PPS_File("t", 2, 1)) {
		World.Items["C:\w\a.exe"] := Receipt
		AssertEqual(false, World.Session._Identity("C:\w\a.exe"), Label)
	}
}
_PPF_Test("a receipt that cannot be trusted identifies nothing", _PPF_Identity)

_PPF_UnreadableFolder() {
	World := _PPS_World(["a.exe"])
	World.Items["C:\w"] := Map()
	AssertEqual(false, World.Session._Discover())
}
_PPF_Test("a folder that cannot be identified ends the discovery", _PPF_UnreadableFolder)

_PPF_UnreadableFile() {
	World := _PPS_World(["a.exe"])
	World.Items["C:\w\a.exe"] := Map()
	AssertEqual(false, World.Session._Discover())
}
_PPF_Test("a listed file that cannot be identified ends the discovery", _PPF_UnreadableFile)
