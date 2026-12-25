; tests/unit/ai/ui_mutation/test_editor_opening.ahk

; ==============================================================================
; MODULE: Prompt Editor Opening Mutation Tests
; DESCRIPTION:
; Drives _PromptEdWeb_TryOpen over passive window and browser boundaries: the
; complete construction, every refusal, and a cancellation at each step.
; ==============================================================================

#Requires AutoHotkey v2.0

global _EDM_HAPPY_STEPS := "gui dress add onclose onsize show environment create view settings "
	. "devtools contextmenu statusbar accelerators swipe message navigation mapping seed track script "
	. "url navigate fill focus log-success"

_EdM_Profile(Id := "p1", Batch := false) => Map("id", Id, "label", "Label " . Id,
	"system_single", "Prompt " . Id, "batch", Batch)

; The steps of an opening without the retirement operations that follow it.
_EdM_ForwardSteps() {
	global _EdM
	Forward := []
	for Name in _EdM.Steps
		if !(Name ~= "^(hide|close|destroy|release-.*|log-error|log-warn)$")
			Forward.Push(Name)
	return _EdM_Join(Forward)
}

_EdM_OpenComplete(State) {
	global _PromptEdWeb_Gui, _PromptEdWeb_Controller, _PromptEdWeb_WebView, _PromptEdWeb_ResetDone
	global _PromptEdWeb_MsgSub, _PromptEdWeb_NavSub, _PromptEdWeb_OpeningSource, _PromptEdWeb_EditId
	global _VendorDir, _SharedDir, _EDM_HAPPY_STEPS
	_PromptEdWeb_ResetDone := true
	AssertEqual(1, _PromptEdWeb_TryOpen(_EdM_Profile()), "a completed opening reports true")
	AssertEqual(_EDM_HAPPY_STEPS, _EdM_Join(State.Steps), "the construction order, with nothing retired")
	AssertEqual("prompt editor", State.Surface)
	AssertEqual(1, State.Captures, "no opening source was given, so it is captured once")
	AssertTrue(_PromptEdWeb_OpeningSource == State.Source)
	AssertEqual("p1", _PromptEdWeb_EditId)
	AssertEqual(0, _PromptEdWeb_ResetDone, "a new window re-arms the reset")
	AssertEqual("+Resize +MinSize480x360", State.GuiArgs[1])
	AssertEqual("T:prompt_editor.title_edit", State.GuiArgs[2])
	Window := State.Window
	AssertTrue(_PromptEdWeb_Gui == Window)
	AssertEqual(0, Window.MarginX)
	AssertEqual(0, Window.MarginY)
	AssertEqual("Text", Window.Added.Kind)
	AssertEqual("x0 y0 w560 h500", Window.Added.Options)
	AssertEqual("", Window.Added.Text)
	AssertTrue(Window.Events["Close"] == _PromptEdWeb_OnClose)
	AssertTrue(Window.Events["Size"] == _PromptEdWeb_OnResize)
	AssertEqual("w560 h500 Center", Window.Shows[1])
	AssertEqual(_VendorDir . "\64bit\WebView2Loader.dll", State.Data["environment"])
	AssertEqual(4242, State.CreateArgs[1], "the controller is parented to the placeholder")
	AssertEqual("shared-environment", State.CreateArgs[2])
	Controller := State.Controller, View := Controller.View
	for Name in ["AreDevToolsEnabled", "AreDefaultContextMenusEnabled", "IsStatusBarEnabled",
			"AreBrowserAcceleratorKeysEnabled", "IsSwipeNavigationEnabled"]
		AssertEqual(0, View.SettingsObject.Values[Name], Name . " is disabled")
	AssertTrue(View.Handlers["message"] == _PromptEdWeb_OnWebMessage)
	AssertEqual("ergopti.prompteditor", View.Mapping[1])
	AssertEqual(_SharedDir, View.Mapping[2])
	AssertEqual(1, View.Mapping[3])
	AssertTrue(State.Data["track"] == View)
	AssertEqual("SEED", View.Script)
	AssertEqual("URL", View.Url)
	AssertTrue(State.Data["focus"] == Controller)
	AssertTrue(_PromptEdWeb_Controller == Controller)
	AssertTrue(_PromptEdWeb_WebView == View)
	AssertEqual("message", _PromptEdWeb_MsgSub.Name)
	AssertEqual("navigation", _PromptEdWeb_NavSub.Name)
	Success := _EdM_LogsOf("success")
	AssertEqual(1, Success.Length)
	AssertEqual("Prompt editor shown via WebView2 (edit={1}).", Success[1].Text)
	AssertEqual(1, Success[1].Args[1])
	AssertEqual(0, Window.Destroys)
	AssertEqual(0, Controller.Closes)
	AssertEqual(0, A_IsCritical, "the opening leaves Critical as it found it")
	; The bound navigation handler owns this window, so it is accepted only for it.
	View.Handlers["navigation"].Call(0, 0)
	AssertEqual(0, State.Deferred.Length, "a non-Gui fake window cannot pass the navigation owner check")
}
Test("prompt editor mutation: a complete opening builds, configures and keeps its host",
	_EdM_OpeningCase.Bind(_EdM_OpenComplete))

