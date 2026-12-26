; tests/unit/ai/ui_mutation/profiles/test_g7kill_editor.ahk

; ==============================================================================
; MODULE: Prompt Editor Mutation Tests: survivors
; DESCRIPTION:
; Interrupts landing between two construction steps, the Critical intervals of
; the publication blocks, a refused retirement during a failed opening and the
; place where a reset releases what it retired.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Interrupted opening =======
; ======================================
; ======================================

; Runs Change at the first Critical entered after the context is taken, which is
; where a pending thread interrupts just before the window is built.
_G7K_InterruptAfterContext(Change) {
	Begin := _PromptEdWeb_BeginContext
	Enter := Critical
	Armed := [false]
	_EdM_Stub(_PromptEdWeb_BeginContext, (Args*) => (Context := (Func.Prototype.Call)(Begin, Args*),
		Armed[1] := true, Context))
	_EdM_Stub(Critical, (Args*) => (Armed[1] && Args[1] == "On" ? (Armed[1] := false, Change()) : 0,
		(Func.Prototype.Call)(Enter, Args*)))
}

_G7K_PublishOther() {
	global _PromptEdWeb_Gui := {Hwnd: 1}
}

_G7K_Supersede() {
	global _PromptEdWeb_EditId := "newer"
}

_G7K_LateInterrupt(Change, State) {
	_G7K_InterruptAfterContext(Change)
	AssertEqual(1, _PromptEdWeb_TryOpen(0), "the newer owner answers the user")
	_EdM_Unstub(Critical)
	AssertEqual("", _EdM_Join(State.Steps), "no window is built for an outdated opening")
}
Test("prompt editor g7kill: a host published just before construction keeps the singleton",
	_EdM_OpeningCase.Bind(_G7K_LateInterrupt.Bind(_G7K_PublishOther)))
Test("prompt editor g7kill: a context replaced just before construction builds nothing",
	_EdM_OpeningCase.Bind(_G7K_LateInterrupt.Bind(_G7K_Supersede)))

_G7K_PublicationCritical(State) {
	Current := _PromptEdWeb_OpeningCurrent
	Seen := []
	_EdM_Stub(_PromptEdWeb_OpeningCurrent, (Context) =>
		(Seen.Push(A_IsCritical), (Func.Prototype.Call)(Current, Context)))
	_PromptEdWeb_TryOpen(0)
	AssertEqual(2, Seen.Length)
	AssertTrue(Seen[2] != 0, "the window is checked and published in one stretch")
	AssertEqual(0, A_IsCritical)
}
Test("prompt editor g7kill: the window is published atomically",
	_EdM_OpeningCase.Bind(_G7K_PublicationCritical))

_G7K_InstallCritical(State) {
	Startup := _PromptEdWeb_StartupCurrent
	Seen := []
	_EdM_Stub(_PromptEdWeb_StartupCurrent, (Window) =>
		(State.Steps.Length && State.Steps[State.Steps.Length] == "script" ? Seen.Push(A_IsCritical) : 0,
			(Func.Prototype.Call)(Startup, Window)))
	_PromptEdWeb_TryOpen(0)
	AssertTrue(Seen.Length >= 1)
	AssertTrue(Seen[1] != 0, "the browser is installed in one stretch")
}
Test("prompt editor g7kill: the browser is installed atomically",
	_EdM_OpeningCase.Bind(_G7K_InstallCritical))

_G7K_LostBeforeShow(State) {
	Startup := _PromptEdWeb_StartupCurrent
	Calls := []
	_EdM_Stub(_PromptEdWeb_StartupCurrent, (Window) =>
		(Calls.Push(1), Calls.Length == 1 ? false : (Func.Prototype.Call)(Startup, Window)))
	AssertEqual(1, _PromptEdWeb_TryOpen(0))
	AssertEqual("gui dress add onclose onsize destroy", _EdM_Join(State.Steps),
		"a window retired right after publication is never shown")
}
Test("prompt editor g7kill: a window lost right after publication is not shown",
	_EdM_OpeningCase.Bind(_G7K_LostBeforeShow))

