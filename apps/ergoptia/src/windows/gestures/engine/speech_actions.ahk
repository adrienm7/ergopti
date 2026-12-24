; gestures/engine/speech_actions.ahk

; ==============================================================================
; MODULE: Speech Actions (Windows)
; DESCRIPTION:
; Reads the selected text aloud with the system voice, and stops the reading
; when the same action runs again.
;
; FEATURES & RATIONALE:
; 1. The speech engine of Windows (SAPI) speaks in its own thread, so a long
;    text never blocks the keyboard, and the text never leaves the computer.
; 2. One voice is kept: a second one would talk over the first, and the next
;    press could stop neither.
; ==============================================================================

#Requires AutoHotkey v2.0

; SpeechVoiceSpeakFlags of SAPI: return at once, drop what is being said, and
; read the text as it is written (« <b> » is text, not markup).
global SPEECH_ASYNC := 1
global SPEECH_PURGE := 2
global SPEECH_PLAIN_TEXT := 16

; SpeechRunState of a voice that is talking.
global SPEECH_IS_SPEAKING := 2

; The voice, created by the first reading.
global _SpeechActionVoice := 0

; Stops the reading in progress.
; @param {Object} Voice A SAPI voice, or 0 before the first reading.
; @returns {Boolean} Whether something was being read.
_SpeechActionStop(Voice) {
	global SPEECH_ASYNC, SPEECH_PURGE, SPEECH_IS_SPEAKING
	if !IsObject(Voice) || Voice.Status.RunningState != SPEECH_IS_SPEAKING
		return false
	Voice.Speak("", SPEECH_ASYNC | SPEECH_PURGE)
	LoggerInfo("gestures", "speak_selection: the reading was stopped.")
	return true
}

; Reads the selection aloud, or stops the reading in progress.
; @param {Map} Ports Optional doubles: "voice" (() => voice), "selection"
;   ((OnReady, OnEmpty) => started) and "notify" ((Text) => 0).
; @returns {Boolean} Whether the reading was stopped or the selection asked for.
GestureSpeakSelection(Ports := 0) {
	global _SpeechActionVoice
	if !(Ports is Map)
		Ports := Map()
	NewVoice := Ports.Get("voice", (*) => ComObject("SAPI.SpVoice"))
	Selection := Ports.Get("selection", (OnReady, OnEmpty) => GetSelectionAsync(OnReady, Map("on_empty", OnEmpty)))
	Notify := Ports.Get("notify", (Text) => NotifierSend(Text, 0))
	try {
		if _SpeechActionStop(_SpeechActionVoice)
			return true
	} catch as Err {
		; The audio device behind a voice can leave with it: a new one is made.
		LoggerWarn("gestures", "speak_selection: the voice was lost ({1}).", Err.Message)
		_SpeechActionVoice := 0
	}
	return Selection.Call(_SpeechActionSpeak.Bind(NewVoice, Notify), _SpeechActionNothingSelected.Bind(Notify))
}

_SpeechActionNothingSelected(Notify, *) {
	LoggerInfo("gestures", "speak_selection: nothing is selected.")
	Notify.Call(t("system_actions.speak_no_selection"))
}

; Starts the reading. The text itself is never logged.
_SpeechActionSpeak(NewVoice, Notify, Text) {
	global _SpeechActionVoice, SPEECH_ASYNC, SPEECH_PURGE, SPEECH_PLAIN_TEXT
	if Trim(Text, " `t`r`n") == ""
		return _SpeechActionNothingSelected(Notify)
	try {
		if !_SpeechActionVoice
			_SpeechActionVoice := NewVoice.Call()
		_SpeechActionVoice.Speak(Text, SPEECH_ASYNC | SPEECH_PURGE | SPEECH_PLAIN_TEXT)
		LoggerInfo("gestures", "speak_selection: reading {1} character(s).", StrLen(Text))
	} catch as Err {
		_SpeechActionVoice := 0
		LoggerError("gestures", "speak_selection: Windows could not speak: {1}", Err.Message)
	}
}

GESTURE_ACTIONS["speak_selection"] := { Fn: (*) => GestureSpeakSelection() }