_EdM_OpenNew(State) {
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertEqual("T:prompt_editor.title_new", State.GuiArgs[2])
}
Test("prompt editor mutation: a new profile opens under the creation title",
	_EdM_OpeningCase.Bind(_EdM_OpenNew))

_EdM_OpenGivenSource(State) {
	global _PromptEdWeb_OpeningSource
	Given := Map("name", "given")
	AssertEqual(1, _PromptEdWeb_TryOpen(0, Given))
	AssertEqual(0, State.Captures, "a given opening source is not captured again")
	AssertTrue(_PromptEdWeb_OpeningSource == Given)
}
Test("prompt editor mutation: the caller's opening source is used",
	_EdM_OpeningCase.Bind(_EdM_OpenGivenSource))

_EdM_OpenUnavailable(State) {
	State.Available := false
	AssertEqual(0, _PromptEdWeb_TryOpen(0), "an unavailable WebView2 refuses the opening")
	AssertEqual(0, State.Captures)
	AssertEqual("", _EdM_Join(State.Steps))
	global _PromptEdWeb_EpochSerial
	AssertEqual(0, _PromptEdWeb_EpochSerial, "a refusal begins no context")
}
Test("prompt editor mutation: an unavailable browser refuses before anything is read",
	_EdM_OpeningCase.Bind(_EdM_OpenUnavailable))

_EdM_OpenSourceRefused(Setup, State) {
	global _PromptEdWeb_EpochSerial
	Setup.Call(State)
	AssertEqual(1, _PromptEdWeb_TryOpen(0), "the persistence owner already answered the user")
	AssertEqual(1, State.Failures.Length)
	AssertEqual("the LLM prompt editor", State.Failures[1][1])
	AssertEqual(0, State.Failures[1][2])
	AssertEqual("the opening configuration source is unavailable", State.Failures[1][3])
	AssertEqual(0, _PromptEdWeb_EpochSerial)
	AssertEqual("", _EdM_Join(State.Steps))
}
for _EdM_Name, _EdM_Setup in Map(
		"no source", (State) => State.Source := false,
		"an unbound source", (State) => State.Bound := false)
	Test("prompt editor mutation: " . _EdM_Name . " reports a persistence failure and opens nothing",
		_EdM_OpeningCase.Bind(_EdM_OpenSourceRefused.Bind(_EdM_Setup)))

_EdM_OpenContextRefused(State) {
	; Bound for the first check, unbound when the context is taken.
	_EdM_Unstub(_LLM_Menu_ProfileSourceBound)
	Calls := []
	_EdM_Stub(_LLM_Menu_ProfileSourceBound, (Source) => (Calls.Push(1), Calls.Length == 1))
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertEqual(2, Calls.Length)
	AssertEqual("", _EdM_Join(State.Steps), "no window for a refused context")
	AssertEqual(0, State.Failures.Length)
}
Test("prompt editor mutation: a context refused after the source check opens nothing",
	_EdM_OpeningCase.Bind(_EdM_OpenContextRefused))

_EdM_OpenSuperseded(Change, State) {
	_EdM_Stub(_PromptEdWeb_RetryRetiredHosts, () => Change.Call())
	State.Available := false
	AssertEqual(1, _PromptEdWeb_TryOpen(0), "a superseded opening was already answered")
	AssertFalse(State.HasOwnProp("Surface"), "availability is not even asked")
}
_EdM_BumpSerial() {
	global _PromptEdWeb_EpochSerial
	_PromptEdWeb_EpochSerial += 1
}
_EdM_BumpEpoch() {
	global _PromptEdWeb_ContextEpoch
	_PromptEdWeb_ContextEpoch += 1
}
Test("prompt editor mutation: a serial advanced by retirement supersedes the opening",
	_EdM_OpeningCase.Bind(_EdM_OpenSuperseded.Bind(_EdM_BumpSerial)))
