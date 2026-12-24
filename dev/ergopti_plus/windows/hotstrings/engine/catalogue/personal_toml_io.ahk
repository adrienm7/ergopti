; hotstrings/engine/catalogue/personal_toml_io.ahk

; ==============================================================================
; MODULE: Personal TOML I/O
; DESCRIPTION:
; Owns all file I/O for personal_hotstrings.toml and personal_info.toml.
; Provides path resolution, TOML parsing (ReadPersonalToml, ReadPersonalInfoToml),
; serialisation (WritePersonalToml, WritePersonalInfoToml), file-bootstrap
; (EnsurePersonalInfoTomlFile), output normalisation (NormaliseOutput,
; EscapeTomlValue), and live hotstring reload (ReloadPersonalSection).
; The UI layer (hotstrings/ui/personal_toml_editor.ahk) depends on this module for all
; disk operations; no file access is performed directly in the GUI code.
; ==============================================================================






#Include personal_toml_preservation.ahk
#Include ../../../core/text/engine/source_text_codec.ahk





; ===============================
; ===============================
; ======= 1/ Path helpers =======
; ===============================
; ===============================

; Return the configured path to personal_hotstrings.toml.
PersonalTomlPath() {
	global ScriptInformation
	if IsSet(ScriptInformation) and ScriptInformation.Has("PersonalTomlPath") {
		return ScriptInformation["PersonalTomlPath"]
	}
	return A_ScriptDir . "\..\hotstrings\personal_hotstrings.toml"
}

; Return the configured path to personal_info.toml.
PersonalInfoTomlPath() {
	global ScriptInformation
	if IsSet(ScriptInformation) and ScriptInformation.Has("PersonalInfoTomlPath") {
		return ScriptInformation["PersonalInfoTomlPath"]
	}
	return A_ScriptDir . "\..\hotstrings\personal_info.toml"
}





; ==========================================
; ==========================================
; ======= 2/ TOML read / write layer =======
; ==========================================
; ==========================================

; Escape a value for inclusion inside a TOML double-quoted string. Newlines
; and tabs are normalised to {Enter} and {Tab} tokens (rather than the TOML
; escape sequences \n / \t) so that the saved file uses a single canonical
; representation matching what NormaliseOutput emits and what the runtime
; Send treats as a key press. This guarantees the on-disk format never
; mixes raw \n with {Enter} for the same kind of payload.
EscapeTomlValue(s) {
	s := StrReplace(s, "`r`n", "{Enter}")
	s := StrReplace(s, "`r", "{Enter}")
	s := StrReplace(s, "`n", "{Enter}")
	s := StrReplace(s, "`t", "{Tab}")
	return TOML_EscapeBasicStringContents(s)
}

; Mirrors HS normalise_output: bare CRLF/LF become {Enter}, bare tabs become
; {Tab}, and {alias} tokens are canonicalised to their proper AHK {Token}
; form. Keeping newline/tab handling here as well as in EscapeTomlValue means
; outputs read from any source (textarea, legacy TOML, paste) end up with the
; same tokenised representation before serialisation. A template output
; (Template true) keeps its own lowercase tokens ({enter}, {tab}, {key:left}):
; renaming {enter} to the command {Enter} would make it an unknown template
; variable, refused at load and in the editor (packages/features/hotstrings/docs/hotstring-templates.md).
NormaliseOutput(s, Template := false) {
	if Template {
		s := StrReplace(s, "`r`n", "{enter}")
		s := StrReplace(s, "`r", "{enter}")
		s := StrReplace(s, "`n", "{enter}")
		return StrReplace(s, "`t", "{tab}")
	}
	s := StrReplace(s, "`r`n", "{Enter}")
	s := StrReplace(s, "`r", "{Enter}")
	s := StrReplace(s, "`n", "{Enter}")
	s := StrReplace(s, "`t", "{Tab}")

	Aliases := Map(
		"esc", "Escape", "escape", "Escape",
		"bs", "BackSpace", "backspace", "BackSpace",
		"del", "Delete", "delete", "Delete",
		"return", "Enter", "enter", "Enter",
		"left", "Left", "right", "Right",
		"up", "Up", "down", "Down",
		"home", "Home", "end", "End",
		"tab", "Tab", "pgup", "PgUp",
		"pgdn", "PgDn", "ins", "Insert",
		"insert", "Insert", "space", "Space",
	)

	Result := ""
	i := 1
	n := StrLen(s)
	while i <= n {
		c := SubStr(s, i, 1)
		if (c == "{") {
			; Find closing brace
			j := InStr(s, "}", , i + 1)
			if j {
				Inner := SubStr(s, i + 1, j - i - 1)
				Lower := StrLower(Inner)
				if Aliases.Has(Lower) {
					Result .= "{" . Aliases[Lower] . "}"
				} else {
					; Unknown brace groups can be prose or code, so preserve them exactly.
					Result .= "{" . Inner . "}"
				}
				i := j + 1
				continue
			}
		}
		Result .= c
		i++
	}
	return Result
}

global _ReadPersonalTomlCache := false
global _PersonalTomlReadGeneration := 0

; Validate the full-model ordering contract and return one stable key for every
; extant section. Duplicate order tokens are benign input corruption and collapse
; to their first occurrence; missing order tokens are appended so serialization
; can never silently omit a section that is still present in the model.
_PersonalTomlCanonicalSectionOrder(Data, &Detail) {
	Detail := ""
	if !(Data is Map) {
		Detail := "candidate data is not a Map"
		return false
	}
	if !Data.Has("sections") or !(Data["sections"] is Map) {
		Detail := "candidate sections is not a Map"
		return false
	}
	if !Data.Has("sections_order") or !(Data["sections_order"] is Array) {
		Detail := "candidate sections_order is not an Array"
		return false
	}

	Sections := Data["sections"]
	SectionKeys := Map()
	for SectionKey, SectionData in Sections {
		if !(SectionKey is String)
				or !RegExMatch(SectionKey, "^[a-z0-9_]+$") {
			Detail := "candidate sections contains an invalid identifier; "
				. "expected lowercase letters, digits, and underscores"
			return false
		}
		if !(SectionData is Map) {
			Detail := "candidate section '" . SectionKey . "' is not a Map"
			return false
		}
		CanonicalName := StrLower(Trim(SectionKey))
		if SectionKeys.Has(CanonicalName) {
			Detail := "candidate sections contains case-equivalent keys for '"
				. CanonicalName . "'"
			return false
		}
		SectionKeys[CanonicalName] := SectionKey
	}

	Order := []
	Seen := Map()
	for CandidateName in Data["sections_order"] {
		if !(CandidateName is String) or (Trim(CandidateName) == "") {
			Detail := "candidate sections_order contains a non-string or empty name"
			return false
		}
		CanonicalName := StrLower(Trim(CandidateName))
		if !SectionKeys.Has(CanonicalName) {
			Detail := "candidate sections_order references missing section '"
				. CandidateName . "'"
			return false
		}
		if Seen.Has(CanonicalName)
			continue
		Seen[CanonicalName] := true
		Order.Push(SectionKeys[CanonicalName])
	}
	for CanonicalName, SectionKey in SectionKeys {
		if Seen.Has(CanonicalName)
			continue
		Seen[CanonicalName] := true
		Order.Push(SectionKey)
	}
	return Order
}

; Parse personal_hotstrings.toml into a structured object:
;   .sections_order  — Array of section names in meta order (or file order if no meta)
;   .sections        — Map(name → {description, entries[]})
;   .meta_description — string
; A single classified image drives both the displayed model and save consent.
_PersonalTomlReadOpeningImage(FilePath) {
	Image := Map("admitted", false, "path", FilePath, "present", false, "content", "")
	if !(FilePath is String) || FilePath == ""
		return Image
	try {
		if !FSStrictExists(FilePath) {
			Image["admitted"] := true
			return Image
		}
		Content := FSReadUtf8Exact(FilePath)
		if !(Content is String)
			return Image
		Image["present"] := true
		Image["content"] := Content
		Image["admitted"] := true
	} catch {
		return Image
	}
	return Image
}

; Only the actual UI owner (the WebView editor) supplies session authority. No
; arbitrary callback or physical read runs here, including at the final short
; Critical boundary.
_PersonalTomlOpeningSessionIdentity(Source) {
	global _HsEdWeb_OpeningSource, _HsEdWeb_SessionEpoch, _HsEdWeb_Gui
	if !(Source is Map) || !(Source.Get("admitted", false) is Integer)
		|| Source.Get("admitted", false) != 1
		return false
	Window := Source.Get("window", 0)
	Epoch := Source.Get("epoch", 0)
	Kind := Source.Get("kind", "")
	if !(Window is Gui) || !(Epoch is Integer) || Epoch < 1 || !(Kind is String)
		return false
	if Kind == "webview" {
		return IsSet(_HsEdWeb_OpeningSource) && _HsEdWeb_OpeningSource is Map
			&& ObjPtr(_HsEdWeb_OpeningSource) == ObjPtr(Source)
			&& IsSet(_HsEdWeb_SessionEpoch) && Epoch == _HsEdWeb_SessionEpoch
			&& IsSet(_HsEdWeb_Gui) && _HsEdWeb_Gui is Gui
			&& ObjPtr(_HsEdWeb_Gui) == ObjPtr(Window)
	}
	return false
}

_PersonalTomlOpeningSessionCurrent(Source) {
	if !_PersonalTomlOpeningSessionIdentity(Source)
		return false
	; Native script completion is an existing logical receipt, not proof of
	; application rendering. Refused/unsettled init submission grants no save.
	return Source.Get("ready", false) is Integer && Source.Get("ready", false) == 1
}

_PersonalTomlOpeningAuthority(Source, FilePath, OwnerToken) {
	if !_PersonalTomlOpeningSessionCurrent(Source)
		return false
	SourcePath := Source.Get("path", "")
	if !(SourcePath is String) || SourcePath == ""
		return false
	return _PersonalTomlWriteLeaseOwns(OwnerToken, FilePath)
		&& _ConfigWriteLeaseKey(SourcePath) == _ConfigWriteLeaseKey(FilePath)
		&& _ConfigWriteLeaseKey(PersonalTomlPath()) == _ConfigWriteLeaseKey(FilePath)
}

_PersonalTomlOpeningImageMatches(Source, FilePath, OwnerToken) {
	if !_PersonalTomlOpeningAuthority(Source, FilePath, OwnerToken)
		return false
	Expected := Source.Get("content", 0)
	Present := Source.Get("present", -1)
	if !(Expected is String) || !(Present is Integer) || (Present != 0 && Present != 1)
		return false
	; This native read may yield. It stays outside Critical and is followed by
	; another pure lease/session/path check before the existing atomic replace.
	Observed := _PersonalTomlReadOpeningImage(FilePath)
	return Observed["admitted"] == true && Observed["present"] == Present
		&& (Observed["content"] == Expected)
}

; A writer can invalidate false back to false while a parse is interrupted.
; Compare an admission generation, never only the cache's current value.
_PersonalTomlReadCurrent(Generation, FilePath) {
	global _PersonalTomlReadGeneration
	CurrentPath := PersonalTomlPath()
	return Generation == _PersonalTomlReadGeneration && FilePath is String
		&& CurrentPath is String && _ConfigWriteLeaseKey(FilePath) == _ConfigWriteLeaseKey(CurrentPath)
}

