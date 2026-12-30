; tests/fixtures/layouts/layout_engine_selection_cases.ahk

; ==============================================================================
; MODULE: Layout Engine Selection Cases
; DESCRIPTION:
; The background selection read and wrapping it in a symbol.
; ==============================================================================





; ==================================
; ==================================
; ======= 1/ SELECTION CASES =======
; ==================================
; ==================================

_LE_Ctx() => Map("Hwnd", 11, "Control", 22, "InputEpoch", 33, "ProcName", "app.exe")
_LE_Reply(Text) => Map("Hwnd", 11, "Control", 22, "Text", Text)

_LE_uia_context() {
	global _Hwnd, _Control
	Context := _UIA_CurrentSelectionContext("p.exe")
	Eq("11,22,33,p.exe", Context["Hwnd"] . "," . Context["Control"] . "," . Context["InputEpoch"] . "," . Context["ProcName"], "context")
	_Hwnd := 0
	Eq(0, _UIA_CurrentSelectionContext("p"), "no window")
	_Hwnd := 11, _Control := 0
	Eq(0, _UIA_CurrentSelectionContext("p"), "no control")
}

_LE_uia_publish() {
	global _UIA_SelectionCache
	Before := A_TickCount
	_UIA_OnSelectionWorkerTerminal("ok", _LE_Ctx(), _LE_Reply("sel`r`nx"))
	S := _UIA_SelectionCache
	Eq("sel`r`nx", S.Text, "text")
	Eq("11,22,33,0", S.Hwnd . "," . S.Control . "," . S.InputEpoch . "," . S.Consumed, "bound capability")
	Eq(true, S.CapturedAt >= Before, "stamped now")
	for Bad in ["", "`r`n", "`n`n", "`r"] {
		_UIA_SelectionCache := "old"
		_UIA_OnSelectionWorkerTerminal("ok", _LE_Ctx(), _LE_Reply(Bad))
		Eq(0, _UIA_SelectionCache, "blank selection " . StrLen(Bad))
	}
	for Field in ["Hwnd", "Control"] {
		Reply := _LE_Reply("x"), Reply[Field] := 99
		_UIA_SelectionCache := "old"
		_UIA_OnSelectionWorkerTerminal("ok", _LE_Ctx(), Reply)
		Eq(0, _UIA_SelectionCache, "another " . Field)
	}
	for Status in ["canceled", "unexpected"] {
		_UIA_SelectionCache := "old"
		_UIA_OnSelectionWorkerTerminal(Status, _LE_Ctx(), _LE_Reply("x"))
		Eq(0, _UIA_SelectionCache, Status)
	}
	Critical("Off")
	_UIA_OnSelectionWorkerTerminal("ok", _LE_Ctx(), _LE_Reply("x"))
	Eq(0, A_IsCritical, "Critical is restored")
	Suspend(true)
	_UIA_OnSelectionWorkerTerminal("ok", _LE_Ctx(), _LE_Reply("x"))
	Eq(0, _UIA_SelectionCache, "a paused driver publishes nothing")
	Suspend(false)
}

_LE_uia_backoff() {
	global _UIA_SelectionCache, _UIA_NO_TP_CACHE, _UIA_WORKER_BACKOFF_CACHE
	_UIA_SelectionCache := "old"
	Before := A_TickCount
	_UIA_OnSelectionWorkerTerminal("timeout", _LE_Ctx(), 0)
	Eq(0, _UIA_SelectionCache, "timeout clears")
	Eq(30000, _UIA_WORKER_BACKOFF_CACHE["app.exe"].DurationMs, "backoff duration")
	Eq(true, _UIA_WORKER_BACKOFF_CACHE["app.exe"].Tick >= Before, "from now")
	Eq(0, _UIA_NO_TP_CACHE.Count, "not the no-pattern cache")
	Eq("UIA selection worker exceeded its 60 ms deadline; the provider of 'app.exe' is backed off for 30000 ms.", Logged("info:"), "info line")
	Eq("", Logged("warn:"), "a timeout is no warning")
	Reset(), _UIA_WORKER_BACKOFF_CACHE.Clear()
	_UIA_OnSelectionWorkerTerminal("no_text_pattern", _LE_Ctx(), _LE_Reply(""))
	Eq(30000, _UIA_NO_TP_CACHE["app.exe"].DurationMs, "no pattern cached")
	Eq(0, _UIA_WORKER_BACKOFF_CACHE.Count, "no worker backoff")
	Eq("", Logged("info:") . Logged("warn:"), "quiet")
	_UIA_NO_TP_CACHE.Clear()
	Reply := _LE_Reply(""), Reply["Hwnd"] := 99
	_UIA_OnSelectionWorkerTerminal("no_text_pattern", _LE_Ctx(), Reply)
	Eq(0, _UIA_NO_TP_CACHE.Count, "a stale answer caches nothing")
}

