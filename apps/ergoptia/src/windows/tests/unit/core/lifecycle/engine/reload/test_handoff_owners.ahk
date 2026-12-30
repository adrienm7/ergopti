; tests/unit/core/lifecycle/engine/reload/test_handoff_owners.ahk

; ==============================================================================
; MODULE: Reload Hand-off Owners
; DESCRIPTION:
; Reloads whose record is dropped, replaced (« swap », « twin » for the same id) or
; changed (« odd ») by somebody else between two steps or during a callback
; (handoff_owner_body.ahk): only the exact record in its exact state goes on.
; A line is the answer of each step, the fields the record kept, then the calls;
; « / » ends a step and « ! » marks what happens in a critical section.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class HandoffOwnerPiece {
	static Wait := " S<Waiting up to 40000 ms for reload successor pid 77 to ask this instance to close…> arm(500)"
	static Asked := " OK<Reload successor pid 77 asked this instance to close after 0 ms.>"
	static Stopped := " I<Stopped reload successor pid 77.>"
	static Killed := " alive terminate(77) alive"
	static Ended := "the successor exited without asking this instance to close"
	static Gate := "an OnExit gate refused the close request (a gate)"
	static Superseded := " I<Exit reason 'Menu' superseded the pending reload.>"
	static Refused := " E<Reload refused after launch: "
	static Late := "the interrupted work did not settle within 900 ms"
	static Closed := ",close_acknowledged=1,close_attempted=1"
	static Undone := ",compensation_done=1,compensation_ok=1"
	static Requested := ",stop_request_ok=1,stop_requested=1"
	static Delivered := ",delivery_armed=1,delivery_done=1"
	static None := "active 0, pending 0, stopping 0"
	static Held := "active 1, pending 0, stopping 0"
	static Loading := "active 1, pending 1, stopping 1"
	static Deferred := ",retry_armed=1,retry_deferred=1,retry_started=5000"
	static Keep := "; native ownership remains retained.>"
}

