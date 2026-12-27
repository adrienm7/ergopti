; tests/unit/gestures/engine/test_confirmed_action_reports.ahk

; ==============================================================================
; MODULE: Confirmed Action Reports
; DESCRIPTION:
; A destructive gesture asks first: what is asked, what runs after the answer,
; what is refused when its window is gone or the driver paused, and what the
; log then says. The system is a recorder; nothing is closed or emptied.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

; The window snapshots answer Alive in order, then stay as the last one said.
class _GCA_System {
	__New(Answers) {
		this.Answers := Answers
		this.Deferred := [], this.Questions := [], this.Activated := [], this.Released := []
		this.Pause := ""
	}
	Get(Name, Default) => this.Answers.Get(Name, Default)
	ActiveWindow() => this.Get("window", { Hwnd: 11, Pid: 22, Class: "Fixture" })
	Defer(Fn) => this.Deferred.Push(Fn)
	WindowSnapshot(Hwnd) {
		Alive := this.Get("alive", 0)
		Now := (Alive is Array) && Alive.Length ? Alive.RemoveAt(1) : true
		return Now ? { Hwnd: 11, Pid: 22, Class: "Fixture" } : ""
	}
	Ask(Message, Title) {
		this.Questions.Push([Message, Title])
		if this.Get("pauseAtQuestion", false)
			Suspend(true)
		if this.Get("askFails", false)
			throw Error("no question box")
		return this.Get("answer", "OK")
	}
	Activate(Hwnd) {
		this.Activated.Push(Hwnd)
		if this.Get("pauseAtActivation", false)
			Suspend(true)
		return this.Get("activates", true)
	}
	AcquireProcessTarget(Pid) => { Pid: Pid }
	ProcessTargetIsLive(Lease) => true
	ReleaseProcessTarget(Lease) {
		this.Released.Push(Lease.Pid)
		if this.Get("releaseFails", false)
			throw Error("handle already closed")
	}
}

; Invokes Action then answers its deferred question. Result: what each step
; returned, what ran and what was logged.
_GCA_Invoke(Action, Answers := Map(), Paused := false) {
	Run := { System: _GCA_System(Answers), Ran: [], Log: "", Invoked: "unset", Answered: "unset" }
	Note(Name, Binding, Target := 0, Sys := 0) {
		Run.Ran.Push([Name, Binding, Target])
	}
	Steps() {
		Run.Invoked := GestureInvokeAction(Action, "gesture__tap_3", Run.System)
		if Run.System.Deferred.Length {
			if Paused
				Suspend(true)
			Run.Answered := Run.System.Deferred[1].Call()
		}
	}
	Doubles := [[_GestureRunAction, Note], [GestureSysForceQuitTarget,
		(Target, Sys) => { Pid: Answers.Get("pid", 33), Refusal: Answers.Get("refusal", "") }]]
	Was := A_IsSuspended
	try Run.Log := UpdaterLog_Of(() => UpdaterDoubles_With(Doubles, Steps))
	finally Suspend(Was)
	return Run
}





; =============================
; =============================
; ======= 2/ Scenarios ========
; =============================
; =============================

_GCA_Confirmed() {
	Run := _GCA_Invoke("empty_trash")
	AssertEqual("", Run.Invoked, "the gesture returns at once")
	AssertEqual(1, Run.System.Questions.Length)
	AssertEqual(StrReplace(t("dialog.confirm_action.message"), "{1}", _GestureActionLabel("empty_trash")),
		Run.System.Questions[1][1])
	AssertContains(Run.System.Questions[1][1], _GestureActionLabel("empty_trash"))
	AssertEqual(t("dialog.confirm_action.title"), Run.System.Questions[1][2])
	AssertEqual(1, Run.System.Activated.Length, "the window gets its focus back")
	AssertEqual(1, Run.Ran.Length)
	AssertEqual("empty_trash", Run.Ran[1][1])
	AssertEqual("gesture__tap_3", Run.Ran[1][2])
	AssertContains(Run.Log, "was confirmed.")
}
Test("gestures: a confirmed destructive action asks, restores focus and runs once (gesture-confirm)",
	_GCA_Confirmed)

_GCA_NotRun(Action, Answers, Said, Paused := false) {
	Run := _GCA_Invoke(Action, Answers, Paused)
	AssertEqual(0, Run.Ran.Length, "must not run: " . Said)
	AssertContains(Run.Log, Said)
	return Run
}

