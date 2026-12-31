; tests/unit/shortcuts/engine/test_gesture_action_behaviors_outcomes.ahk

; ==============================================================================
; MODULE: Gesture Action Behaviors (Windows)
; DESCRIPTION:
; What the actions do with their stored value and with a refusal of Windows:
; predictions, links, the color picker, the web search, the other monitor and
; the typed keys. Every system call is a recording double.
; ==============================================================================

#Requires AutoHotkey v2.0

_A4ActCase(Body) {
	try Body.Call(_A4Logs())
	finally _A4Unstub()
}

; Stored parameters of bindings: "binding|action" -> value.
_A4Values(Values) {
	_A4Stub(GestureGetActionParameter, (Binding, Name) => Values.Get(Binding . "|" . Name, ""))
}

_A4Assignable(Records) {
	AssertTrue(GestureActionIsAssignable("copy"))
	AssertTrue(GestureActionIsAssignable("none") == true)
	for Name in ["", "no_such_action", 7, Map()]
		AssertTrue(GestureActionIsAssignable(Name) == false, "not assignable")
	AssertTrue(GestureActionIsAssignable("", true) == true, "a tap-hold may pass its key through")
	AssertTrue(GestureActionIsAssignable("x", true) == false)
}
Test("gesture actions: only a registered name is assignable (gesture-behaviors)", _A4ActCase.Bind(_A4Assignable))

_A4Predictions(Records) {
	Asked := [], Parsed := Map("good", Map("profile_id", "p"),
		"full", Map("profile_id", "p", ConfigLeaf.NUM_PREDICTIONS, 3, "translation_target", "en"))
	Live := [false]
	_A4Values(Map("a|llm_prompt_prediction", "good", "b|llm_prompt_prediction", "full",
		"a|llm_live_prompt_toggle", "good", "b|llm_live_prompt_toggle", "full", "|llm_prompt_prediction", "good",
		"|llm_live_prompt_toggle", "good"))
	_A4ByReference(LLM_PromptAction_Parse, _A4Parse.Bind(Parsed))
	_A4Stub(LLM_Menu_TriggerPredictionWith, (Args*) => (Asked.Push(Args), "predicted"))
	_A4Stub(LLM_Engine_LiveIsActive, (*) => Live[1])
	_A4Stub(LLM_Menu_StopLiveMode, (*) => "stopped")
	_A4Stub(LLM_Menu_ToggleLiveMode, (Args*) => (Asked.Push(Args), "toggled"))
	Fire := () => 0
	AssertEqual("predicted", GesturePromptPrediction("a", Fire))
	AssertEqual("p", Asked[1][1])
	AssertEqual(0, Asked[1][2])
	AssertTrue(Asked[1][3] == Fire)
	AssertEqual("", Asked[1][4])
	GesturePromptPrediction("b")
	AssertEqual(3, Asked[2][2])
	AssertEqual(0, Asked[2][3])
	AssertEqual("en", Asked[2][4])
	AssertEqual("predicted", GesturePromptPrediction())
	AssertTrue(GesturePromptPrediction("z") == false)
	AssertContains(_A4LogText(Records), "warn gestures llm_prompt_prediction ignored for binding 'z': unknown.")
	Asked.Length := 0
	AssertEqual("toggled", GestureLivePromptToggle("a"))
	AssertEqual("p", Asked[1][1])
	AssertEqual(0, Asked[1][2])
	AssertEqual("", Asked[1][3])
	GestureLivePromptToggle("b")
	AssertEqual(3, Asked[2][2])
	AssertEqual("en", Asked[2][3])
	AssertEqual("toggled", GestureLivePromptToggle())
	AssertTrue(GestureLivePromptToggle("z") == false)
	AssertContains(_A4LogText(Records), "warn gestures llm_live_prompt_toggle ignored for binding 'z': unknown.")
	Live[1] := true
	AssertEqual("stopped", GestureLivePromptToggle("z"), "live mode can always be left")
}

_A4Parse(Parsed, Self, Value, &Reason) {
	Reason := "unknown"
	return Parsed.Get(Value, 0)
}
Test("gesture actions: a prediction runs the binding's prompt (gesture-behaviors)",
	_A4ActCase.Bind(_A4Predictions))

