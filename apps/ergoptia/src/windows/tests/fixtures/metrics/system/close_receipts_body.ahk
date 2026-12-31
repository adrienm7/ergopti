; tests/fixtures/metrics/system/close_receipts_body.ahk

; ==============================================================================
; MODULE: Closing Receipt Cases
; DESCRIPTION:
; The rows an exit writes for a session already accepted: who may write one, what
; they hold, and each change that makes the answer no.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../journal/keystats_core.ahk

; The rows written since the last look, "field=value" in the order of the names.
Wrote() {
	Text := ""
	for Row in Keystats._pending_entries {
		Fields := ""
		for Name, Value in Row
			Fields .= Name == "_event_id" ? "" : " " . Name . "=" . Value
		Text .= (A_Index > 1 ? ", " : "") . SubStr(Fields, 2)
	}
	Keystats._pending_entries := []
	return Text
}

; What Callback is refused with: "Type: message".
Refusal(Callback) {
	try Callback()
	catch Error as Failure
		return Type(Failure) . ": " . Failure.Message
	return ""
}

; An exit that ends an idle of 10 in a session of 20.
Closing(SessionGeneration := 3, IdleGeneration := 2) {
	KLWatch.is_session_active := true, KLWatch.session_started_at := 1000, KLWatch.session_generation := SessionGeneration
	KLWatch.is_idle := true, KLWatch.idle_started_at := 5000, KLWatch.idle_generation := IdleGeneration
	Keystats._shutting_down := true, KLWatch.session_close_draining := true
	Child.clock := "2026-01-02 03:04:05.006"
	return Owned(Map("idle_end", 10, "session_end", 20))
}
Owned(Owner) {
	Owner.DefineProp("CloseAuthority", {Value: KLSessionCloseAuthority(Owner)})
	KLWatch.session_close := Owner
	return Owner
}
Issue(Kind := "session_end") => KLSessionClosePublication(KLWatch.session_close.CloseAuthority, Kind)

Case_Rows() {
	Child.clock := "2026-01-02 03:04:05.006"
	Told := ""
	Same("1 1 1", KL_LogSession("a") . " " . KL_LogSession("b", 0) . " " . KL_LogSession("c", 4, () => Told .= "commit"))
	Same("timestamp=2026-01-02 03:04:05.006 type=a, duration_ms=0 timestamp=2026-01-02 03:04:05.006 type=b, "
		. "duration_ms=4 timestamp=2026-01-02 03:04:05.006 type=c", Wrote())
	Same("commit", Told)
	Same("0 0 commit ", KL_LogSession("a", , , , () => false) . " " . KL_LogSession("a", , () => Told .= "again", , () => false) . " " . Told . " " . Wrote())
	Same("< 1 1 0>", "<" . KL_LogShortcut("") . " " . KL_LogShortcut("Ctrl+C") . " " . KL_LogShortcut("Ctrl+V", "a.exe", () => true) . " "
		. KL_LogShortcut("Ctrl+X", "a.exe", () => false) . ">")
	Same("app=Unknown key=Ctrl+C timestamp=2026-01-02 03:04:05.006 type=shortcut, app=a.exe key=Ctrl+V "
		. "timestamp=2026-01-02 03:04:05.006 type=shortcut", Wrote())
}

Case_Closing() {
	Owner := Closing(), Row := Issue()
	Same("session_end 20 2026-01-02 03:04:05.006 5", Row.Kind . " " . Row.Duration . " " . Row.Timestamp . " " . Row.LifecycleGeneration)
	Other := (*) => 0
	for Refused in [() => KL_LogSession("session_end", 20, Row.CommitFn, {}), () => KL_LogSession("session_end", , Row.CommitFn, Row),
		() => KL_LogSession("Session_end", 20, Row.CommitFn, Row), () => KL_LogSession("session_end", 21, Row.CommitFn, Row),
		() => KL_LogSession("session_end", 20, Other, Row), () => KL_LogSession("session_end", 20, , Row),
		() => KL_LogSession("session_end", 20, Row.CommitFn, Row, () => false)]
		Same("0 ", Refused() . " " . Wrote(), "refusal " . A_Index)
	Same("1 duration_ms=20 timestamp=2026-01-02 03:04:05.006 type=session_end", KL_LogSession("session_end", 20, Row.CommitFn, Row, () => true) . " " . Wrote())
	Same("0 0 1", Owner.Has("session_end") . " " . KLWatch.is_session_active . " " . KLWatch.is_idle)
}

