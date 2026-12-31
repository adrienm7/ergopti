; tests/unit/keyboard/engine/altgr/test_family_foreground_hook.ahk

; ==============================================================================
; MODULE: Following The Window In Front
; DESCRIPTION:
; The hook that tells the driver another window came in front: what Windows is
; asked for, what the driver does with the news, what a refusal leaves, and
; how the hook ends. Windows' two hook functions are answered by the test, so
; none is installed; the callback is the real one, called as Windows calls it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Asking for the news =======
; ======================================
; ======================================

; Runs Body over a Windows that answers Answers (Map of "hook" and "unhook")
; and notes each question in Calls. Every callback made is freed in the end.
_AFFH_World(Answers, Calls, Body) {
	global _AltGrFamilyWinHook, _AltGrFamilyWinCallback
	AssertEqual("0 0", _AltGrFamilyWinHook . " " . _AltGrFamilyWinCallback, "the suite follows no window")
	Install(Args*) => (Calls.Push("hook " . _HUI_Join(Args)), Answers["hook"])
	Remove(Args*) => (Calls.Push("unhook " . _HUI_Join(Args)), Answers["unhook"])
	Note(Level) => (Args*) => Calls.Push(Level)
	Free(Address) {
		Calls.Push("free")
		return (Func.Prototype.GetOwnPropDesc("Call").Call)(CallbackFree, Address)
	}
	try NativeCalls_With([["user32\SetWinEventHook", Install], ["user32\UnhookWinEvent", Remove]],
		() => _HUI_With([[CallbackFree, Free], [LoggerStart, Note("start")],
			[LoggerSuccess, Note("success")], [LoggerError, Note("error")]], Body))
	finally {
		if _AltGrFamilyWinCallback
			CallbackFree(_AltGrFamilyWinCallback)
		_AltGrFamilyWinHook := 0, _AltGrFamilyWinCallback := 0
	}
}

_AFFH_FollowsThenStops() {
	Calls := [], Answers := Map("hook", 4242, "unhook", 1)
	_AFFH_World(Answers, Calls, () => _AFFH_Lifecycle(Calls))
}
_AFFH_Lifecycle(Calls) {
	global _AltGrFamilyWinHook, _AltGrFamilyWinCallback
	AssertTrue(AltGrFamilyStartFollowing() == true, "Windows accepted the hook")
	; EVENT_SYSTEM_FOREGROUND alone, of every process and thread, out of context.
	AssertEqual("start,hook UInt|3|UInt|3|Ptr|0|Ptr|" . _AltGrFamilyWinCallback . "|UInt|0|UInt|0|UInt|0|Ptr,success",
		_HUI_Join(Calls, ","))
	Refused := ""
	try AltGrFamilyStartFollowing()
	catch Error as Refusal
		Refused := Refusal.Message . "|" . Refusal.What
	AssertEqual("The AltGr family already follows the foreground window.|AltGrFamilyStartFollowing", Refused,
		"a second start is refused and says where")
	AssertEqual(3, Calls.Length, "a refused start asks Windows nothing")
	AssertTrue(AltGrFamilyStopFollowing() == true, "Windows removed the hook")
	AssertEqual("unhook Ptr|4242 free", Calls[4] . " " . Calls[5])
	AssertEqual("0 0", _AltGrFamilyWinHook . " " . _AltGrFamilyWinCallback, "nothing is kept")
	AssertTrue(AltGrFamilyStopFollowing() == true, "stopping again finds nothing to do")
	AssertEqual(5, Calls.Length, "and asks Windows nothing")
}
Test("altgr family: following the window in front starts once and stops cleanly", _AFFH_FollowsThenStops)

