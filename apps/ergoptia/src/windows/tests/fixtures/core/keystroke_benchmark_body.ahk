; tests/fixtures/core/keystroke_benchmark_body.ahk

; ==============================================================================
; MODULE: Keystroke Benchmark Body
; DESCRIPTION:
; Appended by bench-ahk-keystroke.cjs to a wrapper of the real driver,
; which calls _KeystrokeBenchmark once it is ready. Each character of a fixed
; text goes through the callbacks of a real keystroke, in their order, and the
; report holds one JSON line per callback: durations only, never the text. The
; engine's own share of a letter follows for catalogues of 1,000 to 20,000
; triggers: it must not grow with them.
; ahk-parallel: operator-only run by bench-ahk-keystroke.cjs, never by the suite
; ==============================================================================

; Enough French and English words, punctuation and digits to meet the matcher,
; the preview and the dictionary as ordinary typing does. The packs a configuration
; switches on may correct some of its words (« the » in a French sentence): those
; keys send an expansion, and have their own lines.
_KeystrokeBenchmarkText() {
	return "Le développement logiciel demande de la patience et un regard attentif sur les détails. "
		. "Quand une équipe travaille sur le même projet pendant plusieurs mois, les habitudes de chacun "
		. "finissent par former une culture commune, avec ses règles et ses raccourcis. "
		. "The keyboard should never get in the way: every letter must appear at once, without a pause. "
		. "42 essais plus tard, la réponse reste la même : il faut observer (vraiment) puis corriger. "
}

; Whether the key just handled sent an expansion: the engine's text then does not
; end with what it held before and the key.
; @param Before {String} HSE_Buffer before the key.
; @param Char {String}
_KeystrokeBenchmarkFired(Before, Char) {
	; Longer than any correction's reach, and never as long as the whole buffer,
	; whose start is cut as it fills.
	static TAIL_UNITS := 32
	return !(SubStr(HSE_Buffer, -TAIL_UNITS) == SubStr(Before . Char, -TAIL_UNITS))
}

; The value below which Share of the sorted Values sit.
_KeystrokeBenchmarkQuantile(Values, Share) {
	return Values[Max(1, Min(Values.Length, Ceil(Values.Length * Share)))]
}

; One JSON line for the durations of a callback.
; @param Name {String} What was measured.
; @param Durations {Array} Performance-counter ticks.
_KeystrokeBenchmarkLine(Name, Durations) {
	Text := ""
	for Ticks in Durations
		Text .= Ticks . "`n"
	Values := StrSplit(Sort(RTrim(Text, "`n"), "N"), "`n")
	Us := (Ticks) => Format("{:.1f}", Ticks / PerfClockFrequency() * 1000000)
	return Format('{"callback":"{1}","count":{2},"median_us":{3},"p95_us":{4},"p99_us":{5},"max_us":{6}}', Name,
		Values.Length, Us(_KeystrokeBenchmarkQuantile(Values, 0.5)), Us(_KeystrokeBenchmarkQuantile(Values, 0.95)),
		Us(_KeystrokeBenchmarkQuantile(Values, 0.99)), Us(Values[Values.Length])) . "`n"
}

; Fill the engine with Count made-up triggers, the same ones at every run: half end
; with the magic key, four in ten wait for an end character, one in ten is immediate.
_KeystrokeBenchmarkFillCatalogue(Count) {
	; Letters in about the proportion a French text has them, so endings collide as
	; real ones do.
	static LETTERS := "eeeeeeaaaaasssssiiiinnnnttttrrrruuulllooodddcccmmppévvqfbghjxyàèzwk"
	HSE_RegistryClear()
	Known := Map(), State := 12345
	while Known.Count < Count {
		Word := ""
		loop 3 + Mod(Known.Count, 8) {
			State := Mod(State * 1103515245 + 12345, 2147483648)
			Word .= SubStr(LETTERS, Mod(State >> 8, StrLen(LETTERS)) + 1, 1)
		}
		Kind := Mod(Known.Count, 10)
		Word .= Kind < 5 ? Chr(0x2605) : ""
		if Known.Has(Word)
			continue
		Known[Word] := true
		HSE_Register(Kind < 5 ? "*" : Kind < 9 ? "" : "*?", Word, (*) => 0, Map("Replacement", "x"))
	}
}

; What the engine alone takes for a letter that completes nothing, by catalogue size.
_KeystrokeBenchmarkDetection() {
	static CATALOGUE_SIZES := [1000, 5000, 20000], PASSES := 10
	Report := ""
	for Count in CATALOGUE_SIZES {
		_KeystrokeBenchmarkFillCatalogue(Count)
		Durations := []
		loop PASSES {
			HSE_FeedReset(true)
			loop parse _KeystrokeBenchmarkText() {
				Started := PerfClockTicks()
				Match := HSE_FeedChar(A_LoopField, true)
				Elapsed := PerfClockTicks() - Started
				if !IsObject(Match) and HSE_IsWordChar(A_LoopField)
					Durations.Push(Elapsed)
			}
		}
		Report .= _KeystrokeBenchmarkLine("detection_" . Count . "_triggers", Durations)
	}
	return Report
}

