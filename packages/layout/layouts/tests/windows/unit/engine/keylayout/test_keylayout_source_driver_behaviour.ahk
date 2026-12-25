; tests/unit/layouts/engine/keylayout/test_keylayout_source_driver_behaviour.ahk

; ==============================================================================
; MODULE: Layout Emulation Boot and Source Emulation Driver Tests (Windows)
; DESCRIPTION:
; The driver half of layouts/engine/keylayout/emulation.ahk: which copy of the
; chosen layout the boot reads and what it reports when there is none, the
; hotkeys the composed layout's source takes, and what its engine's actions send.
; Folders, hotkeys, sends and timers are stand-ins, so nothing leaves the test.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_KSD_Throw(Message) {
	throw Error(Message)
}

_KSD_Copy(Text := "", Family := "other") {
	return Map("Text", Text == "" ? _KTB_Xml() : Text,
		"Entry", Map("keycode_convention", "iso", "version", "1.0", "family", Family))
}

; The boot's dependencies as stand-ins writing their calls to Log.
_KSD_Deps(Log, Changes*) {
	Deps := Map(
		"keycodes", LayoutRegistry_Keycodes,
		"register", (Table) => (Log.Push("register " . Table["keys"].Length), 1),
		"read_local", (Id, Dir) => _KSD_Throw("no copy of " . Id . " in " . Dir),
		"is_installed", (Id, Dir) => (Log.Push("installed? " . Id . " " . Dir), false),
		"read_shipped", (Id) => (Log.Push("shipped " . Id), _KSD_Copy()),
		"read_composed", (Dir) => (Log.Push("composed " . Dir), 0),
		"read_emulation", (Dir) => (Log.Push("source " . Dir), 0),
		"source_hotkey", (Name, Callback, Options) => Log.Push("hotkey " . Name),
		"source_hotif", (*) => 0)
	Loop Changes.Length // 2
		Deps[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Deps
}

; Runs Body(Log, Errors) with Id chosen and no layout loaded; Errors gets the
; error lines logged. The registration and failure state is put back.
_KSD_With(Id, Body) {
	global KLE_BootFailedId, KLE_Registered, KLE_Ergopti, _LOGGER_TEST_SINK
	Saved := [KLE_BootFailedId, KLE_Registered, KLE_Ergopti, _LOGGER_TEST_SINK]
	Log := [], Errors := []
	KeylayoutEmulation_SourceUnload()
	try {
		LoggerSetTestSink((Line) => InStr(Line, "ERROR") ? Errors.Push(Line) : 0)
		KLE_BootFailedId := ""
		_KLT_WithEmulation(() => (KeylayoutEmulation_Unload(),
			_KLT_WithLayoutFeatures(Map("emulated_layout", Id), () => Body.Call(Log, Errors))))
	} finally {
		LoggerSetTestSink(Saved[4])
		KLE_BootFailedId := Saved[1], KLE_Registered := Saved[2], KLE_Ergopti := Saved[3]
		KeylayoutEmulation_SourceUnload()
	}
}

; One boot: "yes" or "no", the failed id, and the log of the calls.
_KSD_Boot(Log, Deps) {
	Emulated := KeylayoutEmulation_Boot("C:\cfg\", Deps)
	Text := (Emulated == true ? "yes" : "no") . " [" . KeylayoutEmulation_FailedId() . "] " . _KLT_Join(Log, "|")
	Log.Length := 0
	return Text
}

_KSD_LocalDir() => LayoutRegistry_LocalDir("C:\cfg\")





; =======================
; =======================
; ======= 2/ Boot =======
; =======================
; =======================

_KSD_BootSelection() {
	_KSD_With("", (Log, Errors) => (AssertEqual("no [] ", _KSD_Boot(Log, _KSD_Deps(Log)), "nothing chosen, nothing registered"),
		AssertEqual(0, Errors.Length)))
	_KSD_With("Bad Id", (Log, Errors) => (AssertEqual("no [Bad Id] ", _KSD_Boot(Log, _KSD_Deps(Log)), "a name that is no id"),
		AssertContains(_KLT_Join(Errors), "'Bad Id' is not a registry id")))
}
Test("keylayout boot behaviour: a name that is no registry id is reported, never read", _KSD_BootSelection)

_KSD_BootCopies() => _KSD_With("ergol", _KSD_BootCopiesBody)
_KSD_BootCopiesBody(Log, Errors) {
	global KLE_Id, KLE_Ergopti
	Dir := _KSD_LocalDir()
	Installed := (Id, From) => (Log.Push("local " . Id . " " . From), _KSD_Copy("", LayoutRegistry_Settings()["ergopti_family"]))
	AssertEqual("yes [] register 49|local ergol " . Dir, _KSD_Boot(Log, _KSD_Deps(Log, "read_local", Installed)),
		"the hotkeys first, then the installed copy")
	AssertTrue(KLE_Id == "ergol" && KLE_Ergopti == true, "its family is the copy's")
	AssertEqual("yes [] register 49|installed? ergol " . Dir . "|shipped ergol", _KSD_Boot(Log, _KSD_Deps(Log)),
		"not installed: the copy the app ships")
	AssertTrue(KLE_Ergopti == false)
	AssertEqual(0, Errors.Length)
	AssertEqual("no [ergol] register 49", _KSD_Boot(Log, _KSD_Deps(Log, "is_installed", (*) => true)),
		"installed and unreadable: never replaced by the shipped one")
	AssertContains(Errors.Pop(), "cannot be emulated (no copy of ergol in " . Dir)
	AssertEqual("no [ergol] register 49", _KSD_Boot(Log, _KSD_Deps(Log, "is_installed", (*) => _KSD_Throw("bad record"))))
	AssertContains(Errors.Pop(), "record is unusable (bad record)")
	AssertEqual("no [ergol] register 49|installed? ergol " . Dir, _KSD_Boot(Log, _KSD_Deps(Log, "read_shipped", (*) => _KSD_Throw("not shipped"))))
	AssertContains(Errors.Pop(), "neither installed nor usable from the app (not shipped)")
	AssertEqual("ergol", KLE_Id, "a failed boot leaves the layout in use")
	AssertEqual("no [ergol] register 49", _KSD_Boot(Log, _KSD_Deps(Log, "read_local", (*) => _KSD_Copy("<keyboard>"))))
	AssertContains(Errors.Pop(), "Loading the 'ergol' layout failed: ")
	AssertEqual(0, Errors.Length, "one line per failure")
	AssertEqual("yes [] register 49|local ergol " . Dir, _KSD_Boot(Log, _KSD_Deps(Log, "read_local", Installed)), "a good boot clears it")
}
Test("keylayout boot behaviour: the installed copy, else the shipped one, else a named failure", _KSD_BootCopies)

_KSD_BootComposed() => _KSD_With(_KTB_ComposerId(), _KSD_BootComposedBody)
_KSD_BootComposedBody(Log, Errors) {
	Id := _KTB_ComposerId()
	Prefix := "source C:\cfg\|register 49"
	AssertEqual("no [" . Id . "] " . Prefix . "|composed C:\cfg\", _KSD_Boot(Log, _KSD_Deps(Log)),
		"the source's keys before the layout's; the composer folder when no copy is installed")
	AssertContains(Errors.Pop(), "save it again in the layout manager")
	AssertEqual("no [" . Id . "] " . Prefix, _KSD_Boot(Log, _KSD_Deps(Log, "read_composed", (*) => _KSD_Throw("torn file"))))
	AssertContains(Errors.Pop(), "source is not usable (torn file); save it again in the layout editor")
	AssertFalse(IsObject(KLE_Model))
	AssertEqual("yes [] " . Prefix, _KSD_Boot(Log, _KSD_Deps(Log, "read_composed", (*) => _KSD_Copy())))
	AssertEqual(Id . " a", KLE_Id . " " . KeylayoutEmulation_Press("SC01E", false, false, false))
	AssertEqual("yes [] " . Prefix, _KSD_Boot(Log, _KSD_Deps(Log, "read_local", (*) => _KSD_Copy())), "an installed copy comes first")
	AssertEqual(0, Errors.Length)
}
Test("keylayout boot behaviour: the composed layout is read from the composer folder", _KSD_BootComposed)

_KSD_BootSource() => _KSD_With(_KTB_ComposerId(), _KSD_BootSourceBody)
_KSD_BootSourceBody(Log, Errors) {
	Keep := (*) => _KSD_Copy()
	Source := (Table) => _KSD_Deps(Log, "read_local", Keep, "read_emulation", (*) => Table)
	Taken() {
		Count := 0
		for Item in Log
			Count += InStr(Item, "hotkey ") == 1 ? 1 : 0
		Log.Length := 0
		return Count
	}
	AssertTrue(KeylayoutEmulation_Boot("C:\cfg\", Source(_SEB_Table())))
	AssertEqual(0, Taken(), "a table without a record takes no key")
	AssertFalse(_KLE_SourceCriterion())
	AssertEqual(0, Errors.Length)
	AssertTrue(KeylayoutEmulation_Boot("C:\cfg\", Source(Map("format", "other"))), "a broken table still leaves the layout emulated")
	AssertEqual(0, Taken())
	AssertContains(Errors.Pop(), "table is not performed: ")
	; The physical keys are read from the shared registry.
	Remap := _SEB_Table(Map("remaps", [Map("key", "Insert", "to", "Escape")]))
	AssertEqual(18, _KLE_SourceBoot("C:\cfg\", Source(Remap)))
	AssertEqual("hotkey SC152", Log[1])
	AssertEqual(18, Taken())
	AssertEqual("SC001", KLE_SourceScans["Escape"])
	AssertTrue(_KLE_SourceCriterion())
	AssertEqual(0, _KLE_SourceBoot("C:\cfg\", Source(Remap)), "a second boot is refused")
	AssertContains(Errors.Pop(), "already registered")
	KeylayoutEmulation_SourceUnload()
	Given := Source(Remap)
	Given["physical_keys"] := Map("keys", Map())
	AssertEqual(0, _KLE_SourceBoot("C:\cfg\", Given), "the keys passed are the ones used")
	AssertContains(Errors.Pop(), "unknown key Insert")
}
Test("keylayout boot behaviour: the source of the composed layout is performed when it says something", _KSD_BootSource)

_KSD_Reload() => _KSD_With("ergol", _KSD_ReloadBody)
_KSD_ReloadBody(Log, Errors) {
	global KLE_Registered, KLE_BootFailedId, KLE_Id, _ConfigDir
	Had := IsSet(_ConfigDir), Saved := Had ? _ConfigDir : 0
	Reload := (Id, Deps) => KeylayoutEmulation_ReloadInPlace(Id, "C:\cfg\", Deps) ? "yes" : "no"
	try {
		KLE_Registered := true
		AssertEqual("no", Reload("ergol", _KSD_Deps(Log)), "neither loaded nor failed at boot")
		KLE_BootFailedId := "ergol"
		AssertEqual("yes", Reload("ergol", _KSD_Deps(Log)), "failed at boot, installed since")
		AssertEqual("ergol []", KLE_Id . " [" . KeylayoutEmulation_FailedId() . "]")
		AssertEqual("installed? ergol " . _KSD_LocalDir() . "|shipped ergol", _KTB_Take(Log), "nothing is registered again")
		for Other in ["", "neo2"]
			AssertEqual("no", Reload(Other, _KSD_Deps(Log)), "not the chosen layout: " . Other)
		for Unregistered in ["1", 2, 0] {
			KLE_Registered := Unregistered
			AssertEqual("no", Reload("ergol", _KSD_Deps(Log)), "the boot registered nothing: " . Unregistered)
		}
		AssertEqual("", _KTB_Take(Log), "a refusal reads nothing")
		KLE_Registered := true
		_ConfigDir := "D:\mine\"
		AssertTrue(KeylayoutEmulation_ReloadInPlace("ergol", , _KSD_Deps(Log)))
		AssertContains(_KTB_Take(Log), LayoutRegistry_LocalDir("D:\mine\"), "the driver's folder unless another is named")
		AssertEqual("yes", Reload("ergol", _KSD_Deps(Log, "is_installed", (*) => true)), "the change is applied: it stops")
		AssertEqual("[ergol]", KLE_Id . "[" . KeylayoutEmulation_FailedId() . "]")
	} finally _ConfigDir := Had ? Saved : unset
}
Test("keylayout boot behaviour: a reload in place follows the layout the boot registered", _KSD_Reload)

_KSD_InstalledRecord() {
	Dir := _KLT_TempDir()
	try {
		AssertFalse(_KLE_IsInstalled("ergol", Dir), "no record yet")
		LayoutCatalogue_WriteInstalled(Dir, Map("ergol", _KLT_Entry("ergol")))
		AssertTrue(_KLE_IsInstalled("ergol", Dir))
		AssertFalse(_KLE_IsInstalled("neo2", Dir))
	} finally DirDelete(Dir, true)
	AssertEqual("ergol", _KLE_ReadShipped("ergol")["Entry"]["id"])
	AssertThrows(() => _KLE_ReadShipped("not_shipped"))
}
Test("keylayout boot behaviour: installed means recorded, shipped means in the app", _KSD_InstalledRecord)





; ====================================
; ====================================
; ======= 3/ The keys it takes =======
; ====================================
; ====================================

_KSD_Registry() {
	static Registry := JsonParse(FileRead(_SharedDir . "\layouts\data\keycodes\physical_keys.json", "UTF-8"))
	return Registry
}

; Loads a table with recording ports; returns the names registered, in order.
_KSD_Load(Records, Registry := 0, Callbacks := 0) {
	Names := []
	Count := KeylayoutEmulation_SourceLoad(SourceEmulation_Compile(_SEB_Table(Records)), IsObject(Registry) ? Registry : _KSD_Registry(),
		(Name, Callback, Options) => (Names.Push(Name . " " . Options), IsObject(Callbacks) ? (Callbacks[Name] := Callback) : 0),
		(Criterion := "none") => Names.Push(IsObject(Criterion) ? "if" : "end"))
	AssertEqual(Names.Length - 2, Count, "the count is what was registered")
	return _KLT_Join(Names, "|")
}

_KSD_Remap(Key, To := "Escape") => Map("remaps", [Map("key", Key, "to", To)])

; Runs Body with no source loaded before and after.
_KSD_Unloaded(Body) {
	KeylayoutEmulation_SourceUnload()
	try Body.Call()
	finally KeylayoutEmulation_SourceUnload()
}

_KSD_OneKey() {
	Expected := "if"
	for Prefix in ["", "+", "#", "#+", "!", "!+", "!#", "!#+", "^", "^+", "^#", "^#+", "<^<!", "<^<!+", "<^<!#", "<^<!#+", "*"]
		Expected .= "|" . Prefix . "SC152 I0"
	AssertEqual(Expected . "|*SC152 up I0|end", _KSD_Load(_KSD_Remap("Insert")), "every chord of the key, its release, then nothing")
	AssertContains(_KTB_Refusal(() => _KSD_Load(_KSD_Remap("Insert"))), "already registered")
	KeylayoutEmulation_SourceUnload()
	AssertFalse(IsObject(KLE_SourceSession) || KLE_SourceRegistered || KLE_SourceScans.Count > 0, "unloaded, it holds nothing")
	AssertContains(_KSD_Load(_KSD_Remap("Insert")), "*SC152 I0", "and loads again")
}
Test("keylayout source behaviour: a key is taken with every modifier, down and up", _KSD_Unloaded.Bind(_KSD_OneKey))

_KSD_Untaken() {
	for Key in ["ShiftLeft", "ShiftRight", "ControlLeft", "ControlRight", "AltLeft", "AltRight", "MetaLeft", "MetaRight", "CapsLock",
			"ContextMenu", "NonConvert", "Convert", "KanaMode"] {
		AssertEqual("if|end", _KSD_Load(_KSD_Remap(Key)), Key . " stays the system's")
		KeylayoutEmulation_SourceUnload()
	}
	for Key in ["CapsLock", "AltRight", "ShiftLeft", "ControlRight"] {
		Names := _KSD_Load(Map("modifiers", [Map("id", "mod3", "mode", "held", "keys", [Key])]))
		AssertEqual(Key == "CapsLock" || Key == "AltRight", Names != "if|end", Key . " holding a modifier of the layout")
		KeylayoutEmulation_SourceUnload()
	}
}
Test("keylayout source behaviour: the system's modifiers are left alone, Caps Lock and AltGr unless they hold one",
	_KSD_Unloaded.Bind(_KSD_Untaken))

_KSD_RegistryKeys() {
	Key := (Scan, Kind := "key", Group := "alphanumeric") => Map("kind", Kind, "ahk", Scan, "group", Group)
	Registry := Map("keys", Map("KeyA", Key("sc01e"), "KeyB", Key("SC030"), "Insert", Key("SC152", "key", "navigation"),
		"Wheel", Key("SC100", "wheel"), "Unnamed", Key(0), "CapsLock", Key("SC03A")))
	AssertContains(_KSD_Load(_KSD_Remap("KeyA"), Registry), "|SC01E I0|+SC01E I0|", "a scan code is named in capitals")
	KeylayoutEmulation_SourceUnload()
	; An emulated layer types nothing on the keys it leaves out: it takes the whole typing area.
	Emulated := Map("layers", [_SEB_Layer("base", [], Map()), _SEB_Layer("greek", ["shift"], Map("KeyA", Map("text", "a")), 0)])
	Native := Map("layers", [_SEB_Layer("base", [], Map("KeyA", Map("text", "a")))])
	Names := _KSD_Load(Emulated, Registry)
	KeylayoutEmulation_SourceUnload()
	AssertTrue(InStr(Names, "*SC01E I0") && InStr(Names, "*SC030 I0"), "every typing key")
	AssertFalse(InStr(Names, "SC152") || InStr(Names, "SC03A") || InStr(Names, "SC100"), "no other")
	Names := _KSD_Load(Native, Registry)
	KeylayoutEmulation_SourceUnload()
	AssertFalse(InStr(Names, "SC030"), "a layer over the OS layout takes its own keys only")
	for Unknown in ["Wheel", "Unnamed", "Mystery"] {
		AssertContains(_KTB_Refusal(_KSD_Load.Bind(_KSD_Remap(Unknown), Registry)), "names the unknown key " . Unknown)
		AssertFalse(KLE_SourceRegistered || IsObject(KLE_SourceSession), "a refused table performs nothing")
	}
}
Test("keylayout source behaviour: the keys come from the physical registry", _KSD_Unloaded.Bind(_KSD_RegistryKeys))

_KSD_RegistrationFails() {
	Ifs := []
	Load := () => KeylayoutEmulation_SourceLoad(SourceEmulation_Compile(_SEB_Table(_KSD_Remap("Insert"))), _KSD_Registry(),
		(*) => _KSD_Throw("hotkey refused"), (Args*) => Ifs.Push(Args.Length))
	AssertEqual("hotkey refused", _KTB_Refusal(Load))
	AssertEqual("1 0", _KLT_Join(Ifs, " "), "the criterion is released whatever happens")
}
Test("keylayout source behaviour: a refused hotkey releases the criterion", _KSD_Unloaded.Bind(_KSD_RegistrationFails))

_KSD_Paused() {
	AssertFalse(_KLE_SourceCriterion(), "no source, no key")
	_KSD_Load(_KSD_Remap("Insert"))
	AssertTrue(_KLE_SourceCriterion("SC152"))
	Was := A_IsSuspended
	try {
		Suspend(true)
		AssertFalse(_KLE_SourceCriterion(), "a paused driver takes no key")
	} finally Suspend(Was)
	AssertTrue(_KLE_SourceCriterion())
}
Test("keylayout source behaviour: a paused driver takes no key", _KSD_Unloaded.Bind(_KSD_Paused))





; ================================
; ================================
; ======= 4/ What it sends =======
; ================================
; ================================

_KSD_HeldText(Down*) {
	Physical := _SEB_Held(Down*)
	Held := KeylayoutEmulation_SourceHeld((Key) => Physical.Has(Key), () => Physical.Has("Caps"), () => false)
	Text := ""
	for Id in Held
		Text .= (Text == "" ? "" : " ") . Id
	return Text
}

_KSD_Hand() {
	AssertEqual("", _KSD_HeldText())
	for Expected in [["LShift", "shift"], ["RShift", "shift"], ["LControl", "control"], ["RControl", "control"], ["LAlt", "alt"],
			["RAlt", "alt_right"], ["LWin", "meta"], ["RWin", "meta"], ["Caps", "caps_lock"]]
		AssertEqual(Expected[2], _KSD_HeldText(Expected[1]), Expected[1])
	AssertEqual("alt alt_right caps_lock control meta shift", _KSD_HeldText("LShift", "LControl", "LAlt", "RAlt", "RWin", "Caps"))
	_KSD_Load(Map("modifiers", [Map("id", "mod4", "mode", "held", "keys", ["AltRight"])]))
	SourceEmulation_Press(KLE_SourceSession, "AltRight", Map(), 0)
	AssertEqual("", _KSD_HeldText("LControl"), "the left Ctrl AltGr adds while it holds a modifier")
	AssertEqual("control", _KSD_HeldText("RControl"), "a right Ctrl is always the user's")
	KLE_SourceSession["held_keys"]["AltRight"] := "tap_hold"
	AssertEqual("control", _KSD_HeldText("LControl"), "AltGr holding none adds none")
}
Test("keylayout source behaviour: the hand's modifiers have one name each", _KSD_Unloaded.Bind(_KSD_Hand))

_KSD_Actions() {
	Scans := Map("KeyC", "SC02E")
	Key := (Ids*) => KeylayoutEmulation_SourceSend(Map("type", "key", "key", "KeyC", "modifiers", Ids), Scans)["keys"]
	Hold := (Id, Down) => KeylayoutEmulation_SourceSend(Map("type", "modifier", "id", Id, "down", Down), Scans)["keys"]
	for Id, Names in Map("shift", ["+", "LShift"], "shift_left", ["<+", "LShift"], "shift_right", [">+", "RShift"],
			"control", ["^", "LControl"], "control_left", ["<^", "LControl"], "control_right", [">^", "RControl"],
			"alt", ["!", "LAlt"], "alt_left", ["<!", "LAlt"], "alt_right", [">!", "RAlt"],
			"meta", ["#", "LWin"], "meta_left", ["<#", "LWin"], "meta_right", [">#", "RWin"]) {
		AssertEqual(Names[1] . "{SC02E}", Key(Id), Id)
		AssertEqual("{" . Names[2] . " down}{" . Names[2] . " up}", Hold(Id, true) . Hold(Id, false), Id)
	}
	AssertEqual("^+!{SC02E}", Key("control", "shift", "alt"), "in the order given")
	AssertEqual("^{SC02E}", Key("control", "control", "kana"), "once each, a modifier Windows lacks left out")
	Send := (Action) => () => KeylayoutEmulation_SourceSend(Action, Scans)
	AssertContains(_KTB_Refusal(Send(Map("type", "key", "key", "KeyD", "modifiers", []))), "sends the unknown key KeyD")
	AssertContains(_KTB_Refusal(Send(Map("type", "modifier", "id", "kana", "down", true))), "holds the unknown modifier kana")
	AssertContains(_KTB_Refusal(Send(Map("type", "click"))), "returned an unknown action")
	AssertFalse(KeylayoutEmulation_SourceSend(Map("type", "text", "text", ""), Scans).Has("keys"), "a text is never a key")
}
Test("keylayout source behaviour: each modifier has its prefix and its key", _KSD_Actions)

; Runs Body(Sent, Callbacks) on a loaded table: sends and timers are recorded,
; Down names the keys held by the hand.
_KSD_Typing(Records, Body, Down := 0) {
	global HSE_Buffer
	Saved := HSE_Buffer
	Hand := Down is Map ? Down : Map()
	_KTB_With(_KTB_Layout(), Play)
	Play(Sent) {
		Callbacks := Map()
		KeylayoutEmulation_SourceUnload()
		_KSD_Load(Records, 0, Callbacks)
		SendLevel(0), Critical("Off")
		try _KTB_Doubled(_KTB_Host(Sent, KS_IsDown, (Name) => Hand.Has(Name) ? 1 : 0,
			SendEvent, (Keys) => Sent.Push(A_SendLevel . ":" . Keys . (A_IsCritical ? "" : " (interruptible)")),
			SetTimer, (Callback, Period) => Sent.Push("timer " . Callback.Name . " " . (Period > -60001 && Period < -50000 ? "due" : Period))),
			() => Body.Call(Sent, Callbacks))
		finally {
			KeylayoutEmulation_SourceUnload()
			HSE_Buffer := Saved
		}
	}
}

_KSD_Presses() {
	Base := _SEB_Layer("base", [], Map("KeyB", Map("text", "beta"), "KeyC", Map("key", "Escape", "modifiers", ["control"]),
		"KeyD", Map("repeat", 1), "KeyF", Map("dead_key", "acute")))
	Shifted := _SEB_Layer("shift", ["shift"], Map("KeyB", Map("text", "BETA")))
	Acute := Map("acute", Map("terminator", "'", "inputs", Map(), "dead_inputs", Map()))
	Hand := Map()
	_KSD_Typing(Map("layers", [Base, Shifted], "dead_keys", Acute), _KSD_PressesBody.Bind(Hand), Hand)
}
_KSD_PressesBody(Hand, Sent, Callbacks) {
	global HSE_Buffer
	Callbacks["*SC030"].Call("*SC030")
	AssertEqual("text:beta", _KTB_Take(Sent), "a text goes through the text sender")
	AssertFalse(A_IsCritical)
	Callbacks["*SC02E"].Call("*SC02E")
	AssertEqual("1:^{SC001}", _KTB_Take(Sent), "a key goes out at level 1, for the layout below")
	SendLevel(0)
	Hand["LShift"] := true
	Callbacks["+SC030"].Call("+SC030"), Callbacks["+SC02E"].Call("+SC02E")
	AssertEqual("text:BETA|1:{Blind}{SC02E down}", _KTB_Take(Sent), "the hand's Shift selects the level; a key it leaves is sent on")
	SendLevel(0)
	Callbacks["*SC02E up"].Call("*SC02E up")
	AssertEqual("1:{Blind}{SC02E up}", _KTB_Take(Sent), "with its release")
	AssertFalse(A_IsCritical)
	Hand.Clear()
	HSE_Buffer := "xyz"
	Callbacks["*SC020"].Call("*SC020")
	AssertEqual("text:z", _KTB_Take(Sent), "a repeat key reads the text typed")
	Callbacks["*SC021"].Call("*SC021"), Callbacks["*SC021 up"].Call("*SC021 up")
	AssertEqual("", _KTB_Take(Sent), "a dead key and its release type nothing")
	Callbacks["*SC030"].Call("*SC030")
	AssertEqual("text:'|text:beta", _KTB_Take(Sent), "its actions go out in order")
}
Test("keylayout source behaviour: a press performs its actions or is sent on", _KSD_Presses)

_KSD_TapHolds() => _KSD_Typing(Map("tap_holds", [_SEB_TapHold("Space", "hold_modifier", "shift", 60000)]), _KSD_TapHoldsBody)
_KSD_TapHoldsBody(Sent, Callbacks) {
	global KLE_SourceSession
	Callbacks["*SC039"].Call("*SC039")
	AssertEqual("timer _KLE_SourceTick due", _KTB_Take(Sent), "its threshold is waited for once")
	_KLE_SourceTick()
	AssertEqual("", _KTB_Take(Sent), "before it, nothing is held")
	Callbacks["*SC039 up"].Call("*SC039 up")
	AssertEqual("text:t", _KTB_Take(Sent), "a short press is the tap")
	_KLE_SourceArmTick()
	AssertEqual("", _KTB_Take(Sent), "nothing pending, no timer")
	Callbacks["*SC039"].Call("*SC039")
	KLE_SourceSession["pending"]["at"] -= 60000
	_KTB_Take(Sent)
	SendLevel(0), Critical("Off")
	_KLE_SourceTick()
	AssertEqual("1:{LShift down}", _KTB_Take(Sent), "at the threshold the hold starts")
	AssertFalse(A_IsCritical)
	_KLE_SourceTick()
	AssertEqual("", _KTB_Take(Sent), "once")
	Callbacks["*SC039 up"].Call("*SC039 up")
	AssertEqual("1:{LShift up}", _KTB_Take(Sent))
	; The pause: a hold is released, a pending one never starts.
	Was := A_IsSuspended
	try {
		Callbacks["*SC039"].Call("*SC039")
		KLE_SourceSession["pending"]["at"] -= 60000
		_KLE_SourceTick()
		_KTB_Take(Sent)
		Suspend(true)
		_KLE_SourceTick()
		AssertEqual("1:{LShift up}", _KTB_Take(Sent), "the driver paused, the held modifier is released")
		Suspend(false)
		Callbacks["*SC039"].Call("*SC039")
		KLE_SourceSession["pending"]["at"] -= 60000
		_KTB_Take(Sent)
		Suspend(true)
		_KLE_SourceTick(), _KLE_SourceArmTick()
		AssertEqual("", _KTB_Take(Sent), "paused, a pending hold is forgotten")
	} finally Suspend(Was)
	KeylayoutEmulation_SourceUnload()
	_KLE_SourceTick(), _KLE_SourceArmTick()
	AssertEqual("", _KTB_Take(Sent), "a late timer finds no source")
}
Test("keylayout source behaviour: a hold starts at its threshold and never outlives a pause", _KSD_TapHolds)