_A4VisionAndTranslate(Records) {
	Asked := []
	_A4Values(Map("a|llm_screen_full", "backend", "|llm_screen_full", "own",
		"a|llm_translate_selection", "de", "|llm_translate_selection", "it",
		"a|llm_translate_context", "de", "|llm_translate_context", "it", "bad|llm_translate_context", "zz"))
	_A4Stub(LLM_Vision_Trigger, (Args*) => (Asked.Push(Args), "captured"))
	_A4Stub(LLM_Vision_AnswersKey, (Id) => "answers " . Id)
	_A4Stub(LLM_Translate_Trigger, (Value) => (Asked.Push([Value]), "asked"))
	_A4Stub(LLM_Translate_IsValid, (Value) => Value != "zz")
	_A4Stub(LLM_Menu_TriggerPredictionWith, (Args*) => (Asked.Push(Args), "predicted"))
	AssertEqual("captured", GestureScreenVision("llm_screen_full", "a"))
	AssertTrue(Asked[1][1] == LLM_VisionActions()["llm_screen_full"])
	AssertEqual("backend", Asked[1][2])
	AssertEqual("answers llm_screen_full", Asked[1][3])
	GestureScreenVision("llm_screen_full")
	AssertEqual("own", Asked[2][2])
	AssertEqual("asked", GestureTranslateSelection("a"))
	AssertEqual("de", Asked[3][1])
	GestureTranslateSelection()
	AssertEqual("it", Asked[4][1])
	Fire := () => 0
	AssertEqual("predicted", GestureTranslateContext("a", Fire))
	AssertEqual("translate", Asked[5][1])
	AssertEqual(1, Asked[5][2])
	AssertTrue(Asked[5][3] == Fire)
	AssertEqual("de", Asked[5][4])
	GestureTranslateContext()
	AssertEqual(0, Asked[6][3])
	AssertEqual("it", Asked[6][4])
	AssertTrue(GestureTranslateContext("bad") == false)
	AssertEqual(6, Asked.Length, "an invalid language asks nothing")
}
Test("gesture actions: screen and translation use the binding's value (gesture-behaviors)",
	_A4ActCase.Bind(_A4VisionAndTranslate))

; The stored names each validation was asked for.
global _A4Validated := []

_A4Validate(Self, Name, Value, &ErrorText := "") {
	_A4Validated.Push(Name)
	if Value == "good"
		return true
	ErrorText := "not valid"
	return false
}

_A4Links(Records) {
	Opened := [], Notices := [], Failing := [false]
	_A4Values(Map("a|menu_command", "good", "|menu_command", "good", "a|open_url", "good", "|open_url", "good",
		"a|search_web", "good", "|search_web", "good"))
	_A4ByReference(GestureValidateActionParameter, _A4Validate)
	_A4Stub(MenuItemRef_Run, (Reference) => (Opened.Push(Reference), "ran"))
	_A4Stub(Run, (Target) => Failing[1] ? _A4Raise("blocked") : Opened.Push(Target))
	_A4Stub(NotifierSend, (Args*) => Notices.Push(Args))
	_A4Validated.Length := 0
	AssertEqual("ran", GestureRunMenuCommand("a"))
	AssertEqual("menu_command", _A4Validated[1], "checked as a menu reference")
	AssertEqual("ran", GestureRunMenuCommand())
	AssertTrue(GestureRunMenuCommand("z") == false)
	AssertContains(_A4LogText(Records), "warn gestures menu_command ignored for binding 'z': not valid")
	Opened.Length := 0
	_A4Validated.Length := 0
	GestureOpenConfiguredURL("a")
	AssertEqual("open_url", _A4Validated[1], "checked as a link")
	GestureOpenConfiguredURL()
	GestureOpenConfiguredURL("z")
	AssertEqual(2, Opened.Length, "only a valid link is opened")
	AssertContains(_A4LogText(Records), "warn gestures open_url ignored for binding 'z': not valid")
	GestureRunShellTarget("target", "name")
	AssertEqual("target", Opened[3])
	Failing[1] := true
	GestureOpenConfiguredURL("a")
	AssertContains(_A4LogText(Records), "error gestures open_url launch failed for binding 'a': blocked")
	AssertEqual(t("notify.open_url_failed"), Notices[1][1])
	AssertEqual("error", Notices[1][2]["level"])
	GestureRunShellTarget("target", "name")
	AssertContains(_A4LogText(Records), "error gestures name could not open 'target': blocked")
}
Test("gesture actions: a link or menu row is opened only when valid (gesture-behaviors)",
	_A4ActCase.Bind(_A4Links))

