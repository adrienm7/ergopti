; hotstrings/engine/catalogue/personal_file_controls.ahk

; ==============================================================================
; MODULE: Additional Personal TOML Controls
; DESCRIPTION:
; Explicit native adoption, independent file/section gates and conditional source
; metadata publication. Generic TOML provenance never grants this capability.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\..\_shared\hotstrings\data\catalogue\personal_scope.ahk

/** Owns the current additional-file catalogue and its closed native capabilities. */
class PersonalFileControls {
	static owners := Map()
	static inventory := []

	/** Read physical identity from an open handle, including hard-link aliases. */
	static Physical(Path) {
		Handle := FSOpenReadStrict(Path)
		if !IsObject(Handle)
			throw Error("The personal hotstring file is unreadable.")
		try {
			Snapshot := FSHandleSnapshot(Handle.Handle)
			if !Snapshot.Get("ok", false)
				throw Error("The personal hotstring file identity is unavailable.")
			return Snapshot["volume"] . ":" . Snapshot["index_high"] . ":" . Snapshot["index_low"]
		} finally Handle.Close()
	}

	/** The text the line readers scan: no BOM, one form of text. Ownership and every
	 * write keep the exact source. */
	static ParseContent(Content) {
		return TOML_OneLineTexts(SubStr(Content, 1, 1) == Chr(0xFEFF) ? SubStr(Content, 2) : Content)
	}

	/** Decode quoted native section identifiers without splitting a literal dotted name.
	 * A name TOML refuses bare is taken as it is written, as in the personal file. */
	static SectionName(Raw) {
		try Parts := TOML_ParseKeyPath(Trim(Raw), true)
		catch
			return StrLower(Trim(Raw))
		return Parts.Length == 1 ? StrLower(Parts[1]) : StrLower(Trim(Raw))
	}

	static IsKeyPath(Raw) {
		try return TOML_ParseKeyPath(Raw, true).Length > 0
		catch
			return false
	}

