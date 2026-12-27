; tests/unit/shortcuts/engine/test_keep_awake_library_window_protocol.ahk

; ==============================================================================
; MODULE: Anti-Sleep Library Window, Protocol (Windows)
; DESCRIPTION:
; The JSON the window writes, how it opens, the data the page receives first,
; every edit it may ask for and every message it sends.
; ==============================================================================

#Requires AutoHotkey v2.0

_TKWJ_Json() {
	Value := Map("auto_click", 0, "enabled", 1, "keep_awake", 1, "ok", 0, "n", 1, "half", 0.5,
		'q"k', 'a"b', "list", [1, "two", [], Map()])
	AssertEqual('{"auto_click":false,"enabled":true,"half":0.5,"keep_awake":true,"list":[1,"two",[],{}],'
		. '"n":1,"ok":false,"q\"k":"a\"b"}', KeepAwakeLibraryJson(Value))
	AssertEqual('{"ok":1.5}', KeepAwakeLibraryJson(Map("ok", 1.5)), "a fraction is no switch")
	AssertEqual('{"ok":"1"}', KeepAwakeLibraryJson(Map("ok", "1")), "a text stays a text")
	AssertEqual('{"ok":[1,0]}', KeepAwakeLibraryJson(Map("ok", [1, 0])), "list items are not switches")
	AssertEqual("[]", KeepAwakeLibraryJson([]))
	AssertEqual("7", KeepAwakeLibraryJson(7))
}
Test("keep-awake library: the JSON written for the page and the files (keep-awake-library-json)", _TKWJ_Json)

_TKWJ_Data(State) {
	KeepAwakeLibraryOwner.data := 0
	Data := _KALData()
	AssertEqual("ergopti.keep_awake_preset", Data["export_format"])
	Data["probe"] := 1
	AssertEqual(1, _KALData()["probe"], "the shared protocol data is read once")
}
Test("keep-awake library: the protocol data is read once (keep-awake-library-data)", () => _TKWH_Run(_TKWJ_Data))

_TKWJ_Open(State) {
	Asked := []
	Answer := State.Page
	Saved := WebViewHost.GetOwnPropDesc("TryOpen")
	WebViewHost.DefineProp("TryOpen", {Call: (Self, AppId, Opts) => (Asked.Push([AppId, Opts]), Answer)})
	try {
		KeepAwakeLibraryOwner.host := 0
		AssertTrue(KeepAwakeLibraryOpen("row", 3))
		AssertTrue(KeepAwakeLibraryOwner.host == State.Page, "the window is kept")
		AssertEqual(1, Asked.Length)
		AssertEqual("keep_awake_library", Asked[1][1])
		AssertEqual(true, Asked[1][2]["RunsWhilePaused"], "a settings window works while paused")
		Asked[1][2]["OnMessage"].Call(State.Page, Map("action", "close"))
		AssertEqual(1, State.Page.Closed, "the page's messages reach the window")
		AssertEqual(0, State.Logs.Length)
		Answer := ""
		KeepAwakeLibraryOwner.host := "previous"
		AssertFalse(KeepAwakeLibraryOpen())
		AssertEqual("previous", KeepAwakeLibraryOwner.host)
		AssertTrue(_TKWH_Logged(State, "warn KeepAwakeLibrary: The anti-sleep library window could not be opened."))
	} finally WebViewHost.DefineProp("TryOpen", Saved)
}
Test("keep-awake library: the menu row opens the window (keep-awake-library-open)", () => _TKWH_Run(_TKWJ_Open))

_TKWJ_PageGone(State) {
	Gone := {}
	Gone.DefineProp("Eval", {Call: _TKWJ_Raise})
	_KALPush(Gone, "onDoc", Map())
	AssertTrue(_TKWH_Logged(State,
		"error KeepAwakeLibrary: The onDoc payload could not reach the page: the page is gone."))
}
_TKWJ_Raise(Self, Js) {
	throw Error("the page is gone")
}
Test("keep-awake library: a page that is gone is logged (keep-awake-library-push)",
	() => _TKWH_Run(_TKWJ_PageGone))

_TKWJ_Ready(State) {
	_TKWH_WriteBytes(State.Images . "\button.png", _TKWH_Png("a"))
	_KALMessage(State.Page, Map("action", "ready"))
	AssertEqual(1, State.Page.Scripts.Length)
	AssertTrue(InStr(State.Page.Scripts[1], '"keep_awake":true'), "the switches reach the page as booleans")
	Data := _TKWH_Payload(State.Page.Scripts[1], "initData")
	AssertEqual("windows", Data["os"])
	AssertEqual(0.92, Data["defaults"]["threshold"])
	AssertEqual("auto_click", Data["defaults"]["library_folder"])
	AssertEqual("one", Data["doc"]["active"])
	AssertEqual(2, Data["doc"]["presets"].Length)
	AssertEqual(_TKWH_Base64(State.Images . "\button.png"), Data["thumbnails"]["button.png"])
	Strings := Data["strings"]
	Keys := _KALData()["page_keys"]
	for Name in Keys
		AssertEqual(t("keepawake.library." . Name), Strings["keepawake.library." . Name], Name)
	for Key in ["keepawake.preset.simple", "keepawake.preset.vscode"]
		AssertEqual(t(Key), Strings[Key], "a starter's name is translated")
	AssertEqual(Keys.Length + 2, Strings.Count)
}
Test("keep-awake library: the page receives its strings, defaults and document (keep-awake-library-ready)",
	() => _TKWH_Run(_TKWJ_Ready))

