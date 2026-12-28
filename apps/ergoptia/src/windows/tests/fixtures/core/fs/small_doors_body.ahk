; tests/fixtures/core/fs/small_doors_body.ahk

; ==============================================================================
; MODULE: The Smallest Doors To Windows
; DESCRIPTION:
; Calls every adapter that holds a few native calls over a stand-in of DllCall, the
; checks of a file system's owner, the refused writes of a session and the scripts
; of a page. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\references.ahk
#Include ..\stand_ins\stories.ahk

; What each function answers when nothing says otherwise.
global Usual := Map("GetWindowThreadProcessId", 22, "SHParseDisplayName", 0, "BCryptGenRandom", 0)
DllCall(Name, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	Short := Name is Integer ? "at " . Name : RegExReplace(Name, ".*\\"), Given := RegExReplace(Name, "\\[^\\]*$")
	for Part in Parts
		Given .= "," . (Part is Buffer ? "<" . Part.Size . ">" : Part is VarRef ? "&" : Part)
	; The error number Windows left, for the doors that tell it.
	A_LastError := 5
	Answer := Story.Ask(Short, Usual.Get(Short, 1), Given)
	if Short == "GetWindowThreadProcessId" && Parts.Length >= 4
		Place := Parts[4], %Place% := 33
	if Short == "SHParseDisplayName"
		Place := Parts[6], %Place% := 44
	if Short == "SHGetPathFromIDListW"
		StrPut("C:\chosen", Parts[4], "UTF-16")
	if Short == "BCryptGenRandom"
		loop Parts[4].Size
			NumPut("UChar", A_Index * 7, Parts[4], A_Index - 1)
	return Answer
}
CallbackCreate(Function, Options, Count) => Story.Ask("callback", 77, Function.Name . "," . Options . "," . Count)
CallbackFree(Address) => Story.Ask("callback freed", 1, Address)
class SQLiteConst {
	static DLL := "sqlite3"
}
LoggerDebug(Owner, Text, Values*) => Story.Say("D<" . Owner . "," . Format(Text, Values*) . ">")
LoggerError.DefineProp("Call", {call: (Self, Owner, Text, Values*) => Story.Say("E<" . Owner . "," . Format(Text, Values*) . ">")})
#Include ..\..\..\..\core\fs\adapters\drive_type.ahk
#Include ..\..\..\..\core\fs\adapters\ports.ahk
#Include ..\..\..\..\core\fs\adapters\sqlite_native.ahk
#Include ..\..\..\..\core\lifecycle\driver_control.ahk
#Include ..\..\..\..\core\text\engine\toml\refusals.ahk
#Include ..\..\..\..\core\ui\adapters\native_folder_picker.ahk
#Include ..\..\..\..\core\ui\adapters\native_number.ahk
#Include ..\..\..\..\core\ui\adapters\native_text.ahk
#Include ..\..\..\..\core\ui\engine\webview\script.ahk

Shown(Value) => IsObject(Value) ? Type(Value) : Value == "" ? "-" : Value
; The answer of a door, then the same with each of its calls answering 0 or raising.
Door(Label, Work, Kinds := [0, "raise"]) => Story.Each(Label, () => Shown(Work()), , , Kinds)