	/** Build native evidence; no menu rendering or descriptor alone performs adoption. */
	static Scan() {
		Candidates := [], Packs := HS_EnumeratePersonalExtFiles()
		for Pack in Packs {
			Candidate := Map("source", Pack["PersonalSource"], "path", _ConfigWriteLeaseKey(Pack["Path"]))
			try {
				Candidate["physical"] := this.Physical(Pack["Path"])
				Pack["content"] := FSReadUtf8Exact(Pack["Path"])
				if !(Pack["content"] is String) || this.Physical(Pack["Path"]) != Candidate["physical"]
					throw Error("The personal source receipt changed during discovery.")
			}
			catch {
				; A file in another encoding reads as no text: its reason is that, not
				; what the parser would say of the missing text.
				Pack["unreadable"] := true, Pack["content"] := ""
			}
			Candidates.Push(Candidate)
		}
		; The primary file has its own gate. An additional hard-link alias cannot
		; acquire metadata authority over that already owned source.
		global ScriptInformation
		Primary := ScriptInformation.Get("PersonalTomlPath", "")
		PrimaryPresent := false
		if Primary != ""
			PrimaryPresent := FSStrictExists(Primary)
		if PrimaryPresent {
			; Refuse discovery if the already owned primary identity cannot be
			; reserved: skipping this evidence could authorize a hard-link alias.
			Candidates.Push(Map("source", PersonalFileDescribe(["personal_hotstrings.toml"]),
				"path", _ConfigWriteLeaseKey(Primary), "physical", this.Physical(Primary)))
		}
		Inventory := PersonalScopePlanAdoption(Candidates)
		while Inventory.Length > Packs.Length
			Inventory.Pop()
		for Index, Record in Inventory {
			Record["path"] := Packs[Index]["Path"]
			Record["pack"] := Packs[Index]
			if Packs[Index].Get("unreadable", false) {
				Record["admitted"] := false
				Record["exclusive"] := false
				Record["reason"] := "unreadable-source"
			}
			; The historical native parser folds section names. Do not grant a
			; section gate when two original identifiers collapse to that owner.
			Names := Map(), SourceSection := "", SourceCount := 0
			global HS_TOML_SECTION_HEADER_PATTERN, _HOTSTRING_ENTRY_PATTERN, _HOTSTRING_SIMPLE_ENTRY_PATTERN
			ExactContent := Packs[Index].Get("content", "")
			; A damaged line costs that line alone, and is told when the file is adopted.
			Readable := HotstringReadableSource.Read(ExactContent)
			Record["readable"] := Readable.text, Record["left_out"] := Readable.lines, Record["exact"] := Readable.exact
			if Readable.document {
				; The adopted owner answers every metadata-availability question of
				; this exact content from this one parse. A menu render asks four
				; per section, and reparsing a whole personal file for each one
				; made the tray take seconds to minutes (perf-personal-metadata-2026-10-17).
				Record["parsed"] := Map("content", ExactContent, "document", Readable.document,
					"records", Readable.records, "physical", Readable.physical)
			} else {
				Record["admitted"] := false
				Record["exclusive"] := false
				Record["reason"] := "malformed-source"
			}
			Record["content"] := ExactContent
			loop parse, this.ParseContent(Readable.text), "`n`r" {
				if RegExMatch(TOML_StripInlineComment(Trim(A_LoopField)), HS_TOML_SECTION_HEADER_PATTERN, &Header) {
					Original := Trim(Header[1])
					Folded := this.SectionName(Original)
					; Between single brackets such a name is no header: a list on several lines.
					if !InStr(Header[0], "[[") && !this.IsKeyPath(Original) {
						Record["admitted"] := false
						Record["exclusive"] := false
						Record["reason"] := "unaddressable-section"
						continue
					}
					if TomlIsMetaTable(Original) {
						SourceSection := ""
						continue
					}
					if Names.Has(Folded) && !(Names[Folded] == Original) {
						Record["admitted"] := false
						Record["exclusive"] := false
						Record["reason"] := "ambiguous-section-owner"
					}
					Names[Folded] := Original
					SourceSection := Original
				} else if SourceSection != "" && (RegExMatch(Trim(A_LoopField), _HOTSTRING_ENTRY_PATTERN)
					|| RegExMatch(TOML_StripInlineComment(Trim(A_LoopField)), _HOTSTRING_SIMPLE_ENTRY_PATTERN)) {
					SourceCount += 1
				}
			}
			Record["count"] := SourceCount
			if Candidates[Index].Has("physical")
				Record["physical"] := Candidates[Index]["physical"]
		}
		return Inventory
	}

	/** Adopt every unambiguous discovered route once for this registration generation. */
	static Refresh() {
		global ConfigurationFile
		Inventory := this.Scan(), Owners := Map()
		Content := FileExist(ConfigurationFile) ? FSReadUtf8Exact(ConfigurationFile) : ""
		if !(Content is String)
			throw Error("The personal-file activation configuration is unreadable.")
		; Dynamic choices may be dotted assignments or inline containers. Read
		; their typed semantic tree without publishing another boot snapshot;
		; the unchanged boot file reuses the document the boot admitted.
		Stored := ConfigTomlSourceDocument(Content)
		for Record in Inventory {
			if Record["admitted"] && Record["exclusive"] {
				Owner := PersonalFileAdoptedOwner(Record, Stored)
				Owners[Record["owner"]] := Owner
				HotstringReadableSource.Tell(Record["path"], Record["left_out"])
			}
		}
		this.inventory := Inventory, this.owners := Owners
	}

	/** Return only a capability that belongs to the currently adopted generation. */
	static IsCurrent(Owner) {
		return Owner is PersonalFileAdoptedOwner && this.owners.Has(Owner.id)
			&& this.owners[Owner.id] == Owner
	}

	/** Resolve an internal ID to its exact native route without using display labels. */
	static Path(Id) {
		return this.owners.Has(Id) ? this.owners[Id].path : ""
	}

	/** The menu uses the already adopted snapshot; actions separately rescan admission. */
	static ForPath(Path) {
		Wanted := _ConfigWriteLeaseKey(Path)
		for Id, Owner in this.owners {
			if _ConfigWriteLeaseKey(Owner.path) == Wanted
				return Owner
		}
		return 0
	}

