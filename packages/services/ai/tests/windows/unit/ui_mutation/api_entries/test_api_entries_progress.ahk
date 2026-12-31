; tests/unit/ai/ui_mutation/test_api_entries_progress.ahk

; ==============================================================================
; MODULE: API Entry Mutation Tests: validation notice and probe progress
; DESCRIPTION:
; Drives the save-time validation callback with real auxiliary owners and a
; recorded notifier, and the probe progress with a recorded window in place of
; the native one: its content, its pulse, its cancellation, and who owns it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk
#Include api_entries_support.ahk





; =======================================
; =======================================
; ======= 1/ Saved entry currency =======
; =======================================
; =======================================

_APIENT_SavedCurrent() {
	_APIENT_WithOwners(() => _APIENT_WithMenu(Map("api_entries", [_APIENT_Entry("a"), _APIENT_Entry("b")]), _Body))
	_Body() {
		global _LLM_Menu
		MenuOwner := _LLM_Menu, Generation := LLM_AuxGeneration()
		Owner := LLM_AuxBegin("api_validation:b")
		Expected := _APIENT_Entry("b")
		Check := (Args*) => _LLM_Menu_SavedApiEntryCurrent(Args*)
		AssertEqual(true, Check(Owner, MenuOwner, Expected, Generation), "the saved entry is current")
		AssertEqual(false, _APIENT_WhilePaused(() => Check(Owner, MenuOwner, Expected, Generation)), "paused")
		AssertEqual(false, Check(Owner, MenuOwner.Clone(), Expected, Generation), "an equal menu is another menu")
		AssertEqual(false, Check(Owner, MenuOwner, Expected, Generation + 1), "another generation")
		AssertEqual(false, Check(Owner.Clone(), MenuOwner, Expected, Generation), "another owner")
		AssertEqual(false, Check(Owner, MenuOwner, "no Map", Generation))
		AssertEqual(false, Check(Owner, MenuOwner, _APIENT_Entry("c"), Generation), "an absent entry")
		for Field in ["Name", "Provider", "BaseUrl", "Token", "Model"] {
			Changed := _APIENT_Entry("b")
			Changed[Field] .= "x"
			AssertEqual(false, Check(Owner, MenuOwner, Changed, Generation), Field . " changed")
			Changed[Field] := StrUpper(_APIENT_Entry("b")[Field])
			AssertEqual(false, Check(Owner, MenuOwner, Changed, Generation), Field . " changed its case")
		}

		; Equal numbers and texts compare equal in AutoHotkey: only text is a field.
		Live := MenuOwner["api_entries"][2], Live["Token"] := 5, Expected["Token"] := "5"
		AssertEqual(false, Check(Owner, MenuOwner, Expected, Generation), "a numeric live field")
		Live["Token"] := "5", Expected["Token"] := 5
		AssertEqual(false, Check(Owner, MenuOwner, Expected, Generation), "a numeric saved field")
		Expected["Token"] := "5"
		AssertEqual(true, Check(Owner, MenuOwner, Expected, Generation))

		MenuOwner["api_entries"].Push(Live)
		AssertEqual(false, Check(Owner, MenuOwner, Expected, Generation), "two entries of one id")
		MenuOwner.Delete("api_entries")
		AssertEqual(false, Check(Owner, MenuOwner, Expected, Generation), "no entry list")
		MenuOwner["api_entries"] := [Live]

		Watched := _APIENT_WatchedMap()
		for Field, Value in Expected
			Watched[Field] := Value
		for Level in [0, 17] {
			Previous := Critical(Level == 0 ? "Off" : Level)
			try {
				Watched.Critical := []
				AssertEqual(true, Check(Owner, MenuOwner, Watched, Generation))
				AssertEqual(Level, A_IsCritical, "the caller's Critical is put back")
			} finally Critical(Previous)
			AssertTrue(Watched.Critical.Length > 0)
			for Seen in Watched.Critical
				AssertTrue(Seen != 0, "the comparison is uninterruptible")
		}
		LLM_AuxFinish(Owner)
		AssertEqual(false, Check(Owner, MenuOwner, Expected, Generation), "a finished owner")
	}
}
Test("api_entries mutation: post-save work needs the exact saved entry", _APIENT_SavedCurrent)





