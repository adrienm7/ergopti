; hotstrings/engine/expander/typed_word.ahk

; ==============================================================================
; MODULE: Last Word Typed (Windows)
; DESCRIPTION:
; The last word typed, as it reads on screen, which starts a new hotstring when
; nothing is selected and no word is at the caret. TypedWordMemory is the rule of
; the macOS and Linux drivers (common/hotstrings/engine/catalogue/typed_word.lua),
; held by one corpus (common/tests/corpus/hotstrings/typed_word.cases.json);
; the functions below read it from the matcher's own buffer.
;
; FEATURES & RATIONALE:
; 1. The buffer already holds what is typed. A key adds a tick and one comparison;
;    the word is looked for only when the buffer empties, and only it is kept.
; 2. Here the buffer also holds what is typed in a password field: only the
;    expansion is withheld there. So a text counts once its field was READ as no
;    password; an unknown field gives no word. The detector says so off the key
;    path (SFD_SetVerdictListener), and a focus change starts over.
; 3. Personal information the driver typed is left out.
; 4. Kept in memory only, for a bounded time, forgotten at a lock or a sleep, and
;    never logged.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\caret_word.ahk

; When the buffer last grew.
global TypedWordTick := 0
; What is known of the focused field: "off" (nothing is kept), "unknown", "asked",
; "public" or "secure".
global TypedWordField := "off"
; The buffer as it was when its public field lost the focus.
global TypedWordConfirmed := ""
; Whether the buffer holds text that must not be proposed, until it empties.
global TypedWordWithheld := false
global _TypedWordMemory := 0





; =========================
; =========================
; ======= 1/ Memory =======
; =========================
; =========================

; The word set aside when the buffer empties. Caret says where the caret is
; against it: "here" (right after it: what follows continues it), "elsewhere" (it
; stays whole whatever is deleted now) or "unsure" (a deletion may change it, and
; it is then forgotten rather than proposed wrong).
class TypedWordMemory {
	; @param {Func} NowMs () => Integer.
	; @param {Func} After (Ms, Fn) => runs Fn once.
	__New(NowMs, After) {
		this.NowMs := NowMs
		this.After := After
		this.KeepMs := TimingsGet("hotstrings", "editor_typed_word_keep_ms")
		; A longer word is proposed as nothing, as at the caret.
		this.MaxChars := TimingsGet("hotstrings", "editor_caret_context_chars")
		this.ForgottenMs := -1
		this.Armed := false
		this.Drop()
	}

	Drop() {
		this.Kept := "", this.Caret := "", this.TypedMs := 0
	}

	; Forgets everything typed so far, the text still in the buffer included.
	Forget() {
		this.Drop()
		this.ForgottenMs := this.NowMs.Call()
	}

	IsLive(TypedMs) => TypedMs > this.ForgottenMs && this.NowMs.Call() - TypedMs < this.KeepMs

	; Erases the word once its time is over, with one timer at most.
	Arm() {
		if this.Armed
			return
		this.Armed := true
		this.After.Call(Max(1, this.TypedMs + this.KeepMs - this.NowMs.Call()), ObjBindMethod(this, "Expire"))
	}

	Expire() {
		this.Armed := false
		if (this.Kept == "")
			return
		if this.IsLive(this.TypedMs)
			return this.Arm()
		this.Drop()
	}

	Joined(Text, Cut) => this.Caret == "here" && !Cut ? this.Kept . Text : Text

	; Sets the last word of the buffer aside, just before the buffer is emptied.
	; @param {Boolean} Cut Whether text left out of Text touches its start.
	Leave(Text, Cut, Caret, TypedMs) {
		if !RegExMatch(Caret, "^(?:here|elsewhere|unsure)$")
			throw ValueError("TypedWordMemory.Leave: unknown caret " . Caret)
		Found := Text != "" && this.IsLive(TypedMs) ? CaretWord_Last(this.Joined(Text, Cut), Cut) : 0
		if Found {
			this.Kept := Found.Word . Found.After, this.Caret := Caret, this.TypedMs := TypedMs
			return this.Arm()
		}
		if (this.Kept == "")
			return
		if (Caret == "elsewhere")
			this.Caret := Caret
		else if (this.Caret == "here" && (Caret == "unsure" || Text != "" || Cut))
			this.Caret := "unsure"
	}

	; Follows a Backspace the buffer was too short for.
	Backspace() {
		if (this.Caret == "elsewhere")
			return
		if (this.Caret == "here") {
			this.Kept := SubStr(this.Kept, 1, StrLen(this.Kept) - _TextTailCodeUnits(this.Kept, 1))
			if CaretWord_Last(this.Kept, false)
				return
		}
		this.Drop()
	}

	; Follows a buffer given back the text it had lost (an undone expansion, a pause
	; a Backspace follows): what was set aside at the caret is not there any more.
	Restored() {
		if (this.Caret == "here")
			this.Drop()
	}

	; Follows Ctrl+Backspace: the word before the deleted one is now the last.
	DeleteWord(Text, Cut, TypedMs) {
		Whole := this.Joined(Text, Cut)
		if (Whole == "") {
			if (this.Caret != "elsewhere")
				this.Drop()
			return
		}
		Found := CaretWord_Last(Whole, Cut)
		if (this.Caret == "here")
			this.Drop()
		if Found
			this.Leave(Found.Before, Cut, "here", TypedMs)
	}