	/** Count active adopted mappings without filesystem I/O in a menu build. */
	static ActiveCount() {
		Count := 0
		for Id, Owner in this.owners
			Count += Owner.ActiveCount()
		return Count
	}

	/**
	 * The identity gate the live engine and the preview share: only a source the
	 * adoption admitted with an exclusive owner is active. A refused source (an
	 * alias of the primary or of another file, an ambiguous or unreadable one)
	 * stays unavailable, as on macOS and Linux; loading it as a whole-file pack
	 * fired the primary's mappings a second time, past the personal category gate.
	 */
	static ActiveOwner(Record) {
		return this.owners.Get(Record["owner"], 0)
	}

	/** Load real native mappings only through their adopted owner. */
	static Register() {
		this.Refresh()
		for Record in this.inventory {
			Pack := Record["pack"]
			Owner := this.ActiveOwner(Record)
			if Owner
				LoadExtTomlFile(Pack["Path"], Pack["Label"], "", Pack["PersonalSource"], Owner)
			else
				LoggerWarn("PersonalFiles", "Personal hotstring file '{1}' is not loaded ({2}): it stays unavailable until its identity is unique and readable.",
					Pack["Path"], Record.Get("reason", "unavailable-owner"))
		}
	}

	/** Project auxiliary previews through the same adopted runtime owner. */
	static BuildPreview(Index, TriggerSet) {
		for Record in this.inventory {
			Pack := Record["pack"]
			if Owner := this.ActiveOwner(Record)
				_RegisterExtPackTriggers(Pack["Path"], Pack["Label"], Index, TriggerSet, "", Pack["PersonalSource"], Owner)
		}
	}
}

/**
 * Whether a raw header names a table ReadMetadata reads: the same key-path test
 * it applies, so the section-filtered parse keeps exactly the tables it used.
 * @param {String} Header - Raw header text of the flat parse.
 * @returns {Boolean} True for `_meta` and every table below it.
 */
_PersonalFileMetadataHeader(Header) {
	try Parts := TOML_ParseKeyPath(Header, true)
	catch
		return false
	; Case-insensitive, as ReadMetadata's own `!=` test.
	return Parts.Length > 0 && Parts[1] = "_meta"
}

/** A captured owner is a generation-bound capability, not a transport descriptor. */
class PersonalFileAdoptedOwner {
	__New(Record, Stored) {
		this.source := PersonalFileDescriptorCopy(Record["source"])
		this.id := Record["owner"], this.path := Record["path"], this.physical := Record["physical"]
		this.content := FSReadUtf8Exact(this.path)
		if !(this.content is String) || !(this.content == Record["content"])
			|| PersonalFileControls.Physical(this.path) != this.physical
			throw Error("The adopted personal source is unreadable.")
		; Discovery parsed exactly these bytes; an owner without that parse was
		; never admitted, so its absence is a contract breach, not a cache miss.
		if !Record.Has("parsed") || !(Record["parsed"]["content"] == this.content)
			throw Error("The adopted personal source has no parse of its admitted content.")
		this.parsed := Record["parsed"]
		this.exact := Record["exact"]
		this.parsedContent := PersonalFileControls.ParseContent(Record["readable"])
		this.config := this.ReadMetadata(this.parsedContent)
		Groups := _TOML_DocumentLookup(Stored, ["hotstrings", "groups"])
		Sections := _TOML_DocumentLookup(Stored, ["hotstrings", "modules", this.id])
		this.groups := Groups.Get("value", 0) is Map ? Groups["value"] : Map()
		this.sections := Sections.Get("value", 0) is Map ? Sections["value"] : Map()
		this.sectionNames := Map(), this.counts := Map(), Current := ""
		global HS_TOML_SECTION_HEADER_PATTERN, _HOTSTRING_ENTRY_PATTERN, _HOTSTRING_SIMPLE_ENTRY_PATTERN
		loop parse, this.parsedContent, "`n`r" {
			if RegExMatch(TOML_StripInlineComment(Trim(A_LoopField)), HS_TOML_SECTION_HEADER_PATTERN, &Match) {
				Name := PersonalFileControls.SectionName(Match[1])
				if !TomlIsMetaTable(Name) {
					this.sectionNames[Name] := Name
					this.counts[Name] := this.counts.Get(Name, 0)
					Current := Name
				} else
					Current := ""
			} else if Current != "" && (RegExMatch(Trim(A_LoopField), _HOTSTRING_ENTRY_PATTERN)
				|| RegExMatch(TOML_StripInlineComment(Trim(A_LoopField)), _HOTSTRING_SIMPLE_ENTRY_PATTERN)) {
				this.counts[Current] += 1
			}
		}
	}