ReadPersonalToml(Refresh := false, OpeningSource := 0, ExactContent := unset) {
	global _ReadPersonalTomlCache, _PersonalTomlReadGeneration
	PreviousCritical := Critical("On")
	try {
		if (!IsSet(ExactContent) && !Refresh && !(OpeningSource is Map) && _ReadPersonalTomlCache != false)
			return _ReadPersonalTomlCache
	} finally Critical(PreviousCritical)
	InheritedCritical := A_IsCritical
	if InheritedCritical && !IsSet(ExactContent) {
		Critical("Off")
		try return ReadPersonalToml(Refresh, OpeningSource, ExactContent?)
		finally Critical(InheritedCritical)
	}
	PreviousCritical := Critical("On")
	try {
		FilePath := PersonalTomlPath()
		; Detached semantic projections used by the writer do not own the live
		; cache. Genuine reads and writer invalidations each revoke older parses.
		ReadGeneration := IsSet(ExactContent) ? 0 : ++_PersonalTomlReadGeneration
	} finally Critical(PreviousCritical)
	Result := Map(
		"sections_order", [],
		"sections", Map(),
		"meta_description", t("editor.hotstrings.meta_desc"),
	)
	Capturing := !IsSet(ExactContent) && OpeningSource is Map
	Image := Capturing ? _PersonalTomlReadOpeningImage(FilePath) : 0
	global _TomlUnreadableFiles
	if Capturing {
		OpeningSource.Clear()
		for Key, Value in Image
			OpeningSource[Key] := Value
		if !Image["admitted"] {
			PreviousCritical := Critical("On")
			try {
				if _PersonalTomlReadCurrent(ReadGeneration, FilePath)
					_TomlUnreadableFiles[FilePath] := true
			} finally Critical(PreviousCritical)
			return Result
		}
	}
	if !IsSet(ExactContent) && (Capturing ? !Image["present"] : !FileExist(FilePath)) {
		PreviousCritical := Critical("On")
		try {
			if _PersonalTomlReadCurrent(ReadGeneration, FilePath) {
				if Capturing && _TomlUnreadableFiles.Has(FilePath)
					_TomlUnreadableFiles.Delete(FilePath)
				_ReadPersonalTomlCache := Result
			}
		} finally Critical(PreviousCritical)
		return Result
	}

	Q := Chr(34)
	EntryPattern :=
		'i)^' . Q . '([^' . Q . '\\]*(?:\\.[^' . Q . '\\]*)*)' . Q
		. '\s*=\s*\{\s*output\s*=\s*' . Q . '([^' . Q . '\\]*(?:\\.[^' . Q . '\\]*)*)' . Q
		. '\s*,\s*is_word\s*=\s*(true|false)\s*,\s*auto_expand\s*=\s*(true|false)'
		. '\s*,\s*is_case_sensitive\s*=\s*(true|false)\s*,\s*final_result\s*=\s*(true|false)'
		. '(?:\s*,\s*is_case_sensitive_strict\s*=\s*(true|false))?'
		. '(?:\s*,\s*priority\s*=\s*([0-9]+))?\s*\}'

	; Guarded. An unguarded FileRead here threw out of the boot loader (personal
	; hotstrings simply vanished for the session) and out of the menu handlers
	; that call this at click time. Worse, the empty Result it would otherwise
	; produce is indistinguishable from a user with no personal hotstrings — and
	; WritePersonalToml serializes from exactly that shape, so a transient lock
	; could be turned into permanent deletion by the next edit.
	;
	; The unreadable-file sentinel is the same one the config readers use, so the
	; writer can ask rather than guess.
	Raw := ""
	global _TomlUnreadableFiles
	try {
		Raw := IsSet(ExactContent) ? ExactContent : Capturing ? Image["content"] : FileRead(FilePath, "UTF-8")
		; Preserve BOM bytes in consent; ordinary FileRead omitted it for parsing.
		if (Capturing || IsSet(ExactContent)) && SubStr(Raw, 1, 1) == Chr(0xFEFF)
			Raw := SubStr(Raw, 2)
	} catch as Err {
		if !IsSet(ExactContent) {
			PreviousCritical := Critical("On")
			try {
				if _PersonalTomlReadCurrent(ReadGeneration, FilePath)
					_TomlUnreadableFiles[FilePath] := true
			} finally Critical(PreviousCritical)
		}
		try LoggerError("PersonalToml", "Cannot read '{1}': {2}. No personal hotstrings are loaded this session, and writes to this file are blocked so the empty result cannot replace its contents.", FilePath, Err.Message)
		return Result
	}
	; Lower the latch the catch above raises. It is keyed by PATH in a
	; process-wide Map, and the only other code that clears it is ReadTomlFile —
	; which is never reached for this path when every personal section is
	; disabled. So one transient boot lock blocked EVERY personal-hotstrings save
	; for the rest of the session, even though this very reader had since
	; succeeded and _ReadPersonalTomlCache held the user's real model. The reader
	; that raises the latch has to be the reader that lowers it.
	if !IsSet(ExactContent) {
		PreviousCritical := Critical("On")
		try {
			if _PersonalTomlReadCurrent(ReadGeneration, FilePath)
				&& IsSet(_TomlUnreadableFiles) && _TomlUnreadableFiles.Has(FilePath)
				_TomlUnreadableFiles.Delete(FilePath)
		} finally Critical(PreviousCritical)
	}
	; Normalise to LF so every line ends cleanly — eliminates CRLF anchor bugs
	FileContent := StrReplace(Raw, "`r`n", "`n")
	FileContent := StrReplace(FileContent, "`r", "`n")

	; ── Extract sections_order directly from raw content ──
	MetaOrder := []
	MetaDescriptions := Map()

	if RegExMatch(FileContent, "m)^sections_order\s*=\s*\[([^\]]+)\]", &OM) {
		for Token in StrSplit(OM[1], ",") {
			Token := Trim(Token, " `t`n" . Q)
			if (Token != "") {
				MetaOrder.Push(StrLower(Token))
			}
		}
	}

	if RegExMatch(FileContent, "m)^description\s*=\s*" . Q . "([^" . Q . "]*)" . Q, &DM) {
		Result["meta_description"] := DM[1]
	}

	; ── Extract [_meta.sections] descriptions via multiline scan ──
	; Locate the [_meta.sections] block and read until next [ header
	if RegExMatch(FileContent, "m)^\[_meta\.sections\]\n((?:(?!\[).+\n?)*)", &MS) {
		DescBlock := MS[1]
		Pos := 1
		KPat := "m)^([A-Za-z0-9_]+)\s*=\s*" . Q . "((?:[^" . Q . "\\]|\\.)*)" . Q
		while RegExMatch(DescBlock, KPat, &KM, Pos) {
			MetaDescriptions[StrLower(KM[1])] := UnescapeTomlString(KM[2])
			Pos := KM.Pos + KM.Len
		}
	}

	; The semantic metadata owner also carries nested section descriptions and
	; quoted keys. Reading only the legacy flat block would display a fallback
	; and overwrite the untouched description on the next editor save.
	try {
		TypedDocument := TOML_ParseDocument(FileContent)
		TypedMeta := TypedDocument.Get("_meta", 0)
		if TypedMeta is Map {
			TypedOrder := TypedMeta.Get("sections_order", 0)
			if TypedOrder is Array {
				MetaOrder := []
				for Name in TypedOrder {
					if Name is String
						MetaOrder.Push(StrLower(Name))
				}
			}
			if TypedMeta.Get("description", 0) is String
				Result["meta_description"] := TypedMeta["description"]
			TypedDescriptions := TypedMeta.Get("sections", 0)
			if TypedDescriptions is Map {
				for Name, Description in TypedDescriptions {
					if Description is String
						MetaDescriptions[StrLower(Name)] := Description
					else if Description is Map && Description.Get("description", 0) is String
						MetaDescriptions[StrLower(Name)] := Description["description"]
				}
			}
		}
	} catch as Err {
		if !IsSet(ExactContent)
			try LoggerWarn("PersonalToml", "Metadata source in '{1}' is not admitted: {2}. Editor publication will refuse malformed source.",
				FilePath, Err.Message)
	}

	; ── Single pass: collect [[section]] entries ──
	CurrentSection := ""
	LineIndex := 0
	FileSectionOrder := []

	loop parse, FileContent, "`n" {
		LineIndex++
		Line := Trim(A_LoopField, " `t")
		if (Line == "" or SubStr(Line, 1, 1) == "#") {
			continue
		}
		; [[section]] header: inline comments are outside the displayed name.
		HeaderLine := TOML_StripInlineComment(Line)
		if (SubStr(HeaderLine, 1, 2) == "[[" and SubStr(HeaderLine, -2) == "]]") {
			CurrentSection := StrLower(SubStr(HeaderLine, 3, StrLen(HeaderLine) - 4))
			if !Result["sections"].Has(CurrentSection) {
				FileSectionOrder.Push(CurrentSection)
				Result["sections"][CurrentSection] := Map(
					"description", MetaDescriptions.Has(CurrentSection)
						? MetaDescriptions[CurrentSection]
						: CurrentSection,
					"entries", [],
					"line_start", LineIndex,
				)
			}
			continue
		}
		; [simple] header — reset section context
		if (SubStr(Line, 1, 1) == "[") {
			CurrentSection := ""
			continue
		}
		if (CurrentSection == "") {
			continue
		}
		if !RegExMatch(Line, EntryPattern, &EM) {
			TypedEntry := _PersonalTomlTypedEntry(Line, LineIndex)
			if TypedEntry is Map
				Result["sections"][CurrentSection]["entries"].Push(TypedEntry)
			continue
		}
		Entry := Map(
			"trigger", UnescapeTomlString(EM[1]),
			"output", UnescapeTomlString(EM[2]),
			"is_word", (EM[3] == "true"),
			"auto_expand", (EM[4] == "true"),
			"is_case_sensitive", (EM[5] == "true"),
			"final_result", (EM[6] == "true"),
			"is_case_sensitive_strict", (EM[7] == "true"),
			; Empty string means "inherit the source default" (no per-entry key)
			"priority", _ParseEntryPriority(Line, ""),
			"line_index", LineIndex,
		)
		Result["sections"][CurrentSection]["entries"].Push(Entry)
	}

	; ── Build final sections_order: meta order first, then unlisted sections ──
	Seen := Map()
	for _, SecName in MetaOrder {
		if Result["sections"].Has(SecName) and !Seen.Has(SecName) {
			Result["sections_order"].Push(SecName)
			Seen[SecName] := true
		}
	}
	for _, SecName in FileSectionOrder {
		if !Seen.Has(SecName) {
			Result["sections_order"].Push(SecName)
			Seen[SecName] := true
		}
	}
	if !IsSet(ExactContent) {
		PreviousCritical := Critical("On")
		try {
			if _PersonalTomlReadCurrent(ReadGeneration, FilePath)
				_ReadPersonalTomlCache := Result
		} finally Critical(PreviousCritical)
	}
	return Result
}

_PersonalTomlCleanupStage(StagePath, DeleteFn := 0, WarnFn := 0) {
	Deleted := false
	Detail := "delete adapter returned false"
	try {
		if HasMethod(DeleteFn, "Call")
			Deleted := DeleteFn.Call(StagePath) ? true : false
		else
			Deleted := FSDelete(StagePath)
	} catch as Err {
		Detail := Err.Message
	}
	if Deleted
		return true
	try {
		if HasMethod(WarnFn, "Call")
			WarnFn.Call(StagePath, Detail)
		else
			LoggerWarn("PersonalToml",
				"Could not clean unpublished staging file '{1}': {2}",
				StagePath, Detail)
	} catch as WarnErr {
		try LoggerWarn("PersonalToml",
			"Could not report staging residue for '{1}': {2}",
			StagePath, WarnErr.Message)
	}
	return false
}

_PersonalTomlInvalidateCaches(FilePath) {
	global _ReadPersonalTomlCache, _HS_GrandTotalCache, _PersonalTomlReadGeneration, _HS_GrandTotalReadOwner
	PreviousCritical := Critical("On")
	try {
		; Revoke older parses in the same RAM span as invalidation, including
		; the false-to-false case before and after a completed durable rewrite.
		_PersonalTomlReadGeneration += 1
		_ReadPersonalTomlCache := false
		if IsSet(_HS_GrandTotalReadOwner)
			_HS_GrandTotalReadOwner := 0
		_HS_GrandTotalCache := -1
	} finally Critical(PreviousCritical)
	; This also evicts the raw-content _TomlFileCache, group config, section
	; counts and resolve memo shared by the engine and prefix watcher.
	try _ParseTomlGroupConfig_InvalidatePath(FilePath)
}

; Personal TOML used to own a private path-only lease. That serialized its two
; editors with each other, but it remained invisible to a process-wide terminal
; transition: a paths relocation or Reload could close admission for config.toml
; while this sibling writer still entered the directory being abandoned. Keep
; the compatibility names used by the editor tests, but make the shared config
; lease the sole owner registry for every durable configuration store.
_PersonalTomlWriteLeaseTryAcquire(FilePath, Kind := "writer") {
	return _ConfigWriteLeaseTryAcquire(FilePath, "personal-toml-" . Kind)
}

_PersonalTomlWriteLeaseRelease(Token) {
	return _ConfigWriteLeaseRelease(Token)
}

_PersonalTomlWriteLeaseOwns(Token, FilePath := unset) {
	if IsSet(FilePath)
		return _ConfigWriteLeaseOwns(Token, FilePath)
	return _ConfigWriteLeaseOwns(Token)
}

; This callback is invoked by _PersonalTomlWriteAtomic after the complete stage
; exists, in a short memory-only Critical span before the atomic rename. The
; exact owner remains held; the original native producer resamples its pure
; revocable facts within its own guarded final rename span.
_PersonalTomlAuthorizeOwnedWrite(OwnerToken, FilePath, AuthorizeFn := 0) {
	if !_PersonalTomlWriteLeaseOwns(OwnerToken, FilePath)
		return false
	if !HasMethod(AuthorizeFn, "Call")
		return true
	Result := AuthorizeFn.Call()
	if !(Result is Integer) || Result == 0
		return false
	; A yielding/injected guard may have invalidated its own owner. Never let an
	; authorization sampled before that callback authorize a stale replacement.
	return _PersonalTomlWriteLeaseOwns(OwnerToken, FilePath)
}

_PersonalTomlOverrideFields() {
	static Fields := ["delay", "color", "priority", "show_tooltip"]
	return Fields
}

; The hotstring configuration window owns these [_meta] override fields, while
; the personal editor owns descriptions, order and entries. A full editor save
; must carry the sibling writer's fields forward rather than silently deleting
; them. Keep their TOML literals raw so booleans, numbers and escaped colors
; round-trip without inventing a second serializer.
_PersonalTomlCaptureOverrides(FilePath, OpeningSource := 0) {
	Captured := Map(
		"ok", true,
		"detail", "",
		"file", Map(),
		"sections", Map()
	)
	if OpeningSource is Map {
		if !OpeningSource["present"]
			return Captured
		Raw := OpeningSource["content"]
		if SubStr(Raw, 1, 1) == Chr(0xFEFF)
			Raw := SubStr(Raw, 2)
	} else {
		if !FileExist(FilePath)
			return Captured
		try Raw := FileRead(FilePath, "UTF-8")
		catch as Err {
			Captured["ok"] := false
			Captured["detail"] := Err.Message
			return Captured
		}
	}
	; Existing parser below consumes the same admitted image for UI saves.
	; Ordinary non-UI callers retain the original fresh metadata reader.

	Known := Map()
	for Field in _PersonalTomlOverrideFields()
		Known[Field] := true
	Scope := 0
	Normalized := StrReplace(StrReplace(Raw, "`r`n", "`n"), "`r", "`n")
	loop parse, Normalized, "`n" {
		Line := Trim(A_LoopField, " `t")
		if (Line == "[_meta]") {
			Scope := Captured["file"]
			continue
		}
		if RegExMatch(Line, "i)^\[_meta\.sections\.([a-z0-9_]+)\]$", &Header) {
			SectionName := StrLower(Header[1])
			if !Captured["sections"].Has(SectionName)
				Captured["sections"][SectionName] := Map()
			Scope := Captured["sections"][SectionName]
			continue
		}
		if (SubStr(Line, 1, 1) == "[") {
			Scope := 0
			continue
		}
		if !(Scope is Map)
			continue
		if RegExMatch(Line, "i)^(delay|color|priority|show_tooltip)\s*=\s*(.+?)\s*$", &FieldMatch) {
			Field := StrLower(FieldMatch[1])
			if Known.Has(Field)
				Scope[Field] := Trim(FieldMatch[2])
		}
	}
	return Captured
}

_PersonalTomlAppendOverrides(Lines, Overrides) {
	if !(Overrides is Map)
		return 0
	Added := 0
	for Field in _PersonalTomlOverrideFields() {
		if !Overrides.Has(Field)
			continue
		Lines.Push(Field . " = " . Overrides[Field])
		Added += 1
	}
	return Added
}

; Pure final admission for the personal-hotstring native rename. Earlier source
; reads and arbitrary authorization callbacks stay outside the native span.
; A missing owner is retained only for the existing direct atomic-helper API.
_PersonalTomlNativeAdmission(FilePath, OwnerToken := 0, OpeningSource := 0,
		PreservationSource := 0, PersonalInfoSource := 0) {
	if OwnerToken is Object {
		if !_PersonalTomlWriteLeaseOwns(OwnerToken, FilePath)
			return false
	} else if !((OwnerToken is Integer) && OwnerToken == 0)
		return false
	if !((OpeningSource is Integer) && OpeningSource == 0) {
		if !_PersonalTomlOpeningAuthority(OpeningSource, FilePath, OwnerToken)
			return false
	}
	if PreservationSource is Map {
		Configured := PersonalTomlPath()
		if !(Configured is String) || _ConfigWriteLeaseKey(Configured) != _ConfigWriteLeaseKey(FilePath)
			return false
	}
	if PersonalInfoSource is Map
		return _PersonalInfoWriteSourceCurrent(PersonalInfoSource, OwnerToken, FilePath)
	return true
}

_PersonalTomlCreateHeldStage(State, Folder, Name, Attributes) {
	State.handle := _FSCreateHeldStage(Folder, Name, Attributes)
	return State.handle
}

; Read the exact held stage and original target before the final memory-only
; native admission. Arbitrary authorization/cutpoints never run in that span.
_PersonalTomlHeldPreflight(Stage, FilePath, PhysicalPath, Content, AuthorizeFn,
		OpeningSource, OwnerToken, PreservationSource, BeforeNativeFn, PersonalInfoSource) {
	_FSRewind(Stage.handle)
	Readback := _FSReadUtf8ExactHandle(Stage.handle, 0, false)
	if !(Readback is String) || StrLen(Readback) != StrLen(Content)
		return false
	Bytes := StrLen(Content) * 2
	if Bytes && DllCall("ntdll\RtlCompareMemory", "Ptr", StrPtr(Readback),
			"Ptr", StrPtr(Content), "UPtr", Bytes, "UPtr") != Bytes
		return false
	PreviousCritical := Critical("On")
	try {
		try Authorized := HasMethod(AuthorizeFn, "Call") ? AuthorizeFn.Call() : true
		catch
			Authorized := false
		Authorized := (Authorized is Integer) && Authorized != 0
	} finally Critical(PreviousCritical)
	if !Authorized
		return false
	if !((OpeningSource is Integer) && OpeningSource == 0) {
		SourceMatches := _PersonalTomlOpeningImageMatches(OpeningSource, FilePath, OwnerToken)
		PreviousCritical := Critical("On")
		try SourceMatches := SourceMatches
			&& _PersonalTomlOpeningAuthority(OpeningSource, FilePath, OwnerToken)
		finally Critical(PreviousCritical)
		if !SourceMatches
			return false
	}
	if PreservationSource is Map {
		Observed := _PersonalTomlReadOpeningImage(PhysicalPath)
		SourceMatches := Observed["admitted"] && Observed["present"] == PreservationSource["present"]
			&& (Observed["content"] == PreservationSource["content"])
		PreviousCritical := Critical("On")
		try SourceMatches := SourceMatches && _PersonalTomlWriteLeaseOwns(OwnerToken, FilePath)
			&& _ConfigWriteLeaseKey(PersonalTomlPath()) == _ConfigWriteLeaseKey(FilePath)
		finally Critical(PreviousCritical)
		if !SourceMatches
			return false
	}
	if PersonalInfoSource is Map {
		Observed := _PersonalInfoReadWriteSource(PhysicalPath)
		if !Observed["admitted"] || PersonalInfoSource["present"] != Observed["present"]
				|| !_PersonalInfoSourceBytesEqual(PersonalInfoSource["bytes"], Observed["bytes"])
			return false
		PreviousCritical := Critical("On")
		try Current := _PersonalInfoWriteSourceCurrent(PersonalInfoSource, OwnerToken, FilePath)
		finally Critical(PreviousCritical)
		if !Current
			return false
	}
	if HasMethod(BeforeNativeFn, "Call")
		BeforeNativeFn.Call()
	else if !((BeforeNativeFn is Integer) && BeforeNativeFn == 0)
		throw TypeError("The internal personal TOML native cutpoint must be callable or zero.")
	return true
}

; Writes a complete same-directory stage, then publishes it with one atomic,
; write-through rename. No failure before that final OS call can alter the
; durable target: even a partial stage write is isolated under a unique name.
_PersonalTomlWriteAtomic(FilePath, Content, WriterFn := 0, ReplaceFn := 0,
		DeleteFn := 0, AuthorizeFn := 0, PublishFn := 0,
		OpeningSource := 0, OwnerToken := 0, PreservationSource := 0, BeforeNativeFn := 0, PersonalInfoSource := 0) {
	static WriteSeq := 0
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		; The process-wide path owner supplies isolation. Do not inherit a caller's
		; Critical state into stale-temp cleanup, staging or arbitrary replacement ports.
		Critical("Off")
		try return _PersonalTomlWriteAtomic(FilePath, Content, WriterFn,
			ReplaceFn, DeleteFn, AuthorizeFn, PublishFn, OpeningSource, OwnerToken, PreservationSource, BeforeNativeFn, PersonalInfoSource)
		finally Critical(InheritedCritical)
	}
	HasPublisher := !((PublishFn is Integer) && PublishFn == 0)
	if HasPublisher && !HasMethod(PublishFn, "Call") {
		try LoggerError("PersonalToml",
			"Refusing to write '{1}': the live-publication callback is not callable.",
			FilePath)
		return false
	}
	LocalSeq := ++WriteSeq
	NativeAdapters := (WriterFn is Integer) && WriterFn == 0
		&& (ReplaceFn is Integer) && ReplaceFn == 0 && (DeleteFn is Integer) && DeleteFn == 0
	if NativeAdapters {
		try PhysicalPath := FSResolveAbsolutePath(FilePath)
		catch as Err {
			try LoggerError("PersonalToml", "Cannot capture the personal publication target: {1}.", Err.Message)
			return false
		}
		_TOML_ReapStaleTemps(PhysicalPath, StaleTempAgeMs())
		Stage := {handle: -1}
		Suffix := "." . A_ScriptHwnd . "-" . LocalSeq . ".tmp"
		Preflight := _PersonalTomlHeldPreflight.Bind(Stage, FilePath, PhysicalPath, Content,
			AuthorizeFn, OpeningSource, OwnerToken, PreservationSource, BeforeNativeFn, PersonalInfoSource)
		ReplaceExisting := PersonalInfoSource is Map ? PersonalInfoSource["present"]
			: PreservationSource is Map ? PreservationSource["present"]
			: OpeningSource is Map ? OpeningSource["present"] : true
		Replaced := FSWriteReplaceOwned(PhysicalPath, Content, Suffix, &StageDetail,
			_PersonalTomlCreateHeldStage.Bind(Stage), Preflight,
			_PersonalTomlNativeAdmission.Bind(FilePath, OwnerToken, OpeningSource, PreservationSource, PersonalInfoSource),
			ReplaceExisting, &Publication)
		if !((Replaced is Integer) && Replaced == 1) {
			if Publication.renamed && !Publication.durable
				return ConfigReportPersistenceFailure("personal hotstring publication", 0,
					"A native replacement occurred without complete durable acknowledgement. "
					. "Verify the current image and reload its opening receipt if stale. " . StageDetail, false)
			try LoggerError("PersonalToml", "Owned personal publication was refused: {1}. No target was replaced.", StageDetail)
			return false
		}
	} else {
		StagePath := FilePath . "." . A_ScriptHwnd . "-" . LocalSeq . ".tmp"
		_TOML_ReapStaleTemps(FilePath, StaleTempAgeMs())
		_PersonalTomlCleanupStage(StagePath, DeleteFn)

		Written := false
		try Written := HasMethod(WriterFn, "Call")
			? WriterFn.Call(StagePath, Content)
			: FSWriteDurable(StagePath, Content)
		catch as Err {
			try LoggerError("PersonalToml",
				"Writing staging file for '{1}' failed: {2}. The previous contents are intact.",
				FilePath, Err.Message)
			_PersonalTomlCleanupStage(StagePath, DeleteFn)
			return false
		}
		Written := (Written is Integer) && Written == 1
		if !Written {
			try LoggerError("PersonalToml",
				"Writing staging file for '{1}' was refused. The previous contents are intact.",
				FilePath)
			_PersonalTomlCleanupStage(StagePath, DeleteFn)
			return false
		}

		Authorized := true
		AuthorizeError := ""
		PreviousCritical := Critical("On")
		try {
			try Authorized := HasMethod(AuthorizeFn, "Call")
				? AuthorizeFn.Call() : true
			catch as Err {
				Authorized := false
				AuthorizeError := Err.Message
			}
			Authorized := (Authorized is Integer) && Authorized != 0
		} finally {
			Critical(PreviousCritical)
		}
		if !Authorized {
			if (AuthorizeError != "") {
				try LoggerError("PersonalToml",
					"Authorization before publishing '{1}' failed: {2}. The previous contents are intact.",
					FilePath, AuthorizeError)
			} else {
				try LoggerError("PersonalToml",
					"Authorization before publishing '{1}' was refused. The previous contents are intact.",
					FilePath)
			}
			_PersonalTomlCleanupStage(StagePath, DeleteFn)
			return false
		}

		if !((OpeningSource is Integer) && OpeningSource == 0) {
			; Arbitrary authorization is complete and its Critical span has ended.
			; Read the exact expected image now, then resample only pure authority.
			SourceMatches := _PersonalTomlOpeningImageMatches(OpeningSource, FilePath, OwnerToken)
			PreviousCritical := Critical("On")
			try SourceMatches := SourceMatches
				&& _PersonalTomlOpeningAuthority(OpeningSource, FilePath, OwnerToken)
			finally Critical(PreviousCritical)
			if !SourceMatches {
				_PersonalTomlCleanupStage(StagePath, DeleteFn)
				return false
			}
		}

		if PreservationSource is Map {
			Observed := _PersonalTomlReadOpeningImage(FilePath)
			SourceMatches := Observed["admitted"] && Observed["present"] == PreservationSource["present"]
				&& (Observed["content"] == PreservationSource["content"])
			PreviousCritical := Critical("On")
			try SourceMatches := SourceMatches && _PersonalTomlWriteLeaseOwns(OwnerToken, FilePath)
				&& _ConfigWriteLeaseKey(PersonalTomlPath()) == _ConfigWriteLeaseKey(FilePath)
			finally Critical(PreviousCritical)
			if !SourceMatches {
				_PersonalTomlCleanupStage(StagePath, DeleteFn)
				return false
			}
		}

		; Arbitrary replacement ports remain interruptible. Only the original native
		; producer consumes pure final admission in its guarded rename span. The
		; optional internal cutpoint models revocation after the earlier checks; it
		; runs outside Critical and is never forwarded to an injected replacement.
		Replaced := false
		ReplaceError := ""
		try {
			if HasMethod(ReplaceFn, "Call")
				Replaced := ReplaceFn.Call(StagePath, FilePath)
			else {
				if HasMethod(BeforeNativeFn, "Call")
					BeforeNativeFn.Call()
				else if !((BeforeNativeFn is Integer) && BeforeNativeFn == 0)
					throw TypeError("The internal personal TOML native cutpoint must be callable or zero.")
				Replaced := FSConfigAtomicMoveReplace(StagePath, FilePath, &NativeError,
					_PersonalTomlNativeAdmission.Bind(FilePath, OwnerToken, OpeningSource, PreservationSource))
			}
		}
		catch as Err {
			Replaced := false
			ReplaceError := Err.Message
		}
		Replaced := (Replaced is Integer) && Replaced == 1
		if !Replaced {
			if (ReplaceError != "") {
				try LoggerError("PersonalToml",
					"Atomic replace of '{1}' failed: {2}. The previous contents are intact.",
					FilePath, ReplaceError)
			} else {
				try LoggerError("PersonalToml",
					"Atomic replace of '{1}' was refused. The previous contents are intact.",
					FilePath)
			}
			_PersonalTomlCleanupStage(StagePath, DeleteFn)
			return false
		}

	}

	; Publish only the already-validated memory projection in a second short
	; Critical span. The durable replacement has completed and ownership remains.
	Published := !HasPublisher
	PublishError := ""
	if HasPublisher {
		PreviousCritical := Critical("On")
		try {
			try Published := PublishFn.Call()
			catch as Err {
				Published := false
				PublishError := Err.Message
			}
			Published := (Published is Integer) && Published == 1
		} finally Critical(PreviousCritical)
	}
	if !Published {
		if (PublishError != "") {
			try LoggerError("PersonalToml",
				"Atomic replacement of '{1}' succeeded, but live publication failed: {2}. Verify the current image and reload if stale.",
				FilePath, PublishError)
		} else {
			try LoggerError("PersonalToml",
				"Atomic replacement of '{1}' succeeded, but live publication was refused. Verify the current image and reload if stale.",
				FilePath)
		}
		return ConfigReportPersistenceFailure("personal TOML live publication", 0,
			"The durable target was replaced, but live publication was not acknowledged. "
			. "Verify the current image and reload if stale.", false)
	}
	if OpeningSource is Map {
		; Advance only after durable and requested live publication acknowledge.
		; Never treat a fresh arbitrary disk image as our own.
		PreviousCritical := Critical("On")
		try {
			OpeningSource["present"] := true
			OpeningSource["content"] := Content
		} finally Critical(PreviousCritical)
	}

	return true
}

