; tests/fixtures/diagnostics/notepad_fake_driver.ahk

; ==============================================================================
; MODULE: Fake Driver In Front Of The Notepad Diagnostic
; DESCRIPTION:
; Answers, under the names the diagnostic calls, for the assertions, the LLM
; acceptance, the hotstring dispatch and the native worker. « Fault » names the
; one thing it does wrong, so a case states that the diagnostic refuses it.
; ==============================================================================

#Requires AutoHotkey v2.0

global Fault := "", DriverLog := [], Pointers := Map(), BeginResult := 0
global PollAnswer := [0, 4, 0], CloseAnswer := 0, HarnessState := 0, Token := 100
global _TEXT_NATIVE_OWNER := 0, _LLM_Bridge_Buffer := "", HSE_Buffer := "", _PrefixBuffer := ""
global _PrefixFocusedControlToken := 0, HSE_CONSUMED_DELIMITERS := "-.", _HSE_FireLogQueue := []
global _TextSenderNativeTestPort := 0, LAIET_HWND := 0, LAIET_CONTROL := 0
global WorkerName := "ergopti_nav_owner.dll", HostResolvers := 0, FocusAnswer := 0, Ring := ""

Note(Line) => DriverLog.Push(Line)

AssertEqual(Expected, Actual, Message := "") {
	if Expected !== Actual
		throw Error(Message)
}
AssertTrue(Value, Message := "") {
	if !Value
		throw Error(Message)
}

; ----- Native worker ---------------------------------------------------------

FakeBegin(Id, Window, Control, Pid, Deleted, Inserted) {
	Note("begin " . Id . " " . Window . " " . Control . " " . Pid . " [" . StrGet(Deleted, "UTF-16") . "] [" . StrGet(Inserted, "UTF-16") . "]")
	return BeginResult
}
FakePoll(Id, Phase, NativeError) {
	Note("poll " . Id)
	if PollAnswer.Length > 1
		NumPut("UInt", PollAnswer[2], Phase), NumPut("UInt", PollAnswer[3], NativeError)
	return PollAnswer[1]
}
FakeDecide(Id, Commit) {
	Note("decide " . Id . " " . Commit)
	return 0
}
FakeClose(Id) {
	Note("close " . Id)
	return CloseAnswer
}

WorkerPointers() {
	global Pointers
	if !Pointers.Count
		Pointers := Map("Begin", CallbackCreate(FakeBegin, , 6), "Poll", CallbackCreate(FakePoll, , 3),
			"Decide", CallbackCreate(FakeDecide, , 2), "Close", CallbackCreate(FakeClose, , 1))
	return Pointers
}

; The diagnostic stores the exports it resolved on its state object. An absent
; export is kept as absent; a resolved one is replaced by the fake worker.
HookExports() {
	for Name in ["Begin", "Poll", "Decide", "Close"]
		Object.Prototype.DefineProp(Name, { get: MissingProperty.Bind(Name), set: ResolvedExport.Bind(Name) })
}
MissingProperty(Name, This) {
	throw PropertyError(Name)
}
ResolvedExport(Name, This, Address) {
	global HarnessState := This
	This.DefineProp(Name, { value: Address ? WorkerPointers()[Name] : 0 })
}

; ----- LLM acceptance ---------------------------------------------------------

global Rewrite := 0

OutputHostResolverConfigure(Host, Identity, Title) {
	global HostResolvers := [Host, Identity, Title]
}
_LAIET_Run(Body) {
	global Rewrite := { Sent: [], Record: { Lifecycle: { Outcome: "" } } }
	Body(Rewrite.Sent, Rewrite.Record)
}
_LAIET_ConfigureRewrite(Record, Inserted, Deleted, Seed, Count) {
	Rewrite.Inserted := Inserted, Rewrite.Deleted := Deleted, Rewrite.Seed := Seed, Rewrite.Count := Count
}
LLM_Tooltip_GetAcceptSnapshot() => "snapshot"

_TextSenderNativeFocus() => FocusAnswer

_LLM_Accept_ClaimAndDispatch(Snapshot) {
	global _TEXT_NATIVE_OWNER, _LLM_Bridge_Buffer, Token
	Note("llm snapshot=" . Snapshot . " sendlevel=" . A_SendLevel . " buffer=[" . _LLM_Bridge_Buffer . "] document=[" . FakeEditor.Doc
		. "] caret=" . FakeEditor.First . " rewrite=[" . Rewrite.Inserted . "][" . Rewrite.Deleted . "][" . Rewrite.Seed . "][" . Rewrite.Count . "]")
	if Fault == "throw-after-begin" {
		Publish(Rewrite.Deleted, Rewrite.Inserted)
		throw Error("The fake driver died holding the worker.")
	}
	Rewrite.Record.Lifecycle.Outcome := Fault == "early-outcome" ? "accepted" : "claimed"
	if Fault == "rights"
		Note("rights " . HandleRights())
	Kept := Fault != "no-owner"
	Publish(Rewrite.Deleted, Rewrite.Inserted)
	if !Kept
		_TEXT_NATIVE_OWNER := 0
	if Fault == "early-mirror"
		_LLM_Bridge_Buffer := "early"
	return Fault != "dispatch"
}

