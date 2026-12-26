; tests/unit/layouts/layout_manager/test_kbd_register_core_behaviour.ahk

; ==============================================================================
; MODULE: Keyboard Layout DLL Registration Behaviour Tests (Windows)
; DESCRIPTION:
; The rules of layouts/ui/layout_manager/kbd_register_core.ahk on both of their
; sides: what a request may hold, who owns a registered DLL, which identifiers
; are free, what a failure half-way reports, and the exact result the elevated
; run writes. Every effect goes to the fake machine of
; test_kbd_register.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_LRB_Raise(Message) {
	throw Error(Message)
}

_LRB_Raised(Fn) {
	try Fn.Call()
	catch Any as Err
		return Err
	return 0
}

; "ok|code|klid|detail" of a registration result.
_LRB_Show(Result) => Result["ok"] . "|" . Result["code"] . "|" . Result["klid"] . "|" . Result["detail"]

_LRB_UninstallRoot() => "HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall\"

; Registers a layout DLL on the fake machine as Ergopti's own install leaves it.
_LRB_Own(State, Dll, Klid, Text := "", Company := "") {
	State.Seed.Call(_KBR_Layouts() . "\" . Klid, "Layout File", Dll . ".dll")
	State.Seed.Call(_LRB_UninstallRoot() . "Ergopti_kbd_" . Dll, "KLID", Klid)
	State.Seed.Call(_LRB_UninstallRoot() . "Ergopti_kbd_" . Dll, "DisplayName", Text)
	State.Seed.Call(_LRB_UninstallRoot() . "Ergopti_kbd_" . Dll, "Publisher", Company)
}





; =======================================
; =======================================
; ======= 2/ Constants and checks =======
; =======================================
; =======================================

_LRB_Constants() {
	for Name, Value in Map("layouts_key", "HKLM\SYSTEM\CurrentControlSet\Control\Keyboard Layouts",
			"uninstall_root", "HKLM\Software\Microsoft\Windows\CurrentVersion\Uninstall", "uninstall_prefix", "Ergopti_kbd_",
			"substitutes_key", "HKCU\Keyboard Layout\Substitutes", "preload_key", "HKCU\Keyboard Layout\Preload",
			"max_dll_bytes", 1048576, "ilot_uninstall", 1, "elevation_cancelled", 1223, "invocation_flag", "--kbd-register")
		AssertEqual(Value, KbdRegister_Constant(Name), Name)
	Raised := _LRB_Raised(() => KbdRegister_Constant("absent"))
	Assert(Raised is ValueError, "an unknown constant is a bug")
	AssertEqual("absent", Raised.Extra)
	AssertEqual("x86 wow64 x64 arm64", _KLT_Join(KbdRegister_Architectures(), " "))
	AssertEqual(_LRB_UninstallRoot() . "Ergopti_kbd_kbdx", KbdRegister_UninstallKey("kbdx"))
}
Test("kbd register behaviour: the registry keys and limits are Windows' own", _LRB_Constants)

_LRB_RequestRules() {
	State := _KBR_Machine()
	Check(Field, Value := unset) {
		Request := _KBR_Request(State)
		if IsSet(Value)
			Request[Field] := Value
		else if Field != ""
			Request.Delete(Field)
		return KbdRegister_CheckRequest(Request)
	}
	AssertEqual("", Check(""))
	AssertEqual("the request is not an object", KbdRegister_CheckRequest("x"))
	Name := "the DLL name is not a keyboard layout DLL name"
	AssertEqual(Name, Check("dll"))
	for Value in ["", "Kbd", "1kbd", "kbd_x", "kbdninech", 5]
		AssertEqual(Name, Check("dll", Value), String(Value))
	AssertEqual("", Check("dll", "kbdeight"))
	AssertEqual("", Check("dll", "k"), "one letter is a name")
	Lcid := "the LCID is not four lowercase hexadecimal digits"
	AssertEqual(Lcid, Check("lcid"))
	for Value in ["040C", "40c", "0040c", "040g", 1036]
		AssertEqual(Lcid, Check("lcid", Value), String(Value))
	for Field in ["text", "company"] {
		Line := "the " . Field . " is not one line of text"
		AssertEqual(Line, Check(Field))
		for Value in [5, "a`nb", "a" . Chr(1), "a" . Chr(0x1F)]
			AssertEqual(Line, Check(Field, Value))
		AssertEqual("", Check(Field, "a b"), "a space is no control character")
	}
	AssertEqual("the layout text is empty", Check("text", ""))
	AssertEqual("", Check("company", ""), "a company is optional")
	AssertEqual("the request lists no image digest", Check("sha256"))
	AssertEqual("the request lists no image digest", Check("sha256", "x"))
	for Arch in KbdRegister_Architectures() {
		Request := _KBR_Request(State)
		Good := Request["sha256"][Arch]
		for Value in [SubStr(Good, 2), Good . "0", StrUpper("a" . SubStr(Good, 2)), "g" . SubStr(Good, 2), 5] {
			Request["sha256"][Arch] := Value
			AssertEqual("the " . Arch . " image has no digest", KbdRegister_CheckRequest(Request), String(Value))
		}
		Request["sha256"].Delete(Arch)
		AssertEqual("the " . Arch . " image has no digest", KbdRegister_CheckRequest(Request))
	}
}
Test("kbd register behaviour: a request is refused by the field it breaks", _LRB_RequestRules)





; ============================
; ============================
; ======= 3/ Ownership =======
; ============================
; ============================

_LRB_Ownership() {
	State := _KBR_Machine()
	Seen(Dll) {
		Found := KbdRegister_Inspect(Dll, State.Ports)
		return Found["state"] . "|" . Found["klid"] . "|" . Found["layout_id"]
	}
	AssertEqual("new||", Seen("kbdmine"))
	AssertEqual("foreign|a001040c|", Seen("kbdother"), "no uninstall entry of Ergopti's names it")
	_LRB_Own(State, "kbdmine", "A003040C")
	State.Seed.Call(_KBR_Layouts() . "\A003040C", "Layout Id", "00D7")
	State.Seed.Call(_LRB_UninstallRoot() . "Ergopti_kbd_kbdmine", "KLID", "a003040c")
	AssertEqual("installed|a003040c|00D7", Seen("kbdmine"), "a KLID is the same in either case")
	; Another layout using the same DLL is not covered by Ergopti's entry.
	State.Seed.Call(_KBR_Layouts() . "\a009040c", "Layout File", "kbdmine.dll")
	AssertEqual("foreign|a009040c|", Seen("kbdmine"))
}
Test("kbd register behaviour: a DLL is Ergopti's only under the KLID of its uninstall entry", _LRB_Ownership)

_LRB_InstalledList() {
	State := _KBR_Machine()
	AssertEqual(0, KbdRegister_Installed(State.Ports).Length)
	_LRB_Own(State, "kbdzed", "a004040c", "Zed", "Z")
	_LRB_Own(State, "kbdabc", "a005040c", "Abc", "A")
	; Not Ergopti's, not a DLL name, and an entry whose layout became another's.
	State.Seed.Call(_LRB_UninstallRoot() . "OtherProgram_1", "KLID", "a006040c")
	State.Seed.Call(_LRB_UninstallRoot() . "Ergopti_kbd_Not A Dll", "KLID", "a007040c")
	State.Seed.Call(_LRB_UninstallRoot() . "Ergopti_kbd_kbdother", "KLID", "a008040c")
	Shown := ""
	for Row in KbdRegister_Installed(State.Ports)
		Shown .= Row["dll"] . "," . Row["klid"] . "," . Row["text"] . "," . Row["company"] . ";"
	AssertEqual("kbdabc,a005040c,Abc,A;kbdzed,a004040c,Zed,Z;", Shown)
	State.Seed.Call(_LRB_UninstallRoot() . "ERGOPTI_KBD_kbdlow", "KLID", "a00a040c")
	AssertEqual(3, KbdRegister_Installed(State.Ports).Length, "registry names ignore case")
}
Test("kbd register behaviour: the installed list holds Ergopti's own DLLs by name", _LRB_InstalledList)

_LRB_Identifiers() {
	Used := 0
	Asked := []
	Ports := Map("reg_read", (Key, Name) => (Asked.Push(Key . "|" . Name), Asked.Length <= Used ? "kbdx.dll" : ""))
	Allocate(Count) {
		Used := Count
		Asked.Length := 0
		return KbdRegister_AllocateKlid("0409", Ports)
	}
	AssertEqual("a0010409", Allocate(0))
	AssertEqual(_KBR_Layouts() . "\a0010409|Layout File", Asked[1])
	AssertEqual("a0100409", Allocate(15), "the counter is hexadecimal")
	AssertEqual("a0ff0409", Allocate(254), "the last identifier")
	AssertEqual("No free keyboard layout identifier is left.", _LRB_Raised(() => Allocate(255)).Message)
	Ids := Map()
	IdPorts := Map("reg_subkeys", (Key) => Key == _KBR_Layouts() ? [1, 2, 3] : [],
		"reg_read", (Key, Name) => Name == "Layout Id" ? Ids.Get(SubStr(Key, -1), "") : "")
	NextId(Values*) {
		for Value in Values
			Ids[String(A_Index)] := Value
		return KbdRegister_AllocateLayoutId(IdPorts)
	}
	AssertEqual("0001", NextId("", "", ""), "the first of the machine")
	AssertEqual("00D8", NextId("00c0", "00D7", "0001"), "one above the highest, wherever it is listed")
	AssertEqual("0100", NextId("ff", "", ""))
	AssertEqual("0002", NextId("1", "12345", "00G0"), "what is no layout id is ignored")
}
Test("kbd register behaviour: a new layout takes the first free KLID and the next Layout Id", _LRB_Identifiers)

_LRB_Placement() {
	Show(Machine) {
		Text := ""
		for Place in KbdRegister_Placement(Machine, "D:\Win", "kbdx")
			Text .= Place["arch"] . " " . Place["path"] . " " . Place["redirect_off"] . ";"
		return Text
	}
	AssertEqual("arm64 D:\Win\System32\kbdx.dll 1;wow64 D:\Win\SysWOW64\kbdx.dll 0;", Show(0xAA64))
	AssertEqual("x64 D:\Win\System32\kbdx.dll 1;wow64 D:\Win\SysWOW64\kbdx.dll 0;", Show(0x8664))
	AssertEqual("x86 D:\Win\System32\kbdx.dll 0;", Show(0x14C))
	AssertEqual("The machine type 0x1C4 has no keyboard layout image.", _LRB_Raised(() => Show(0x1C4)).Message)
}
Test("kbd register behaviour: each image goes to the folder its architecture is read from", _LRB_Placement)





; =====================================
; =====================================
; ======= 4/ Install, uninstall =======
; =====================================
; =====================================

_LRB_InstallOutcomes() {
	Install(State) => KbdRegister_Install(_KBR_Request(State), "C:\stage\kbdmine", State.Ports)
	; An upgrade whose layout lost its Layout Id gets a new one under its own KLID.
	State := _KBR_Machine()
	_LRB_Own(State, "kbdmine", "a003040c")
	AssertEqual("1||a003040c|", _LRB_Show(Install(State)))
	AssertContains(_KBR_Plan(State), "a003040c [Layout Id] REG_SZ 00C1")
	State := _KBR_Machine()
	State.Seed.Call(_KBR_Layouts() . "\a005040c", "Layout File", "kbdmine.dll")
	AssertEqual("0|foreign_layout|a005040c|the keyboard layout a005040c already uses kbdmine.dll and is not Ergopti's",
		_LRB_Show(Install(State)))
	; Windows answers the input profile with a number: anything else is no profile.
	for Answer in [0, ""] {
		State := _KBR_Machine(0x8664, Answer)
		AssertEqual("1|profile_not_added|a002040c|the layout is installed but its input profile was not added; add it in Settings",
			_LRB_Show(Install(State)))
	}
	State := _KBR_Machine()
	State.Ports["write_file"] := (*) => _LRB_Raise("access denied")
	AssertEqual("0|install_failed|a002040c|access denied", _LRB_Show(Install(State)))
	AssertEqual("", _KBR_Plan(State), "a DLL that could not be copied is not registered")
	State := _KBR_Machine()
	State.Ports["reg_read"] := (Key, Name) => Name == "Layout File" ? "kbdfull.dll" : ""
	AssertEqual("0|install_failed||No free keyboard layout identifier is left.", _LRB_Show(Install(State)))
	State := _KBR_Machine()
	Request := _KBR_Request(State)
	State.Files["C:\stage\kbdmine\x64\kbdmine.dll"] := _KBR_Image(99)
	AssertEqual("0|install_failed|a002040c|the staged x64 image changed",
		_LRB_Show(KbdRegister_Install(Request, "C:\stage\kbdmine", State.Ports)))
	Request["text"] := ""
	AssertEqual("0|install_failed||the layout text is empty",
		_LRB_Show(KbdRegister_Install(Request, "C:\stage\kbdmine", State.Ports)))
}
Test("kbd register behaviour: an install reports what stopped it and under which KLID", _LRB_InstallOutcomes)

_LRB_UninstallOutcomes() {
	State := _KBR_Machine()
	for Dll in ["../evil", "", 5]
		AssertEqual("0|uninstall_failed||the DLL name is not a keyboard layout DLL name",
			_LRB_Show(KbdRegister_Uninstall(Dll, State.Ports)))
	for Klid in ["", "a00304", "a003040c0", "zzzzzzzz"] {
		State.Seed.Call(_KBR_Entry(), "KLID", Klid)
		AssertEqual("0|uninstall_failed||Ergopti did not install kbdmine.dll", _LRB_Show(KbdRegister_Uninstall("kbdmine", State.Ports)),
			"entry KLID <" . Klid . ">")
	}
	AssertEqual("", _KBR_Plan(State), "nothing is removed without a KLID")
	_LRB_Own(State, "kbdmine", "A003040C")
	State.Ports["delete_file"] := (*) => _LRB_Raise("in use")
	AssertEqual("0|uninstall_failed|A003040C|in use", _LRB_Show(KbdRegister_Uninstall("kbdmine", State.Ports)))
	AssertEqual("A003040C", State.Ports["reg_read"].Call(_KBR_Entry(), "KLID"), "the entry stays, so a retry finds the layout")
}
Test("kbd register behaviour: an uninstall that fails keeps the entry a retry needs", _LRB_UninstallOutcomes)





; ===============================
; ===============================
; ======= 5/ Command line =======
; ===============================
; ===============================

_LRB_CommandLine() {
	Env := Map("compiled", false, "executable", "C:\My AHK\a.exe", "entry", "C:\My App\kbd.ahk")
	Command := KbdRegister_Command(["uninstall", "kbdx", ""], Env)
	AssertEqual("C:\My AHK\a.exe", Command["executable"], "the executable is passed on its own, unquoted")
	AssertEqual('/force "C:\My App\kbd.ahk" uninstall kbdx ""', Command["arguments"], "an empty word stays a word")
	AssertFalse(KbdRegister_IsInvocation([]), "no word is no registration")
	AssertFalse(KbdRegister_IsInvocation(["install", "--kbd-register"]), "the flag comes first")
	AssertTrue(KbdRegister_IsInvocation(["--kbd-register"]))
}
Test("kbd register behaviour: the elevated command quotes each word that needs it", _LRB_CommandLine)

_LRB_RunResults() {
	State := _KBR_Machine()
	Result := "C:\stage\kbdmine\result.json"
	State.Files["C:\stage\kbdmine\request.json"] := "{broken"
	AssertEqual(1, KbdRegister_Run(["install", "C:\stage\kbdmine"], State.Ports))
	Written := JsonParse(State.Files[Result])
	AssertEqual("0|install_failed|", Written["ok"] . "|" . Written["code"] . "|" . Written["klid"])
	AssertContains(Written["detail"], "the request cannot be read: ")
	; The page reads one exact line, its quotes escaped.
	State := _KBR_Machine()
	_LRB_Own(State, "kbdmine", "a003040c")
	State.Ports["delete_file"] := (*) => _LRB_Raise('"x" in use')
	AssertEqual(1, KbdRegister_Run(["uninstall", "kbdmine", "C:\stage\kbdmine"], State.Ports))
	AssertEqual('{"ok":false,"code":"uninstall_failed","detail":"\"x\" in use","klid":"a003040c"}`n', State.Files[Result])
	; Windows' own « Uninstall » gives no folder: nothing is written for a page.
	State := _KBR_Machine()
	_LRB_Own(State, "kbdmine", "a003040c")
	AssertEqual(0, KbdRegister_Run(["uninstall", "kbdmine"], State.Ports))
	AssertFalse(State.Files.Has(Result))
	AssertFalse(InStr(_KBR_Plan(State), "result "), "no result file anywhere")
	State := _KBR_Machine()
	for Words in [[], ["install"], ["install", "a", "b"], ["uninstall"], ["uninstall", "kbdmine", "b", "c"], ["INSTALL", "a"]]
		AssertEqual(1, KbdRegister_Run(Words, State.Ports), "a malformed command line")
	AssertEqual("", _KBR_Plan(State), "does nothing at all")
}
Test("kbd register behaviour: a run writes one exact result and refuses malformed words", _LRB_RunResults)