; Own the complete read-modify-publish lifetime of a metadata patch. Acquiring
; the path lease after the read still permits a sibling editor to publish in
; between, leaving this transaction to overwrite it from a stale snapshot.
; The durable target is never opened for writing: the candidate goes through
; the same same-directory stage and atomic replacement as a full editor save.
_PersonalTomlCommitPatch(FilePath, BuildFn, ReaderFn := 0, WriterFn := 0,
		ReplaceFn := 0, DeleteFn := 0, AuthorizeFn := 0, BeforeNativeFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _PersonalTomlCommitPatch(FilePath, BuildFn, ReaderFn,
			WriterFn, ReplaceFn, DeleteFn, AuthorizeFn, BeforeNativeFn)
		finally Critical(InheritedCritical)
	}
	if !HasMethod(BuildFn, "Call") {
		try LoggerError("PersonalToml",
			"Refusing to patch '{1}': no candidate builder was provided.", FilePath)
		return false
	}

	OwnerToken := _PersonalTomlWriteLeaseTryAcquire(FilePath, "metadata-patch")
	if !(OwnerToken is Object) {
		try LoggerError("PersonalToml",
			"Refusing to patch '{1}': another personal TOML transaction is already in progress.",
			FilePath)
		return false
	}

	try {
		if !FileExist(FilePath) {
			try LoggerError("PersonalToml",
				"Refusing to patch '{1}': the durable source file does not exist.",
				FilePath)
			return false
		}

		; ReadTomlFile is cached, so eviction must happen after ownership and
		; before the read. Otherwise a prior consumer can make this patch rebuild
		; from bytes that are no longer authoritative on disk.
		_PersonalTomlInvalidateCaches(FilePath)
		try CurrentContent := HasMethod(ReaderFn, "Call")
			? ReaderFn.Call(FilePath) : ReadTomlFile(FilePath)
		catch as Err {
			try LoggerError("PersonalToml",
				"Reading '{1}' for a metadata patch failed: {2}. The previous contents are intact.",
				FilePath, Err.Message)
			return false
		}
		if TOML_UnreadableFile(FilePath) {
			try LoggerError("PersonalToml",
				"Refusing to patch '{1}': its current contents could not be read. The previous contents are intact.",
				FilePath)
			return false
		}
		if !(CurrentContent is String) {
			try LoggerError("PersonalToml",
				"Refusing to patch '{1}': its reader returned a non-string snapshot.",
				FilePath)
			return false
		}

		try CandidateContent := BuildFn.Call(CurrentContent)
		catch as Err {
			try LoggerError("PersonalToml",
				"Building a metadata patch for '{1}' failed: {2}. The previous contents are intact.",
				FilePath, Err.Message)
			return false
		}
		if !(CandidateContent is String) {
			try LoggerError("PersonalToml",
				"Refusing to patch '{1}': its builder returned non-string content.",
				FilePath)
			return false
		}

		return _PersonalTomlWriteAtomic(FilePath, CandidateContent,
			WriterFn, ReplaceFn, DeleteFn,
			_PersonalTomlAuthorizeOwnedWrite.Bind(
				OwnerToken, FilePath, AuthorizeFn), 0, 0, OwnerToken, 0, BeforeNativeFn)
	} finally {
		; A yielded stage writer can repopulate caches from the old durable
		; target. Invalidate again after every terminal outcome before ownership
		; is released, so no sibling inherits that stale snapshot.
		_PersonalTomlInvalidateCaches(FilePath)
		_PersonalTomlWriteLeaseRelease(OwnerToken)
	}
}

