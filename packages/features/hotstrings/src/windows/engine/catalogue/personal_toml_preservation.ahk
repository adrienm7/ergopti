; hotstrings/engine/catalogue/personal_toml_preservation.ahk

; ==============================================================================
; MODULE: Personal TOML Source Preservation
; DESCRIPTION:
; Replace only the rows projected by the personal editor. Foreign assignments,
; metadata and comments retain their physical source ownership.
; ==============================================================================

#Requires AutoHotkey v2.0

; A typed fallback admits ordinary rows with additional inline members while
; leaving shorthand and incomplete records outside the editor's ownership. An
; action entry (action_entry.ahk) may leave out its output and its flags, which
; read as "" and false, as the shared reader does; one with refused action
; fields stays outside.
; Any line can come here, a broken one included: a value that is no table, a
; missing field and a flag that is no true or false (it has no .Value) throw,
; and such a line is no row.
_PersonalTomlTypedEntry(Line, LineIndex) {
	Position := 1
	try {
		Parts := TOML_ParseKeyPath(_TOML_DocumentToken(Line, &Position, "="), true)
		Value := _TOML_DocumentValue(_TOML_DocumentToken(Line, &Position, ""))
		Action := HS_EntryActionFields(Value, &ActionRefusal)
		if IsObject(Action) {
			if !Value.Has("output")
				Value["output"] := ""
			for Field in ["is_word", "auto_expand", "is_case_sensitive", "final_result"]
				if !Value.Has(Field)
					Value[Field] := TOML_Bool(false)
		}
		if Parts.Length != 1 || ActionRefusal != "" || !(Value["output"] is String) || !HsTplResultsSaveable(Value)
			|| (Value.Has("priority") && !HotstringsTryPriority(Value["priority"], &Priority))
			return false
		Entry := Map("trigger", Parts[1], "output", Value["output"],
			"line_index", LineIndex, "priority", Value.Get("priority", ""),
			"is_case_sensitive_strict", Value.Has("is_case_sensitive_strict")
				? Value["is_case_sensitive_strict"].Value : false)
		for Field in ["is_word", "auto_expand", "is_case_sensitive", "final_result"]
			Entry[Field] := Value[Field].Value
		if Value.Has("template")
			Entry["template"] := Value["template"].Value
		if Value.Has("enabled")
			Entry["enabled"] := Value["enabled"].Value
		for Field in ["alternatives", "pick"]
			if Value.Has(Field)
				Entry[Field] := Value[Field]
		; The editor's shape: erase_trigger only when the trigger is kept.
		if IsObject(Action) {
			Entry["action"] := Action["action"]
			if Action.Has("workflow")
				Entry["workflow"] := Action["workflow"]
			if !Action["erase_trigger"]
				Entry["erase_trigger"] := false
		}
		return Entry
	} catch {
		; This reader projects only admitted rows; the whole-document writer
		; separately rejects malformed source rather than replacing it.
		return false
	}
}

