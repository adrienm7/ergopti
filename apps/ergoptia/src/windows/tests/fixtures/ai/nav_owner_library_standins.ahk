; tests/fixtures/ai/nav_owner_library_standins.ahk

; ==============================================================================
; MODULE: Navigation Owner Library Stand-Ins
; DESCRIPTION:
; The native library and the layout the shipped navigation owner reads, as
; recording doubles: every export answers what the case chose, nothing is loaded
; and no hook is installed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Library =======
; ==========================
; ==========================
; What the doubles answer: the module the library loads as, the export that is
; missing, and one function per export name.
global _LNLB := {Module: 77, Missing: "", MissingAddress: 0, Names: Map(), Answers: Map(), Journal: []}
global _VendorDir := "V:\vendor"

DllCall(Target, Args*) {
	if Target is String {
		switch Target {
			case "Kernel32\LoadLibraryW":
				_LOCH_Note("load " . Args[2])
				return _LNLB.Module
			case "Kernel32\GetProcAddress":
				_LOCH_Equal(_LNLB.Module, Args[2], "the exports are the loaded library's")
				if Args[4] == _LNLB.Missing
					return _LNLB.MissingAddress
				Address := 1000 + _LNLB.Names.Count
				_LNLB.Names[Address] := Args[4]
				return Address
			case "Kernel32\FreeLibrary":
				_LOCH_Note("free " . Args[2])
				return 1
		}
		throw Error("an unexpected system call: " . Target)
	}
	Name := _LNLB.Names[Target]
	_LOCH_Note(Name)
	return _LNLB.Answers.Has(Name) ? _LNLB.Answers[Name].Call(Args) : 0
}

; A report raised while the thread is uninterruptible comes at once here.
SetTimer(Callback, Period := 250, *) => Period == -1 ? Callback.Call() : 0
_LNLB_Told(Level, Template, Values*) => _LNLB.Journal.Push(Level . " " . Format(Template, Values*))
LoggerDebug(Tag, Template, Values*) => _LNLB_Told("debug", Template, Values*)
LoggerWarn(Tag, Template, Values*) => _LNLB_Told("warn", Template, Values*)
LoggerError(Tag, Template, Values*) => _LNLB_Told("error", Template, Values*)
KS_NativeKeyPressPort(Port) => _LOCH_Note("key port " . Type(Port))

; The errors told since the last question, without their common start.
_LNLB_Errors() {
	global _LLM_NavEventOwnerReportTimes := Map()
	Text := ""
	for Line in _LNLB.Journal
		if SubStr(Line, 1, 6) == "error "
			Text .= (Text == "" ? "" : " | ") . SubStr(Line, StrLen("error Keyboard arbiter failure: ") + 1)
	_LNLB.Journal := []
	return Text
}





; =========================
; =========================
; ======= 2/ Layout =======
; =========================
; =========================
global KEYLAYOUT_NEUTRAL_STATE := "none"
global _LNLB_Model := Map("name", "stub")

DigitRow_BindingSource() => 0
DigitRow_CaptureBinding(*) => 0
NumberRowEffectiveMode() => "native"
_KLE_CanonicalSourceOwner(*) => 0
KeylayoutEmulation_CaptureCanonicalSource() {
	return Map("active", 1, "model", _LNLB_Model, "layout_name", "stub", "current", _LNLB_Always.Bind(), "read", _LNLB_Row.Bind())
}
_LNLB_Always() => true
_LNLB_Row(Request, State, Scan, Shift) {
	return Map("before_id", 0, "after_id", 0, "kind", 1, "output", Shift ? "A" : "a", "index", Shift, "keycode", 0, "scan", Scan)
}
Keylayout_Resolve(Model, Index, Code) => Map("Kind", "text", "Text", Index ? "A" : "a")

; The source of a refresh: no layout, or one whose only key types a letter.
_LNLB_Source(Active) {
	Source := Map("active", Active, "caps", 0)
	if Active
		for Name, Value in Map("model", _LNLB_Model, "layout_name", "stub", "keys", Map("SC010", 0),
				"composition_state", "none", "capture", _LNLB_Recipe, "eligible", (*) => true)
			Source[Name] := Value
	return Source
}
_LNLB_Recipe(Scan, Shift, *) {
	return Map("model", _LNLB_Model, "layout_id", "stub", "scan", Scan, "index", Shift, "keycode", 0)
}