; Serialise the full TOML structure back to disk.
; Writes [_meta], [_meta.sections], then all [[section]] blocks.
_PersonalTomlPrioritiesAreValid(Data, CanonicalOrder, &Detail) {
	Detail := ""
	for SectionName in CanonicalOrder {
		Section := Data["sections"][SectionName]
		for EntryIndex, Entry in Section["entries"] {
			if !Entry.Has("priority") || Entry["priority"] == ""
				continue
			if HotstringsTryPriority(Entry["priority"], &Priority)
				continue
			Detail := "section '" . SectionName . "' entry " . EntryIndex
				. " has a priority outside the integer 0..100 domain"
			return false
		}
	}
	return true
}

_PersonalTomlModelFieldsAreValid(Data, CanonicalOrder, &Detail) {
	Detail := ""
	if Data.Has("meta_description")
			and !(Data["meta_description"] is String) {
		Detail := "candidate meta_description is not a String"
		return false
	}
	BooleanFields := ["is_word", "auto_expand", "is_case_sensitive",
		"final_result"]
	for SectionName in CanonicalOrder {
		Section := Data["sections"][SectionName]
		if !Section.Has("description")
				or !(Section["description"] is String) {
			Detail := "section '" . SectionName
				. "' has a missing or non-string description"
			return false
		}
		if !Section.Has("entries") || !(Section["entries"] is Array) {
			Detail := "section '" . SectionName . "' entries is not an Array"
			return false
		}
		for EntryIndex, Entry in Section["entries"] {
			if !(Entry is Map) {
				Detail := "section '" . SectionName . "' entry " . EntryIndex
					. " is not a Map"
				return false
			}
			for Field in ["trigger", "output"] {
				if !Entry.Has(Field) || !(Entry[Field] is String) {
					Detail := "section '" . SectionName . "' entry "
						. EntryIndex . " has a missing or non-string " . Field
					return false
				}
			}
			for Field in BooleanFields {
				if !Entry.Has(Field) || !(Entry[Field] is Integer)
						or (Entry[Field] != 0 && Entry[Field] != 1) {
					Detail := "section '" . SectionName . "' entry "
						. EntryIndex . " has a non-Boolean " . Field
					return false
				}
			}
			if Entry.Has("template")
					and (!(Entry["template"] is Integer)
						or (Entry["template"] != 0 && Entry["template"] != 1)) {
				Detail := "section '" . SectionName . "' entry " . EntryIndex
					. " has a non-Boolean template"
				return false
			}
			if Entry.Has("enabled")
					and (!(Entry["enabled"] is Integer)
						or (Entry["enabled"] != 0 && Entry["enabled"] != 1)) {
				Detail := "section '" . SectionName . "' entry " . EntryIndex
					. " has a non-Boolean enabled"
				return false
			}
			if !HsTplResultsSaveable(Entry) {
				Detail := "invalid-personal-row: section '" . SectionName . "' entry " . EntryIndex
					. " has results that are not a list of texts"
				return false
			}
			if Entry.Has("is_case_sensitive_strict")
					and (!(Entry["is_case_sensitive_strict"] is Integer)
						or (Entry["is_case_sensitive_strict"] != 0
							&& Entry["is_case_sensitive_strict"] != 1)) {
				Detail := "section '" . SectionName . "' entry " . EntryIndex
					. " has a non-Boolean is_case_sensitive_strict"
				return false
			}
			HS_EntryActionFields(Entry, &ActionRefusal)
			if ActionRefusal != "" {
				; The code the shared personal model refuses the row with.
				Detail := "invalid-personal-row: section '" . SectionName . "' entry " . EntryIndex
					. " has refused action fields (" . ActionRefusal . ")"
				return false
			}
		}
	}
	return true
}

WritePersonalToml(Data, WriterFn := 0, ReplaceFn := 0, DeleteFn := 0,
		AuthorizeFn := 0, ExistingOwner := 0, OpeningSource := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return WritePersonalToml(Data, WriterFn, ReplaceFn, DeleteFn,
			AuthorizeFn, ExistingOwner, OpeningSource)
		finally Critical(InheritedCritical)
	}
	FilePath := PersonalTomlPath()
	BorrowedOwner := ExistingOwner is Object
	if BorrowedOwner {
		if !_PersonalTomlWriteLeaseOwns(ExistingOwner, FilePath) {
			try LoggerError("PersonalToml",
				"Refusing to write '{1}' through a stale logical owner.", FilePath)
			return false
		}
		OwnerToken := ExistingOwner
	} else {
		OwnerToken := _PersonalTomlWriteLeaseTryAcquire(FilePath, "writer")
	}
	if !(OwnerToken is Object) {
		try LoggerError("PersonalToml",
			"Refusing to write '{1}': another personal TOML transaction is already in progress.",
			FilePath)
		return false
	}
	try {
	CanonicalDetail := ""
	CanonicalOrder := _PersonalTomlCanonicalSectionOrder(Data, &CanonicalDetail)
	if !(CanonicalOrder is Array) {
		try LoggerError("PersonalToml",
			"Refusing to write '{1}': {2}.", FilePath, CanonicalDetail)
		return false
	}
	if !_PersonalTomlModelFieldsAreValid(Data, CanonicalOrder, &FieldDetail) {
		try LoggerError("PersonalToml",
			"Refusing to write '{1}': {2}.", FilePath, FieldDetail)
		return false
	}
	if !_PersonalTomlPrioritiesAreValid(Data, CanonicalOrder, &PriorityDetail) {
		try LoggerError("PersonalToml",
			"Refusing to write '{1}': {2}.", FilePath, PriorityDetail)
		return false
	}
	; Refuse while the file is flagged unreadable. Data is built from what
	; ReadPersonalToml returned, and a failed read returns an EMPTY model that
	; looks exactly like "this user has no personal hotstrings" — serializing it
	; would replace the whole file with an empty one. The flag is cleared by any
	; successful read of the same path, so this unblocks itself as soon as the
	; transient lock clears and something re-reads.
	if (IsSet(_TomlUnreadableFiles) && _TomlUnreadableFiles.Has(FilePath)) {
		try LoggerError("PersonalToml", "Refusing to write '{1}': it could not be read, so the model in memory is empty rather than the user's hotstrings. Reopen the editor once the file is readable.", FilePath)
		return false
	}
	if !((OpeningSource is Integer) && OpeningSource == 0) {
		if !_PersonalTomlOpeningImageMatches(OpeningSource, FilePath, OwnerToken)
			return false
	}
	PreservationSource := OpeningSource is Map ? OpeningSource : _PersonalTomlReadOpeningImage(FilePath)
	if !PreservationSource.Get("admitted", false)
		return false
	PreservedOverrides := _PersonalTomlCaptureOverrides(FilePath, OpeningSource)
	if !PreservedOverrides["ok"] {
		try LoggerError("PersonalToml",
			"Refusing to write '{1}': its metadata overrides could not be read ({2}). The previous contents are intact.",
			FilePath, PreservedOverrides["detail"])
		return false
	}
	_PersonalTomlInvalidateCaches(FilePath)
	; The helper above evicts this module's editor-model cache. The engine
	; loader (LoadHotstringsSection) and the prefix-watcher read personal hotstrings
	; through the raw-content _TomlFileCache, which they do NOT touch. Without this
	; eviction the next live rebuild (any tray hotstring toggle -> RebuildHotstringsLive)
	; re-reads the STALE boot-time file content and silently reverts the edit just
	; saved to disk. Drop the reader-shared caches (raw content, group config, section
	; counts, resolve memo) too so the on-disk truth wins on the next read.
	try Content := _PersonalTomlPreserveModel(PreservationSource["content"], Data, CanonicalOrder)
	catch as Err {
		try LoggerError("PersonalToml", "Refusing to replace '{1}': {2}. Foreign source data remain intact.",
			FilePath, Err.Message)
		return false
	}

	return _PersonalTomlWriteAtomic(FilePath, Content,
		WriterFn, ReplaceFn, DeleteFn,
		_PersonalTomlAuthorizeOwnedWrite.Bind(
			OwnerToken, FilePath, AuthorizeFn), 0, OpeningSource, OwnerToken, PreservationSource)
	} finally {
		; A read can interrupt the O(entries) serialization/staging window and
		; repopulate every cache from the OLD durable target. Evict again after
		; the terminal replace attempt so a successful rename cannot leave that
		; stale snapshot authoritative for the rest of the process.
		_PersonalTomlInvalidateCaches(FilePath)
		if !BorrowedOwner
			_PersonalTomlWriteLeaseRelease(OwnerToken)
	}
}

global _ReadPersonalInfoTomlCache := false

; Decode only a complete representable image of the captured bytes. Keep the
; existing UTF-8/UTF-16LE BOM protocols, but never bless decoder replacements,
; truncated code units or unsupported NUL/surrogates as the original identity.
_PersonalInfoDecodeSourceBytes(Bytes) {
	return SourceTextDecodeExact(Bytes)
}

; Keep the internal serializer entry point bound to the shared scalar policy.
_PersonalInfoRequireUnicodeScalars(Bytes, Offset, Units) {
	return SourceTextRequireUnicodeScalars(Bytes, Offset, Units)
}

; Read personal_info.toml and atomically populate personal-info Maps.
; Format:
;   [info]
;   FirstName = "Adrien"
;   …
;   [letters]
;   a = "StreetAddress"
;   …
; Missing file is silently skipped (defaults remain).
; Preserve actual string-token intent: the shared general decoder retains
; some unknown bare tokens as legacy Strings, which this declared schema cannot.
_PersonalInfoStringLiteral(Raw) {
	if !(Raw is String)
		return false
	Raw := Trim(Raw, " `t`r`n")
	Triple := SubStr(Raw, 1, 3)
	return Triple == Chr(34) . Chr(34) . Chr(34)
		|| Triple == Chr(39) . Chr(39) . Chr(39) || TOML_LiteralKind(Raw) == "string"
}

