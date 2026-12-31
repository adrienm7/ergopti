; settings/engine/migration/legacy_folder_migration.ahk

; ==============================================================================
; MODULE: Legacy Folder Migration (Windows)
; DESCRIPTION:
; Moves, once at boot, every folder the application kept under a former name
; (AppDirsMigrationFormerFolderNames: every name of products.json app.former,
; newest first) into the folders of its current name: each old
; %LOCALAPPDATA%\<old> root (paths.toml, config, logs, cache, control,
; updater, ollama, ...), the Roaming %APPDATA%\<old>\paths.toml of the first
; builds (and the bootstrap.log they wrote beside it, into the logs folder),
; the old default configuration folder %USERPROFILE%\.config\<old>, then the
; old managed Ollama folders into the root's ollama folder. A paths.toml that
; named an old default folder is rewritten to the new one, after a backup of
; its previous text, only when that folder actually moved; when the file
; cannot follow, the configuration folder moves back.
;
; FEATURES & RATIONALE:
; 1. Same Rules as Lua: a move is a rename that never overwrites. An empty
;    destination folder gives way; an entry whose destination holds something
;    goes to <root>\<backup folder>\ instead, so every old folder empties and is
;    removed and the migration has nothing to do at the next boot. paths.toml
;    is backed up before its text changes. The shared vectors
;    (common/tests/corpus/paths/legacy_folder_migration_vectors.json) pin both;
;    common/settings/engine/migration/legacy_folder_migration_core.lua is the Lua twin.
; 2. Data-Driven Names (maintainer decisions, 2026-12-16): no old name is
;    spelled here, so a product rename (one manifest change) moves the folders
;    of the name it replaces with no other edit. Newest name first, and within
;    one name the LocalAppData root before the older Roaming and .config
;    places, so a name two old folders hold keeps the newer data and the older
;    entry goes to the backup.
; 3. Fail Fast: LegacyFolderMigrationFailures names the refused moves, and boot
;    stops with a localized message instead of starting on empty folders; a
;    taken backup slot stays a warning.
; 4. Custom Logs Stay: a LogsDirPath that is not an old default is the user's,
;    even when its last name is an old folder name (decided by the agent,
;    2026-12-16); LoggerResolveLogsDir uses it as it is.
; 5. Before paths.toml: core/lifecycle/engine/boot.ahk runs it before the
;    configuration transition recovery reads paths.toml, and before the logger
;    opens its folder; its lines are queued until LoggerInit. A transition
;    journal an old build left beside its own paths.toml is recovered there
;    first.
; 6. Never in Tests: the startup smoke and the unit harness never call it on
;    the real profile, so no test moves a real user folder.
; ==============================================================================

#Requires AutoHotkey v2.0

; The suffix of the private stage files the paths.toml publication renames.
global LEGACY_FOLDER_STAGE_SUFFIX := ".migration-stage"
; The registry parent of the application's keys (HKCU\Software); a test points
; it at a private key so no test reads or moves the user's real store.
global LEGACY_FOLDER_REGISTRY_PARENT := "HKCU\Software"
; Why paths.toml still names an old folder, for its warning (PATHS_FILE_REFUSALS
; of common/settings/engine/migration/legacy_folder_migration_core.lua).
global LEGACY_FOLDER_PATHS_REFUSALS := Map(
		"read_failed", "it could not be read",
		"backup_taken", "its backup name already holds other text",
		"backup_refused", "its backup could not be written",
		"write_refused", "its new text could not be written (the backup beside it holds the previous text)")





; ===============================
; ===============================
; ======= 1/ Entry moves ========
; ===============================
; ===============================

; Renames one file or folder to a free path after creating its parent.
; @param From {String} Old path.
; @param To {String} New path, known to be free.
; @returns {String} "" when renamed, else the error message.
LegacyFolderRenameInto(From, To) {
		FSAdmitWrite(From)
		SplitPath(To, , &Parent)
		try {
				if (Parent != "" && !DirExist(Parent))
						DirCreate(Parent)
				if InStr(FileExist(From), "D")
						DirMove(From, To)
				else if !FSMove(From, To)
						throw Error("The file could not be renamed.")
		} catch as MoveError {
				return MoveError.Message
		}
		return ""
}

; Whether a path is a folder that holds nothing.
; @param Dir {String}
; @returns {Boolean}
LegacyFolderIsEmptyDir(Dir) {
		if !DirExist(Dir)
				return false
		loop files, Dir . "\*", "FD"
				return false
		return true
}

; Moves one old entry into its backup slot, its destination being taken.
; Mirrors back_up_entry of common/settings/engine/migration/legacy_folder_migration_core.lua.
; @param From {String} Old path.
; @param To {String} The taken destination.
; @param Backup {String} Path the old entry takes.
; @param Report {Map} Receives a "backed_up" or a "kept" row.
LegacyFolderBackUpEntry(From, To, Backup, Report) {
		if (FileExist(Backup) != "") {
				Report["kept"].Push(Map("from", From, "to", Backup, "reason", "backup_exists"))
				return
		}
		Failure := LegacyFolderRenameInto(From, Backup)
		if (Failure == "")
				Report["backed_up"].Push(Map("from", From, "to", Backup, "taken", To))
		else if (FileExist(Backup) != "")
				; The slot was taken between the check and the move, which never
				; replaces: what arrived there stays.
				Report["kept"].Push(Map("from", From, "to", Backup, "reason", "backup_exists"))
		else
				Report["kept"].Push(Map("from", From, "to", Backup, "reason", "rename_failed", "detail", Failure))
}

