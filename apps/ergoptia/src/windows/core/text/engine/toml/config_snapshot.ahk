; core/text/engine/toml/config_snapshot.ahk

; ==============================================================================
; MODULE: Configuration Semantic Snapshot
; DESCRIPTION:
; Projects the typed document into the native section cache and feature rows
; from one admitted source image. Generic data-file parsing and writer admission
; keep their existing owners. Dots inside quoted names remain literal; table
; array members never borrow a scalar section identity from another generation.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\_generated\config_keys.ahk

global _ConfigTomlSnapshots := Map()

; Monotonic count of snapshot reads. Each one compares the whole snapshot with
; its shadow, so tests pin how many a step spends.
global _ConfigTomlSnapshotReads := 0
; Snapshot reads per caller<parent since the last interval publication. Each one
; compares the whole snapshot with its shadow, so the startup smoke names the
; owners a boot reads through instead of capping their count. Bounded like the
; document parse owners.
global _ConfigTomlSnapshotReadOwners := Map()
; The snapshot the open boot read stretch serves (ConfigTomlBootSnapshot), or 0.
global _ConfigTomlBootReadMemo := 0

/**
 * Reads manifest intent only from the published native bootstrap cache. Detached
 * runtime candidates have no source provenance and keep their strict readers.
 * Outdated authored values use the manifest default without mutating the raw
 * cache; the canonical loader retains ownership of diagnostics and cleanup.
 * @returns {Boolean} Whether Cache has the actual bootstrap source owner.
 */
ConfigTomlTryReadBootValue(Cache, Section, Key, &Value) {
	Snapshot := ConfigTomlBootSnapshot(Cache)
	if !IsObject(Snapshot)
		return false
	return ConfigTomlBootSnapshotValue(Snapshot, Section, Key, &Value)
}

/**
 * The admitted snapshot behind the published bootstrap cache, read once for a
 * caller that looks up several values in one synchronous step. Every snapshot
 * read compares the whole snapshot with its private shadow twice (about 20 ms
 * each on a maintainer-sized config.toml), so four lookups through
 * ConfigTomlTryReadBootValue paid eight comparisons for one unchanged image.
 * @param {Map} Cache - The cache the caller was handed.
 * @returns {Object|Integer} The snapshot, or 0 when Cache is not the bootstrap cache.
 */
ConfigTomlBootSnapshot(Cache) {
	global ConfigurationFile, _ParseTomlCache, _ConfigTomlSnapshots
	global ConfigMigrateBootReadProof, _ConfigTomlBootReadMemo
	if !IsSet(ConfigurationFile) || ConfigurationFile == ""
			|| !IsSet(_ParseTomlCache) || !_ParseTomlCache.Has(ConfigurationFile)
			|| _ParseTomlCache[ConfigurationFile] != Cache
			|| !IsSet(_ConfigTomlSnapshots) || !_ConfigTomlSnapshots.Has(ConfigurationFile)
			|| _ConfigTomlSnapshots[ConfigurationFile].Cache != Cache
		return 0
	; The boot read stretch serves every bootstrap consumer from the one snapshot
	; it admitted while that snapshot is still the published generation: each
	; read re-proves an unchanged image with two whole-snapshot comparisons, and
	; the boot's consumers made fourteen. ConfigTomlBootReadsRelease proves the
	; image once more when the stretch closes.
	Stretch := IsSet(ConfigMigrateBootReadProof) && ConfigMigrateBootReadProof.open
	if Stretch && IsObject(_ConfigTomlBootReadMemo)
			&& _ConfigTomlSnapshots[ConfigurationFile] == _ConfigTomlBootReadMemo
		return _ConfigTomlBootReadMemo
	Snapshot := ConfigTomlReadSnapshot(ConfigurationFile)
	if Snapshot.Cache != Cache
		throw Error("The early configuration reader lost its admitted cache")
	_ConfigTomlBootReadMemo := Stretch ? Snapshot : 0
	return Snapshot
}