; =====================================
; =====================================
; ======= 2/ Validation outcome =======
; =====================================
; =====================================

_APIENT_InValidation(Body) {
	MenuState := Map("backend", "api", "api_entries", [_APIENT_Entry("a"), _APIENT_Entry("b")])
	_APIENT_WithProviders(_APIENT_Providers(), () => _APIENT_WithOwners(() => _APIENT_WithMenu(MenuState,
		() => Body.Call(MenuState, LLM_AuxBegin("api_validation:b")))))
}

_APIENT_ValidationCallback() {
	_APIENT_InValidation(_Reached.Bind(true, true))
	_APIENT_InValidation(_Reached.Bind(Map("status", 200), true))
	_APIENT_InValidation(_Reached.Bind(false, false))
	_APIENT_InValidation(_Reached.Bind("", false))
	_Reached(Answer, Expected, MenuState, Owner) {
		Heard := []
		Previous := Critical("Off")
		try {
			AssertEqual(true, _LLM_Menu_OnApiValidationDone(Answer, "old name", "b", Owner,
				(Ok, Name) => Heard.Push([Ok, Name, A_IsCritical])))
			AssertEqual(0, A_IsCritical, "the caller's Critical is put back")
		} finally Critical(Previous)
		AssertEqual(1, Heard.Length)
		AssertEqual(3, Heard[1].Length)
		AssertEqual(Expected, Heard[1][1])
		AssertTrue(Heard[1][1] is Integer, "the outcome is a Boolean")
		AssertEqual("chatty/model-b", Heard[1][2], "the entry's name now, not at the save")
		AssertTrue(Heard[1][3] != 0, "the outcome is published uninterruptibly")
		AssertFalse(LLM_AuxIsCurrent(Owner), "the owner is finished")
		AssertEqual(false, _LLM_Menu_OnApiValidationDone(Answer, "n", "b", Owner, (*) => Heard.Push("late")))
		AssertEqual(1, Heard.Length, "one owner publishes once")
	}
}
Test("api_entries mutation: a validation outcome is published once", _APIENT_ValidationCallback)

_APIENT_ValidationRefusals() {
	_APIENT_InValidation((MenuState, Owner) => _APIENT_WhilePaused(() => _Silent(Owner, "paused")))
	_APIENT_InValidation((MenuState, Owner) => (MenuState["backend"] := "ollama", _Silent(Owner, "another backend")))
	_APIENT_InValidation((MenuState, Owner) => (MenuState.Delete("backend"), _Silent(Owner, "no backend")))
	_APIENT_InValidation((MenuState, Owner) => (MenuState["api_entries"].Pop(), _Silent(Owner, "a deleted entry")))
	_APIENT_InValidation((MenuState, Owner) => (MenuState["api_entries"].Push(_APIENT_Entry("b")), _Silent(Owner, "twins")))
	_APIENT_InValidation((MenuState, Owner) => (MenuState.Delete("api_entries"), _Silent(Owner, "no list")))
	_APIENT_InValidation((MenuState, Owner) => _APIENT_WithMenu("no menu", () => _Silent(Owner, "no menu")))
	_Silent(Owner, Why) {
		Heard := []
		AssertEqual(false, _LLM_Menu_OnApiValidationDone(true, "n", "b", Owner, (*) => Heard.Push(1)), Why)
		AssertEqual(0, Heard.Length, Why)
		AssertTrue(LLM_AuxIsCurrent(Owner), Why . ": a refusal leaves the owner to its caller")
		LLM_AuxFinish(Owner)
	}
}
Test("api_entries mutation: a stale validation outcome stays silent", _APIENT_ValidationRefusals)