; What happens between two steps.
_HandoffOwner_Between() {
	P := HandoffOwnerPiece
	return ["a driver that has just started", "held by 0, first record 1 | authorize",
		"accepted", "invoke=1 watch=1 claim=record commit=1 finish=1 | finished armed 1 owned 00 | authorize launch now" . P.Wait . " / / claimed! <claimed>! now" . P.Asked . " / <committing>! commit <committed>! / <finishing>! teardown <finished> success /",
		"finished from the claim", "invoke=1 watch=1 claim=record finish=1 | finished armed 1 owned 00 | authorize launch now" . P.Wait . " / / claimed! <claimed>! now" . P.Asked . " / <committing>! commit <committed>! <finishing>! teardown <finished> success /",
		"commit refused", "invoke=1 watch=1 claim=record commit=0 finish=0 | commit_failed armed 1 owned 10 | authorize launch now" . P.Wait . " / / claimed! <claimed>! now" . P.Asked . " / <committing>! commit <commit_failed>! / /",
		"finished from the claim, commit refused", "invoke=1 claim=record finish=0 | commit_failed armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit /",
		"never probed", "invoke=1 next=0 next=0 | pending,probe_failure_reported=1 armed 1 owned 10 | authorize launch now" . P.Wait . " / alive E<Reload successor pid 77 could not be probed: no access.> arm(500) / alive arm(500) /",
		"slow to end", "invoke=1 refuse=1 next=0 next=0 | stopping,stop_deferred=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . ",stop_watch_armed=1 armed 1 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . " arm(500) / / alive arm(500) /",
		"closed twice", "invoke=1 close=0 refuse=1 close=1 close=1 next=0 next=1 | refused" . P.Closed . P.Undone . P.Delivered . ",stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 0 owned 00 | authorize launch now" . P.Wait . " / /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) / close / / / reopened! refused(asked) release /",
		"closed badly twice", "invoke=1 refuse=1 close=0 close=0 | refusal_ready,close_attempted=1" . P.Undone . ",delivery_armed=1,stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 2 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) / close E<Reload successor handle close remains unacknowledged; its owning record is retained.> / /",
		"cancelled", "prepare=record watch=1 cancel=1 | canceled,launch_tick=0 armed 0 owned 00 | authorize / / <canceling>! abort reopened! <canceled>! /",
		"refused", "invoke=1 watch=1 refuse=1 next=0 | refusal_ready" . P.Undone . ",delivery_armed=1,stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 1 owned 10 | authorize launch now" . P.Wait . " / / <stopping>! <busy 1>!" . P.Killed . P.Stopped . " abort <refusal_ready>" . P.Refused . "asked.> arm(1) <busy 0>! / /",
		"never launched", "invoke=0 | canceled,launch_tick=0 armed 0 owned 00 | authorize launch <authorized>! <canceling>! abort reopened! <canceled>! E<Reload successor launch failed: the launcher returned no successor process.> /",
		"watched from its launch", "invoke=1 | pending armed 1 owned 10 | authorize launch <pending>! now" . P.Wait . " /",
		"invoke claim drop commit", "invoke=1 claim=record drop=1 commit=0 | claimed armed 1 owned 00 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / / /",
		"invoke claim commit drop finish", "invoke=1 claim=record commit=1 drop=1 finish=0 | committed armed 1 owned 00 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit / / /",
		"prepare drop cancel", "prepare=record drop=1 cancel=0 | authorized,launch_tick=0 armed 0 owned 00 | authorize / / /",
		"invoke drop claim", "invoke=1 drop=1 claim=0 | pending armed 1 owned 00 | authorize launch now" . P.Wait . " / / /",
		"invoke drop refuse", "invoke=1 drop=1 refuse=0 | pending armed 1 owned 00 | authorize launch now" . P.Wait . " / / /",
		"invoke refuse drop next next", "invoke=1 refuse=1 drop=1 next=0 next=0 | refusal_ready" . P.Undone . ",delivery_armed=1,stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 0 owned 00 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) / / / /",
		"invoke drop release", "invoke=1 drop=1 release= | pending armed 1 owned 00 | authorize launch now" . P.Wait . " / / /",
		"invoke drop observe", "invoke=1 drop=1 observe=0 | pending armed 1 owned 00 | authorize launch now" . P.Wait . " / / /",
		"invoke claim drop defer", "invoke=1 claim=record drop=1 defer=0 | claimed armed 1 owned 00 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / / /",
		"invoke drop next", "invoke=1 drop=1 next=0 | pending armed 0 owned 00 | authorize launch now" . P.Wait . " / / /",
		"invoke claim defer drop next next", "invoke=1 claim=record defer=1 drop=1 next=0 next=0 | pending,retry_deferred=1,retry_started=5000 armed 0 owned 00 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / now! reopened! authorize! arm(300) / / / /",
		"launched as 0, drop meanwhile", "invoke=0 state=" . P.None . " | no record armed 0 owned 00 | authorize launch E<Reload successor launch failed: the launcher returned no successor process.> / /",
		"launched as 77, drop meanwhile", "invoke=1 state=" . P.Held . " | no record armed 1 owned 01 | authorize launch" . P.Killed . P.Stopped . " abort" . P.Refused . "the reload record changed while its successor launched.> arm(1) / /",
		"invoke claim swap commit", "invoke=1 claim=record swap=1 commit=0 | claimed armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / / /",
		"invoke claim commit swap finish", "invoke=1 claim=record commit=1 swap=1 finish=0 | committed armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit / / /",
		"prepare swap cancel", "prepare=record swap=1 cancel=0 | authorized,launch_tick=0 armed 0 owned 10 | authorize / / /",
		"invoke swap claim", "invoke=1 swap=1 claim=raised Item has no value. | pending armed 1 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke swap refuse", "invoke=1 swap=1 refuse=0 | pending armed 1 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke refuse swap next next", "invoke=1 refuse=1 swap=1 next=0 next=0 | refusal_ready" . P.Undone . ",delivery_armed=1,stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 0 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) / / / /",
		"invoke swap release", "invoke=1 swap=1 release= | pending armed 1 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke swap observe", "invoke=1 swap=1 observe=0 | pending armed 1 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke claim swap defer", "invoke=1 claim=record swap=1 defer=0 | claimed armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / / /",
		"invoke swap next", "invoke=1 swap=1 next=0 | pending armed 0 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke claim defer swap next next", "invoke=1 claim=record defer=1 swap=1 next=0 next=0 | pending,retry_deferred=1,retry_started=5000 armed 0 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / now! reopened! authorize! arm(300) / / / /",
		"launched as 0, swap meanwhile", "invoke=0 state=active 1, pending 1, stopping 0 | pending,id=9 armed 0 owned 10 | authorize launch E<Reload successor launch failed: the launcher returned no successor process.> / /",
		"launched as 77, swap meanwhile", "invoke=1 state=active 1, pending 1, stopping 0 | pending,id=9 armed 1 owned 11 | authorize launch" . P.Killed . P.Stopped . " abort" . P.Refused . "the reload record changed while its successor launched.> arm(1) / /",
		"invoke claim twin commit", "invoke=1 claim=record twin=1 commit=0 | claimed armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / / /",
		"invoke claim commit twin finish", "invoke=1 claim=record commit=1 twin=1 finish=0 | committed armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit / / /",
		"prepare twin cancel", "prepare=record twin=1 cancel=0 | authorized,launch_tick=0 armed 0 owned 10 | authorize / / /",
		"invoke twin claim", "invoke=1 twin=1 claim=record | pending armed 1 owned 10 | authorize launch now" . P.Wait . " / / claimed! now" . P.Asked . " /",
		"invoke twin refuse", "invoke=1 twin=1 refuse=0 | pending armed 1 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke refuse twin next next", "invoke=1 refuse=1 twin=1 next=0 next=0 | refusal_ready" . P.Undone . ",delivery_armed=1,stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 0 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) / / / /",
		"invoke twin release", "invoke=1 twin=1 release= | pending armed 1 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke twin observe", "invoke=1 twin=1 observe=0 | pending armed 1 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke claim twin defer", "invoke=1 claim=record twin=1 defer=1 | claimed armed 2 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / / now! reopened! authorize! arm(300) /",
		"invoke twin next", "invoke=1 twin=1 next=0 | pending armed 0 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke claim defer twin next next", "invoke=1 claim=record defer=1 twin=1 next=0 next=0 | pending,retry_deferred=1,retry_started=5000 armed 0 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / now! reopened! authorize! arm(300) / / / /",
		"launched as 0, twin meanwhile", "invoke=0 state=active 1, pending 0, stopping 1 | launching,launch_tick=0 armed 0 owned 10 | authorize launch E<Reload successor launch failed: the launcher returned no successor process.> / /",
		"launched as 77, twin meanwhile", "invoke=1 state=active 1, pending 0, stopping 1 | launching,launch_tick=0 armed 1 owned 11 | authorize launch" . P.Killed . P.Stopped . " abort" . P.Refused . "the reload record changed while its successor launched.> arm(1) / /",
		"invoke claim odd commit", "invoke=1 claim=record odd=1 commit=0 | odd armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / / /",
		"invoke claim commit odd finish", "invoke=1 claim=record commit=1 odd=1 finish=0 | odd armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit / / /",
		"prepare odd cancel", "prepare=record odd=1 cancel=0 | odd,launch_tick=0 armed 0 owned 10 | authorize / / /",
		"invoke odd claim", "invoke=1 odd=1 claim=0 | odd armed 1 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke odd refuse", "invoke=1 odd=1 refuse=0 | odd armed 1 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke refuse odd next next", "invoke=1 refuse=1 odd=1 next=0 next=0 | odd" . P.Undone . ",delivery_armed=1,stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 0 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) / / / /",
		"invoke odd release", "invoke=1 odd=1 release= | odd armed 1 owned 00 | authorize launch now" . P.Wait . " / / /",
		"invoke odd observe", "invoke=1 odd=1 observe=0 | odd armed 1 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke claim odd defer", "invoke=1 claim=record odd=1 defer=0 | odd armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / / /",
		"invoke odd next", "invoke=1 odd=1 next=0 | odd armed 0 owned 10 | authorize launch now" . P.Wait . " / / /",
		"invoke claim defer odd next next", "invoke=1 claim=record defer=1 odd=1 next=0 next=0 | odd,retry_deferred=1,retry_started=5000 armed 0 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / now! reopened! authorize! arm(300) / / / /",
		"launched as 0, odd meanwhile", "invoke=0 state=" . P.Held . " | odd,launch_tick=0 armed 0 owned 10 | authorize launch E<Reload successor launch failed: the launcher returned no successor process.> / /",
		"launched as 77, odd meanwhile", "invoke=1 state=" . P.Held . " | refusal_ready" . P.Undone . ",delivery_armed=1,launch_tick=0,stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=the reload record changed while its successor launched" . P.Requested . " armed 1 owned 11 | authorize launch" . P.Killed . P.Stopped . " abort" . P.Refused . "the reload record changed while its successor launched.> arm(1) / /",
		"finished with nothing to tear down", "invoke=1 claim=record commit=1 end=1 | finished armed 1 owned 00 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit / success /",
		"a reason in another case", "invoke=1 claim=record lowercase=0 | claimed armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / /",
		"an exit asked again before the successor ended", "invoke=1 prepareexit=0 prepareexit=0 | stopping,stop_deferred=1,stop_mode=abandon,stop_origin=pending,stop_reason=Menu" . P.Requested . ",stop_watch_armed=1 armed 2 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . " arm(500) / alive /",
		"an exit whose successor is no longer proved ended", "invoke=1 watch=1 abandon=0 | abandon_ready" . P.Undone . ",stop_mode=abandon,stop_origin=pending,stop_reason=Menu" . P.Requested . " armed 1 owned 10 | authorize launch now" . P.Wait . " / / <stopping>! <busy 1>!" . P.Killed . P.Stopped . " abort <abandon_ready> <busy 0>! /",
		"a bundle that is no object", "numbered=0 | no record armed 0 owned 00 | /"]
}

