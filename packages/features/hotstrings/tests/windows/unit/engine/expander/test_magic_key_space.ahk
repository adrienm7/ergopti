; tests/unit/hotstrings/engine/expander/test_magic_key_space.ahk

; ==============================================================================
; MODULE: Magic Key Space in the Hotstring Engine
; DESCRIPTION:
; The space that follows a hotstring the magic key expanded
; (hotstrings/engine/expander/magic_key_space.ahk) through the watcher's real
; character callback and the hotstring dispatcher. A small screen applies every key
; and every recorded burst, so each case checks what the application shows. The
; shared cases (automatic_space_vectors.json) are the ones macOS, Linux and the phone
; keyboard replay.
; ==============================================================================

#Requires AutoHotkey v2.0

; The application's text: what the keys and the recorded bursts left on it.
class _MagicSpaceScreen {
	static Text := ""
	static Seen := 0

	static Apply() {
		global _Stub_RecordedSends
		while this.Seen < _Stub_RecordedSends.Length {
			Burst := _Stub_RecordedSends[++this.Seen].args[1]
			if RegExMatch(Burst, "^\{BackSpace (\d+)\}", &Match) {
				this.Text := SubStr(this.Text, 1, StrLen(this.Text) - Match[1])
				Burst := SubStr(Burst, StrLen(Match[0]) + 1)
			}
			this.Text .= StrReplace(Burst, "{Text}", "")
		}
		return this.Text
	}

	; Presses Enter: the end-key hotkey asks first, and types the key it holds.
	static Enter() {
		if MagicKeySpace_HoldsEnter("`n") && MagicKeySpace_CompleteEnter()
			return this.Apply()
		this.Text .= "`n"
		return this.Text
	}

	; Moves the caret by one character over Moved, "" for the one before it.
	static Move(Moved) {
		_PrefixTakeUndoOnKeyDown(0x25)
		_PrefixInvalidateInputContext(1, true)
		this.Text := Moved == "" ? SubStr(this.Text, 1, -1) : this.Text . Moved
		return this.Text
	}

	; Types a text: each key goes down, then its character reaches the watcher.
	static Type(Text) {
		for Char in StrSplit(Text) {
			this.Text .= Char
			_PrefixTakeUndoOnKeyDown(0x20)
			_OnPrefixChar(0, Char, (*) => 0, (*) => true)
			_PrefixCancelRender()
			this.Apply()
		}
		return this.Text
	}

	; Presses Backspace: the application deletes a character, then the watcher
	; follows it as it does on the key's press.
	static Backspace() {
		global HSE_Undoable
		this.Text := SubStr(this.Text, 1, -1)
		Undo := HSE_Undoable
		HSE_Undoable := ""
		if MagicKeySpace_OnKeyDown(Undo, true) || !IsObject(Undo) || !HSE_UndoExpansion(Undo, 1)
			HSE_FeedBackspace(true, true)
		return this.Apply()
	}

	; Lets the typing pause expire: the next key finds an emptied buffer.
	static Pause() {
		global _PrefixLastKeyTick
		_PrefixLastKeyTick := A_TickCount - Round(HSE_IdleResetSecondsCurrent() * 1000) - 1000
	}
}

; The hotstrings most cases use.
_MagicSpaceHotstrings(Star) {
	CreateHotstring("*C", "fb" . Star, "Facebook")
	CreateHotstring("*C", "op" . Star, "(")
	CreateHotstring("*C", "fin" . Star, "Fin", Map("FinalResult", true))
	CreateHotstring("*C", "yt!", "YouTube")
	CreateHotstring("C", "gm", "Gmail")
	CreateHotstring("*C", "go" . Star, "go{Left}", Map("OnlyText", false))
	CreateHotstring("*C", "@n" . Star, "Moi", Map("OnlyText", false).Set("FinalResult", true)
		.Set("IsPrivate", true).Set("PreviewFields", ["name"]).Set("PreviewValues", ["Moi"]))
}

