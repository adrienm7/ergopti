; tests/fixtures/ai/ollama_window_delivery_cases.ahk

; ==============================================================================
; MODULE: Ollama Download Window Delivery Cases
; DESCRIPTION:
; One page script a timer turn, in order, and what a pause, a close or a
; refused timer keeps, over the shared stand-ins.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Delivery =======
; ===========================
; ===========================

_LOWV_Fifo() {
	global _LOWV_Timers
	_LOWV_Open()
	OllamaWV_AddLog("one")
	Critical("On")
	OllamaWV_AddLog("two")
	Kept := A_IsCritical
	Critical("Off")
	_LOCH_Equal(true, Kept > 0)
	_LOWV_Timers.RemoveAt(1)
	OllamaWV_FlushQueue()
	_LOCH_Equal(0, A_IsCritical)
	_LOCH_Equal("timer -1", _LOCH_Take(), "nothing runs on the flushing thread")
	_LOCH_Equal("0 0", _LOWV_Scripts.Length . " " . _OllamaWV_Queue.Length)
	OllamaWV_AddLog("three")
	_LOCH_Equal("", _LOCH_Take(), "one timer serves every waiting script")
	Expected := [_LOWV_Locale('{"k":"é"}'), 'setKind("ollama_install","","sub")', 'addLog("one")', 'addLog("two")', 'addLog("three")']
	for Script in Expected {
		_LOCH_Equal(1, _LOWV_Timers.Length, "script " . A_Index)
		_LOWV_Fire()
		_LOCH_Equal(A_Index, _LOWV_Scripts.Length, "one script a timer turn")
		_LOCH_Equal(Script, _LOWV_Scripts[A_Index])
		_LOCH_Equal(A_Index < 5 ? "timer -1" : "", _LOCH_Take())
		_LOCH_Equal(0, A_IsCritical)
		if A_Index < 5 {
			_LOCH_Equal("", _OllamaWV_Delivery["prefix"], "a handed script is released")
			if A_Index > 1
				_LOCH_Equal("", _OllamaWV_Delivery["pending"][A_Index - 1])
		}
	}
	_LOCH_Equal("0 1 0 0", _OllamaWV_Delivery["pending"].Length . " " . _OllamaWV_Delivery["head"] . " "
		. _OllamaWV_Delivery["running"] . " " . _OllamaWV_Delivery["scheduled"], "an empty queue starts again")
	OllamaWV_AddLog("four")
	_LOCH_Equal("timer -1", _LOCH_Take())
	OllamaWV_FlushQueue()
	_LOCH_Equal("", _LOCH_Take(), "a page is flushed once")
	_LOWV_Fire()
	_LOCH_Equal('addLog("four")', _LOWV_Scripts[6])
	_LOCH_Equal(6, _LOWV_Scripts.Length)
}

_LOWV_DeliveryPaused() {
	_LOWV_Open(true)
	Suspend(true)
	OllamaWV_AddLog("paused")
	OllamaWV_OnResume()
	_LOCH_Equal("", _LOCH_Take(), "a pause arms no timer")
	Suspend(false)
	OllamaWV_OnResume()
	_LOCH_Equal("timer -1", _LOCH_Take(), "the waiting script leaves at the resume")
	OllamaWV_OnResume()
	_LOCH_Equal("", _LOCH_Take(), "once")
	Suspend(true)
	_LOWV_Fire()
	_LOCH_Equal("0 0", _LOWV_Scripts.Length . " " . _OllamaWV_Delivery["scheduled"], "a timer fired during a pause runs nothing")
	Suspend(false)
	OllamaWV_OnResume()
	_LOWV_Fire()
	_LOCH_Equal('addLog("paused")', _LOWV_Join(_LOWV_Scripts))
	; Nothing is resumed for a page that was never ready, or is gone.
	_LOWV_Open()
	OllamaWV_OnResume()
	_LOCH_Equal("", _LOCH_Take())
	_LOCH_Equal(false, _OllamaWV_Ready)
	OllamaWV_Close()
	_LOCH_Take()
	OllamaWV_OnResume()
	_LOCH_Equal("", _LOCH_Take())
}

