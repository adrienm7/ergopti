; tests/unit/hotstrings/engine/engine/test_inline_completion_erase.ahk

; ==============================================================================
; MODULE: Browser Inline Completion Erase Tests
; DESCRIPTION:
; A browser's address bar completes « abc » to « abc|def.com » with the suffix
; selected, and the first Backspace of an expansion only clears that selection:
; the trigger kept its first character (maintainer, macOS, 2026-12-09; the same
; count on Windows). These scenarios type through the production callbacks into
; a field that completes as Chrome's address bar does, and read what is left.
; The selection is read through the inline completion ports, the expansion goes
; out through the deferred owner and its native capture ports.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the simulated address bar completes, by typed prefix.
global _HICE_History := ["abcdef.com", "ghost.org"]





; ==================================
; ==================================
; ======= 1/ The address bar =======
; ==================================
; ==================================

; The completion the address bar selects after Typed, "" when none.
_HICE_Completion(Typed) {
	global _HICE_History
	if Typed == ""
		return ""
	for _, Address in _HICE_History
		if StrLen(Address) > StrLen(Typed) && SubStr(Address, 1, StrLen(Typed)) == Typed
			return SubStr(Address, StrLen(Typed) + 1)
	return ""
}

; Applies a sent burst to the field: each Backspace clears the selection
; first, then erases one character; the text replaces what is left.
_HICE_Apply(State, Payload) {
	Erased := 0
	if RegExMatch(Payload, "^\{BackSpace (\d+)\}", &Count) {
		Erased := Integer(Count[1])
		Payload := SubStr(Payload, Count.Len + 1)
	}
	while SubStr(Payload, 1, 11) == "{BackSpace}" {
		Erased += 1
		Payload := SubStr(Payload, 12)
	}
	loop Erased {
		if State.Selected != ""
			State.Selected := ""
		else
			State.Screen := SubStr(State.Screen, 1, Max(0, StrLen(State.Screen) - 1))
	}
	AssertEqual("{Text}", SubStr(Payload, 1, 6), "the replacement is literal text")
	State.Screen .= SubStr(Payload, 7)
	State.Selected := ""
}

