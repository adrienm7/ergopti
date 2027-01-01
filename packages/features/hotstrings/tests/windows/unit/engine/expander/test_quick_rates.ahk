; tests/unit/hotstrings/engine/expander/test_quick_rates.ahk

; ==============================================================================
; MODULE: Exchange Rates
; DESCRIPTION:
; Replays the shared cases of the public file of rates, and holds the daily question
; (hotstrings/engine/expander/quick_answers/rates.ahk) to its promises: a timer alone asks, off
; asks nothing, the request holds nothing of the user, and a refused file leaves the
; last good rates.
; ==============================================================================

#Requires AutoHotkey v2.0

_QuickRates_Cases() {
	static Cases := _QuickAnswer_File("exchange_rates.cases.json")
	return Cases
}

; A good file of a day later than that of any version.
_QuickRates_GoodFile() => StrReplace(_QuickRates_Cases()["files"][1]["xml"], "2027-01-04", "2099-01-04")

; A driver whose timer, network, clock and store are those of the test.
_QuickRates_World(Store := 0) {
	World := { Asked: [], Armed: 0, Now: 1000000, IsWanted: true, IsPaused: false, Store: Store }
	World.Owner := QuickRatesRefresh(_QuickRates_Rule(), {
		Request: (Url, Headers, Rule, Callback) => World.Asked.Push({ Url: Url, Headers: Headers, Answer: Callback }),
		After: (Callback, Seconds) => World.Armed := Callback,
		Cancel: (Callback) => World.Armed := 0,
		Load: (*) => World.Store,
		Save: (Record) => (World.Store := Record, true),
		Now: (*) => World.Now,
		IsWanted: (*) => World.IsWanted,
		IsPaused: (*) => World.IsPaused
	})
	return World
}

; Runs a test with no rates but those of the program, and puts back what there was.
_QuickRates_Alone(Body) {
	global _QuickRatesKept
	Saved := _QuickRatesKept
	QuickRates_Keep(0)
	try Body()
	finally QuickRates_Keep(Saved)
}

_QuickRates_Dollars() {
	Answer := QuickAnswers_Of("1 EUR in USD =", false, QuickAnswers_Prepared("en", "currencies"), &Shown)
	return Answer . " (" . Shown . ")"
}

TestQuickRates_Cases() {
	Cases := _QuickRates_Cases(), Rule := _QuickRates_Rule()
	AssertTrue(Cases["files"].Length > 0 && Cases["kept"].Length > 0 && Cases["due"].Length > 0, "the file holds cases")
	for Case_ in Cases["files"] {
		Rates := QuickRates_Read(Case_["xml"], Rule, &Problem)
		AssertEqual(Case_.Get("problem", ""), Problem, Case_["name"])
		AssertEqual(Case_.Get("day", ""), Rates ? Rates["day"] : "", Case_["name"])
		for Code, Rate in Case_.Get("rates", Map())
			AssertTrue(Rates["rates"][Code] = Rate, Case_["name"] . " " . Code)
	}
	for Case_ in Cases["kept"]
		AssertEqual(Case_["problem"], QuickRates_Problem(Case_["kept"], Rule), Case_["name"])
	for Case_ in Cases["due"]
		AssertEqual(Case_["due"] ? 1 : 0, QuickRates_IsDue(Case_["record"], Case_["now"], Rule) ? 1 : 0, Case_["name"])
}

TestQuickRates_TooLong() {
	Rule := _QuickRates_Rule()
	Long := _QuickRates_GoodFile() . Format("{: " . Rule["most_bytes"] . "}", "")
	AssertEqual(0, QuickRates_Read(Long, Rule, &Problem))
	AssertEqual("too_long", Problem)
}