_LOWV_DeliveryNested() {
	; The browser's observer may talk to the page while a script is handed over.
	_LOWV_Open(true)
	OllamaWV_AddLog("a")
	Epoch := _OllamaWV_Epoch
	_LOWV_Set.Hooks["script"] := () => (OllamaWV_AddLog("b"), OllamaWV_RunScript(Epoch))
	_LOCH_Take()
	_LOWV_Fire()
	_LOCH_Equal('addLog("a")', _LOWV_Join(_LOWV_Scripts), "the running script is not interrupted by the next")
	_LOCH_Equal("timer -1", _LOCH_Take(), "which gets its own turn")
	_LOWV_Fire()
	_LOCH_Equal('addLog("a") | addLog("b")', _LOWV_Join(_LOWV_Scripts))
	; The window closes while its script is handed over.
	OllamaWV_AddLog("c"), OllamaWV_AddLog("d")
	Old := _OllamaWV_Delivery
	_LOWV_Set.Hooks["script"] := () => OllamaWV_Close()
	_LOCH_Take()
	_LOWV_Fire()
	_LOCH_Equal("timer 0 | " . _LOWV_Closing(), _LOCH_Take())
	_LOCH_Equal('addLog("c") 2 0', Old["pending"][1] . " " . Old["pending"].Length . " " . Old["running"],
		"a retired queue is left as it was")
	; A timer of the closed window runs nothing in the next one.
	_LOWV_Open(true)
	OllamaWV_AddLog("next")
	OllamaWV_RunScript(_OllamaWV_Epoch - 1)
	_LOCH_Equal("0 1", _LOWV_Scripts.Length . " " . _OllamaWV_Delivery["scheduled"])
	; Nothing waits: a spare turn hands over nothing.
	_LOWV_Fire()
	OllamaWV_RunScript(_OllamaWV_Epoch)
	_LOCH_Equal('addLog("next")', _LOWV_Join(_LOWV_Scripts))
	; A page without a delivery owner has nothing to run.
	_LOWV_Open()
	OllamaWV_RunScript(_OllamaWV_Epoch)
	_LOCH_Equal(0, _LOWV_Scripts.Length)
}

_LOWV_TimerRefused() {
	_LOWV_Open(true)
	_LOWV_Set.TimerFails := true
	_LOCH_Throws(() => OllamaWV_AddLog("kept"), OSError, "no timer left", "the refusal is not hidden")
	_LOWV_Set.TimerFails := false
	_LOCH_Equal(0, _OllamaWV_Delivery["scheduled"])
	_LOCH_Take()
	OllamaWV_AddLog("after")
	_LOCH_Equal("timer -1", _LOCH_Take())
	_LOWV_Fire(), _LOWV_Fire()
	_LOCH_Equal('addLog("kept") | addLog("after")', _LOWV_Join(_LOWV_Scripts), "the unsent script keeps its place")
	; The window closes just as its timer is armed.
	Old := _OllamaWV_Delivery
	_LOWV_Set.Hooks["timer"] := () => OllamaWV_Close()
	_LOCH_Take()
	OllamaWV_AddLog("y")
	_LOCH_Equal("timer -1 | timer 0 | " . _LOWV_Closing() . " | timer 0", _LOCH_Take())
	_LOCH_Equal("0 0", _LOWV_Timers.Length . " " . Old["scheduled"], "no timer outlives the window")
}

_LOWV_OwnerRequired() {
	global _OllamaWV_Delivery
	Message := "A ready Ollama page requires its exact script delivery owner."
	_LOWV_Open(true)
	Good := _OllamaWV_Delivery
	_LOCH_Equal(true, _OllamaWV_DeliveryCurrent(Good) ? true : false)
	for Change in [["retired", true], ["epoch", Good["epoch"] + 1], ["view", {}]] {
		Bad := Good.Clone()
		Bad[Change[1]] := Change[2]
		_OllamaWV_Delivery := Bad
		_LOCH_Throws(() => OllamaWV_AddLog("x"), Error, Message, Change[1])
		_LOCH_Equal(false, _OllamaWV_DeliveryCurrent(Good) ? true : false, "an owner that is not the installed one")
	}
	_OllamaWV_Delivery := 0
	_LOCH_Throws(() => OllamaWV_AddLog("x"), Error, Message, "no owner")
	_LOCH_Equal("0 0", Good["pending"].Length . " " . A_IsCritical, "nothing is queued for a page without an owner")
	_LOCH_Equal("", _LOCH_Take())
}





; ==============================
; ==============================
; ======= 2/ First Flush =======
; ==============================
; ==============================

_LOWV_FlushPaused() {
	global _OllamaWV_PendingFlush
	_LOWV_Open()
	Suspend(true)
	OllamaWV_FlushQueue()
	OllamaWV_AddLog("later")
	_LOCH_Equal("0 21", _OllamaWV_Ready . " " . _OllamaWV_PendingFlush["epoch"], "a pause remembers the page was ready")
	OllamaWV_OnResume()
	_LOCH_Equal(false, _OllamaWV_Ready, "nothing is flushed before the resume")
	_LOCH_Equal("", _LOCH_Take())
	Suspend(false)
	OllamaWV_OnResume()
	_LOCH_Equal(true, _OllamaWV_Ready)
	_LOCH_Equal("timer -1", _LOCH_Take())
	_LOCH_Equal("0 2", _LOCH_Show(_OllamaWV_PendingFlush) . " " . _OllamaWV_Delivery["pending"].Length)
	; A page that became ready meanwhile only settles the debt.
	_OllamaWV_PendingFlush := Map("epoch", 21, "view", _OllamaWV_WebView, "queue", _OllamaWV_Queue)
	OllamaWV_OnResume()
	_LOCH_Equal("0", _LOCH_Show(_OllamaWV_PendingFlush))
	_LOCH_Equal("", _LOCH_Take())
}