_LE_uia_failed() {
	global _UIA_SelectionCache
	for Row in [[Map("Error", "e1", "Text", "t1"), "e1"], [Map("Text", "t2"), "t2"], [Map(), "unknown worker failure"], [0, "unknown worker failure"]] {
		Reset()
		_UIA_SelectionCache := "old"
		_UIA_OnSelectionWorkerTerminal("failed", _LE_Ctx(), Row[1])
		Eq(0, _UIA_SelectionCache, "failure clears")
		Eq("UIA selection worker failed: " . Row[2], Logged("warn:"), "detail")
		Eq("", Logged("info:"), "not info")
	}
}

_LE_uia_getter() {
	global _UIA_SelectionCache, _Hwnd
	Critical("Off")
	Eq("", GetUIASelection(), "empty cache")
	Make := (Age) => { Text: "abc", Hwnd: 11, Control: 22, InputEpoch: 33, CapturedAt: A_TickCount - Age, Consumed: false }
	_UIA_SelectionCache := Make.Call(0)
	Eq("abc", GetUIASelection(), "current selection")
	Eq(0, A_IsCritical, "restored")
	Eq("", GetUIASelection(), "consumed once")
	Eq(0, _UIA_SelectionCache, "and dropped")
	_UIA_SelectionCache := Make.Call(100000)
	Eq("", GetUIASelection(), "too old")
	Eq(0, _UIA_SelectionCache, "discarded")
	_UIA_SelectionCache := Make.Call(0), _UIA_SelectionCache.DeleteProp("CapturedAt")
	Eq("", GetUIASelection(), "no timestamp means stale")
	_UIA_SelectionCache := Make.Call(0), _Hwnd := 12
	Eq("", GetUIASelection(), "another window")
}

_LE_Tick() {
	global _UIA_SelectionCache, _Requests, _UIA_LastProbeHwnd := 0, _UIA_LastProbeIdleEpoch := 0
	_Requests := [], _UIA_SelectionCache := "keep"
	_UIA_SelectionPollTick()
}

_LE_poll_request() {
	global _Requests, _UIA_LastProbeHwnd, _UIA_LastProbeIdleEpoch, _UIA_SelectionCache
	_LE_Tick()
	Eq(1, _Requests.Length, "one request")
	C := _Requests[1].context
	Eq("11,22,33,notepad.exe", C["Hwnd"] . "," . C["Control"] . "," . C["InputEpoch"] . "," . C["ProcName"], "context")
	Eq(true, _Requests[1].callback == _UIA_OnSelectionWorkerTerminal, "callback")
	Eq("11,33", _UIA_LastProbeHwnd . "," . _UIA_LastProbeIdleEpoch, "remembered")
	Eq("keep", _UIA_SelectionCache, "a pending request keeps the snapshot")
	Eq("UIA.SelectionPoll:77", Logged("hot:"), "timed")
}

