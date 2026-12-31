; tests/unit/shortcuts/engine/test_program_provider_policy.ahk

; ==============================================================================
; MODULE: Program Provider Policy
; DESCRIPTION:
; The list of scripts and programs the action picker offers, and what one choice
; runs: only what Windows named, and nothing at all once the folder, the file or
; its interpreter is no longer the one the user saw.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

_PPOL_Catalogue() {
	return '{"version":1,"providers":[{"id":"python","mode":"script","extensions":["py"],"prefix":["-u"],"commands":{"ahk":["python3.exe"]}},'
		. '{"id":"native","mode":"executable","extensions":["exe"],"prefix":[],"commands":{"ahk":[]}}]}'
}

; A folder of three programs and one interpreter. Changes maps a port and the number
; of its call, « list 1 » or « identity C:\s\a.py 2 », to what happens then: its answer,
; or a function whose answer is given unless it answers "".
_PPOL_World(Changes := Map()) {
	World := Map("route", "C:\s\", "calls", Map(), "names", ["b.exe", "notes.txt", "a.py", "sub"], "truncated", false, "changes", Changes)
	World["identities"] := Map("C:\s", Map("kind", "directory", "token", "folder"),
		"C:\s\a.py", _PPOL_File("script", true, false), "C:\s\b.exe", _PPOL_File("program", false, true),
		"C:\s\notes.txt", _PPOL_File("notes", true, false), "C:\s\sub", Map("kind", "directory", "token", "sub"),
		"C:\python3.exe", _PPOL_File("tool", true, true))
	Answer(Key, Usual) {
		Count := World["calls"][Key] := World["calls"].Get(Key, 0) + 1
		if !World["changes"].Has(Key . " " . Count)
			return Usual
		Change := World["changes"][Key . " " . Count]
		if !HasMethod(Change, "Call")
			return Change
		Given := Change.Call(World)
		return Given is String && Given == "" ? Usual : Given
	}
	World["owner"] := ProgramProviderSession(_PPOL_Catalogue(), Map(
		"route", () => Answer("route", World["route"]),
		"identity", (Path) => Answer("identity " . Path, World["identities"].Get(Path, Map("kind", "missing", "token", "none"))),
		"interpreter", (*) => Answer("interpreter", Map("executable", "C:\python3.exe", "token", "tool")),
		"list", (*) => Answer("list", Map("names", World["names"], "truncated", World["truncated"])),
		"retire", (*) => true))
	return World
}
_PPOL_File(Token, Readable, Executable) => Map("kind", "file", "token", Token, "readable", Readable, "executable", Executable)
_PPOL_Moves(World) => (World["route"] := "C:\other", "")
_PPOL_Retires(World) => (World["owner"].Invalidate(), "")

; The labels a discovery offers, in order.
_PPOL_Labels(Packet) {
	Labels := []
	for Choice in Packet["choices"]
		Labels.Push(Choice["label"])
	return ArrayJoin(Labels, " ")
}





; ============================
; ============================
; ======= 2/ Discovery =======
; ============================
; ============================

_PPOL_NeedsPorts() {
	Ports := _PPOL_World()["owner"].Ports
	AssertThrows(() => ProgramProviderSession("[]", Ports), "a damaged catalogue opens no session")
	AssertThrows(() => ProgramProviderSession(_PPOL_Catalogue(), 0))
	for Name in ["route", "identity", "interpreter", "list", "retire"] {
		Missing := Ports.Clone()
		Missing.Delete(Name)
		AssertThrows(() => ProgramProviderSession(_PPOL_Catalogue(), Missing), "a session without a port")
	}
}
Test("program provider policy: a session needs its catalogue and every port (program-provider-policy)", _PPOL_NeedsPorts)

_PPOL_Offers() {
	World := _PPOL_World(), Packet := World["owner"].Discover()
	AssertEqual("a.py b.exe", _PPOL_Labels(Packet), "programs are sorted; a folder and a text file are none")
	AssertFalse(Packet["truncated"])
	World := _PPOL_World(Map("interpreter 1", 0)), Packet := World["owner"].Discover()
	AssertEqual("b.exe", _PPOL_Labels(Packet), "no interpreter, no script")
	AssertFalse(Packet["providers"][1]["available"], "and the page is told")
	AssertTrue(Packet["providers"][2]["available"])
	World := _PPOL_World(), World["identities"]["C:\s\a.py"]["readable"] := false
	AssertEqual("b.exe", _PPOL_Labels(World["owner"].Discover()), "a script nobody may read is not offered")
	World := _PPOL_World(), World["identities"]["C:\s\b.exe"]["executable"] := false
	AssertEqual("a.py", _PPOL_Labels(World["owner"].Discover()), "nor a program nobody may run")
	World := _PPOL_World(), World["names"].Push("tool"), World["identities"]["C:\s\tool"] := _PPOL_File("tool", false, true)
	AssertEqual("a.py b.exe tool", _PPOL_Labels(World["owner"].Discover()), "a program needs no extension of the catalogue")
	World := _PPOL_World(), World["identities"].Delete("C:\s")
	AssertEqual(0, World["owner"].Discover()["choices"].Length, "a folder not made yet is an empty one")
	World := _PPOL_World(), World["names"] := []
	loop ProgramProviderSession.MAX_CHOICES + 1 {
		World["names"].Push(A_Index . ".exe")
		World["identities"]["C:\s\" . A_Index . ".exe"] := _PPOL_File("p" . A_Index, false, true)
	}
	Packet := World["owner"].Discover()
	AssertEqual(ProgramProviderSession.MAX_CHOICES, Packet["choices"].Length)
	AssertTrue(Packet["truncated"], "a list cut short is said to be")
}
Test("program provider policy: only what can run is offered, in order (program-provider-policy)", _PPOL_Offers)

; Anything Windows answers that is not a whole, unchanged fact gives no list at all.
_PPOL_RefusedDiscovery() {
	Tool := (Path, Token) => Map("executable", Path, "token", Token)
	Many := []
	loop ProgramProviderSession.MAX_SCAN + 1
		Many.Push(A_Index . ".py")
	Rows := [["route 1", "relative"], ["route 1", 7], ["interpreter 1", Tool("python3.exe", "tool")], ["interpreter 1", Tool("C:\python3.exe", 5)],
		["interpreter 1", "python"], ["identity C:\python3.exe 1", 0], ["identity C:\python3.exe 1", Map("kind", "directory", "token", "tool")],
		["identity C:\python3.exe 1", _PPOL_File("tool", true, false)], ["identity C:\python3.exe 1", _PPOL_File("another", true, true)],
		["interpreter 1", _PPOL_Moves], ["interpreter 1", _PPOL_Retires], ["identity C:\s 1", 0], ["identity C:\s 1", Map("kind", "directory", "token", "")],
		["identity C:\s 1", Map("kind", "pipe", "token", "x")], ["identity C:\s 1", _PPOL_File("x", true, true)], ["identity C:\s 1", _PPOL_Moves],
		["identity C:\s 1", _PPOL_Retires], ["list 1", 0], ["list 1", Map("names", "a.py", "truncated", false)], ["list 1", Map("names", Many, "truncated", false)],
		["list 1", Map("names", [], "truncated", 2)], ["list 1", Map("names", [""], "truncated", false)], ["list 1", Map("names", [".."], "truncated", false)],
		["list 1", Map("names", ["x\a.py"], "truncated", false)], ["list 1", Map("names", [Chr(0xD800)], "truncated", false)],
		["identity C:\s\a.py 1", 0], ["identity C:\s\a.py 1", _PPOL_File("script", 2, false)], ["identity C:\s\a.py 1", _PPOL_File("script", true, "no")],
		["list 1", _PPOL_Moves], ["list 1", _PPOL_Retires], ["identity C:\s 2", Map("kind", "directory", "token", "replaced")], ["identity C:\s 2", _PPOL_Moves]]
	for Row in Rows {
		World := _PPOL_World(Map(Row[1], Row[2]))
		AssertFalse(World["owner"].Discover(), "row " . A_Index . ", " . Row[1])
		AssertFalse(IsObject(World["owner"].Current), "row " . A_Index . ": nothing may be chosen")
		World["changes"] := Map(), World["route"] := "C:\s\"
		AssertTrue(World["owner"].Discover() is Map, "row " . A_Index . ": the next opening lists again")
	}
}
Test("program provider policy: a doubtful answer of Windows lists nothing (program-provider-policy)", _PPOL_RefusedDiscovery)

_PPOL_Busy() {
	Seen := []
	Again(World) {
		Seen.Push(World["owner"].Discover(), World["owner"].Resolve("1:1", []))
		return ""
	}
	World := _PPOL_World(Map("list 1", Again))
	AssertEqual("a.py b.exe", _PPOL_Labels(World["owner"].Discover()))
	AssertEqual("0 0", Seen[1] . " " . Seen[2], "a second request waits for the end of the first")
}
Test("program provider policy: one request at a time (program-provider-policy)", _PPOL_Busy)





; =============================
; =============================
; ======= 3/ One choice =======
; =============================
; =============================

_PPOL_Choose(Label, Arguments, Change := 0) {
	World := _PPOL_World(), Owner := World["owner"]
	for Choice in Owner.Discover()["choices"]
		if Choice["label"] == Label
			Key := Choice["key"]
	World["calls"] := Map()
	if Change is Array
		World["changes"] := Map(Change*)
	return Owner.Resolve(Key, Arguments)
}

_PPOL_Runs() {
	Parsed := ProgramParameterParse(_PPOL_Choose("b.exe", ["-x"]))
	AssertEqual("C:\s\b.exe -x", Parsed["executable"] . " " . ArrayJoin(Parsed["arguments"], " "), "a program runs itself")
	Parsed := ProgramParameterParse(_PPOL_Choose("a.py", ["-x"]))
	AssertEqual("C:\python3.exe -u C:\s\a.py -x", Parsed["executable"] . " " . ArrayJoin(Parsed["arguments"], " "), "a script runs in its interpreter")
	Huge := Format("{:" . (ProgramProviderSession.MAX_ARGUMENT_BYTES + 1) . "}", "")
	for Arguments in [[5], [Chr(0xDC00)], [Chr(0xD800) . "a"], ["a" . Chr(0xD800)], [Huge], "text"]
		AssertFalse(_PPOL_Choose("b.exe", Arguments), "arguments " . A_Index)
	Owner := _PPOL_World()["owner"]
	AssertFalse(Owner.Resolve("1:1", []), "nothing was listed")
	Owner.Discover()
	AssertFalse(Owner.Resolve("1:9", []), "nor was this choice")
	AssertFalse(Owner.Resolve(1, []))
}
Test("program provider policy: a choice runs its own file with the exact arguments (program-provider-policy)", _PPOL_Runs)

; What was chosen is looked at again before it is stored: a change refuses the choice.
_PPOL_ChangedMeanwhile() {
	Unreadable := _PPOL_File("script", false, false), Gone := Map("kind", "missing", "token", "none")
	Rows := [["b.exe", "route 1", "C:\other"], ["b.exe", "identity C:\s 1", Map("kind", "directory", "token", "replaced")],
		["b.exe", "identity C:\s\b.exe 1", Gone], ["b.exe", "identity C:\s\b.exe 1", _PPOL_File("program", true, false)],
		["b.exe", "identity C:\s\b.exe 2", _PPOL_File("replaced", true, true)], ["b.exe", "identity C:\s\b.exe 2", _PPOL_Moves],
		["a.py", "identity C:\s\a.py 1", Unreadable], ["a.py", "identity C:\s\a.py 2", Unreadable],
		["a.py", "identity C:\python3.exe 1", Gone], ["a.py", "identity C:\python3.exe 1", _PPOL_File("replaced", true, true)],
		["a.py", "identity C:\python3.exe 2", Gone], ["a.py", "identity C:\python3.exe 2", _PPOL_File("tool", true, false)],
		["a.py", "interpreter 1", 0], ["a.py", "interpreter 1", Map("executable", "C:\python4.exe", "token", "tool")]]
	for Row in Rows
		AssertFalse(_PPOL_Choose(Row[1], [], [Row[2], Row[3]]), "row " . A_Index . ", " . Row[2])
}
Test("program provider policy: a file changed since the list is not run (program-provider-policy)", _PPOL_ChangedMeanwhile)





; ==========================================
; ==========================================
; ======= 4/ Catalogue and page text =======
; ==========================================
; ==========================================

_PPOL_Descriptions() {
	AssertEqual(2, ProgramProviderCatalogue(_PPOL_Catalogue()).Length, "control: the catalogue reads")
	for Row in [["{", "["], ['"version":1', '"version":2'], ['"version":1', '"version":"1"'], ['"id":"python"', '"id":"Python"'], ['"id":"python"', '"id":"native"'],
		['"mode":"script"', '"mode":"shell"'], ['["python3.exe"]', "[]"], ['["python3.exe"]', '"python3.exe"'], ['"python3.exe"', '"C:\\python3.exe"'],
		['"-u"', "5"], ['["py"]', '["PY"]'], ['["py"]', '["exe"]'], ['["py"]', '["py","py"]'], ['"python3.exe"', '"python\ud800"'], ['"commands":{"ahk":["python3.exe"]}', '"commands":[]']] {
		Changed := StrReplace(_PPOL_Catalogue(), Row[1], Row[2], true, , 1)
		Assert(Changed !== _PPOL_Catalogue(), "setup: row " . A_Index)
		AssertFalse(ProgramProviderCatalogue(Changed), Row[2] . " for " . Row[1])
	}
	AssertFalse(ProgramProviderCatalogue(5))
	AssertFalse(ProgramProviderRawStrings('{"open'), "a string that never ends")
	AssertFalse(ProgramProviderCatalogue(_PPOL_Catalogue() . Format("{:" . ProgramProviderSession.MAX_CATALOGUE_BYTES . "}", "")))
	Elsewhere := StrReplace(_PPOL_Catalogue(), '{"ahk":["python3.exe"]}', '{"linux":["python3"]}')
	AssertEqual("native", ProgramProviderCatalogue(Elsewhere)[1]["id"], "what only another system runs is not offered here")
}
Test("program provider policy: a damaged catalogue is refused whole (program-provider-policy)", _PPOL_Descriptions)

_PPOL_WholeTexts() {
	for Text in ["", "été", Chr(0x1F600), "a" . Chr(0x1F600) . "b"]
		AssertTrue(ProgramProviderClean(Text), "text " . A_Index)
	High := Chr(0xD800), Low := Chr(0xDC00)
	for Text in [5, High, "a" . High, High . "a", High . High, Low, Low . High]
		AssertFalse(ProgramProviderClean(Text), "half a character, text " . A_Index)
}
Test("program provider policy: a text with half a character is refused (program-provider-policy)", _PPOL_WholeTexts)

_PPOL_PageMessages() {
	AssertEqual("1:2", ProgramProviderMessage('{"providerKey":"1:2","programArguments":["a"]}')["key"])
	for Message in [5, '{"providerKey":"1:2"}', '{"programArguments":[]}', "not json", '{"providerKey":12,"programArguments":[]}',
		'{"providerKey":"1:2","programArguments":"a"}', Chr(0xD800)]
		AssertFalse(ProgramProviderMessage(Message), "message " . A_Index)
}
Test("program provider policy: a page message without its key or arguments is refused (program-provider-policy)", _PPOL_PageMessages)
