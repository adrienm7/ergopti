; tests/unit/shortcuts/engine/test_program_provider_edges.ahk

; ==============================================================================
; MODULE: Program Provider Edge Tests
; DESCRIPTION:
; Answers that look complete but are not: a fresh interpreter receipt with no
; token, a stale capture, look-alike tables, hidden or cut text, and the bound
; on the folders searched for an interpreter.
; ==============================================================================

#Requires AutoHotkey v2.0

_PPE_Test(Name, Body) {
	Test("program provider edges: " . Name . " (program-provider-edges)", Body)
}

; A token of "0" once matched the number a missing key was read as.
_PPE_FreshWithoutToken() {
	World := _PPS_World(["b.py"])
	World.Items[World.Tool]["token"] := "0"
	World.Target := Map("executable", World.Tool, "token", "0")
	Key := World.Session.Discover()["choices"][1]["key"]
	Assert(World.Session.Resolve(Key, []) is String, "SETUP: a token of 0 is an ordinary token")
	Defaulted := Map("executable", World.Tool)
	Defaulted.Default := "0"
	for Answer in [Map("executable", World.Tool), Map("token", "0"), Defaulted] {
		World.Step := _PPS_AnswerPort.Bind("interpreter", Answer)
		AssertEqual(false, World.Session.Resolve(Key, []), "an incomplete fresh receipt, " . A_Index)
	}
}
_PPE_Test("a fresh interpreter receipt without its token is refused", _PPE_FreshWithoutToken)

_PPE_StaleCapture() {
	World := _PPS_World(["b.py"])
	Session := World.Session
	Assert(Session.Discover() is Map)
	Held := Session.Current
	AssertEqual(true, Session._Guard(Held), "SETUP: the current capture is admitted")
	AssertEqual(false, Session._Guard(Held.Clone()), "a copy is not the current list")
	Held["generation"] -= 1
	AssertEqual(false, Session._Guard(Held), "a capture from another generation")
	Before := World.Counts["route"] . "/" . World.Counts["identity"]
	Session._Guard(Held)
	AssertEqual(Before, World.Counts["route"] . "/" . World.Counts["identity"],
		"a stale capture is refused without asking any port")
}
_PPE_Test("only the current capture of the current generation is admitted", _PPE_StaleCapture)

_PPE_WithdrawnWhileDiscovering() {
	World := _PPS_World(["b.py"])
	Assert(World.Session.Discover() is Map)
	Seen := []
	World.Step := (Name, Count, Keep) => (Name == "interpreter" ? Seen.Push(World.Session.Current) : 0, "keep")
	Assert(World.Session.Discover() is Map)
	Assert(Seen.Length > 0, "SETUP: a port ran during the discovery")
	AssertEqual(0, Seen[1], "the previous list is withdrawn before any port is asked")
}
_PPE_Test("a new discovery withdraws the previous list first", _PPE_WithdrawnWhileDiscovering)

_PPE_UnknownKeyAsksNothing() {
	World := _PPS_World(["b.py"])
	Assert(World.Session.Discover() is Map)
	Before := World.Counts["route"] . "/" . World.Counts["identity"]
	for Key in ["9:9", 5]
		AssertEqual(false, World.Session.Resolve(Key, []))
	AssertEqual(Before, World.Counts["route"] . "/" . World.Counts["identity"],
		"an unknown choice touches no port")
}
_PPE_Test("an unknown choice is refused before any port is asked", _PPE_UnknownKeyAsksNothing)

; Answers the reads a table and an array are asked for, and is neither.
class _PPE_Lookalike {
	__New(Values) {
		this.Values := Values
	}
	Length => this.Values.Count
	Get(Key, Default := 0) => this.Values.Has(Key) ? this.Values[Key] : Default
	__Item[Key] => this.Values[Key]
	__Enum(Count) => this.Values.__Enum(Count)
}

_PPE_Lookalikes() {
	for Listed in [_PPE_Lookalike(Map("names", [], "truncated", 0)),
		Map("names", _PPE_Lookalike(Map()), "truncated", 0)] {
		World := _PPS_World(["b.py"])
		World.Listed := Listed
		AssertEqual(false, World.Session.Discover(), "look-alike " . A_Index)
	}
}
_PPE_Test("a listing that only looks like a table is refused", _PPE_Lookalikes)

_PPE_HiddenText() {
	Quoted := JsonParse('"a\u0000b"')
	AssertEqual(3, StrLen(Quoted), "SETUP: the text keeps its inner NUL")
	AssertEqual(false, ProgramProviderRawStrings('"' . Quoted . '"'), "a string holding a NUL")
	Good := _PPM_Catalogue(_PPM_Provider())
	for Shadow in ['"mode":"\ud800",', '"mode":"a\u0000",']
		AssertEqual(false, ProgramProviderCatalogue(StrReplace(Good, '"mode":', Shadow . '"mode":')),
			"an unclean value hidden behind a later duplicate, " . A_Index)
}
_PPE_Test("unclean text is refused even where a parser would drop it", _PPE_HiddenText)

_PPE_PathBound() {
	Native := ProgramProvidersNative((*) => "C:\absent", (*) => Folders)
	Folders := ""
	loop 128
		Folders .= "C:\ergopti-absent-folder\" . A_Index . ";"
	AssertEqual(false, Native.Interpreter(["absent-tool.exe"], "python"), "128 folders are searched")
	Folders .= "C:\ergopti-absent-folder\129;"
	AssertThrows(() => Native.Interpreter(["absent-tool.exe"], "python"), "one folder more is refused")
	AssertEqual(true, Native.Retire())
}
_PPE_Test("an interpreter is searched in a bounded PATH", _PPE_PathBound)