_QuickRates_Question() {
	World := _QuickRates_World()
	World.Owner.Sync()
	AssertEqual(0, World.Asked.Length, "the start asks nothing by itself")
	World.Armed.Call()
	AssertEqual(1, World.Asked.Length)
	AssertEqual("https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml", World.Asked[1].Url)
	AssertEqual(1, World.Asked[1].Headers.Count, "one header")
	AssertEqual("Daily-Exchange-Rates/1.0", World.Asked[1].Headers["User-Agent"])
	World.Asked[1].Answer.Call(200, _QuickRates_GoodFile(), "")
	AssertEqual("1.06 USD (EUR, ECB 2099-01-04)", _QuickRates_Dollars())
	; Once a day, whatever the number of looks.
	loop 20
		World.Now += 900, World.Armed.Call()
	AssertEqual(1, World.Asked.Length)
	; A refused file, an error of the bank and a missing network leave the last good rates.
	for Answer in [[200, "<html></html>"], [503, _QuickRates_GoodFile()], [0, ""]] {
		World.Now += 86400
		World.Armed.Call()
		World.Asked[A_Index + 1].Answer.Call(Answer[1], Answer[2], "no network")
		AssertEqual("1.06 USD (EUR, ECB 2099-01-04)", _QuickRates_Dollars())
		AssertEqual("2099-01-04", World.Store["rates"]["day"])
	}
	; The next session starts from what this one kept.
	QuickRates_Keep(0)
	_QuickRates_World(World.Store).Owner.Sync()
	AssertEqual("1.06 USD (EUR, ECB 2099-01-04)", _QuickRates_Dollars())
}

_QuickRates_OffAndPaused() {
	World := _QuickRates_World()
	World.IsWanted := false
	World.Owner.Sync()
	AssertTrue(!World.Armed, "off, no timer runs")
	World.IsWanted := true, World.IsPaused := true
	World.Owner.Sync()
	World.Armed.Call()
	AssertEqual(0, World.Asked.Length, "paused, it asks nothing")
	World.IsPaused := false
	World.Armed.Call()
	AssertEqual(1, World.Asked.Length, "and it kept looking")
	World.IsWanted := false
	World.Owner.Sync()
	World.Asked[1].Answer.Call(200, _QuickRates_GoodFile(), "")
	AssertTrue(!World.Store, "turned off while it waits, the answer is dropped")
}

_QuickRates_BadStore() {
	World := _QuickRates_World(Map("asked_at", 1, "rates", Map("source", "ECB", "day", "2099-01-04", "rates", Map("USD", "1"))))
	World.Owner.Sync()
	AssertTrue(!World.Owner.Record.Has("rates"), "what no longer reads well is refused")
	QuickRates_Keep(Map("day", "2001-01-01"))
	Shipped := _Quick_Data("rates.json")
	AssertTrue(QuickRates_Latest(Shipped) == Shipped, "older rates than those of the version are left aside")
}

; The request Windows really sends, through a scripted transport.
TestQuickRates_Request() {
	Rule := _QuickRates_Rule(), Answers := []
	Request := _CRB_Request(), Request.Body := _QuickRates_GoodFile()
	_QuickRates_Request(Rule["url"], Map("User-Agent", Rule["user_agent"]), Rule,
		(Args*) => Answers.Push(Args), _CRB_Transport(Request, []))
	AssertEqual("open GET https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml 1"
		. "|header User-Agent=Daily-Exchange-Rates/1.0|proxy proxy:1|timeouts 0 20000 0 0|bound 65536|send",
		ArrayJoin(Request.Calls, "|"), "nothing of the user leaves")
	AssertEqual(1, Answers.Length)
	AssertEqual(200, Answers[1][1])
	AssertEqual(_QuickRates_GoodFile(), Answers[1][2])
	AssertFalse(FileExist(Request.Path), "the file is removed once read")
	; No answer at all.
	Silent := _CRB_Request(), Silent.Status := 0
	_QuickRates_Request(Rule["url"], Map(), Rule, (Args*) => Answers.Push(Args), _CRB_Transport(Silent, []))
	AssertEqual(0, Answers[2][1])
	AssertEqual("", Answers[2][2])
	AssertTrue(Answers[2][3] != "", "the reason is told")
}

Test("(quick-rates) the request holds the name of the program only", TestQuickRates_Request)
Test("(quick-rates) the shared cases", TestQuickRates_Cases)
Test("(quick-rates) a file longer than the limit is refused", TestQuickRates_TooLong)
Test("(quick-rates) the question of the day, and what its answers change", (*) => _QuickRates_Alone(_QuickRates_Question))
Test("(quick-rates) off and paused ask nothing", (*) => _QuickRates_Alone(_QuickRates_OffAndPaused))
Test("(quick-rates) a store that no longer reads well", (*) => _QuickRates_Alone(_QuickRates_BadStore))