_PersonalInfoProjectDocument(Content, OpeningInformation) {
	Document := TOML_ParseDocument(Content, &Records, &Physical)
	for Record in Physical {
		if Record.Kind == "opaque"
			throw ValueError("The personal-information document contains an uninterpreted record")
	}
	RawFields := Map()
	RawFields.CaseSense := "On"
	for Name in ["info", "letters"] {
		RawFields[Name] := Map()
		RawFields[Name].CaseSense := "On"
	}
	; Reuse the canonical inline-table owner for literal spellings; this is
	; metadata from the same document, not another parser or another file read.
	for Record in Records {
		if !Record.Path.Length || !RawFields.Has(Record.Path[1])
			continue
		Fields := RawFields[Record.Path[1]]
		if Record.Path.Length == 1 && Record.Value is Map {
			for Key, Raw in TOML_ParseInlineTable(Record.Raw, (Token) => Token, _TOML_DocumentSplit)
				Fields[Key] := Raw
		} else if Record.Path.Length == 2
			Fields[Record.Path[2]] := Record.Raw
	}
	NextInformation := OpeningInformation.Clone()
	if Document.Has("info") {
		Info := Document["info"]
		if !(Info is Map)
			throw TypeError("Personal-information info must be a table")
		for Key, Value in Info {
			; This auto-managed file owns the declared runtime schema. Unknown
			; fields retain the previous ignored-extension policy.
			if !NextInformation.Has(Key)
				continue
			if !(Value is String) || !_PersonalInfoStringLiteral(RawFields["info"].Get(Key, 0))
				throw TypeError("A declared personal-information field must be a TOML String")
			NextInformation[Key] := Value
		}
	}
	NextLetters := Map()
	SawLetters := Document.Has("letters")
	if SawLetters {
		Letters := Document["letters"]
		if !(Letters is Map)
			throw TypeError("Personal-information letters must be a table")
		for Key, Value in Letters {
			if !(Value is String) || !_PersonalInfoStringLiteral(RawFields["letters"].Get(Key, 0))
				throw TypeError("A personal-information alias must be a TOML String")
			; Keep the existing alias-domain and duplicate diagnostics, including
			; their interruptible callout; the caller still fences publication.
			if StrLen(Key) != 1 {
				LoggerWarn("hotstrings", "Ignoring personal-info letter alias '{1}' because it is not one character.", Key)
				continue
			}
			if !NextInformation.Has(Value) {
				LoggerWarn("hotstrings", "Ignoring personal-info letter alias '{1}' because '{2}' is not an info key.", Key, Value)
				continue
			}
			if NextLetters.Has(Key) {
				LoggerWarn("hotstrings", "Ignoring duplicate personal-info letter alias '{1}'.", Key)
				continue
			}
			NextLetters[Key] := Value
		}
	}
	return {information: NextInformation, letters: NextLetters, saw_letters: SawLetters}
}

ReadPersonalInfoToml(FilePath) {
	global PersonalInformation, PersonalInformationLetters, _ReadPersonalInfoTomlCache
	PreviousCritical := Critical("On")
	try {
		Cache := _ReadPersonalInfoTomlCache
		if Cache is Map && (!Cache.Has("source")
			|| (Cache["source"] is Map && Cache["source"].Get("path", 0) == FilePath)) {
			PersonalInformation := Cache["info"].Clone()
			PersonalInformationLetters := Cache["letters"].Clone()
			return
		}
		; A diagnostic or native read can pump another reader or durable writer.
		; Retain the admitted identities before I/O, not whichever maps a later
		; callback leaves behind when this older parse resumes.
		OpeningInformation := PersonalInformation
		OpeningLetters := PersonalInformationLetters
	} finally Critical(PreviousCritical)
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return ReadPersonalInfoToml(FilePath)
		finally Critical(InheritedCritical)
	}

	global _TomlUnreadableFiles
	try {
		if !FSStrictExists(FilePath)
			return
		Bytes := FSReadBytesStrict(FilePath)
		FileContent := _PersonalInfoDecodeSourceBytes(Bytes)
		Projected := _PersonalInfoProjectDocument(FileContent, OpeningInformation)
	} catch as e {
		; Latch the failure the way the personal_hotstrings.toml sibling above
		; already does. The placeholder identity left in PersonalInformation
		; ("Prénom", "FR00 0000 …", "1234 5678 9012 3456", "1 99 99 99 999 999
		; 99") is byte-for-byte what a user who never filled the form produces,
		; so WritePersonalInfoToml cannot tell the two apart at write time — and
		; by then the transient lock has cleared, so every write-time re-check
		; would pass. Without the latch, opening the editor once and clicking OK
		; overwrites the user's real IBAN, card number and SSN with the shipped
		; placeholders, unrecoverably.
		PreviousCritical := Critical("On")
		try {
			if PersonalInformation != OpeningInformation || PersonalInformationLetters != OpeningLetters
				|| _ReadPersonalInfoTomlCache != Cache
				return
			if IsSet(_TomlUnreadableFiles)
				_TomlUnreadableFiles[FilePath] := true
		} finally Critical(PreviousCritical)
		LoggerError("hotstrings", "Could not read or interpret personal info TOML '{1}'. Writes are blocked so an incomplete identity cannot replace its source (failure content withheld).", FilePath)
		return
	}
	NextInformation := Projected.information
	NextLetters := Projected.letters
	SawLetters := Projected.saw_letters

	PreviousCritical := Critical("On")
	try {
		; Publish maps and their source cache only while this parse still owns
		; the original admission. A completed newer transaction stays authoritative.
		if PersonalInformation != OpeningInformation || PersonalInformationLetters != OpeningLetters
			|| _ReadPersonalInfoTomlCache != Cache
			return
		; Only a complete still-current parse may clear this source's latch.
		if IsSet(_TomlUnreadableFiles) && _TomlUnreadableFiles.Has(FilePath)
			_TomlUnreadableFiles.Delete(FilePath)
		PersonalInformation := NextInformation
		if SawLetters
			PersonalInformationLetters := NextLetters
		_ReadPersonalInfoTomlCache := Map("info", PersonalInformation.Clone(),
			"letters", PersonalInformationLetters.Clone(),
			"source", Map("admitted", true, "present", true, "bytes", Bytes, "path", FilePath))
	} finally Critical(PreviousCritical)
}

_PersonalInfoSerializeCandidate(Information, Letters) {
	if !(Information is Map)
		throw TypeError("The personal-information candidate must be a Map.")
	if !(Letters is Map)
		throw TypeError("The personal-information letter aliases must be a Map.")

	Q := Chr(34)
	Lines := ["[info]"]
	for Key, Val in Information {
		if !(Key is String) || !RegExMatch(Key, "^[A-Za-z_][A-Za-z0-9_]*$")
			throw ValueError("Invalid personal-information key.")
		if !(Val is String)
			throw TypeError("Personal-information values must be strings.")
		; String helpers may truncate at NUL before the TOML codec sees it.
		; Apply the reader's exact scalar domain to the original UTF-16 units.
		_PersonalInfoRequireUnicodeScalars(StrPtr(Val), 0, StrLen(Val))
		Lines.Push(Key . " = " . Q . EscapeTomlValue(Val) . Q)
	}

	Lines.Push("[letters]")
	for Letter, Key in Letters {
		if !(Letter is String) || !RegExMatch(Letter, "^[A-Za-z0-9_]$")
			throw ValueError("Invalid personal-information letter alias.")
		if !(Key is String) || !Information.Has(Key)
			throw ValueError("A personal-information letter alias references an unknown field.")
		Lines.Push(Letter . " = " . Q . EscapeTomlValue(Key) . Q)
	}

	Content := ""
	for L in Lines
		Content .= L . "`r`n"
	return Content
}

_PersonalInfoAuthorizeCommit(AuthorizeFn := 0) {
	; A pause stops typing, not configuration (EDD-1, maintainer decision
	; 2026-11-12): a suspended driver still saves its personal information.
	if (AuthorizeFn is Integer) && AuthorizeFn == 0
		return true
	if !HasMethod(AuthorizeFn, "Call")
		return false
	Result := AuthorizeFn.Call()
	return (Result is Integer) && Result == 1
}

_PersonalInfoPublishCandidate(Information, Letters) {
	global PersonalInformation, PersonalInformationLetters
	PersonalInformation := Information
	PersonalInformationLetters := Letters
	; Personal-information maps feed the transient @ hotstrings. Advance the
	; decision generation in the same memory-only publication span so no preview
	; can observe the new maps under the preceding generation.
	HSE_AdvanceRuntimeDecisionGeneration()
	return true
}

; Owns validation, detached candidate construction, atomic durability and live
; publication for both personal-information editors. The global configuration
; lease is acquired before cloning live state, so neither a sibling writer nor
; a terminal path/reload transition can interleave with the transaction.
PersonalInfoCommitValues(FilePath, Values, WriterFn := 0, ReplaceFn := 0,
		DeleteFn := 0, AuthorizeFn := 0, EditorSource := unset) {
	global PersonalInformation, PersonalInformationLetters
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return PersonalInfoCommitValues(FilePath, Values, WriterFn,
			ReplaceFn, DeleteFn, AuthorizeFn, EditorSource?)
		finally Critical(InheritedCritical)
	}
	if !(FilePath is String) || FilePath == "" {
		try LoggerError("PersonalToml", "Refusing a personal-information save with an invalid path.")
		return false
	}
	if !(Values is Map) {
		try LoggerError("PersonalToml", "Refusing a personal-information save whose values are not a Map.")
		return false
	}
	if !((AuthorizeFn is Integer) && AuthorizeFn == 0)
			&& !HasMethod(AuthorizeFn, "Call") {
		try LoggerError("PersonalToml", "Refusing a personal-information save with a non-callable authorization guard.")
		return false
	}

	OwnerToken := _PersonalTomlWriteLeaseTryAcquire(FilePath, "personal-info-editor")
	if !(OwnerToken is Object) {
		try LoggerError("PersonalToml",
			"Refusing to write '{1}': another configuration transaction is already in progress.",
			FilePath)
		return false
	}
	try {
		if !IsSet(PersonalInformation) || !(PersonalInformation is Map)
				|| !IsSet(PersonalInformationLetters) || !(PersonalInformationLetters is Map) {
			try LoggerError("PersonalToml", "Refusing a personal-information save before its state is initialized.")
			return false
		}
		PreviousCritical := Critical("On")
		try {
			if IsSet(EditorSource) && !_PersonalInfoEditorSourceCurrent(EditorSource, FilePath)
				return false
			CandidateInformation := PersonalInformation.Clone()
			CandidateLetters := PersonalInformationLetters.Clone()
		} finally Critical(PreviousCritical)
		for Key, Val in Values {
			if !(Key is String) || !CandidateInformation.Has(Key) {
				try LoggerError("PersonalToml", "Refusing a personal-information save containing an unknown field.")
				return false
			}
			if !(Val is String) {
				try LoggerError("PersonalToml",
					"Refusing a personal-information save whose field '{1}' is not a string.", Key)
				return false
			}
			CandidateInformation[Key] := Val
		}

		Committed := WritePersonalInfoToml(FilePath, CandidateInformation,
			CandidateLetters, WriterFn, ReplaceFn, DeleteFn,
			_PersonalInfoAuthorizeCommit.Bind(AuthorizeFn), OwnerToken,
			_PersonalInfoPublishCandidate.Bind(
				CandidateInformation, CandidateLetters), EditorSource?)
		if Committed {
			; The publisher above runs in the atomic memory span. Notify tooltip and
			; watcher consumers only after the durable writer has restored Critical.
			HSE_InvalidateRuntimeDecisionProjection()
		}
		return Committed
	} finally {
		_PersonalTomlWriteLeaseRelease(OwnerToken)
	}
}

; A raw witness retains the existing reader's native BOM contract. An unknown
; probe/read is never an absent or empty identity, and no decoded replacement
; character can conceal an external byte change.
_PersonalInfoReadWriteSource(FilePath) {
	Source := Map("admitted", false, "present", false, "bytes", Buffer(0),
		"target_key", "", "configured_key", "")
	if !(FilePath is String) || FilePath == ""
		return Source
	try {
		ConfiguredPath := PersonalInfoTomlPath()
		if !(ConfiguredPath is String) || ConfiguredPath == ""
			return Source
		Source["target_key"] := _ConfigWriteLeaseKey(FilePath)
		Source["configured_key"] := _ConfigWriteLeaseKey(ConfiguredPath)
		if FSStrictExists(FilePath) {
			Source["bytes"] := FSReadBytesStrict(FilePath)
			if !(Source["bytes"] is Buffer)
				return Source
			Source["present"] := true
		}
		Source["admitted"] := true
	} catch {
		return Source
	}
	return Source
}

_PersonalInfoSourceBytesEqual(Expected, Observed) {
	if !(Expected is Buffer) || !(Observed is Buffer) || Expected.Size != Observed.Size
		return false
	Offset := 0
	while Offset + 4 <= Expected.Size {
		if NumGet(Expected, Offset, "UInt") != NumGet(Observed, Offset, "UInt")
			return false
		Offset += 4
	}
	while Offset < Expected.Size {
		if NumGet(Expected, Offset, "UChar") != NumGet(Observed, Offset, "UChar")
			return false
		Offset += 1
	}
	return true
}

_PersonalInfoMapsEqual(Left, Right) {
	if !(Left is Map) || !(Right is Map) || Left.Count != Right.Count
		return false
	for Key, Value in Left
		if !(Key is String) || !(Value is String) || !Right.Has(Key)
			|| !(Right[Key] is String) || !(Value == Right[Key])
			return false
	return true
}