; Runs Body with the setting on, and restores every global it touches.
; @param Options {Map} off, typography, repeat, secure: true; app, language;
;   hotstring: [trigger, replacement], alone.
_MagicSpaceWith(Body, Options := Map()) {
	global _TypographyLayer, _DictionaryLayer, CategoryEnabled, Features, _PrefixBuffer, _PrefixFocusedControlToken
	global _LC_Settings, HSE_Undoable, _PrefixLastKeyTick, HSE_MagicKeySpaceEnabled, HSE_RepeatEnabled
	global _MagicKeySpaceAppProbe, _HSE_SecureFieldProbe, _MagicKeySpacePending, _HSE_FireLogQueue, _PrefixModifierIsDown
	global HSE_BackspaceRestoreWindowMs
	Saved := { Layer: _TypographyLayer, Dictionary: _DictionaryLayer, Categories: CategoryEnabled, Features: Features,
		Prefix: _PrefixBuffer, Focus: _PrefixFocusedControlToken, Languages: _LC_Settings, Tick: _PrefixLastKeyTick,
		Space: HSE_MagicKeySpaceEnabled, Repeat: HSE_RepeatEnabled, Secure: _HSE_SecureFieldProbe,
		App: _MagicKeySpaceAppProbe, Queue: _HSE_FireLogQueue, Modifiers: _PrefixModifierIsDown,
		Window: HSE_BackspaceRestoreWindowMs }
	ResetHotstringRecorders()
	SimulateRegularApp()
	HSE_TestReset()
	_TypographyLayer := 0
	_DictionaryLayer := 0
	try {
		TypographyLayer_Init()
		TypographyLayer_Apply({ Active: Options.Get("typography", false), Apostrophe: true, Quotes: true, Spaces: true,
			Ellipsis: true, Dashes: true, Language: "fr" })
		_TypographyLayer.SecureFieldFn := () => false
		_TypographyLayer.AppFn := () => "winword.exe"
		HSE_MagicKeySpaceEnabled := !Options.Get("off", false)
		HSE_BackspaceRestoreWindowMs := ""
		HSE_RepeatEnabled := Options.Get("repeat", false)
		_HSE_SecureFieldProbe := () => Options.Get("secure", false)
		_MagicKeySpaceAppProbe := () => Options.Get("app", "winword.exe")
		_PrefixModifierIsDown := (Name) => false
		_HSE_FireLogQueue := []
		_MagicKeySpacePending := ""
		CategoryEnabled := Map("Hotstrings", true)
		Features := Map("hotstrings", Map("typography", Map("language", Options.Get("language", "fr"))))
		_LC_Settings := 0
		_PrefixBuffer := ""
		_PrefixFocusedControlToken := 1
		_PrefixLastKeyTick := ""
		HSE_Undoable := ""
		if Options.Has("hotstring") {
			CreateHotstring("*C", Options["hotstring"][1], Options["hotstring"][2])
		} else
			_MagicSpaceHotstrings(ScriptInformation["MagicKey"])
		HSE_FeedReset(true)
		_MagicSpaceScreen.Text := ""
		_MagicSpaceScreen.Seen := _Stub_RecordedSends.Length
		Body.Call(_MagicSpaceScreen)
	} finally {
		_PrefixInvalidateDeferredEffects()
		_TypographyLayer := Saved.Layer
		_DictionaryLayer := Saved.Dictionary
		CategoryEnabled := Saved.Categories
		Features := Saved.Features
		_PrefixBuffer := Saved.Prefix
		_PrefixFocusedControlToken := Saved.Focus
		_LC_Settings := Saved.Languages
		_PrefixLastKeyTick := Saved.Tick
		HSE_MagicKeySpaceEnabled := Saved.Space
		HSE_RepeatEnabled := Saved.Repeat
		HSE_BackspaceRestoreWindowMs := Saved.Window
		_HSE_SecureFieldProbe := Saved.Secure
		_MagicKeySpaceAppProbe := Saved.App
		_HSE_FireLogQueue := Saved.Queue
		_PrefixModifierIsDown := Saved.Modifiers
		_MagicKeySpacePending := ""
		HSE_Undoable := ""
		HSE_TestReset()
	}
}

; What a text types on a fresh screen.
_MagicSpaceTyped(Text, Options := Map()) {
	Shown := ""
	Read(Screen) => Shown := Screen.Type(Text)
	_MagicSpaceWith(Read, Options)
	return Shown
}

TestMagicKeySpace_Follows() {
	global HSE_Buffer
	Check(Screen) {
		AssertEqual("Facebook ", Screen.Type("fb★"))
		AssertEqual("Facebook ", HSE_Buffer, "the matcher reads the space")
		AssertEqual("Facebook Facebook ", Screen.Type("fb★"), "the next word starts after it")
	}
	_MagicSpaceWith(Check)
	AssertEqual("Fin ", _MagicSpaceTyped("fin★"), "a final hotstring gets it too")
	AssertEqual("Moi ", _MagicSpaceTyped("@n★"), "so does a personal field, typed as escaped keys")
}
Test("(magic-key-space) it follows a hotstring the magic key expanded", TestMagicKeySpace_Follows)