; Files and the database.
Door("drive", () => FSDriveType("D:\")), Door("drive of nothing", () => FSDriveType("")), Door("drive of a number", () => FSDriveType(5))
Door("bytes of a column", () => SQLiteNativeColumnBytes(99, 7, 3)), Door("whole statement", () => SQLiteNativeIsComplete(8), [0, "raise", -1])

; The message and the token of a local command.
Door("message", () => DriverControl_RegisterMessage("name")), Door("message without a name", () => DriverControl_RegisterMessage("")), Door("message of a number", () => DriverControl_RegisterMessage(5))
Door("token", () => DriverControl_RandomHex(6), [1, "raise"])
for Digits in [0, -2, 1, 3, 2, 2.0, "2"]
	Door("token of " . Digits . " " . Type(Digits), DriverControl_RandomHex.Bind(Digits), [])

; The folder dialog of Windows.
P := _Ui_FolderNative
Door("start", () => P.InitCom()), Door("end", () => P.ReleaseCom()), Door("process", () => P.ProcessId()), Door("thread", () => P.ThreadId()), Door("exists", () => P.ExistsWindow(5)), Door("exists for none", () => P.ExistsWindow(0))
Door("claim", () => P.ClaimWindow(5, 6)), Story.One("claim of a free window", () => P.ClaimWindow(5, 6), Map("GetPropW1", 0)), Story.One("claim refused", () => P.ClaimWindow(5, 6), Map("GetPropW1", 0, "SetPropW1", 0)), Story.One("claim answered less than 0", () => P.ClaimWindow(5, 6), Map("GetPropW1", 0, "SetPropW1", -1))
Door("owns", () => P.OwnsWindow(5, 1)), Door("owns another", () => P.OwnsWindow(5, 6))
Door("matches", () => P.MatchesWindow(5, 33, 22)), Door("matches another process", () => P.MatchesWindow(5, 34, 22)), Door("matches another thread", () => P.MatchesWindow(5, 33, 23)), Door("matches none", () => P.MatchesWindow(0, 33, 22))
Door("root", () => (Answer := P.ParseRoot("C:\", &Found), Answer . " " . Found)), Door("root freed", () => P.FreePidl(44)), Door("callback", () => P.MakeCallback(Door)), Door("callback freed", () => P.FreeCallback(77))
Door("browse", () => P.Browse(Buffer(8))), Door("caption", () => P.SetCaption(5, "title"), [0, "raise", -1]), Door("first folder", () => P.SetInitial(5, "C:\x")), Door("close", () => P.Close(5), [0, "raise", -1]), Door("path", () => P.PathFromPidl(44))

; Numbers and texts, by address.
for Value in [5, -5, 1.5, "1.5", "", 5.0, []]
	Door("finite " . A_Index, NativeNumberIsFinite.Bind(Value))
Door("run without", () => NativeTextSpanExcluding(100, Buffer(4))), Door("run within", () => NativeTextSpanIncluding(100, Buffer(4))), Door("bounded length", () => NativeTextBoundedLength(100, 9))
for Length in [-1, 0, 1, 2]
	Door("well formed of " . Length, NativeTextIsWellFormedUtf16.Bind(100, Length), [0, "raise", -1]), Door("bytes of " . Length, NativeTextUtf8Length.Bind(100, Length))

; Who offers the file system, whole or by halves.
Owner(Names) {
	Offered := Map()
	for Name in Names
		Offered[Name] := Door
	return Offered
}
Joined(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index > 1 ? "," : "") . Item
	return "[" . Text . "]"
}
Needed() => FILE_SYSTEM_PORT_CONTRACT.Clone()
All(But := "") {
	Names := Needed()
	for , Contract in FILE_SYSTEM_PORT_CAPABILITIES
		for Name in Contract
			Name == But ? 0 : Names.Push(Name)
	return Names
}
Story.One("owner of the needed", () => Joined(FSPortsCheckOwner(Owner(Needed())))), Story.One("owner of all", () => Joined(FSPortsCheckOwner(Owner(All())))), Story.One("owner that is none", () => FSPortsCheckOwner(0)), Story.One("owner of nothing", () => FSPortsCheckOwner(Map()))
Story.One("needs of an owner", () => (Given := Owner(Needed()), FSPortsCheck(Given) == Given)), Story.One("needs of none", () => FSPortsCheck([])), Story.One("capabilities of none", () => FSPortsCheckCapabilities([])), Story.One("capabilities of nothing", () => Joined(FSPortsCheckCapabilities(Map())))
Story.One("owner whose method is a word", () => (Given := Owner(Needed()), Given[Needed()[1]] := "x", FSPortsCheckOwner(Given)))
Story.One("owner without two methods", () => (Given := Owner(Needed()), Given.Delete(Needed()[1]), Given.Delete(Needed()[2]), FSPortsCheckOwner(Given)))
for Name, Contract in FILE_SYSTEM_PORT_CAPABILITIES
	Story.One("owner by halves of " . Name, ((Left) => Joined(FSPortsCheckOwner(Owner(All(Left))))).Bind(Contract[1]))

; The files this session must not write.
Refusals(Paths*) {
	Text := ""
	for Path in Paths
		Text .= (A_Index > 1 ? " " : "") . Shown(TOML_WriteRefusal(Path)) . "/" . Shown(_TOML_SessionHasPartialPublication(Path))
	return Text
}
Started(Work) => (_TOML_WriteRefusals().Clear(), Work(), Refusals("C:/A.toml", "c:\a.TOML", "C:\b.toml"))
Partial(Path := "C:\a.toml", Receipt := {renamed: true, durable: false}) => _TOML_RecordPartialPublication(Path, Receipt)
Story.One("refusals at first", () => Started(() => 0)), Story.One("refused", () => Started(() => TOML_RefuseWrites("C:\A.toml", "newer"))), Story.One("refused twice", () => Started(() => (TOML_RefuseWrites("C:\A.toml", "newer"), TOML_RefuseWrites("c:/a.toml", "older"))))
Story.One("half published", () => Started(Partial)), Story.One("half published, then refused", () => Started(() => (Partial(), TOML_RefuseWrites("C:\a.toml", "newer")))), Story.One("refused, then half published", () => Started(() => (TOML_RefuseWrites("C:\a.toml", "newer"), Partial())))
Story.One("refused by an object without a part", () => Started(() => _TOML_WriteRefusals()["c:\a.toml"] := {reason: "why"})), Story.One("refused by an object of no part", () => Started(() => _TOML_WriteRefusals()["c:\a.toml"] := {reason: "why", partial: false}))
Story.One("refused again after an object of no part", () => Started(() => (_TOML_WriteRefusals()["c:\a.toml"] := {reason: "why", partial: false}, TOML_RefuseWrites("C:\a.toml", "newer"), _TOML_WriteRefusals()["c:\a.toml"] is String ? 0 : _TOML_WriteRefusals()["c:\a.toml"].reason .= " kept")))
Story.One("refused again after an object without a part", () => Started(() => (_TOML_WriteRefusals()["c:\a.toml"] := {reason: "why"}, TOML_RefuseWrites("C:\a.toml", "newer"), _TOML_WriteRefusals()["c:\a.toml"] is String ? 0 : _TOML_WriteRefusals()["c:\a.toml"].reason .= " kept")))
for Row in [["", "why"], ["a", ""], [5, "why"], ["a", 5]]
	Story.One("refused of <" . Row[1] . "> <" . Row[2] . ">", TOML_RefuseWrites.Bind(Row*))
for Receipt in [0, {renamed: false, durable: false}, {renamed: true, durable: true}, {renamed: false, durable: true}]
	Story.One("half published by receipt " . A_Index, ((R) => Partial("x", R)).Bind(Receipt))
Story.One("half published nowhere", () => _TOML_SessionHasPartialPublication("") . _TOML_SessionHasPartialPublication(5))

; A script given to a page, and what comes of it.
class Promise {
	__New(Succeeds, Outcome) => (this.Succeeds := Succeeds, this.Outcome := Outcome)
	onSettled(Good, Bad) => (Story.Ask("watched", 1), this.Succeeds == "never" ? 0 : this.Succeeds ? Good(this.Outcome) : Bad(this.Outcome))
}
class PageOf {
	__New(Succeeds, Outcome) => (this.Succeeds := Succeeds, this.Outcome := Outcome)
	ExecuteScriptAsync(Script) => (Story.Ask("script", 1, Script), Promise(this.Succeeds, this.Outcome))
}
Settled(Given*) => Story.Ask("settled", 1, Joined(Given))
Script(Succeeds, Outcome, Rest*) => WebView_RunScriptAsync(PageOf(Succeeds, Outcome), "a()", "context", Rest*)
for Name, Row in Map("well", [1, '"x"'], "well with a number", [1, 5], "badly", [0, Error("why")], "badly for Windows", [0, OSError(5)], "badly with a text", [0, '"x"'], "never", ["never", 0]) {
	Story.Each("script ended " . Name, ((R) => Script(R*)).Bind(Row)), Story.Each("script ended " . Name . ", told", ((R) => Script(R[1], R[2], Settled)).Bind(Row)), Story.Each("script ended " . Name . ", told its result", ((R) => Script(R[1], R[2], Settled, true)).Bind(Row))
}
for Row in [["x"], [1], [0.0], [""], [0, true], [Settled, false], [0, false]]
	Story.One("script with callback " . A_Index, ((R) => Script(1, "x", R*)).Bind(Row))
ExitApp(0)
