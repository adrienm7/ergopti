; settings/engine/migration/migrate_respell.ahk

; ==============================================================================
; MODULE: Config Migration Respelling
; DESCRIPTION:
; Gives the migration ops the plain spelling of the tables they address. The
; flat op model reads a ``[header]`` path and one bare key inside it, so a hand
; edit naming the same table with dotted keys (``[hotstrings]`` then
; ``autocorrection.names.enabled = false``), an inline table or quoted
; segments was invisible to every op: the file was stamped current with the
; retired values still in place. Before the steps run, each such spelling
; related to a section a pending op names becomes plain headers. The Lua
; counterpart is _shared/settings/engine/migration/respell.lua.
;
; FEATURES & RATIONALE:
; 1. Whole subtrees. A respelled root is the shortest path the hand edit opens:
;    the header plus the first dotted segment, the inline table, the quoted
;    header, or the header holding a quoted key. Every header and record below
;    it is cut and its decoded subtree is appended as headers, so no remaining
;    record can define a table that a new header declares again.
; 2. Values keep their tokens. A one-line leaf keeps its source text; an inline
;    table opens into headers only on the way to an addressed section, any
;    other stays the inline value the ops see.
; 3. Proven, never guessed. The respelled source must parse to exactly the
;    original document, or the plan fails before any write.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Addresses =======
; ============================
; ============================

; The ops that address a plain table path through ``section`` and
; ``to_section``; rebuild_map addresses the map below ``section.key``. The other
; ops own their source shapes (chord tables, variant witnesses, companions,
; prefixes) and keep them byte for byte.
_ConfigMigrateRespelledOps() {
	static Ops := Map("rename", true, "copy_if_absent", true, "delete", true, "delete_when", true,
		"map_value", true, "set_if_absent", true, "set_if_absent_when", true)
	return Ops
}

; The sections the steps a file still needs address, from their ops:
; Map("tables", Set, "sources", Set) of section paths; a source is a section an
; op reads.
ConfigMigrateRespellAddressed(Registry, Driver, FromVersion) {
	Tables := Map(), Sources := Map()
	for Step in Registry["steps"] {
		if (Step["from"] < FromVersion) || !Step["drivers"].Has(Driver)
			continue
		for Op in Step["ops"] {
			; The bare identifiers below a rebuilt map are dotted keys: they become
			; headers the op reads. A map already written as one inline value is
			; no source and stays as written.
			if Op["op"] == "rebuild_map" {
				Tables[Op["section"] . "." . Op["key"]] := true
				continue
			}
			if !_ConfigMigrateRespelledOps().Has(Op["op"])
				continue
			; set_if_absent only writes its section: a value already there, inline
			; included, is the user's and stays as written.
			if Op["op"] != "set_if_absent" && Op["op"] != "set_if_absent_when"
				Sources[Op["section"]] := true
			for Condition in Op.Get("when", []) {
				if !Condition.Has("file")
					Sources[Condition["section"]] := Tables[Condition["section"]] := true
			}
			Tables[Op["section"]] := true
			Tables[Op.Has("to_section") ? Op["to_section"] : Op["section"]] := true
		}
	}
	return Map("tables", Tables, "sources", Sources)
}

; Whether Path is Prefix or lies below it.
_ConfigMigrateRespellUnder(Path, Prefix) {
	return Path == Prefix || SubStr(Path, 1, StrLen(Prefix) + 1) == Prefix . "."
}

; Whether Path lies on or below a section of Set, or above one.
_ConfigMigrateRespellRelated(Path, Set) {
	for Section in Set {
		if _ConfigMigrateRespellUnder(Path, Section) || _ConfigMigrateRespellUnder(Section, Path)
			return true
	}
	return false
}

; Whether Path is a section of Set or lies above one.
_ConfigMigrateRespellOpens(Path, Set) {
	for Section in Set {
		if _ConfigMigrateRespellUnder(Section, Path)
			return true
	}
	return false
}

_ConfigMigrateRespellPath(Parts) {
	Path := ""
	for Part in Parts
		Path .= (A_Index == 1 ? "" : ".") . TOML_RenderKey(Part)
	return Path
}

_ConfigMigrateRespellExtend(Parts, Name) {
	Out := Parts.Clone()
	Out.Push(Name)
	return Out
}





; ==========================
; ==========================
; ======= 2/ Respell =======
; ==========================
; ==========================

; Every map inside an inline value is a value too.
_ConfigMigrateRespellMark(Value, Inline) {
	if Value is Map {
		Inline[Value] := true
		for , Child in Value
			_ConfigMigrateRespellMark(Child, Inline)
	} else if Value is Array {
		for Child in Value
			_ConfigMigrateRespellMark(Child, Inline)
	}
}