_LE_poll_gates() {
	global _DriverBootPhase, _Requests, _UIA_SelectionCache, _Stops, Features, UIA_SELECTION_IDLE_REQUIRED_MS
	_DriverBootPhase := "loading"
	_LE_Tick()
	Eq(0, _Requests.Length, "not before ready")
	Eq("keep", _UIA_SelectionCache, "untouched")
	_DriverBootPhase := unset
	_LE_Tick()
	Eq(0, _Requests.Length, "unset phase fails closed")
	_DriverBootPhase := "ready"
	Suspend(true)
	_LE_Tick()
	Eq(0, _Requests.Length, "paused")
	Eq(0, _UIA_SelectionCache, "cache cleared on pause")
	Eq("canceled", Join(_Stops), "worker retired")
	Suspend(false)
	Short := Features["shortcuts"]
	for Mode in ["off", "no-leaf", "no-section"] {
		if Mode == "off"
			Short[ConfigLeaf.WRAP_TEXT_IF_SELECTED] := false
		else if Mode == "no-leaf"
			Short.Delete(ConfigLeaf.WRAP_TEXT_IF_SELECTED)
		else
			Features.Delete("shortcuts")
		_LE_Tick()
		Eq(0, _Requests.Length, "feature " . Mode)
		Eq(0, _UIA_SelectionCache, "cache cleared " . Mode)
	}
	Features["shortcuts"] := Map(ConfigLeaf.WRAP_TEXT_IF_SELECTED, true)
	UIA_SELECTION_IDLE_REQUIRED_MS := 0x7FFFFFFF
	_LE_Tick()
	Eq(0, _Requests.Length, "still typing")
	Eq("keep", _UIA_SelectionCache, "snapshot kept while typing")
	UIA_SELECTION_IDLE_REQUIRED_MS := 0
	_LE_Tick()
	Eq(1, _Requests.Length, "an idle input stream is probed")
}

_LE_poll_unchanged() {
	global _Requests, _UIA_SelectionCache, _Hwnd, _Epoch, _UIA_LastProbeHwnd
	_UIA_SelectionCache := 0
	_UIA_SelectionPollTick()
	_UIA_SelectionPollTick()
	Eq(1, _Requests.Length, "an unchanged context is probed once")
	_UIA_SelectionCache := { Text: "x" }
	_UIA_SelectionPollTick()
	Eq(2, _Requests.Length, "a live snapshot keeps probing")
	_UIA_SelectionCache := 0, _Hwnd := 12
	_UIA_SelectionPollTick()
	Eq(3, _Requests.Length, "focus moved")
	_Epoch := 34
	_UIA_SelectionPollTick()
	Eq(4, _Requests.Length, "input arrived")
}

_LE_poll_host() {
	global _Host, _Requests, _UIA_SelectionCache, _UIA_LastProbeHwnd, _UIA_LastProbeIdleEpoch
	for Host in [Map("Valid", false, "Exe", "a.exe"), Map("Valid", true, "Exe", "Code.exe"), "throw"] {
		_Host := Host
		_LE_Tick()
		Eq(0, _Requests.Length, "no target")
		Eq(0, _UIA_SelectionCache, "cleared")
		Eq("11,33", _UIA_LastProbeHwnd . "," . _UIA_LastProbeIdleEpoch, "remembered so idle does not retry")
	}
}

_LE_poll_backoff() {
	global _Requests, _UIA_SelectionCache, _UIA_NO_TP_CACHE, _UIA_WORKER_BACKOFF_CACHE
	for Cache in [_UIA_NO_TP_CACHE, _UIA_WORKER_BACKOFF_CACHE] {
		Cache["notepad.exe"] := { Tick: A_TickCount, DurationMs: 30000 }
		_LE_Tick()
		Eq(0, _Requests.Length, "backed off")
		Eq(0, _UIA_SelectionCache, "cleared")
		Cache["notepad.exe"] := { Tick: A_TickCount - 100, DurationMs: 100 }
		_LE_Tick()
		Eq(1, _Requests.Length, "expired entry probes again")
		Eq(false, Cache.Has("notepad.exe"), "and is dropped")
		Cache["other.exe"] := { Tick: A_TickCount, DurationMs: 30000 }
		_LE_Tick()
		Eq(1, _Requests.Length, "another process's entry does not block")
		Cache.Clear()
	}
}