_AFFH_RefusedHook() {
	Calls := [], Answers := Map("hook", 0, "unhook", 1)
	_AFFH_World(Answers, Calls, () => _AFFH_Refusal(Calls, Answers))
}
_AFFH_Refusal(Calls, Answers) {
	global _AltGrFamilyWinCallback
	AssertTrue(AltGrFamilyStartFollowing() == false, "Windows refused the hook")
	AssertEqual("start free error", Calls[1] . " " . Calls[3] . " " . Calls[4])
	AssertEqual(0, _AltGrFamilyWinCallback, "the callback nobody will call is given back")
	Answers["hook"] := 4243
	AssertTrue(AltGrFamilyStartFollowing(), "a later start can still succeed")
}
Test("altgr family: a hook Windows refuses is reported and leaves nothing behind", _AFFH_RefusedHook)

; A callback left without its hook, or the hook without it, is still followed.
_AFFH_HalfStartedIsStarted() {
	Calls := []
	_AFFH_World(Map("hook", 4242, "unhook", 1), Calls, () => _AFFH_HalfStarted(Calls))
}
_AFFH_HalfStarted(Calls) {
	global _AltGrFamilyWinHook, _AltGrFamilyWinCallback
	AltGrFamilyStartFollowing()
	_AltGrFamilyWinHook := 0
	AssertThrows(AltGrFamilyStartFollowing, "a callback still alive must not be lost")
	AssertTrue(AltGrFamilyStopFollowing())
	AssertEqual("free", Calls[Calls.Length], "the callback alone is given back")
	AssertEqual(4, Calls.Length, "no hook, nothing to remove")
}
Test("altgr family: a callback without its hook is never overwritten", _AFFH_HalfStartedIsStarted)

; Windows may still call a hook it did not remove: its callback must live.
_AFFH_RefusedRemoval() {
	Calls := [], Answers := Map("hook", 4242, "unhook", 0)
	_AFFH_World(Answers, Calls, () => _AFFH_Kept(Calls, Answers))
}
_AFFH_Kept(Calls, Answers) {
	global _AltGrFamilyWinHook, _AltGrFamilyWinCallback
	AltGrFamilyStartFollowing()
	AssertTrue(AltGrFamilyStopFollowing() == false, "Windows kept the hook")
	AssertEqual(4242, _AltGrFamilyWinHook)
	AssertTrue(_AltGrFamilyWinCallback != 0, "the callback stays with the hook")
	AssertEqual(4, Calls.Length, "nothing was freed")
	Answers["unhook"] := 1
	AssertTrue(AltGrFamilyStopFollowing(), "a later stop ends it")
}
Test("altgr family: a hook Windows does not remove keeps its callback", _AFFH_RefusedRemoval)





; ==================================
; ==================================
; ======= 2/ When news comes =======
; ==================================
; ==================================

; Calls the hook's own callback as Windows does; returns what it did, in order.
_AFFH_NewWindow(Overrides) {
	global _AltGrFamilyWinCallback
	Steps := []
	Note(Name) => (Args*) => Steps.Push(Args.Length ? Name . ":" . _HUI_Join(Args) : Name)
	Fakes := [[HotPath_NoteWinEvent, Note("noted")], [GameChatMode_OnForeground, Note("chat")],
		[GameKeys_OnForeground, Note("keys")], [GetForegroundKeyboardLayout, () => _AFFL_KANA],
		[AltGrFamilyFollow, Note("follow")], [LLM_Bridge_OnUserActivity, Note("activity")],
		[LoggerError, (Source, Text, Args*) => Steps.Push("error:" . _HUI_Join(Args))]]
	for Row in Overrides
		Fakes.Push(Row)
	Ring() => DllCall(_AltGrFamilyWinCallback, "Ptr", 4242, "UInt", 3, "Ptr", 77, "Int", 0, "Int", 0, "UInt", 1, "UInt", 2)
	_AFFH_World(Map("hook", 4242, "unhook", 1), [], () => (AltGrFamilyStartFollowing(), _HUI_With(Fakes, Ring)))
	return _HUI_Join(Steps, " ")
}

_AFFH_Throwing(Name) {
	Refuse(*) {
		throw Error(Name . " failed")
	}
	return Refuse
}