; What happens while a callback runs.
_HandoffOwner_During() {
	P := HandoffOwnerPiece
	return ["invoke watch abandon, drop during <abandon_ready>1", "invoke=1 watch=1 abandon=0 | abandon_ready" . P.Undone . ",stop_acknowledged=1,stop_mode=abandon,stop_origin=pending,stop_reason=Menu" . P.Requested . " armed 1 owned 00 | authorize launch now" . P.Wait . " / / <stopping>! <busy 1>!" . P.Killed . P.Stopped . " abort <abandon_ready> <busy 0>! /",
		"invoke watch claim finish, drop during <committed>1", "invoke=1 watch=1 claim=record finish=0 | committed armed 1 owned 00 | authorize launch now" . P.Wait . " / / claimed! <claimed>! now" . P.Asked . " / <committing>! commit <committed>! /",
		"prepare cancel, drop during abort1", "prepare=record cancel=0 | canceling,launch_tick=0 armed 0 owned 00 | authorize / abort /",
		"invoke claim commit, drop during commit1", "invoke=1 claim=record commit=0 | committing armed 1 owned 00 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit /",
		"invoke claim commit finish, drop during teardown1", "invoke=1 claim=record commit=1 finish=1 | finished armed 1 owned 00 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit / teardown success /",
		"invoke watch abandon, swap during <abandon_ready>1", "invoke=1 watch=1 abandon=0 | abandon_ready" . P.Undone . ",stop_acknowledged=1,stop_mode=abandon,stop_origin=pending,stop_reason=Menu" . P.Requested . " armed 1 owned 10 | authorize launch now" . P.Wait . " / / <stopping>! <busy 1>!" . P.Killed . P.Stopped . " abort <abandon_ready> <busy 0>! /",
		"invoke watch claim finish, swap during <committed>1", "invoke=1 watch=1 claim=record finish=0 | committed armed 1 owned 10 | authorize launch now" . P.Wait . " / / claimed! <claimed>! now" . P.Asked . " / <committing>! commit <committed>! /",
		"prepare cancel, swap during abort1", "prepare=record cancel=0 | canceling,launch_tick=0 armed 0 owned 10 | authorize / abort /",
		"invoke claim commit, swap during commit1", "invoke=1 claim=record commit=0 | committing armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit /",
		"invoke claim commit finish, swap during teardown1", "invoke=1 claim=record commit=1 finish=1 | finished armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit / teardown success /",
		"invoke watch abandon, twin during <abandon_ready>1", "invoke=1 watch=1 abandon=0 | abandon_ready" . P.Undone . ",stop_acknowledged=1,stop_mode=abandon,stop_origin=pending,stop_reason=Menu" . P.Requested . " armed 1 owned 10 | authorize launch now" . P.Wait . " / / <stopping>! <busy 1>!" . P.Killed . P.Stopped . " abort <abandon_ready> <busy 0>! /",
		"invoke watch claim finish, twin during <committed>1", "invoke=1 watch=1 claim=record finish=0 | committed armed 1 owned 10 | authorize launch now" . P.Wait . " / / claimed! <claimed>! now" . P.Asked . " / <committing>! commit <committed>! /",
		"prepare cancel, twin during abort1", "prepare=record cancel=0 | canceling,launch_tick=0 armed 0 owned 10 | authorize / abort /",
		"invoke claim commit, twin during commit1", "invoke=1 claim=record commit=0 | committing armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit /",
		"invoke claim commit finish, twin during teardown1", "invoke=1 claim=record commit=1 finish=1 | finished armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit / teardown success /",
		"invoke watch abandon, odd during <abandon_ready>1", "invoke=1 watch=1 abandon=0 | odd" . P.Undone . ",stop_acknowledged=1,stop_mode=abandon,stop_origin=pending,stop_reason=Menu" . P.Requested . " armed 1 owned 10 | authorize launch now" . P.Wait . " / / <stopping>! <busy 1>!" . P.Killed . P.Stopped . " abort <abandon_ready> <odd> <busy 0>! /",
		"invoke watch claim finish, odd during <committed>1", "invoke=1 watch=1 claim=record finish=0 | odd armed 1 owned 10 | authorize launch now" . P.Wait . " / / claimed! <claimed>! now" . P.Asked . " / <committing>! commit <committed>! <odd>! /",
		"prepare cancel, odd during abort1", "prepare=record cancel=0 | odd,launch_tick=0 armed 0 owned 10 | authorize / abort /",
		"invoke claim commit, odd during commit1", "invoke=1 claim=record commit=0 | odd armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit /",
		"invoke claim commit finish, odd during teardown1", "invoke=1 claim=record commit=1 finish=1 | finished armed 1 owned 00 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit / teardown success /"]
}

