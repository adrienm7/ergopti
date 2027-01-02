; tests/fixtures/metrics/private/clipboard_capture_body.ahk

; ==============================================================================
; MODULE: Clipboard Capture Child
; DESCRIPTION:
; What the metrics keep of a copy and of a paste: an application, a kind and a
; count, never a text. The clipboard, the keys and the sink are recorded doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../child_watch.ahk
#Include ../../../../core/logger/engine/tick_count.ahk
#Include ../../../../metrics/engine/capture/clipboard.ahk

; The native doubles below also take the harness's own timer away
SetTimer(() => ExitApp(3), -EnvGet("ERGOPTI_TEST_SETTLE_MS"))





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class Keystats {
	static initialized := true
	static session_app := "app.exe"
	static session_title := "Title"
	static lifecycle_generation := 3
}

class HookDispatcherConst {
	static EVT_KB_DOWN := "down"
}

class HookDispatcher {
	static Register(Event, Callback) => Called("register", Event, Callback)
	static Unregister(Event, Callback) => Called("unregister", Event, Callback)
}

DllCall(Name, Args*) => Called(Name, Args*)
CB_Listen(Callback, Count := 1) => Called("watch", Callback, Count, A_IsCritical ? "alone" : "open")
GetKeyState(Name) => Child.answers.Get("key " . Name, 0)
CB_ConsumeOwnedChange() => (Called("consume"), Child.answers.Get("owned", 0))
CB_TryOpenClipboard(Hwnd) => Called("open", Hwnd == A_ScriptHwnd)
CB_IsDriverPasteActive() => Child.answers.Get("driver", false)
CB_DiscardOwnedNotifications() => Called("discard")
CB_SetOwnershipObserverActive(Active) => Called("own", Active, A_IsCritical ? "alone" : "open")
MF_ShouldFilter() => Called("filter")
MF_ShouldFilterFor(App, Title) => Called("source", App, Title)
KL_RecordPrivacyHit() => Called("private")

; The sink: writes the row down, then accepts it when its guard still holds.
KL_AppendLog(Entry, &Rejected := false, Guard := unset, Commit := unset) {
	Text := ""
	for Name, Value in Entry
		Text .= " " . Name . "=" . Value
	Called("row" . Text)
	if Child.answers.Has("meanwhile")
		Child.answers["meanwhile"].Call()
	if !Guard.Call()
		return false
	if IsSet(Commit)
		Commit.Call()
	return true
}

Refuse(*) {
	throw Error("it broke")
}

Reset() {
	global _KL_CLIP_FILTER_PROBE := 0
	Keystats.initialized := true, Keystats.session_app := "app.exe", Keystats.session_title := "Title", Keystats.lifecycle_generation := 3
	KLClip.last_copy_tick := 5, KLClip.last_copy_len := 6, KLClip.last_copy_app := "old.exe"
	KLClip.change_generation := 10, KLClip.paste_ticks := []
	Child.answers["filter"] := false, Child.answers["source"] := false
}

; The copy a paste would name: "tick length application, change".
Copied() => KLClip.last_copy_tick . " " . KLClip.last_copy_len . " " . KLClip.last_copy_app . ", " . KLClip.change_generation

; Runs Body with the ticks of one instant and answers that instant.
AtOnce(Body) {
	loop {
		Start := A_TickCount
		Body.Call(Start)
		if A_TickCount == Start
			return Start
	}
}





; =========================
; =========================
; ======= 2/ Copies =======
; =========================
; =========================

Case_Untouched() {
	Same("0 0 , 0 [] 0", Untouched)
}

Case_Count() {
	Child.answers["msvcrt\wcsnlen"] := 7
	Same(0, _KL_Clip_CharCountFromBuffer(0, 100))
	Same(0, _KL_Clip_CharCountFromBuffer(900, 1))
	Same("", Calls())
	Same(7, _KL_Clip_CharCountFromBuffer(900, 2))
	Same(7, _KL_Clip_CharCountFromBuffer(900, 21))
	Child.answers["msvcrt\wcsnlen"] := 100001
	Same(100000, _KL_Clip_CharCountFromBuffer(900, 900000))
	Same("msvcrt\wcsnlen Ptr 900 UPtr 1 CDecl UPtr, msvcrt\wcsnlen Ptr 900 UPtr 10 CDecl UPtr, "
		. "msvcrt\wcsnlen Ptr 900 UPtr 100001 CDecl UPtr", Calls(), "a long text is not read to its end")
}

