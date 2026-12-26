; tests/unit/shortcuts/engine/test_auto_click_session_units.ahk

; ==============================================================================
; MODULE: Auto-Click Session (Windows), step by step
; DESCRIPTION:
; What one AutoClickSession of shortcuts/engine/auto_click_session.ahk asks its
; ports, clicks, counts and logs: the ports it needs, one tick, one scan answer
; and its stop.
;
; ROOT CAUSE ENCODED:
; A scan answers later: clicking after a lock, a pause, a focus change or a
; stop would press a button the user no longer looks at.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Fake ports =======
; =============================
; =============================

class _TACN_World {
	__New(Changes := 0) {
		this.Front := Map("window", 11, "app_id", "a.exe")
		this.State := Map(), this.Now := 50000, this.Sends := true
		this.Clicks := [], this.Scans := [], this.Logs := [], this.Counted := [], this.Asked := 0
		this.Plan := Map("auto_click", 1, "allowed_apps", [], "templates", [Map("id", "t")],
			"text_targets", [Map("id", "w")])
		if Changes is Map {
			for Key, Value in Changes
				this.Plan[Key] := Value
		}
		this.Ports := Map("foreground", (*) => (this.Asked += 1, this.Front), "state", (*) => this.State,
			"scan", ObjBindMethod(this, "Scan"), "click", ObjBindMethod(this, "Click"), "now_ms", (*) => this.Now,
			"log", ObjBindMethod(this, "Log"), "on_click", ObjBindMethod(this, "Count"))
		this.Settings := Map("cooldown_ms", 3000, "options", "the options", "ocr", "the ocr")
	}
	Scan(Window, Request, Callback) {
		this.Scans.Push({ Window: Window, Request: Request, Callback: Callback })
	}
	Click(X, Y) {
		this.Clicks.Push(X . "," . Y)
		return this.Sends
	}
	Log(Level, Message, Args*) {
		Line := Level . "|" . Message
		for Value in Args
			Line .= "|" . Value
		this.Logs.Push(Line)
	}
	Count(Count, TargetId) {
		this.Counted.Push(Count . ":" . TargetId)
	}
	Session() {
		return AutoClickSession(this.Ports, this.Plan, this.Settings)
	}
	; Answers the last scan.
	Answer(Result, Reason := "") {
		this.Scans[this.Scans.Length].Callback.Call(Result, Reason)
	}
	Lines() {
		Out := ""
		for Line in this.Logs
			Out .= Line . "`n"
		return Out
	}
}

_TACN_Hit(Id, X := 10, Y := 20, Width := 4, Height := 6) {
	return Map("id", Id, "x", X, "y", Y, "width", Width, "height", Height)
}

_TACN_Result(Hits := 0, TextHits := 0) {
	Result := Map("image", Map("width", 100, "height", 80, "scale", 2, "frame", Map("x", 1000, "y", 500)))
	if Hits
		Result["hits"] := Hits
	if TextHits
		Result["text_hits"] := TextHits
	return Result
}

_TACN_Error(Fn) {
	try Fn.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}





; ===============================
; ===============================
; ======= 2/ Construction =======
; ===============================
; ===============================

_TACN_Construction() {
	World := _TACN_World()
	for Name in ["foreground", "state", "scan", "click", "now_ms", "log"] {
		Ports := World.Ports.Clone()
		Ports.Delete(Name)
		AssertEqual("ValueError: An auto-click session needs the port " . Name . ".",
			_TACN_Error(((P) => AutoClickSession(P, World.Plan, World.Settings)).Bind(Ports)))
	}
	AssertEqual("ValueError: An auto-click session needs its cooldown.",
		_TACN_Error(() => AutoClickSession(World.Ports, World.Plan, Map())))
	Session := World.Session()
	AssertEqual(1, Session.Generation)
	AssertEqual(0, Session.Busy)
	AssertEqual(0, Session.Clicks)
	AssertEqual("", Session.LastReason)
	AssertEqual(0, Session.LastClicks.Count)
}
Test("auto-click session: it is refused without a port or its cooldown and starts idle", _TACN_Construction)





; =======================
; =======================
; ======= 3/ Tick =======
; =======================
; =======================