	; @returns {String} The last word typed, "" when there is none.
	Find(Text, Cut, TypedMs) {
		Found := Text != "" && this.IsLive(TypedMs) ? CaretWord_Last(this.Joined(Text, Cut), Cut) : 0
		if (!Found && this.IsLive(this.TypedMs))
			Found := CaretWord_Last(this.Kept, false)
		return Found && Found.Length <= this.MaxChars ? Found.Word : ""
	}
}





; =======================================
; =======================================
; ======= 2/ The matcher's buffer =======
; =======================================
; =======================================

; Starts keeping the last word typed.
; @param {Func} Watch (Callback) => calls it when the session locks or sleeps.
TypedWord_Start(Watch) {
	global _TypedWordMemory, TypedWordField
	if IsObject(_TypedWordMemory)
		throw Error("The last typed word is already kept.")
	_TypedWordMemory := TypedWordMemory(() => A_TickCount, (Ms, Fn) => SetTimer(Fn, -Ms))
	SFD_SetVerdictListener(TypedWord_FieldVerdict)
	TypedWordField := "unknown"
	Watch.Call(TypedWord_Forget)
}

; Says what emptying the buffer means for the word, just before it is emptied.
; @param {String} Caret As for TypedWordMemory; "new_line" when Enter goes on in the
;   same text, "word_deleted" for Ctrl+Backspace, "gone" when the buffer no
;   longer reads what is on screen, "undone" when an undo gives it the line back next,
;   "rebound" when the field the caret is in is only found again.
TypedWord_Leave(Caret) {
	global _TypedWordMemory, TypedWordTick, TypedWordField, TypedWordConfirmed, TypedWordWithheld
	if (TypedWordField == "off")
		return
	if (Caret == "gone" || Caret == "undone") {
		_TypedWordMemory.Leave("", true, "unsure", 0)
	} else {
		Text := _TypedWord_PublicText(&Cut)
		if (Caret == "word_deleted")
			_TypedWordMemory.DeleteWord(Text, Cut, TypedWordTick)
		else if (Caret == "new_line")
			_TypedWordMemory.Leave(Text . "`n", Cut, "here", TypedWordTick)
		else
			_TypedWordMemory.Leave(Text, Cut, Caret == "rebound" ? "unsure" : Caret, TypedWordTick)
	}
	TypedWordConfirmed := "", TypedWordWithheld := false
	; An unread field is asked again with the next run of keys.
	if (TypedWordField == "asked")
		TypedWordField := "unknown"
}

TypedWord_Backspace() {
	global _TypedWordMemory, TypedWordField
	if (TypedWordField != "off")
		_TypedWordMemory.Backspace()
}

TypedWord_Restored() {
	global _TypedWordMemory, TypedWordField
	if (TypedWordField != "off")
		_TypedWordMemory.Restored()
}

TypedWord_Forget() {
	global _TypedWordMemory
	_TypedWordMemory.Forget()
}

; @returns {String} The last word typed, "" when there is none.
TypedWord_Find() {
	global _TypedWordMemory, TypedWordTick, TypedWordField
	if (TypedWordField == "off")
		return ""
	Text := _TypedWord_PublicText(&Cut)
	return _TypedWordMemory.Find(Text, Cut, TypedWordTick)
}

; What the word may be read from: the part of the buffer typed in a field read as
; no password, without personal information.
; @param {VarRef} Cut Receives whether something left out touches its start.
_TypedWord_PublicText(&Cut) {
	global HSE_Buffer, HSE_MAX_BUFFER_LEN, HSE_PrivateAncestry, _PrefixFocusedControlToken
	global TypedWordField, TypedWordConfirmed, TypedWordWithheld
	Cut := StrLen(HSE_Buffer) >= HSE_MAX_BUFFER_LEN
	if TypedWordWithheld {
		Cut := true
		return ""
	}
	if (TypedWordField == "public") {
		Text := HSE_Buffer
		; A native edit can become a password field without losing the focus.
		if (Text != "" && IsSet(_PrefixFocusedControlToken) && _PrefixFocusedControlToken
			&& SFD_WithholdsExpansion(_PrefixFocusedControlToken))
			Text := ""
	} else
		Text := SubStr(HSE_Buffer, 1, StrLen(TypedWordConfirmed)) == TypedWordConfirmed ? TypedWordConfirmed : ""
	if (HSE_PrivateAncestry != "" && Text != "") {
		Cut := true
		if (SubStr(Text, 1, StrLen(HSE_PrivateAncestry)) == HSE_PrivateAncestry)
			return SubStr(Text, StrLen(HSE_PrivateAncestry) + 1)
		return ""
	}
	if (Text == "" && HSE_Buffer != "")
		Cut := true
	return Text
}

; The first key of a run in a field nobody read: the detector is asked from a
; timer, and answers through TypedWord_FieldVerdict.
TypedWord_AskField() {
	global TypedWordField
	TypedWordField := "asked"
	SetTimer(_TypedWord_ReadField, -1)
}

_TypedWord_ReadField() {
	if !A_IsSuspended
		SFD_IsSecureField()
}

; The detector's news of the focused field.
; @param {String} State "changed" (another field may have the focus), "public" or
;   "secure" (the field was read).
TypedWord_FieldVerdict(State) {
	global HSE_Buffer, TypedWordField, TypedWordConfirmed, TypedWordWithheld
	if (State == "public") {
		TypedWordField := State
		return
	}
	; The text typed since the last public verdict belongs to no field known to be
	; public: a later verdict on another one must not vouch for it.
	if (TypedWordField == "public" && State == "changed")
		TypedWordConfirmed := HSE_Buffer
	else if !(HSE_Buffer == TypedWordConfirmed)
		TypedWordWithheld := true
	TypedWordField := State == "changed" ? "unknown" : State
}