/**
 * The snapshot of Path, served by the open boot read stretch when it already
 * admitted the published generation, read afresh otherwise. A boot consumer that
 * reads config.toml by path (the logger, the feature loader, the metrics
 * settings) re-proved the unchanged image with two whole-snapshot comparisons;
 * ConfigTomlBootReadsRelease still proves the served image when the stretch
 * closes. Outside the stretch, or for any other path, nothing changes.
 * @param {String} Path - Configuration source path.
 * @returns {Object} The typed snapshot ConfigTomlReadSnapshot describes.
 */
ConfigTomlReadBootServedSnapshot(Path) {
	global ConfigurationFile, _ParseTomlCache, _ConfigTomlSnapshots
	global ConfigMigrateBootReadProof, _ConfigTomlBootReadMemo
	Served := _ConfigTomlBootReadMemo
	if IsObject(Served) && IsSet(ConfigMigrateBootReadProof) && ConfigMigrateBootReadProof.open
			&& IsSet(ConfigurationFile) && Path == ConfigurationFile
			&& _ConfigTomlSnapshots.Has(Path) && _ConfigTomlSnapshots[Path] == Served
			&& _ParseTomlCache.Has(Path) && _ParseTomlCache[Path] == Served.Cache
		return Served
	return ConfigTomlReadSnapshot(Path)
}

/**
 * Ends the boot stretch's snapshot reuse with one admitted read: the snapshot
 * it served must still be the native generation, never a mutated or replaced one.
 * @param {String} Path - The boot configuration path.
 * @returns {Boolean} True when no snapshot was served or it is still current.
 */
ConfigTomlBootReadsRelease(Path) {
	global _ConfigTomlBootReadMemo
	Served := _ConfigTomlBootReadMemo
	_ConfigTomlBootReadMemo := 0
	if !IsObject(Served)
		return true
	try return ConfigTomlReadSnapshot(Path) == Served
	catch
		return false
}

/**
 * One manifest value from a snapshot ConfigTomlBootSnapshot returned. Outdated
 * authored values read as the manifest default, as ConfigTomlTryReadBootValue.
 * @param {Object} Snapshot - The admitted bootstrap snapshot.
 * @param {String} Section - Manifest section.
 * @param {String} Key - Manifest key.
 * @param {Any} Value - Receives the stored or default value.
 * @returns {Boolean} Always true: the snapshot is the bootstrap source owner.
 */
ConfigTomlBootSnapshotValue(Snapshot, Section, Key, &Value) {
	Path := Section . "." . Key
	Entry := ManifestFindEntryByPath(Path)
	if !(Entry is Map) || !Entry.Has("default")
		throw Error("Missing required feature manifest default: " . Path)
	Value := Entry["default"]
	for Row in Snapshot.Rows {
		if Row.Section != Section || Row.Key != Key
			continue
		if TomlConfigValueMatchesManifest(Section, Key, Row.Value,
				&ExpectedType, TOML_StripInlineComment(Row.Raw))
			Value := Row.Value
		return true
	}
	return true
}

/** Converts typed values at the native reader boundary, retaining nested shape. */
_ConfigTomlNativeValue(Value, NativeBooleans := true) {
	if Value is TOML_Bool
		return NativeBooleans ? !!Value.Value : TOML_Bool(Value.Value)
	if Value is Array {
		Result := []
		for Child in Value
			Result.Push(_ConfigTomlNativeValue(Child, NativeBooleans))
		return Result
	}
	if Value is Map {
		Result := Map()
		Result.CaseSense := "On"
		for Key, Child in Value
			Result[Key] := _ConfigTomlNativeValue(Child, NativeBooleans)
		return Result
	}
	return Value
}

/** Renders a section from exact semantic segments without flattening literal dots. */
_ConfigTomlSection(Parts) {
	Section := ""
	loop Parts.Length - 1
		Section .= (A_Index == 1 ? "" : ".") . TOML_RenderKey(Parts[A_Index])
	return Section
}

/** Table-array descendants have no single native section/key owner. */
_ConfigTomlArrayMember(Document, Parts) {
	Node := Document
	loop Parts.Length - 1 {
		if !(Node is Map) || !Node.Has(Parts[A_Index])
			throw ValueError("Configuration record has no semantic owner")
		Node := Node[Parts[A_Index]]
		if Node is Array
			return true
	}
	return false
}