Test("prompt editor mutation: an epoch changed by retirement supersedes the opening",
	_EdM_OpeningCase.Bind(_EdM_OpenSuperseded.Bind(_EdM_BumpEpoch)))

; --- Cancellation at each construction step ---

_EdM_Cancel() {
	_PromptEdWeb_Reset()
}

; Cancels at one step and checks no later construction step ran.
_EdM_CancelAt(Step, State) {
	global _PromptEdWeb_Gui, _PromptEdWeb_Controller, _PromptEdWeb_WebView
	global _PromptEdWeb_MsgSub, _PromptEdWeb_NavSub, _PromptEdWeb_SubscriptionOwner
	global _PromptEdWeb_RetiredHosts, _EDM_HAPPY_STEPS
	State.At[Step] := _EdM_Cancel
	AssertEqual(1, _PromptEdWeb_TryOpen(0), "a cancelled opening reports true")
	; The reading-preference tracking and its page seed share one stretch.
	Last := Step == "track" ? "script" : Step
	Expected := SubStr(_EDM_HAPPY_STEPS, 1, InStr(" " . _EDM_HAPPY_STEPS . " ", " " . Last . " ") + StrLen(Last) - 1)
	AssertEqual(Expected, _EdM_ForwardSteps(), "nothing is built after the cancellation at " . Step)
	AssertEqual(0, State.Refusals.Length)
	if Step != "log-success" && Step != "focus" && Step != "fill" && Step != "navigate" && Step != "url" {
		AssertEqual(1, State.Window.Destroys, "the cancelled window is destroyed once")
		if State.Controller is Object
			AssertEqual(1, State.Controller.Closes, "the cancelled controller is closed once")
	} else {
		AssertEqual(1, State.Controller.Closes, "the installed controller is retired by the cancellation")
		AssertEqual(1, State.Window.Destroys)
	}
	AssertEqual(0, _PromptEdWeb_Gui)
	AssertFalse(IsSet(_PromptEdWeb_Controller))
	AssertFalse(IsSet(_PromptEdWeb_WebView))
	AssertFalse(IsSet(_PromptEdWeb_MsgSub))
	AssertFalse(IsSet(_PromptEdWeb_NavSub))
	AssertEqual(0, _PromptEdWeb_SubscriptionOwner)
	AssertEqual(0, _PromptEdWeb_RetiredHosts.Length)
	AssertEqual(0, A_IsCritical)
}

; A cancellation before the window is published can only be a newer context.
_EdM_Advance() {
	_PromptEdWeb_BeginContext(0)
}

_EdM_AdvanceBeforeShow(Step, Expected, State) {
	global _PromptEdWeb_Gui
	State.At[Step] := _EdM_Advance
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertEqual(Expected, _EdM_Join(State.Steps), "a newer context stops the older constructor")
	AssertEqual(1, State.Window.Destroys)
	AssertEqual(0, _PromptEdWeb_Gui, "an outdated window is never published")
}
for _EdM_Step_, _EdM_Expected in Map(
		"gui", "gui destroy",
		"onsize", "gui dress add onclose onsize destroy")
	Test("prompt editor mutation: a newer context at " . _EdM_Step_ . " abandons the unpublished window",
		_EdM_OpeningCase.Bind(_EdM_AdvanceBeforeShow.Bind(_EdM_Step_, _EdM_Expected)))

_EdM_GuiAppearsAtSize(State) {
	global _PromptEdWeb_Gui
	Other := {Hwnd: 1}
	_SetGui() {
		global _PromptEdWeb_Gui
		_PromptEdWeb_Gui := Other
	}
	State.At["onsize"] := _SetGui
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertTrue(_PromptEdWeb_Gui == Other, "a host published meanwhile keeps the singleton")
	AssertEqual("gui dress add onclose onsize destroy", _EdM_Join(State.Steps))
}
Test("prompt editor mutation: a host published during construction is never replaced",
	_EdM_OpeningCase.Bind(_EdM_GuiAppearsAtSize))