_A4ChatGpt(Records) {
	global Features
	Opened := [], Notices := [], Asked := []
	Saved := Features
	Features := Map("shortcuts", Map(ConfigLeaf.CHATGPT_URL, "https://a4.example"))
	try {
		_A4Stub(ValueCheckRequire, (Key, Value) => (Asked.Push(Key), Value))
		_A4Stub(Run, (Target) => Opened.Push(Target))
		_A4Stub(NotifierSend, (Args*) => Notices.Push(Args))
		GestureOpenChatGpt()
		AssertEqual("https://a4.example", Opened[1])
		AssertEqual(ConfigKey.SHORTCUTS_CHATGPT_URL, Asked[1])
		_A4Stub(ValueCheckRequire, (*) => _A4Raise("refused link"))
		GestureOpenChatGpt()
		AssertEqual(1, Opened.Length)
		AssertContains(_A4LogText(Records), "error gestures open_chatgpt failed: refused link")
		AssertEqual(t("notify.open_gpt_failed"), Notices[1][1])
		AssertEqual("error", Notices[1][2]["level"])
	} finally Features := Saved
}
Test("gesture actions: the chat link is checked before it opens (gesture-behaviors)",
	_A4ActCase.Bind(_A4ChatGpt))

_A4MouseAt(Self, &X, &Y) {
	X := 12, Y := 34
}

_A4Color(Records) {
	Written := [], Notices := [], Copies := [true], Read := []
	_A4ByReference(MouseGetPos, _A4MouseAt)
	_A4Stub(PixelGetColor, (Args*) => (Read.Push(Args), "0xAABBCC"))
	_A4Stub(CB_Write, (Text) => (Written.Push(Text), Copies[1]))
	_A4Stub(NotifierSend, (Args*) => Notices.Push(Args))
	GesturePickColor()
	AssertEqual("#aabbcc", Written[1])
	AssertEqual("#aabbcc", Notices[1][1])
	AssertEqual(0, Notices[1][2])
	AssertEqual(12, Read[1][1])
	AssertEqual(34, Read[1][2])
	AssertEqual("RGB", Read[1][3])
	Copies[1] := false
	GesturePickColor()
	AssertContains(_A4LogText(Records), "error gestures GesturePickColor failed: clipboard write failed")
	AssertEqual(t("notify.color_copy_failed"), Notices[2][1])
	AssertEqual("error", Notices[2][2]["level"])
}
Test("gesture actions: the color under the pointer is copied (gesture-behaviors)", _A4ActCase.Bind(_A4Color))