; Claims the worker for one edit and schedules its completion.
Publish(Deleted, Inserted) {
	global _TEXT_NATIVE_OWNER, Token
	Port := _TextSenderNativeTestPort
	Token += 1
	_TEXT_NATIVE_OWNER := { Token: Token, Focus: Port["focus"](), Opts: Map("deleted_text", Deleted), Text: Inserted }
	Port["begin"](_TEXT_NATIVE_OWNER)
	Port["schedule"](Complete.Bind(_TEXT_NATIVE_OWNER, Deleted, Inserted))
}

Complete(Owner, Deleted, Inserted, *) {
	global _TEXT_NATIVE_OWNER, _LLM_Bridge_Buffer, PollAnswer, Ring
	Port := _TextSenderNativeTestPort
	PollAnswer := [0, Fault == "phase" ? 3 : 4, 0]
	if Fault != "unpolled"
		Port["poll"](Owner.Token)
	Port["decide"](Owner.Token, 1)
	Port["close"](Owner.Token)
	if Fault == "double-close"
		Port["close"](Owner.Token)
	Hse := Owner.HasOwnProp("Result")
	if Fault == "handle-kept"
		RefuseClosingWatchedHandle()
	Before := FakeEditor.Doc
	Text := SubStr(Before, 1, StrLen(Before) - StrLen(Deleted)) . Inserted
	FakeEditor.Doc := Fault == "text" ? Text . "?" : Text
	FakeEditor.First := StrLen(Text) - (Fault == "caret" ? 1 : 0)
	FakeEditor.Last := StrLen(Text) - (Fault == "selection" ? 1 : 0)
	if Hse
		CompleteHse(Owner, Text)
	else {
		_LLM_Bridge_Buffer := Fault == "mirror" ? "other" : Text
		Rewrite.Record.Lifecycle.Outcome := Fault == "outcome" ? "claimed" : "accepted"
		if Fault == "keyboard"
			Rewrite.Sent.Push("^v")
	}
	_TEXT_NATIVE_OWNER := 0
	; Unloads the worker under the diagnostic, so that its own release is refused.
	if Fault == "unloaded" && Hse && Deleted == "ct " {
		while Module := DllCall("GetModuleHandleW", "WStr", WorkerName, "Ptr")
			DllCall("FreeLibrary", "Ptr", Module)
	}
}

; ----- Hotstring dispatch ------------------------------------------------------

_HNP_Run(Body) => Body()
_AHK04_NormalSpec() => {}

HSE_DispatchMatch(Spec, EndChar) {
	global _TEXT_NATIVE_OWNER, HSE_Buffer, _PrefixBuffer
	Note("hse trigger=[" . Spec.Trigger . "] length=" . Spec.Length . " replacement=[" . Spec.Replacement . "] star=" . Spec.Star
		. " sensitive=" . Spec.CaseSensitive . " conform=" . Spec.CaseConform . " end=[" . EndChar . "] consumed=[" . HSE_CONSUMED_DELIMITERS
		. "] window=" . (LAIET_HWND == FocusAnswer["hwnd"]) . " buffers=[" . HSE_Buffer . "][" . _PrefixBuffer . "][" . _LLM_Bridge_Buffer . "] control=" . (_PrefixFocusedControlToken == LAIET_CONTROL)
		. " document=[" . FakeEditor.Doc . "] caret=" . FakeEditor.First)
	Seed := HSE_Buffer
	Replacement := SubStr(Seed, 1, 2) == "CT" ? StrUpper(Spec.Replacement) : Spec.Replacement
	if Fault == "not-map"
		return ""
	Result := Map("Pending", Fault != "not-pending", "FinalSucceeded", false)
	Port := _TextSenderNativeTestPort
	Publish(Seed, Replacement)
	_TEXT_NATIVE_OWNER.Result := Result
	if Fault == "early-buffer"
		HSE_Buffer := "early"
	return Result
}

CompleteHse(Owner, Text) {
	global HSE_Buffer, _LLM_Bridge_Buffer, Ring
	HSE_Buffer := Fault == "buffer" ? "other" : Text
	_LLM_Bridge_Buffer := Fault == "mirror" ? "other" : Text
	Ring := Fault == "ring" ? "?" : SubStr(Text, -1)
	Owner.Result["FinalSucceeded"] := Fault != "not-final"
	_HSE_FireLogQueue.Length := 0
	_HSE_FireLogQueue.Push("fire")
	if Fault == "queue"
		_HSE_FireLogQueue.Push("fire")
}

GetLastSentCharacterAt(Position) => Position == -1 ? Ring : "position " . Position
