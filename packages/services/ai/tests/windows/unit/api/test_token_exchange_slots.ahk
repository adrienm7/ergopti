; tests/unit/ai/api/test_token_exchange_slots.ahk

; ==============================================================================
; MODULE: API Token Exchange, Access Slots
; DESCRIPTION:
; The slot of one provider and key through its whole life: when an exchange
; starts and when it does not, what each end leaves in the slot, who hears of
; it, and what the exchange asks of the managed transport. The transport is the
; driver's own request object, stopped where it would start a process.
;
; ROOT CAUSE ENCODED:
; A slot that stays pending never asks again, and one that does not pause asks
; on every keystroke.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Fixtures ===========
; ===============================
; ===============================

; Milliseconds between two polls of the transport
global _LTES_POLL_MS := 20

_LTES_Auth() {
	return LLM_API_PROVIDERS[LTE_PROVIDER]["Auth"]
}

_LTES_Slot(Key := unset) {
	return _LLM_TokenExchange_Slot(LTE_PROVIDER, Key ?? _LTE_Key())
}

; Runs Set(now) then Work() within one tick of the clock, so that Work reads the very
; time that was set.
_LTES_WithinOneTick(Set, Work) {
	loop 5000 {
		Now := _LLM_TokenExchange_Now()
		Set(Now)
		Work()
		if (_LLM_TokenExchange_Now() == Now)
			return
	}
	Assert(false, "no run fitted within one tick")
}

; Lets the polls due within a number of periods run.
_LTES_Polls(Count) {
	global _LTES_POLL_MS
	State := { Over: false }
	SetTimer(() => State.Over := true, -Count * _LTES_POLL_MS)
	while !State.Over
		Sleep(1)
}

; Runs Body(Requests) with the driver's request object stopped at Send, which answers
; Accepted; each request sent is recorded with its body.
_LTES_WithTransport(Accepted, Body) {
	global LLM_REMOTE_POLL_MS, LLM_REMOTE_TIMEOUT_MS, LLM_REMOTE_CONNECT_TIMEOUT_MS, _LTES_POLL_MS
	Requests := [], Send := CurlAsyncRequest.Prototype.GetOwnPropDesc("Send")
	Saved := [LLM_REMOTE_POLL_MS, LLM_REMOTE_TIMEOUT_MS, LLM_REMOTE_CONNECT_TIMEOUT_MS]
	CurlAsyncRequest.Prototype.DefineProp("Send",
		{ Call: (Self, Text := "") => (Requests.Push({ Http: Self, Body: Text, Tick: A_TickCount }), Accepted) })
	try {
		LLM_REMOTE_POLL_MS := _LTES_POLL_MS, LLM_REMOTE_TIMEOUT_MS := 4321, LLM_REMOTE_CONNECT_TIMEOUT_MS := 765
		Body(Requests)
	} finally {
		CurlAsyncRequest.Prototype.DefineProp("Send", Send)
		for Request in Requests
			Request.Http.Completed := true
		_LTES_Polls(3)
		LLM_REMOTE_POLL_MS := Saved[1], LLM_REMOTE_TIMEOUT_MS := Saved[2], LLM_REMOTE_CONNECT_TIMEOUT_MS := Saved[3]
	}
}

_LTES_Request() {
	return Map("url", "https://token.invalid/", "body", "a=b", "headers", Map("Accept", "x/y", "Content-Type", "z"))
}

_LTES_Suspended(Work) {
	Suspend(true)
	try return Work()
	finally Suspend(false)
}





; ===============================
; ===============================
; ======= 2/ Starting ===========
; ===============================
; ===============================

_LTES_Slots() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		First := _LLM_TokenExchange_Slot("a", "k")
		AssertTrue(First == _LLM_TokenExchange_Slot("a", "k"), "one slot for a provider and a key")
		AssertFalse(First == _LLM_TokenExchange_Slot("b", "k"), "another provider")
		AssertFalse(First == _LLM_TokenExchange_Slot("a", "l"), "another key")
		AssertEqual(false, First["pending"])
		AssertEqual(0, First["waiters"].Length)
		Before := DllCall("Kernel32\GetTickCount64", "Int64")
		Now := _LLM_TokenExchange_Now()
		After := DllCall("Kernel32\GetTickCount64", "Int64")
		AssertTrue(Now * 1000 >= Before - 0.5 && Now * 1000 <= After + 0.5, "the system's uptime, in seconds")
	}
}
Test("Token exchange slots: one slot for a provider and a key", _LTES_Slots)