; Capture the displayed model and its original loader receipt together. Actual
; forms always pass this record explicitly, even when its source is unknown.
_PersonalInfoCaptureEditorSource(FilePath, AllowAbsent := false, ConfiguredKey := unset) {
	global PersonalInformation, PersonalInformationLetters, _ReadPersonalInfoTomlCache
	global HSE_RuntimeDecisionGeneration
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _PersonalInfoCaptureEditorSource(FilePath, AllowAbsent, ConfiguredKey?)
		finally Critical(InheritedCritical)
	}
	if !IsSet(ConfiguredKey)
		ConfiguredKey := _ConfigWriteLeaseKey(PersonalInfoTomlPath())
	PreviousCritical := Critical("On")
	try {
		Owner := Map("kind", "personal-info-editor", "active", true, "path", FilePath,
			"information", PersonalInformation.Clone(), "letters", PersonalInformationLetters.Clone(),
			"resident_info", PersonalInformation, "resident_letters", PersonalInformationLetters,
			"generation", HSE_RuntimeDecisionGeneration, "source", 0, "web_epoch", 0,
			"configured_key", ConfiguredKey)
		Cache := _ReadPersonalInfoTomlCache
		if Cache is Map && Cache.Has("source") && Cache["source"] is Map
			&& _PersonalInfoMapsEqual(Owner["information"], Cache.Get("info", 0))
			&& _PersonalInfoMapsEqual(Owner["letters"], Cache.Get("letters", 0)) {
			Source := Cache["source"].Clone()
			if Source.Get("path", "") is String && Source["path"] != ""
				&& _ConfigWriteLeaseKey(Source["path"]) == _ConfigWriteLeaseKey(FilePath) {
				Source["target_key"] := _ConfigWriteLeaseKey(FilePath)
				Source["configured_key"] := ConfiguredKey
				Owner["source"] := Source
			}
		}
	} finally Critical(PreviousCritical)
	if AllowAbsent && !(Owner["source"] is Map) {
		; An absent file may display defaults, but a newly observed present B can
		; never certify an older in-memory A. No decoded second path read occurs.
		Observed := _PersonalInfoReadWriteSource(FilePath)
		if Observed["admitted"] && !Observed["present"]
			Owner["source"] := Observed
	}
	return Owner
}

; Direct historical save adapters may omit opening consent. A genuine loaded
; cache still supplies its own receipt; malformed provenance never falls back.
_PersonalInfoEditorAdapterSource(FilePath) {
	global _ReadPersonalInfoTomlCache
	if _ReadPersonalInfoTomlCache is Map && _ReadPersonalInfoTomlCache.Has("source")
		return _PersonalInfoCaptureEditorSource(FilePath)
	return 0
}

_PersonalInfoEditorPathCurrent(Owner) {
	ConfiguredPath := PersonalInfoTomlPath()
	return Owner is Map && Owner.Get("configured_key", 0) is String
		&& Owner["configured_key"] != "" && ConfiguredPath is String && ConfiguredPath != ""
		&& Owner["configured_key"] == _ConfigWriteLeaseKey(ConfiguredPath)
}

_PersonalInfoEditorReceiptValid(Source) {
	return Source is Map && Source.Get("admitted", 0) is Integer && Source["admitted"] == 1
		&& Source.Get("present", -1) is Integer && (Source["present"] == 0 || Source["present"] == 1)
		&& Source.Get("bytes", 0) is Buffer && (Source["present"] || Source["bytes"].Size == 0)
		&& Source.Get("target_key", 0) is String && Source["target_key"] != ""
		&& Source.Get("configured_key", 0) is String && Source["configured_key"] != ""
}

_PersonalInfoEditorSourceCurrent(Owner, FilePath) {
	global PersonalInformation, PersonalInformationLetters, HSE_RuntimeDecisionGeneration
	if !(Owner is Map)
		return false
	for Field in ["kind", "active", "path", "information", "letters", "resident_info",
		"resident_letters", "generation", "source", "web_epoch", "configured_key"]
		if !Owner.Has(Field)
			return false
	if Owner["kind"] != "personal-info-editor" || !(Owner["active"] is Integer)
		|| Owner["active"] != 1 || !(Owner["path"] is String) || !(FilePath is String)
		|| Owner["path"] == "" || FilePath == ""
		|| !_PersonalInfoEditorReceiptValid(Owner["source"])
		|| !_PersonalInfoEditorPathCurrent(Owner)
		|| !(Owner["generation"] is Integer) || Owner["generation"] != HSE_RuntimeDecisionGeneration
		|| PersonalInformation != Owner["resident_info"] || PersonalInformationLetters != Owner["resident_letters"]
		|| !_PersonalInfoMapsEqual(PersonalInformation, Owner["information"])
		|| !_PersonalInfoMapsEqual(PersonalInformationLetters, Owner["letters"])
		return false
	Source := Owner["source"]
	if _ConfigWriteLeaseKey(Owner["path"]) != _ConfigWriteLeaseKey(FilePath)
		|| Source.Get("target_key", "") != _ConfigWriteLeaseKey(FilePath)
		|| Source.Get("configured_key", "") != Owner["configured_key"]
		return false
	if !(Owner["web_epoch"] is Integer)
		return false
	if Owner["web_epoch"] == 0
		return true
	; The only web guard is the known pure session owner. No caller-supplied
	; function can execute inside the transaction's final RAM-only fence.
	return _PiEdWeb_EditorSourceCurrent(Owner["web_epoch"], Owner)
}

_PersonalInfoEditorSourcesEqual(Expected, Observed) {
	return _PersonalInfoEditorReceiptValid(Expected) && _PersonalInfoEditorReceiptValid(Observed)
		&& Expected["present"] == Observed["present"]
		&& Expected.Get("target_key", "") == Observed["target_key"]
		&& Expected.Get("configured_key", "") == Observed["configured_key"]
		&& _PersonalInfoSourceBytesEqual(Expected.Get("bytes", 0), Observed["bytes"])
}

; Memory-only admission after a source read. The explicit-path writer remains
; usable without making its target the configured path, while a relocation of
; the configured identity invalidates the attempt that started before it.
_PersonalInfoWriteSourceCurrent(Source, OwnerToken, FilePath) {
	if !Source["admitted"]
			|| !_PersonalTomlWriteLeaseOwns(OwnerToken, FilePath)
		return false
	if Source.Has("editor_owner") && !_PersonalInfoEditorSourceCurrent(Source["editor_owner"], FilePath)
		return false
	ConfiguredPath := PersonalInfoTomlPath()
	return ConfiguredPath is String && ConfiguredPath != ""
		&& _ConfigWriteLeaseKey(FilePath) == Source["target_key"]
		&& _ConfigWriteLeaseKey(ConfiguredPath) == Source["configured_key"]
}

_PersonalInfoReplaceUnchanged(Source, OwnerToken, ReplaceFn, StagePath, FilePath,
		BeforeNativeFn := 0) {
	; Atomic dispatches this boundary after staging and authorization, outside
	; Critical. Reading here must not be moved into its authorization callback.
	Observed := _PersonalInfoReadWriteSource(FilePath)
	if !Observed["admitted"] || Source["present"] != Observed["present"]
			|| !_PersonalInfoSourceBytesEqual(Source["bytes"], Observed["bytes"])
		return false
	PreviousCritical := Critical("On")
	try Current := _PersonalInfoWriteSourceCurrent(Source, OwnerToken, FilePath)
	finally Critical(PreviousCritical)
	if !Current
		return false
	; This is a witness check, not an OS-atomic external compare-and-swap.
	; Preserve the original port's receipt for the canonical strict status check.
	if HasMethod(ReplaceFn, "Call")
		return ReplaceFn.Call(StagePath, FilePath)
	if HasMethod(BeforeNativeFn, "Call")
		BeforeNativeFn.Call()
	else if !((BeforeNativeFn is Integer) && BeforeNativeFn == 0)
		throw TypeError("The internal personal-information native cutpoint must be callable or zero.")
	return FSConfigAtomicMoveReplace(StagePath, FilePath, &NativeError,
		_PersonalInfoWriteSourceCurrent.Bind(Source, OwnerToken, FilePath))
}

; Serialise one detached personal-information snapshot and atomically replace
; personal_info.toml. A one-argument compatibility call snapshots the current
; globals only after it owns the path (used by first-boot materialisation).
WritePersonalInfoToml(FilePath, Information := unset, Letters := unset,
		WriterFn := 0, ReplaceFn := 0, DeleteFn := 0, AuthorizeFn := 0,
		ExistingOwner := 0, PublishFn := 0, EditorSource := unset) {
	global PersonalInformation, PersonalInformationLetters, _ReadPersonalInfoTomlCache
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try {
			if IsSet(Information) {
				if IsSet(Letters)
					return WritePersonalInfoToml(FilePath, Information, Letters,
						WriterFn, ReplaceFn, DeleteFn, AuthorizeFn,
						ExistingOwner, PublishFn, EditorSource?)
				return WritePersonalInfoToml(FilePath, Information, unset,
					WriterFn, ReplaceFn, DeleteFn, AuthorizeFn,
					ExistingOwner, PublishFn, EditorSource?)
			}
			if IsSet(Letters)
				return WritePersonalInfoToml(FilePath, unset, Letters,
					WriterFn, ReplaceFn, DeleteFn, AuthorizeFn,
					ExistingOwner, PublishFn, EditorSource?)
			return WritePersonalInfoToml(FilePath, unset, unset,
				WriterFn, ReplaceFn, DeleteFn, AuthorizeFn,
				ExistingOwner, PublishFn, EditorSource?)
		} finally Critical(InheritedCritical)
	}
	BorrowedOwner := ExistingOwner is Object
	if BorrowedOwner {
		if !_PersonalTomlWriteLeaseOwns(ExistingOwner, FilePath) {
			try LoggerError("PersonalToml",
				"Refusing to write '{1}' through a stale logical owner.", FilePath)
			return false
		}
		OwnerToken := ExistingOwner
	} else {
		OwnerToken := _PersonalTomlWriteLeaseTryAcquire(FilePath, "personal-info-writer")
	}
	if !(OwnerToken is Object) {
		try LoggerError("PersonalToml",
			"Refusing to write '{1}': another configuration transaction is already in progress.",
			FilePath)
		return false
	}

	try {
		; Refuse while the file is flagged unreadable, exactly as
		; WritePersonalToml does for personal_hotstrings.toml. A failed read
		; leaves the compiled-in placeholder identity in memory; serializing it
		; would destroy the user's real identity after a transient boot lock.
		if (IsSet(_TomlUnreadableFiles) && _TomlUnreadableFiles.Has(FilePath)) {
			try LoggerError("PersonalToml", "Refusing to write '{1}': it could not be read, so the identity in memory is the shipped placeholder rather than the user's. Reopen the editor once the file is readable.", FilePath)
			return false
		}
		Source := _PersonalInfoReadWriteSource(FilePath)
		if IsSet(EditorSource) {
			if !_PersonalInfoEditorSourceCurrent(EditorSource, FilePath)
				|| !_PersonalInfoEditorSourcesEqual(EditorSource["source"], Source)
				return false
			Source["editor_owner"] := EditorSource
		}
		if !Source["admitted"] || !_PersonalInfoWriteSourceCurrent(Source, OwnerToken, FilePath) {
			try LoggerError("PersonalToml",
				"Refusing to write '{1}': its current identity source could not be retained.", FilePath)
			return false
		}
		if !IsSet(Information)
			Information := PersonalInformation.Clone()
		if !IsSet(Letters)
			Letters := PersonalInformationLetters.Clone()
		try Content := _PersonalInfoSerializeCandidate(Information, Letters)
		catch as Err {
			try LoggerError("PersonalToml",
				"Refusing to serialize personal information for '{1}': {2}",
				FilePath, Err.Message)
			return false
		}

		NativeAdapters := (WriterFn is Integer) && WriterFn == 0
			&& (ReplaceFn is Integer) && ReplaceFn == 0 && (DeleteFn is Integer) && DeleteFn == 0
		if NativeAdapters
			Written := _PersonalTomlWriteAtomic(FilePath, Content, 0, 0, 0,
				_PersonalTomlAuthorizeOwnedWrite.Bind(OwnerToken, FilePath, AuthorizeFn),
				PublishFn, 0, OwnerToken, 0, 0, Source)
		else
			Written := _PersonalTomlWriteAtomic(FilePath, Content,
				WriterFn, _PersonalInfoReplaceUnchanged.Bind(Source, OwnerToken, ReplaceFn), DeleteFn,
				_PersonalTomlAuthorizeOwnedWrite.Bind(
					OwnerToken, FilePath, AuthorizeFn), PublishFn)
		if !((Written is Integer) && Written == 1)
			return false
		return true
	} finally {
		; A yielded stage writer can repopulate this cache from the old target.
		; Always evict after the terminal outcome while the exact owner is held.
		_ReadPersonalInfoTomlCache := false
		if !BorrowedOwner
			_PersonalTomlWriteLeaseRelease(OwnerToken)
	}
}

; Make sure personal_info.toml exists at FilePath, materialising the in-memory
; defaults from PersonalInformation / PersonalInformationLetters when it does
; not. Called at script load so that renaming or deleting the file simply
; triggers a fresh re-creation on the next launch — same UX guarantee as
; EnsurePersonalShortcutsFile gives for personal_shortcuts.ahk.
EnsurePersonalInfoTomlFile(FilePath) {
	if FileExist(FilePath) {
		return
	}
	try {
		Dir := RegExReplace(FilePath, "\\[^\\]+$", "")
		if (Dir != "" and !DirExist(Dir)) {
			FSEnsureDirectoryStrict(Dir)
		}
		if WritePersonalInfoToml(FilePath) {
			try LoggerInfo("ErgoptiPlus", "Personal info file created from defaults at '{1}'.", FilePath)
		} else {
			try LoggerWarn("ErgoptiPlus", "Could not create personal info file at '{1}'.", FilePath)
		}
	} catch as e {
		try LoggerWarn("ErgoptiPlus", "Could not create personal info file at '{1}': {2}.",
			FilePath, e.Message)
	}
}

; Helper: join an Array of strings with a separator.
ArrayJoin(Arr, Sep) {
	Out := ""
	for i, v in Arr {
		Out .= (i > 1 ? Sep : "") . v
	}
	return Out
}