; =========================
; =========================
; ======= 3/ Scopes =======
; =========================
; =========================
_LNLB_Loader(Request := "load", Payload := 0) => _LLM_NavEventOwnerNativeEnsureLoaded(Request, Payload)
_LNLB_Refused(Message, Body, Label := "the call") => _LOCH_Throws(Body, Error, Message, Label)

; Runs ``Body`` while a global, given by reference, holds ``Value``.
_LNLB_With(Ref, Value, Body) {
	Saved := %Ref%
	%Ref% := Value
	try Body.Call()
	finally %Ref% := Saved
}

; Runs ``Body`` while a foreign callable stands for ``Target``.
_LNLB_Replaced(Target, Body) {
	Target.DefineProp("Call", {Call: (*) => 1})
	try Body.Call()
	finally Object.Prototype.DeleteProp.Call(Target, "Call")
}

_LNLB_Critical(Body) {
	Previous := Critical("On")
	try Body.Call()
	finally Critical(Previous)
}

; Runs ``Body(Scope, Frame, Candidate)`` in a sealed registration frame.
_LNLB_InFrame(Active, Body) {
	global _LLM_NavEventOwnerTerminalRouteRefreshing
	_LNLB_Critical(() => _LNLB_With(&_LLM_NavEventOwnerTerminalRouteRefreshing, true, Open))
	Open() {
		global _LLM_NavEventOwnerTerminalRouteGeneration
		Scope := _LNLB_Loader("begin_frame"), Frame := Scope["frame"], Source := _LNLB_Source(Active)
		try {
			Scope["capture_digit_source"].Call()
			_LLM_NavEventOwnerTerminalRouteGeneration += 1
			Frame["generation"] := _LLM_NavEventOwnerTerminalRouteGeneration
			Candidate := _LLM_NavEventOwnerTerminalRouteBuild(Source, Frame["generation"], Frame, Scope["guard"])
			Frame["candidate"] := Candidate
			Scope["seal_candidate"].Call()
			_LLM_NavEventOwnerTerminalRegistrationAdvance(Frame, Candidate, Source)
			_LLM_NavEventOwnerTerminalRegistrationRetain(Frame)
			Body.Call(Scope, Frame, Candidate)
		} finally _LNLB_Loader("close_scope", Scope)
	}
}

; Registers a candidate through the library, as a refresh without a port does.
_LNLB_Register(Scope, Frame, Candidate) {
	return Scope["native"].Call(Frame["owner"], Frame["generation"], Candidate["layout_id"],
		_LLM_NavEventOwnerTerminalRouteMarshal(Candidate["routes"]), Candidate["routes"].Length)
}

; Runs ``Body(Scope)`` in the stop scope of what the owner publishes.
_LNLB_InStop(Body) {
	global _LLM_NavEventOwnerStopping
	_LNLB_Critical(() => _LNLB_With(&_LLM_NavEventOwnerStopping, true, Open))
	Open() {
		Scope := _LNLB_Loader("begin_stop", _LLM_NavEventOwnerTerminalRouteUnknown)
		try Body.Call(Scope)
		finally _LNLB_Loader("close_scope", Scope)
	}
}

_LNLB_Refresh(Active := 0) {
	return LLM_NavEventOwner_RefreshTerminalRoutes(Map("terminal_route_source", (*) => _LNLB_Source(Active)))
}

; The library answers every registration with ``Status``.
_LNLB_Registers(Status) {
	_LNLB.Answers["ErgoptiNav_RegisterTerminalRoutes"] := (*) => Status
}

; The library answers which recipes a key still holds: a status, a count, its rows.
_LNLB_Holds(Status, Count, Ids*) {
	_LNLB.Answers["ErgoptiNav_ListTerminalHeldRecipes"] := Answer
	Answer(Args) {
		_LOCH_Equal(64, Args[6], "the capacity")
		for Index, Id in Ids
			NumPut("Int64", Id, Args[4], (Index - 1) * 8)
		%Args[8]% := Count
		return Status
	}
}

; Leaves the owner stopped by its library, whatever a case retained.
_LNLB_Stopped() {
	_LNLB.Answers := Map()
	_LOCH_Equal(1, LLM_NavEventOwner_Stop(), "the library stops")
	_LOCH_Equal(0, _LLM_NavEventOwnerTerminalRouteUnknown, "nothing is uncertain")
	_LOCH_Equal(0, _LLM_NavEventOwnerTerminalRouteRecipes.Count, "no recipe is left")
	_LOCH_Take(), _LNLB_Errors()
}