Case_Forget() {
	Same(false, _KL_Clip_InvalidateProvenance(9))
	Same("5 6 old.exe, 10", Copied())
	Same(true, _KL_Clip_InvalidateProvenance(10))
	Same("0 0 , 10", Copied())
	Reset()
	Same(true, _KL_Clip_InvalidateProvenance())
	Same("0 0 , 11", Copied())
	KeepsCritical(() => _KL_Clip_InvalidateProvenance())
	Same(true, InOneStep(KLClip, "last_copy_len", () => _KL_Clip_InvalidateProvenance()))
	KeepsCritical(() => _KL_Clip_BeginChange(&Kind))
	Same(true, InOneStep(KLClip, "change_generation", () => _KL_Clip_BeginChange(&Kind)))
}

Case_CopyText() {
	Child.answers["GetClipboardData"] := 700, Child.answers["GlobalLock"] := 900
	Child.answers["GlobalSize"] := 50, Child.answers["msvcrt\wcsnlen"] := 12
	Tick := AtOnce((*) => (Reset(), Calls(), KL_Clip_OnChange(1)))
	Same("consume, filter, open 1, GetClipboardData UInt 13 Ptr, GlobalLock Ptr 700 Ptr, GlobalSize Ptr 700 UPtr, "
		. "msvcrt\wcsnlen Ptr 900 UPtr 25 CDecl UPtr, GlobalUnlock Ptr 700, CloseClipboard, source app.exe Title, "
		. "row app=app.exe char_count=12 content_type=text type=clipboard_copy", Calls())
	Same(Tick . " 12 app.exe, 11", Copied())
	Child.answers["GlobalLock"] := 0
	KL_Clip_OnChange(1)
	Same("GlobalLock Ptr 700 Ptr, CloseClipboard, source app.exe Title, row app=app.exe char_count=0 content_type=text type=clipboard_copy",
		SubStr(Calls(), InStr("consume, filter, open 1, GetClipboardData UInt 13 Ptr, |", "|")))
	Child.answers["GetClipboardData"] := 0
	KL_Clip_OnChange(1)
	Same("consume, filter, open 1, GetClipboardData UInt 13 Ptr, CloseClipboard, source app.exe Title, "
		. "row app=app.exe char_count=0 content_type=text type=clipboard_copy", Calls())
	for Answer in [0, Refuse] {
		Child.answers["open"] := Answer
		KL_Clip_OnChange(1)
		Same("consume, filter, open 1, source app.exe Title, row app=app.exe char_count=0 content_type=text type=clipboard_copy", Calls(),
			"a clipboard someone else holds has no length")
	}
}

Case_CopyOther() {
	KL_Clip_OnChange(2)
	Same("consume, filter, source app.exe Title, row app=app.exe char_count=0 content_type=other type=clipboard_copy", Calls())
	Same("0 app.exe, 11", SubStr(Copied(), InStr(Copied(), " ") + 1))
}

Case_CopyIgnored() {
	KL_Clip_OnChange(0)
	Same("consume, filter 0 0 , 11", Calls() . " " . Copied(), "an emptied clipboard is no copy")
	Reset()
	Suspended(() => KL_Clip_OnChange(2))
	Same("consume, filter 0 0 , 11", Calls() . " " . Copied())
	Reset()
	Keystats.initialized := false
	KL_Clip_OnChange(2)
	Same("consume 0 0 , 11", Calls() . " " . Copied())
	Reset()
	Child.answers["filter"] := true
	KL_Clip_OnChange(2)
	Same("consume, filter 0 0 , 11", Calls() . " " . Copied())
	Reset()
	Child.answers["source"] := true
	KL_Clip_OnChange(2)
	Same("consume, filter, source app.exe Title, private 0 0 , 11", Calls() . " " . Copied())
	Same("", Logs())
	Child.answers["source"] := Refuse
	KL_Clip_OnChange(2)
	Same("consume, filter, source app.exe Title, private warn Keystats Clipboard source privacy classification failed closed.",
		Calls() . " " . Logs())
}

Case_CopyByDriver() {
	Child.answers["owned"] := "replace"
	KL_Clip_OnChange(2)
	Same("consume 0 0 , 11", Calls() . " " . Copied())
	Reset()
	Child.answers["owned"] := "transport"
	KL_Clip_OnChange(2)
	Same("consume 5 6 old.exe, 11", Calls() . " " . Copied(), "the user's copy comes back with the text")
}