/**
 * Builds detached cache/feature projections using the actual typed document owner.
 * ArrayRows names each outermost ``[[x]]`` table array once, by the section and
 * key that hold it, so the loader and the cleanup judge it like any other row;
 * its generations never enter Cache or Rows.
 * @param {String} Source - Exact source admitted by the configuration reader.
 * @returns {Object} Source, Document, Cache, Rows, ArrayRows and SkippedRecords.
 */
ConfigTomlDecodeSnapshot(Source) {
	Document := TOML_ParseDocument(Source, &Records, &Physical)
	ArrayRows := [], ArrayPaths := Map()
	ArrayPaths.CaseSense := "On"
	for Record in Physical {
		if Record.Kind != "header" || SubStr(LTrim(Record.Text), 1, 2) != "[["
			continue
		Parts := TOML_ParseKeyPath(Record.Section, true)
		Name := _TOML_ConfigPathName(Parts)
		if ArrayPaths.Has(Name) || _ConfigTomlArrayMember(Document, Parts)
			continue
		ArrayPaths[Name] := true
		Value := _TOML_DocumentLookup(Document, Parts)["value"]
		if !(Value is Array)
			throw ValueError("Configuration table-array header has no array owner")
		ArrayRows.Push({ Section: _ConfigTomlSection(Parts), Key: Parts[Parts.Length],
			Value: _ConfigTomlNativeValue(Value), Typed: _ConfigTomlNativeValue(Value, false),
			Raw: TOML_RenderValue(Value) })
	}
	Cache := Map(), Rows := [], SkippedRecords := 0
	Cache.CaseSense := "On"
	Namespaces := Map()
	Namespaces.CaseSense := "On"
	for Section in ManifestSections()
		Namespaces[Section] := true
	for Section in TomlConfigStaticForeignOwnershipRegistry()
		Namespaces[Section] := true
	for Entry in ManifestFeatures() {
		Parts := StrSplit(Entry["path"], ".")
		Prefix := ""
		loop Parts.Length - 1 {
			Prefix .= (Prefix == "" ? "" : ".") . Parts[A_Index]
			Namespaces[Prefix] := true
		}
	}
	for Record in Records {
		if _ConfigTomlArrayMember(Document, Record.Path) {
			SkippedRecords += 1
			continue
		}
		_ConfigTomlProjectRecord(Record.Path, Record.Value, Record.Raw,
			Namespaces, Cache, Rows)
	}
	return { Source: Source, Document: Document, Cache: Cache,
		Rows: Rows, ArrayRows: ArrayRows, SkippedRecords: SkippedRecords }
}

/**
 * Decodes an exact source once for READ-ONLY consumers of its Cache, Rows or
 * Document. Keyed by the whole source text and by the identity of the loaded
 * manifest feature list (the projection reads it), so a changed file or a
 * reloaded manifest is decoded afresh. The result is shared and must not be
 * mutated; ConfigTomlReadSnapshot keeps its own independent decodes because it
 * compares a snapshot against a private shadow.
 * @param {String} Source - Exact source text.
 * @returns {Object} The shared snapshot described by ConfigTomlDecodeSnapshot.
 */
ConfigTomlDecodeSnapshotShared(Source) {
	static Entries := []
	static MAX_ENTRIES := 4
	static MAX_SOURCE_CHARS := 262144
	if !(Source is String)
		throw TypeError("Configuration source must be a String")
	Manifest := ObjPtr(ManifestFeatures())
	for Entry in Entries {
		if Entry.Manifest == Manifest && Entry.Source == Source {
			PerfCount("config.snapshot_shared_hit")
			return Entry.Snapshot
		}
	}
	PerfCount("config.snapshot_shared_miss")
	Snapshot := ConfigTomlDecodeSnapshot(Source)
	if StrLen(Source) <= MAX_SOURCE_CHARS {
		Entries.Push({ Source: Source, Manifest: Manifest, Snapshot: Snapshot })
		while Entries.Length > MAX_ENTRIES
			Entries.RemoveAt(1)
	}
	return Snapshot
}

