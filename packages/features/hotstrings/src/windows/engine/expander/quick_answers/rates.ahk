; hotstrings/engine/expander/quick_answers/rates.ahk

; ==============================================================================
; MODULE: Exchange Rates (AutoHotkey port)
; DESCRIPTION:
; The rates the currencies are converted at, and the question that asks the European
; Central Bank for its public file once a day when hotstrings.quick_rates_daily is
; on. A port of common/hotstrings/engine/matcher/answers/quick_answers/rates.lua and
; rates_refresh.lua, held to the same cases (exchange_rates.cases.json).
;
; FEATURES & RATIONALE:
; 1. A timer alone asks, never a question the user types, and the request holds
;    nothing but the name of the program.
; 2. A file is taken whole or not at all: too long, without a day or with a rate that
;    is no number, it leaves the last good rates.
; 3. Off, no timer runs and nothing is asked.
; ==============================================================================

#Requires AutoHotkey v2.0

; hotstrings.quick_rates_daily as the loader and the menu publish it; "" reads the
; manifest default.
global HSE_QuickRatesDaily := ""

; The rates read after those of the program, 0 while there are none.
global _QuickRatesKept := 0

; The owner of the questions, 0 before the start and after the stop.
global _QuickRatesRunning := 0

; Whether the exchange rates are asked each day.
; @returns {Boolean}
HSE_QuickRatesDailyCurrent() {
	global HSE_QuickRatesDaily
	return HSE_QuickRatesDaily == "" ? ManifestDefaultFor(ConfigKey.HOTSTRINGS_QUICK_RATES_DAILY) : HSE_QuickRatesDaily
}

; rates_refresh.json.
_QuickRates_Rule() {
	static Rule := _Quick_Data("rates_refresh.json")
	return Rule
}





; ========================
; ========================
; ======= 1/ Rates =======
; ========================
; ========================

/**
 * Checks rates read from a file, the bank's or the one kept on this computer.
 * @param {Any} Rates Map("source", "day", "rates").
 * @param {Map} Rule rates_refresh.json.
 * @returns {String} What is wrong, "" for good rates.
 */
QuickRates_Problem(Rates, Rule) {
	if !(Rates is Map) || !(Rates.Get("rates", 0) is Map)
		return "no_rates"
	Day := Rates.Get("day", "")
	if !(Day is String) || !RegExMatch(Day, Rule["patterns"]["day"])
		return "no_day"
	if (Rates.Get("source", "") != Rule["source"])
		return "other_source"
	for Code, Rate in Rates["rates"] {
		if !RegExMatch(Code, Rule["patterns"]["code"]) || !(Rate is Number) || Rate <= 0
			return "bad_rate"
	}
	return Rates["rates"].Count < Rule["fewest_rates"] ? "too_few" : ""
}

/**
 * Reads the daily file of the bank.
 * @param {String} Xml The body of its answer.
 * @param {Map} Rule rates_refresh.json.
 * @param {VarRef} Problem Set to why nothing is returned.
 * @returns {Map|Integer} As rates.json; 0 for a file that is refused.
 */
QuickRates_Read(Xml, Rule, &Problem := "") {
	Problem := "too_long"
	if (StrLen(Xml) > Rule["most_bytes"])
		return 0
	Patterns := Rule["patterns"], Found := Map("EUR", 1), At := 1
	while At := RegExMatch(Xml, Patterns["entry"], &Entry, At) {
		At += Entry.Len
		Problem := "bad_rate"
		if !RegExMatch(Entry[1], Patterns["rate"], &Rate) || Found.Has(Rate[1])
			return 0
		Found[Rate[1]] := Float(RTrim(Rate[2], "."))
	}
	Day := RegExMatch(Xml, Patterns["file_day"], &Time) ? Time[1] : ""
	Rates := Map("source", Rule["source"], "day", Day, "rates", Found)
	Problem := QuickRates_Problem(Rates, Rule)
	return Problem == "" ? Rates : 0
}

/**
 * Whether the bank is to be asked now.
 * @param {Map} Record "asked_at" and "is_unsent" of the last question, empty before the first.
 * @param {Integer} Now Seconds since 1970.
 * @param {Map} Rule rates_refresh.json.
 * @returns {Boolean}
 */
QuickRates_IsDue(Record, Now, Rule) {
	AskedAt := Record.Get("asked_at", "")
	; A clock set back would otherwise wait for its former hour.
	if !(AskedAt is Number) || AskedAt > Now
		return true
	return Now - AskedAt >= Rule[Record.Get("is_unsent", false) ? "retry_sec" : "every_sec"]
}

; Converts at these rates from now on, those of the program again with 0.
QuickRates_Keep(Rates) {
	global _QuickRatesKept
	_QuickRatesKept := Rates
	QuickAnswers_Forget("currencies")
}

; The rates to convert at: the ones kept when their day is later than that of the program.
QuickRates_Latest(Shipped) {
	global _QuickRatesKept
	return _QuickRatesKept && StrCompare(_QuickRatesKept["day"], Shipped["day"]) > 0 ? _QuickRatesKept : Shipped
}





; =================================
; =================================
; ======= 2/ Daily Question =======
; =================================
; =================================

; Asks once a day, and keeps the last good file.
; @param Rule {Map} rates_refresh.json.
; @param Ports {Object} { Request(Url, Headers, Rule, Callback(Status, Body, Problem)),
;   After(Callback, Seconds), Cancel(Callback), Load(), Save(Record), Now(), IsWanted(),
;   IsPaused() }.
class QuickRatesRefresh {
	__New(Rule, Ports) {
		this.Rule := Rule, this.Ports := Ports, this.Record := 0, this.Asking := 0, this.IsArmed := false
		this.LookFn := ObjBindMethod(this, "Look")
	}