; Each change alone: what the authority then says of the idle and of the session.
Case_Authority() {
	Same("3 1000 2 5000 20 10", (A := Closing().CloseAuthority).SessionGeneration . " " . A.SessionStartedAt . " " . A.IdleGeneration . " "
		. A.IdleStartedAt . " " . A.SessionDuration . " " . A.IdleDuration)
	Same("-1 -1", (A := Owned(Map()).CloseAuthority).SessionDuration . " " . A.IdleDuration)
	Copy(Owner) {
		Twin := Owner.Clone()
		Twin.DefineProp("CloseAuthority", {Value: Owner.CloseAuthority})
		return Twin
	}
	Changes := [(*) => 0, (Owner) => KLWatch.session_close := Copy(Owner), (*) => KLWatch.session_close := false,
		(*) => KLWatch.session_close_draining := false, (Owner) => Owner.DeleteProp("CloseAuthority"),
		(Owner) => Owner.DefineProp("CloseAuthority", {Value: {}}), (Owner) => Owner.Delete("session_end"),
		(Owner) => Owner["idle_end"] := "10", (Owner) => Owner["session_end"] := 21, (*) => KLWatch.is_session_active := false,
		(*) => KLWatch.session_generation := 4, (*) => KLWatch.session_started_at := 1001, (*) => KLWatch.is_idle := false,
		(*) => KLWatch.idle_generation := 3, (*) => KLWatch.idle_started_at := 5001]
	Text := ""
	for Change in Changes {
		Owner := Closing(), A := Owner.CloseAuthority
		Change(Owner)
		Text .= A.IsCurrent("idle_end", 10) . A.IsCurrent("session_end", 20) . " "
	}
	Same("11 00 00 00 00 00 10 01 10 00 00 00 01 01 01 ", Text)
	A := Closing(0).CloseAuthority
	Same("0 0", A.IsCurrent("idle_end", 10) . " " . A.IsCurrent("session_end", 20), "no session was accepted")
	A := Closing(1, 0).CloseAuthority
	Same("0 1", A.IsCurrent("idle_end", 10) . " " . A.IsCurrent("session_end", 20), "no idle was accepted")
	Same(true, Closing(1, 1).CloseAuthority.IsCurrent("idle_end", 10))
	Owner := Closing(), Owner["other"] := 10, Owner["Idle_end"] := 10, Owner["idle_end"] := 11, Owner["session_end"] := 21
	Text := ""
	for Kind, Duration in Map("other", 10, "Idle_end", 10, "idle_end", 11, "session_end", 21, "missing", 10)
		Text .= Owner.CloseAuthority.IsCurrent(Kind, Duration) . " "
	Same("0 0 0 0 0 ", Text, "neither another kind nor another length")
}

Case_AuthorityReceipt() {
	Before := _KL_SessionCloseAuthorityReceipt(), A := Closing().CloseAuthority
	Same(1, _KL_SessionCloseAuthorityReceipt() - Before)
	Same("0 0 1 0 0", _KL_SessionCloseAuthorityReceipt({}, "idle_end", 10) . " " . _KL_SessionCloseAuthorityReceipt({}, , , , true) . " "
		. _KL_SessionCloseAuthorityReceipt(A, "idle_end", 10) . " " . _KL_SessionCloseAuthorityReceipt(A, "idle_end") . " " . _KL_SessionCloseAuthorityReceipt(A))
	Same("Error: A session close authority cannot be issued twice.", Refusal(() => _KL_SessionCloseAuthorityReceipt(A, , , Map())))
	Same("1 1 0", _KL_SessionCloseAuthorityReceipt(A, , , , true) . " " . _KL_SessionCloseAuthorityReceipt(A, , , , true) . " "
		. _KL_SessionCloseAuthorityReceipt(A, "idle_end", 10))
	Same("0 1 1", _KL_SessionCloseAuthorityReceipt() - Before . " " . _KL_SessionCloseAuthorityReceipt(A, , , Map()) . " "
		. _KL_SessionCloseAuthorityReceipt(A, "idle_end", 10))
	for Change in [(Of) => Of.DefineProp("IdleDuration", {Get: (*) => 10}), (Of) => Of.DefineProp("IdleDuration", {Value: 10}),
		(Of) => Of.DeleteProp("OwnerIdentity")] {
		A := Closing().CloseAuthority
		Change(A)
		Same(false, _KL_SessionCloseAuthorityReceipt(A, "session_end", 20), "changed " . A_Index)
	}
}