_LE_poll_worker() {
	global _Requests, _Ready, _Starts, _Accept, _UIA_LastProbeHwnd, _UIA_SelectionCache, _Control
	_Ready := false
	_LE_Tick()
	Eq(0, _Requests.Length, "not ready: no request")
	Eq(1, _Starts, "asks for a quiet start")
	Eq(0, _UIA_LastProbeHwnd, "and will retry")
	_Ready := true, _Control := 0
	_LE_Tick()
	Eq(0, _Requests.Length, "no focused control")
	Eq(0, _UIA_SelectionCache, "cleared")
	_Control := 22, _Accept := false
	_LE_Tick()
	Eq(0, _UIA_LastProbeHwnd, "a refused request is not remembered")
	Eq("keep", _UIA_SelectionCache, "snapshot kept")
	_Accept := "throw"
	Reset()
	_LE_Tick()
	Eq(0, _UIA_SelectionCache, "dispatch failure clears")
	Eq("UIA selection worker dispatch failed: boom", Logged("warn:"), "and warns")
}

_LE_poll_start() {
	global _Timers, _UIA_SelectionPollTimer := unset
	_UIA_StartSelectionPoll()
	_UIA_StartSelectionPoll()
	Eq(1, _Timers.Length, "armed once")
	Eq(500, _Timers[1].period, "configured period")
	_Timers[1].callback.Call()
	Eq(1, _Requests.Length, "the timer runs the tick")
}

_LE_fresh_read() {
	Base := () => { Text: "t", Hwnd: 11, Control: 22, InputEpoch: 1, CapturedAt: A_TickCount, Consumed: false }
	Target := Map("hwnd", 11, "control", 22)
	Eq(true, !!_WrapSelectionNeedsFreshRead(Base.Call(), Target), "only the input epoch moved")
	Eq(false, !!_WrapSelectionNeedsFreshRead(0, Target), "no snapshot")
	Eq(false, !!_WrapSelectionNeedsFreshRead(Base.Call(), 0), "no target")
	for Field in ["Text", "Hwnd", "Control", "InputEpoch", "CapturedAt", "Consumed"] {
		S := Base.Call(), S.DeleteProp(Field)
		Eq(false, !!_WrapSelectionNeedsFreshRead(S, Target), "missing " . Field)
	}
	for Change in [["Text", ""], ["Text", 5], ["Consumed", true], ["Hwnd", 12], ["Control", 23], ["InputEpoch", 33], ["CapturedAt", A_TickCount - 100000]] {
		S := Base.Call(), S.%Change[1]% := Change[2]
		Eq(false, !!_WrapSelectionNeedsFreshRead(S, Target), "changed " . Change[1])
	}
}

_LE_wrap_callbacks() {
	global _Current, _InstantOk
	Critical("Off")
	Request := { Symbol: "(", Left: "(", Right: " )", Target: Map() }
	_WrapSelectionReady(Request, "word")
	Eq("(word ):", SubStr(Logged("instant:"), 1, 8), "wraps the fresh text")
	Eq(")", Join(_Pushed), "records the last closing character")
	Reset(), _InstantOk := false
	_WrapSelectionReady(Request, "word")
	Eq("", Join(_Pushed), "a failed send records nothing")
	Reset(), _InstantOk := true
	_WrapSelectionReady(Request, "")
	Eq("", Logged("instant:"), "empty text never types")
	_Current := false
	_WrapSelectionReady(Request, "word")
	Eq("", Logged("instant:"), "a moved target never types")
	_WrapSelectionEmpty(Request)
	Eq("", Join(_News, "text"), "nor the bare key")
	_Current := true
	_WrapSelectionEmpty(Request)
	Eq("(", Join(_News, "text"), "an empty selection types the key")
	Eq(true, _News[1].critical > 0, "serialized")
	Eq(0, A_IsCritical, "restored")
}