_APIENT_ValidationNotices() {
	_APIENT_InValidation(_Notice.Bind(true, 0, "menu.llm.api_validated_", 1))
	_APIENT_InValidation(_Notice.Bind(false, 0, "menu.llm.api_unreachable_", 2))
	_APIENT_InValidation(_Notice.Bind(false, 401, "menu.llm.api_key_refused_", 2))
	_Notice(Reachable, Status, Prefix, Flag, MenuState, Owner) {
		if Status
			Owner["http_status"] := Status
		Handler := _LLM_Menu_MakeApiValidationHandler("old name", "b", Owner)
		Shown := _APIENT_Notices(() => AssertEqual(true, Handler.Call(Reachable)))
		AssertEqual(1, Shown.Length)
		AssertEqual(StrReplace(t(Prefix . "body"), "%s", "chatty/model-b"), Shown[1][1])
		AssertContains(Shown[1][1], "chatty/model-b")
		AssertEqual(t(Prefix . "title"), Shown[1][2])
		AssertEqual(Flag, Shown[1][3], "its level, with its sound")
		AssertFalse(LLM_AuxIsCurrent(Owner))
	}
}
Test("api_entries mutation: the validation notice says what happened", _APIENT_ValidationNotices)

_APIENT_FailurePrefix() {
	for Status, Prefix in Map(400, "unreachable_", 401, "key_refused_", 402, "unreachable_", 403, "key_refused_", 404, "unreachable_")
		AssertEqual("menu.llm.api_" . Prefix, _LLM_Menu_ApiValidationFailurePrefix(Map("http_status", Status)), Status)
	AssertEqual("menu.llm.api_unreachable_", _LLM_Menu_ApiValidationFailurePrefix(Map()), "no status")
	AssertEqual("menu.llm.api_unreachable_", _LLM_Menu_ApiValidationFailurePrefix(0), "no owner")
}
Test("api_entries mutation: a refused key is told from a silent address", _APIENT_FailurePrefix)





; =================================
; =================================
; ======= 3/ Probe progress =======
; =================================
; =================================

; What stands in place of the native window, recording what it is given.
class _APIENT_Window {
	__New(Options, Title) {
		this.Options := Options, this.Title := Title
		this.Controls := [], this.Events := Map(), this.Shown := [], this.Destroyed := 0
		this.OnShow := 0, this.DestroyCritical := -1
	}
	Add(Kind, Options, Value) {
		Control := {Kind: Kind, Options: Options, Text: Value, Value: Value, Events: Map()}
		Control.DefineProp("OnEvent", {Call: (This, Name, Callback) => This.Events[Name] := Callback})
		this.Controls.Push(Control)
		return Control
	}
	OnEvent(Name, Callback) => this.Events[Name] := Callback
	Show(Options) {
		this.Shown.Push(Options)
		if HasMethod(this.OnShow, "Call")
			this.OnShow.Call()
	}
	Destroy() {
		this.Destroyed += 1
		this.DestroyCritical := A_IsCritical
	}
}

; Runs Body with every new window replaced; OnCreate sees each one first.
_APIENT_WithWindows(OnCreate, Body) {
	global _LLM_Menu_ApiTestProgress
	Saved := _LLM_Menu_ApiTestProgress
	HadCall := Gui.HasOwnProp("Call")
	SavedCall := HadCall ? Gui.GetOwnPropDesc("Call") : 0
	Windows := []
	Previous := Critical("Off")
	Gui.DefineProp("Call", {Call: _Create})
	_LLM_Menu_ApiTestProgress := Map()
	try _APIENT_WithOwners(() => Body.Call(Windows))
	finally {
		SetTimer(_LLM_Menu_ApiTestProgressTick, 0)
		_LLM_Menu_ApiTestProgress := Saved
		if HadCall
			Gui.DefineProp("Call", SavedCall)
		else
			Gui.DeleteProp("Call")
		Critical(Previous)
	}
	_Create(Cls, Options := "", Title := "") {
		Window := _APIENT_Window(Options, Title)
		Windows.Push(Window)
		if HasMethod(OnCreate, "Call")
			OnCreate.Call(Window)
		return Window
	}
}