	/** Validate both the capability and the exact source/route before granting a loader port. */
	Authorize(Path, Descriptor) {
		return PersonalFileControls.IsCurrent(this) && PersonalFileDescriptorValid(Descriptor)
			&& Descriptor["id"] == this.id && Path == this.path
	}

	/** Native file/section choices are sparse true-by-default; malformed values refuse. */
	Enabled(Section := "") {
		if !PersonalFileControls.IsCurrent(this)
			return false
		return this.Selected("") && (Section == "" || this.Selected(Section))
	}

	/** Preserve a section's own choice while its containing file is disabled. */
	Selected(Section := "") {
		return Section == "" ? this.Gate(this.groups, this.id) : this.Gate(this.sections, Section)
	}

	/** Count only mappings this runtime snapshot can actually register. */
	ActiveCount() {
		Count := 0
		for Section, Available in this.counts {
			if this.Enabled(Section)
				Count += Available
		}
		return Count
	}

	/** TOML Boolean intent is required; numeric/string lookalikes do not enable a file. */
	Gate(Values, Key) {
		if !Values.Has(Key)
			return PersonalFileDefaultEnabled()
		Value := Values[Key]
		return Value is TOML_Bool && Value.Value
	}

	/** Resolve source metadata after adoption; the package tier never derives from its label. */
	Resolve(Section := "") {
		global GLOBAL_DEFAULT_COLOR, HSE_PRIORITY_PACKAGE
		ConfigFile := this.config
		Sec := ConfigFile.Sections.Get(Section, { Delay: "", Color: "", ShowTooltip: "", Priority: "" })
		; A personal file is the user's own hotstrings: the personal glyph unless
		; its [_meta] declares one. Resolved once per owner, whose metadata is fixed
		; for its generation: this runs per preview candidate on every keystroke.
		if !this.HasOwnProp("glyph")
			this.glyph := _HotstringsResolveGlyph("personal", ConfigFile)
		Glyph := this.glyph
		return { Delay: Sec.Delay != "" ? Sec.Delay : (ConfigFile.Delay != "" ? ConfigFile.Delay : PersonalFileDefaultDelay()),
			Color: Sec.Color != "" ? Sec.Color : (ConfigFile.Color != "" ? ConfigFile.Color : GLOBAL_DEFAULT_COLOR),
			ShowTooltip: Sec.ShowTooltip != "" ? Sec.ShowTooltip : (ConfigFile.ShowTooltip != "" ? ConfigFile.ShowTooltip : true),
			Priority: Sec.Priority != "" ? Sec.Priority : (ConfigFile.Priority != "" ? ConfigFile.Priority : HSE_PRIORITY_PACKAGE),
			HasOverride: false, Glyph: Glyph.Glyph, GlyphNameKey: Glyph.NameKey }
	}

	/** Parse only source metadata, retaining quoted keys and metadata after arrays of tables. */
	ReadMetadata(Content) {
		Config := { Delay: "", Color: "", ShowTooltip: "", Priority: "", Sections: Map() }
		; Only the [_meta] tables are read: decoding every hotstring row of the file
		; as well cost about 130 ms per 35 KB file at each boot.
		Parsed := _ParseTomlFileImpl(this.path, false, false, Content, true, , _PersonalFileMetadataHeader)
		for Header, Fields in Parsed {
			try Parts := TOML_ParseKeyPath(Header, true)
			catch
				continue
			if Parts.Length == 0 || Parts[1] != "_meta"
				continue
			if Parts.Length == 1
				Target := Config
			else if Parts.Length == 3 && Parts[2] == "sections" {
				Name := StrLower(Parts[3])
				if !Config.Sections.Has(Name)
					Config.Sections[Name] := { Delay: "", Color: "", ShowTooltip: "", Priority: "" }
				Target := Config.Sections[Name]
			} else
				continue
			for Key, Value in Fields {
				if Key == "delay" && TickTryDurationMsFromSeconds(Value, &DelayMs)
					Target.Delay := Value
				else if Key == "priority" && HotstringsTryPriority(Value, &Priority)
					Target.Priority := Priority
				else if Key == "show_tooltip" && Value is TOML_Bool
					Target.ShowTooltip := Value.Value
				else if Key == "color" && Value is String
					Target.Color := Value
				else if Parts.Length == 1 && (Key == "glyph" || Key == "glyph_name_key") {
					; Kept as typed: the glyph resolver refuses what is not one symbol.
					GlyphProp := (Key == "glyph") ? "Glyph" : "GlyphNameKey"
					Target.%GlyphProp% := Value
				}
			}
		}
		return Config
	}