_GCA_Refusals() {
	_GCA_NotRun("empty_trash", Map("answer", "Cancel"), "at its confirmation")
	Run := _GCA_NotRun("empty_trash", Map(), "canceled before its confirmation", true)
	AssertTrue(Run.Answered == false)
	AssertEqual(0, Run.System.Questions.Length, "a paused driver asks nothing")
	_GCA_NotRun("empty_trash", Map("pauseAtQuestion", true), "was confirmed while the script was suspended")
	Run := _GCA_NotRun("empty_trash", Map("pauseAtActivation", true), "after focus restoration")
	AssertTrue(Run.Answered == false)
	Run := _GCA_NotRun("empty_trash", Map("askFails", true), "no question box")
	AssertTrue(Run.Answered == false)
}
Test("gestures: a canceled or paused confirmation runs nothing and says why (gesture-confirm)",
	_GCA_Refusals)

_GCA_WindowGone() {
	Run := _GCA_NotRun("unblock_file_selection", Map("alive", [false]), "refused before confirmation")
	AssertTrue(Run.Invoked == false)
	AssertEqual(0, Run.System.Deferred.Length)
	Run := _GCA_NotRun("unblock_file_selection", Map("alive", [true, false]), "refused before its question")
	AssertTrue(Run.Answered == false)
	AssertEqual(0, Run.System.Questions.Length)
	Run := _GCA_NotRun("unblock_file_selection", Map("alive", [true, true, false]), "refused after its question")
	AssertTrue(Run.Answered == false)
	Run := _GCA_NotRun("unblock_file_selection", Map("alive", [true, true, true, false]),
		"refused after focus restoration")
	AssertTrue(Run.Answered == false)
	_GCA_NotRun("unblock_file_selection", Map("activates", false), "could not be reactivated — not run")
	Run := _GCA_Invoke("empty_trash", Map("activates", false))
	AssertEqual(1, Run.Ran.Length, "an action that reads no window still runs")
	AssertContains(Run.Log, "could not be reactivated.")
}
Test("gestures: an action on the active window runs only on the window it was asked from (gesture-confirm)",
	_GCA_WindowGone)

_GCA_ForceQuit() {
	Run := _GCA_Invoke("force_quit_frontmost")
	AssertEqual(1, Run.Ran.Length)
	AssertEqual(33, Run.Ran[1][3].TargetPid)
	AssertEqual(1, Run.System.Released.Length, "the process handle is released once")
	Run := _GCA_NotRun("force_quit_frontmost", Map("refusal", "it is the desktop"), "it is the desktop")
	AssertTrue(Run.Invoked == false)
	AssertEqual(0, Run.System.Deferred.Length)
	Run := _GCA_NotRun("force_quit_frontmost", Map("alive", [true, false]), "acquired process target")
	AssertTrue(Run.Invoked == false)
	AssertEqual(1, Run.System.Released.Length, "a refused target keeps no handle")
	Run := _GCA_Invoke("force_quit_frontmost", Map("releaseFails", true))
	AssertContains(Run.Log, "handle already closed")
}
Test("gestures: force quit holds one process handle and always releases it (gesture-confirm)",
	_GCA_ForceQuit)

_GCA_Windows() {
	for Window in ["", { Hwnd: 0, Pid: 2, Class: "a" }, { Hwnd: "1", Pid: 2, Class: "a" },
			{ Hwnd: 1, Pid: 0, Class: "a" }, { Hwnd: 1, Pid: "2", Class: "a" },
			{ Hwnd: 1, Pid: 2, Class: "" }, { Hwnd: 1, Pid: 2, Class: 5 }]
		AssertEqual("", _GestureCopyWindowSnapshot(Window), "not a window that can be targeted")
	for Partial in [{ Pid: 2, Class: "a" }, { Hwnd: 1, Class: "a" }, { Hwnd: 1, Pid: 2 }]
		AssertThrows(_GestureCopyWindowSnapshot.Bind(Partial), "an incomplete adapter answer is a defect")
	Copy := _GestureCopyWindowSnapshot({ Hwnd: 1, Pid: 1, Class: "a" })
	AssertEqual(1, Copy.Hwnd)
	AssertEqual(1, Copy.Pid)
	AssertEqual("a", Copy.Class)
	AssertFalse(_GestureConfirmedTargetIsLive("", 0), "no target is not a live one")
}
Test("gestures: only a complete window can be targeted (gesture-confirm)", _GCA_Windows)