; Waits for a condition the pulse must bring, within the suite's settle limit.
_APIENT_Await(Condition) {
	Started := A_TickCount
	while !Condition.Call() && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(10)
	return Condition.Call()
}

; Longer than two pulses: what must not move had time to.
_APIENT_LetPulsesPass() {
	Sleep(2 * TimingsGet("llm", "api_test_progress_tick_ms") + 100)
}

_APIENT_ProgressText() {
	AssertEqual("Cerebras — 62 s / 120 s", _LLM_Menu_ApiTestProgressText("Cerebras", 62999, 120999), "whole seconds only")
	AssertEqual("x — 0 s / 1 s", _LLM_Menu_ApiTestProgressText("x", 999, 1000))
}
Test("api_entries mutation: the progress label", _APIENT_ProgressText)

_APIENT_ProgressWindow() {
	_APIENT_WithWindows(0, _Body)
	_Body(Windows) {
		global _LLM_Menu_ApiTestProgress, LLM_API_TEST_TIMEOUT_MS
		AssertEqual(120000, LLM_API_TEST_TIMEOUT_MS, "a cold model gets two minutes")
		Owner := LLM_AuxBegin("api_test:e"), Before := A_TickCount
		Texts := []
		; The pulse writes the seconds: the first words are read before it runs.
		AssertEqual(true, TestTimersHeld(ShowFirst))
		ShowFirst() {
			Shown := _LLM_Menu_ApiTestProgressShow("e", "Entry", Owner)
			for Control in Windows[1].Controls
				Texts.Push(Control.Text)
			return Shown
		}
		State := _LLM_Menu_ApiTestProgress
		AssertEqual("e", State["entry"])
		AssertEqual("Entry", State["name"])
		AssertEqual(0, State["req_id"])
		AssertTrue(State["owner"] == Owner)
		AssertEqual(120000, State["budget"])
		AssertTrue(State["start"] >= Before && State["start"] <= A_TickCount)

		AssertEqual(1, Windows.Length)
		Window := Windows[1]
		AssertTrue(State["gui"] == Window)
		AssertEqual("", Window.Options)
		AssertEqual(WindowTitle(t("menu.llm.api_window_title")), Window.Title)
		AssertEqual(1, Window.Shown.Length)
		AssertEqual("AutoSize Center", Window.Shown[1])
		AssertEqual(0, Window.Destroyed)
		Expected := [["Text", "w300", "Entry — 0 s / 120 s"], ["Progress", "w300 h16 Range0-100", 0],
			["Button", "w300", t("common.cancel")]]
		AssertEqual(3, Window.Controls.Length)
		for Index, Row in Expected {
			AssertEqual(Row[1], Window.Controls[Index].Kind)
			AssertEqual(Row[2], Window.Controls[Index].Options)
			AssertEqual(Row[3], Texts[Index])
		}
		AssertTrue(State["label"] == Window.Controls[1] && State["bar"] == Window.Controls[2])

		State["start"] := A_TickCount - 60500
		AssertTrue(_APIENT_Await(() => Window.Controls[2].Value == 50), "the pulse fills half the bar at half the budget")
		AssertEqual("Entry — 60 s / 120 s", Window.Controls[1].Text)

		; Another probe takes the place of the first, whose window closes.
		AssertEqual(true, _LLM_Menu_ApiTestProgressShow("f", "Next"), "a progress without an owner is current")
		AssertEqual("", _LLM_Menu_ApiTestProgress["owner"])
		AssertEqual(1, Window.Destroyed)
		AssertEqual(0, Window.DestroyCritical, "closing a window may pump messages")
		AssertEqual(0, Windows[2].Destroyed)
	}
}
Test("api_entries mutation: the progress window and its pulse", _APIENT_ProgressWindow)

