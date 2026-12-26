; tests/unit/layouts/test_layout_adapters_behaviour.ahk

; ==============================================================================
; MODULE: Layout Adapters, Recents And Picker Behaviour
; DESCRIPTION:
; The native edges around the layouts: the registry lookups of the layout
; switch and of the system layout status over a private registry key, the staged
; image writer over a temporary folder, the recent emulated layouts, and the
; exact page contract of the emulation picker with a recording window host.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_LAB_TempDir() {
	Dir := A_Temp . "\layout_adapters_" . A_TickCount . "_" . Random(1000, 9999) . "\"
	DirCreate(Dir)
	return Dir
}

_LAB_ErrorType(Fn) {
	try Fn()
	catch as Err
		return Type(Err)
	return ""
}

_LAB_Join(Items) {
	Out := ""
	for Item in Items
		Out .= (A_Index > 1 ? "," : "") . Item
	return Out
}

; Runs Body(Key) with the installed-layouts registry root on a private key that
; holds a standard layout, a custom one and one that names no file.
_LAB_WithLayouts(Body) {
	global KLS_LAYOUTS_KEY
	Previous := KLS_LAYOUTS_KEY
	Key := "HKCU\Software\LayoutAdaptersTest_" . A_TickCount . "_" . Random(1000, 9999)
	try {
		RegWrite("French", "REG_SZ", Key . "\0000040c", "Layout Text")
		RegWrite("KBDFR.DLL", "REG_SZ", Key . "\0000040c", "Layout File")
		RegWrite("Mine", "REG_SZ", Key . "\a000040c", "Layout Text")
		RegWrite("00C0", "REG_SZ", Key . "\a000040c", "Layout Id")
		RegWrite("KbdMine.dll", "REG_SZ", Key . "\a000040c", "Layout File")
		RegWrite("ime", "REG_SZ", Key . "\e0010411", "Ime File")
		KLS_LAYOUTS_KEY := Key
		Body.Call(Key)
	} finally {
		KLS_LAYOUTS_KEY := Previous
		RegDeleteKey(Key)
	}
}





; ================================
; ================================
; ======= 2/ Layout switch =======
; ================================
; ================================

_LAB_SwitchRegistry(Key) {
	AssertEqual("A000040C", _KLS_RegistryLookup("00c0"), "the id is matched whatever its case, the KLID is upper case")
	AssertEqual("", _KLS_RegistryLookup("00c1"))
	AssertEqual("A000040C", KLS_LayoutId(0xF0C0040C), "the registry is the default lookup")
	AssertEqual("", KLS_LayoutId(0xF0C1040C))
	AssertEqual("French", _KLS_RegistryLabel("0000040C"))
	AssertEqual("E0010411", _KLS_RegistryLabel("E0010411"), "a layout without a name is shown by its id")
	Choices := KLS_Choices(() => [0x040C040C, 0xF0C1040C, 0xF0C0040C])
	AssertEqual(2, Choices.Length, "the handle no registry entry explains is not offered")
	AssertEqual("French", Choices[1]["label"])
	AssertEqual("Mine", Choices[2]["label"])
	AssertEqual("A000040C", Choices[2]["id"])
}
Test("layout switch behaviour: ids and names are read from the installed-layouts registry", () => _LAB_WithLayouts(_LAB_SwitchRegistry))

_LAB_HandleClasses() {
	Asked := []
	Lookup := (Id) => (Asked.Push(Id), "FOUND")
	AssertEqual("0000D00C", KLS_LayoutId(0xD00C0409, Lookup), "only E and F lead a special handle")
	AssertEqual("E00C0409", KLS_LayoutId(0xE00C0409, Lookup))
	AssertEqual(0, Asked.Length, "neither needs the registry")
	AssertEqual("FOUND", KLS_LayoutId(0xFABC0409, Lookup))
	AssertEqual("0abc", _LAB_Join(Asked), "twelve bits, four lower-case digits")
	for Handle in [0, "", "0x040C040C", 1.5]
		AssertEqual("TypeError", _LAB_ErrorType(KLS_LayoutId.Bind(Handle, Lookup)))
	AssertEqual("", KLS_ActiveId(() => "", Lookup), "an unresolved layout has no id")
	AssertEqual(1, Asked.Length)
	for Klid in ["", 40]
		AssertEqual("ValueError", _LAB_ErrorType(KLS_Select.Bind(Klid, () => [0x040C040C], (Hkl) => 0)))
	AssertEqual("ValueError", _LAB_ErrorType(() => KLS_Load("")), "refused before Windows is asked")
	AssertEqual("ValueError", _LAB_ErrorType(() => KLS_Load(40)))
}
Test("layout switch behaviour: a handle's high word tells how its layout is named", _LAB_HandleClasses)