; Moves one file or folder to its destination; when the destination holds
; something, moves it into the backup slot instead. Mirrors move_entry of
; common/settings/engine/migration/legacy_folder_migration_core.lua. DirMove and FSMove never replace an
; existing destination, so one that appears after the check fails the move and
; the old entry goes to its backup like any taken name.
; @param From {String} Old path.
; @param To {String} New path.
; @param Backup {String} Path the old entry takes when To is taken.
; @param Report {Map} Receives "moved", "backed_up" and "kept" rows.
LegacyFolderMoveEntry(From, To, Backup, Report) {
		if (FileExist(From) == "")
				return
		if (FileExist(To) != "") {
				; An empty folder created ahead of the migration holds no data.
				Freed := false
				if LegacyFolderIsEmptyDir(To) {
						FSAdmitWrite(To)
						try {
								DirDelete(To, false)
								Freed := true
						}
				}
				if !Freed {
						LegacyFolderBackUpEntry(From, To, Backup, Report)
						return
				}
		}
		Failure := LegacyFolderRenameInto(From, To)
		if (Failure == "")
				Report["moved"].Push(Map("from", From, "to", To))
		else if (FileExist(To) != "")
				LegacyFolderBackUpEntry(From, To, Backup, Report)
		else
				Report["kept"].Push(Map("from", From, "to", To, "reason", "rename_failed", "detail", Failure))
}