_LTES_Current() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		Auth := _LTES_Auth(), Slot := _LTES_Slot()
		Ask() => LLM_TokenExchange_Current(LTE_PROVIDER, Auth, _LTE_Key())
		Slot["pending"] := true
		AssertEqual("", Ask(), "no token while the first exchange runs")
		_LTE_Pump()
		AssertEqual(0, Posts.Length, "and no second exchange")
		Slot["pending"] := false, Slot["retry_at"] := _LLM_TokenExchange_Now() + 50
		AssertEqual("", Ask())
		AssertEqual(false, Slot["pending"], "a refusal pauses the next attempt")
		Slot["retry_at"] := _LLM_TokenExchange_Now() - 1
		AssertEqual("", Ask())
		AssertEqual(true, Slot["pending"], "until its time is past")
		_LTE_Pump(), _LTE_Pump()
		AssertEqual(1, Posts.Length, "one exchange, begun once")
		Seen := 0
		_LTES_WithinOneTick((Now) => (Slot["retry_at"] := Now, Slot["pending"] := false), () => (Ask(), Seen := Slot["pending"]))
		AssertEqual(true, Seen, "the pause is over at its very second")
		; The exchanges those runs began belong to this scenario
		_LTE_Pump()
	}
}
Test("Token exchange slots: a token is asked for once, and not during a pause", _LTES_Current)

_LTES_Prepare() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		Auth := _LTES_Auth(), Slot := _LTES_Slot(), Heard := []
		Ask() => LLM_TokenExchange_Prepare(LTE_PROVIDER, Auth, _LTE_Key(), (Ok, Failure) => Heard.Push([Ok, Failure]))
		Message := ""
		try LLM_TokenExchange_Prepare(LTE_PROVIDER, Auth, _LTE_Key(), "x")
		catch TypeError as Err
			Message := Err.Message
		AssertEqual("LLM_TokenExchange_Prepare requires a callback.", Message)

		Slot["token"] := "t", Slot["expires_at"] := _LLM_TokenExchange_Now() + 5000
		Ask()
		AssertEqual(1, Heard.Length, "a fresh token answers at once")
		AssertEqual(true, Heard[1][1])
		AssertEqual(0, Heard[1][2], "without a failure")

		Refused := Map("refusal", "x")
		Slot.Delete("token"), Slot["retry_at"] := _LLM_TokenExchange_Now() + 50, Slot["failure"] := Refused
		Ask()
		AssertEqual(2, Heard.Length, "a pausing refusal too")
		AssertEqual(false, Heard[2][1])
		AssertTrue(Heard[2][2] == Refused, "with its reason")
		AssertEqual(0, Slot["waiters"].Length)

		Slot["pending"] := true
		Ask()
		AssertEqual(2, Heard.Length, "an exchange under way is waited for, whatever the last refusal")
		AssertEqual(1, Slot["waiters"].Length)

		Slot["pending"] := false, Slot["retry_at"] := _LLM_TokenExchange_Now() - 1
		Ask()
		AssertEqual(2, Slot["waiters"].Length, "after the pause it waits again")
		_LTE_Pump(), _LTE_Pump()
		AssertEqual(1, Posts.Length, "for one exchange")
		_LTE_Answer(Posts[1])
		AssertEqual(4, Heard.Length, "that answers both")
		AssertFalse(Slot.Has("retry_at") || Slot.Has("failure"), "a token clears the refusal")
	}
}
Test("Token exchange slots: a waiter hears at once or when the exchange ends", _LTES_Prepare)





; ===============================
; ===============================
; ======= 3/ Beginning ==========
; ===============================
; ===============================

_LTES_AssertFailure(Expected, Status, KeyRefused, Failure) {
	AssertTrue(Failure is Map, Expected . ": a failure")
	AssertEqual(Expected, Failure["refusal"])
	AssertEqual(Status, Failure["status"], Expected . ": its status")
	AssertEqual(KeyRefused, Failure["key_refused"], Expected . ": whether the key is at fault")
}

_LTES_AssertPaused(Slot, Message) {
	Left := Round(Slot["retry_at"] - _LLM_TokenExchange_Now(), 3)
	AssertTrue(Left > 50 && Left <= 60, Message . ": the next attempt waits a minute (" . Left . " s)")
}

