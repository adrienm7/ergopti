; tests/unit/ai/ui_mutation/browser_support.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: browser fixtures
; DESCRIPTION:
; Shared fixtures for the model browser tests: reversible replacement of a
; production function, the recorder of its calls and a scoped swap of the
; browser's module state.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Reversible Seams =========
; =====================================
; =====================================

class BrowserMutScope {
	__New() {
		this.Undo := []
		this.Calls := []
	}

	/** Replaces a production function for this scope; its calls reach Impl. */
	Stub(Target, Impl) {
		Had := Target.HasOwnProp("Call")
		Desc := Had ? Target.GetOwnPropDesc("Call") : 0
		Target.DefineProp("Call", {Call: (This, Args*) => Impl(Args*)})
		this.Undo.Push(() => Had ? Target.DefineProp("Call", Desc) : Target.DeleteProp("Call"))
	}

	/** Replaces a function whose first parameter is by reference. */
	StubByRef(Target, Impl) {
		Had := Target.HasOwnProp("Call")
		Desc := Had ? Target.GetOwnPropDesc("Call") : 0
		Target.DefineProp("Call", {Call: (This, &Value) => Impl(&Value)})
		this.Undo.Push(() => Had ? Target.DefineProp("Call", Desc) : Target.DeleteProp("Call"))
	}

	/** Records every call of a production function and answers Result. */
	Spy(Target, Name, Result := "") {
		this.Stub(Target, ObjBindMethod(this, "_Record", Name, Result))
	}

	_Record(Name, Result, Args*) {
		this.Calls.Push({name: Name, args: Args})
		return Result
	}

	/** Every recorded call of one name. */
	Of(Name) {
		Found := []
		for Call in this.Calls
			if Call.name == Name
				Found.Push(Call)
		return Found
	}

	Cleanup(Action) {
		this.Undo.Push(Action)
	}

	Restore() {
		while this.Undo.Length
			this.Undo.Pop().Call()
	}
}

/** Saves the browser's module state and resets it to a fresh, closed page. */
BrowserMutState(Scope) {
	global _LLM_MBW_Gui, _LLM_MBW_WebView, _LLM_MBW_Controller, _LLM_MBW_MsgSub
	global _LLM_MBW_Ready, _LLM_MBW_Queue, _LLM_MBW_ResetDone, _LLM_MBW_SessionEpoch
	global _LLM_MBW_Rows, _LLM_MBW_Tools, _LLM_MBW_Listings, _LLM_MBW_ListingQueue
	global _LLM_MBW_ListingEpoch, _LLM_MBW_PullPercents, _LLM_MBW_InstallRefusedKey
	global _LLM_MBW_SubscriptionOwner, _LLM_MBW_RetiredHosts, _LLM_Menu, LLM_PULL_PERCENT_LISTENER
	Saved := Map()
	Saved["gui"] := IsSet(_LLM_MBW_Gui) ? [_LLM_MBW_Gui] : []
	Saved["view"] := IsSet(_LLM_MBW_WebView) ? [_LLM_MBW_WebView] : []
	Saved["controller"] := IsSet(_LLM_MBW_Controller) ? [_LLM_MBW_Controller] : []
	Saved["sub"] := IsSet(_LLM_MBW_MsgSub) ? [_LLM_MBW_MsgSub] : []
	Saved["values"] := [_LLM_MBW_Ready, _LLM_MBW_Queue, _LLM_MBW_ResetDone, _LLM_MBW_SessionEpoch,
		_LLM_MBW_Rows, _LLM_MBW_Tools, _LLM_MBW_Listings, _LLM_MBW_ListingQueue, _LLM_MBW_ListingEpoch,
		_LLM_MBW_PullPercents, _LLM_MBW_InstallRefusedKey, _LLM_MBW_SubscriptionOwner,
		_LLM_MBW_RetiredHosts, _LLM_Menu]
	Saved["listener"] := IsSet(LLM_PULL_PERCENT_LISTENER) ? [LLM_PULL_PERCENT_LISTENER] : []
	_LLM_MBW_Gui := unset
	_LLM_MBW_WebView := unset
	_LLM_MBW_Controller := unset
	_LLM_MBW_MsgSub := unset
	_LLM_MBW_Ready := false
	_LLM_MBW_Queue := []
	_LLM_MBW_ResetDone := false
	_LLM_MBW_SessionEpoch := 500
	_LLM_MBW_Rows := Map()
	_LLM_MBW_Tools := Map()
	_LLM_MBW_Listings := Map()
	_LLM_MBW_ListingQueue := []
	_LLM_MBW_ListingEpoch := 0
	_LLM_MBW_PullPercents := Map()
	_LLM_MBW_InstallRefusedKey := ""
	_LLM_MBW_SubscriptionOwner := 0
	_LLM_MBW_RetiredHosts := []
	_LLM_Menu := Map("backend", "ollama", "model", "")
	Scope.Cleanup(BrowserMutStateRestore.Bind(Saved))
}