; Types Keys into a field of Host whose focused control has ControlClass,
; with the selection worker Ready or not, and returns the field and the reads.
; @returns {Object} { Screen, Selected, Asked, Sends }
_HICE_Field(Keys, Host := "chrome.exe", ControlClass := "Chrome_WidgetWin_1", Ready := true) {
	global CategoryEnabled, Features, ScriptInformation, _SendHook
	global _PrefixBuffer, _PrefixFocusedControlToken, _PrefixVisibleFireDecisions
	global _LLM_Bridge_Active, _LLM_Bridge_AgentFeeding, _KLLastShownSuggestion
	global HSE_Buffer, _HSE_TerminalOwner, _HSE_TerminalReplayPending, _PrefixModifierIsDown
	global _HSResolveCache, _HSResolveGen, HSE_RepeatEnabled, HSE_PersonalInfoCombosEnabled
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerPort, _LLM_NavEventOwnerQuarantined
	global _LLM_NavEventOwnerStarting, _LLM_NavEventOwnerStartRollbackPending
	global _LLM_NavEventOwnerStopping, _LLM_NavEventOwnerStopPending
	global _LLM_NavEventOwnerPendingStopRecovery, _LLM_NavEventOwnerLifecycleQuiesced
	Saved := { Repeat: HSE_RepeatEnabled, Combos: HSE_PersonalInfoCombosEnabled,
		Categories: CategoryEnabled, Features: Features, Script: ScriptInformation,
		Send: _SendHook, Active: _LLM_Bridge_Active, Agent: _LLM_Bridge_AgentFeeding,
		Decisions: _PrefixVisibleFireDecisions, Suggestion: _KLLastShownSuggestion,
		ResolverCache: _HSResolveCache, NavStarted: _LLM_NavEventOwnerStarted,
		Token: _PrefixFocusedControlToken, Mods: _PrefixModifierIsDown,
		NavPort: _LLM_NavEventOwnerPort, NavFlags: [_LLM_NavEventOwnerQuarantined,
			_LLM_NavEventOwnerStarting, _LLM_NavEventOwnerStartRollbackPending,
			_LLM_NavEventOwnerStopping, _LLM_NavEventOwnerStopPending,
			_LLM_NavEventOwnerPendingStopRecovery, _LLM_NavEventOwnerLifecycleQuiesced] }
	State := { Screen: "", Selected: "", Asked: 0, Sends: 0, Done: false }
	NoPrefeed(*) {
	}
	Capture(Name, Args*) {
		_HICE_Apply(State, Args[1])
		State.Sends += 1
		return true
	}
	Ask(Host, OnAnswer) {
		State.Asked += 1
		OnAnswer.Call(StrLen(State.Selected), "ok")
		return true
	}
	Begin(Token) => 1
	Release(Committed, Token) {
		SetTimer(() => State.Done := true, -5)
		return 1
	}
	Snapshot(Token) => Map("token", Token, "phase", 0, "queued", 0,
		"replayed", 0, "last_os_error", 0, "release_kind", 0)
	try {
		HSE_TestReset()
		KLHook.prev_app := Host
		KLHook.prev_title := "Address bar"
		_Stub_SetOutputHost(Host, "Address bar")
		CategoryEnabled := Map("Hotstrings", true)
		Features := Map()
		ScriptInformation := Map("MagicKey", "★")
		_LLM_Bridge_Active := false
		_LLM_Bridge_AgentFeeding := false
		_PrefixBuffer := ""
		_PrefixFocusedControlToken := 1
		_PrefixModifierIsDown := (*) => false
		_PrefixVisibleFireDecisions := []
		_KLLastShownSuggestion := ""
		_HSResolveCache := Map("magickey|replace", { gen: _HSResolveGen, val: { ShowTooltip: false, Priority: HSE_PRIORITY_COMMON } })
		_SendHook := Capture
		_LLM_NavEventOwnerStarted := true
		_LLM_NavEventOwnerQuarantined := false, _LLM_NavEventOwnerStarting := false
		_LLM_NavEventOwnerStartRollbackPending := false, _LLM_NavEventOwnerStopping := false
		_LLM_NavEventOwnerStopPending := false, _LLM_NavEventOwnerPendingStopRecovery := false
		_LLM_NavEventOwnerLifecycleQuiesced := false
		_LLM_NavEventOwnerPort := Map("begin_terminal", Begin,
			"commit_terminal", Release.Bind(true), "abort_terminal", Release.Bind(false),
			"get_terminal", Snapshot)
		HSE_InlineCompletionConfigure(Map("ready", () => Ready, "ask", Ask,
			"control_class", () => ControlClass, "run", (Fn) => SetTimer(Fn, -1)))
		HSE_RepeatEnabled := false
		HSE_PersonalInfoCombosEnabled := false
		for _, Entry in [["abc", "salut"], ["gh★", "github"]]
			HSE_RegisterFromTomlFlags(false, "*", Entry[1], Entry[2], Map("OnlyText", true,
				"Category", "magickey", "Section", "replace", "TimeActivationSeconds", 0))
		_PrefixSetBuffer("")
		loop parse Keys {
			; A typed character replaces the selection, then the bar completes.
			State.Selected := ""
			State.Screen .= A_LoopField
			State.Selected := _HICE_Completion(State.Screen)
			State.Done := false
			_OnPrefixChar(0, A_LoopField, NoPrefeed, (*) => true)
			if (_HSE_TerminalOwner is Map) {
				Started := A_TickCount
				while !State.Done && ((A_TickCount - Started) & 0xFFFFFFFF) < TEST_NATIVE_SETTLE_TIMEOUT_MS
					Sleep(-1)
			}
		}
		return State
	} finally {
		_PrefixInvalidateDeferredEffects()
		HSE_InlineCompletionConfigure(0)
		_HSE_TerminalOwner := 0
		_HSE_TerminalReplayPending := 0
		HSE_RepeatEnabled := Saved.Repeat, HSE_PersonalInfoCombosEnabled := Saved.Combos
		HSE_TestReset()
		CategoryEnabled := Saved.Categories, Features := Saved.Features
		ScriptInformation := Saved.Script, _SendHook := Saved.Send
		_LLM_Bridge_Active := Saved.Active, _LLM_Bridge_AgentFeeding := Saved.Agent
		_PrefixVisibleFireDecisions := Saved.Decisions, _KLLastShownSuggestion := Saved.Suggestion
		_HSResolveCache := Saved.ResolverCache, _LLM_NavEventOwnerStarted := Saved.NavStarted
		_LLM_NavEventOwnerPort := Saved.NavPort, _PrefixFocusedControlToken := Saved.Token
		_PrefixModifierIsDown := Saved.Mods
		_LLM_NavEventOwnerQuarantined := Saved.NavFlags[1]
		_LLM_NavEventOwnerStarting := Saved.NavFlags[2]
		_LLM_NavEventOwnerStartRollbackPending := Saved.NavFlags[3]
		_LLM_NavEventOwnerStopping := Saved.NavFlags[4]
		_LLM_NavEventOwnerStopPending := Saved.NavFlags[5]
		_LLM_NavEventOwnerPendingStopRecovery := Saved.NavFlags[6]
		_LLM_NavEventOwnerLifecycleQuiesced := Saved.NavFlags[7]
		SimulateRegularApp()
		_PrefixSetBuffer("")
	}
}