_A4NoteAndSearch(Records) {
	Queued := [], Opened := [], Selected := ["  deux`r`nmots  "], Failing := [false], Asked := []
	_A4Stub(_TakeNoteQueueFromFeatures, (NewLine) => (Queued.Push(NewLine), "queued"))
	AssertEqual("queued", GestureTakeNote("keyboard__n"))
	GestureTakeNote("gesture__tap")
	GestureTakeNote()
	AssertTrue(Queued[1] == true, "a keyboard note starts on a fresh line")
	AssertTrue(Queued[2] == false)
	AssertTrue(Queued[3] == false)
	_A4Values(Map("a|search_web", "good", "|search_web", "good"))
	_A4ByReference(GestureValidateActionParameter, _A4Validate)
	_A4Stub(GetSelectionAsync, (OnReady, *) => (Asked.Push(1), OnReady.Call(Selected[1])))
	_A4Stub(UriEncode, (Text) => "[" . Text . "]")
	_A4Stub(Run, (Target) => Failing[1] ? _A4Raise("no browser") : Opened.Push(Target))
	_A4Validated.Length := 0
	GestureSearchWeb("z")
	AssertEqual("search_web", _A4Validated[1], "checked as a search engine")
	AssertEqual(0, Asked.Length, "an invalid engine captures nothing")
	AssertContains(_A4LogText(Records), "warn gestures search_web ignored for binding 'z': not valid")
	GestureSearchWeb("a")
	GestureSearchWeb()
	AssertEqual(2, Asked.Length)
	_A4Values(Map("a|search_web", "https://s?q=%s"))
	_A4Stub(GestureValidateActionParameter, (*) => true)
	GestureSearchWeb("a")
	AssertEqual("https://s?q=[deux mots]", Opened[Opened.Length])
	Count := Opened.Length
	Selected[1] := "   "
	GestureSearchWeb("a")
	AssertEqual(Count, Opened.Length, "nothing selected searches nothing")
	Selected[1] := "x", Failing[1] := true
	GestureSearchWeb("a")
	AssertContains(_A4LogText(Records), "error gestures search_web launch failed: no browser")
}
Test("gesture actions: a note and a web search (gesture-behaviors)", _A4ActCase.Bind(_A4NoteAndSearch))

_A4MonitorGet(Monitors, Self, Index, &Left, &Top, &Right, &Bottom) {
	Screen := Monitors[Index]
	Left := Screen[1], Top := Screen[2], Right := Screen[3], Bottom := Screen[4]
}

_A4Teleport(Records) {
	Monitors := [[0, 0, 100, 80], [100, 10, 301, 111], [-50, -60, 0, 0]], Count := [3]
	Point := Map("x", 0, "y", 0), Moves := [], Boxes := []
	_A4Stub(MonitorGetCount, (*) => Count[1])
	_A4ByReference(MonitorGet, _A4MonitorGet.Bind(Monitors))
	_A4Stub(MCGetPosStrict, (*) => Point)
	_A4Stub(MCSetPos, (X, Y) => Moves.Push(X . "," . Y))
	_A4Stub(SpotlightMouseAt, (X, Y, Time) => Moves.Push(X . "," . Y . "," . Time))
	_A4Stub(Ui_MsgBox, (Text, *) => Boxes.Push(Text))
	; Each position, its screen, and the center of the screen after it.
	for Where in [[0, 0, "200,60"], [99, 79, "200,60"], [100, 10, "-25,-30"], [300, 110, "-25,-30"],
		[-50, -60, "50,40"], [-1, -1, "50,40"], [100, 9, "200,60"], [301, 50, "200,60"], [50, 80, "200,60"],
		[150, 111, "200,60"]] {
		Point["x"] := Where[1], Point["y"] := Where[2], Moves.Length := 0
		GestureTeleportMouse()
		AssertEqual(Where[3], Moves[1], "from " . Where[1] . "," . Where[2])
		AssertEqual(Where[3] . ",3000", Moves[2])
	}
	Count[1] := 2, Point["x"] := 150, Point["y"] := 20, Moves.Length := 0
	GestureTeleportMouse()
	AssertEqual("50,40", Moves[1], "two screens alternate")
	Count[1] := 1, Moves.Length := 0
	GestureTeleportMouse()
	AssertEqual(0, Moves.Length)
	AssertEqual(t("shortcuts.no_other_monitor"), Boxes[1])
}
Test("gesture actions: the pointer goes to the next screen's center (gesture-behaviors)",
	_A4ActCase.Bind(_A4Teleport))