_LTES_Beginnings() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		global _LLM_TokenExchange_PostFn
		Heard := []
		Begin(Slot, Auth, Key := _LTE_Key()) {
			Slot["pending"] := true, Slot["waiters"] := [(Ok, Failure) => Heard.Push(Failure)]
			_LLM_TokenExchange_Begin(Slot, LTE_PROVIDER, Auth, Key)
		}
		Slot := _LTES_Slot()
		_LTES_Suspended(() => Begin(Slot, _LTES_Auth()))
		_LTES_AssertFailure("the driver is paused", 0, false, Heard[1])
		AssertEqual(false, Slot["pending"])
		AssertFalse(Slot.Has("retry_at"), "a pause of the driver delays no later attempt")
		AssertEqual(0, Posts.Length)

		Begin(Slot, _LTES_Auth(), "not-json")
		_LTES_AssertFailure("the key holds no client_id field", 0, true, Heard[2])
		_LTES_AssertPaused(Slot, "a key that fills no form")

		; A block that lost its address faults inside the request
		Slot := _LTES_Slot("second")
		Broken := _LTES_Auth().Clone(), Broken.Delete("token_url")
		Begin(Slot, Broken)
		AssertEqual("the assertion signer failed: ", SubStr(Heard[3]["refusal"], 1, 29))
		AssertTrue(StrLen(Heard[3]["refusal"]) > 29, "with the fault's own words")
		AssertEqual(true, Heard[3]["key_refused"])
		AssertEqual(false, Slot["pending"], "a fault never leaves the slot pending")

		Slot := _LTES_Slot("third")
		_LLM_TokenExchange_PostFn := (*) => _LTES_Throw()
		Begin(Slot, _LTES_Auth())
		_LTES_AssertFailure("the token exchange could not be sent", 0, false, Heard[4])
		_LTES_AssertPaused(Slot, "an exchange that was not sent")
		AssertTrue(_LVS_LinesMentioning(Lines, "the request was not sent (transport down)") == 1, "the reason is logged")

		; Without the test's sender the driver's own is used: it refuses such an address
		_LLM_TokenExchange_PostFn := 0
		Slot := _LTES_Slot("fourth")
		Split := _LTES_Auth().Clone(), Split["token_url"] := "https://token.invalid/`n"
		Begin(Slot, Split)
		_LTES_AssertFailure("the token exchange could not be sent", 0, false, Heard[5])
		AssertTrue(_LVS_LinesMentioning(Lines, "HTTP URL contains a control character") == 1)
		AssertEqual(5, Heard.Length, "one verdict each")
		_LTE_AssertNoSecret(Lines)
	}
}
_LTES_Throw() {
	throw Error("transport down")
}
Test("Token exchange slots: an exchange that cannot begin settles its slot", _LTES_Beginnings)

; The assertion carries the wall clock, not the uptime the slots count in.
_LTES_Posted() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		_LLM_TokenExchange_Begin(_LTES_Slot(), LTE_PROVIDER, _LTES_Auth(), _LTE_Key())
		AssertEqual(1, Posts.Length)
		AssertEqual("client_id=fixture-id&client_secret=fixture-secret&grant_type=refresh_token&refresh_token=fixture-refresh",
			Posts[1]["request"]["body"])
		AssertEqual(1, _LVS_LinesMentioning(Lines, "Exchanging the key of provider"), "the exchange is logged")
		_LTE_Answer(Posts[1])
		AssertEqual(1, _LVS_LinesMentioning(Lines, "received (valid "), "so is its token's life")
		_LTE_AssertNoSecret(Lines)
		AssertEqual("fixture-access-token", _LTES_Slot()["token"], "the answer lands in the slot it was asked for")
	}
}
Test("Token exchange slots: an exchange posts the form of its key", _LTES_Posted)





; ===============================
; ===============================
; ======= 4/ Settling ===========
; ===============================
; ===============================