; Each way out of the window stops the probe, and only its own.
_APIENT_ProgressCancelEvents() {
	for Name in ["Click", "Close", "Escape"]
		_APIENT_WithWindows(0, _Body.Bind(Name))
	_Body(Name, Windows) {
		global _LLM_Menu_ApiTestProgress
		Owner := LLM_AuxBegin("api_test:e")
		_LLM_Menu_ApiTestProgressShow("e", "Entry", Owner)
		Window := Windows[1]
		Callback := Name == "Click" ? Window.Controls[3].Events["Click"] : Window.Events[Name]
		Lines := _APIENT_Lines(() => AssertEqual(true, Callback.Call(Window, "info")))
		_APIENT_AssertLine(Lines, "INFO", "API test for 'Entry' canceled by the user.")
		AssertFalse(LLM_AuxIsCurrent(Owner), Name)
		AssertEqual(1, Window.Destroyed, Name)
		AssertFalse(_LLM_Menu_ApiTestProgress.Has("entry"), Name)

		Next := LLM_AuxBegin("api_test:e")
		_LLM_Menu_ApiTestProgressShow("e", "Entry", Next)
		AssertEqual(false, Callback.Call(Window, "info"), Name . ": a late event of the old window")
		AssertTrue(LLM_AuxIsCurrent(Next), Name)
		AssertEqual(0, Windows[2].Destroyed, Name)
		LLM_AuxFinish(Next)
	}
}
Test("api_entries mutation: the button, the close box and Escape cancel the probe", _APIENT_ProgressCancelEvents)

; A probe retired while its window opens gets no pulse and leaves no window.
_APIENT_ProgressRetiredWhileOpening() {
	global _LLM_Menu_ApiTestProgress
	Held := {Owner: 0, At: ""}
	Create := (Window) => (Held.At == "create" ? LLM_AuxFinish(Held.Owner) : 0,
		Window.OnShow := () => Held.At == "show" ? LLM_AuxFinish(Held.Owner) : 0)
	for At in ["before", "create", "show"]
		_APIENT_WithWindows(Create, _Body.Bind(At))
	_Body(At, Windows) {
		Held.At := At, Held.Owner := LLM_AuxBegin("api_test:e")
		if At == "before"
			LLM_AuxFinish(Held.Owner)
		Lines := _APIENT_Lines(() => AssertEqual(false, _LLM_Menu_ApiTestProgressShow("e", "Entry", Held.Owner), At))
		AssertEqual(0, Lines.Length, At . ": a retired probe is no failure")
		AssertFalse(_LLM_Menu_ApiTestProgress.Has("entry"), At)
		AssertEqual(At == "before" ? 0 : 1, Windows.Length, At)
		if Windows.Length {
			AssertTrue(Windows[1].Destroyed > 0, At)
			AssertEqual(At == "show" ? 3 : 0, Windows[1].Controls.Length, At)
			AssertEqual(At == "show" ? 1 : 0, Windows[1].Shown.Length, At)
		}
		_APIENT_AssertNoPulse()
	}
}
; Plants a progress of its own and requires that no running pulse touches it.
_APIENT_AssertNoPulse() {
	global _LLM_Menu_ApiTestProgress
	Label := {Text: "untouched"}
	_LLM_Menu_ApiTestProgress := Map("entry", "planted", "name", "n", "start", A_TickCount, "budget", 1000, "label", Label)
	_APIENT_LetPulsesPass()
	AssertEqual("untouched", Label.Text, "no pulse may still run")
	_LLM_Menu_ApiTestProgress := Map()
}
Test("api_entries mutation: a probe retired while its window opens", _APIENT_ProgressRetiredWhileOpening)

; A window that cannot be built is logged; the probe itself goes on.
_APIENT_ProgressWithoutWindow() {
	_APIENT_WithWindows((Window) => _APIENT_RaiseIn("no window station"), _Body)
	_Body(Windows) {
		global _LLM_Menu_ApiTestProgress
		SetTimer(_LLM_Menu_ApiTestProgressTick, 20)
		Lines := _APIENT_Lines(() => AssertEqual(true, _LLM_Menu_ApiTestProgressShow("e", "Entry")))
		_APIENT_AssertLine(Lines, "WARNING", "API test progress unavailable: no window station.")
		AssertEqual("e", _LLM_Menu_ApiTestProgress["entry"], "the probe stays cancellable")
		_APIENT_AssertNoPulse()
	}
}
_APIENT_RaiseIn(Message) {
	throw Error(Message)
}
Test("api_entries mutation: a progress window that cannot open", _APIENT_ProgressWithoutWindow)

