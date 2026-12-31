; updater/engine/config_backup.ahk

; ==============================================================================
; MODULE: Updater / Configuration Backup
; DESCRIPTION:
; The Windows port of common/updater/engine/config_backup/core.lua: the timestamped
; backup of the whole user configuration that a release install from the
; Versions window makes before anything is downloaded, and the restore of such
; a backup. The rules (which files, where, what name) are the config_backup
; block of common/updater/data/defaults.json, read at run time.
;
; FEATURES & RATIONALE:
; 1. The whole configuration: every file of the configuration folder whose
;    extension the rules list (config.toml, the tap-hold and layer files, the
;    personal hotstrings and shortcuts, the JSON settings), in every subfolder
;    but the excluded top-level ones (the backups themselves, the metrics
;    data). A reparse point (link, junction) is never walked.
; 2. Verified and complete, or nothing: every copy is created byte for byte and
;    compared with its source; the manifest is written last, create-only, so a
;    folder without one is an interrupted backup that is never restored.
; 3. Restore backs up first: the configuration it replaces becomes a
;    pre-restore backup, then every copy is checked present before the first
;    file is written back, each through FSCopyReplaceAtomic, which holds the
;    folders and the stage by handle so a same-user process cannot swap them.
; 4. Paths are relative to the configuration folder, never absolute, and a
;    manifest path that climbs out of it is refused.
; ==============================================================================

global CONFIG_BACKUP_SCHEMA_VERSION := 1





; ==================================
; ==================================
; ======= 1/ Rules and Paths =======
; ==================================
; ==================================

; Reads and validates the config_backup block of the shared updater defaults.
; @param Defaults {Map} Decoded defaults.json; read from the shared tree when omitted.
; @returns {Map} folder, manifest, kinds (Map), extensions (Array), excluded (Map), device_files (Map),
;   code_extensions (Array), settings_file, code_switches (Array).
; @throws {Error} When the block is missing or invalid.
ConfigBackup_Rules(Defaults?) {
	global _SharedDir
	if !IsSet(Defaults)
		Defaults := JsonParse(FSReadStrict(_SharedDir . "\updater\data\defaults.json"))
	if !(Defaults is Map) || !Defaults.Has("config_backup") || !(Defaults["config_backup"] is Map)
		throw Error("updater defaults declare no config_backup block")
	Block := Defaults["config_backup"]
	for _, Key in ["folder", "manifest"] {
		if !Block.Has(Key) || !_ConfigBackup_IsName(Block[Key])
			throw Error("config_backup needs a folder and a manifest name")
	}
	if !Block.Has("kinds") || !(Block["kinds"] is Map)
		throw Error("config_backup needs two distinct kind prefixes")
	Kinds := Block["kinds"]
	if !Kinds.Has("pre_install") || !Kinds.Has("pre_restore")
			|| !_ConfigBackup_IsName(Kinds["pre_install"]) || !_ConfigBackup_IsName(Kinds["pre_restore"])
			|| Kinds["pre_install"] == Kinds["pre_restore"]
		throw Error("config_backup needs two distinct kind prefixes")
	Extensions := []
	if !Block.Has("include_extensions") || !(Block["include_extensions"] is Array)
			|| Block["include_extensions"].Length == 0
		throw Error("config_backup lists no extension")
	for _, Extension in Block["include_extensions"] {
		if !(Extension is String) || !RegExMatch(Extension, "^\.[A-Za-z0-9]+$")
			throw Error("config_backup has an invalid extension")
		Extensions.Push(StrLower(Extension))
	}
	Excluded := Map()
	Excluded.CaseSense := "Off"
	if Block.Has("exclude_dirs") && Block["exclude_dirs"] is Array {
		for _, Dir in Block["exclude_dirs"] {
			if !_ConfigBackup_IsName(Dir)
				throw Error("config_backup has an invalid excluded folder")
			Excluded[Dir] := true
		}
	}
	DeviceFiles := Map()
	DeviceFiles.CaseSense := "Off"
	if Block.Has("device_files") && Block["device_files"] is Array {
		for _, Name in Block["device_files"] {
			if !_ConfigBackup_IsName(Name)
				throw Error("config_backup has an invalid device file")
			DeviceFiles[Name] := true
		}
	}
	; Backing the backups up would copy every earlier backup into each new one.
	if !Excluded.Has(Block["folder"])
		throw Error("config_backup must exclude its own folder")
	Code := Block.Get("personal_code", "")
	if !(Code is Map) || !(Code.Get("extensions", "") is Array) || !Code["extensions"].Length
			|| !(Code.Get("switches", "") is Array) || !_ConfigBackup_IsName(Code.Get("settings_file", ""))
		throw Error("config_backup does not say what personal code is")
	for _, Extension in Code["extensions"]
		if !_ConfigBackup_EndsWith(Extensions, "a" . Extension)
			throw Error("config_backup copies no file of a code extension")
	return Map("folder", Block["folder"], "manifest", Block["manifest"],
		"kinds", Map("pre_install", Kinds["pre_install"], "pre_restore", Kinds["pre_restore"]),
		"extensions", Extensions, "excluded", Excluded, "device_files", DeviceFiles,
		"code_extensions", Code["extensions"], "settings_file", Code["settings_file"], "code_switches", Code["switches"])
}