_LTES_Answers() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		Heard := []
		Answer(Name, Values) {
			Slot := _LTES_Slot(Name)
			Slot["pending"] := true, Slot["waiters"] := [(Ok, Failure) => Heard.Push([Ok, Failure])]
			_LLM_TokenExchange_OnAnswer(Slot, LTE_PROVIDER, _LTES_Auth(), Values)
			AssertEqual(false, Slot["pending"], Name . ": settled")
			return Slot
		}
		Good := '{"access_token":"fixture-access-token","expires_in":900}'
		Slot := Answer("good", Map("status", 200, "body", Good))
		AssertEqual(true, Heard[1][1])
		AssertEqual(0, Heard[1][2])
		AssertEqual("fixture-access-token", Slot["token"])
		; To the millisecond: adding and removing the clock leaves a rounding error above 900
		Left := Round(Slot["expires_at"] - _LLM_TokenExchange_Now(), 3)
		AssertTrue(Left > 890 && Left <= 900, "its lifetime runs from now")
		AssertTrue(_LVS_LinesMentioning(Lines, "(valid 900 s)") == 1, "and is logged")

		Slot := Answer("paused", Map("status", 200, "body", Good, "pause_revoked", true))
		_LTES_AssertFailure("the driver is paused", 0, false, Heard[2][2])
		AssertFalse(Slot.Has("token") || Slot.Has("retry_at"), "a paused driver keeps no token and delays nothing")
		for Value in [false, "1", 2] {
			Slot := Answer("not paused " . A_Index, Map("status", 200, "body", Good, "pause_revoked", Value))
			AssertTrue(Slot.Has("token"), "only a genuine true means a pause")
		}

		Heard := []
		for Row in [[400, true], [401, true], [402, false], [403, true], [404, false], [399, false], [500, false], [0, false]] {
			Slot := Answer("status " . Row[1], Map("status", Row[1], "body", "no json"))
			_LTES_AssertFailure("the token exchange answered HTTP " . Row[1], Row[1], Row[2], Heard[A_Index][2])
			AssertEqual(false, Heard[A_Index][1])
			AssertFalse(Heard[A_Index][2].Has("network_report"))
			_LTES_AssertPaused(Slot, "HTTP " . Row[1])
			AssertTrue(Slot["failure"] == Heard[A_Index][2], "the refusal is kept for the pause")
		}

		Heard := []
		Report := Map("cause", "x")
		Answer("empty", Map("network_report", Report))
		_LTES_AssertFailure("the token exchange answered HTTP 0", 0, false, Heard[1][2])
		AssertTrue(Heard[1][2]["network_report"] == Report, "the network's own report goes with it")
		Answer("bodyless", Map("status", 200))
		_LTES_AssertFailure("the token exchange answered no JSON object", 200, false, Heard[2][2])
	}
}
Test("Token exchange slots: what each answer leaves in the slot", _LTES_Answers)

_LTES_Waiters() {
	_LTE_Run(_Body)
	_Body(Posts, Lines) {
		Slot := _LTES_Slot(), Heard := []
		Slot["pending"] := true
		Later := (*) => Heard.Push("later")
		Slot["waiters"] := [(*) => _LTES_Throw(), (Ok, Failure) => (Heard.Push(Ok), Slot["waiters"].Push(Later)),
			(Ok, Failure) => Heard.Push(Failure)]
		_LLM_TokenExchange_Settle(Slot, 0)
		AssertEqual(2, Heard.Length, "a waiter that throws keeps none from hearing")
		AssertEqual(true, Heard[1])
		AssertEqual(0, Heard[2])
		AssertEqual(1, _LVS_LinesMentioning(Lines, "waiter failed: transport down"), "its fault is logged")
		AssertFalse(Slot.Has("retry_at") || Slot.Has("failure"), "a token pauses nothing")
		AssertEqual(1, Slot["waiters"].Length, "one that joins meanwhile waits for the next exchange")
		_LLM_TokenExchange_Settle(Slot, Map("refusal", "x"), false)
		AssertEqual("later", Heard[3])
		AssertFalse(Slot.Has("retry_at") || Slot.Has("failure"), "a refusal that must not pause does not")
		AssertEqual(0, Slot["waiters"].Length)
		_LLM_TokenExchange_Settle(Slot, Map("refusal", "x"))
		_LTES_AssertPaused(Slot, "any other refusal")
	}
}
Test("Token exchange slots: each waiter hears once, whatever another does", _LTES_Waiters)





; ===============================
; ===============================
; ======= 5/ Transport ==========
; ===============================
; ===============================