TestMagicKeySpace_Off() {
	global _HSE_FireLogQueue
	Check(Screen) {
		AssertEqual("Facebook", Screen.Type("fb★"))
		AssertEqual("Facebook,", Screen.Type(","))
		AssertEqual(1, _Stub_RecordedSends.Length, "one burst, the expansion's")
	}
	_MagicSpaceWith(Check, Map("off", true))
	AssertFalse(ManifestDefaultFor(ConfigKey.HOTSTRINGS_MAGIC_KEY_SPACE_ENABLED), "a computer starts without it")
}
Test("(magic-key-space) off, it changes nothing", TestMagicKeySpace_Off)

TestMagicKeySpace_QuietTyping() {
	global HSE_QuietTyping
	Check(Screen) => AssertEqual("Facebook", Screen.Type("fb★"))
	HSE_QuietTyping := true
	try _MagicSpaceWith(Check)
	finally HSE_QuietTyping := false
}
Test("(leave-text-alone) no space is added while the text is left alone", TestMagicKeySpace_QuietTyping)

TestMagicKeySpace_None() {
	AssertEqual("(", _MagicSpaceTyped("op★"), "none after an opening sign")
	AssertEqual("YouTube", _MagicSpaceTyped("yt!"), "none when another key fired the hotstring")
	AssertEqual("Gmail ", _MagicSpaceTyped("gm "), "the end character typed is the only space")
	AssertEqual("poo", _MagicSpaceTyped("po★", Map("repeat", true)), "none after the letter the magic key repeats")
	AssertEqual("go{Left}", _MagicSpaceTyped("go★"), "none after an output that presses a key")
	AssertEqual("fb★", _MagicSpaceTyped("fb★", Map("secure", true)), "a password field takes no expansion at all")
}
Test("(magic-key-space) it does not come where the rule wants none", TestMagicKeySpace_None)

TestMagicKeySpace_NextSign() {
	global HSE_Buffer, _HSE_FireLogQueue
	for Sign in [",", ".", ")", "…"]
		AssertEqual("Facebook" . Sign, _MagicSpaceTyped("fb★" . Sign))
	Check(Screen) {
		Screen.Type("fb★,")
		AssertEqual("Facebook,", HSE_Buffer, "the buffer reads what the screen shows")
		AssertEqual(1, _HSE_FireLogQueue.Length, "taking the space back is no hotstring use")
		AssertEqual("Facebook", _HSE_FireLogQueue[1].Replacement, "the space is no part of the hotstring's text")
		AssertEqual("Facebook", Screen.Backspace(), "and has no undo")
	}
	_MagicSpaceWith(Check)
	Paused(Screen) {
		Screen.Type("fb★")
		Screen.Pause()
		AssertEqual("Facebook,", Screen.Type(","), "a pause forgets the word, not the space")
	}
	_MagicSpaceWith(Paused)
	AssertEqual("Fin,", _MagicSpaceTyped("fin★,"), "nor does a final hotstring")
}
Test("(magic-key-space) a sign of the word takes it back", TestMagicKeySpace_NextSign)

TestMagicKeySpace_Kept() {
	global HSE_Buffer
	Check(Screen) {
		AssertEqual("Facebook ", Screen.Type("fb★ "), "Space typed next adds none")
		AssertEqual("Facebook ", HSE_Buffer)
		AssertEqual("Facebook  ", Screen.Type(" "), "the second one is the user's")
	}
	_MagicSpaceWith(Check)
	AssertEqual("Facebook a,", _MagicSpaceTyped("fb★a,"), "another key ends the wait")
	AssertEqual("Facebook ,", _MagicSpaceTyped("fb★ ,"), "so does Space")
	Moved(Screen) {
		Screen.Type("fb★")
		_PrefixInvalidateInputContext(1, true)
		AssertEqual("Facebook ,", Screen.Type(","), "so does a click")
	}
	_MagicSpaceWith(Moved)
}
Test("(magic-key-space) Space is not doubled and other keys leave it", TestMagicKeySpace_Kept)

TestMagicKeySpace_Typography() {
	AssertEqual("Facebook’", _MagicSpaceTyped("fb★'", Map("typography", true)))
	AssertEqual("Facebook" . Chr(0x202F) . "!", _MagicSpaceTyped("fb★!", Map("typography", true)))
}
Test("(magic-key-space) the sign keeps its typography", TestMagicKeySpace_Typography)

TestMagicKeySpace_Backspace() {
	global HSE_Buffer, HSE_Undoable
	Check(Screen) {
		Screen.Type("fb★")
		AssertEqual("Facebook", Screen.Backspace(), "the space goes first")
		AssertEqual("Facebook", HSE_Buffer)
		AssertEqual("fb", Screen.Backspace(), "then the expansion is undone")
		AssertEqual("Facebook ", Screen.Type("★"), "and the magic key expands again")
	}
	_MagicSpaceWith(Check)
	Late(Screen) {
		Screen.Type("fb★")
		Screen.Backspace()
		HSE_Undoable.CommittedTick -= 1000
		AssertEqual("Faceboo", Screen.Backspace(), "a late second Backspace deletes one character")
	}
	_MagicSpaceWith(Late)
}
Test("(magic-key-space) Backspace removes it before it undoes the expansion", TestMagicKeySpace_Backspace)