/**
 * The typed document of an exact configuration text, for READ-ONLY consumers.
 * When the text is the one the published config.toml snapshot admitted, that
 * snapshot's own document is served: the boot already parsed it, and a consumer
 * that rereads the unchanged file paid a whole parse again. Any other text has
 * the shared document parse. The result is shared and must not be mutated.
 * @param {String} Source - Exact configuration text the caller read.
 * @returns {Map} The semantic document of Source; malformed input throws.
 */
ConfigTomlSourceDocument(Source) {
	global ConfigurationFile, _ConfigTomlSnapshots, _ParseTomlCache
	if !(Source is String)
		throw TypeError("Configuration source must be a String")
	; Only the published generation: a snapshot whose cache was retired no longer
	; owns the file, whatever text it holds.
	if IsSet(ConfigurationFile) && _ConfigTomlSnapshots.Has(ConfigurationFile)
			&& _ParseTomlCache.Has(ConfigurationFile) {
		Admitted := _ConfigTomlSnapshots[ConfigurationFile]
		if _ParseTomlCache[ConfigurationFile] == Admitted.Cache && Admitted.Source == Source
			return Admitted.Document
	}
	return TOML_ParseDocumentShared(Source)
}

; Reuses the actual inline-table owner to preserve each child literal spelling.
; Typed rendering alone would manufacture legacy Boolean intent from signed zero.
_ConfigTomlRawTree(Value, Raw) {
	Members := Raw is Map ? Raw : TOML_ParseInlineTable(Raw, (Token) => Token)
	Tree := Map()
	Tree.CaseSense := "On"
	for Key, Child in Value {
		if !Members.Has(Key)
			throw ValueError("Configuration inline record lost its source child")
		Tree[Key] := Child is Map ? _ConfigTomlRawTree(Child, Members[Key]) : Members[Key]
	}
	return Tree
}

; Only declared namespace identities expand inline maps. Record-valued leaves
; (including manifest feature records) retain their own cache/row identity.
_ConfigTomlProjectRecord(Parts, Value, Raw, Namespaces, Cache, Rows) {
	ChildRaw := Value is Map ? _ConfigTomlRawTree(Value, Raw) : false
	Canonical := ""
	for Part in Parts {
		if Part == "" || InStr(Part, ".") {
			Canonical := ""
			break
		}
		Canonical .= (Canonical == "" ? "" : ".") . Part
	}
	if Value is Map && ((Canonical != "" && Namespaces.Has(Canonical))
			|| (Parts.Length >= 3 && _ConfigTomlDynamicPersonal(Parts)))
			&& !(ManifestFindEntryByPath(Canonical) is Map) {
		for Key, Child in Value {
			ChildParts := Parts.Clone()
			ChildParts.Push(Key)
			_ConfigTomlProjectRecord(ChildParts, Child, ChildRaw[Key],
				Namespaces, Cache, Rows)
		}
		return
	}
	Section := _ConfigTomlSection(Parts)
	Key := Parts[Parts.Length]
	if !Cache.Has(Section) {
		Cache[Section] := Map()
		Cache[Section].CaseSense := "On"
	}
	if Cache[Section].Has(Key)
		throw ValueError("Configuration paths alias one native cache slot")
	Cache[Section][Key] := _ConfigTomlNativeValue(Value)
	Rows.Push({ Section: Section, Key: Key, Raw: Raw is Map ? TOML_RenderValue(Value) : Raw,
		Value: _ConfigTomlNativeValue(Value), Typed: _ConfigTomlNativeValue(Value, false),
		ChildRaw: ChildRaw })
}

/**
 * Reads an admitted configuration image, reusing only its exact published cache.
 * Existing cache invalidation retires that identity without mutating old objects.
 * @param {String} Path - Configuration source path.
 * @returns {Object} Typed snapshot; native or semantic failures throw.
 */