_TACN_Scanned() {
	World := _TACN_World()
	Session := World.Session()
	Session.Tick()
	AssertEqual(1, World.Scans.Length)
	Scan := World.Scans[1]
	AssertEqual(11, Scan.Window)
	AssertTrue(Scan.Request["templates"] == World.Plan["templates"])
	AssertTrue(Scan.Request["text_targets"] == World.Plan["text_targets"])
	AssertEqual("the options", Scan.Request["options"])
	AssertEqual("the ocr", Scan.Request["ocr"])
	AssertEqual(1, Session.Busy)
	World.Asked := 0
	Session.Tick()
	AssertEqual(1, World.Scans.Length, "one scan at a time")
	AssertEqual(0, World.Asked, "a busy tick asks nothing")
}
Test("auto-click session: a tick scans the foreground window once at a time", _TACN_Scanned)

_TACN_NotScanned() {
	World := _TACN_World(Map("auto_click", 0))
	World.Session().Tick()
	AssertEqual(0, World.Asked, "a plan that clicks nothing looks at nothing")
	for Entry in [Map("templates", []), Map("text_targets", [])] {
		World := _TACN_World(Entry)
		World.Session().Tick()
		AssertEqual(1, World.Scans.Length, "one kind of target is enough " . A_Index)
	}
	World := _TACN_World(Map("templates", [], "text_targets", []))
	Session := World.Session()
	Session.Tick()
	AssertEqual(0, World.Scans.Length, "no target")
	AssertEqual(0, Session.Busy)
}
Test("auto-click session: nothing is scanned without auto-click or a target", _TACN_NotScanned)

_TACN_Guarded() {
	for Guard in [["locked", "screen_locked"], ["paused", "paused"], ["secure_field", "secure_field"]] {
		World := _TACN_World()
		World.State[Guard[1]] := 1
		Session := World.Session()
		Session.Tick()
		Session.Tick()
		AssertEqual(0, World.Scans.Length, Guard[1])
		AssertEqual(Guard[2], Session.LastReason)
		AssertEqual("debug|Auto-click waits: reason={1}.|" . Guard[2] . "`n", World.Lines(), "logged once")
	}
	for Front in ["", Map("app_id", "a.exe"), Map("window", "", "app_id", "a.exe")] {
		World := _TACN_World()
		World.Front := Front
		Session := World.Session()
		Session.Tick()
		AssertEqual("no_foreground_window", Session.LastReason, "front " . A_Index)
	}
	World := _TACN_World(Map("allowed_apps", ["b.exe"]))
	Session := World.Session()
	Session.Tick()
	AssertEqual("app_not_allowed", Session.LastReason)
	World.Front := Map("window", 11)
	Session.Tick()
	AssertEqual("app_not_allowed", Session.LastReason, "a window without an app is not allowed")
}
Test("auto-click session: a refused tick scans nothing and logs its reason once", _TACN_Guarded)

_TACN_NewReason() {
	World := _TACN_World()
	Session := World.Session()
	Session.NoteRefusal("paused")
	Session.NoteRefusal("cooldown")
	Session.NoteRefusal("paused")
	AssertEqual(3, World.Logs.Length, "each change is logged")
}
Test("auto-click session: a refusal is logged again after another one", _TACN_NewReason)





; =====================================
; =====================================
; ======= 4/ Answers and clicks =======
; =====================================
; =====================================

_TACN_Clicked() {
	World := _TACN_World()
	Session := World.Session()
	Session.NoteRefusal("cooldown")
	World.Logs := []
	Session.Tick()
	World.Answer(_TACN_Result([_TACN_Hit("first"), _TACN_Hit("second", 30, 30)], [_TACN_Hit("word")]))
	AssertEqual(0, Session.Busy)
	AssertEqual("1006,511", World.Clicks[1], "the center of the hit on screen")
	AssertEqual(1, World.Clicks.Length, "one click per answer")
	AssertEqual(1, Session.Clicks)
	AssertEqual(50000, Session.LastClicks["first"])
	AssertEqual("", Session.LastReason)
	AssertEqual("info|Auto-click on {1}: reason={2}.|first|click`n", World.Lines())
	AssertEqual("1:first", World.Counted[1])
	; The same prompt waits its cooldown; the next one is clicked.
	World.Logs := []
	Session.Tick()
	World.Answer(_TACN_Result([_TACN_Hit("first"), _TACN_Hit("second", 30, 30)]))
	AssertEqual("1016,516", World.Clicks[2])
	AssertEqual("2:second", World.Counted[2])
	AssertContains(World.Lines(), "debug|Auto-click waits: reason={1}.|cooldown`n")
}
Test("auto-click session: the first admitted hit is clicked at its center and counted", _TACN_Clicked)