; ================================
; ================================
; ======= 2/ The scenarios =======
; ================================
; ================================

_HICE_AddressBarErasesTheWholeTrigger() {
	for _, Browser in ["chrome.exe", "msedge.exe", "firefox.exe"] {
		Class := Browser == "firefox.exe" ? "MozillaWindowClass" : "Chrome_WidgetWin_1"
		State := _HICE_Field("abc", Browser, Class)
		AssertEqual("salut", State.Screen, Browser . ": nothing of « abc » is left before the output")
		AssertEqual(1, State.Asked, Browser . ": the selection is read once, when the replacement fires")
	}
}
Test("inline completion: an address bar's selected completion is cleared before the trigger (inline-completion-erase)",
	_HICE_AddressBarErasesTheWholeTrigger)

_HICE_NothingSelectedKeepsTheCount() {
	; The typed ★ replaced the completion of « gh »: the exact count erases it.
	State := _HICE_Field("x gh★")
	AssertEqual(1, State.Asked, "a browser field is read when the replacement fires")
	AssertEqual("x github", State.Screen, "the text before the trigger stays")
}
Test("inline completion: a field with nothing selected keeps the exact erase (inline-completion-erase)",
	_HICE_NothingSelectedKeepsTheCount)

_HICE_OtherHostsAreNotAsked() {
	State := _HICE_Field("abc", "test.exe", "Edit")
	AssertEqual(0, State.Asked, "an application that is not a browser pays no read")
	State := _HICE_Field("abc", "chrome.exe", "Chrome_RenderWidgetHostHWND")
	AssertEqual(0, State.Asked, "a web page has no inline completion and is not read")
	State := _HICE_Field("abc", "chrome.exe", "Chrome_WidgetWin_1", false)
	AssertEqual(0, State.Asked, "a busy or stopped worker leaves the expansion immediate")
	AssertEqual(1, State.Sends, "the expansion is still typed at once")
}
Test("inline completion: only a browser's own field is read, and only with an idle worker (inline-completion-erase)",
	_HICE_OtherHostsAreNotAsked)

_HICE_DecisionFailsFast() {
	Threw := false
	try HSE_InlineCompletionBackspaces(-1, 0)
	catch ValueError
		Threw := true
	AssertTrue(Threw, "a negative erase is refused")
	Threw := false
	try HSE_InlineCompletionConfigure(Map("ready", () => true))
	catch ValueError
		Threw := true
	AssertTrue(Threw, "an incomplete port map is refused")
}
Test("inline completion: invalid counts and ports fail fast (inline-completion-erase)", _HICE_DecisionFailsFast)