_PersonalTomlEntryValue(Entry, Previous) {
	Value := Previous is Map ? Previous.Clone() : _TOML_DocumentTable()
	Value["output"] := Entry["output"]
	for Field in ["is_word", "auto_expand", "is_case_sensitive", "final_result"]
		Value[Field] := TOML_Bool(Entry[Field])
	if Entry.Get("is_case_sensitive_strict", false)
		Value["is_case_sensitive_strict"] := TOML_Bool(true)
	else if Value.Has("is_case_sensitive_strict")
		Value.Delete("is_case_sensitive_strict")
	; The opt-in output template is written only when set; a source row that
	; spelled `template = false` keeps it so an untouched row stays byte-equal.
	if Entry.Get("template", false)
		Value["template"] := TOML_Bool(true)
	else if Value.Has("template") && !(Value["template"] is TOML_Bool && !Value["template"].Value)
		Value.Delete("template")
	; The other results are the editor's: removing the last one drops the list.
	for Field in ["alternatives", "pick"] {
		if Value.Has(Field)
			Value.Delete(Field)
		if Entry.Has(Field) && !(Entry[Field] is Array && !Entry[Field].Length)
			Value[Field] := Entry[Field]
	}
	if Entry.Get("priority", "") != ""
		Value["priority"] := Entry["priority"]
	else if Value.Has("priority")
		Value.Delete("priority")
	; An entry the user turned off; written only when off.
	if !Entry.Get("enabled", true)
		Value["enabled"] := TOML_Bool(false)
	else if Value.Has("enabled")
		Value.Delete("enabled")
	; An action entry writes its action and workflow, and erase_trigger only
	; when false; clearing the action drops all three.
	for Field in ["action", "workflow", "erase_trigger"]
		if Value.Has(Field)
			Value.Delete(Field)
	Action := HS_EntryActionFields(Entry, &ActionRefusal)
	if ActionRefusal != ""
		throw ValueError("invalid-personal-row")
	if IsObject(Action) {
		Value["action"] := Action["action"]
		if Action.Has("workflow")
			Value["workflow"] := Action["workflow"]
		if !Action["erase_trigger"]
			Value["erase_trigger"] := TOML_Bool(false)
	}
	return Value
}

; The other results as the file stores them, spelled like a template output.
_PersonalTomlNormaliseResults(Texts) {
	Stored := []
	for Item in Texts
		Stored.Push(NormaliseOutput(Item, true))
	return Stored
}

; Whether a row read back holds the other results and the mode of the wanted row.
_PersonalTomlSameResults(Entry, Actual) {
	if Entry.Get("pick", "") != Actual.Get("pick", "")
		return false
	Wanted := Entry.Get("alternatives", [])
	Found := Actual.Get("alternatives", [])
	return TOML_SameValue(Wanted, Found) || TOML_SameValue(_PersonalTomlNormaliseResults(Wanted), Found)
}

; The line of one row. Original is the row it replaces, 0 for a new one.
_PersonalTomlRenderEntry(Entry, Original, Eol) {
	Previous := Original is Object ? Original.Value : 0
	Value := _PersonalTomlEntryValue(Entry, Previous)
	if Original is Object && TOML_SameValue(Value, Previous)
		return Original.Text
	Value["output"] := NormaliseOutput(Value["output"], Entry.Get("template", false) ? true : false)
	if Value.Has("alternatives")
		Value["alternatives"] := _PersonalTomlNormaliseResults(Value["alternatives"])
	; Known fields keep the native reader's canonical order. Unknown fields
	; remain typed data, including nested inline tables and literal dotted keys.
	Members := []
	for Field in ["output", "is_word", "auto_expand", "is_case_sensitive", "final_result",
			"is_case_sensitive_strict", "template", "alternatives", "pick", "priority", "action", "workflow", "erase_trigger", "enabled"] {
		if Value.Has(Field)
			Members.Push(Field . " = " . TOML_RenderValue(Value[Field]))
	}
	for Field, Child in Value {
		if !InStr("|output|is_word|auto_expand|is_case_sensitive|final_result|is_case_sensitive_strict|template"
				. "|alternatives|pick|priority|action|workflow|erase_trigger|enabled|", "|" . Field . "|")
			Members.Push(TOML_RenderKey(Field) . " = " . TOML_RenderValue(Child))
	}
	Tail := Eol
	if Original is Object
		Tail := _PersonalTomlLineTail(Original.Text)
	; Always a quoted key, like the macOS and Linux writers: a bare `par = {...}`
	; is valid TOML, but it is not the row shape every shipped file uses.
	return TOML_RenderString(Entry["trigger"]) . " = { " . ArrayJoin(Members, ", ") . " }" . Tail
}

_PersonalTomlAppendSource(&Content, Text, Eol) {
	if Text == ""
		return
	if Content != "" && Content != Chr(0xFEFF) && !TOML_EndsWithLineBreak(Content)
		Content .= Eol
	Content .= Text
}