; Coalescing delay before the auxiliary near-miss catalogue is rebuilt.
; Negative-period SetTimer with the same function object RE-ARMS rather than
; queueing, so the webview save path — which reloads every edited section in a
; loop — pays for exactly ONE rebuild instead of one per section. The rebuild
; costs ~150 ms warm and far more on a cold TOML read, so it also belongs off
; the save handler's synchronous path: the editor window closes immediately and
; the analytics catalogue catches up a fraction of a second later.
global HS_PERSONAL_RELOAD_INDEX_DELAY_MS := 120
global PERSONAL_TOML_COMMIT_FAILED := 0
global PERSONAL_TOML_COMMIT_OK := 1
global PERSONAL_TOML_COMMIT_DEFERRED := 2

; Recursively detach the editor model before either filesystem I/O or live
; registration can yield. A caller may retain and mutate the Map it passed;
; rejecting a nested writer is insufficient when that callback already mutated
; the Map the outer transaction planned to reload.
_PersonalTomlCloneDetached(Value) {
	if Value is Map {
		Copy := Map()
		for Key, Child in Value
			Copy[Key] := _PersonalTomlCloneDetached(Child)
		return Copy
	}
	if Value is Array {
		Copy := []
		for Child in Value
			Copy.Push(_PersonalTomlCloneDetached(Child))
		return Copy
	}
	return Value
}

; Resolve a caller's requested reload subset against the exact canonical order
; the durable writer uses. A zero sentinel means every section in the candidate.
_PersonalTomlResolveReloadSections(Data, RequestedSections, &Detail := "") {
	Detail := ""
	CanonicalOrder := _PersonalTomlCanonicalSectionOrder(Data, &Detail)
	if !(CanonicalOrder is Array)
		return false

	if (RequestedSections is Integer) && RequestedSections == 0
		return CanonicalOrder
	if !(RequestedSections is Array) {
		Detail := "requested reload sections is not an Array"
		return false
	}

	CanonicalNames := Map()
	for SectionName in CanonicalOrder
		CanonicalNames[StrLower(SectionName)] := SectionName
	RequestedNames := Map()
	for SectionName in RequestedSections {
		if !(SectionName is String) || Trim(SectionName) == "" {
			Detail := "requested reload sections contains a non-string or empty name"
			return false
		}
		CanonicalName := StrLower(Trim(SectionName))
		if !CanonicalNames.Has(CanonicalName) {
			Detail := "requested reload section '" . SectionName
				. "' is absent from the durable candidate"
			return false
		}
		RequestedNames[CanonicalName] := true
	}

	Resolved := []
	for SectionName in CanonicalOrder {
		if RequestedNames.Has(StrLower(SectionName))
			Resolved.Push(SectionName)
	}
	return Resolved
}

; Holds the latest whole-file candidate accepted while another publication owns
; the path. A full editor snapshot is safely coalescible: a newer generation
; contains every preceding edit and is the only candidate that should win.
_PersonalTomlLiveCommitState(Replacement := unset) {
	static State := {
		next_generation: 0,
		pending: false,
		owner_active: false,
		resync: false,
	}
	if IsSet(Replacement)
		State := Replacement
	return State
}

; Revalidate both authorities after every yielding boundary. Owning yesterday's
; path is not authority to publish into the registry selected by today's path.
_PersonalTomlRequestContextIsCurrent(Request, OwnerToken) {
	if !(Request is Object)
		return false
	if !_PersonalTomlWriteLeaseOwns(OwnerToken, Request.FilePath)
		return false
	try CurrentPath := PersonalTomlPath()
	catch
		return false
	if _ConfigWriteLeaseKey(CurrentPath)
			!= _ConfigWriteLeaseKey(Request.FilePath)
		return false
	if Request.HasOwnProp("OpeningSource")
		&& !((Request.OpeningSource is Integer) && Request.OpeningSource == 0)
		&& !_PersonalTomlOpeningSessionCurrent(Request.OpeningSource)
		return false
	return true
}

; Final stage authorization composes the live suspend/path owner with the
; caller's optional epoch predicate, then samples all three again after it.
_PersonalTomlAuthorizeLiveRequest(Request, OwnerToken) {
	if !_PersonalTomlRequestContextIsCurrent(Request, OwnerToken)
		return false
	AuthorizeFn := Request.AuthorizeFn
	if !((AuthorizeFn is Integer) && AuthorizeFn == 0) {
		if !HasMethod(AuthorizeFn, "Call")
			return false
		try Authorized := AuthorizeFn.Call()
		catch as Err {
			try LoggerError("PersonalToml",
				"The personal-hotstring publication predicate failed: {1}.",
				Err.Message)
			return false
		}
		if !(Authorized is Integer) || Authorized == 0
			return false
	}
	return _PersonalTomlRequestContextIsCurrent(Request, OwnerToken)
}

; A DEFERRED result is only an admission receipt. Its caller receives exactly
; one later terminal outcome, including coalescing and retry failures.
_PersonalTomlNotifyDeferredCompletion(Request, Result) {
	if !(Request is Object) || !Request.HasOwnProp("Deferred")
			|| !Request.Deferred
		return
	Request.Deferred := false
	CompletionFn := Request.CompletionFn
	Request.CompletionFn := 0
	if !HasMethod(CompletionFn, "Call")
		return
	try CompletionFn.Call(Result)
	catch as Err {
		try LoggerError("PersonalToml",
			"Reporting a deferred personal-hotstring publication failed: {1}.",
			Err.Message)
	}
}

; A retry obligation must retain the immutable durable candidate and its live
; reloader, never GUI controls captured by a one-shot completion callback.
_PersonalTomlResyncSnapshot(Request) {
	Snapshot := {
		Generation: Request.Generation,
		FilePath: Request.FilePath,
		Candidate: Request.Candidate,
		ReloadSections: Request.ReloadSections,
		ReloadFn: Request.ReloadFn,
		HasInjectedReloader: Request.HasInjectedReloader,
		CompletionFn: 0,
		Deferred: false,
	}
	if Request.HasOwnProp("DurableImage")
		Snapshot.DurableImage := Request.DurableImage
	return Snapshot
}

; Accept a complete candidate only behind the exact live owner that guarantees
; synchronous draining. A metadata writer or terminal barrier is not such an
; owner: those collisions fail immediately instead of creating orphaned work.
_PersonalTomlQueueLiveRequest(Request) {
	global PERSONAL_TOML_COMMIT_FAILED, PERSONAL_TOML_COMMIT_DEFERRED
	if !HasMethod(Request.CompletionFn, "Call") {
		try LoggerError("PersonalToml",
			"Refusing to defer a personal-hotstring save without a terminal completion callback.")
		return PERSONAL_TOML_COMMIT_FAILED
	}
	State := _PersonalTomlLiveCommitState()
	Superseded := false
	PreviousCritical := Critical("On")
	try {
		if !(State.owner_active is Object)
				|| !_PersonalTomlWriteLeaseOwns(
					State.owner_active, Request.FilePath)
			return PERSONAL_TOML_COMMIT_FAILED
		if (State.pending is Object) {
			if State.pending.Generation > Request.Generation
				return PERSONAL_TOML_COMMIT_FAILED
			Superseded := State.pending
		}
		Request.Deferred := true
		if !(State.pending is Object)
				|| State.pending.Generation <= Request.Generation
			State.pending := Request
	} finally Critical(PreviousCritical)
	if Superseded is Object
		_PersonalTomlNotifyDeferredCompletion(
			Superseded, PERSONAL_TOML_COMMIT_FAILED)
	return PERSONAL_TOML_COMMIT_DEFERRED
}

; Record only a request whose durable bytes may no longer match the live HSE
; registry. The owner/path checks make this a retry obligation, not a stale cache.
_PersonalTomlSetResyncOwned(Request, OwnerToken, NeedsResync := true) {
	State := _PersonalTomlLiveCommitState()
	PreviousCritical := Critical("On")
	try {
		if !_PersonalTomlWriteLeaseOwns(OwnerToken, Request.FilePath)
			return false
		if NeedsResync
			State.resync := _PersonalTomlResyncSnapshot(Request)
		else if (State.resync is Object)
				&& State.resync.Generation <= Request.Generation
			State.resync := false
		return true
	} finally Critical(PreviousCritical)
}

; Reload one durable candidate while retaining its exact path owner. A context
; check brackets every section because an injected or OS-backed reload can yield.
_PersonalTomlReloadRequestOwned(Request, OwnerToken) {
	global Features
	if !_PersonalTomlRequestContextIsCurrent(Request, OwnerToken)
		return false
	FeatureConfig := { TimeActivationSeconds: 0 }
	if (IsSet(Features) && Features.Has("hotstrings")
			&& Features["hotstrings"].Has("personal")
			&& Features["hotstrings"]["personal"].Has("autocorrection")) {
		FeatureConfig := Features["hotstrings"]["personal"]["autocorrection"]
	}
	ReloadHandler := Request.HasInjectedReloader
		? Request.ReloadFn : ReloadPersonalSection
	ReloadSucceeded := true
	TransitionStarted := false
	try {
		if !Request.HasInjectedReloader {
			HSE_BeginRegistryTransition()
			TransitionStarted := true
		}
		for SectionName in Request.ReloadSections {
			if !_PersonalTomlRequestContextIsCurrent(Request, OwnerToken) {
				ReloadSucceeded := false
				break
			}
			try ReloadHandler.Call(
				Request.Candidate, SectionName, FeatureConfig)
			catch as ReloadError {
				ReloadSucceeded := false
				try LoggerError("PersonalToml",
					"Live publication of personal-hotstring section '{1}' failed after its durable commit: {2}.",
					SectionName, ReloadError.Message)
				break
			}
			if !_PersonalTomlRequestContextIsCurrent(Request, OwnerToken) {
				ReloadSucceeded := false
				break
			}
		}
	} catch as ReloadError {
		ReloadSucceeded := false
		try LoggerError("PersonalToml",
			"Personal-hotstring live publication failed after its durable commit: {1}.",
			ReloadError.Message)
	} finally {
		if TransitionStarted
			try HSE_EndRegistryTransition()
	}
	_PersonalTomlSetResyncOwned(Request, OwnerToken, !ReloadSucceeded)
	return ReloadSucceeded
}


; Persist and publish one request under a lease already owned by the caller.
_PersonalTomlPublishRequestOwned(Request, OwnerToken) {
	global PERSONAL_TOML_COMMIT_FAILED, PERSONAL_TOML_COMMIT_OK
	if !_PersonalTomlRequestContextIsCurrent(Request, OwnerToken)
		return PERSONAL_TOML_COMMIT_FAILED

	if Request.OpeningSource is Map {
		; Stale consent must refuse before even a retained reload can mutate the
		; live registry. The writer repeats this admission before staging.
		if !_PersonalTomlOpeningImageMatches(Request.OpeningSource, Request.FilePath, OwnerToken)
			return PERSONAL_TOML_COMMIT_FAILED
	}

	; A previous durable commit whose reload failed must be reconciled before a
	; newer write can make its failure impossible to diagnose. Retry once, owned,
	; with no timer; a persistent failure remains latched for the next user action.
	State := _PersonalTomlLiveCommitState()
	PreviousCritical := Critical("On")
	try PendingResync := State.resync
	finally Critical(PreviousCritical)
	if (PendingResync is Object)
			&& PendingResync.Generation != Request.Generation {
		if _ConfigWriteLeaseKey(PendingResync.FilePath)
				!= _ConfigWriteLeaseKey(Request.FilePath)
			return PERSONAL_TOML_COMMIT_FAILED
		if PendingResync.HasOwnProp("DurableImage") {
			; A foreign file cannot turn the old acknowledged image into current
			; source. Keep the existing resync obligation rather than replay it.
			if !_PersonalTomlRequestContextIsCurrent(Request, OwnerToken)
				return PERSONAL_TOML_COMMIT_FAILED
			Observed := _PersonalTomlReadOpeningImage(PendingResync.FilePath)
			if !Observed["admitted"] || !Observed["present"]
				|| !(PendingResync.DurableImage is String)
				|| !(Observed["content"] == PendingResync.DurableImage)
				return PERSONAL_TOML_COMMIT_FAILED
			if !_PersonalTomlWriteLeaseOwns(OwnerToken, Request.FilePath)
				|| _ConfigWriteLeaseKey(PersonalTomlPath()) != _ConfigWriteLeaseKey(Request.FilePath)
				|| (Request.OpeningSource is Map && !_PersonalTomlOpeningSessionCurrent(Request.OpeningSource))
				return PERSONAL_TOML_COMMIT_FAILED
		}
		if !_PersonalTomlReloadRequestOwned(PendingResync, OwnerToken)
			return PERSONAL_TOML_COMMIT_FAILED
	}

	if !WritePersonalToml(Request.Candidate, Request.WriterFn,
			Request.ReplaceFn, Request.DeleteFn,
			_PersonalTomlAuthorizeLiveRequest.Bind(Request, OwnerToken),
			OwnerToken, Request.OpeningSource)
		return PERSONAL_TOML_COMMIT_FAILED

	if Request.OpeningSource is Map
		Request.DurableImage := Request.OpeningSource["content"]

	; The rename is durable but the path/suspend authority may have changed while
	; the OS call was in flight. Never project those bytes into the wrong live HSE.
	if !_PersonalTomlRequestContextIsCurrent(Request, OwnerToken) {
		_PersonalTomlSetResyncOwned(Request, OwnerToken)
		try LoggerError("PersonalToml",
			"The personal-hotstring file was committed, but its suspend/path authority changed before live reload; an owned resync was retained.")
		return PERSONAL_TOML_COMMIT_FAILED
	}

	if _PersonalTomlReloadRequestOwned(Request, OwnerToken)
		return PERSONAL_TOML_COMMIT_OK

	; Retry exactly once while the same owner is retained. A transient registry
	; error can self-heal; the originating action still reports FAILED because its
	; first live publication did not satisfy the contract.
	_PersonalTomlReloadRequestOwned(Request, OwnerToken)
	return PERSONAL_TOML_COMMIT_FAILED
}