_LOWV_FlushStale() {
	global _OllamaWV_WebView, _OllamaWV_PendingFlush
	View := _LOWV_Open()
	OllamaWV_FlushQueue(20)
	_LOCH_Equal(false, _OllamaWV_Ready, "an older window's timer")
	_OllamaWV_WebView := unset
	OllamaWV_FlushQueue()
	_LOCH_Equal(false, _OllamaWV_Ready, "no page yet")
	_OllamaWV_WebView := View
	; A debt of another window, page or queue flushes nothing.
	for Change in [["epoch", 20], ["view", {}], ["queue", []]] {
		Owner := Map("epoch", 21, "view", View, "queue", _OllamaWV_Queue)
		Owner[Change[1]] := Change[2]
		_OllamaWV_PendingFlush := Owner
		OllamaWV_OnResume()
		_LOCH_Equal(false, _OllamaWV_Ready, "debt " . A_Index)
		_LOCH_Equal(true, _OllamaWV_PendingFlush == Owner)
	}
	; Only the flush that read the debt may consume it.
	_OllamaWV_PendingFlush := 0
	_OllamaWV_FlushOwned(Map("epoch", 21, "view", View, "queue", _OllamaWV_Queue), Map())
	_LOCH_Equal(false, _OllamaWV_Ready)
	_LOCH_Equal("", _LOCH_Take())
	_LOCH_Equal(0, A_IsCritical)
}

/** Flushes a page whose words cannot be read, Action running meanwhile. */
_LOWV_FlushDuring(Action) {
	global _I18nLocale
	_LOWV_Open()
	_I18nLocale := "absent"
	_LOWV_Set.Hooks["error"] := Action
	OllamaWV_FlushQueue()
}

_LOWV_FlushInterrupted() {
	_LOWV_FlushDuring(() => OllamaWV_AddLog("during"))
	_LOCH_Equal(true, _OllamaWV_Ready)
	_LOCH_Equal('setKind("ollama_install","","sub") | addLog("during")', _LOWV_Join(_OllamaWV_Delivery["pending"]))
	_LOWV_FlushDuring(() => OllamaWV_Close())
	_LOCH_Equal("0 0", _OllamaWV_Ready . " " . _LOCH_Show(_OllamaWV_Delivery), "a closed window is not made ready")
	_LOWV_FlushDuring(() => Suspend(true))
	_LOCH_Equal(false, _OllamaWV_Ready, "a pause meanwhile keeps the debt")
	_LOCH_Equal(true, _OllamaWV_PendingFlush is Map && _OllamaWV_PendingFlush["queue"] == _OllamaWV_Queue)
	Suspend(false)
	OllamaWV_OnResume()
	_LOCH_Equal("1 0", _OllamaWV_Ready . " " . _LOCH_Show(_OllamaWV_PendingFlush), "until the resume")
	; A newer debt recorded meanwhile is neither overwritten nor consumed.
	Newer := Map("epoch", 21, "view", 0, "queue", 0)
	_LOWV_FlushDuring(() => (Suspend(true), _LOWV_SetDebt(Newer)))
	_LOCH_Equal(true, _OllamaWV_PendingFlush == Newer)
	_LOWV_FlushDuring(() => _LOWV_SetDebt(Newer))
	_LOCH_Equal(true, _OllamaWV_Ready && _OllamaWV_PendingFlush == Newer)
	; A nested flush wins, and its delivery is kept.
	Won := []
	_LOWV_FlushDuring(() => (OllamaWV_FlushQueue(), Won.Push(_OllamaWV_Delivery)))
	_LOCH_Equal(true, _OllamaWV_Delivery == Won[1])
	_LOCH_Equal(0, _OllamaWV_Delivery["retired"])
	; The queue was replaced under the same window.
	_LOWV_FlushDuring(() => _LOWV_SetQueue([]))
	_LOCH_Equal(false, _OllamaWV_Ready)
	_LOCH_Equal(0, A_IsCritical)
}

_LOWV_SetDebt(Debt) {
	global _OllamaWV_PendingFlush
	_OllamaWV_PendingFlush := Debt
}

_LOWV_SetQueue(Queue) {
	global _OllamaWV_Queue
	_OllamaWV_Queue := Queue
}
