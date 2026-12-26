; tests/unit/hotstrings/engine/sending/test_inline_rules.ahk

; ==============================================================================
; MODULE: Rules of the Address Bar's Completion
; DESCRIPTION:
; When a browser is asked what its address bar completed, how many characters
; are then erased, and what the log says of a browser that does not answer.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with Calls noting every question asked of a browser field of Class.
_HIL_With(Calls, Class, Body) {
	try {
		HSE_InlineCompletionConfigure(Map("ready", () => (Calls.Push("ready"), true), "ask", (Host, OnAnswer) => (Calls.Push("ask"), Calls.Answer := OnAnswer, true),
			"control_class", () => (Calls.Push("class"), Class), "run", (Fn) => (Calls.Push("run"), Fn.Call())))
		return Body.Call()
	} finally HSE_InlineCompletionConfigure(0)
}

_HIL_Host(Exe := "Chrome.exe") => Map("Exe", Exe, "Hwnd", 7)

; What HSE_InlineCompletionWanted answers, and what it asked for that.
_HIL_Wanted(Exe, Erase, Class := "Bar") {
	Calls := []
	Answer := _HIL_With(Calls, Class, () => HSE_InlineCompletionWanted(_HIL_Host(Exe), Erase))
	return Answer . " " . _HUI_Join(Calls)
}





; ===============================
; ===============================
; ======= 1/ The question =======
; ===============================
; ===============================

_HIL_Counts() {
	for Row in [[0, 0, 0], [0, 3, 0], [3, 0, 3], [1, 1, 2], [2, 9, 3]]
		AssertEqual(Row[3], HSE_InlineCompletionBackspaces(Row[1], Row[2]), Row[1] . " typed, " . Row[2] . " selected")
	Words := "ValueError: HSE_InlineCompletionBackspaces expects two non-negative integers."
	for Row in [[-1, 0], ["2", 0], [2, -1], [2, "1"]]
		AssertExact(Words, _EXP_Answer(HSE_InlineCompletionBackspaces.Bind(Row*)))
}
Test("inline rules: one more character is erased for a completion (inline-rules)", _HIL_Counts)

_HIL_Asked() {
	AssertExact("1 class|ready", _HIL_Wanted("Chrome.exe", 1))
	AssertExact("0 ", _HIL_Wanted("app.exe", 1), "another application pays nothing")
	AssertExact("0 ", _HIL_Wanted("chrome.exe", 0), "nor an expansion that erases nothing")
	AssertExact("0 class", _HIL_Wanted("chrome.exe", 1, "Chrome_RenderWidgetHostHWND"), "a page completes nothing")
	AssertTrue(HSE_InlineCompletionHostAsks("chrome.exe", "", 1) == true)
	AssertTrue(HSE_InlineCompletionHostAsks("chrome.exe", "", 0) == false)
	AssertTrue(HSE_InlineCompletionHostAsks("app.exe", "", 1) == false)
	for Row in [[5, "", 1], ["chrome.exe", 5, 1], ["chrome.exe", "", "1"]]
		AssertExact("TypeError: HSE_InlineCompletionHostAsks expects a name, a class and a count.", _EXP_Answer(HSE_InlineCompletionHostAsks.Bind(Row*)))
}
Test("inline rules: only a browser's own field is asked (inline-rules)", _HIL_Asked)

_HIL_WrongPorts() {
	AssertExact("TypeError: HSE_InlineCompletionConfigure expects a Map of ports or 0.", _EXP_Answer(() => HSE_InlineCompletionConfigure(5)))
	AssertExact("ValueError: The inline completion port 'ask' must be callable.",
		_EXP_Answer(() => HSE_InlineCompletionConfigure(Map("ready", () => true, "ask", 5, "control_class", () => "", "run", (Fn) => 0))))
	_HSE_InlineBackoff()["chrome.exe"] := A_TickCount
	HSE_InlineCompletionConfigure(0)
	AssertEqual(0, _HSE_InlineBackoff().Count, "other ports start with no slow browser")
}
Test("inline rules: a wrong port is named (inline-rules)", _HIL_WrongPorts)





; =============================
; =============================
; ======= 2/ The answer =======
; =============================
; =============================

; One question answered with Selected and Status; the erase, the steps and the log.
_HIL_Answer(Selected, Status, Again := false) {
	Calls := [], Lines := [], Owner := Map("Backspaces", 3)
	Say(Level) => (Module, Words, Values*) => Lines.Push(Level . " " . Module . ": " . Format(Words, Values*))
	_HIL_With(Calls, "Bar", () => _HUI_With([[LoggerDebug, Say("debug")], [LoggerInfo, Say("info")], [LoggerWarn, Say("warn")]], Body))
	Body() {
		AssertTrue(HSE_InlineCompletionSchedule(Owner, _HIL_Host(), () => Calls.Push("typed"), 0) == true)
		Calls.Answer.Call(Selected, Status)
		if Again
			Calls.Answer.Call(Selected, Status)
		Calls.Push(HSE_InlineCompletionWanted(_HIL_Host(), 3) ? "asks again" : "left alone")
	}
	return Owner["Backspaces"] . " " . _HUI_Join(Calls) . (Lines.Length ? " " . _HUI_Join(Lines) : "")
}