_LAB_SwitchPosts() {
	Attempts := []
	Refuse(Hkl) {
		Attempts.Push(Hkl)
		throw Error("no window")
	}
	Result := KLS_Select("00000409", () => [0x04090409, 0x0409040C], Refuse)
	AssertEqual(0, Result)
	AssertEqual("67699721", _LAB_Join(Attempts), "one refused request is not retried on another handle")
}
Test("layout switch behaviour: a refused request ends the switch", _LAB_SwitchPosts)





; ================================
; ================================
; ======= 3/ System layout =======
; ================================
; ================================

_LAB_SystemRegistry(Key) {
	AssertEqual("A000040C", _SystemLayout_RegistryKlid("kbdmine.DLL"), "file names have no case on Windows")
	AssertEqual("", _SystemLayout_RegistryKlid("kbdother.dll"))
	Checked := []
	Status := SystemLayout_Status(Map("dll_name", "KbdMine"), Map("exists", (Path) => (Checked.Push(Path), true)))
	AssertEqual("installed", Status["status"], "the registry is the default lookup")
	AssertEqual("A000040C", Status["klid"])
	AssertEqual(1, Checked.Length)
	AssertTrue(Checked[1] = A_WinDir . "\System32\KbdMine.dll" || Checked[1] = A_WinDir . "\Sysnative\KbdMine.dll",
		"the DLL is looked for in System32: " . Checked[1])
	AssertEqual("not_installed", SystemLayout_Status(Map("dll_name", "no_such_layout"),
		Map("klid", (Dll) => "A0000001"))["status"], "the file system is the default check")
}
Test("system layout behaviour: the registered DLL is found by its file name", () => _LAB_WithLayouts(_LAB_SystemRegistry))

_LAB_SystemStatusKlid() {
	Asked := []
	Klid := (Dll) => (Asked.Push(Dll), "A0000001")
	Status := SystemLayout_Status(Map("dll_name", "kbd"), Map("klid", Klid, "exists", (Path) => false))
	AssertEqual("kbd.dll", _LAB_Join(Asked))
	AssertEqual("A0000001", Status["klid"], "a registration left without its DLL is still named")
}
Test("system layout behaviour: an orphan registration keeps its id", _LAB_SystemStatusKlid)

_LAB_SystemSpec() {
	Paths := []
	Read(Text) => (Path) => (Paths.Push(Path), Text)
	AssertEqual("kbdx", SystemLayout_Spec(Read('{"dll_name":"kbdx"}'))["dll_name"])
	AssertContains(Paths[1], "\layouts\data\windows_system_layout.json")
	for Row in [[false, "unreadable"], ["[]", "not an object"], ["{}", "no dll_name"], ['{"dll_name":""}', "no dll_name"],
			['{"dll_name":3}', "no dll_name"]] {
		Message := ""
		try SystemLayout_Spec(Read(Row[1]))
		catch as Err
			Message := Err.Message
		AssertContains(Message, Row[2])
	}
}
Test("system layout behaviour: each unusable description says what is wrong", _LAB_SystemSpec)





; ===============================
; ===============================
; ======= 4/ Install side =======
; ===============================
; ===============================

_LAB_StagedBytes() {
	Dir := _LAB_TempDir()
	try {
		Path := Dir . "x64\deep\image.dll"
		Image := Buffer(6)
		for Byte in [0x4D, 0x5A, 0x00, 0x0A, 0x0D, 0xFF]
			NumPut("UChar", Byte, Image, A_Index - 1)
		LayoutInstallWriteStagedBytes(Path, Image)
		Actual := FileRead(Path, "RAW")
		AssertEqual(6, Actual.Size, "no mark and no line-end translation")
		loop 6
			AssertEqual(NumGet(Image, A_Index - 1, "UChar"), NumGet(Actual, A_Index - 1, "UChar"), "byte " . A_Index)
		LayoutInstallWriteStagedBytes(Path, Buffer(2, 7))
		AssertEqual(2, FileGetSize(Path), "a shorter image leaves nothing of the earlier one")
		AssertEqual("deleted", _LayoutInstallDeleteFile(Path))
		AssertFalse(FileExist(Path))
		AssertEqual("absent", _LayoutInstallDeleteFile(Path))
	} finally DirDelete(Dir, true)
}
Test("layout install behaviour: a staged image is written byte for byte and deleted", _LAB_StagedBytes)

