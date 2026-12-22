; tests/fixtures/core/keystroke_benchmark_body.ahk

; ==============================================================================
; MODULE: Keystroke Benchmark Body
; DESCRIPTION:
; Appended by bench-ahk-keystroke.cjs to a wrapper of the real driver,
; which calls _KeystrokeBenchmark once it is ready. Each character of a fixed
; text goes through the callbacks of a real keystroke, in their order, and the
; report holds one JSON line per callback: durations only, never the text.
; ==============================================================================

; Enough French and English words, punctuation and digits to meet the matcher,
; the preview and the dictionary as ordinary typing does. It holds no magic key, so
; the figures are those of plain typing, not of an expansion's output.
_KeystrokeBenchmarkText() {
	return "Le développement logiciel demande de la patience et un regard attentif sur les détails. "
		. "Quand une équipe travaille sur le même projet pendant plusieurs mois, les habitudes de chacun "
		. "finissent par former une culture commune, avec ses règles et ses raccourcis. "
		. "The keyboard should never get in the way: every letter must appear at once, without a pause. "
		. "42 essais plus tard, la réponse reste la même : il faut observer (vraiment) puis corriger. "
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
			Marks := [PerfClockTicks()]
			_OnPrefixKeyDownGuarded(_PrefixInputHook, Vk, Sc), Marks.Push(PerfClockTicks())
			HookDispatcher._OnKeyDown(Dispatcher, Vk, Sc), Marks.Push(PerfClockTicks())
			_OnPrefixCharGuarded(_PrefixInputHook, Char), Marks.Push(PerfClockTicks())
			HookDispatcher._OnChar(Dispatcher, Char), Marks.Push(PerfClockTicks())
			HookDispatcher._OnKeyUp(Dispatcher, Vk, Sc), Marks.Push(PerfClockTicks())
			if Warm {
				loop 5
					Taken[Steps[A_Index]].Push(Marks[A_Index + 1] - Marks[A_Index])
				Taken["whole_key"].Push(Marks[6] - Marks[1])
			}
			; Between two keys the timers run, as they do while a person types.
			Sleep(-1)
		}
		Sleep(50)
	}
	Report := Format('{"hotstrings":{1},"longest_trigger":{2},"field_focused":{3},"metrics":{4}}', HSE_Size(),
		Max(HSE_MaxStarTriggerLen, HSE_MaxEndTriggerLen), WIGetFocusedControlToken() == Field.Hwnd ? "true" : "false",
		MetricsShortcuts.enabled ? "true" : "false") . "`n"
	for Step in Steps
		Report .= _KeystrokeBenchmarkLine(Step, Taken[Step])
	Target.Destroy()
	FileAppend(Report, EnvGet("ERGOPTI_KEYSTROKE_REPORT"), "UTF-8-RAW")
}