_ConfigBackup_IsName(Value) {
	return (Value is String) && Value != "" && Value != "." && Value != ".."
		&& !InStr(Value, "/") && !InStr(Value, "\")
}

; Whether a manifest path stays inside the configuration folder: relative,
; "/"-separated, with no empty, "." or ".." segment and no drive or stream.
; @param Relative {String}
; @returns {Boolean}
ConfigBackup_IsContained(Relative) {
	if !(Relative is String) || Relative == "" || SubStr(Relative, 1, 1) == "/"
			|| InStr(Relative, "\") || InStr(Relative, ":")
		return false
	for _, Segment in StrSplit(Relative, "/") {
		if (Segment == "" || Segment == "." || Segment == "..")
			return false
	}
	return true
}

_ConfigBackup_Join(Dir, Relative) {
	return RTrim(Dir, "\/") . "\" . StrReplace(Relative, "/", "\")
}

; A bare drive designator (C:) resolves relative to that drive's current
; directory; retain the separator when the configuration root is C:\.
_ConfigBackup_Root(Dir) {
	if RegExMatch(Dir, "i)^[a-z]:[\\/]+$")
		return SubStr(Dir, 1, 2) . "\"
	return RTrim(Dir, "\/")
}

; @param Extensions {Array} Lowercase, each with its dot.
_ConfigBackup_EndsWith(Extensions, Name) {
	Lower := StrLower(Name)
	for _, Extension in Extensions {
		if (StrLen(Lower) > StrLen(Extension) && SubStr(Lower, -StrLen(Extension)) == Extension)
			return true
	}
	return false
}

; Wall-clock time of a backup, in UTC.
; @returns {Map} stamp "YYYYMMDD-HHMMSS", iso "YYYY-MM-DDTHH:MM:SSZ".
ConfigBackup_Clock() {
	Now := A_NowUTC
	return Map("stamp", FormatTime(Now, "yyyyMMdd") . "-" . FormatTime(Now, "HHmmss"),
		"iso", FormatTime(Now, "yyyy-MM-dd") . "T" . FormatTime(Now, "HH:mm:ss") . "Z")
}





; =========================
; =========================
; ======= 2/ Backup =======
; =========================
; =========================

; Collects the configuration files the rules include, as "/"-separated paths
; relative to the folder.
; @returns {Array}
_ConfigBackup_Walk(ConfigDir, Rules) {
	Files := []
	Pending := [""]
	while (Pending.Length > 0) {
		Relative := Pending.RemoveAt(1)
		Dir := (Relative == "") ? _ConfigBackup_Root(ConfigDir) : _ConfigBackup_Join(ConfigDir, Relative)
		for _, Path in FSListDirectoryStrict(Dir, true) {
			SplitPath(Path, &Name)
			if FSIsReparsePoint(Path) {
				try LoggerWarn("ConfigBackup", "Backup skips '{1}': a link is never walked.", Path)
				continue
			}
			if (Relative == "" && Rules["excluded"].Has(Name))
				continue
			Pending.Push(Relative == "" ? Name : Relative . "/" . Name)
		}
		for _, Path in FSListDirectoryStrict(Dir, false) {
			SplitPath(Path, &Name)
			if _ConfigBackup_EndsWith(Rules["extensions"], Name)
				Files.Push(Relative == "" ? Name : Relative . "/" . Name)
		}
	}
	return Files
}

; Preserve chronology when an older backup directory has been removed. The
; first free suffix is unique but can sort before a retained newer backup.
_ConfigBackup_NextId(Folder, Base) {
	Highest := 0
	Prefix := Base . "-"
	; Every retained pathname occupies its identity, including foreign files.
	Entries := FSListDirectoryStrict(Folder, true)
	for _, FilePath in FSListDirectoryStrict(Folder, false)
		Entries.Push(FilePath)
	for _, Path in Entries {
		SplitPath(Path, &Name)
		if StrCompare(Name, Base, false) == 0 {
			Highest := Max(Highest, 1)
			continue
		}
		if SubStr(Name, 1, StrLen(Prefix)) != Prefix
			continue
		Tail := SubStr(Name, StrLen(Prefix) + 1)
		if !RegExMatch(Tail, "^[1-9][0-9]*$")
			continue
		Counter := Integer(Tail)
		if String(Counter) != Tail
			throw Error("Configuration backup collision counter exceeds the supported Integer range.")
		Highest := Max(Highest, Counter)
	}
	if !Highest
		return Base
	Next := Highest + 1
	if Next <= Highest
		throw Error("Configuration backup collision counter cannot be incremented.")
	return Base . "-" . Next
}

; Makes one backup of the whole configuration.
; @param ConfigDir {String} The configuration folder.
; @param Kind {String} "pre_install" or "pre_restore".
; @param Tag {String} Release installed after the backup ("" for a restore).
; @param FromVersion {String} The running build.
; @param Rules {Map} ConfigBackup_Rules() result.
; @param ClockFn {Func} Test seam replacing ConfigBackup_Clock.
; @returns {Map} id, path, kind, created_at, tag, from_version, files.
; @throws {Error} When any file cannot be read or copied: nothing is complete.
ConfigBackup_Create(ConfigDir, Kind, Tag := "", FromVersion := "", Rules := ConfigBackup_Rules(),
		ClockFn := ConfigBackup_Clock) {
	if !Rules["kinds"].Has(Kind)
		throw ValueError("Unknown configuration backup kind '" . Kind . "'.")
	try LoggerStart("ConfigBackup", "Backing up the configuration ({1})…", Kind)
	Time := ClockFn.Call()
	Files := _ConfigBackup_Walk(ConfigDir, Rules)
	Folder := _ConfigBackup_Join(ConfigDir, Rules["folder"])
	FSEnsureDirectoryStrict(Folder)
	Id := Rules["kinds"][Kind] . "-" . Time["stamp"]
	SafeTag := RegExReplace(Tag, "[^A-Za-z0-9._-]")
	if (SafeTag != "")
		Id .= "-" . SafeTag
	; Collision numbers retain creation order even after older copies are removed.
	Id := _ConfigBackup_NextId(Folder, Id)
	BackupPath := Folder . "\" . Id
	; The allocator's absence check does not acquire a racing producer's path.
	FSCreateDirectoryExclusiveStrict(BackupPath)
	FilesJson := []
	for _, Relative in Files {
		Copy := _ConfigBackup_Join(BackupPath, "config/" . Relative)
		SplitPath(Copy, , &CopyDir)
		FSEnsureDirectoryStrict(CopyDir)
		if !FSCopyCreateVerified(_ConfigBackup_Join(ConfigDir, Relative), Copy)
			throw Error("Configuration backup failed copying '" . Relative . "' to '" . Copy . "'.")
		FilesJson.Push('{"root":"config","path":' . JsonStringLiteral(Relative) . "}")
	}
	Manifest := "{"
		. '"schema_version":' . CONFIG_BACKUP_SCHEMA_VERSION
		. ',"id":' . JsonStringLiteral(Id)
		. ',"kind":' . JsonStringLiteral(Kind)
		. ',"created_at":' . JsonStringLiteral(Time["iso"])
		. ',"tag":' . JsonStringLiteral(Tag)
		. ',"from_version":' . JsonStringLiteral(FromVersion)
		. ',"files":[' . _ConfigBackup_JoinArray(FilesJson) . "]}"
	if !FSWriteCreateDurable(BackupPath . "\" . Rules["manifest"], Manifest)
		throw Error("Configuration backup failed writing its manifest in '" . BackupPath . "'.")
	_ConfigBackup_RequireManifest(BackupPath . "\" . Rules["manifest"], Manifest)
	try LoggerSuccess("ConfigBackup", "Configuration backed up to {1} ({2} file(s)).", BackupPath, Files.Length)
	return Map("id", Id, "path", BackupPath, "kind", Kind, "created_at", Time["iso"], "tag", Tag,
		"from_version", FromVersion, "files", Files)
}

; A successful create does not prove that the published manifest still holds
; the encoded bytes. Refuse the backup on any read failure or mismatch.
_ConfigBackup_RequireManifest(Path, Expected) {
	try Matches := FSUtf8ExactMatches(Path, Expected)
	catch
		Matches := false
	if !Matches
		throw Error("Configuration backup failed verifying its manifest.")
}

_ConfigBackup_JoinArray(Items) {
	Text := ""
	for Index, Item in Items
		Text .= (Index > 1 ? "," : "") . Item
	return Text
}





; =====================================
; =====================================
; ======= 3/ Latest and Restore =======
; =====================================
; =====================================

; Reads and validates one backup's manifest.
; @returns {Map|Integer} The record, or 0 when the backup is incomplete or invalid.
_ConfigBackup_Load(ConfigDir, Id, Rules) {
	if !(Id is String) || !ConfigBackup_IsContained(Id) || InStr(Id, "/")
		return 0
	BackupPath := _ConfigBackup_Join(ConfigDir, Rules["folder"] . "/" . Id)
	ManifestPath := BackupPath . "\" . Rules["manifest"]
	if !FSExists(ManifestPath)
		return 0
	try {
		Source := FSReadStrict(ManifestPath)
		Record := JsonParse(Source)
	} catch
		return 0
	if !(Record is Map) || !Record.Has("schema_version")
		return 0
	; The same validated source owns the decoded member and its exact kind.
	; Native true and numeric strings cannot acquire numeric schema authority.
	SchemaKind := JsonObjectMemberSpans(Source)["schema_version"]["kind"]
	if SchemaKind != "number" || Record["schema_version"] != CONFIG_BACKUP_SCHEMA_VERSION
			|| !Record.Has("id") || Record["id"] != Id || !Record.Has("kind") || !Rules["kinds"].Has(Record["kind"])
			|| !Record.Has("files") || !(Record["files"] is Array)
		return 0
	; The picker compares timestamps and the page/restore paths consume these
	; strings. Reject malformed metadata here so one damaged backup cannot hide
	; every healthy restore candidate or fail only after restore has begun.
	for _, Field in ["created_at", "tag", "from_version"] {
		if !Record.Has(Field) || !(Record[Field] is String)
			return 0
	}
	if !RegExMatch(Record["created_at"], "^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$")
		return 0
	Files := []
	Seen := Map()
	Seen.CaseSense := "Off"
	for _, BackupFile in Record["files"] {
		if !(BackupFile is Map) || !BackupFile.Has("root") || BackupFile["root"] != "config" || !BackupFile.Has("path")
				|| !ConfigBackup_IsContained(BackupFile["path"])
			return 0
		if Seen.Has(BackupFile["path"])
			return 0
		Seen[BackupFile["path"]] := true
		Files.Push(BackupFile["path"])
	}
	return Map("id", Id, "path", BackupPath, "kind", Record["kind"],
		"created_at", Record["created_at"],
		"tag", Record["tag"],
		"from_version", Record["from_version"],
		"files", Files)
}

; Collision suffixes are decimal counters, not lexicographic names: the
; tenth backup in one second must sort after the ninth. Compare digits by
; length first so an imported long counter cannot overflow an AHK Integer.
_ConfigBackup_CompareOrder(Left, Right) {
	TimeDifference := StrCompare(Left["created_at"], Right["created_at"])
	if TimeDifference
		return TimeDifference
	if Left["tag"] == Right["tag"]
			&& RegExMatch(Left["id"], "^(.*)-([1-9][0-9]*)$", &LeftParts)
			&& RegExMatch(Right["id"], "^(.*)-([1-9][0-9]*)$", &RightParts)
			&& LeftParts[1] == RightParts[1] {
		LengthDifference := StrLen(LeftParts[2]) - StrLen(RightParts[2])
		return LengthDifference ? LengthDifference : StrCompare(LeftParts[2], RightParts[2])
	}
	return StrCompare(Left["id"], Right["id"])
}

; The newest complete backup of one kind.
; @returns {Map|Integer} The record, or 0 when there is none.
ConfigBackup_Latest(ConfigDir, Kind, Rules := ConfigBackup_Rules()) {
	Folder := _ConfigBackup_Join(ConfigDir, Rules["folder"])
	Prefix := Rules["kinds"][Kind] . "-"
	Candidates := []
	for _, Path in FSListDirectoryStrict(Folder, true) {
		SplitPath(Path, &Name)
		if (SubStr(Name, 1, StrLen(Prefix)) != Prefix)
			continue
		Record := _ConfigBackup_Load(ConfigDir, Name, Rules)
		if !IsObject(Record) || Record["kind"] != Kind
			continue
		Candidates.Push(Record)
	}
	while Candidates.Length {
		Best := 1
		for Index, Record in Candidates {
			if _ConfigBackup_CompareOrder(Record, Candidates[Best]) > 0
				Best := Index
		}
		Record := Candidates.RemoveAt(Best)
		Complete := true
		for _, Relative in Record["files"] {
			try FSReadBytesStrict(_ConfigBackup_Join(Record["path"], "config/" . Relative))
			catch {
				Complete := false
				break
			}
		}
		if Complete
			return Record
	}
	return 0
}

; Puts a backup back: backs the current configuration up first, checks every
; copy is present, then replaces each file atomically. This disk-only operation
; borrows its caller's terminal restore/reload authority; it never settles RAM.
; @returns {Map} ok (Boolean), reason ("missing", "backup", "write" or ""),
;   pre (the pre-restore record, or 0).
ConfigBackup_Restore(ConfigDir, Id, Rules := ConfigBackup_Rules(), ClockFn := ConfigBackup_Clock) {
	try LoggerStart("ConfigBackup", "Restoring the configuration backup {1}…", Id)
	Record := _ConfigBackup_Load(ConfigDir, Id, Rules)
	if !IsObject(Record) {
		try LoggerError("ConfigBackup", "Restore refused: backup '{1}' is incomplete or invalid.", Id)
		return Map("ok", false, "reason", "missing", "pre", 0)
	}
	for _, Relative in Record["files"] {
		if !FSExists(_ConfigBackup_Join(Record["path"], "config/" . Relative)) {
			try LoggerError("ConfigBackup", "Restore refused: '{1}' is missing from the backup.", Relative)
			return Map("ok", false, "reason", "missing", "pre", 0)
		}
	}
	try Pre := ConfigBackup_Create(ConfigDir, "pre_restore", "", Record["from_version"], Rules, ClockFn)
	catch as Err {
		try LoggerError("ConfigBackup", "Restore refused: the current configuration could not be backed up ({1}).", Err.Message)
		return Map("ok", false, "reason", "backup", "pre", 0)
	}
	if !_ConfigBackup_WriteBack(Record["path"] . "\config", Record["files"], ConfigDir, Pre)
		return Map("ok", false, "reason", "write", "pre", Pre)
	try LoggerSuccess("ConfigBackup", "Configuration restored from {1} ({2} file(s)).", Record["path"], Record["files"].Length)
	return Map("ok", true, "reason", "", "pre", Pre)
}

; Writes the copies of a backup over the current configuration.
; @param Pre {Map} The backup of what is replaced, named when a write fails.
_ConfigBackup_WriteBack(Source, Files, ConfigDir, Pre) {
	for _, Relative in Files {
		if !FSCopyReplaceAtomic(_ConfigBackup_Join(Source, Relative), ConfigDir, Relative, &Detail) {
			try LoggerError("ConfigBackup", "Restore failed writing '{1}': {2}; the replaced configuration is in {3}.",
				Relative, Detail, Pre["path"])
			return false
		}
	}
	return true
}





; ===================================
; ===================================
; ======= 4/ Another Computer =======
; ===================================
; ===================================

; The files of a configuration folder another computer can use.
_ConfigBackup_Travelling(Dir, Rules) {
	Files := []
	for _, Relative in _ConfigBackup_Walk(Dir, Rules) {
		if !Rules["device_files"].Has(Relative)
			Files.Push(Relative)
	}
	return Files
}

; Copies the configuration into a new folder, for a file that another computer will read
; (settings/engine/backup/backup_job.ahk).
; @returns {Integer} The number of files.
; @throws {Error} When any file cannot be read or copied.
ConfigBackup_CopyOut(ConfigDir, Destination, Rules := ConfigBackup_Rules()) {
	FSEnsureDirectoryStrict(Destination)
	Files := _ConfigBackup_Travelling(ConfigDir, Rules)
	for _, Relative in Files {
		Copy := _ConfigBackup_Join(Destination, Relative)
		SplitPath(Copy, , &CopyDir)
		FSEnsureDirectoryStrict(CopyDir)
		if !FSCopyCreateVerified(_ConfigBackup_Join(ConfigDir, Relative), Copy)
			throw Error("Configuration backup failed copying '" . Relative . "' to '" . Copy . "'.")
	}
	return Files.Length
}

; Whether a configuration to bring in has personal code that is not already here, byte for
; byte: such code would run on this computer.
ConfigBackup_HoldsCode(ConfigDir, Source, Rules := ConfigBackup_Rules()) {
	for _, Relative in _ConfigBackup_Travelling(Source, Rules) {
		if _ConfigBackup_EndsWith(Rules["code_extensions"], Relative)
				&& !FSSameBytes(_ConfigBackup_Join(Source, Relative), _ConfigBackup_Join(ConfigDir, Relative))
			return true
	}
	return false
}

; Every value of a document whose path is the switch in some letter case.
; @returns {Array} Of {Path, Value}.
_ConfigBackup_Spelled(Document, Parts) {
	Nodes := [{Path: "", Value: Document}]
	for _, Part in Parts {
		Deeper := []
		for _, Node in Nodes {
			if !(Node.Value is Map)
				continue
			for Key, Value in Node.Value
				if StrLower(Key) == StrLower(Part)
					Deeper.Push({Path: Node.Path . "." . Key, Value: Value})
		}
		Nodes := Deeper
	}
	return Nodes
}

_ConfigBackup_IsOn(Value, State) {
	return Value is TOML_Bool && Value.Value == State
}

; Turns off, in settings that come in, the switches that would run the code already here and
; that were not on: who refuses the code of a file did not agree to that either. The mirror of
; common/updater/engine/config_backup/personal_code.lua.
; @param Incoming {String} The private copy of these settings, changed in place.
; @throws {Error} When they cannot be held back.
_ConfigBackup_HoldBack(Incoming, Current, Switches) {
	Document := TOML_ParseDocument(FSReadStrict(Incoming)), Here := Map()
	if FileExist(Current) {
		try Here := TOML_ParseDocument(FSReadStrict(Current))
		catch as Err
			LoggerWarn("ConfigBackup", "The current settings are unreadable: {1}.", RTrim(Err.Message, "."))
	}
	Updates := [], Held := []
	for _, Dotted in Switches {
		Parts := TOML_ParseKeyPath(Dotted, true), Mine := _ConfigBackup_Spelled(Here, Parts)
		if Mine.Length == 1 && _ConfigBackup_IsOn(Mine[1].Value, true)
			continue
		Held.Push(Parts)
		for _, Found in _ConfigBackup_Spelled(Document, Parts) {
			if !(Found.Path == "." . Dotted)
				throw Error("a switch has another spelling")
			if !_ConfigBackup_IsOn(Found.Value, false)
				Updates.Push({Section: SubStr(Dotted, 1, InStr(Dotted, ".", , -1) - 1), Key: Parts[Parts.Length], Value: TOML_Bool(false)})
		}
	}
	if !Updates.Length
		return
	if !TOML_BatchWrite(Incoming, Updates)
		throw Error("a switch could not be turned off")
	Document := TOML_ParseDocument(FSReadStrict(Incoming))
	for _, Parts in Held
		for _, Found in _ConfigBackup_Spelled(Document, Parts)
			if !_ConfigBackup_IsOn(Found.Value, false)
				throw Error("a switch stayed on")
}

; Takes the code out of what comes in, and the switches that would run the code here.
; @returns {Array} The files that stay.
_ConfigBackup_WithoutCode(ConfigDir, Source, Files, Rules) {
	Kept := []
	for _, Relative in Files {
		if _ConfigBackup_EndsWith(Rules["code_extensions"], Relative)
			continue
		if StrLower(Relative) == Rules["settings_file"]
			_ConfigBackup_HoldBack(_ConfigBackup_Join(Source, Relative), _ConfigBackup_Join(ConfigDir, Relative), Rules["code_switches"])
		Kept.Push(Relative)
	}
	return Kept
}

; Replaces the configuration by what ConfigBackup_CopyOut gave, here or on another computer.
; The current one is backed up first; a file the copy does not hold stays.
; @param Source {String} A private copy: its settings may be changed.
; @param WithCode {Boolean|String} Whether its personal code comes too. Without an answer, "",
;   code that is not already here refuses the whole.
; @returns {Map} As ConfigBackup_Restore; the reason can be "asks-code" or "code-switch" too.
ConfigBackup_BringIn(ConfigDir, Source, Rules := ConfigBackup_Rules(), ClockFn := ConfigBackup_Clock, WithCode := "") {
	try LoggerStart("ConfigBackup", "Bringing in a saved configuration…")
	Files := DirExist(Source) ? _ConfigBackup_Travelling(Source, Rules) : []
	if !Files.Length {
		try LoggerError("ConfigBackup", "Saved configuration refused: it holds no file.")
		return Map("ok", false, "reason", "missing", "pre", 0)
	}
	if WithCode != true && ConfigBackup_HoldsCode(ConfigDir, Source, Rules) {
		if WithCode == "" {
			try LoggerError("ConfigBackup", "Saved configuration refused: nobody was asked about its personal code.")
			return Map("ok", false, "reason", "asks-code", "pre", 0)
		}
		try Files := _ConfigBackup_WithoutCode(ConfigDir, Source, Files, Rules)
		catch as Err {
			try LoggerError("ConfigBackup", "Saved configuration refused: {1}.", RTrim(Err.Message, "."))
			return Map("ok", false, "reason", "code-switch", "pre", 0)
		}
	}
	try Pre := ConfigBackup_Create(ConfigDir, "pre_restore", "", "", Rules, ClockFn)
	catch as Err {
		try LoggerError("ConfigBackup", "Saved configuration refused: the current one could not be backed up ({1}).", Err.Message)
		return Map("ok", false, "reason", "backup", "pre", 0)
	}
	if !_ConfigBackup_WriteBack(Source, Files, ConfigDir, Pre)
		return Map("ok", false, "reason", "write", "pre", Pre)
	try LoggerSuccess("ConfigBackup", "Saved configuration brought in ({1} file(s)).", Files.Length)
	return Map("ok", true, "reason", "", "pre", Pre)
}