for _EdM_Step_ in ["show", "environment", "create", "view", "settings", "devtools", "contextmenu",
		"statusbar", "accelerators", "swipe", "message", "navigation", "mapping", "seed", "track",
		"script", "url", "navigate", "fill", "focus", "log-success"]
	Test("prompt editor mutation: a cancellation at " . _EdM_Step_ . " stops the construction there",
		_EdM_OpeningCase.Bind(_EdM_CancelAt.Bind(_EdM_Step_)))

_EdM_SettingRefused(State) {
	State.ThrowAt["devtools"] := true
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertFalse(InStr(_EdM_Join(State.Steps), "contextmenu") > 0, "the refused settings block ends")
	AssertEqual("URL", State.Controller.View.Url, "a refused setting does not stop the page")
	AssertEqual(0, State.Window.Destroys)
}
Test("prompt editor mutation: a refused browser setting does not block the page",
	_EdM_OpeningCase.Bind(_EdM_SettingRefused))

_EdM_PageCallRefused(Step, State) {
	State.ThrowAt[Step] := true
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertEqual(1, State.Controller.Fills, "the host is still filled")
	AssertEqual(1, _EdM_LogsOf("success").Length)
	AssertEqual(0, State.Window.Destroys)
}
for _EdM_Step_ in ["mapping", "script", "navigate", "fill"]
	Test("prompt editor mutation: a refused " . _EdM_Step_ . " call keeps the opened window",
		_EdM_OpeningCase.Bind(_EdM_PageCallRefused.Bind(_EdM_Step_)))

; --- Failed browser construction ---

_EdM_FactoryRefused(Step, State) {
	global _PromptEdWeb_Gui
	State.ThrowAt[Step] := true
	AssertEqual(0, _PromptEdWeb_TryOpen(0), "a failed browser is the refusal's answer")
	AssertEqual(1, State.Refusals.Length)
	AssertEqual("prompt editor", State.Refusals[1][1])
	AssertEqual("fixture refusal at " . Step, State.Refusals[1][2])
	AssertEqual(1, State.Window.Destroys)
	AssertEqual(0, _PromptEdWeb_Gui)
}
for _EdM_Step_ in ["environment", "create"]
	Test("prompt editor mutation: a refused " . _EdM_Step_ . " tears the window down and tells the user",
		_EdM_OpeningCase.Bind(_EdM_FactoryRefused.Bind(_EdM_Step_)))

_EdM_RetiredFactoryRefused(Step, State) {
	State.At[Step] := _EdM_Cancel
	State.ThrowAt[Step] := true
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertEqual(0, State.Refusals.Length, "a cancelled opening's failure is not reported")
	AssertEqual(1, State.Window.Destroys)
}
for _EdM_Step_ in ["environment", "create"]
	Test("prompt editor mutation: a cancelled " . _EdM_Step_ . " that then fails stays silent",
		_EdM_OpeningCase.Bind(_EdM_RetiredFactoryRefused.Bind(_EdM_Step_)))

_EdM_RefusalSuperseded(State) {
	State.ThrowAt["create"] := true
	State.At["destroy"] := _EdM_Advance
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertEqual(0, State.Refusals.Length, "an old failure cannot answer for a newer context")
}
Test("prompt editor mutation: a failure superseded during teardown is not reported",
	_EdM_OpeningCase.Bind(_EdM_RefusalSuperseded))

_EdM_UnpublishedCloseRefused(State) {
	State.At["view"] := _EdM_Cancel
	State.ThrowAt["close"] := true
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	Errors := _EdM_LogsOf("error")
	AssertEqual(1, Errors.Length)
	AssertEqual("Retired browser cleanup failed: {1}.", Errors[1].Text)
	AssertEqual("fixture refusal at close", Errors[1].Args[1])
	AssertEqual(1, State.Window.Destroys, "the window is destroyed although the browser refused")
}
Test("prompt editor mutation: a refused close of an unpublished browser is logged",
	_EdM_OpeningCase.Bind(_EdM_UnpublishedCloseRefused))

_EdM_SubscriptionRefused(Step, State) {
	global _PromptEdWeb_Gui, _PromptEdWeb_SubscriptionOwner
	State.ThrowAt[Step] := true
	Caught := ""
	try _PromptEdWeb_TryOpen(0)
	catch Error as Failure
		Caught := Failure.Message
	AssertEqual("fixture refusal at " . Step, Caught, "a current startup propagates the SDK refusal")
	AssertEqual(1, State.Controller.Closes)
	AssertEqual(1, State.Window.Destroys)
	AssertEqual(0, _PromptEdWeb_Gui)
	AssertEqual(0, _PromptEdWeb_SubscriptionOwner)
}
for _EdM_Step_ in ["message", "navigation"]
	Test("prompt editor mutation: a refused " . _EdM_Step_ . " subscription retires the host and throws",
		_EdM_OpeningCase.Bind(_EdM_SubscriptionRefused.Bind(_EdM_Step_)))