	/** Refuse source metadata whose exact spelling aliases a folded native owner. */
	MetadataAvailable(Section, Field, Content := unset) {
		; A setting is written into the whole file, which TOML refuses when a line is damaged.
		if !this.exact
			return false
		Target := Section == "" ? ["_meta"] : ["_meta", "sections", Section]
		try {
			; The owner's own content is immutable for its generation and was parsed
			; once at discovery; only a candidate patch needs a fresh parse.
			if IsSet(Content) {
				Document := TOML_ParseDocument(Content, &Records, &Physical)
				Declared := this.MetadataPaths(Records, Physical)
			} else {
				Document := this.parsed["document"]
				if !this.HasOwnProp("declared")
					this.declared := this.MetadataPaths(this.parsed["records"], this.parsed["physical"])
				Declared := this.declared
			}
			for Parts in Declared.headers {
				if this.FoldedPath(Parts, Target) && !this.ExactPath(Parts, Target)
					return false
			}
			Target.Push(Field)
			Stored := _TOML_DocumentLookup(Document, Target)
			if Stored["blocked"] || (Stored["found"] && !this.MetadataValueValid(Field, Stored["value"]))
				return false
			for Path in Declared.records {
				if this.FoldedPath(Path, Target) && !this.ExactPath(Path, Target)
					return false
			}
			return true
		} catch {
			return false
		}
	}

	/**
	 * The paths of a source that can spell a metadata one: the tables and members
	 * under `_meta`, in any case. A menu asks four fields of every section, and each
	 * question walked every hotstring of the file.
	 */
	MetadataPaths(Records, Physical) {
		Declared := { headers: [], records: [] }
		for Record in Physical {
			if Record.Kind != "header"
				continue
			Parts := TOML_ParseKeyPath(Record.Section, true)
			if StrLower(Parts[1]) == "_meta"
				Declared.headers.Push(Parts)
		}
		for Record in Records {
			if StrLower(Record.Path[1]) == "_meta"
				Declared.records.Push(Record.Path)
		}
		return Declared
	}

	/** Classify stored values before allowing a field's native editor to replace them. */
	MetadataValueValid(Field, Value) {
		if Field == "delay"
			return TickTryDurationMsFromSeconds(Value, &DelayMs)
		if Field == "priority"
			return HotstringsTryPriority(Value, &Priority)
		if Field == "show_tooltip"
			return Value is TOML_Bool
		return Field == "color" && HotstringsIsHexColor(Value)
	}

	/** Compare semantic segments without granting a case-folded writer authority. */
	FoldedPath(Parts, Target) {
		if Parts.Length != Target.Length
			return false
		for Index, Part in Target {
			if StrLower(Parts[Index]) != StrLower(Part)
				return false
		}
		return true
	}

	/** Preserve the original spelling of every owned semantic path segment. */
	ExactPath(Parts, Target) {
		if Parts.Length != Target.Length
			return false
		for Index, Part in Target {
			if !(Parts[Index] == Part)
				return false
		}
		return true
	}