Case_IssueRefused() {
	Closing()
	Make(Args*) => () => KLSessionClosePublication(Args*)
	A := KLWatch.session_close.CloseAuthority
	Same("TypeError: A frozen session close requires its accepted interval authority.", Refusal(Make({}, "idle_end")))
	Length := "ValueError: A frozen session close requires an owned nonnegative duration."
	Same(Length . Length, Refusal(Make(A, "other")) . Refusal(Make(Owned(Map()).CloseAuthority, "idle_end")))
	Same(Length . Length, Refusal(Make(Owned(Map("session_end", "20")).CloseAuthority, "session_end")) . Refusal(Make(KLWatch.session_close.CloseAuthority, "Session_end")))
	Same("0 0", KLSessionClosePublication(Owned(Map("session_end", 0)).CloseAuthority, "session_end").Duration . " "
		. KLSessionClosePublication(Owned(Map("idle_end", 0)).CloseAuthority, "idle_end").Duration, "an end at once")
	Owner := "Error: A frozen session close requires its current detached owner."
	Same(Owner, Refusal(Make(A, "idle_end")), "an older owner")
	Reused := Closing(), Older := Reused.CloseAuthority
	Owned(Reused)
	Same(Owner, Refusal(Make(Older, "idle_end")), "an older owner whose address the current one took")
	KLWatch.session_close := false
	Same(Owner, Refusal(Make(A, "idle_end")))
	Closing()
	Broken := "ValueError: A frozen session close requires a timestamp."
	Child.clock := 5
	Same(Broken, Refusal(() => Issue()))
	; A clock that answers nothing the second time it is read
	Reads := 0
	Child.DefineProp("clock", {Get: (*) => ++Reads == 1 ? "now" : ""})
	try Same(Broken . " 2", Refusal(() => Issue()) . " " . Reads)
	finally Child.DefineProp("clock", {Value: ""})
}

; Each change alone to the row or to the driver: what the publication then says.
Case_Publication() {
	Changes := [(*) => 0, (*) => Keystats.initialized := false, (*) => Keystats._shutting_down := false, (*) => Keystats.lifecycle_generation += 1,
		(Row) => Row["more"] := 1, (Row) => Row["type"] := "idle_end", (Row) => Row["type"] := "Session_end", (Row) => Row["type"] := 5,
		(Row) => (Row.Delete("type"), Row["more"] := 1), (Row) => Row["duration_ms"] := "20", (Row) => Row["duration_ms"] := 21,
		(Row) => (Row.Delete("duration_ms"), Row["more"] := 1), (Row) => Row["timestamp"] := "later", (Row) => Row["timestamp"] := 5,
		(Row) => (Row.Delete("timestamp"), Row["more"] := 1), (*) => KLWatch.session_generation += 1]
	Text := ""
	for Change in Changes {
		_Child_Open("row")
		Closing(), P := Issue(), Row := P.Entry
		Change(Row)
		Text .= P.IsCurrent(Row)
		Row["_event_id"] := 1
		Text .= P.IsCurrent(Row, true) . " "
	}
	Same("11 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 ", Text)
	Closing(), P := Issue(), Row := P.Entry
	Same("0 0 0", P.IsCurrent(Row, true) . " " . P.IsCurrent(Row.Clone()) . " " . P.IsCurrent({}))
	Row["_event_id"] := 1
	Same("0 1", P.IsCurrent(Row) . " " . P.IsCurrent(Row, true))
	for Bad in ["1", 0, -1] {
		Row["_event_id"] := Bad
		Same(false, P.IsCurrent(Row, true), "number " . A_Index)
	}
	Row.Delete("_event_id"), Row["more"] := 1
	Same(false, P.IsCurrent(Row, true))
}

Case_PublicationReceipt() {
	Closing()
	Before := _KL_SessionClosePublicationReceipt(), P := Issue(), Row := P.Entry, Commit := P.CommitFn
	Ask(Args*) => _KL_SessionClosePublicationReceipt(Args*)
	Same("1 0 0", Ask() - Before . " " . Ask({}, Row, Commit) . " " . Ask({}, , , , , true))
	Same("1 0 0 0 0", Ask(P, Row, Commit) . " " . Ask(P) . " " . Ask(P, Row) . " " . Ask(P, , Commit) . " " . Ask(P, Row, (*) => 0))
	Same("1 0 0 0", _KL_IsFrozenSessionClose(Row, P, Commit) . " " . _KL_IsFrozenSessionClose(Row, P) . " " . _KL_IsFrozenSessionClose(Row, {}, Commit) . " "
		. _KL_IsFrozenSessionClose(Row, P, Commit, true))
	Row["_event_id"] := 9
	Same("1 0 1", _KL_IsFrozenSessionClose(Row, P, Commit, true) . " " . Ask(P, Row, Commit) . " " . Ask(P, Row, Commit, true))
	Row.Delete("_event_id")
	Same("Error: A session close publication cannot be issued twice.", Refusal(() => Ask(P, , , , Map())))
	Same("1 1 0", Ask(P, , , , , true) . " " . Ask(P, , , , , true) . " " . Ask(P, Row, Commit))
	Same("0 1 1", Ask() - Before . " " . Ask(P, , , , Map()) . " " . Ask(P, Row, Commit))
	Q := Issue(), Row := Q.Entry
	Q.DefineProp("Duration", {Get: (*) => 20})
	Same(false, Ask(Q, Row, Q.CommitFn), "a length the row did not get at its birth")
	P := "", Q := ""
	Same(0, Ask() - Before, "a row that is gone leaves nothing")
}

Child_Main([Case_Rows, Case_Closing, Case_Authority, Case_AuthorityReceipt, Case_IssueRefused, Case_Publication, Case_PublicationReceipt])
ExitApp(0)