_TACN_TextAndMissing() {
	World := _TACN_World()
	World.Ports.Delete("on_click")
	Session := World.Session()
	Session.Tick()
	World.Answer(_TACN_Result(, [_TACN_Hit("word")]))
	AssertEqual(1, Session.Clicks, "a text target, without hits or a counter port")
	Session.Tick()
	World.Answer(_TACN_Result([_TACN_Hit("outside", 99, 0)], [_TACN_Hit("other")]))
	AssertEqual(2, Session.Clicks, "an image refused leaves the text its turn")
	AssertTrue(Session.LastClicks.Has("other"))
	Session.Tick()
	World.Answer(_TACN_Result())
	AssertEqual(2, World.Clicks.Length, "an answer without any hit")
}
Test("auto-click session: text targets are clicked when no image target is", _TACN_TextAndMissing)

_TACN_SendRefused() {
	World := _TACN_World()
	World.Sends := false
	Session := World.Session()
	Hits := [_TACN_Hit("first"), _TACN_Hit("second")]
	Base := Map("app_id", "a.exe", "has_window", 1, "allowed_apps", [], "locked", 0, "paused", 0, "secure_field", 0)
	AssertFalse(Session.TryClick(Base, _TACN_Result(), Hits))
	AssertEqual(1, World.Clicks.Length, "a click that cannot be sent ends the answer")
	AssertEqual(0, Session.Clicks)
	AssertEqual(0, Session.LastClicks.Count)
	AssertEqual("warn|Auto-click on {1} could not be sent.|first`n", World.Lines())
	World.Sends := true
	AssertTrue(Session.TryClick(Base, _TACN_Result(), Hits))
	AssertFalse(Session.TryClick(Base, _TACN_Result(), []))
	AssertFalse(Base.Has("window"), "the tick's state is not changed by a hit")
}
Test("auto-click session: a click that cannot be sent is warned and not counted", _TACN_SendRefused)

_TACN_LateRefusals() {
	for Change in [["locked", "screen_locked"], ["paused", "paused"], ["secure_field", "secure_field"]] {
		World := _TACN_World()
		Session := World.Session()
		Session.Tick()
		World.State := Map(Change[1], 1)
		World.Answer(_TACN_Result([_TACN_Hit("first")]))
		AssertEqual(0, World.Clicks.Length, Change[1] . " after the scan")
		AssertEqual(Change[2], Session.LastReason)
	}
	for Front in ["", Map("app_id", "a.exe"), Map("window", 12, "app_id", "a.exe")] {
		World := _TACN_World()
		Session := World.Session()
		Session.Tick()
		World.Front := Front
		World.Answer(_TACN_Result([_TACN_Hit("first")]))
		AssertEqual(0, World.Clicks.Length, "focus moved " . A_Index)
		AssertEqual("no_foreground_window", Session.LastReason)
	}
}
Test("auto-click session: a lock, pause, secure field or focus change during the scan stops the click",
	_TACN_LateRefusals)

_TACN_Failed() {
	for Entry in [["ocr_timeout", "ocr_timeout"], ["", "capture_unavailable"]] {
		World := _TACN_World()
		Session := World.Session()
		Session.Tick()
		World.Answer(0, Entry[1])
		AssertEqual(Entry[2], Session.LastReason)
		AssertEqual(0, Session.Busy, "the next tick may scan")
	}
	World := _TACN_World()
	Session := World.Session()
	Session.Tick()
	World.Scans[1].Callback.Call(0)
	AssertEqual("capture_unavailable", Session.LastReason, "no reason given")
}
Test("auto-click session: a failed scan names its reason and frees the next tick", _TACN_Failed)

_TACN_Stopped() {
	World := _TACN_World()
	Session := World.Session()
	Session.Tick()
	Session.Stop()
	AssertEqual(2, Session.Generation)
	AssertEqual(0, Session.Busy)
	Session.Tick()
	World.Scans[1].Callback.Call(_TACN_Result([_TACN_Hit("first")]), "")
	AssertEqual(0, World.Clicks.Length, "an answer of before the stop")
	AssertEqual(1, Session.Busy, "it does not free the newer scan")
}
Test("auto-click session: a stopped session ignores a late answer", _TACN_Stopped)