_HIL_Answers() {
	global _HSE_INLINE_BACKOFF_MS
	AssertExact("3 ask|run|typed|class|ready|asks again", _HIL_Answer(0, "ok"))
	Debug := " debug HSE: An inline completion of 4 character(s) is selected: one more Backspace clears it."
	AssertExact("4 ask|run|typed|class|ready|asks again" . Debug, _HIL_Answer(4, "ok"))
	AssertExact("4 ask|run|typed|class|ready|asks again" . Debug, _HIL_Answer(4, "ok", true), "a second answer types nothing more")
	AssertExact("3 ask|run|typed|class|left alone info HSE: The inline completion of 'Chrome.exe' was not read in time; it is not asked for "
		. _HSE_INLINE_BACKOFF_MS . " ms.", _HIL_Answer(0, "timeout"))
	AssertExact("3 ask|run|typed|class|ready|asks again warn HSE: The inline completion of 'Chrome.exe' could not be read; the exact erase is typed.",
		_HIL_Answer(0, "failed"))
}
Test("inline rules: the expansion is typed once, whatever the browser answers (inline-rules)", _HIL_Answers)

_HIL_SlowBrowser() {
	Calls := []
	_HIL_With(Calls, "Bar", Body)
	Body() {
		global _HSE_INLINE_BACKOFF_MS
		Slow := _HSE_InlineBackoff(), Expired := false
		Slow["chrome.exe"] := 5
		Ask() => _HUI_With([[TickExpired64, (Since, Wait) => (AssertExact("5|" . _HSE_INLINE_BACKOFF_MS, Since . "|" . Wait), Expired)]],
			() => HSE_InlineCompletionWanted(_HIL_Host(), 1))
		AssertTrue(Ask() == false, "a slow browser is left alone")
		AssertTrue(Slow.Has("chrome.exe"))
		Expired := true
		AssertTrue(Ask() == true, "for a while")
		AssertFalse(Slow.Has("chrome.exe"), "then trusted again")
	}
}
Test("inline rules: a slow browser is left alone for a while (inline-rules)", _HIL_SlowBrowser)





; ==============================
; ==============================
; ======= 3/ The desktop =======
; ==============================
; ==============================

_HIL_Desktop() {
	Timers := []
	Clock := [SetTimer, (Fn, Delay) => Timers.Push((Fn == UIASW_WarmStart ? "start" : "other") . " " . Delay)]
	Ready(Idle, Started) => _HUI_With([Clock, [UIASW_IsIdle, () => Idle], [UIASW_IsReady, () => Started]], _HSE_InlineWorkerReady)
	AssertTrue(Ready(true, true) == true)
	AssertTrue(Ready(false, true) == false)
	AssertExact("", _HUI_Join(Timers), "a busy reader is not started twice")
	AssertTrue(Ready(false, false) == false)
	AssertExact("start -1", _HUI_Join(Timers), "one that never ran is started for the next time")
	_HUI_With([Clock], () => _HSE_InlineDefaultPorts()["run"].Call(() => 0))
	AssertExact("start -1|other -1", _HUI_Join(Timers), "and the expansion follows at once")
	for Row in [["Edit", "Edit"], [0, ""]]
		AssertExact(Row[2], _HUI_With([[WIGetFocusedControlToken, () => 7], [_WIReadClassNameLocal, ((Answer, Hwnd) => Answer).Bind(Row[1])]], _HSE_InlineFocusedClass))
	for Row in [["ok", Map("Text", "abc"), "3 ok"], ["ok", Map("Text", 5), "0 ok"], ["ok", Map(), "0 ok"], ["ok", "abc", "0 ok"], ["failed", Map("Text", "abc"), "0 failed"]] {
		Heard := []
		AssertTrue(_HUI_With([[UIASW_Request, _HIL_Request.Bind(Row[1], Row[2])]], () => _HSE_InlineAskWorker(_HIL_Host(), (Length, Status) => Heard.Push(Length . " " . Status))) == true)
		AssertExact(Row[3], _HUI_Join(Heard))
	}
}
Test("inline rules: the reader is started when it is not there (inline-rules)", _HIL_Desktop)

_HIL_Request(Status, Result, Context, OnTerminal) {
	OnTerminal.Call(Status, Context, Result)
	return true
}