ConfigTomlReadSnapshot(Path) {
	global _ConfigTomlSnapshots, _ParseTomlCache, _TomlFileCache, _ConfigTomlSnapshotReads
	_ConfigTomlSnapshotReads += 1
	PerfCount("config.snapshot_read")
	_ConfigTomlSnapshotReadOwnerCount(Error("", -2).What . "<" . Error("", -3).What)
	global _TomlReadFailures, _TomlUnreadableFiles
	static Generations := Map()
	static DecodeOwner := ConfigTomlDecodeSnapshot, JournalOwner := ConfigMigrateBoot
	static CompareOwner := _ConfigTomlSnapshotEqual
	for Owner in [DecodeOwner, JournalOwner, CompareOwner]
		if Object.Prototype.HasOwnProp.Call(Owner, "Call")
			throw Error("The native configuration snapshot callable was replaced")
	Key := _ConfigWriteLeaseKey(Path)
	if DecodeOwner != ConfigTomlDecodeSnapshot || JournalOwner != ConfigMigrateBoot
			|| CompareOwner != _ConfigTomlSnapshotEqual
		throw Error("The native configuration snapshot producer was replaced")
	if Generations.Has(Key) {
		Generation := Generations[Key], Previous := Generation.snapshot
		; Native publication retains one private admitted generation even if the
		; physical file changes between consumers. Public equivalent Maps alone
		; cannot issue it. Retirement of an actual cache identity observes anew.
		if CompareOwner.Call(Previous, Generation.shadow)
				&& _ConfigTomlSnapshots.Has(Path) && _ConfigTomlSnapshots[Path] == Previous
				&& _ParseTomlCache.Has(Path) && _ParseTomlCache[Path] == Previous.Cache
				&& (!IsSet(_TomlFileCache) || (_TomlFileCache.Has(Path)
					&& StrCompare(_TomlFileCache[Path], Generation.source, true) == 0)) {
			try {
				if Generation.admission.Call(Generation.source, Generation.present)
						&& CompareOwner.Call(Previous, Generation.shadow)
					return Previous
			} catch {
			}
		}
		Generations.Delete(Key)
	}
	if _ConfigTomlSnapshots.Has(Path)
		_ConfigTomlSnapshots.Delete(Path)
	ReadAdmission := JournalOwner.Call(Path, "capture_read")
	if !HasMethod(ReadAdmission, "Call") {
		; Only the same original private journal may attest a real failed native
		; open/probe. Public refusal maps/errors are never diagnostic authority.
		ObservedFailure := JournalOwner.Call(Path, "consume_read_failure")
		if (ObservedFailure is Integer) && (ObservedFailure == 1 || ObservedFailure == 2) {
			_TomlReadFailures[Path] := true
			if ObservedFailure == 2
				_TomlUnreadableFiles[Path] := true
		}
		throw Error("The genuine configuration constructor did not admit this source")
	}
	if _TomlReadFailures.Has(Path)
		_TomlReadFailures.Delete(Path)
	if !FileExist(Path) {
		Snapshot := ConfigTomlDecodeSnapshot("")
		Snapshot.Present := false
		if !ReadAdmission.Call("", 0)
			throw Error("The configuration absence lost its native source admission")
		Shadow := DecodeOwner.Call("")
		Shadow.Present := false
		Generations[Key] := { snapshot: Snapshot, source: "", present: 0,
			admission: ReadAdmission, shadow: Shadow }
		return Snapshot
	}
	try Source := FSReadStrict(Path)
	catch as Err {
		_TomlReadFailures[Path] := true
		if FileExist(Path)
			_TomlUnreadableFiles[Path] := true
		throw Error("Configuration source could not be read")
	}
	if _TomlUnreadableFiles.Has(Path)
		_TomlUnreadableFiles.Delete(Path)
	Snapshot := ConfigTomlDecodeSnapshot(Source)
	Snapshot.Present := true
	if !ReadAdmission.Call(Source, 1)
		throw Error("The configuration read lost its native source admission")
	Shadow := DecodeOwner.Call(Source)
	Shadow.Present := true
	Generations[Key] := { snapshot: Snapshot, source: Source, present: 1,
		admission: ReadAdmission, shadow: Shadow }
	return Snapshot
}