; Each of these changes, once the row is ready, withdraws it.
Changes() => [(*) => Keystats.initialized := false, (*) => Suspend(true), (*) => KLClip.change_generation += 1,
	(*) => Keystats.lifecycle_generation := 4, (*) => Keystats.session_app := "App.exe", (*) => Keystats.session_title := "title"]

Case_CopyOvertaken() {
	for Change in Changes() {
		Reset()
		Child.answers["meanwhile"] := Change
		try KL_Clip_OnChange(2)
		finally Suspend(false)
		Same("0 0 ", KLClip.last_copy_tick . " " . KLClip.last_copy_len . " " . KLClip.last_copy_app,
			"change " . A_Index)
	}
}

Case_Filter() {
	global _KL_CLIP_FILTER_PROBE
	Same(false, _KL_Clip_ShouldFilter())
	Child.answers["filter"] := true
	Same(true, _KL_Clip_ShouldFilter())
	Child.answers["filter"] := Refuse
	Same(true, _KL_Clip_ShouldFilter())
	Same("warn Keystats Clipboard privacy probe failed closed: it broke", Logs())
	Calls()
	_KL_CLIP_FILTER_PROBE := () => "own"
	Same("own", _KL_Clip_ShouldFilter() . Calls())
}





; =========================
; =========================
; ======= 3/ Pastes =======
; =========================
; =========================

Case_Keys() {
	Press(Vk, Down*) {
		for Name in ["Ctrl", "Shift", "Alt", "LWin", "RWin"]
			Child.answers["key " . Name] := 0
		for Name in Down
			Child.answers["key " . Name] := 1
		KL_Clip_OnKeyDown(0, Vk, 0)
		return Calls() != ""
	}
	Same("1 1", Press(0x56, "Ctrl") . " " . Press(0x2D, "Shift"))
	for Row in [[0x57, "Ctrl"], [0x56], [0x2D], [0x56, "Shift"], [0x2D, "Ctrl"], [0x56, "Ctrl", "Shift"], [0x2D, "Ctrl", "Shift"]]
		Same(false, Press(Row*), "chord " . A_Index)
	for Name in ["Alt", "LWin", "RWin"]
		Same("0 0", Press(0x56, "Ctrl", Name) . " " . Press(0x2D, "Shift", Name), Name)
	Child.answers["key Ctrl"] := 5
	Same(1, _KL_Clip_KeyIsLogicallyDown("Ctrl"))
}

Case_Paste() {
	Tick := AtOnce(PasteAt)
	PasteAt(Now) {
		Reset()
		Calls()
		KLClip.last_copy_tick := Now - 250
		KL_Clip_OnPaste()
	}
	Same("filter, source app.exe Title, row app=app.exe char_count=6 copy_lag_ms=250 source_app=old.exe type=clipboard_paste", Calls())
	Same("[" . Tick . "]", Ticks())
	KLClip.last_copy_tick := 0
	KL_Clip_OnPaste()
	Same("filter, source app.exe Title, row app=app.exe char_count=6 copy_lag_ms=-1 source_app=old.exe type=clipboard_paste", Calls())
	Same(2, KLClip.paste_ticks.Length)
	KLClip.last_copy_tick := 1
	KL_Clip_OnPaste()
	Same(0, InStr(Calls(), "copy_lag_ms=-1"))
}

Ticks() {
	Text := ""
	for Tick in KLClip.paste_ticks
		Text .= (A_Index > 1 ? "+" : "") . Tick
	return "[" . Text . "]"
}

Case_Burst() {
	Tick := AtOnce(FourOf.Bind(10001))
	FourOf(Oldest, Now) {
		Reset()
		Calls()
		KLClip.paste_ticks := [Now - Oldest, Now - 10000, Now - 3, Now]
		KL_Clip_OnPaste()
	}
	Same(0, InStr(Calls(), "paste_burst"))
	Same("[" . (Tick - 10000) . "+" . (Tick - 3) . "+" . Tick . "+" . Tick . "]", Ticks())
	AtOnce(FourOf.Bind(10000))
	Same(", row app=app.exe count=5 type=paste_burst window_ms=10000", SubStr(Calls(), -58))
	Same("[]", Ticks(), "the next burst starts from nothing")
}