_LAB_RegistryView(Key) {
	Previous := A_RegView
	try {
		SetRegView(32)
		AssertEqual("French", LayoutInstallRegRead64(Key . "\0000040c", "Layout Text"))
		AssertEqual(32, A_RegView, "a read restores the caller's view")
		AssertEqual("", LayoutInstallRegRead64(Key . "\0000040c", "Layout Id"), "an absent value is empty")
		AssertEqual("", LayoutInstallRegRead64(Key . "\none", "Layout Id"), "so is an absent key")
		Names := LayoutInstallRegSubkeys64(Key)
		AssertEqual(32, A_RegView, "a listing restores it too")
		AssertEqual(3, Names.Length)
		Joined := "," . StrLower(_LAB_Join(Names)) . ","
		for Name in ["0000040c", "a000040c", "e0010411"]
			AssertContains(Joined, "," . Name . ",")
		AssertEqual(0, LayoutInstallRegSubkeys64(Key . "\0000040c").Length, "values are not subkeys")
	} finally SetRegView(Previous)
}
Test("layout install behaviour: the 64-bit view is read and the caller's restored", () => _LAB_WithLayouts(_LAB_RegistryView))





; ==========================
; ==========================
; ======= 5/ Recents =======
; ==========================
; ==========================

_LAB_RecentsValues() {
	for Value in [["bepo", "ergol"], [], ["bepo"]]
		AssertTrue(EmulationRecents_IsValid(Value), "[" . _LAB_Join(Value) . "]")
	for Value in ["bepo", 0, Map(), ["Bepo"], ["bepo", ""], ["bepo", 3], ["ergol", "none"], ["a", "b", "a"]]
		AssertFalse(EmulationRecents_IsValid(Value), Type(Value))
	Stored := ["bepo", "ergol"]
	AssertEqual(Stored, EmulationRecents_Read(Map("layout", Map("emulated_layout_recents", Stored))))
	AssertEqual(0, EmulationRecents_Read(Map()).Length, "no layout settings")
	AssertEqual(0, EmulationRecents_Read(Map("layout", Map())).Length, "no recents yet")
}
Test("emulation recents behaviour: only distinct layout ids are a stored list", _LAB_RecentsValues)

_LAB_RecentsOrder() {
	Stored := ["a", "b", "c", "d"]
	AssertEqual("c,a", _LAB_Join(EmulationRecents_After(Stored, "c", 2)), "the choice counts in the length")
	AssertEqual("x,a,b", _LAB_Join(EmulationRecents_After(Stored, "x")), "three by default")
	AssertEqual("a,b,c", _LAB_Join(EmulationRecents_After(Stored, "")), "None records nothing")
	AssertEqual("d,a,b,c", _LAB_Join(EmulationRecents_After(Stored, "d", 9)), "the choice is not repeated")
	AssertEqual("a,b,c,d", _LAB_Join(Stored), "the stored list is not changed")
	Asked := []
	Offered := (Id) => (Asked.Push(Id), Id != "b")
	AssertEqual("a,c", _LAB_Join(EmulationRecents_Quick("", Stored, Offered, 2)))
	AssertEqual("a,b,c", _LAB_Join(Asked), "nothing is asked once the rows are full")
	AssertEqual("b,a,c", _LAB_Join(EmulationRecents_Quick("b", Stored, Offered)),
		"the layout in force is shown even when no longer offered, and once")
	AssertEqual("z", _LAB_Join(EmulationRecents_Quick("z", Stored, Offered, 1)))
}
Test("emulation recents behaviour: the list and its quick rows are bounded", _LAB_RecentsOrder)





; =========================
; =========================
; ======= 6/ Picker =======
; =========================
; =========================

; The window host the picker drives, recording what it is told.
class _LAB_Host {
	Calls := []
	Eval(Script) {
		this.Calls.Push("eval " . Script)
	}
	Close() {
		this.Calls.Push("close")
	}
}

_LAB_Choices() => [Map("id", "a", "label", 'A "one"', "current", true),
	Map("id", "b", "label", "B", "current", false, "disabled", true, "reason", "why"),
	Map("id", "5", "label", "Five", "current", false, "disabled", false)]

_LAB_PickerState(Token, Refused := false) => '{"session":"' . Token . '","choices":[{"id":"a","label":"A \"one\"","current":true},'
	. '{"id":"b","label":"B","current":false,"disabled":true,"reason":"why"},{"id":"5","label":"Five","current":false}]'
	. (Refused ? ',"refused":true' : "") . "}"

_LAB_AssertAnswer(Reply, Close, Answer, Label) {
	AssertEqual(Reply, Answer["reply"], Label . ": reply")
	AssertEqual(Close, Answer["close"], Label . ": close")
}