	/** Patch one semantic leaf through the existing lossless document owner; "" removes it. */
	PatchMetadata(Section, Field, Value, Content) {
		if !this.MetadataAvailable(Section, Field, Content)
			throw ValueError("The personal metadata field has an ambiguous source owner.")
		Header := Section == "" ? "_meta" : "_meta.sections." . TOML_RenderKey(Section)
		if (Value is String) && Value == ""
			Row := { Section: Header, Key: Field, Delete: 1 }
		else
			Row := { Section: Header, Key: Field, Value: Field == "show_tooltip" ? TOML_Bool(Value) : Value }
		Candidate := TOML_BuildConfigDocumentCandidate(Content, [Row], [])
		Result := Candidate["content"]
		; The generic configuration owner emits a BOM. Personal sources retain
		; their captured physical encoding posture instead of acquiring one.
		if SubStr(Content, 1, 1) != Chr(0xFEFF) && SubStr(Result, 1, 1) == Chr(0xFEFF)
			Result := SubStr(Result, 2)
		return Result
	}

	/** Recheck discovery, source bytes and physical identity under the scoped publication lease. */
	Recheck() {
		if !PersonalFileControls.IsCurrent(this)
			throw Error("The personal hotstring owner is stale.")
		Admitted := PersonalScopeAdmit(PersonalFileControls.Scan(),
			Map("source", this.source, "owner", this.id, "path", this.path), &Reason)
		if !Admitted || PersonalFileControls.Physical(this.path) != this.physical
			|| !(FSReadUtf8Exact(this.path) == this.content)
			throw Error("The personal hotstring source changed before scoped publication.")
	}

	/**
	 * Publish one gate or validated metadata field with the existing compensated
	 * journal. A metadata Value of "" removes the field, so the file's own value
	 * or the default applies again (maintainer decision of 22 November 2026).
	 */
	Commit(Section, Field, Value, Options := unset) {
		if A_IsCritical {
			Previous := Critical("Off")
			try return this.Commit(Section, Field, Value, IsSet(Options) ? Options : Map())
			finally Critical(Previous)
		}
		if Section != "" && !this.sectionNames.Has(Section)
			throw ValueError("The adopted file does not own this section.")
		if Field == "enabled" {
			if !(Value is Integer) || (Value != 0 && Value != 1)
				throw ValueError("Personal activation requires a Boolean value.")
		} else if !_HCW_IsOverrideField(Field)
			throw ValueError("Invalid personal-file metadata target.")
		else if (Value is String) && Value == ""
			Value := ""
		else if Field == "delay" && !TickTryDurationMsFromSeconds(Value, &DelayMs)
			throw ValueError("Invalid personal-file delay.")
		else if Field == "priority" && !HotstringsTryPriority(Value, &Priority)
			throw ValueError("Invalid personal-file priority.")
		else if Field == "show_tooltip" && !HotstringsTryBooleanOverride(Value, &ShowTooltip)
			throw ValueError("Invalid personal-file tooltip preference.")
		else if Field == "color" && !HotstringsIsHexColor(Value)
			throw ValueError("Personal-file color must have 3, 4, 6 or 8 hexadecimal digits.")
		Operations() {
			this.Recheck()
			if Field != "enabled"
				return []
			Row := { Section: Section == "" ? "hotstrings.groups" : "hotstrings.modules." . TOML_RenderKey(this.id),
				Key: Section == "" ? this.id : Section }
			if Value == PersonalFileDefaultEnabled()
				Row.Delete := 1
			else
				Row.Value := TOML_Bool(Value)
			return [Row]
		}
		Files := PersonalFileControlPublication(this, Section, Field, Value)
		return ConfigScopeCommitOperations("hotstrings", "personal_file_preference", Operations,
			IsSet(Options) ? Options : Map(), Files)
	}
}

/** Include the exact source in the lease/cohort without normalizing hotstring rows. */
class PersonalFileControlPublication {
	__New(Owner, Section, Field, Value) {
		this.owner := Owner, this.section := Section, this.field := Field, this.value := Value
		this.paths := [Owner.path]
	}
	Build() {
		this.owner.Recheck()
		Content := this.owner.content
		if this.field != "enabled"
			Content := this.owner.PatchMetadata(this.section, this.field, this.value, Content)
		return [{ path: this.owner.path, image: Map("status", "ok", "kind", "rendered",
			"source_present", true, "source_content", this.owner.content, "content", Content, "force_target", true) }]
	}
}