_TKWJ_Ask(State, Op, Args) {
	State.Page.Scripts := []
	_KALMessage(State.Page, Map("action", "edit", "op", Op, "args", Args))
	AssertEqual(1, State.Page.Scripts.Length, Op . " is answered once")
	return _TKWH_Payload(State.Page.Scripts[1], "onDoc")
}

_TKWJ_Edits(State) {
	Steps := [["set_active", ["two"]], ["set_switch", ["two", "auto_click", 1]], ["duplicate", ["two", "d", "Dup"]],
		["rename", ["d", "Named"]], ["set_apps", ["d", "windows", ["Z.exe"]]],
		["put_target", ["d", "texts", _TKPV_Text("id", "added")]], ["remove_target", ["d", "word"]],
		["add", [_TKPV_Preset("id", "extra")]], ["remove", ["extra"]]]
	for Step in Steps {
		Answer := _TKWJ_Ask(State, Step[1], Step[2])
		AssertEqual(1, Answer["ok"], Step[1])
		AssertFalse(Answer.Has("reason"), Step[1] . " has no refusal")
		AssertTrue(Answer.Has("doc") && Answer.Has("thumbnails"), Step[1] . " brings the new document")
	}
	AssertEqual("two", Answer["doc"]["active"])
	AssertEqual(3, Answer["doc"]["presets"].Length)
	Added := Answer["doc"]["presets"][3]
	AssertEqual("Named", Added["name"])
	AssertEqual(1, Added["auto_click"])
	AssertEqual("Z.exe", Added["allowed_apps"]["windows"][1])
	AssertEqual("added", Added["texts"][1]["id"])
	AssertEqual(1, Added["texts"].Length)
	AssertEqual(Steps.Length, State.Rebuilds, "each saved edit redraws the menu")
	AssertEqual("Named", JsonParse(FileRead(State.Index, "UTF-8"))["presets"][3]["name"], "and is written")
	Answer := _TKWJ_Ask(State, "set_active", ["ghost"])
	AssertEqual(0, Answer["ok"])
	AssertEqual("preset_unknown", Answer["reason"])
}
Test("keep-awake library: each edit the page asks for is applied (keep-awake-library-edits)",
	() => _TKWH_Run(_TKWJ_Edits))

_TKWJ_Refused(State, Op, Args) {
	State.Logs := []
	Answer := _TKWJ_Ask(State, Op, Args)
	AssertEqual(0, Answer["ok"], Op)
	AssertEqual("invalid_request", Answer["reason"], Op)
	AssertEqual("one", Answer["doc"]["active"])
	AssertEqual(1, State.Logs.Length)
	AssertEqual("warn KeepAwakeLibrary: The library window asked for an edit it may not make: " . Op . ".",
		State.Logs[1])
}

_TKWJ_ForbiddenEdits(State) {
	_TKWJ_Refused(State, "nothing", [])
	_TKWJ_Refused(State, "set_active", ["two", "three"])
	_TKWJ_Refused(State, "set_active", [])
	_TKWJ_Refused(State, "set_active", "two")
	_TKWJ_Refused(State, "set_active", Map())
	; The shared data and the Windows store must both know an edit.
	KeepAwakeLibraryOwner.data := Map("edits", Map("unported", 1))
	_TKWJ_Refused(State, "unported", ["two"])
	_TKWJ_Refused(State, "set_active", ["two"])
	State.Logs := []
	State.Page.Scripts := []
	_KALMessage(State.Page, Map("action", "edit"))
	AssertEqual("invalid_request", _TKWH_Payload(State.Page.Scripts[1], "onDoc")["reason"], "a bare edit")
	AssertTrue(_TKWH_Logged(State,
		"warn KeepAwakeLibrary: The library window asked for an edit it may not make: ."))
	AssertEqual(0, State.Rebuilds)
}
Test("keep-awake library: an edit the page may not make is refused (keep-awake-library-forbidden-edit)",
	() => _TKWH_Run(_TKWJ_ForbiddenEdits))

_TKWJ_Messages(State) {
	Picked := []
	_TKWH_Replace(State, Ui_FileSelect, (Self, Options, Root, Title, Filter) => (Picked.Push(Title), ""))
	_KALMessage(State.Page, Map("action", "export", "preset", "ghost"))
	AssertEqual("preset_unknown", _TKWH_Payload(State.Page.Scripts[1], "onExported")["reason"])
	_KALMessage(State.Page, Map("action", "import"))
	AssertEqual(t("keepawake.library.import"), Picked[1])
	_KALMessage(State.Page, Map("action", "add_image", "preset", "one", "source", "file"))
	AssertEqual("cancelled", _TKWH_Payload(State.Page.Scripts[2], "onImage")["reason"])
	AssertEqual(1, State.VisionStarts, "an image asks for the screen vision, which the harness never starts")
	AssertEqual("closed", _KALMessage(State.Page, Map("action", "close")))
	AssertEqual(2, State.Page.Scripts.Length)
	_KALMessage(State.Page, Map())
	AssertEqual("invalid_request", _TKWH_Payload(State.Page.Scripts[3], "onFailure")["reason"])
	AssertTrue(_TKWH_Logged(State, "warn KeepAwakeLibrary: The library window sent an unknown action ''."))
}
Test("keep-awake library: each page message does what it names (keep-awake-library-messages)",
	() => _TKWH_Run(_TKWJ_Messages))
