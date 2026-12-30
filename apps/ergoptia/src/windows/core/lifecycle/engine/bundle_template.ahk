; core/lifecycle/engine/bundle_template.ahk

; ==============================================================================
; MODULE: Files Shipped Without Their Keys
; DESCRIPTION:
; Puts back, right after the extraction, the keys the archive holds only once.
;
; FEATURES & RATIONALE:
; 1. The interface texts are one JSON file for each language, all with the same
;    8,500 keys, and a zip shares nothing between two files: written 21 times,
;    they took 1.2 MB of the executable. One file ships whole, the others without
;    each key their line shares with the same line of that one.
; 2. bundle_key_template.py, beside the bundle builder, takes the keys out by the same rule. The
;    inventory holds the real bytes, so a file badly restored is refused by the
;    verification that follows, as a damaged archive is.
; 3. Everything that reads the texts, driver or page, finds the same files as in
;    a source checkout.
; ==============================================================================

#Requires AutoHotkey v2.0

; A line of JSON is its indentation and key up to this mark, then the value.
global BUNDLE_KEY_END := '": '
; What a value starts with: a line that does is one that lost its key.
global BUNDLE_VALUE_START := '"'

/**
 * What each line of a text has before its value, empty for a line without a key.
 * @param {String} Template
 * @returns {Array}
 */
_Bundle_KeysOf(Template) {
	global BUNDLE_KEY_END
	Keys := []
	loop parse Template, "`n" {
		End := InStr(A_LoopField, BUNDLE_KEY_END, true)
		Keys.Push(End ? SubStr(A_LoopField, 1, End + StrLen(BUNDLE_KEY_END) - 1) : "")
	}
	return Keys
}

/**
 * A text with its keys back.
 * @param {Array} Keys Those of the template, line by line.
 * @param {String} Shipped
 * @returns {String}
 */
_Bundle_WithKeys(Keys, Shipped) {
	global BUNDLE_VALUE_START
	Text := ""
	loop parse Shipped, "`n" {
		LostKey := A_Index <= Keys.Length && SubStr(A_LoopField, 1, 1) == BUNDLE_VALUE_START
		Text .= (A_Index > 1 ? "`n" : "") . (LostKey ? Keys[A_Index] : "") . A_LoopField
	}
	return Text
}

/**
 * Restores the files of a freshly extracted archive that shipped without their keys.
 * @param {String} StagingDir The folder the archive was extracted in.
 * @param {Object} Keyless { Template, Files }: names in the archive; the compiled
 *   ones by default, none in a build that has no such file.
 * @returns {Boolean} False when a file could not be read or written.
 */
_Bundle_RestoreKeys(StagingDir, Keyless := unset) {
	if !IsSet(Keyless) {
		if !IsSet(_Bundle_CompiledKeyless)
			return true
		Keyless := _Bundle_CompiledKeyless()
	}
	At := (Name) => StagingDir . "\" . StrReplace(Name, "/", "\")
	try {
		Keys := _Bundle_KeysOf(FSReadStrict(At(Keyless.Template)))
		for Name in Keyless.Files {
			Text := _Bundle_WithKeys(Keys, FSReadStrict(At(Name)))
			if !FSWrite(At(Name), Text)
				throw OSError("a file could not be written")
		}
		return true
	} catch as Err {
		OutputDebug("[bundle] The keys could not be put back: " . Err.Message)
		return false
	}
}