; The source model is read from these exact bytes rather than a mutable cache.
; Explicit deletion owns displayed rows and headers, never hidden assignments.
_PersonalTomlPreserveModel(Source, Data, Order) {
	Source := _PersonalTomlJoinNames(Source)
	Document := TOML_ParseDocument(Source, &Records, &Physical)
	Projected := ReadPersonalToml(, , Source)
	Eol := TOML_AddedLineBreak(Source)
	Groups := Map(), ProjectedLines := Map(), DesiredSections := Map()
	for Name, Section in Data["sections"]
		DesiredSections[StrLower(Name)] := Section
	for Name, Section in Projected["sections"] {
		Group := { Name: Name, Rows: [], Headers: [], Foreign: false,
			Originals: Map(), Desired: Map(), Rendered: [], NewRows: [] }
		Groups[Name] := Group
		for Entry in Section["entries"]
			ProjectedLines[Entry["line_index"]] := Entry
	}
	LineIndex := 1, RecordIndex := 0, Current := 0
	for Index, Row in Physical {
		if Row.Kind == "opaque"
			throw ValueError("unclassified-personal-source")
		if Row.Kind == "header" {
			Parts := TOML_ParseKeyPath(Row.Section)
			for Name, Group in Groups {
				Prefix := TOML_ParseKeyPath(Group.HasOwnProp("SourceName") ? Group.SourceName : Name)
				if Parts.Length <= Prefix.Length
					continue
				Descendant := true
				for PartIndex, Part in Prefix {
					if !(Part == Parts[PartIndex])
						Descendant := false
				}
				if Descendant
					Group.Foreign := true
			}
			Current := SubStr(Trim(Row.Text), 1, 2) == "[[" && Groups.Has(StrLower(Row.Section))
				? Groups[StrLower(Row.Section)] : 0
			if Current is Object {
				if Current.HasOwnProp("SourceName") && !(Current.SourceName == Row.Section)
					throw ValueError("ambiguous-personal-section-owner")
				Current.SourceName := Row.Section
				Current.Headers.Push(Index)
			}
		}
		if Current is Object
			Current.Last := Index
		if Row.Kind == "assignment" {
			RecordIndex += 1
			if Current is Object {
				if ProjectedLines.Has(LineIndex) {
					Entry := ProjectedLines[LineIndex]
					Trigger := Entry["trigger"]
					if Current.Originals.Has(Trigger)
						throw ValueError("duplicate-personal-trigger")
					Original := { Index: Index, Text: Row.Text, Value: Records[RecordIndex].Value, Trigger: Trigger }
					Current.Originals[Trigger] := Original
					Current.Rows.Push(Original)
				} else
					Current.Foreign := true
			}
		}
		LineIndex += StrSplit(TOML_LoneReturnsAsLineFeeds(Row.Text), "`n").Length - 1
	}
	for Name, Group in Groups {
		if !DesiredSections.Has(Name) {
			if Group.Foreign
				throw ValueError("unowned-personal-section")
			continue
		}
		for Entry in DesiredSections[StrLower(Name)]["entries"] {
			Trigger := Entry["trigger"]
			if Group.Desired.Has(Trigger)
				throw ValueError("duplicate-personal-trigger")
			Group.Desired[Trigger] := Entry
			Original := Group.Originals.Get(Trigger, 0)
			Group.Rendered.Push(_PersonalTomlRenderEntry(Entry, Original, Eol))
			if !(Original is Object)
				Group.NewRows.Push(_PersonalTomlRenderEntry(Entry, 0, Eol))
		}
		if Group.Foreign {
			Expected := []
			for Original in Group.Rows {
				if Group.Desired.Has(Original.Trigger)
					Expected.Push(Original.Trigger)
			}
			for Entry in DesiredSections[StrLower(Name)]["entries"] {
				if !Group.Originals.Has(Entry["trigger"])
					Expected.Push(Entry["trigger"])
			}
			for Index, Entry in DesiredSections[StrLower(Name)]["entries"] {
				if !(Entry["trigger"] == Expected[Index])
					throw ValueError("unowned-personal-order")
			}
		}
	}
	; What stands in place of a line, "" for nothing. A section the editor shows
	; whole is written again under its first header; one that holds foreign data
	; keeps its lines where they are, and is never one the user removed.
	Replacements := Map(), After := Map()
	for Name, Group in Groups {
		for Original in Group.Rows
			Replacements[Original.Index] := !Group.Desired.Has(Original.Trigger) ? _PersonalTomlRetiredComment(Original.Text)
				: Group.Foreign ? _PersonalTomlRenderEntry(Group.Desired[Original.Trigger], Original, Eol) : ""
		if Group.Foreign
			After[Group.Last] := Group.NewRows
		else {
			for Index, Header in Group.Headers {
				if !DesiredSections.Has(Name) || Index > 1
					Replacements[Header] := _PersonalTomlRetiredComment(Physical[Header].Text)
			}
			After[Group.Headers[1]] := Group.Rendered
		}
	}
	Content := SubStr(Source, 1, 1) == Chr(0xFEFF) ? Chr(0xFEFF) : ""
	for Index, Row in Physical {
		_PersonalTomlAppendSource(&Content, Replacements.Get(Index, Row.Text), Eol)
		if After.Has(Index) {
			for Text in After[Index]
				_PersonalTomlAppendSource(&Content, Text, Eol)
		}
	}
	for Name in Order {
		if Groups.Has(StrLower(Name))
			continue
		_PersonalTomlAppendSource(&Content, "[[" . Name . "]]" . Eol, Eol)
		for Entry in DesiredSections[StrLower(Name)]["entries"]
			_PersonalTomlAppendSource(&Content, _PersonalTomlRenderEntry(Entry, 0, Eol), Eol)
	}
	Updates := [{ Section: "_meta", Key: "sections_order", Value: Order }]
	if Source == ""
		Updates.Push({ Section: "_meta", Key: "description",
			Value: Data.Get("meta_description", t("editor.hotstrings.meta_desc")) })
	for Name in Order {
		Path := ["_meta", "sections", Name]
		Parent := _TOML_DocumentLookup(Document, Path)
		Nested := Parent["found"] && Parent["value"] is Map
		Stored := Parent
		if Nested {
			Stored := _TOML_DocumentLookup(Document, ["_meta", "sections", Name, "description"])
			; A flat inline description map has no visible description leaf.
			; Ordinary section-override tables may acquire a new visible leaf.
			if !Stored["found"] {
				for Record in Records {
					if TOML_SameValue(Record.Path, Path) {
						Stored := Parent
						break
					}
				}
			}
		}
		Description := Data["sections"][Name]["description"]
		if Stored["found"] && !(Stored["value"] is String) {
			Fallback := Projected["sections"].Has(StrLower(Name))
				? Projected["sections"][StrLower(Name)]["description"] : StrLower(Name)
			if !(Description == Fallback)
				throw ValueError("unowned-personal-description")
			continue
		}
		if Nested
			Updates.Push({ Section: "_meta.sections." . TOML_RenderKey(Name), Key: "description", Value: Description })
		else
			Updates.Push({ Section: "_meta.sections", Key: Name, Value: Description })
	}
	_PersonalTomlMetadataRowsAvailable(Document, Updates)
	Candidate := TOML_BuildConfigDocumentCandidate(Content, Updates, [])["content"]
	; Read back what is about to be written: a row it does not give is a refusal.
	Check := ReadPersonalToml(, , Candidate)
	for Name in Order {
		Actual := Check["sections"][StrLower(Name)]["entries"]
		Wanted := DesiredSections[StrLower(Name)]["entries"]
		if Actual.Length != Wanted.Length
			throw ValueError("personal-projection-mismatch")
		for Index, Entry in Wanted {
			for Field in ["trigger", "is_word", "auto_expand", "is_case_sensitive", "final_result"] {
				if !(Entry[Field] == Actual[Index][Field])
					throw ValueError("personal-projection-mismatch")
			}
			if !(Entry["output"] == Actual[Index]["output"])
					&& !(NormaliseOutput(Entry["output"], Entry.Get("template", false) ? true : false) == Actual[Index]["output"])
				throw ValueError("personal-projection-mismatch")
			if Entry.Get("is_case_sensitive_strict", false) != Actual[Index].Get("is_case_sensitive_strict", false)
					|| (Entry.Get("template", false) ? true : false) != (Actual[Index].Get("template", false) ? true : false)
					|| Entry.Get("priority", "") != Actual[Index].Get("priority", "")
					|| !_PersonalTomlSameResults(Entry, Actual[Index])
				throw ValueError("personal-projection-mismatch")
		}
	}
	return Candidate
}

