; dictionary/engine/statistics_words.ahk

; ==============================================================================
; MODULE: Words Of The Statistics (Windows)
; DESCRIPTION:
; Reads the words the typing statistics of this computer counted, and hands them
; to the word engine host, which offers them as endings: the turns are those of
; common/dictionary/engine/statistics_words.lua, what a day teaches is decided
; by words/data/counted_words.lua in the host.
;
; FEATURES & RATIONALE:
; 1. No setting and no store of its own: the statistics already count each word,
;    behind their filters of passwords, private windows and excluded
;    applications. While they are off nothing is read, and what was read goes.
; 2. Never in the way of a key: one day a turn, only once the user paused.
; 3. A host that started again knows no day: it asks for every one of them.
; ==============================================================================

#Requires AutoHotkey v2.0

class StatisticsWords {
	/**
	 * @param {Object} Ports {
	 *   IsOnFn: () → whether the statistics are collected,
	 *   DaysFn: (Count) → the days of the last Count that hold words, "YYYY-MM-DD", the newest first, or "",
	 *   WordsFn: (Day) → { Token, Count } objects, or "",
	 *   ErasuresFn: () → a number that changes when statistics are erased,
	 *   QuietFn: () → for how many milliseconds nothing was typed,
	 *   AfterFn: (Fn, Ms) → calls Fn once, later,
	 *   IsReadyFn: () → whether the word engine answers, AskFn: (Fields, OnAnswer) → asks it }
	 * @param {Map} Settings constants.toml [statistics_words].
	 */
	__New(Ports, Settings) {
		; Each is read here: AutoHotkey throws the name of one that is missing.
		this.Ports := { IsOnFn: Ports.IsOnFn, DaysFn: Ports.DaysFn, WordsFn: Ports.WordsFn,
			ErasuresFn: Ports.ErasuresFn, QuietFn: Ports.QuietFn, AfterFn: Ports.AfterFn,
			IsReadyFn: Ports.IsReadyFn, AskFn: Ports.AskFn }
		this.Settings := { Days: Settings["days"], QuietMs: Settings["quiet_ms"],
			TurnMs: Round(Settings["turn_s"] * 1000), RefreshMs: Round(Settings["refresh_s"] * 1000) }
		this.Erasures := Ports.ErasuresFn.Call()
		; Whether something is offered, and what ends the turns of an earlier choice.
		this.Wanted := false
		this.Generation := 0
		; The days still to read, "" before the engine says which.
		this.Days := ""
		this.Awaited := false
		this.HasWords := false
		; Whether the engine still has to let them go: not while it loads, and nothing is asked of it then.
		this.Leaving := false
	}

	/**
	 * Reads while endings are offered, and lets everything go otherwise.
	 * @param {Boolean} IsWanted
	 */
	Follow(IsWanted) {
		if IsWanted == this.Wanted
			return
		this.Wanted := IsWanted
		this.Generation += 1
		if IsWanted
			this._Wait(this.Settings.TurnMs)
		else {
			this._Forget()
			this._TellLeft()
		}
	}

	/**
	 * Lets the words go as soon as the statistics are off or were erased; to call before the engine is asked for one.
	 * @returns {Boolean} Whether the statistics may be read.
	 */
	Check() {
		Erasures := this.Ports.ErasuresFn.Call()
		IsOn := this.Ports.IsOnFn.Call()
		if !IsOn || Erasures != this.Erasures
			this._Forget()
		this.Erasures := Erasures
		this._TellLeft()
		return IsOn
	}

	_Forget() {
		this.Days := "", this.Awaited := false
		if this.HasWords
			this.HasWords := false, this.Leaving := true
	}

	; Has the engine let the words go, as soon as it can be asked.
	_TellLeft() {
		if !this.Leaving || !this.Ports.IsReadyFn.Call()
			return
		this.Leaving := false
		this.Ports.AskFn.Call(["counted-forget"], (*) => 0)
	}

	_Wait(Ms) {
		this.Ports.AfterFn.Call(ObjBindMethod(this, "_Run", this.Generation), Max(1, Ms))
	}

	; One turn, then the wait for the next; a later choice ends the chain.
	_Run(Generation) {
		if Generation != this.Generation
			return
		try
			Ms := this._Turn()
		catch as Err {
			LoggerError("Dictionary", "The words of the statistics were not read: {1}.", Err.Message)
			this._Forget()
			Ms := this.Settings.RefreshMs
		}
		this._Wait(Ms)
	}

	; Asks which days to read, or reads the next one.
	; @returns {Integer} Milliseconds until the next turn.
	_Turn() {
		if !this.Check()
			return this.Settings.RefreshMs
		if !this.Ports.IsReadyFn.Call() {
			; What was asked of a host that stopped is never answered.
			this.Days := "", this.Awaited := false
			return this.Settings.QuietMs
		}
		if this.Awaited
			return this.Settings.TurnMs
		QuietFor := this.Ports.QuietFn.Call()
		if QuietFor < this.Settings.QuietMs
			return this.Settings.QuietMs - QuietFor
		if !IsObject(this.Days)
			return this._AskDays()
		if !this.Days.Length {
			this.Days := ""
			return this.Settings.RefreshMs
		}
		return this._ReadDay(this.Days.RemoveAt(1))
	}

	_AskDays() {
		Days := this.Ports.DaysFn.Call(this.Settings.Days)
		if !IsObject(Days)
			return this.Settings.RefreshMs
		Fields := ["counted-days"]
		Fields.Push(Days*)
		this._Ask(Fields, (Answer) => this.Days := Answer.Kind == "ok" ? Answer.Fields : [])
		return this.Settings.TurnMs
	}

	_ReadDay(Day) {
		Words := this.Ports.WordsFn.Call(Day)
		if !IsObject(Words) {
			this.Days := ""
			return this.Settings.RefreshMs
		}
		Fields := ["counted-day", Day]
		for Word in Words
			Fields.Push(Word.Token, String(Word.Count))
		this.HasWords := true
		; A day that lost words was erased: the days are asked again, every one this time.
		this._Ask(Fields, (Answer) => Answer.Kind == "ok" ? 0 : this.Days := "")
		return this.Settings.TurnMs
	}

	; Asks the engine; an answer that comes after everything was let go changes nothing.
	_Ask(Fields, OnAnswer) {
		this.Awaited := Asked := {}
		Heard(Answer) {
			if this.Awaited != Asked
				return
			this.Awaited := false
			OnAnswer.Call(Answer)
		}
		this.Ports.AskFn.Call(Fields, Heard)
	}
}

/**
 * The reading of this driver, over the statistics it keeps.
 * @param {WordsOwner} Words The word engine of the layer.
 * @param {Map} Settings constants.toml [statistics_words].
 * @returns {StatisticsWords}
 */
StatisticsWords_ForDriver(Words, Settings) {
	global _ConfigDir
	return StatisticsWords({
		IsOnFn: () => MetricsShortcuts.enabled ? true : false,
		DaysFn: (Count) => KLR_WordDays(KL_MetricsDirFor(_ConfigDir), Count),
		WordsFn: (Day) => KLR_DayWords(KL_MetricsDirFor(_ConfigDir), Day),
		ErasuresFn: KL_MetricsPurgeGeneration,
		QuietFn: () => A_TimeIdlePhysical,
		AfterFn: TimerArmOneShotMs,
		IsReadyFn: () => Words.IsReady(),
		AskFn: (Fields, OnAnswer) => Words.AskCounted(Fields, OnAnswer)
	}, Settings)
}