_LAB_PickerContract() {
	Chosen := [], Applied := true
	Session := EmulationPickerSession(_LAB_Choices, (Id) => (Chosen.Push(Id), Applied))
	Choose(Id, Token?) => Session.Handle(Map("action", "choose", "session", Token ?? Session.Token, "id", Id))
	_LAB_AssertAnswer("", false, Choose("a"), "a choice before the list was read")
	_LAB_AssertAnswer("", false, Session.Handle("hello"), "another text")
	_LAB_AssertAnswer("", false, Session.Handle(3), "a number")
	_LAB_AssertAnswer("", false, Session.Handle(Map()), "an empty message")
	_LAB_AssertAnswer(_LAB_PickerState(Session.Token), false, Session.Handle("ready"), "ready")
	_LAB_AssertAnswer("", false, Session.Handle(Map("action", "cancel", "session", "stale")), "another page's Cancel")
	_LAB_AssertAnswer("", false, Session.Handle(Map("action", "open", "session", Session.Token, "id", "a")), "an unknown action")
	_LAB_AssertAnswer("", false, Choose("a", ""), "a choice without its session")
	_LAB_AssertAnswer("", false, Choose("b"), "a greyed choice")
	_LAB_AssertAnswer("", false, Choose(5), "a number for an id")
	_LAB_AssertAnswer("", false, Choose("A"), "an id in another case")
	AssertEqual(0, Chosen.Length, "none of them reaches the menu")
	for Refusal in [false, "", 2] {
		Applied := Refusal
		_LAB_AssertAnswer(_LAB_PickerState(Session.Token, true), false, Choose("a"), "a refused choice")
	}
	Applied := true
	_LAB_AssertAnswer("", true, Choose("5"), "an applied choice")
	AssertEqual("a,a,a,5", _LAB_Join(Chosen))
	_LAB_AssertAnswer("", false, Session.Handle("ready"), "a page answered after its choice")
	Next := EmulationPickerSession(_LAB_Choices, (Id) => true)
	AssertFalse(Next.Token == Session.Token, "each window has its own session")
	Next.Close()
	_LAB_AssertAnswer("", false, Next.Handle("ready"), "a closed window")
}
Test("emulation picker behaviour: the page receives every choice and applies an offered one", _LAB_PickerContract)

_LAB_PickerPorts() {
	AssertEqual("TypeError", _LAB_ErrorType(() => EmulationPickerSession(0, (Id) => true)))
	AssertEqual("TypeError", _LAB_ErrorType(() => EmulationPickerSession(() => [], 0)))
	Session := EmulationPickerSession(() => Map(), (Id) => true)
	AssertEqual("TypeError", _LAB_ErrorType(() => Session.Handle("ready")), "choices that are not a list")
	Nested := 0, Fail := true
	Choose(Id) {
		Nested := Session.Handle(Map("action", "cancel", "session", Session.Token))
		if Fail
			throw OSError(5)
		return true
	}
	Session := EmulationPickerSession(_LAB_Choices, Choose)
	Session.Handle("ready")
	Message := Map("action", "choose", "session", Session.Token, "id", "a")
	AssertEqual("OSError", _LAB_ErrorType(() => Session.Handle(Message)), "a failed write is not hidden")
	_LAB_AssertAnswer("", false, Nested, "a message during the write")
	Fail := false
	_LAB_AssertAnswer("", true, Session.Handle(Message), "the choice made again after a failure")
}
Test("emulation picker behaviour: one choice at a time, and a failed one can be made again", _LAB_PickerPorts)

_LAB_PickerWindow() {
	Opened := []
	AssertTrue(EmulationPicker_Open(_LAB_Choices, (Id) => Id == "a", (Opts) => (Opened.Push(Opts), {})))
	Opts := Opened[1], Host := _LAB_Host()
	Opts["OnReady"].Call(Host)
	AssertEqual(1, Host.Calls.Length)
	AssertTrue(RegExMatch(Host.Calls[1], '"session":"([^"]+)"', &Found) > 0)
	AssertEqual("eval window.receiveEmulationPicker(" . _LAB_PickerState(Found[1]) . ")", Host.Calls[1])
	Opts["OnMessage"].Call(Host, Map("action", "choose", "session", "stale", "id", "a"))
	AssertEqual(1, Host.Calls.Length, "an ignored message runs nothing in the page")
	Opts["OnMessage"].Call(Host, Map("action", "choose", "session", Found[1], "id", "5"))
	AssertEqual("eval window.receiveEmulationPicker(" . _LAB_PickerState(Found[1], true) . ")", Host.Calls[2])
	Opts["OnMessage"].Call(Host, Map("action", "choose", "session", Found[1], "id", "a"))
	AssertEqual(3, Host.Calls.Length, "a closing window is told nothing more")
	AssertEqual("close", Host.Calls[3])
}
Test("emulation picker behaviour: the window relays its page and closes on an applied choice", _LAB_PickerWindow)
