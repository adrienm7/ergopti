; dictionary/engine/personal_words.ahk

; ==============================================================================
; MODULE: The User's Own Words
; DESCRIPTION:
; Gathers the words the user types often from the typing statistics, for the
; completions of dictionary/engine/personal.ahk. The Windows port of
; _shared/dictionary/engine/personal_words.lua, which says why each decision is
; what it is: no store of its own, one short turn at a time once the user paused,
; and everything gathered again when a day lost words.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * Creates the gathering, stopped.
 * @param {Object} Ports {
 *   IsOnFn: () → Boolean, the statistics are collected,
 *   DaysFn: (Count) → Array of "YYYY-MM-DD", the newest first, or "" when they do not answer,
 *   WordsFn: (Day) → Array of {Token, Count}, or "",
 *   ErasuresFn: () → Integer that changes when statistics are erased,
 *   QuietFn: () → Integer, milliseconds since the last key,
 *   AfterFn: (Fn, Milliseconds) arms a one-shot timer }
 * @returns {Object}
 */
DictionaryWords_New(Ports) {
	Words := { Ports: Ports, Generation: 0, Engine: 0, Settings: 0, Limits: 0, Erasures: 0 }
	_DictionaryWords_Forget(Words)
	return Words
}

; Drops what was gathered.
_DictionaryWords_Forget(Words) {
	Words.Gathered := "", Words.Queue := "", Words.Rows := ""
	Words.Known := Map(), Words.Newest := "", Words.Counted := _DictionaryWords_Counts(), Words.NextCounted := ""
}

; Drops what was gathered when the statistics are off, or were erased since.
; @returns {Boolean} Whether they are on.
_DictionaryWords_Check(Words) {
	Erasures := Words.Ports.ErasuresFn.Call()
	IsOn := Words.Ports.IsOnFn.Call()
	if !IsOn || Erasures != Words.Erasures
		_DictionaryWords_Forget(Words)
	Words.Erasures := Erasures
	return IsOn
}

; Words told apart by their capitals.
_DictionaryWords_Counts() {
	Counts := Map()
	Counts.CaseSense := "On"
	return Counts
}

/**
 * Starts gathering for an engine, or starts again for another one.
 * @param {Object} Words DictionaryWords_New's result.
 * @param {Object} Engine Dictionary_New's result.
 */
DictionaryWords_Start(Words, Engine) {
	DictionaryWords_Stop(Words)
	Words.Engine := Engine
	Words.Settings := Engine.Constants["personal"]
	Words.Limits := DictionaryPersonal_Limits(Engine)
	_DictionaryWords_Wait(Words, Words.Generation, Words.Settings["turn_s"])
}

/**
 * Stops and drops everything.
 * @param {Object} Words DictionaryWords_New's result.
 */
DictionaryWords_Stop(Words) {
	Words.Generation += 1
	Words.Engine := 0
	_DictionaryWords_Forget(Words)
}

/**
 * What is gathered so far.
 * @param {Object} Words DictionaryWords_New's result.
 * @returns {Object|String} A Learned memory, or "" while the statistics are off.
 */
DictionaryWords_Memory(Words) {
	if IsObject(Words.Gathered)
		_DictionaryWords_Check(Words)
	return Words.Gathered
}

_DictionaryWords_Wait(Words, Generation, Seconds) {
	Words.Ports.AfterFn.Call(_DictionaryWords_Run.Bind(Words, Generation), Max(1, Round(Seconds * 1000)))
}

; One turn, then the wait for the next; a later start or stop ends the chain.
_DictionaryWords_Run(Words, Generation) {
	if Words.Generation != Generation
		return
	try
		Seconds := _DictionaryWords_Turn(Words)
	catch as Err {
		LoggerError("Dictionary", "The words of the statistics were not gathered: {1}.", Err.Message)
		_DictionaryWords_Forget(Words)
		Seconds := Words.Settings["refresh_s"]
	}
	_DictionaryWords_Wait(Words, Generation, Seconds)
}

; Lists what there is to read; false when the statistics did not answer.
_DictionaryWords_List(Words) {
	Days := Words.Ports.DaysFn.Call(Words.Settings["days"])
	if !IsObject(Days)
		return false
	Present := Map()
	for Day in Days
		Present[Day] := true
	for Day in Words.Known {
		if Days.Length == 0 || (!Present.Has(Day) && StrCompare(Day, Days[Days.Length]) > 0) {
			_DictionaryWords_Forget(Words)
			break
		}
	}
	if !IsObject(Words.Gathered)
		Words.Gathered := Learned_Create()
	Queue := []
	for Day in Days {
		if Words.Newest == ""
			Queue.Push(Day)
		else if StrCompare(Day, Words.Newest) >= 0
			Queue.InsertAt(1, Day)
	}
	Words.Queue := Queue
	Words.Latest := Days.Length ? Days[1] : ""
	return true
}

; Counts some rows of the day being read; false when it lost words since.
_DictionaryWords_GatherRows(Words) {
	Last := Min(Words.At + Words.Settings["rows_a_turn"] - 1, Words.Rows.Length)
	Stamp := Integer(StrReplace(Words.Day, "-"))
	IsAgain := Words.Day == Words.Newest
	while Words.At <= Last {
		Row := Words.Rows[Words.At]
		Before := IsAgain ? Words.Counted.Get(Row.Token, 0) : 0
		if Row.Count < Before
			return false
		if Row.Count > Before
			DictionaryPersonal_Gather(Words.Gathered, Words.Limits, Words.Engine.Charset, Row.Token, Row.Count - Before, Stamp)
		if Words.Day == Words.Latest
			Words.Counting[Row.Token] := Row.Count
		Words.At += 1
	}
	return true
}

; One turn of the gathering.
; @returns {Number} Seconds until the next one.
_DictionaryWords_Turn(Words) {
	S := Words.Settings
	if !_DictionaryWords_Check(Words)
		return S["refresh_s"]
	QuietFor := Words.Ports.QuietFn.Call()
	if QuietFor < S["quiet_ms"]
		return (S["quiet_ms"] - QuietFor) / 1000
	if IsObject(Words.Rows) {
		if !_DictionaryWords_GatherRows(Words) {
			_DictionaryWords_Forget(Words)
			return S["turn_s"]
		}
		if Words.At > Words.Rows.Length {
			Words.Rows := ""
			Words.Known[Words.Day] := true
			if Words.Day == Words.Latest
				Words.NextCounted := Words.Counting
		}
		return S["turn_s"]
	}
	if !IsObject(Words.Queue)
		return _DictionaryWords_List(Words) ? S["turn_s"] : S["refresh_s"]
	if Words.Queue.Length {
		Day := Words.Queue.RemoveAt(1)
		Rows := Words.Ports.WordsFn.Call(Day)
		if !IsObject(Rows) {
			_DictionaryWords_Forget(Words)
			return S["refresh_s"]
		}
		Words.Rows := Rows, Words.Day := Day, Words.At := 1, Words.Counting := _DictionaryWords_Counts()
		return S["turn_s"]
	}
	Words.Queue := ""
	if IsObject(Words.NextCounted)
		Words.Newest := Words.Latest, Words.Counted := Words.NextCounted, Words.NextCounted := ""
	Learned_Trim(Words.Gathered, Words.Limits)
	return S["refresh_s"]
}