/**
 * Publishes the bootstrap cache only after the whole semantic source is admitted.
 * A refusal latches session persistence protection even if a later read succeeds.
 * @param {String} Path - Effective config.toml path.
 * @returns {Map} Native section cache, or empty defaults with persistence blocked.
 */
ParseConfigTomlFile(Path) {
	global _ConfigTomlSnapshots, _ParseTomlCache, _TomlFileCache
	global _ConfigBootReadFailed
	try Snapshot := ConfigTomlReadSnapshot(Path)
	catch as Err {
		_ConfigBootReadFailed := true
		if !TOML_UnreadableFile(Path) && TOML_WriteRefusal(Path) == ""
			TOML_RefuseWrites(Path, "the boot semantic source could not be admitted")
		try LoggerError("ConfigSnapshot", "Configuration at '{1}' could not be admitted at boot ({2}); defaults cannot be persisted in this session.", Path, Err.Message)
		return Map()
	}
	; Admitted absence is a boot generation too. The existing writer retires
	; this identity when first-use settings are actually published.
	PreviousCritical := Critical("On")
	try {
		_TOML_InvalidateParseCache(Path)
		_ParseTomlCache[Path] := Snapshot.Cache
		if IsSet(_TomlFileCache) {
			_TomlLoaderInvalidateCacheRead(Path)
			_TomlFileCache[Path] := Snapshot.Source
		}
		_ConfigTomlSnapshots[Path] := Snapshot
	} finally Critical(PreviousCritical)
	return Snapshot.Cache
}

; Base foreign ownership data is shared by bootstrap projection and the feature
; loader. Language gate augmentation stays with the feature loader owner.
TomlConfigStaticForeignOwnershipRegistry() {
	static Registry := Map(
		ConfigLeaf.CATEGORY_ENABLED, Map(
			"autocorrection", "FeatureState",
			ConfigLeaf.DISTANCES_REDUCTION, "FeatureState",
			ConfigLeaf.MAGIC_KEY, "FeatureState",
			"rolls", "FeatureState",
			ConfigLeaf.SFBS_REDUCTION, "FeatureState"),
		"hotstrings", Map(
			"terminators", "TerminatorRecords",
			"terminator_states", "TerminatorRecords",
			"terminator_consume", "TerminatorRecords"),
		"gestures", Map(
			"auto_configure_on_next_start", "Gestures"),
		"personal_editor", Map(
			"compact_view", "PersonalEditor",
			"close_on_add", "PersonalEditor",
			"default_section", "PersonalEditor"),
		"llm", Map(
			"api_entry_id", "LLMMenu",
			"ollama_port", "LLMMenu"),
		ConfigKey.LLM_NAVIGATION, Map(
			ConfigLeaf.NAV_MODIFIERS, "LLMMenu"),
		ConfigKey.LLM_TRIGGER, Map(
			ConfigLeaf.DISABLED_APPS, "LLMMenu"))
	return Registry
}

; Dynamic personal names are exact semantic segments, including literal dots
; and empty names. They never normalize into a static manifest owner.
_ConfigTomlDynamicPersonal(Parts) {
	return Parts is Array && Parts.Length >= 2
		&& Parts[1] == "hotstrings" && Parts[2] == "personal"
}