; Moves every entry of a folder into another one (a taken name goes to the
; backup folder), then removes the old folder when nothing is left in it.
; @param FromDir {String} Old folder, without a trailing backslash.
; @param ToDir {String} New folder, without a trailing backslash.
; @param BackupDir {String} Folder receiving the entries whose name is taken.
; @param Report {Map} Receives "moved", "backed_up", "kept" and "removed" rows.
; @param Left {Array} Entry names that stay where they are (another owner's).
LegacyFolderMergeEntries(FromDir, ToDir, BackupDir, Report, Left := "") {
		if !DirExist(FromDir)
				return
		; A loop files over a folder it cannot open yields nothing, as if the
		; folder were empty; the strict listing throws, and the refusal is kept.
		Names := []
		try {
				for Directories in [false, true] {
						for Path in FSListDirectoryStrict(FromDir, Directories) {
								SplitPath(Path, &Name)
								Names.Push(Name)
						}
				}
		} catch as ListError {
				Report["kept"].Push(Map("from", FromDir, "to", ToDir, "reason", "list_failed", "detail", ListError.Message))
				return
		}
		for Name in Names {
				Stays := false
				if IsObject(Left)
						for Kept in Left
								Stays := Stays || (Kept = Name)
				if !Stays
						LegacyFolderMoveEntry(FromDir . "\" . Name, ToDir . "\" . Name, BackupDir . "\" . Name, Report)
		}
		LegacyFolderRemoveIfEmpty(FromDir, Report)
}

; Removes a folder that holds nothing.
; @param Dir {String} Folder, without a trailing backslash.
; @param Report {Map} Receives the "removed" row, or a "kept" row on failure.
LegacyFolderRemoveIfEmpty(Dir, Report) {
		if !LegacyFolderIsEmptyDir(Dir)
				return
		FSAdmitWrite(Dir)
		try {
				DirDelete(Dir, false)
		} catch as DeleteError {
				Report["kept"].Push(Map("from", Dir, "to", Dir, "reason", "remove_failed", "detail", DeleteError.Message))
				return
		}
		Report["removed"].Push(Dir)
}





; =====================================
; =====================================
; ======= 2/ paths.toml rewrite =======
; =====================================
; =====================================

; Normalizes a folder spelling for comparison: one backslash separator, no
; trailing separator, TOML-escaped backslashes undone.
; @param Value {String}
; @returns {String}
LegacyFolderNormalize(Value) {
		Value := StrReplace(StrReplace(Value, "\\", "\"), "/", "\")
		return RTrim(Value, "\")
}

; Reads one single-line TOML string at Pos of Line, as the boot TOML reader
; does: a literal string as written, a basic string with its escapes decoded.
; Mirrors read_string of common/settings/engine/migration/legacy_folder_migration_core.lua.
; @param Line {String}
; @param Pos {Integer} Position of the opening quote.
; @param Value {VarRef} Receives the decoded value.
; @param After {VarRef} Receives the position after the closing quote.
; @param Kind {VarRef} Receives "basic" or "literal".
; @returns {Boolean} False when no valid string starts there.
LegacyFolderReadTomlString(Line, Pos, &Value, &After, &Kind) {
		static Escapes := Map("b", "`b", "t", "`t", "n", "`n", "f", "`f", "r", "`r", '"', '"', "\", "\") ; system-api: the escapes of AutoHotkey
		Quote := SubStr(Line, Pos, 1)
		if (Quote == "'") {
				Close := InStr(Line, "'", true, Pos + 1)
				if !Close
						return false
				Value := SubStr(Line, Pos + 1, Close - Pos - 1), After := Close + 1, Kind := "literal"
				return true
		}
		if (Quote != '"')
				return false
		Value := "", Index := Pos + 1
		while (Index <= StrLen(Line)) {
				Char := SubStr(Line, Index, 1)
				if (Char == '"') {
						After := Index + 1, Kind := "basic"
						return true
				}
				if (Char != "\") {
						Value .= Char, Index += 1
						continue
				}
				Letter := SubStr(Line, Index + 1, 1)
				if Escapes.Has(Letter) {
						Value .= Escapes[Letter], Index += 2
						continue
				}
				if (Letter !== "u" && Letter !== "U")
						return false
				Width := (Letter == "u") ? 4 : 8
				Hex := SubStr(Line, Index + 2, Width)
				if !RegExMatch(Hex, "^[0-9A-Fa-f]{" . Width . "}$")
						return false
				Code := Integer("0x" . Hex)
				if (Code > 0x10FFFF || (Code >= 0xD800 && Code <= 0xDFFF))
						return false
				Value .= Chr(Code), Index += 2 + Width
		}
		return false
}

; Spells a value as a TOML string of the kind it replaces; a literal string
; cannot hold a quote or a control character, so such a value becomes basic.
; Mirrors spell_string of common/settings/engine/migration/legacy_folder_migration_core.lua.
; @param Value {String}
; @param Kind {String} "basic" or "literal".
; @returns {String}
LegacyFolderSpellTomlString(Value, Kind) {
		if (Kind == "literal" && !RegExMatch(Value, "['\x00-\x1F\x7F]"))
				return "'" . Value . "'"
		Out := ""
		loop parse Value {
				Code := Ord(A_LoopField)
				if (A_LoopField == "\" || A_LoopField == '"')
						Out .= "\" . A_LoopField
				else if (Code == 8)
						Out .= "\b"
				else if (Code == 9)
						Out .= "\t"
				else if (Code == 10)
						Out .= "\n"
				else if (Code == 12)
						Out .= "\f"
				else if (Code == 13)
						Out .= "\r"
				else if (Code < 0x20 || Code == 0x7F)
						Out .= Format("\u{:04X}", Code)
				else
						Out .= A_LoopField
		}
		return '"' . Out . '"'
}

; Splits one `key = "value"` line of paths.toml as the boot TOML reader reads
; it: a bare or quoted key, and a basic or literal single-line string.
; Mirrors parse_assignment of common/settings/engine/migration/legacy_folder_migration_core.lua.
; @param Line {String}
; @returns {Map|String} "indent", "key", "key_text", "spacing", "value", "kind"
;   and "rest", or "" when the line is not such an assignment.
LegacyFolderParseAssignment(Line) {
		RegExMatch(Line, "^\s*", &Indent)
		Pos := Indent.Len + 1
		if RegExMatch(Line, "\G[A-Za-z0-9_-]+", &Bare, Pos) {
				Key := Bare[0], KeyText := Bare[0], After := Pos + Bare.Len
		} else {
				if !LegacyFolderReadTomlString(Line, Pos, &Key, &After, &KeyKind)
						return ""
				KeyText := SubStr(Line, Pos, After - Pos)
		}
		if !RegExMatch(Line, "\G\s*=\s*", &Spacing, After)
				return ""
		if !LegacyFolderReadTomlString(Line, After + Spacing.Len, &Value, &ValueAfter, &Kind)
				return ""
		return Map("indent", Indent[0], "key", Key, "key_text", KeyText, "spacing", Spacing[0], "value", Value,
				"kind", Kind, "rest", SubStr(Line, ValueAfter))
}

; The new value of one locator, or "" when the rule does not name it. Mirrors
; rebased of common/settings/engine/migration/legacy_folder_migration_core.lua: the old folder itself
; becomes "new", a folder below it the same folder below "under" (where the old
; folder went; "new" by default). The comparison ignores case, as Windows paths
; do, and the result keeps the separator style of the value.
; @param Value {String} Current value, decoded.
; @param Rule {Map} "old" (Array), "new" and the optional "under" and "renamed".
; @returns {String}
LegacyFolderRebased(Value, Rule) {
		if (Value == "")
				return ""
		Current := LegacyFolderNormalize(Value)
		; The trailing separators, spelled like the rest before the style below.
		RegExMatch(Value, "[\\/]+$", &Tail)
		Trailing := IsObject(Tail) ? StrReplace(StrReplace(Tail[0], "\\", "\"), "/", "\") : ""
		New := ""
		for Old in Rule["old"] {
				OldFolder := LegacyFolderNormalize(Old)
				if (Current = OldFolder) {
						New := LegacyFolderNormalize(Rule["new"]) . Trailing
						break
				}
				Prefix := OldFolder . "\"
				if (OldFolder != "" && StrLen(Current) > StrLen(Prefix) && SubStr(Current, 1, StrLen(Prefix)) = Prefix) {
						Base := Rule.Has("under") ? Rule["under"] : Rule["new"]
						New := LegacyFolderNormalize(Base) . SubStr(Current, StrLen(OldFolder) + 1) . Trailing
						break
				}
		}
		; A custom folder named like the old one becomes its parent's folder named
		; after the application (renamed_folder of the Lua core).
		if (New == "" && Rule.Has("renamed")) {
				Folder := LegacyFolderRenamedFolder(Current, Rule["renamed"])
				if (Folder != "")
						New := Folder . Trailing
		}
		if (New == "")
				return ""
		; Keep the separator style of the value; the string spelling doubles a
		; backslash of a basic string.
		if InStr(Value, "/")
				New := StrReplace(New, "\", "/")
		return New
}

; The folder a custom locator names in place of Renamed["from"]: the same
; parent, with the folder named Renamed["to"]. Only a folder whose last name is
; the old one is renamed, or its Renamed["to"] subfolder (the logger appends one
; to a folder not named after the application); any other folder is kept.
; Mirrors renamed_folder of common/settings/engine/migration/legacy_folder_migration_core.lua,
; ignoring case as Windows paths do.
; @param Folder {String} Normalized folder, without a trailing separator.
; @param Renamed {Map} "from" and "to" folder names.
; @returns {String} The new folder, or "" when the rule does not name it.
LegacyFolderRenamedFolder(Folder, Renamed) {
		SplitPath(Folder, &Leaf, &Parent)
		if (Leaf = Renamed["to"])
				SplitPath(Parent, &Leaf, &Parent)
		if (Leaf != Renamed["from"] || Parent == "")
				return ""
		return Parent . "\" . Renamed["to"]
}

; The value of one paths.toml key, or "" when no line assigns it. Mirrors
; paths_value of the Lua core.
; @param Text {String} paths.toml content.
; @param Key {String}
; @returns {String}
LegacyFolderPathsValue(Text, Key) {
		for Line in StrSplit(Text, "`n") {
				Parts := LegacyFolderParseAssignment(Line)
				if (Parts is Map) && Parts["key"] == Key
						return Parts["value"]
		}
		return ""
}

; Rewrites the paths.toml lines whose value is an old default folder or a
; folder below one, reading quoted keys, literal strings and escapes as the
; boot TOML reader does. Mirrors rewrite_paths_text of
; common/settings/engine/migration/legacy_folder_migration_core.lua.
; @param Text {String} paths.toml content.
; @param Rewrites {Array} Maps with "key", "old" (Array), "new" and an optional "under".
; @returns {String} The new text, or "" when nothing changed.
LegacyFolderRewritePathsText(Text, Rewrites) {
		Changed := false
		Out := ""
		Lines := StrSplit(Text, "`n")
		for Index, Line in Lines {
				if (Index > 1)
						Out .= "`n"
				Parts := LegacyFolderParseAssignment(Line)
				if !(Parts is Map) {
						Out .= Line
						continue
				}
				Replacement := Line
				for Rule in Rewrites {
						if (Rule["key"] !== Parts["key"])
								continue
						New := LegacyFolderRebased(Parts["value"], Rule)
						if (New == "")
								continue
						if (!Rule.Has("keep") && New !== Parts["value"]) {
								Replacement := Parts["indent"] . Parts["key_text"] . Parts["spacing"]
										. LegacyFolderSpellTomlString(New, Parts["kind"]) . Parts["rest"]
								Changed := true
						}
						break
				}
				Out .= Replacement
		}
		return Changed ? Out : ""
}

; Rewrites one paths.toml after keeping its previous text beside it. Mirrors
; rewrite_paths_file of common/settings/engine/migration/legacy_folder_migration_core.lua: both files are
; written to a private stage and renamed into place (the backup with a
; no-replace move, paths.toml with an atomic replace), so a refused or partial
; write leaves paths.toml exactly as it was. A backup holding the current text,
; left by an interrupted boot, is reused; one holding other text is kept.
; @param Path {String} paths.toml.
; @param Rewrites {Array} See LegacyFolderRewritePathsText.
; @returns {String} "absent", "unchanged", "rewritten", or the refusal
;   "read_failed", "backup_taken", "backup_refused" or "write_refused".
LegacyFolderRewritePathsFile(Path, Rewrites) {
		if !FileExist(Path)
				return "absent"
		try Text := FSReadStrict(Path)
		catch
				return "read_failed"
		Rewritten := LegacyFolderRewritePathsText(Text, Rewrites)
		if (Rewritten == "")
				return "unchanged"
		Backup := Path . AppDirsMigrationBackupSuffix()
		if FileExist(Backup) {
				try BackupText := FSReadStrict(Backup)
				catch
						return "backup_taken"
				if (BackupText !== Text)
						return "backup_taken"
		} else {
				; The stage names are written by this migration alone.
				Stage := Backup . LEGACY_FOLDER_STAGE_SUFFIX
				if FileExist(Stage)
						FSDelete(Stage)
				if !FSCopyCreateVerified(Path, Stage) || !FSAtomicMoveCreate(Stage, Backup) {
						FSDelete(Stage)
						return "backup_refused"
				}
		}
		Stage := Path . LEGACY_FOLDER_STAGE_SUFFIX
		if FileExist(Stage)
				FSDelete(Stage)
		if !FSWriteCreateDurable(Stage, Rewritten) || !FSAtomicMoveReplace(Stage, Path) {
				FSDelete(Stage)
				return "write_refused"
		}
		return "rewritten"
}

; The report row of one old folder, as LegacyFolderOutcomeKind names it.
; @param Report {Map} Report of the moves.
; @param Source {String} Absolute old folder.
; @param Kind {VarRef} Receives "moved", "backed_up", "kept" or "".
; @returns {Map|String} The row, or "" when the folder has none.
LegacyFolderOutcomeOf(Report, Source, &Kind) {
		for Name in ["moved", "backed_up", "kept"] {
				for Row in Report[Name] {
						; Windows paths ignore case: = rather than ==.
						if (LegacyFolderNormalize(Row["from"]) = LegacyFolderNormalize(Source)) {
								Kind := Name
								return Row
						}
				}
		}
		Kind := ""
		return ""
}

; Keeps the rewrites whose old folder did not stay where it was. Mirrors
; settle_rewrites: a refused move keeps the data in the folder paths.toml names; an
; emptied folder that could not be removed holds none.
; @param Rules {Array} Maps with "key", "old", "new" and an optional "source".
; @param Report {Map} Report of the moves.
; @returns {Array} The rewrites for LegacyFolderRewritePathsText.
LegacyFolderSettleRewrites(Rules, Report) {
		Settled := []
		for Rule in Rules {
				if Rule.Has("source") {
						Row := LegacyFolderOutcomeOf(Report, Rule["source"], &Kind)
						if (Kind == "kept" && Row["reason"] != "remove_failed")
								continue
						if (Kind == "moved" || Kind == "backed_up") {
								; A folder chosen below the old one is where its ancestor went.
								Moved := Map("key", Rule["key"], "old", Rule["old"], "new", Rule["new"], "under", Row["to"])
								if Rule.Has("renamed")
										Moved["renamed"] := Rule["renamed"]
								Settled.Push(Moved)
								continue
						}
				}
				Settled.Push(Rule)
		}
		return Settled
}

; Rewrites paths.toml from what moved; when it cannot, moves each "restorable"
; folder back to the old path the file still names, so boot never selects an
; empty folder while the user's one sits elsewhere. Mirrors publish_paths_file.
; @param PathsFile {String} paths.toml.
; @param Rules {Array} Maps with "key", "old", "new", "source", "restorable".
; @param Report {Map} Receives "paths_file" and the "restored" rows.
LegacyFolderPublishPathsFile(PathsFile, Rules, Report) {
		; An entry that stayed keeps the name the file gives it, whatever rule covers
		; its parent; an emptied folder that could not be removed holds nothing.
		Rewrites := []
		for Row in Report["kept"] {
			if (Row["reason"] == "remove_failed")
				continue
			for Key in ["ConfigDirPath", AppDirsLogsOverrideKey()]
				Rewrites.Push(Map("key", Key, "old", [Row["from"]], "new", Row["from"], "keep", true))
		}
		Rewrites.Push(LegacyFolderSettleRewrites(Rules, Report)*)
		Report["paths_file"] := LegacyFolderRewritePathsFile(PathsFile, Rewrites)
		if !LEGACY_FOLDER_PATHS_REFUSALS.Has(Report["paths_file"])
				return
		for Rule in Rules {
				if !(Rule.Has("restorable") && Rule["restorable"])
						continue
				Row := LegacyFolderOutcomeOf(Report, Rule["source"], &Kind)
				if (Kind != "moved" && Kind != "backed_up")
						continue
				Failure := LegacyFolderRenameInto(Row["to"], Row["from"])
				if (Failure == "")
						Report["restored"].Push(Map("from", Row["to"], "to", Row["from"]))
				else
						Report["kept"].Push(Map("from", Row["to"], "to", Row["from"], "reason", "restore_failed",
								"detail", Failure))
		}
}





; ===============================
; ===============================
; ======= 3/ Boot entry =========
; ===============================
; ===============================

; The former folder names, newest first, once each: Windows names ignore case,
; so a second spelling of one name would only find the same folder again.
; @returns {Array}
LegacyFolderFormerNames() {
		Names := []
		for Name in AppDirsMigrationFormerFolderNames() {
				Seen := (Name = AppDirsFolderName())
				for Known in Names
						Seen := Seen || (Known = Name)
				if !Seen
						Names.Push(Name)
		}
		return Names
}

; The Start Menu Programs folder of the profile the migration runs on: the
; cloner writes its shortcuts below A_Programs, which lies in the roaming
; AppData. Resolved from the APPDATA variable so a test's private profile
; never reaches the real Start Menu; a Start Menu redirected out of AppData is
; used only for the real profile.
; @param Programs {String} Where Windows keeps the Start Menu.
; @param AppData {String} Where Windows keeps the roaming AppData.
; @returns {String} The folder, or "" when it lies outside the profile.
LegacyFolderProgramsDir(Programs := A_Programs, AppData := A_AppData) {
		Roaming := RTrim(AppFoldersBase("APPDATA"), "\")
		Real := RTrim(AppData, "\")
		if (SubStr(Programs, 1, StrLen(Real) + 1) = Real . "\")
				return Roaming . SubStr(Programs, StrLen(Real) + 1)
		return (Roaming = Real) ? Programs : ""
}

; Reads every field of one shortcut, as FileCreateShortcut writes them back.
; @param Path {String} The .lnk.
; @returns {Map} target, working_directory, arguments, description, icon_file, icon_number, run_state.
LegacyFolderReadShortcut(Path) {
		FileGetShortcut(Path, &Target, &Dir, &Arguments, &Description, &IconFile, &IconNumber, &RunState)
		return Map("target", Target, "working_directory", Dir, "arguments", Arguments, "description", Description,
				"icon_file", IconFile, "icon_number", IconNumber, "run_state", RunState)
}

; Writes a shortcut from LegacyFolderReadShortcut's fields, then reads it back
; so a write the system silently dropped is a refusal.
; @param Path {String} The new .lnk, known to be free.
; @param Fields {Map}
LegacyFolderWriteShortcut(Path, Fields) {
		FSAdmitWrite(Path)
		SplitPath(Path, , &Dir)
		DirCreate(Dir)
		; A blank icon number or run state is left out: FileCreateShortcut takes a
		; number there or nothing.
		FileCreateShortcut(Fields["target"], Path, Fields["working_directory"], Fields["arguments"],
				Fields["description"], Fields["icon_file"], ,
				Fields["icon_number"] != "" ? Fields["icon_number"] : unset,
				Fields["run_state"] != "" ? Fields["run_state"] : unset)
		Written := LegacyFolderReadShortcut(Path)
		if (Written["arguments"] != Fields["arguments"] || Written["target"] != Fields["target"])
				throw Error("The shortcut " . Path . " did not keep its new command line.")
}

; Moves the App Cloner clones of one former name into the application's
; folders (maintainer decision, 2026-12-17): each clone's profile folder moves
; into the current root under the same relative path, and its Start Menu
; shortcut, whose command line names that profile, is rewritten to the moved
; profile in the current Start Menu folder; a shortcut without a profile (a
; native clone) just moves. A clone whose shortcut cannot be read, moved or
; rewritten keeps its profile and shortcut where they are and gets a warning
; row (not a failure: the old clone still works); while any shortcut is
; unreadable, the profiles no shortcut names stay too, since one may be its.
; @param Name {String} A former folder name.
; @param LocalAppData {String} The LocalApplicationData folder.
; @param Root {String} The application root.
; @param ProgramsDir {String} The Start Menu Programs folder, "" to leave the shortcuts.
; @param Report {Map} Receives "moved" and "warnings" rows.
; @param Ports {Map} Test seam: optional "write_shortcut" (Path, Fields).
LegacyFolderMigrateClones(Name, LocalAppData, Root, ProgramsDir, Report, Ports := "") {
		WriteShortcut := (Ports is Map && Ports.Has("write_shortcut")) ? Ports["write_shortcut"] : LegacyFolderWriteShortcut
		ProfileFolder := AppCloner_LoadFamilies(_SharedDir)["profile_folder"]
		OldProfiles := LocalAppData . "\" . Name . "\" . ProfileFolder
		NewProfiles := Root . "\" . ProfileFolder
		OldMenu := (ProgramsDir != "") ? ProgramsDir . "\" . Name : ""
		NewMenu := (ProgramsDir != "") ? ProgramsDir . "\" . AppDirsFolderName() : ""
		Warn(From, To, Detail) => Report["warnings"].Push(Map("from", From, "to", To, "detail", Detail))
		Blind := false
		; The profiles of the clones left in place: the sweep below never moves them.
		KeptIds := Map()
		KeptIds.CaseSense := false
		Shortcuts := []
		if (OldMenu != "" && DirExist(OldMenu)) {
				loop files OldMenu . "\*.lnk", "F"
						Shortcuts.Push(A_LoopFileFullPath)
		}
		for Shortcut in Shortcuts {
				SplitPath(Shortcut, &ShortcutName)
				NewShortcut := NewMenu . "\" . ShortcutName
				try Fields := LegacyFolderReadShortcut(Shortcut)
				catch as ReadError {
						Blind := true
						Warn(Shortcut, NewShortcut, ReadError.Message)
						continue
				}
				; The clone id is the profile folder its command line names.
				Id := ""
				Prefix := OldProfiles . "\"
				At := InStr(Fields["arguments"], Prefix, false)
				if (At && RegExMatch(SubStr(Fields["arguments"], At + StrLen(Prefix)), '^[^\\"\x27 ]+', &Match))
						Id := Match[0]
				if (FileExist(NewShortcut) != "") {
						if (Id != "")
								KeptIds[Id] := true
						Warn(Shortcut, NewShortcut, "a shortcut of that name already exists")
						continue
				}
				OldProfile := (Id != "") ? OldProfiles . "\" . Id : ""
				NewProfile := (Id != "") ? NewProfiles . "\" . Id : ""
				if (Id != "" && DirExist(OldProfile) && DirExist(NewProfile)) {
						KeptIds[Id] := true
						Warn(Shortcut, NewShortcut, "the profile " . NewProfile . " already exists")
						continue
				}
				Moved := false
				try {
						if (Id != "" && DirExist(OldProfile)) {
								FSAdmitWrite(OldProfile)
								DirCreate(NewProfiles)
								DirMove(OldProfile, NewProfile)
								Moved := true
						}
						Rewritten := Fields.Clone()
						if (Id != "")
								Rewritten["arguments"] := StrReplace(Fields["arguments"], OldProfile, NewProfile, false)
						WriteShortcut.Call(NewShortcut, Rewritten)
						if !FSDelete(Shortcut)
								throw Error("the old shortcut " . Shortcut . " could not be deleted")
				} catch as MoveError {
						; Back to where the old shortcut names it, which keeps working.
						if (FileExist(NewShortcut) != "")
								FSDelete(NewShortcut)
						if Moved {
							try DirMove(NewProfile, OldProfile)
							catch as BackError {
								; The clone is in the new folder while its shortcut names the old one.
								Report["kept"].Push(Map("from", NewProfile, "to", OldProfile, "reason", "restore_failed",
									"detail", BackError.Message))
								KeptIds[Id] := true
								continue
							}
						}
						if (Id != "")
								KeptIds[Id] := true
						Warn(Shortcut, NewShortcut, MoveError.Message)
						continue
				}
				if Moved
						Report["moved"].Push(Map("from", OldProfile, "to", NewProfile))
				Report["moved"].Push(Map("from", Shortcut, "to", NewShortcut))
		}
		; The profiles no shortcut names (the clone's shortcut was deleted) move too,
		; unless an unreadable shortcut may name one of them.
		if (!Blind && DirExist(OldProfiles)) {
				Ids := []
				loop files OldProfiles . "\*", "D"
						Ids.Push(A_LoopFileName)
				for Id in Ids
						if !KeptIds.Has(Id)
								LegacyFolderMoveEntry(OldProfiles . "\" . Id, NewProfiles . "\" . Id,
								Root . "\" . AppDirsMigrationBackupFolder() . "\" . Name . "\" . ProfileFolder . "\" . Id, Report)
		}
		if DirExist(OldProfiles)
				LegacyFolderRemoveIfEmpty(OldProfiles, Report)
		if (OldMenu != "" && DirExist(OldMenu))
				LegacyFolderRemoveIfEmpty(OldMenu, Report)
}

; Copies every value and subkey of From into To without replacing a value To
; already holds (the current key is newer), then checks that every value
; arrived.
; @param From {String} Old registry key.
; @param To {String} New registry key.
LegacyFolderCopyRegistryKey(From, To) {
		; A_LoopRegKey spells the root in full (HKEY_CURRENT_USER): the part below
		; the root is compared, whatever spelling From uses.
		Below(Key) => SubStr(Key, InStr(Key, "\") + 1)
		Skip := StrLen(Below(From))
		RegCreateKey(To)
		loop reg From, "KR"
				RegCreateKey(To . SubStr(Below(A_LoopRegKey . "\" . A_LoopRegName), Skip + 1))
		loop reg From, "VR" {
				Dest := To . SubStr(Below(A_LoopRegKey), Skip + 1)
				Present := true
				try RegRead(Dest, A_LoopRegName)
				catch
						Present := false
				if !Present
						RegWrite(RegRead(), A_LoopRegType, Dest, A_LoopRegName)
		}
		loop reg From, "VR"
				RegRead(To . SubStr(Below(A_LoopRegKey), Skip + 1), A_LoopRegName)
}

; Moves the storage key of each former name, newest first, into the
; application's key (maintainer decision, 2026-12-17): its values are copied
; without replacing a newer one, checked, then the old key goes, with its
; application key when nothing else is left in it. A copy or a deletion the
; system refuses is a failure row, which stops the boot like a refused folder
; move: the driver would start on an empty store while the user's state sits
; in the old key.
; @param Report {Map} Receives "moved", "removed" and "kept" rows.
; @param Copy {Func} Test seam: Copy(From, To); LegacyFolderCopyRegistryKey by default.
LegacyFolderMigrateRegistry(Report, Copy := LegacyFolderCopyRegistryKey) {
		Parent := LEGACY_FOLDER_REGISTRY_PARENT
		Current := Parent . "\" . AppDirsFolderName() . "\Storage"
		for Name in LegacyFolderFormerNames() {
				OldApp := Parent . "\" . Name
				Old := OldApp . "\Storage"
				if !Reg_KeyExists(Old)
						continue
				FSAdmitWrite(Old)
				try {
						Copy.Call(Old, Current)
						RegDeleteKey(Old)
				} catch as RegError {
						Report["kept"].Push(Map("from", Old, "to", Current, "reason", "rename_failed",
								"detail", RegError.Message))
						continue
				}
				Report["moved"].Push(Map("from", Old, "to", Current))
				Empty := true
				loop reg OldApp, "KV"
						Empty := false
				if Empty {
						try {
								RegDeleteKey(OldApp)
								Report["removed"].Push(OldApp)
						}
				}
		}
}

; Warns about the App Cloner clones left in place: a message in the Windows UI
; language (the configuration may not be read yet) names the first one; every
; one is logged. Boot goes on: the old clones still work.
; @param Report {Map} Report from LegacyFolderMigrationRun.
; @param Show {Func} Test seam: Show(Body); a warning MsgBox by default.
; @returns {Boolean} True when a warning was shown.
LegacyFolderMigrationWarnClones(Report, Show := "") {
		global _I18nLocale, _I18nCacheLoaded
		if !Report.Has("warnings") || Report["warnings"].Length == 0
				return false
		for Row in Report["warnings"]
				LoggerWarn("Boot", "Kept the App Cloner clone '{1}' where it is: it could not move to '{2}' ({3}).",
						Row["from"], Row["to"], Row["detail"])
		First := Report["warnings"][1]
		SavedLocale := _I18nLocale
		_I18nLocale := _I18nDetectSystemLocale()
		_I18nCacheLoaded := false
		try Body := Format(t("apps.cloner.migration_shortcut_kept"), First["from"], First["to"], First["detail"])
		finally {
				_I18nLocale := SavedLocale
				_I18nCacheLoaded := false
		}
		if (Show != "")
				Show.Call(Body)
		else
				Ui_MsgBox(Body, "", "Icon!")
		return true
}

; Runs the migration of the current user and queues its log lines.
; @param PathsFile {String} The paths.toml boot is about to read.
; @returns {Map} Report with "moved", "kept", "removed" and "paths_file".
LegacyFolderMigrationRun(PathsFile) {
		Report := Map("moved", [], "backed_up", [], "kept", [], "removed", [], "restored", [], "warnings", [],
				"paths_file", "absent")
		Root := RTrim(AppFoldersRoot(), "\")
		; An old entry whose destination is taken goes to
		; <root>\<backup folder>\<its path below its environment folder>.
		Backup := Root . "\" . AppDirsMigrationBackupFolder()
		LocalAppData := AppFoldersBase("LOCALAPPDATA")
		RoamingBase := AppFoldersBase(AppDirsMigrationWindowsLegacyPathsFileBaseEnv())
		ConfigBase := AppFoldersBase(AppDirsMigrationWindowsLegacyConfigBaseEnv())
		ConfigParent := AppDirsMigrationWindowsLegacyConfigParent()
		NewConfig := RTrim(AppFoldersDefaultConfigDir(), "\")
		NewLogs := RTrim(LoggerDefaultLogsDir(), "\")
		SplitPath(AppFoldersPathsFile(), &PathsName)
		; The Roaming entries back up under their own folder: the LocalAppData
		; root of the same name may hold a paths.toml too.
		RoamingBackup := Backup . "\" . AppDirsMigrationWindowsLegacyPathsFileBaseEnv()
		Names := LegacyFolderFormerNames()
		; A transition an old build left beside its paths.toml is settled in
		; place before anything moves: its journal names the old locator and
		; folders, and once paths.toml left, boot recovery would only look beside
		; the new one. A build that died while it first wrote paths.toml left the
		; journal alone. Quarantine throws, as it does at boot.
		for Name in Names {
				for OldPaths in [LocalAppData . "\" . Name . "\" . PathsName, RoamingBase . "\" . Name . "\" . PathsName] {
						if (FileExist(OldPaths) != "" || FileExist(ConfigTransitionWalPath(OldPaths)) != "")
								ConfigTransitionRecoverAtBootOrThrow(OldPaths)
				}
		}
		Rules := []
		for Name in Names {
				OldLocal := LocalAppData . "\" . Name
				OldConfig := ConfigBase . "\" . ConfigParent . "\" . Name
				RoamingDir := RoamingBase . "\" . Name
				; The App Cloner clones of this name first: each clone's shortcut names
				; its profile, so they move together and the shortcut is rewritten
				; (a clone that cannot follow stays, with a warning). Then the newest
				; place of this name: the LocalAppData root, without the profiles a
				; kept clone still uses.
				LegacyFolderMigrateClones(Name, LocalAppData, Root, LegacyFolderProgramsDir(), Report)
				if DirExist(OldLocal)
						LegacyFolderMergeEntries(OldLocal, Root, Backup . "\" . Name, Report,
								[AppCloner_LoadFamilies(_SharedDir)["profile_folder"]])
				; The first builds' Roaming paths.toml, and the bootstrap.log they
				; wrote beside it: it joins the default logs folder after the old logs
				; merged, so it never takes that folder's place.
				LegacyFolderMoveEntry(RoamingDir . "\" . PathsName, AppFoldersPathsFile(),
						RoamingBackup . "\" . Name . "\" . PathsName, Report)
				LegacyFolderMoveEntry(RoamingDir . "\" . AppDirsLogBootstrapName(),
						NewLogs . "\" . AppDirsLogBootstrapName(),
						RoamingBackup . "\" . Name . "\" . AppDirsLogBootstrapName(), Report)
				LegacyFolderRemoveIfEmpty(RoamingDir, Report)
				LegacyFolderMoveEntry(OldConfig, NewConfig, Backup . "\" . ConfigParent . "\" . Name, Report)
				; The configuration folder moves in one rename, so a locator that
				; cannot follow it gets it back; the logs folder only follows. A
				; folder chosen below the old root follows the root.
				Rules.Push(Map("key", "ConfigDirPath", "old", [OldConfig], "new", NewConfig, "source", OldConfig,
						"restorable", true))
				Rules.Push(Map("key", "ConfigDirPath", "old", [OldLocal . "\config"], "new", NewConfig,
						"source", OldLocal . "\config", "restorable", true))
				Rules.Push(Map("key", "ConfigDirPath", "old", [OldLocal], "new", Root))
				Rules.Push(Map("key", AppDirsLogsOverrideKey(), "old", [OldLocal . "\logs"], "new", NewLogs,
						"source", OldLocal . "\logs"))
				; Any other folder chosen below the old root moved with it.
				Rules.Push(Map("key", AppDirsLogsOverrideKey(), "old", [OldLocal], "new", Root))
		}
		; A rename keeps the runtime folder's protected ACL and file identity, which
		; its root-owner.json receipt records; the second old folder, when the first
		; one already moved, goes to the backup.
		for LegacyOllama in AppDirsMigrationWindowsLegacyOllamaFolders()
				LegacyFolderMoveEntry(LocalAppData . "\" . LegacyOllama, AppFoldersManagedOllamaRoot(),
						Backup . "\" . LegacyOllama, Report)
		; The registry store of each former name, before anything reads storage.
		LegacyFolderMigrateRegistry(Report)
		LegacyFolderPublishPathsFile(PathsFile, Rules, Report)
		LegacyFolderLogReport(Report)
		return Report
}

; The kept rows of a report whose move the system refused (the Windows twin of
; failures() in common/settings/engine/migration/legacy_folder_migration_core.lua):
; the old entry still holds the user's data, so boot must not start on the new,
; empty folder. A taken backup slot or an emptied folder left behind keeps no
; data away and stays a warning.
; @param Report {Map} Report from LegacyFolderMigrationRun.
; @returns {Array} The kept rows that stop the boot.
LegacyFolderMigrationFailures(Report) {
		static Refused := Map("rename_failed", true, "parent_unavailable", true, "list_failed", true,
				"restore_failed", true, "refused", true)
		Failures := []
		for Row in Report["kept"] {
				if Refused.Has(Row["reason"])
						Failures.Push(Row)
		}
		return Failures
}

; Stops the boot when a move was refused: a blocking message in the user's
; language names the first refused move (every refusal is already logged), then
; the process exits; the next start retries. The configuration that names the
; user's language may be one of the folders that did not move, so the message
; uses the Windows UI language, which the catalogues load lazily (t()).
; @param Report {Map} Report from LegacyFolderMigrationRun.
; @param Show {Func} Test seam: Show(Title, Body); a blocking MsgBox and ExitApp by default.
; @returns {Boolean} True when the boot must stop.
LegacyFolderMigrationStopOnFailure(Report, Show := "") {
		global _I18nLocale, _I18nCacheLoaded
		Failures := LegacyFolderMigrationFailures(Report)
		if (Failures.Length == 0)
				return false
		First := Failures[1]
		SavedLocale := _I18nLocale
		_I18nLocale := _I18nDetectSystemLocale()
		_I18nCacheLoaded := false
		try {
				Title := t("launcher.fatal.title")
				Body := Format(t("startup.folder_migration_failed"), First["from"], First["to"],
						First.Has("detail") ? First["detail"] : First["reason"])
		} finally {
				; The boot exits below; a caller that goes on keeps its own locale.
				_I18nLocale := SavedLocale
				_I18nCacheLoaded := false
		}
		LoggerError("Boot", "Boot stopped: '{1}' could not be moved to '{2}'; the next start retries.",
				First["from"], First["to"])
		if (Show != "") {
				Show.Call(Title, Body)
				return true
		}
		; The shared caption owner names the application; the fatal title leads the body.
		Ui_MsgBox(Title . "`n`n" . Body, "", "Iconx")
		ExitApp(1)
}

; Logs a migration report; before LoggerInit the lines are queued.
; @param Report {Map} Report from LegacyFolderMigrationRun.
LegacyFolderLogReport(Report) {
		for Row in Report["moved"]
				LoggerInfo("Boot", "Moved legacy folder entry '{1}' to '{2}'.", Row["from"], Row["to"])
		for Row in Report["backed_up"]
				LoggerWarn("Boot", "Moved legacy folder entry '{1}' to the backup '{2}': '{3}' is already taken.",
						Row["from"], Row["to"], Row["taken"])
		; The reason phrases of KEPT_REASONS in common/settings/engine/migration/legacy_folder_migration_core.lua.
		Reasons := Map("backup_exists", "a backup already exists", "list_failed", "its folder could not be listed",
				"remove_failed", "its emptied folder could not be removed",
				"restore_failed", "it could not be moved back to the folder paths.toml names",
			"rename_failed", "the system refused the move", "parent_unavailable", "its new parent folder could not be created",
			"refused", "the setting naming it could not be stored")
		for Row in Report["kept"]
				LoggerWarn("Boot", "Kept legacy folder entry '{1}': {2} at '{3}' ({4}).", Row["from"],
						Reasons.Has(Row["reason"]) ? Reasons[Row["reason"]] : "it could not be moved",
						Row["to"], Row.Has("detail") ? Row["detail"] : Row["reason"])
		for Dir in Report["removed"]
				LoggerInfo("Boot", "Removed the emptied legacy folder '{1}'.", Dir)
		if (Report["paths_file"] == "rewritten")
				LoggerInfo("Boot", "paths.toml now names the new default folders; its previous text is kept beside it.")
		else if LEGACY_FOLDER_PATHS_REFUSALS.Has(Report["paths_file"])
				LoggerWarn("Boot", "paths.toml still names an old default folder: {1}.",
						LEGACY_FOLDER_PATHS_REFUSALS[Report["paths_file"]])
		for Row in Report["restored"]
				LoggerWarn("Boot", "Moved '{1}' back to '{2}', the folder paths.toml still names.", Row["from"], Row["to"])
}
