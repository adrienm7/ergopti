; gestures/engine/terminal_chords.ahk

; ==============================================================================
; MODULE: Terminal Chords (Windows)
; DESCRIPTION:
; Turns the ordinary chord of Copy, Cut and Paste into the focused terminal's
; own, so that a copy never interrupts the program running in it.
;
; FEATURES & RATIONALE:
; 1. Ctrl+C in a terminal is an interrupt. The chords are
;    _shared/shortcuts/data/actions/terminal_chords.toml's.
; 2. A console window answers for the program it runs (cmd.exe, python.exe), so
;    its class names it and not its process.
; 3. A window nobody could name may be a terminal: its Copy is Ctrl+Insert,
;    which Windows' own text fields copy with too. Its Cut and Paste stay the
;    ordinary ones.
; 4. A terminal cannot cut what it shows: Cut copies there.
; ==============================================================================

; The class of a classic console window, whatever program runs in it.
global TERMINAL_CONSOLE_CLASS := "ConsoleWindowClass"
; The chord of TerminalChordsData each action sends to a terminal.
global TERMINAL_CHORD_OF_ACTION := Map("copy", "copy", "cut", "copy", "paste", "paste")

; Whether a focused window is a terminal: one the terminal pacing knows
; (HSE_TERMINAL_INPUT_EXES), one the chords name, or a classic console.
; @param Host {Map} OutputHostResolve's receipt.
; @returns {Boolean}
TerminalChordHost(Host) {
	global HSE_TERMINAL_INPUT_EXES, TERMINAL_CONSOLE_CLASS
	Exe := StrLower(Trim(Host["Exe"]))
	return Host["Class"] == TERMINAL_CONSOLE_CLASS || HSE_TERMINAL_INPUT_EXES.Has(Exe)
		|| _TerminalChords()["apps"].Has(Exe)
}

_TerminalChords() {
	static Data := TerminalChordsData()
	return Data
}

; The chord one action sends to the focused window.
; @param ActionId {String} An action id.
; @param Ordinary {Object} Its { Key, Mods } of actions.toml.
; @param Host {Map} OutputHostResolve's receipt, read when omitted.
; @returns {Object} { Key, Mods, Terminal, Own }: Terminal whether a terminal takes
;          it, Own whether it replaces the ordinary chord. An own chord is pressed
;          alone (TerminalChordEmit): under a held Shift, Ctrl+Insert copies nothing.
TerminalChordFor(ActionId, Ordinary, Host := unset) {
	global TERMINAL_CHORD_OF_ACTION
	if !TERMINAL_CHORD_OF_ACTION.Has(ActionId)
		return { Key: Ordinary.Key, Mods: Ordinary.Mods, Terminal: false, Own: false }
	if !IsSet(Host)
		Host := OutputHostResolve(false)
	if !Host["Valid"] {
		Chord := ActionId == "copy" ? _TerminalChords()["unnamed"] : Ordinary
		return { Key: Chord.Key, Mods: Chord.Mods, Terminal: false, Own: ActionId == "copy" }
	}
	if !TerminalChordHost(Host)
		return { Key: Ordinary.Key, Mods: Ordinary.Mods, Terminal: false, Own: false }
	Exe := StrLower(Trim(Host["Exe"]))
	Chords := _TerminalChords()["apps"].Get(Exe, _TerminalChords()["fallback"])
	Chord := Chords[TERMINAL_CHORD_OF_ACTION[ActionId]]
	return { Key: Chord.Key, Mods: Chord.Mods, Terminal: true, Own: true }
}

; Emits a chord of TerminalChordFor: an own one alone, an ordinary one through
; OrdinaryFn, which decides what the held modifiers do to it.
; @param Chord {Object} TerminalChordFor's answer.
; @param OrdinaryFn {Func} OrdinaryFn(Key, Mods) -> the sender's verdict.
; @returns {Boolean} The sender's verdict.
TerminalChordEmit(Chord, OrdinaryFn) {
	return Chord.Own ? TextPressChordAlone(Chord.Key, Chord.Mods) : OrdinaryFn.Call(Chord.Key, Chord.Mods)
}

; Presses the chord of Copy, Cut or Paste for a gesture or a shortcut slot.
; @returns {Boolean} The sender's verdict.
TerminalChordPress(ActionId, Key, Mods) {
	return TerminalChordEmit(TerminalChordFor(ActionId, { Key: Key, Mods: Mods }), TextPressKey)
}