_AFFH_EveryOwnerIsTold() {
	Follow := "follow:" . _AFFL_KANA, Activity := "activity:foreground window changed"
	AssertEqual("noted chat keys " . Follow . " " . Activity, _AFFH_NewWindow([]),
		"the game modes decide first, then the AltGr family, then the pending prediction stops")
	AssertEqual("noted chat error:games failed " . Follow . " " . Activity,
		_AFFH_NewWindow([[GameKeys_OnForeground, _AFFH_Throwing("games")]]),
		"game keys that fail are reported and stop nothing")
	AssertEqual("noted chat keys " . Follow . " error:bridge failed",
		_AFFH_NewWindow([[LLM_Bridge_OnUserActivity, _AFFH_Throwing("bridge")]]),
		"a prediction that cannot be stopped is reported")
}
Test("altgr family: another window in front tells the games, the family and the prediction", _AFFH_EveryOwnerIsTold)

; A program that loads the AltGr family alone, without the games and the AI,
; still follows the window in front, and tries again what a held AltGr put off.
_AFFH_AloneSource(Output) => '#Requires AutoHotkey v2.0' . "`n" . '#NoTrayIcon' . "`n" . '#SingleInstance Off' . "`n"
	. '#Warn All, Off' . "`n" . '#ErrorStdOut' . "`n"
	. '#Include ' . _DriverProductionFileForSymbol("AltGrFamilyFollow") . "`n"
	. 'global _ALTGR_LAYOUT_PROBE := Map("hkl", 1, "kana", false, "altgr_level", true), _ALTGR_KANA_FIXUP := false' . "`n"
	. 'global _TH_OwnedPresses, _TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys, HSE_Suppressed' . "`n"
	. 'global Front := 2, Held := false' . "`n"
	. 'HotPath_NoteWinEvent() => 0' . "`n" . 'GetForegroundKeyboardLayout() => Front' . "`n" . 'GetKeyState(*) => Held' . "`n"
	. '_ReadKanaTomlOverride() => ""' . "`n" . 'KS_ProbeAltGrLayout(Hkl) => Map("hkl", Hkl, "valid", true, "kana", true, "altgr_vk", 1)' . "`n"
	. 'LoggerInfo(*) => 0' . "`n" . 'LoggerError(*) => FileAppend("error ", "' . Output . '", "UTF-8-RAW")' . "`n"
	. 'OnError((*) => ExitApp(3))' . "`n" . '_AltGrFamilyOnForeground(0, 0, 0, 0, 0, 0, 0)' . "`n"
	. 'FileAppend(_ALTGR_LAYOUT_PROBE["hkl"] . " " . _ALTGR_KANA_FIXUP, "' . Output . '", "UTF-8-RAW")' . "`n"
	. 'Front := 3, Held := true, AltGrFamilyFollow(3), Held := false, Began := A_TickCount' . "`n"
	. 'while _ALTGR_LAYOUT_PROBE["hkl"] != 3 && A_TickCount - Began < ' . TEST_NATIVE_SETTLE_TIMEOUT_MS . "`n" . 'Sleep(10)' . "`n"
	. 'FileAppend(" then " _ALTGR_LAYOUT_PROBE["hkl"], "' . Output . '", "UTF-8-RAW")' . "`n" . 'ExitApp(0)' . "`n"

_AFFH_FollowsWithoutTheOthers() {
	Base := A_Temp . "\ergopti_altgr_alone_" . ProcessExist() . "_" . A_TickCount
	Script := Base . ".ahk", Output := Base . ".txt"
	try {
		FileAppend(_AFFH_AloneSource(Output), Script, "UTF-8")
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '"', , "Hide")
		AssertEqual("0 2 1 then 3", Code . " " . (FileExist(Output) ? FileRead(Output, "UTF-8-RAW") : ""),
			"the new window's layout, then the next one once AltGr is up")
	} finally {
		for Path in [Script, Output]
			if FileExist(Path)
				FileDelete(Path)
	}
}
Test("altgr family: the window in front is followed without the games and the AI", _AFFH_FollowsWithoutTheOthers)