BrowserMutStateRestore(Saved) {
	global _LLM_MBW_Gui, _LLM_MBW_WebView, _LLM_MBW_Controller, _LLM_MBW_MsgSub
	global _LLM_MBW_Ready, _LLM_MBW_Queue, _LLM_MBW_ResetDone, _LLM_MBW_SessionEpoch
	global _LLM_MBW_Rows, _LLM_MBW_Tools, _LLM_MBW_Listings, _LLM_MBW_ListingQueue
	global _LLM_MBW_ListingEpoch, _LLM_MBW_PullPercents, _LLM_MBW_InstallRefusedKey
	global _LLM_MBW_SubscriptionOwner, _LLM_MBW_RetiredHosts, _LLM_Menu, LLM_PULL_PERCENT_LISTENER
	if Saved["gui"].Length
		_LLM_MBW_Gui := Saved["gui"][1]
	else
		_LLM_MBW_Gui := unset
	if Saved["view"].Length
		_LLM_MBW_WebView := Saved["view"][1]
	else
		_LLM_MBW_WebView := unset
	if Saved["controller"].Length
		_LLM_MBW_Controller := Saved["controller"][1]
	else
		_LLM_MBW_Controller := unset
	if Saved["sub"].Length
		_LLM_MBW_MsgSub := Saved["sub"][1]
	else
		_LLM_MBW_MsgSub := unset
	Values := Saved["values"]
	_LLM_MBW_Ready := Values[1], _LLM_MBW_Queue := Values[2], _LLM_MBW_ResetDone := Values[3]
	_LLM_MBW_SessionEpoch := Values[4], _LLM_MBW_Rows := Values[5], _LLM_MBW_Tools := Values[6]
	_LLM_MBW_Listings := Values[7], _LLM_MBW_ListingQueue := Values[8], _LLM_MBW_ListingEpoch := Values[9]
	_LLM_MBW_PullPercents := Values[10], _LLM_MBW_InstallRefusedKey := Values[11]
	_LLM_MBW_SubscriptionOwner := Values[12], _LLM_MBW_RetiredHosts := Values[13], _LLM_Menu := Values[14]
	if Saved["listener"].Length
		LLM_PULL_PERCENT_LISTENER := Saved["listener"][1]
	else
		LLM_PULL_PERCENT_LISTENER := unset
}

/** Runs a test body with a scope that restores every seam it replaced. */
BrowserMutRun(Body) {
	Scope := BrowserMutScope()
	try {
		BrowserMutState(Scope)
		Body.Call(Scope)
	} finally {
		; A timer the body armed is served here, by its own seams: every page is the
		; session 500, and the next test counted the script of this one as its own.
		try TestTimerTurn()
		finally Scope.Restore()
	}
}

/** Lets the one-shot timers queued by the code under test run. */
BrowserMutDrain() {
	PreviousCritical := Critical("Off")
	try Sleep(80)
	finally Critical(PreviousCritical)
}

_BrowserMutCount(Text, Needle) {
	StrReplace(Text, Needle, "", , &Count)
	return Count
}

_BrowserMutThrow(Message := "stubbed failure", *) {
	throw Error(Message)
}

_BrowserMutBrands(*) {
	return Map("api", Map("brand", "Remote", "emoji", "W", "kind", "cloud"),
		"ollama", Map("brand", "Llama", "emoji", "L", "kind", "local"),
		"mlx", Map("brand", "Mx", "emoji", "M", "kind", "local"),
		"mtplx", Map("brand", "Tp", "emoji", "T", "kind", "local"))
}