; Appends the headers of one subtree to Out.
_ConfigMigrateRespellEmit(Parts, Node, Tables, Inline, Tokens, Eol, &Out) {
	Values := [], Children := []
	for Name, Child in Node {
		if (Child is Map) && (!Inline.Has(Child)
				|| _ConfigMigrateRespellOpens(_ConfigMigrateRespellPath(_ConfigMigrateRespellExtend(Parts, Name)), Tables))
			Children.Push(Name)
		else
			Values.Push(Name)
	}
	if Values.Length || !Children.Length {
		Out .= "[" . _ConfigMigrateRespellPath(Parts) . "]" . Eol
		for Name in Values {
			Text := Tokens.Has(Node) && Tokens[Node].Has(Name) ? Tokens[Node][Name] : TOML_RenderValue(Node[Name])
			Out .= TOML_RenderKey(Name) . " = " . Text . Eol
		}
		Out .= Eol
	}
	for Name in Children
		_ConfigMigrateRespellEmit(_ConfigMigrateRespellExtend(Parts, Name), Node[Name], Tables, Inline, Tokens, Eol, &Out)
}

; Rewrites every hand-edited spelling of an addressed table into headers.
; Returns Source itself when nothing needs respelling; throws when the source
; cannot be respelled exactly.
ConfigMigrateRespell(Source, Addressed) {
	Bom := SubStr(Source, 1, 1) == Chr(0xFEFF) ? Chr(0xFEFF) : ""
	Body := Bom != "" ? SubStr(Source, 2) : Source
	Document := TOML_ParseDocument(Body, &Records, &Physical)
	Image := ""
	for Item in Physical
		Image .= Item.Text
	if !(Image == Body)
		throw Error("the configuration has no exact physical image to respell")
	Tables := Addressed["tables"], Sources := Addressed["sources"]
	Inline := Map(), Tokens := Map(), Roots := [], Items := []
	HeaderParts := [], HeaderArray := false, RecordIndex := 0
	for Item in Physical {
		Entry := { Text: Item.Text, Parts: 0 }
		Items.Push(Entry)
		if Item.Kind == "header" {
			HeaderParts := TOML_ParseKeyPath(Item.Section, true)
			HeaderArray := RegExMatch(Item.Text, "^[ \t]*\[\[") != 0
			Entry.Parts := HeaderParts
			Path := _ConfigMigrateRespellPath(HeaderParts)
			if !HeaderArray && !(RegExReplace(Item.Section, "\s", "") == Path)
					&& _ConfigMigrateRespellRelated(Path, Tables)
				Roots.Push(HeaderParts)
			continue
		}
		if Item.Kind != "assignment"
			continue
		RecordIndex += 1
		Record := Records[RecordIndex]
		Entry.Parts := Record.Path
		if Record.Value is Map
			_ConfigMigrateRespellMark(Record.Value, Inline)
		else if !RegExMatch(Record.Raw, "[#\r\n]") {
			if !Tokens.Has(Record.Owner)
				Tokens[Record.Owner] := Map()
			Tokens[Record.Owner][Record.Key] := Record.Raw
		}
		if HeaderArray
			continue
		Path := _ConfigMigrateRespellPath(Record.Path)
		if Record.Path.Length - HeaderParts.Length > 1 {
			if _ConfigMigrateRespellRelated(Path, Tables)
				Roots.Push(_ConfigMigrateRespellExtend(HeaderParts, Record.Path[HeaderParts.Length + 1]))
		} else if (Record.Value is Map) && _ConfigMigrateRespellOpens(Path, Sources)
			Roots.Push(Record.Path)
		else if HeaderParts.Length
				&& !(_ConfigMigrateRecordAssignmentKey(Trim(Item.Text, " `t`r`n")) == TOML_RenderKey(Record.Key))
				&& _ConfigMigrateRespellRelated(Path, Tables)
			Roots.Push(HeaderParts)
	}
	if !Roots.Length
		return Source

	; Only the outermost roots: an inner one is cut and rebuilt with its parent.
	Kept := [], KeptPaths := [], Longest := 0
	for Root in Roots
		Longest := Max(Longest, Root.Length)
	loop Longest {
		Length := A_Index
		for Root in Roots {
			if Root.Length != Length
				continue
			Path := _ConfigMigrateRespellPath(Root)
			Inside := false
			for Other in KeptPaths {
				if _ConfigMigrateRespellUnder(Path, Other) {
					Inside := true
					break
				}
			}
			if Inside
				continue
			Found := _TOML_DocumentLookup(Document, Root)
			if !Found["found"] || !(Found["value"] is Map)
				throw Error("the hand-edited table [" . Path . "] cannot be respelled")
			Kept.Push(Root)
			KeptPaths.Push(Path)
		}
	}

	Eol := InStr(Body, "`r`n") ? "`r`n" : "`n"
	Candidate := ""
	for Entry in Items {
		Cut := false
		if Entry.Parts is Array {
			Path := _ConfigMigrateRespellPath(Entry.Parts)
			for Root in KeptPaths {
				if _ConfigMigrateRespellUnder(Path, Root) {
					Cut := true
					break
				}
			}
		}
		if !Cut
			Candidate .= Entry.Text
	}
	if Candidate != "" && SubStr(Candidate, -1) != "`n"
		Candidate .= Eol
	Blocks := ""
	for Root in Kept
		_ConfigMigrateRespellEmit(Root, _TOML_DocumentLookup(Document, Root)["value"], Tables, Inline, Tokens, Eol, &Blocks)
	Candidate .= (Candidate != "" ? Eol : "") . Blocks
	if !TOML_SameValue(Document, TOML_ParseDocument(Candidate))
		throw Error("the respelled hand-edited tables would not read back as the same configuration")
	return Bom . Candidate
}