Case_PasteIgnored() {
	Child.answers["driver"] := true
	KL_Clip_OnPaste()
	Child.answers["driver"] := false, Keystats.initialized := false
	KL_Clip_OnPaste()
	Keystats.initialized := true
	Suspended(KL_Clip_OnPaste)
	Same("", Calls())
	Child.answers["filter"] := true
	KL_Clip_OnPaste()
	Same("filter", Calls())
	Child.answers["filter"] := false, Child.answers["source"] := true
	KL_Clip_OnPaste()
	Same("filter, source app.exe Title, private", Calls() . Logs())
	Child.answers["source"] := Refuse
	KL_Clip_OnPaste()
	Same("filter, source app.exe Title, private warn Keystats Clipboard paste source privacy classification failed closed.", Calls() . " " . Logs())
	Same("[]", Ticks())
}

Case_PasteOvertaken() {
	All := Changes()
	All.Push((*) => KLClip.paste_ticks := [])
	for Change in All {
		Reset()
		Now := A_TickCount
		KLClip.paste_ticks := [Now, Now, Now, Now]
		Child.answers["meanwhile"] := Change
		Calls()
		try KL_Clip_OnPaste()
		finally Suspend(false)
		Same(A_Index == 7 ? 0 : 4, KLClip.paste_ticks.Length, "change " . A_Index)
		Same(0, InStr(Calls(), "paste_burst"), "a paste that was refused ends no burst")
	}
	Child.answers.Delete("meanwhile")
	Context := _KL_Clip_CaptureContext(), Known := KLClip.paste_ticks
	Same("1 0", _KL_Clip_PasteCurrent(Context, Known) . " " . _KL_Clip_PasteCurrent(Context, []))
	KeepsCritical(KL_Clip_OnPaste)
	KeepsCritical(() => KL_Clip_OnChange(2))
	Same(true, InOneStep(KLClip, "last_copy_len", KL_Clip_OnPaste))
}





; ============================
; ============================
; ======= 4/ Lifecycle =======
; ============================
; ============================

Case_StartStop() {
	Started := "discard, watch KL_Clip_OnChange 1 alone, own 1 alone, register down KL_Clip_OnKeyDown"
	Same(true, KL_Clip_Start())
	Same(Started, Calls())
	Same(true, KL_Clip_Start())
	Same("", Calls())
	KLClip.paste_ticks := [1]
	KL_Clip_Stop()
	Same("watch KL_Clip_OnChange 0 alone, own 0 alone, unregister down KL_Clip_OnKeyDown", Calls())
	Same("0 0 , 11 []", Copied() . " " . Ticks())
	KL_Clip_Stop()
	Same("own 0 alone, unregister down KL_Clip_OnKeyDown", Calls())
	Same(true, KL_Clip_Start())
	Same(Started, Calls())
	KL_Clip_Stop()
	KeepsCritical(KL_Clip_Start)
	KeepsCritical(KL_Clip_Stop)
}

Case_StartRefused() {
	Refused := "error Keystats Clipboard observer registration failed: it broke"
	Rows := [["discard", "discard"], ["watch", "discard, watch KL_Clip_OnChange 1 alone"],
		["own", "discard, watch KL_Clip_OnChange 1 alone, own 1 alone, watch KL_Clip_OnChange 0 alone"],
		["register", "discard, watch KL_Clip_OnChange 1 alone, own 1 alone, register down KL_Clip_OnKeyDown, "
			. "watch KL_Clip_OnChange 0 alone, own 0 alone"]]
	for Row in Rows {
		Child.answers[Row[1]] := Refuse
		Same(false, KL_Clip_Start(), Row[1])
		Same(Row[2] . " " . Refused, Calls() . " " . Logs())
		Child.answers.Delete(Row[1])
	}
	KeepsCritical(() => (Child.answers["register"] := Refuse, KL_Clip_Start()))
	Child.answers.Delete("register")
	Same(true, KL_Clip_Start(), "a refused start left nothing")
	KL_Clip_Stop()
}

global Untouched := Copied() . " " . Ticks() . " " . _KL_CLIP_FILTER_PROBE

Child_RunCases(Reset, Case_Untouched, Case_Count, Case_Forget, Case_CopyText, Case_CopyOther, Case_CopyIgnored, Case_CopyByDriver, Case_CopyOvertaken,
	Case_Filter, Case_Keys, Case_Paste, Case_Burst, Case_PasteIgnored, Case_PasteOvertaken, Case_StartStop, Case_StartRefused)