_LTES_Transport() {
	_LTES_WithTransport(true, _Body)
	_Body(Requests) {
		Answers := []
		Before := A_TickCount
		_LLM_TokenExchange_Post(_LTES_Request(), (Answer) => Answers.Push(Answer))
		AssertEqual(1, Requests.Length)
		Http := Requests[1].Http
		AssertEqual("a=b", Requests[1].Body)
		AssertEqual("POST", Http.Method)
		AssertEqual("https://token.invalid/", Http.Url)
		AssertEqual(2, Http.Headers.Count)
		AssertEqual("x/y", Http.Headers["Accept"])
		AssertEqual("z", Http.Headers["Content-Type"])
		AssertEqual(4321, Http.DeadlineTimeout, "the remote deadline")
		AssertTrue(Http.DeadlineStart >= Before && Http.DeadlineStart <= Requests[1].Tick, "counted from now")
		AssertEqual(765, Http.ConnectTimeoutMs)
		AssertEqual(false, Http.RevocationBestEffort, "a certificate whose revocation is unknown is refused")
		AssertEqual(true, Http.ManagedRouting)
		AssertEqual(0, Http.ManagedSettingsReader, "the system's own proxy settings")
		AssertEqual(true, Http.ManagedOwnerCurrent.Call())
		AssertEqual(false, _LTES_Suspended(() => Http.ManagedOwnerCurrent.Call()), "a paused driver stops it")

		_LTES_Polls(3)
		AssertEqual(0, Answers.Length, "it is polled until it ends")
		Http.Status := 200, Http.ResponseText := "text", Http.Completed := true
		_LTES_Polls(4)
		AssertEqual(1, Answers.Length, "and answers once")
		AssertEqual(200, Answers[1]["status"])
		AssertEqual("text", Answers[1]["body"])
		AssertEqual(2, Answers[1].Count, "nothing else")

		Reader := (*) => Map()
		_LLM_TokenExchange_Post(_LTES_Request(), (*) => 0, Map("managed_settings", Reader))
		AssertTrue(Requests[2].Http.ManagedSettingsReader == Reader, "a caller's settings reader")
		Own := CurlAsyncRequest()
		_LLM_TokenExchange_Post(_LTES_Request(), (*) => 0, Map("create_http", () => Own))
		AssertTrue(Requests[3].Http == Own, "a caller's request object")
		AssertEqual(0, Own.ManagedSettingsReader)
	}
}
Test("Token exchange slots: what the exchange asks of the managed transport", _LTES_Transport)

_LTES_TransportRefuses() {
	_LTES_WithTransport(false, _Body)
	_Body(Requests) {
		Answers := [], Message := ""
		try _LLM_TokenExchange_Post(_LTES_Request(), (Answer) => Answers.Push(Answer))
		catch as Err
			Message := Err.Message
		AssertEqual("the managed transport refused dispatch", Message)
		AssertEqual(true, Requests[1].Http.Aborted, "the request is released")
		_LTES_Polls(3)
		AssertEqual(0, Answers.Length, "and never polled")
	}
}
Test("Token exchange slots: a transport that refuses the request", _LTES_TransportRefuses)

_LTES_Polled() {
	Ended(Values) {
		Http := CurlAsyncRequest(), Answers := []
		Http.Completed := true
		for Name, Value in Values
			Http.%Name% := Value
		_LLM_TokenExchange_Poll(Http, (Answer) => Answers.Push(Answer))
		AssertEqual(1, Answers.Length, "an ended request answers at once")
		return Answers[1]
	}
	Answer := Ended(Map("Status", 200, "ResponseText", "mojibake", "ResponseEncodingValid", false))
	AssertEqual("", Answer["body"], "a body that is no UTF-8 is not read")
	AssertEqual(200, Answer["status"])
	AssertFalse(Answer.Has("pause_revoked") || Answer.Has("network_report"))
	Answer := Ended(Map("ManagedPauseRevoked", true))
	AssertEqual(true, Answer["pause_revoked"])
	; The application prepares the network's failure contract at boot, this runner does not
	global _ManagedNetworkWindowsContract, _ManagedNetworkWindowsPorts, _ManagedNetworkWindowsInitializing
	Saved := [_ManagedNetworkWindowsContract, _ManagedNetworkWindowsPorts, _ManagedNetworkWindowsInitializing]
	try {
		_ManagedNetworkWindowsContract := 0, _ManagedNetworkWindowsPorts := 0, _ManagedNetworkWindowsInitializing := false
		ManagedNetworkFailureWindows_Init()
		Answer := Ended(Map("ManagedTransport", true, "Status", 0))
		AssertTrue(Answer.Get("network_report", 0) is Map, "a transport that got no answer says why")
	} finally {
		_ManagedNetworkWindowsContract := Saved[1], _ManagedNetworkWindowsPorts := Saved[2]
		_ManagedNetworkWindowsInitializing := Saved[3]
	}
}
Test("Token exchange slots: what a poll hands on", _LTES_Polled)