_A4Keys(Records) {
	Sent := [], Parsed := Map("t", Map("text", "secret", "canonical", "c1"), "k", Map("canonical", "Enter"))
	Release := [true], Emits := [true], Logged := []
	_A4Values(Map("a|send_text", "t", "|send_text", "t", "a|send_key", "k"))
	_A4Stub(GestureActionParameterSpec, (Name) => Name == "send_text" ? "text" : "key")
	_A4Stub(SendKeysParse, (Kind, Value) => Parsed.Get(Value, ""))
	_A4Stub(GestureReleaseOwnedCarrierModifiers, (*) => Release[1])
	_A4Stub(SendKeysEmit, (Kind, Value) => (Sent.Push(Kind . " " . Value["canonical"]), Emits[1]))
	AssertTrue(GestureSendKeys("send_text", "a") == true)
	AssertTrue(GestureSendKeys("send_text") == true)
	AssertTrue(GestureSendKeys("send_key", "a") == true)
	AssertEqual("key Enter", Sent[3])
	Text := _A4LogText(Records)
	AssertContains(Text, "debug gestures send_text for binding 'a' sent 6 character(s).")
	AssertContains(Text, "debug gestures send_key for binding 'a' sent Enter.")
	AssertFalse(InStr(Text, "secret"), "the typed text is never logged")
	AssertTrue(GestureSendKeys("send_key", "z") == false)
	AssertContains(_A4LogText(Records), "warn gestures send_key ignored for binding 'z': no valid value")
	Release[1] := false
	AssertTrue(GestureSendKeys("send_key", "a") == false)
	AssertEqual(3, Sent.Length, "nothing is sent while the carrier keys are held")
	Release[1] := true, Emits[1] := false
	AssertTrue(GestureSendKeys("send_key", "a") == false)
	AssertContains(_A4LogText(Records), "error gestures send_key for binding 'a' was not sent.")
}
Test("gesture actions: a binding's keys are sent once the carrier is up (gesture-behaviors)",
	_A4ActCase.Bind(_A4Keys))

; Only the active window has this area.
_A4Area(Sizes, Self, &X, &Y, &W, &H, Title) {
	X := 1, Y := 2, W := Title == "A" ? Sizes[1] : 0, H := Sizes[2]
}

_A4Instant(Records) {
	Sizes := [30, 40], Captures := [], Notices := []
	_A4ByReference(WinGetPos, _A4Area.Bind(Sizes))
	_A4Stub(GestureScreenshotPath, (*) => "C:\a4\shot.png")
	_A4Stub(GestureCaptureRegion, (Args*) => Captures.Push(Args))
	_A4Stub(NotifierSend, (Args*) => Notices.Push(Args))
	GestureScreenshotInstant()
	AssertEqual(1, Captures[1][1])
	AssertEqual(2, Captures[1][2])
	AssertEqual(30, Captures[1][3])
	AssertEqual(40, Captures[1][4])
	AssertEqual("save", Captures[1][5])
	AssertEqual("C:\a4\shot.png", Captures[1][6])
	AssertContains(_A4LogText(Records), "start gestures Capturing screen to 'C:\a4\shot.png'")
	Done := []
	_A4Stub(GestureScreenshotComplete, (Args*) => Done.Push(Args))
	Captures[1][7].Call()
	AssertEqual("Instant", Done[1][1])
	AssertEqual("save", Done[1][2])
	AssertEqual("C:\a4\shot.png", Done[1][3])
	for Flat in [[0, 40], [30, 0]] {
		Sizes[1] := Flat[1], Sizes[2] := Flat[2], Notices.Length := 0
		GestureScreenshotInstant()
		AssertEqual(1, Captures.Length, "a window with no area is not captured")
		AssertEqual(t("shortcuts.no_active_window"), Notices[1][1])
		AssertEqual(t("shortcuts.screenshot_title"), Notices[1][2]["title"])
		AssertEqual("error", Notices[1][2]["level"])
	}
	Sizes[1] := 5, Sizes[2] := 5, Notices.Length := 0
	_A4Stub(GestureCaptureRegion, (*) => _A4Raise("no worker"))
	GestureScreenshotInstant()
	AssertContains(_A4LogText(Records), "error gestures GestureScreenshotInstant launch failed: no worker")
	AssertEqual(t("notify.screenshot_start_failed"), Notices[1][1])
	AssertEqual("error", Notices[1][2]["level"])
}
Test("gesture actions: an instant capture saves the active window (gesture-behaviors)",
	_A4ActCase.Bind(_A4Instant))