; Claim an already-accepted same-path snapshot before releasing the owner. The
; pending read, token release and owner_active update are one atomic decision, so
; a terminal transition cannot enter between A and its admitted B successor.
_PersonalTomlClaimPendingOrRelease(OwnerToken, FilePath) {
	State := _PersonalTomlLiveCommitState()
	NextRequest := false
	RejectedRequest := false
	PreviousCritical := Critical("On")
	try {
		if (State.pending is Object)
				&& _ConfigWriteLeaseKey(State.pending.FilePath)
					== _ConfigWriteLeaseKey(FilePath) {
			NextRequest := State.pending
			State.pending := false
			return { Request: NextRequest, Rejected: false, Released: false }
		}
		RejectedRequest := State.pending
		State.pending := false
		Released := _PersonalTomlWriteLeaseRelease(OwnerToken)
		if Released
			State.owner_active := false
		return { Request: false, Rejected: RejectedRequest,
			Released: Released }
	} finally Critical(PreviousCritical)
}

; Persist one detached candidate and every already-admitted same-path successor
; under one lease. Only metadata claims are Critical; all I/O and reload work is
; explicitly non-Critical.
_PersonalTomlTryPublishRequest(Request) {
	global PERSONAL_TOML_COMMIT_FAILED
	State := _PersonalTomlLiveCommitState()
	OwnerToken := false
	Superseded := false
	PreviousCritical := Critical("On")
	try {
		OwnerToken := _PersonalTomlWriteLeaseTryAcquire(
			Request.FilePath, "personal-hotstrings-live-publication")
		if OwnerToken is Object {
			State.owner_active := OwnerToken
			if (State.pending is Object)
					&& State.pending.Generation <= Request.Generation {
				Superseded := State.pending
				State.pending := false
			}
		}
	} finally Critical(PreviousCritical)
	if Superseded is Object
		_PersonalTomlNotifyDeferredCompletion(
			Superseded, PERSONAL_TOML_COMMIT_FAILED)
	if !(OwnerToken is Object) {
		return _PersonalTomlQueueLiveRequest(Request)
	}

	InitialGeneration := Request.Generation
	InitialResult := PERSONAL_TOML_COMMIT_FAILED
	CurrentRequest := Request
	OwnerReleased := false
	RejectedRequest := false
	ReleaseFailed := false
	try {
		loop {
			try CurrentResult := _PersonalTomlPublishRequestOwned(
				CurrentRequest, OwnerToken)
			catch as CommitError {
				CurrentResult := PERSONAL_TOML_COMMIT_FAILED
				try LoggerError("PersonalToml",
					"Personal-hotstring durable/live publication failed: {1}.",
					CommitError.Message)
			}
			if CurrentRequest.Generation == InitialGeneration
				InitialResult := CurrentResult
			; Report the terminal outcome while this same owner is still retained.
			; A callback-triggered successor is therefore admitted and claimed below
			; before a terminal transition can enter.
			_PersonalTomlNotifyDeferredCompletion(
				CurrentRequest, CurrentResult)

			Claim := _PersonalTomlClaimPendingOrRelease(
				OwnerToken, CurrentRequest.FilePath)
			if !(Claim.Request is Object) {
				OwnerReleased := Claim.Released
				if !OwnerReleased {
					CurrentResult := PERSONAL_TOML_COMMIT_FAILED
					if CurrentRequest.Generation == InitialGeneration
						InitialResult := CurrentResult
					try LoggerError("PersonalToml",
						"The personal-hotstring publication completed, but its exact path owner could not be released.")
				}
				RejectedRequest := Claim.Rejected
				if RejectedRequest is Object
					_PersonalTomlNotifyDeferredCompletion(
						RejectedRequest, PERSONAL_TOML_COMMIT_FAILED)
				break
			}
			CurrentRequest := Claim.Request
		}
	} finally {
		if !OwnerReleased {
			PreviousCritical := Critical("On")
			try {
				RejectedRequest := State.pending
				State.pending := false
				if _PersonalTomlWriteLeaseOwns(OwnerToken) {
					if _PersonalTomlWriteLeaseRelease(OwnerToken)
						State.owner_active := false
					else
						ReleaseFailed := true
				} else if State.owner_active == OwnerToken {
					State.owner_active := false
				}
			} finally Critical(PreviousCritical)
			if RejectedRequest is Object
				_PersonalTomlNotifyDeferredCompletion(
					RejectedRequest, PERSONAL_TOML_COMMIT_FAILED)
			if ReleaseFailed
				try LoggerError("PersonalToml",
					"The personal-hotstring path owner remained latched after its terminal publication outcome.")
		}
	}
	return InitialResult
}

PersonalTomlCommitAndReload(Data, RequestedSections := 0, WriterFn := 0,
		ReplaceFn := 0, DeleteFn := 0, AuthorizeFn := 0, ReloadFn := 0,
		CompletionFn := 0, OpeningSource := 0) {
	global PERSONAL_TOML_COMMIT_FAILED
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return PersonalTomlCommitAndReload(Data, RequestedSections,
			WriterFn, ReplaceFn, DeleteFn, AuthorizeFn, ReloadFn,
			CompletionFn, OpeningSource)
		finally Critical(InheritedCritical)
	}
	HasInjectedReloader := !((ReloadFn is Integer) && ReloadFn == 0)
	if HasInjectedReloader && !HasMethod(ReloadFn, "Call") {
		try LoggerError("PersonalToml",
			"Refusing a personal-hotstring transaction with a non-callable live reloader.")
		return PERSONAL_TOML_COMMIT_FAILED
	}
	if !((CompletionFn is Integer) && CompletionFn == 0)
			&& !HasMethod(CompletionFn, "Call") {
		try LoggerError("PersonalToml",
			"Refusing a personal-hotstring transaction with a non-callable completion callback.")
		return PERSONAL_TOML_COMMIT_FAILED
	}
	; A pause stops typing, not configuration (EDD-1, maintainer decision
	; 2026-11-12): a suspended driver still saves its personal hotstrings.

	; Pure memory only: take a stable candidate before a nested GUI callback can
	; mutate the caller's model. Critical is off again before any
	; validation, filesystem operation or registry rebuild.
	PreviousCritical := Critical("On")
	try Candidate := _PersonalTomlCloneDetached(Data)
	finally Critical(PreviousCritical)
	FilePath := PersonalTomlPath()
	ReloadSections := _PersonalTomlResolveReloadSections(
		Candidate, RequestedSections, &ReloadDetail)
	if !(ReloadSections is Array) {
		try LoggerError("PersonalToml",
			"Refusing to write '{1}': {2}.", FilePath, ReloadDetail)
		return PERSONAL_TOML_COMMIT_FAILED
	}

	State := _PersonalTomlLiveCommitState()
	PreviousCritical := Critical("On")
	try {
		State.next_generation += 1
		Generation := State.next_generation
	} finally Critical(PreviousCritical)
	Request := {
		Generation: Generation,
		FilePath: FilePath,
		Candidate: Candidate,
		ReloadSections: ReloadSections,
		WriterFn: WriterFn,
		ReplaceFn: ReplaceFn,
		DeleteFn: DeleteFn,
		AuthorizeFn: AuthorizeFn,
		ReloadFn: ReloadFn,
		HasInjectedReloader: HasInjectedReloader,
		CompletionFn: CompletionFn,
		OpeningSource: OpeningSource,
		Deferred: false,
	}
	return _PersonalTomlTryPublishRequest(Request)
}

; Re-register all hotstrings in a given section from the current TOML data.
; Called after save so new/edited entries are immediately active.
ReloadPersonalSection(Data, SectionName, FeatureConfig) {
	if !Data["sections"].Has(SectionName) {
		return
	}
	; Respect the per-section enabled flag before registering anything live.
	; ApplyMasterGatesToFeatures already folds the Hotstrings master gate (and
	; any per-file sub-category gate) into this same "enabled" flag (see
	; core/lifecycle/engine/master_gates.ahk), so checking it here mirrors exactly what
	; _HS_RegisterPersonal already does at boot/full-rebuild time. Without this,
	; saving an edit in a section the tray checkbox still shows as disabled
	; silently activated it live (personal-hotstring-live-reload-ignores-gate).
	; FeatureConfig is NOT used for this check — the caller always
	; passes the "autocorrection" sub-Map regardless of which section is being
	; saved, so this reads the real per-section node from Features directly.
	global Features
	SecKey := StrLower(SectionName)
	SectionEnabled := (IsSet(Features) and Features.Has("hotstrings")
		and Features["hotstrings"].Has("personal")
		and Features["hotstrings"]["personal"].Has(SecKey)
		and IsObject(Features["hotstrings"]["personal"][SecKey])
		and Features["hotstrings"]["personal"][SecKey].Has("enabled")
		and Features["hotstrings"]["personal"][SecKey]["enabled"])
	; Clear the section's OLD HSE group before re-registering. Without this the
	; fresh spec for an edited trigger lands as a dead duplicate BEHIND the
	; stale one (HSE's Seq tie-break favours the older/lower-Seq registration),
	; so a same-trigger edit could never take effect until a full Reload
	; (personal-hotstring-live-reload-stale-group). This Group string must stay
	; byte-identical to the one HSE_Register derives below from Options'
	; "Category"/"Section" (Meta.Category . "." . Meta.Section).
	Group := "personal." . SectionName
	; Resolve the expansion delay through the SAME cascade LoadHotstringsSection
	; uses at boot (toml_loader.ahk). This used to be a hardcoded 0, and 0 is a
	; legal value that DISABLES the time gate — so saving anything from the
	; editor silently removed the 0.75 s window every personal spec is registered
	; with at boot, for the rest of the session. The tooltip kept dequeueing its
	; row at the resolved delay while the engine had stopped enforcing it, so the
	; preview and the engine permanently disagreed about the expansion window.
	ResolvedDelay := 0
	try {
		Resolved := HotstringsResolve("personal", SectionName)
		if (Resolved.Delay != "")
			ResolvedDelay := Resolved.Delay
	} catch as DelayErr {
		try LoggerWarn("PersonalToml", "Could not resolve the expansion delay for section '{1}': {2}. Registering without a time gate.", SectionName, DelayErr.Message)
	}
	; Fence the complete clear + registration batch without holding Critical over
	; it. Hook/timer callbacks may run, but the matcher fails closed until the
	; outermost transition publishes a complete generation. This also invalidates
	; already-visible decisions before the first old Spec is removed.
	HSE_BeginRegistryTransition()
	try {
		HSE_ClearGroupForReload(Group)
		if !SectionEnabled {
			try LoggerDebug("PersonalToml", "ReloadPersonalSection: '{1}' is disabled — old registrations were removed and no live registration was published.", SectionName)
		} else {
			for E in Data["sections"][SectionName]["entries"] {
				; Turned off in the editor: kept in the file, never registered, as at boot.
				if !E.Get("enabled", true)
					continue
				; A template entry is admitted as at boot (HS_EntryApplyAction):
				; compiled once, or skipped with its reason, never typed with its braces.
				Compiled := 0
				if E.Get("template", false) || HsTplHasSeveral(E) {
					Compiled := HsTplAdmitEntry(E["output"], E.Get("template", 0), E.Has("action"), &TemplateRefusal, E)
					if !IsObject(Compiled) {
						try LoggerWarn("PersonalToml", "Section [{1}]: a template entry is skipped ({2} at {3}); it is never typed with its braces.",
							SectionName, TemplateRefusal["reason"], TemplateRefusal["pos"])
						continue
					}
				}
				Trigger := StrReplace(E["trigger"], "★", ScriptInformation["MagicKey"])
				Output := E["output"]
				Flags := ""
				if E["auto_expand"]
					Flags .= "*"
				if !E["is_word"]
					Flags .= "?"
				if E.Has("is_case_sensitive_strict") and E["is_case_sensitive_strict"]
					Flags .= "C"
				; Collision priority: the individual per-hotstring override when set,
				; otherwise the personal source default (50). Passing Category + Priority
				; mirrors the boot loader so a live editor reload registers personal
				; hotstrings at the same tier they get at startup.
				EntryPriority := (E.Has("priority") and E["priority"] != "")
					? E["priority"]
					: _HSE_SourcePriority("personal")
				Options := Map(
					"TimeActivationSeconds", ResolvedDelay,
					"FinalResult", E["final_result"],
					"Category", "personal",
					; Category + Section derive the same group cleared above.
					"Section", SectionName,
					"Priority", EntryPriority,
				)
				; The writer refused any other action fields; an action entry is
				; final, as the boot loader registers it (HS_EntryApplyAction).
				Action := HS_EntryActionFields(E, &ActionRefusal)
				if IsObject(Action) {
					Options["Action"] := Action
					Options["FinalResult"] := true
				}
				if IsObject(Compiled) {
					Options["Template"] := Compiled
					Options["OnlyText"] := true
					Options["FinalResult"] := true
				}
				HSE_RegisterFromTomlFlags(
					E["is_case_sensitive"], Flags, Trigger, Output, Options)
			}
		}
	} finally {
		HSE_EndRegistryTransition()
	}
	; The engine registry has just been rewritten in place. The tooltip now asks
	; that registry directly, so this rebuild is no longer a correctness fence;
	; it refreshes only the auxiliary near-miss catalogue used by keystats ROI.
	;
	; The resync belongs HERE rather than in the two save handlers: this is the
	; function that mutates the engine registry, so pairing the two makes the
	; guarantee hold for every caller instead of for the callers someone
	; remembered.
	global HS_PERSONAL_RELOAD_INDEX_DELAY_MS
	if IsSet(HotstringPrefixWatcherRebuildIndex) {
		try {
			SetTimer(HotstringPrefixWatcherRebuildIndex, -HS_PERSONAL_RELOAD_INDEX_DELAY_MS)
			try LoggerDebug("PersonalToml", "Preview-index resync armed after reloading '{1}'.", SectionName)
		} catch as ResyncErr {
			; A silent failure here would leave near-miss analytics stale, so it
			; must name itself even though live preview correctness is unaffected.
			try LoggerError("PersonalToml", "Could not arm the preview-index resync after reloading '{1}': {2}", SectionName, ResyncErr.Message)
		}
	}
}