TestMagicKeySpace_Enter() {
	Check(Screen) {
		Screen.Type("fb★")
		AssertEqual("Facebook`n", Screen.Enter(), "the space goes before the line is submitted")
		AssertFalse(MagicKeySpace_HoldsEnter("`n"), "the next Enter stays the application's")
	}
	_MagicSpaceWith(Check)
	Shortcut(Screen) {
		global _PrefixModifierIsDown
		Screen.Type("fb★")
		_PrefixModifierIsDown := (Name) => Name == "LControl"
		AssertFalse(MagicKeySpace_HoldsEnter("`n"), "Ctrl+Enter is another command")
	}
	_MagicSpaceWith(Shortcut)
	Refused(Screen) {
		global _SendHook, _PrefixBuffer
		Screen.Type("fb★")
		Saved := _SendHook
		_PrefixBuffer := "kept"
		_SendHook := (*) => false
		try {
			AssertFalse(MagicKeySpace_CompleteEnter(), "a refused send leaves Enter to the caller")
			AssertEqual("kept", _PrefixBuffer, "and publishes no effect")
		} finally {
			_SendHook := Saved
		}
	}
	_MagicSpaceWith(Refused)
}
Test("(magic-key-space) Enter ends the line without it", TestMagicKeySpace_Enter)

TestMagicKeySpace_Applications() {
	AssertEqual("Facebook", _MagicSpaceTyped("fb★", Map("app", "WindowsTerminal.exe")), "none in a terminal")
	AssertEqual("Facebook", _MagicSpaceTyped("fb★", Map("app", "Code.exe")), "none in a code editor")
	AssertEqual("Facebook", _MagicSpaceTyped("fb★", Map("app", "")), "none where the application is unknown")
}
Test("(magic-key-space) it stays out of code", TestMagicKeySpace_Applications)

; Why a computer cannot replay a shared case, "" when it can.
_MagicSpaceLeftOut(Shared) {
	if (Shared["source"] == "suggestion")
		return "suggestion"
	if (Shared["field"] == "address" || Shared["field"] == "site")
		return "field"
	return RegExMatch(Shared["after"], "^[ ,!)]") ? "after" : ""
}

; Replays one shared case.
_MagicSpaceReplay(Shared) {
	static APPS := Map("text", "winword.exe", "code", "Code.exe", "terminal", "WindowsTerminal.exe")
	Repeats := InStr(Shared["name"], "repeats a letter") > 0
	Play(Screen) {
		After := Shared["after"]
		Screen.Type(Shared["before"] . Shared["typed"])
		for Step in Shared["steps"] {
			switch Step[1] {
				case "space": Shown := Screen.Type(" ")
				case "enter": Shown := Screen.Enter()
				case "backspace": Shown := Screen.Backspace()
				case "left": After := SubStr(Screen.Text, -1) . After, Shown := Screen.Move("")
				case "right": Shown := Screen.Move(SubStr(After, 1, 1)), After := SubStr(After, 2)
				default: Shown := Screen.Type(Step[1])
			}
			AssertEqual(Step[2], Shown . "‸" . After, Shared["name"] . ", " . Step[1])
		}
	}
	Options := Map("off", !Shared["enabled"], "language", Shared["french"] ? "fr" : "en", "app", APPS[Shared["field"]],
		"repeat", Repeats)
	Options["hotstring"] := Repeats ? ["zz★", "zz"] : [Shared["typed"] . "★", Shared["written"]]
	_MagicSpaceWith(Play, Options)
}

TestMagicKeySpace_SharedCases() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\hotstrings\automatic_space_vectors.json", "UTF-8"))
	LeftOut := Map("suggestion", 0, "field", 0, "after", 0)
	Replayed := 0
	for Vector in Corpus["vectors"] {
		Shared := Corpus["defaults"].Clone()
		for Name, Value in Vector
			Shared[Name] := Value
		if (Reason := _MagicSpaceLeftOut(Shared)) {
			LeftOut[Reason] += 1
			continue
		}
		_MagicSpaceReplay(Shared)
		Replayed += 1
	}
	Assert(Replayed > 0, "the shared cases reach the engine")
	for Reason, Count in LeftOut
		Assert(Count > 0, Reason . " leaves no case out any more")
}
Test("(magic-key-space) the shared cases", TestMagicKeySpace_SharedCases)