	; What an earlier session kept, read once; its rates serve when they are good.
	Kept() {
		if this.Record
			return this.Record
		Stored := this.Ports.Load.Call()
		this.Record := Stored is Map ? Stored : Map()
		if this.Record.Has("rates") {
			Problem := QuickRates_Problem(this.Record["rates"], this.Rule)
			if (Problem == "")
				QuickRates_Keep(this.Record["rates"])
			else {
				LoggerWarn("QuickRates", "The exchange rates kept are refused: {1}.", Problem)
				this.Record.Delete("rates")
			}
		}
		return this.Record
	}

	; Takes the answer of the bank, or says why not.
	Answered(Question, Status, Body, Problem) {
		if (this.Asking != Question)
			return
		this.Asking := 0
		Last := Map("asked_at", this.Ports.Now.Call(), "is_unsent", Status == 0)
		if this.Kept().Has("rates")
			Last["rates"] := this.Record["rates"]
		Rates := 0
		if (Status == 200)
			Rates := QuickRates_Read(Body, this.Rule, &Problem)
		else if (Status != 0)
			Problem := "HTTP " . Status
		if Rates
			Last["rates"] := Rates
		this.Record := Last
		if !this.Ports.Save.Call(Last)
			LoggerError("QuickRates", "The exchange rates could not be saved; this session keeps them.")
		if Rates {
			QuickRates_Keep(Rates)
			LoggerInfo("QuickRates", "Exchange rates of {1} received.", Rates["day"])
		} else if (Status == 0)
			; No network is no fault.
			LoggerInfo("QuickRates", "No new exchange rates: {1}; the last good ones stay.", Problem)
		else
			LoggerWarn("QuickRates", "No new exchange rates: {1}; the last good ones stay.", Problem)
	}

	Ask() {
		this.Asking := Question := {}
		LoggerDebug("QuickRates", "Asking for the exchange rates of the day.")
		this.Ports.Request.Call(this.Rule["url"], Map("User-Agent", this.Rule["user_agent"]), this.Rule,
			ObjBindMethod(this, "Answered", Question))
	}

	Look() {
		this.IsArmed := false
		if !this.Ports.IsWanted.Call()
			return
		this.Arm(this.Rule["look_sec"])
		if !this.Asking && !this.Ports.IsPaused.Call() && QuickRates_IsDue(this.Kept(), this.Ports.Now.Call(), this.Rule)
			this.Ask()
	}

	Arm(Seconds) {
		this.IsArmed := true
		this.Ports.After.Call(this.LookFn, Seconds)
	}

	; Stops asking; an answer on its way is dropped.
	Stop() {
		this.Asking := 0, this.IsArmed := false
		this.Ports.Cancel.Call(this.LookFn)
	}

	; Follows the settings: at the start and when one of them changes. The rates already
	; kept serve whatever the setting, being the newest known.
	Sync() {
		this.Kept()
		if !this.Ports.IsWanted.Call()
			return this.Stop()
		if !this.IsArmed
			this.Arm(this.Rule["first_sec"])
	}
}

; The request of the bank's file, through the download the layouts use: it follows the
; proxy of the system and stops past the largest size. Transport is that of the tests.
_QuickRates_Request(Url, Headers, Rule, Callback, Transport := 0) {
	static Sequence := 0
	Partial := A_Temp . "\ergopti_rates_" . ProcessExist() . "_" . (++Sequence)
	LayoutRegistry_Request(Url, Partial, Headers, Rule["timeout_ms"], Rule["most_bytes"], Transport, Settled)

	Settled(Status, Etag, Problem, OutputOwner) {
		Body := ""
		if (Status == 200) {
			try Body := OutputOwner.ReadText(Rule["most_bytes"])
			catch as ReadError
				Problem := ReadError.Message
		}
		; A computer without network says so in its own words.
		Kind := LayoutRegistry_NetworkKind(OutputOwner, () => true)
		if (Kind == "offline")
			Problem := "no network"
		if IsObject(OutputOwner) && !OutputOwner.Remove()
			LoggerError("QuickRates", "The file of the exchange rates could not be removed: {1}.", OutputOwner.Path)
		Callback(Status, Body, Problem)
	}
}

; What the store holds, 0 when it holds nothing or cannot be read.
_QuickRates_Load() {
	Read := ST_ReadExact(_QuickRates_Rule()["storage_key"])
	return Read.Ok ? Read.Value : 0
}

; Starts following hotstrings.quick_rates_daily, once for the driver.
QuickRates_Start() {
	global _QuickRatesRunning
	if IsObject(_QuickRatesRunning)
		throw Error("the daily rates are already started")
	_QuickRatesRunning := QuickRatesRefresh(_QuickRates_Rule(), {
		Request: _QuickRates_Request,
		After: (Callback, Seconds) => SetTimer(Callback, -Seconds * 1000),
		Cancel: (Callback) => SetTimer(Callback, 0),
		Load: _QuickRates_Load,
		Save: (Record) => ST_Set(_QuickRates_Rule()["storage_key"], Record),
		Now: () => DateDiff(A_NowUTC, "19700101000000", "Seconds"),
		IsWanted: () => HSE_QuickRatesDailyCurrent() && HSE_AnswerModeCurrent(ConfigLeaf.QUICK_CURRENCIES) != "off",
		IsPaused: () => A_IsSuspended
	})
	_QuickRatesRunning.Sync()
}

; Follows a setting that changed; nothing before the start, which reads them all.
QuickRates_Sync() {
	global _QuickRatesRunning
	if _QuickRatesRunning
		_QuickRatesRunning.Sync()
}