; What the tooltip and the window probe take beside a keystroke. The suite holds
; their work (windows drawn, processes opened) and no time.
_KeystrokeBenchmarkNative() {
	static PASSES := 200
	Taken := Map("tooltip_border_move", [], "tooltip_preparation", [], "focus_snapshot", [])
	loop PASSES {
		Row := _TooltipBuildGui([{Text: "benchmark", ColorHex: "6A5ACD", DurationSec: 1.0}])
		Surface := _TooltipCreateDetachedSurface(Row, A_Index)
		Started := PerfClockTicks()
		Pos := _TooltipClampToScreen(120, 120, Row.W, Row.H)
		_TooltipPositionPreparedContent(Row, Pos.X, Pos.Y)
		_TooltipApplyStackedCorners(Row)
		Drawn := PerfClockTicks()
		Surface.Border := _TooltipBuildBorder(Pos.X, Pos.Y, Row.W, Row.H)
		Ended := PerfClockTicks()
		if Surface.Border
			Surface.BorderHwnds := [Surface.Border.Hwnd]
		_TooltipDisposeRetired(Surface)
		Taken["tooltip_border_move"].Push(Ended - Drawn)
		Taken["tooltip_preparation"].Push(Ended - Started)
		Started := PerfClockTicks()
		WICaptureBoundedFocusSnapshot()
		Taken["focus_snapshot"].Push(PerfClockTicks() - Started)
	}
	TooltipReleaseRenderResources()
	Report := ""
	for Name, Durations in Taken
		Report .= _KeystrokeBenchmarkLine(Name, Durations)
	return Report
}

_KeystrokeBenchmark(*) {
	global _PrefixInputHook
	; The boot's deferred work, the hotstring slices and the dictionaries, must not
	; be measured as typing.
	static SETTLE_MS := 8000
	if A_IsSuspended
		throw Error("A suspended driver answers no key: nothing would be measured.")
	Target := Gui("+AlwaysOnTop", "Keystroke benchmark")
	Field := Target.Add("Edit", "w600 r12")
	Target.Show()
	WinActivate(Target.Hwnd)
	Sleep(SETTLE_MS)
	Field.Focus()
	Dispatcher := HookDispatcher._ih
	Steps := ["prefix_keydown", "dispatcher_keydown", "prefix_char", "dispatcher_char", "dispatcher_keyup", "whole_key"]
	; An expansion waits for the system to take what it types; its key is no plain one.
	; The first of a session is apart: what it alone pays would hide among the others.
	Expansions := Map("expansion_key_first", [], "expansion_key", [])
	Taken := Map()
	for Step in Steps
		Taken[Step] := []
	Rounds := Integer(EnvGet("ERGOPTI_KEYSTROKE_ROUNDS"))
	; The first round warms every cache and is left out.
	loop Rounds + 1 {
		Warm := A_Index > 1
		loop parse _KeystrokeBenchmarkText() {
			Char := A_LoopField
			Scan := DllCall("User32\VkKeyScanW", "UShort", Ord(Char), "Short")
			; VK_PACKET is how a character without a key arrives.
			Vk := Scan == -1 ? 0xE7 : Scan & 0xFF
			Sc := GetKeySC(Format("vk{:X}", Vk))
			Before := HSE_Buffer
			Marks := [PerfClockTicks()]
			_OnPrefixKeyDownGuarded(_PrefixInputHook, Vk, Sc), Marks.Push(PerfClockTicks())
			HookDispatcher._OnKeyDown(Dispatcher, Vk, Sc), Marks.Push(PerfClockTicks())
			_OnPrefixCharGuarded(_PrefixInputHook, Char), Marks.Push(PerfClockTicks())
			HookDispatcher._OnChar(Dispatcher, Char), Marks.Push(PerfClockTicks())
			HookDispatcher._OnKeyUp(Dispatcher, Vk, Sc), Marks.Push(PerfClockTicks())
			if _KeystrokeBenchmarkFired(Before, Char) {
				First := Expansions["expansion_key_first"]
				if !First.Length
					First.Push(Marks[6] - Marks[1])
				else if Warm
					Expansions["expansion_key"].Push(Marks[6] - Marks[1])
			} else if Warm {
				loop 5
					Taken[Steps[A_Index]].Push(Marks[A_Index + 1] - Marks[A_Index])
				Taken["whole_key"].Push(Marks[6] - Marks[1])
			}
			; Between two keys the timers run, as they do while a person types.
			Sleep(-1)
		}
		Sleep(50)
	}
	Longest := 0
	for Index in [HSE_StarByTriggerCI, HSE_StarByTriggerCS, HSE_EndByTriggerCI, HSE_EndByTriggerCS]
		for Trigger in Index
			Longest := Max(Longest, StrLen(Trigger))
	Report := Format('{"hotstrings":{1},"longest_trigger":{2},"field_focused":{3},"metrics":{4}}', HSE_Size(),
		Longest, WIGetFocusedControlToken() == Field.Hwnd ? "true" : "false",
		MetricsShortcuts.enabled ? "true" : "false") . "`n"
	for Step in Steps
		Report .= _KeystrokeBenchmarkLine(Step, Taken[Step])
	for Name, Durations in Expansions
		if Durations.Length
			Report .= _KeystrokeBenchmarkLine(Name, Durations)
	Target.Destroy()
	Report .= _KeystrokeBenchmarkNative()
	Report .= _KeystrokeBenchmarkDetection()
	FileAppend(Report, EnvGet("ERGOPTI_KEYSTROKE_REPORT"), "UTF-8-RAW")
}