; The refusal and the retired record.
_HandoffOwner_Refusals() {
	P := HandoffOwnerPiece
	return ["the notice", "prepare=record notice= | authorized,launch_tick=0 armed 0 owned 10 | authorize / notice<init.reload_refused_body,init.reload_refused_title,error> /",
		"the end watched after a drop", "invoke=1 refuse=1 drop=1 next=0 next=0 | stopping,stop_deferred=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 0 owned 00 | authorize launch now" . P.Wait . " /" . P.Killed . " arm(500) / / / /",
		"the end watched in no state", "invoke=1 refuse=1 odd=1 next=0 next=0 | odd,stop_deferred=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 0 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . " arm(500) / / / /",
		"the refusal of an end not proved", "invoke=1 refuse=1 unended=1 next=0 next=0 | refusal_ready" . P.Undone . ",delivery_armed=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 0 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) / / / /",
		"the refusal told already", "invoke=1 refuse=1 told=1 next=0 next=0 | refusal_ready" . P.Undone . P.Delivered . ",stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 0 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) / / / /",
		"the refusal nobody waits for", "bare=1 refuse=1 next=0 next=1 | refused" . P.Closed . P.Undone . P.Delivered . ",stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 0 owned 00 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . P.Refused . "asked.> arm(1) / / reopened! close /",
		"the refusal armed twice", "invoke=1 refuse=1 rearm=1 | refusal_ready" . P.Undone . ",delivery_armed=1,stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 2 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) / /",
		"the refusal that cannot be armed", "invoke=1 refuse=1 next=0 | refusal_ready" . P.Undone . ",stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . ",stop_watch_armed=1 armed 1 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) E<Reload refusal delivery could not be deferred: no timer; its bundle remains owned.> arm(500) / /",
		"the refusal that can never be armed", "invoke=1 refuse=1 next=0 next=0 | refusal_ready" . P.Undone . ",stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . ",stop_watch_armed=1 armed 1 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) E<Reload refusal delivery could not be deferred: no timer; its bundle remains owned.> arm(500) / / arm(1) E<Reload refusal delivery could not be deferred: no timer; its bundle remains owned.> arm(500) /",
		"a retired record stopping", "1 | authorize launch now" . P.Wait . " / /",
		"a retired record stopping under another id", "0 | authorize launch now" . P.Wait . " / /",
		"a retired record close_failed", "0 | authorize launch now" . P.Wait . " / /",
		"a retired record close_failed under another id", "0 | authorize launch now" . P.Wait . " / /",
		"a retired record released after a drop", "nobody 0 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) /",
		"a retired record released after a swap", "9 0 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) /",
		"a retired record released after a twin", "1 0 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) /",
		"the end of a successor nobody knows", "invoke=1 refuse=1 next=0 lost=1 next=0 next=0 | stopping,stop_deferred=1,stop_mode=refuse,stop_origin=pending,stop_probe_reported=1,stop_reason=asked" . P.Requested . ",stop_watch_armed=1 armed 1 owned 10 | authorize launch now" . P.Wait . " /" . P.Killed . " arm(500) / / / E<Reload successor native retirement remains owned: A stopping reload must retain its exact successor descriptor..> arm(500) / arm(500) /",
		"the refusal that cannot be armed, dropped", "invoke=1 refuse=1 drop=1 next=0 next=0 | refusal_ready" . P.Undone . ",stop_acknowledged=1,stop_mode=refuse,stop_origin=pending,stop_reason=asked" . P.Requested . " armed 0 owned 00 | authorize launch now" . P.Wait . " /" . P.Killed . P.Stopped . " abort" . P.Refused . "asked.> arm(1) E<Reload refusal delivery could not be deferred: no timer; its bundle remains owned.> arm(500) / / / /",
		"the commit refused after a drop", "invoke=1 claim=record commit=0 | committing armed 1 owned 00 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit /",
		"the commit refused after a swap", "invoke=1 claim=record commit=0 | committing armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit /",
		"the commit refused after a twin", "invoke=1 claim=record commit=0 | committing armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit /",
		"the commit refused after a odd", "invoke=1 claim=record commit=0 | commit_failed armed 1 owned 10 | authorize launch now" . P.Wait . " / claimed! now" . P.Asked . " / commit /"]
}

_HandoffOwner_All() {
	Expected := _HandoffOwner_Between()
	Expected.Push(_HandoffOwner_During()*)
	Expected.Push(_HandoffOwner_Refusals()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\handoff_owner_body.ahk"))
}
Test("reload hand-off: only the exact record in its exact state goes on (reload-handoff-owners)", _HandoffOwner_All)