_LE_Snap(Epoch := 33) => { Text: "word", Hwnd: 11, Control: 22, InputEpoch: Epoch, CapturedAt: A_TickCount, Consumed: false }
_LE_Wrap(Cache := 0) {
	global _UIA_SelectionCache := Cache
	Reset()
	WrapTextIfSelected("(", "(", ")")
}

_LE_wrap_selected() {
	global _Custom, _InstantOk, _Current
	Critical("On")
	_LE_Wrap(_LE_Snap())
	Eq("(word):0", Logged("instant:"), "wraps outside Critical")
	Eq("", Join(_News, "text"), "no bare key")
	Eq(")", Join(_Pushed), "the closing character is recorded")
	Eq(true, A_IsCritical > 0, "the caller level is restored")
	_Custom := Map("left", "<<", "right", ">>")
	_LE_Wrap(_LE_Snap())
	Eq("<<word>>:0", Logged("instant:"), "a custom pair owns its key")
	Eq(">", Join(_Pushed), "its closing character")
	_Custom := 0, _InstantOk := false
	_LE_Wrap(_LE_Snap())
	Eq("(", Join(_News, "text"), "a failed send falls back to the key")
	Eq("", Join(_Pushed), "nothing recorded by the wrapper")
	_Current := false
	_LE_Wrap(_LE_Snap())
	Eq("", Join(_News, "text"), "no fallback on a moved target")
}

_LE_wrap_gates() {
	global _Enabled, Features
	_LE_Wrap()
	Eq("(", Join(_News, "text"), "no selection types the key")
	Eq("", Logged("instant:"), "without wrapping")
	_Enabled["("] := false
	_LE_Wrap(_LE_Snap())
	Eq("(", Join(_News, "text"), "a disabled symbol types itself")
	Eq("", Logged("instant:"), "selection untouched")
	_Enabled.Delete("(")
	Short := Features["shortcuts"]
	for Mode in ["off", "no-leaf", "no-section"] {
		if Mode == "off"
			Short[ConfigLeaf.WRAP_TEXT_IF_SELECTED] := false
		else if Mode == "no-leaf"
			Short.Delete(ConfigLeaf.WRAP_TEXT_IF_SELECTED)
		else
			Features.Delete("shortcuts")
		_LE_Wrap(_LE_Snap())
		Eq("(", Join(_News, "text"), "feature " . Mode)
		Eq("", Logged("instant:"), "no wrap " . Mode)
	}
}

_LE_wrap_fresh() {
	global _Async, _Current, _Epoch
	Critical("Off")
	_LE_Wrap(_LE_Snap(1))
	Eq(1, _Async.Length, "a newer input asks for a fresh copy")
	Eq("", Join(_News, "text"), "and types no bare key meanwhile")
	Eq(0, _Async[1].critical, "outside Critical")
	Ready := _Async[1].done
	Ready.Call("fresh")
	Eq("(fresh):0", Logged("instant:"), "the continuation wraps the fresh text")
	_Async[1].empty.Call()
	Eq("(", Join(_News, "text"), "the empty continuation types the key")
	Reset()
	_Epoch := 34
	Ready.Call("late")
	Eq("(late):0", Logged("instant:"), "admission ignores the cache epoch")
	_LE_Wrap(_LE_Snap(1))
	Reset()
	Ready.Call("superseded")
	Eq("", Logged("instant:"), "a newer command revokes the older one")
	Suspend(true)
	_Async[2].done.Call("paused")
	Eq("", Logged("instant:"), "a pause revokes output")
	Suspend(false)
	_Current := false
	_LE_Wrap(_LE_Snap(1))
	Eq(2, _Async.Length, "a moved target starts no copy")
}

_LE_wrap_owner() {
	global _Async, _Generation, _Owner
	_LE_Wrap(_LE_Snap(1))
	Ready := _Async[1].done
	_Generation += 1
	Reset()
	Ready.Call("x")
	Eq("", Logged("instant:"), "new physical input revokes")
	_LE_Wrap(_LE_Snap(1))
	_Owner += 1
	Reset()
	_Async[2].done.Call("x")
	Eq("", Logged("instant:"), "a revoked owner types nothing")
}