; Exact native decoder output is compared to a detached private shadow. This
; rejects in-place source/cache/row mutation without granting write authority.
; Every snapshot read walks the whole snapshot twice, so this walk avoids the
; work that cost per node without changing a verdict: a case-sensitive Right is
; searched as it is instead of being copied, a scalar child is compared in its
; parent's loop, and an object's fields are collected for Right only.
; test_config_snapshot_equal.ahk holds it to the plain definition.
_ConfigTomlSnapshotEqual(Left, Right) {
	static MapBase := Map.Prototype, ArrayBase := Array.Prototype
	static ObjectBase := Object.Prototype, BoolBase := TOML_Bool.Prototype
	static Describe := Object.Prototype.GetOwnPropDesc, Absent := {}
	if Type(Left) != Type(Right)
		return false
	if Left is Map {
		if ObjGetBase(Left) != MapBase || ObjGetBase(Right) != MapBase
				|| ObjOwnPropCount(Left) || ObjOwnPropCount(Right)
				|| Left.Count != Right.Count || Left.CaseSense != Right.CaseSense
			return false
		ExactRight := Right
		if Right.CaseSense != "On" {
			ExactRight := Map()
			ExactRight.CaseSense := "On"
			for Name, Value in Right
				ExactRight[Name] := Value
		}
		for Name, Value in Left {
			Other := ExactRight.Get(Name, Absent)
			if IsObject(Other) && Other == Absent
				return false
			if IsObject(Value) {
				if !_ConfigTomlSnapshotEqual(Value, Other)
					return false
			} else if Type(Value) != Type(Other)
					|| (Value is String ? StrCompare(Value, Other, true) != 0 : !(Value == Other))
				return false
		}
		return true
	}
	if Left is Array {
		if ObjGetBase(Left) != ArrayBase || ObjGetBase(Right) != ArrayBase
				|| ObjOwnPropCount(Left) || ObjOwnPropCount(Right)
				|| Left.Length != Right.Length
			return false
		loop Left.Length {
			if !Left.Has(A_Index) || !Right.Has(A_Index)
				return false
			Value := Left[A_Index], Other := Right[A_Index]
			if IsObject(Value) {
				if !_ConfigTomlSnapshotEqual(Value, Other)
					return false
			} else if Type(Value) != Type(Other)
					|| (Value is String ? StrCompare(Value, Other, true) != 0 : !(Value == Other))
				return false
		}
		return true
	}
	if IsObject(Left) {
		ExpectedBase := Left is TOML_Bool ? BoolBase : ObjectBase
		if ObjGetBase(Left) != ExpectedBase || ObjGetBase(Right) != ExpectedBase
				|| ObjOwnPropCount(Left) != ObjOwnPropCount(Right)
				|| (Left is TOML_Bool && ObjOwnPropCount(Left) != 1)
			return false
		; Property names fold case while the field maps do not: Right's spellings
		; are kept so a field renamed by case still differs.
		RightFields := Map()
		RightFields.CaseSense := "On"
		for Name in ObjOwnProps(Right) {
			Descriptor := Describe.Call(Right, Name)
			if !Descriptor.HasOwnProp("Value")
				return false
			RightFields[Name] := Descriptor.Value
		}
		for Name in ObjOwnProps(Left) {
			Descriptor := Describe.Call(Left, Name)
			if !Descriptor.HasOwnProp("Value")
				return false
			Value := Descriptor.Value
			Other := RightFields.Get(Name, Absent)
			if IsObject(Other) && Other == Absent
				return false
			if Left is TOML_Bool {
				if !(Name == "Value") || !(Value is Integer) || !(Value == Other)
					return false
			} else if !_ConfigTomlSnapshotEqual(Value, Other)
				return false
		}
		return true
	}
	return Left is String ? StrCompare(Left, Right, true) == 0 : Left == Right
}

/**
 * Counts one snapshot read for its owner, within the document parse owner bound.
 * @param {String} Owner - "caller<parent" as Error().What reports them.
 */
_ConfigTomlSnapshotReadOwnerCount(Owner) {
	global _ConfigTomlSnapshotReadOwners, TOML_DOCUMENT_PARSE_OWNER_LIMIT
	if _ConfigTomlSnapshotReadOwners.Has(Owner)
		_ConfigTomlSnapshotReadOwners[Owner] += 1
	else if _ConfigTomlSnapshotReadOwners.Count < TOML_DOCUMENT_PARSE_OWNER_LIMIT
		_ConfigTomlSnapshotReadOwners[Owner] := 1
}

/**
 * Returns and clears the snapshot read owners counted since the last call.
 * @returns {Map} Owner to read count.
 */
ConfigTomlSnapshotReadOwnersTake() {
	global _ConfigTomlSnapshotReadOwners
	Owners := _ConfigTomlSnapshotReadOwners
	_ConfigTomlSnapshotReadOwners := Map()
	return Owners
}