; The cancellation lands after the subscription accepted its handle.
_G7K_CancelAfterSubscribe(Kind, State) {
	Subscribe := _PromptEdWeb_Subscribe
	_EdM_Stub(_PromptEdWeb_Subscribe, (Host, Which, Handler) =>
		(Result := (Func.Prototype.Call)(Subscribe, Host, Which, Handler),
			Which == Kind ? _EdM_Cancel() : 0, Result))
	AssertEqual(1, _PromptEdWeb_TryOpen(0), "a cancelled opening is not a refusal")
	AssertFalse(InStr(_EdM_Join(State.Steps), "mapping") > 0, "the retired browser receives nothing more")
	AssertEqual(1, State.Window.Destroys)
}
Test("prompt editor g7kill: a cancellation right after the message subscription ends the opening",
	_EdM_OpeningCase.Bind(_G7K_CancelAfterSubscribe.Bind("message")))
Test("prompt editor g7kill: a cancellation right after the navigation subscription ends the opening",
	_EdM_OpeningCase.Bind(_G7K_CancelAfterSubscribe.Bind("navigation")))

_G7K_CloseOnceRefused(State) {
	Refused := []
	State.At["close"] := () => (Refused.Length ? 0 : (Refused.Push(1), _PRF_Raise("busy browser")))
	State.ThrowAt["navigation"] := true
	AssertThrows(_PromptEdWeb_TryOpen.Bind(0))
	global _PromptEdWeb_RetiredHosts
	AssertEqual(2, State.Controller.Closes, "the failed opening retries the refused retirement")
	AssertEqual(1, State.Window.Destroys)
	AssertEqual(0, _PromptEdWeb_RetiredHosts.Length)
}
Test("prompt editor g7kill: a failed opening retries a refused browser close",
	_EdM_OpeningCase.Bind(_G7K_CloseOnceRefused))





; ==========================
; ==========================
; ======= 2/ Custody =======
; ==========================
; ==========================

_G7K_SubscribeCritical(State) {
	Host := _EdM_SubscribeFixture(State)
	Startup := _PromptEdWeb_StartupCurrent
	Seen := []
	_EdM_Stub(_PromptEdWeb_StartupCurrent, (Window) =>
		(Seen.Push(A_IsCritical), (Func.Prototype.Call)(Startup, Window)))
	AssertEqual(1, _PromptEdWeb_Subscribe(Host, "message", "handler"))
	AssertEqual(2, Seen.Length)
	AssertTrue(Seen[1] != 0, "the call is claimed under Critical")
	AssertTrue(Seen[2] != 0, "its result is stored under Critical")
	AssertEqual(0, A_IsCritical)
}
Test("prompt editor g7kill: a subscription is claimed and stored atomically",
	_EdM_Case.Bind(_G7K_SubscribeCritical))

_G7K_SubscribeLeavesOthers(State) {
	global _PromptEdWeb_RetiredHosts
	Host := _EdM_SubscribeFixture(State)
	Old := _EdM_Host(_EdM_Window(), _EdM_Controller())
	_PromptEdWeb_RetiredHosts := [Old]
	AssertEqual(1, _PromptEdWeb_Subscribe(Host, "message", "handler"))
	AssertEqual(0, Old.controller.Closes, "a live subscription settles no other host")
	AssertEqual(1, _PromptEdWeb_RetiredHosts.Length)
}
Test("prompt editor g7kill: only a retired subscription retries retirements",
	_EdM_Case.Bind(_G7K_SubscribeLeavesOthers))

; A retired record that notes the Critical state of each guarded access.
class _G7K_Record {
	__New(Seen) {
		this.Seen := Seen, this.message := 1, this.navigation := 1
		this.controller := _EdM_Controller(), this.gui := _EdM_Window(), this.view := 0
		this.closed := false, this._Closing := false
	}
	in_flight {
		get {
			this.Seen.Push(["claim", A_IsCritical])
			return false
		}
	}
	closing {
		get => this._Closing
		set {
			this.Seen.Push([value ? "claimed" : "released", A_IsCritical])
			this._Closing := value
		}
	}
}