; Folded aliases are foreign data. A canonical neighboring leaf would otherwise
; become ambiguous for the native consumers that normalize metadata names.
_PersonalTomlMetadataRowsAvailable(Document, Updates) {
	for Update in Updates {
		Target := _TOML_ConfigPath(Update.Section, Update.Key)
		Node := Document
		for Part in Target {
			if !(Node is Map)
				break
			for Key, Value in Node {
				if StrLower(Key) == StrLower(Part) && !(Key == Part)
					throw ValueError("ambiguous-personal-metadata")
			}
			if !Node.Has(Part)
				break
			Node := Node[Part]
		}
	}
}

; What follows the value or the header of a line: spaces, a comment and the line
; break. A hash inside a text is no comment.
_PersonalTomlLineTail(Text) {
	Position := 1
	_TOML_DocumentToken(Text, &Position, "", , , &LastPosition)
	return SubStr(Text, LastPosition + 1)
}

; The UI deletes a displayed row or section. The comment behind it is user data
; and survives as a standalone comment; "" when there is none.
_PersonalTomlRetiredComment(Text) {
	Tail := _PersonalTomlLineTail(Text)
	return SubStr(LTrim(Tail, " `t"), 1, 1) == "#" ? Tail : ""
}

; The editor writes the name of a section as « words = "Name" » under
; [_meta.sections], a setting of the section goes under [_meta.sections.words]:
; the two together are no TOML. The name then moves into the table, where every
; driver reads it too. A table that has a name keeps its own.
; @param {String} Content The text of the file.
; @returns {String} The same text, its names joined.
_PersonalTomlJoinNames(Content) {
	Lines := StrSplit(Content, "`n"), Names := Map(), Tables := Map(), Named := Map()
	Zone := ""
	for Index, Line in Lines {
		Header := TOML_StripInlineComment(Trim(Line, " `t`r"))
		if (SubStr(Header, 1, 1) == "[") {
			Zone := Header
			if RegExMatch(Header, "^\[_meta\.sections\.([A-Za-z0-9_-]+)\]$", &Table)
				Tables[Zone] := { Name: Table[1], Index: Index }
		} else if (Zone == "[_meta.sections]" && RegExMatch(Line, "^\s*([" . Chr(34) . "']?)([A-Za-z0-9_-]+)\1\s*=\s*", &Pair))
			Names[Pair[2]] := { Index: Index, Text: SubStr(Line, StrLen(Pair[0]) + 1) }
		else if Tables.Has(Zone) && RegExMatch(Line, "^\s*description\s*=")
			Named[Zone] := Zone
	}
	Removed := Map()
	for Zone, Table in Tables {
		if !Names.Has(Table.Name)
			continue
		Name := Names[Table.Name]
		Removed[Name.Index] := Name.Index
		if !Named.Has(Zone)
			Lines[Table.Index] .= "`ndescription = " . Name.Text
	}
	Kept := []
	for Index, Line in Lines
		if !Removed.Has(Index)
			Kept.Push(Line)
	return ArrayJoin(Kept, "`n")
}