_EdM_HostSlotTaken(State) {
	global _PromptEdWeb_SubscriptionOwner
	Other := {retired: false, gui: 0}
	_PromptEdWeb_SubscriptionOwner := Other
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertEqual("gui dress add onclose onsize show environment create view close destroy",
		StrReplace(_EdM_Join(State.Steps), " hide", ""), "without a custody record nothing is subscribed")
}
Test("prompt editor mutation: an occupied custody slot abandons the construction",
	_EdM_OpeningCase.Bind(_EdM_HostSlotTaken))

; --- Reusing the open window ---

_EdM_Reopen(State, WithController := true) {
	global _PromptEdWeb_Gui, _PromptEdWeb_Controller
	Window := _EdM_Window()
	State.Window := Window
	_PromptEdWeb_Gui := Window
	if WithController
		_PromptEdWeb_Controller := "kept-controller"
	State.Steps := []
	return Window
}

_EdM_ReuseEdit(State) {
	Window := _EdM_Reopen(State)
	AssertEqual(1, _PromptEdWeb_TryOpen(_EdM_Profile("p2")))
	AssertEqual("log-debug title eval present focus", _EdM_Join(State.Steps))
	AssertEqual("W:T:prompt_editor.title_edit", Window.Title)
	Debug := _EdM_LogsOf("debug")[1]
	AssertEqual("Re-using open editor for profile '{1}' (edit={2}).", Debug.Text)
	AssertEqual("p2", Debug.Args[1])
	AssertEqual("yes", Debug.Args[2])
	AssertContains(State.Scripts[1], '"edit_id":"p2","epoch":1,')
	AssertTrue(State.Data["present"] == Window)
	AssertEqual("kept-controller", State.Data["focus"])
}
Test("prompt editor mutation: a second edit re-points and presents the open window",
	_EdM_OpeningCase.Bind(_EdM_ReuseEdit))

_EdM_ReuseNew(State) {
	Window := _EdM_Reopen(State, false)
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertEqual("log-debug title eval present", _EdM_Join(State.Steps), "no controller, no focus")
	AssertEqual("W:T:prompt_editor.title_new", Window.Title)
	AssertEqual("no", _EdM_LogsOf("debug")[1].Args[2])
}
Test("prompt editor mutation: a new profile re-points a window still being built",
	_EdM_OpeningCase.Bind(_EdM_ReuseNew))

_EdM_ReuseCancelledAt(Step, Expected, State) {
	_EdM_Reopen(State)
	State.At[Step] := _EdM_Cancel
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	Kept := []
	for Name in State.Steps
		if !(Name ~= "^(hide|destroy|close)$")
			Kept.Push(Name)
	AssertEqual(Expected, _EdM_Join(Kept))
}
for _EdM_Step_, _EdM_Expected in Map("log-debug", "log-debug", "title", "log-debug title",
		"eval", "log-debug title eval")
	Test("prompt editor mutation: a re-point cancelled at " . _EdM_Step_ . " stops there",
		_EdM_OpeningCase.Bind(_EdM_ReuseCancelledAt.Bind(_EdM_Step_, _EdM_Expected)))

_EdM_ReuseRetired(State) {
	global _PromptEdWeb_ResetDone
	_EdM_Reopen(State)
	_PromptEdWeb_ResetDone := true
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertEqual("", _EdM_Join(State.Steps), "a retired window is not touched")
}
Test("prompt editor mutation: a retired window is not re-pointed",
	_EdM_OpeningCase.Bind(_EdM_ReuseRetired))

_EdM_ReuseRefused(Step, State) {
	_EdM_Reopen(State)
	State.ThrowAt[Step] := true
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertEqual("log-debug title eval present focus", _EdM_Join(State.Steps),
		"a refused " . Step . " still brings the window forward")
}
for _EdM_Step_ in ["log-debug", "title", "eval"]
	Test("prompt editor mutation: a re-point survives a refused " . _EdM_Step_,
		_EdM_OpeningCase.Bind(_EdM_ReuseRefused.Bind(_EdM_Step_)))