_APIENT_ProgressCurrency() {
	_APIENT_WithWindows(0, _Body)
	_Body(Windows) {
		global _LLM_Menu_ApiTestProgress
		Owner := LLM_AuxBegin("api_test:e")
		State := Map("entry", "e", "owner", Owner)
		AssertEqual(false, _LLM_Menu_ApiTestProgressIsCurrent(State), "another progress is shown")
		_LLM_Menu_ApiTestProgress := State
		AssertEqual(true, _LLM_Menu_ApiTestProgressIsCurrent(State))
		LLM_AuxFinish(Owner)
		AssertEqual(false, _LLM_Menu_ApiTestProgressIsCurrent(State), "its owner is finished")
		State["owner"] := ""
		AssertEqual(true, _LLM_Menu_ApiTestProgressIsCurrent(State), "a progress may have no owner")
		State.Delete("owner")
		AssertEqual(true, _LLM_Menu_ApiTestProgressIsCurrent(State))
	}
}
Test("api_entries mutation: which progress is current", _APIENT_ProgressCurrency)

_APIENT_ProgressTicks() {
	_APIENT_WithWindows(0, _Body)
	_Body(Windows) {
		global _LLM_Menu_ApiTestProgress
		Label := {Text: "untouched"}, Bar := {Value: -1}
		_LLM_Menu_ApiTestProgress := Map("name", "n", "start", 0, "budget", 1000, "label", Label, "bar", Bar)
		_LLM_Menu_ApiTestProgressTick(500)
		AssertEqual("untouched", Label.Text, "a state without an entry shows nothing")
		AssertEqual(-1, Bar.Value)
		_LLM_Menu_ApiTestProgress := "no state"
		_LLM_Menu_ApiTestProgressTick(500)

		_LLM_Menu_ApiTestProgress := State := Map("entry", "e", "name", "n", "start", 100, "budget", 1000, "bar", Bar)
		for Now, Expected in Map(100, 0, 105, 0, 110, 1, 1099, 99, 1100, 100, 1200, 100) {
			_LLM_Menu_ApiTestProgressTick(Now)
			AssertEqual(Expected, Bar.Value, "the bar at " . Now)
		}
		State.Delete("bar"), State["label"] := Label
		_LLM_Menu_ApiTestProgressTick(2100)
		AssertEqual("n — 2 s / 1 s", Label.Text, "a label without a bar")
		State["bar"] := Bar, State["budget"] := 1
		_LLM_Menu_ApiTestProgressTick(100)
		AssertEqual(0, Bar.Value)
		_LLM_Menu_ApiTestProgressTick(101)
		AssertEqual(100, Bar.Value, "the smallest budget still counts")
		State.Delete("budget")
		_LLM_Menu_ApiTestProgressTick(1100)
		AssertEqual(0, Bar.Value, "no budget leaves the bar empty")
		AssertEqual("n — 1 s / 0 s", Label.Text)

		State["start"] := A_TickCount - 5500, State["budget"] := 10000
		_LLM_Menu_ApiTestProgressTick()
		AssertEqual("n — 5 s / 10 s", Label.Text, "without a tick, the clock")
	}
}
Test("api_entries mutation: one pulse of the progress", _APIENT_ProgressTicks)