_G7K_RetryCritical(State) {
	global _PromptEdWeb_RetiredHosts
	Seen := []
	Record := _G7K_Record(Seen)
	_PromptEdWeb_RetiredHosts := [Record]
	_PromptEdWeb_RetryRetiredHosts()
	AssertEqual(3, Seen.Length)
	for Entry in Seen
		AssertTrue(Entry[2] != 0, Entry[1] . " happens under Critical")
	AssertEqual(0, Record.message, "a settled record keeps no subscription")
	AssertEqual(0, Record.navigation)
	AssertEqual(0, _PromptEdWeb_RetiredHosts.Length)
	AssertEqual(0, A_IsCritical)
}
Test("prompt editor g7kill: a retirement is claimed and released atomically",
	_EdM_Case.Bind(_G7K_RetryCritical))

; Notes the Critical state at the moment its last reference is dropped.
class _G7K_Probe {
	__New(Name, Released) {
		this.Name := Name, this.Released := Released
	}
	Close() {
	}
	__Delete() {
		this.Released[this.Name] := A_IsCritical
	}
}

_G7K_ReleaseOutsideCritical(State) {
	global _PromptEdWeb_Gui, _PromptEdWeb_Controller, _PromptEdWeb_WebView
	global _PromptEdWeb_MsgSub, _PromptEdWeb_NavSub, _PromptEdWeb_OpeningSource
	Released := Map()
	_PromptEdWeb_Gui := _G7K_Probe("window", Released)
	_PromptEdWeb_OpeningSource := _G7K_Probe("source", Released)
	_PromptEdWeb_Controller := _G7K_Probe("controller", Released)
	_PromptEdWeb_WebView := _G7K_Probe("view", Released)
	_PromptEdWeb_MsgSub := _G7K_Probe("message", Released)
	_PromptEdWeb_NavSub := _G7K_Probe("navigation", Released)
	AssertEqual(1, _PromptEdWeb_Reset())
	AssertEqual(6, Released.Count)
	for Name, Interval in Released
		AssertEqual(0, Interval, "the retired " . Name . " is released outside the reset transaction")
}
Test("prompt editor g7kill: a reset releases what it retired outside Critical",
	_EdM_Case.Bind(_G7K_ReleaseOutsideCritical))





; ====================================
; ====================================
; ======= 3/ Messages and save =======
; ====================================
; ====================================

class _G7K_Args {
	__New(Text) {
		this.Text := Text
	}
	TryGetWebMessageAsString() => this.Text
}

_G7K_UnnamedAction(State) {
	Context := _PromptEdWeb_BeginContext(0)
	_PromptEdWeb_OnWebMessage(0, _G7K_Args('{"":"cancel","edit_id":"","epoch":' . Context.Epoch . '}'))
	AssertEqual(0, State.Deferred.Length, "a message without an action asks for nothing")
	AssertEqual(1, _EdM_LogsOf("warn").Length)
}
Test("prompt editor g7kill: a member with an empty name is not the action",
	_EdM_Case.Bind(_G7K_UnnamedAction))

_G7K_NamedAction(State) {
	Context := _PromptEdWeb_BeginContext(0)
	_PromptEdWeb_OnWebMessage(0, _G7K_Args('{"action":"cancel","edit_id":"","epoch":' . Context.Epoch . '}'))
	AssertEqual(1, State.Deferred.Length, "the named action is carried out")
	AssertEqual(0, _EdM_LogsOf("warn").Length)
}
Test("prompt editor g7kill: a page message is read by its action", _EdM_Case.Bind(_G7K_NamedAction))

_G7K_PersistDefaultPort(State) {
	global _LLM_Menu
	Commits := []
	_EdM_Stub(LLM_Menu_CommitMutation, (Context, Mutate, Apply, *) => (Commits.Push(Apply), "committed"))
	AssertEqual("committed", _PromptEdWeb_PersistProfile("", 1, "N", false, "P"))
	AssertTrue(Commits[1] == _PromptEdWeb_ApplyCommitted)
}
Test("prompt editor g7kill: a save needs no injected port", _EdM_Case.Bind(_G7K_PersistDefaultPort))