_GCA_Unknown() {
	Run := _GCA_Invoke("no_such_action")
	AssertEqual("", Run.Invoked)
	AssertEqual(0, Run.Ran.Length)
	AssertEqual("", Run.Log)
}
Test("gestures: an unknown action does nothing (gesture-confirm)", _GCA_Unknown)

_GCA_Contained() {
	global GESTURE_ACTIONS
	Received := []
	Boom(*) {
		throw Error("action broke")
	}
	try {
		GESTURE_ACTIONS["_gca_probe"] := { Fn: Boom }
		Log := UpdaterLog_Of(() => Received.Push(_GestureRunAction("_gca_probe", "gesture__tap_3")))
		AssertContains(Log, "action broke")
		AssertContains(Log, "gesture__tap_3")
		GESTURE_ACTIONS["_gca_probe"] := { Fn: () => "done" }
		AssertEqual("done", _GestureRunAction("_gca_probe", "gesture__tap_3"), "its result is returned")
		for Name in ["left_click_toggle", "right_click_toggle"] {
			Saved := GESTURE_ACTIONS[Name]
			try {
				GESTURE_ACTIONS[Name] := { Fn: (Binding) => Binding }
				AssertEqual("gesture__tap_3", _GestureRunAction(Name, "gesture__tap_3"), "a held click knows its binding")
			} finally GESTURE_ACTIONS[Name] := Saved
		}
	} finally GESTURE_ACTIONS.Delete("_gca_probe")
}
Test("gestures: a failing action is logged and contained (gesture-run)", _GCA_Contained)





; ===============================
; ===============================
; ======= 3/ Screen model =======
; ===============================
; ===============================

_GCA_Vision(Existing, Backends, Answers) {
	global _GestureVisionPromptPorts
	Run := { Picks: [], Asks: [], Result: 0 }
	Pick(Title, Label, Choices, Selected) {
		Run.Picks.Push([Label, Selected])
		return Backends.RemoveAt(1)
	}
	Input(Prompt, Title, Options, Default) {
		Run.Asks.Push([Prompt, Default])
		return Answers.RemoveAt(1)
	}
	Saved := _GestureVisionPromptPorts
	_GestureVisionPromptPorts := Map("pick", Pick, "ask", Input, "refuse", (*) => 0)
	try Run.Result := _GesturePickVision("gesture__tap_3", "llm_screen_full", "the title", Existing)
	finally _GestureVisionPromptPorts := Saved
	return Run
}

_GCA_VisionSteps() {
	Default := LLM_Vision_Config()["default_models"]["local"]
	Run := _GCA_Vision("local|my-model", ["local"], [{ Result: "OK", Value: "other" }])
	AssertEqual("local|other", Run.Result["value"])
	AssertEqual(t("dialog.action_picker.vision_provider_label"), Run.Picks[1][1])
	AssertEqual("local", Run.Picks[1][2], "the stored backend is preselected")
	AssertEqual("my-model", Run.Asks[1][2], "with its stored model")
	AssertEqual(t("dialog.action_picker.vision_model_label") . "`n"
		. StrReplace(t("dialog.action_picker.vision_model_default"), "{1}", Default), Run.Asks[1][1])
	Run := _GCA_Vision("", [""], [])
	AssertTrue(Run.Result == false, "canceling the backend")
	AssertEqual("", Run.Picks[1][2])
	AssertEqual(0, Run.Asks.Length)
	Run := _GCA_Vision("local", ["local"], [{ Result: "Cancel", Value: "typed" }])
	AssertTrue(Run.Result == false, "canceling the model")
	AssertEqual("", Run.Asks[1][2], "a bare backend has no model to edit")
	for Choice in LLM_Vision_BackendChoices() {
		if Choice["defaultModel"] != ""
			continue
		Run := _GCA_Vision("local|my-model", [Choice["value"]], [{ Result: "Cancel", Value: "" }])
		AssertEqual(t("dialog.action_picker.vision_model_label") . "`n"
			. t("dialog.action_picker.vision_model_required"), Run.Asks[1][1])
		AssertEqual("", Run.Asks[1][2], "another backend's model is not proposed")
		break
	}
}
Test("parameters: the screen model step shows the default or says one is required (gesture-parameter-vision)",
	_GCA_VisionSteps)