_APIENT_ProgressHides() {
	_APIENT_WithWindows(0, _Body)
	_Body(Windows) {
		global _LLM_Menu_ApiTestProgress
		AssertEqual(false, _LLM_Menu_ApiTestProgressHide(), "nothing is shown")
		_LLM_Menu_ApiTestProgress := "no state"
		AssertEqual(false, _LLM_Menu_ApiTestProgressHide())
		AssertEqual("no state", _LLM_Menu_ApiTestProgress)

		Window := _APIENT_Window("", "")
		State := _APIENT_WatchedMap("entry", "e", "gui", Window)
		_LLM_Menu_ApiTestProgress := State
		AssertEqual(false, _LLM_Menu_ApiTestProgressHide(Map("entry", "e")), "another progress was meant")
		AssertTrue(_LLM_Menu_ApiTestProgress == State)
		AssertEqual(0, Window.Destroyed)

		SetTimer(_LLM_Menu_ApiTestProgressTick, 20)
		State.Critical := []
		AssertEqual(true, _LLM_Menu_ApiTestProgressHide(State))
		AssertTrue(State.Critical[1] != 0, "the state is taken uninterruptibly")
		AssertEqual(0, A_IsCritical, "the caller's Critical is put back")
		AssertEqual(1, Window.Destroyed)
		AssertEqual(0, Window.DestroyCritical, "closing a window may pump messages")
		AssertTrue(_LLM_Menu_ApiTestProgress is Map)
		AssertEqual(0, _LLM_Menu_ApiTestProgress.Count)
		_APIENT_AssertNoPulse()

		_LLM_Menu_ApiTestProgress := Map("entry", "e")
		AssertEqual(true, _LLM_Menu_ApiTestProgressHide(), "a progress without a window")
		AssertEqual(0, _LLM_Menu_ApiTestProgress.Count)
	}
}
Test("api_entries mutation: hiding the progress", _APIENT_ProgressHides)

_APIENT_ProgressCancels() {
	global _LLM_Remote_Async
	Saved := _LLM_Remote_Async
	try _APIENT_WithWindows(0, _Body)
	finally _LLM_Remote_Async := Saved
	_Body(Windows) {
		global _LLM_Menu_ApiTestProgress, _LLM_Remote_Async
		AssertEqual(false, _LLM_Menu_ApiTestProgressCancel(), "nothing is shown")
		_LLM_Menu_ApiTestProgress := "no state"
		AssertEqual(false, _LLM_Menu_ApiTestProgressCancel())

		; Every id carries a request, so canceling a wrong one shows.
		for ReqId, Cancelled in Map(1, true, 7, true, 0, false, -1, false, "text", false) {
			_LLM_Remote_Async := Map(ReqId, Map("cancelled", false))
			Owner := LLM_AuxBegin("api_test:e")
			_LLM_Menu_ApiTestProgress := State := Map("entry", "e", "name", "Entry", "req_id", ReqId, "owner", Owner)
			AssertEqual(false, _LLM_Menu_ApiTestProgressCancel(Map("entry", "e")), "another progress was meant")
			AssertTrue(LLM_AuxIsCurrent(Owner))
			AssertEqual(false, _LLM_Remote_Async[ReqId]["cancelled"])
			AssertEqual(true, _LLM_Menu_ApiTestProgressCancel(State))
			AssertEqual(Cancelled, _LLM_Remote_Async[ReqId]["cancelled"], "request " . ReqId)
			AssertFalse(LLM_AuxIsCurrent(Owner))
			AssertEqual(0, _LLM_Menu_ApiTestProgress.Count)
		}

		; A progress that never got a request, an owner or a name.
		_LLM_Remote_Async := Map(0, Map("cancelled", false), 1, Map("cancelled", false))
		_LLM_Menu_ApiTestProgress := Map("entry", "e")
		Lines := _APIENT_Lines(() => AssertEqual(true, _LLM_Menu_ApiTestProgressCancel()))
		_APIENT_AssertLine(Lines, "INFO", "API test for '' canceled by the user.")
		AssertEqual(1, _APIENT_CountLines(Lines, "canceled by the user"))
		for ReqId in [0, 1]
			AssertEqual(false, _LLM_Remote_Async[ReqId]["cancelled"])
	}
}
Test("api_entries mutation: canceling the probe", _APIENT_ProgressCancels)
