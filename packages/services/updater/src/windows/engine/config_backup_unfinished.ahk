; updater/engine/config_backup_unfinished.ahk

; ==============================================================================
; MODULE: Updater / Unfinished Restore
; DESCRIPTION:
; Writes the files of a restore so that they end up all new or all old, and undoes at the
; next start one a power cut stopped. The Windows port of
; common/updater/engine/config_backup/unfinished.lua, whose header says why.
; ==============================================================================

_ConfigBackup_Marker(ConfigDir, Rules) => _ConfigBackup_Join(ConfigDir, Rules["folder"] . "/" . Rules["unfinished"])

; Writes the copies of a backup over the current configuration, all or none.
; @param Pre {Map} The backup of what is replaced.
; @returns {Boolean} False, once what was written is undone, when one of them fails.
_ConfigBackup_WriteBack(Source, Files, ConfigDir, Pre, Rules) {
	Replaced := Map(), Added := [], Quoted := []
	Replaced.CaseSense := "Off"
	for _, Relative in Pre["files"]
		Replaced[Relative] := true
	for _, Relative in Files
		if !Replaced.Has(Relative)
			Added.Push(Relative), Quoted.Push(JsonStringLiteral(Relative))
	Marker := _ConfigBackup_Marker(ConfigDir, Rules)
	Text := '{"schema_version":' . CONFIG_BACKUP_SCHEMA_VERSION . ',"pre":' . JsonStringLiteral(Pre["id"])
		. ',"added":[' . _ConfigBackup_JoinArray(Quoted) . "]}"
	try Marked := FSWriteDurable(Marker, Text) && FSUtf8ExactMatches(Marker, Text)
	catch
		Marked := false
	if !Marked {
		try LoggerError("ConfigBackup", "Restore refused: its marker cannot be written in '{1}'.", Marker)
		return false
	}
	for _, Relative in Files {
		if !FSCopyReplaceAtomic(_ConfigBackup_Join(Source, Relative), ConfigDir, Relative, &Detail) {
			try LoggerError("ConfigBackup", "Restore failed writing '{1}': {2}; the replaced configuration is in {3}.",
				Relative, Detail, Pre["path"])
			_ConfigBackup_Undo(ConfigDir, Pre, Added, Marker)
			return false
		}
	}
	try FSDeleteStrict(Marker)
	catch as Err {
		try LoggerError("ConfigBackup", "Restore failed: its marker stays: {1}.", RTrim(Err.Message, "."))
		_ConfigBackup_Undo(ConfigDir, Pre, Added, Marker)
		return false
	}
	return true
}

; Puts back what a restore replaced, and removes what it added.
; @returns {Boolean} Whether everything is as before.
_ConfigBackup_Undo(ConfigDir, Pre, Added, Marker) {
	Whole := true
	for _, Relative in Pre["files"] {
		Kept := _ConfigBackup_Join(Pre["path"], "config/" . Relative)
		; The file that refused the restore refuses this too, and still holds what it held
		if FSSameBytes(Kept, _ConfigBackup_Join(ConfigDir, Relative))
			continue
		if !FSCopyReplaceAtomic(Kept, ConfigDir, Relative, &Detail) {
			Whole := false
			try LoggerError("ConfigBackup", "The restore could not be undone for '{1}': {2}; what it replaced is in {3}.",
				Relative, Detail, Pre["path"])
		}
	}
	try {
		for _, Relative in Added
			FSDeleteStrict(_ConfigBackup_Join(ConfigDir, Relative))
		if Whole
			FSDeleteStrict(Marker)
	} catch as Err {
		try LoggerError("ConfigBackup", "The restore could not be undone: {1}; what it replaced is in {2}.",
			RTrim(Err.Message, "."), Pre["path"])
		return false
	}
	if Whole
		try LoggerInfo("ConfigBackup", "The restore is undone; the settings are those of {1}.", Pre["path"])
	return Whole
}

; Undoes a restore the program did not finish. Called at the start, before the settings are read.
; @returns {Boolean} Whether it did: false when there is nothing to undo or it failed (logged).
ConfigBackup_Recover(ConfigDir, Rules := ConfigBackup_Rules()) {
	Marker := _ConfigBackup_Marker(ConfigDir, Rules)
	if !FSExists(Marker)
		return false
	try LoggerStart("ConfigBackup", "A restore was cut; putting the replaced settings back…")
	try {
		Read := JsonParse(FSReadStrict(Marker))
		Trusted := Read is Map && Read.Get("schema_version", 0) == CONFIG_BACKUP_SCHEMA_VERSION && Read.Get("added", 0) is Array
		Pre := Trusted ? _ConfigBackup_Load(ConfigDir, Read.Get("pre", ""), Rules) : 0
		if Pre
			for _, Relative in Read["added"]
				Trusted := Trusted && ConfigBackup_IsContained(Relative)
	} catch as Err {
		try LoggerError("ConfigBackup", "The cut restore cannot be undone: {1}.", RTrim(Err.Message, "."))
		return false
	}
	if !Trusted || !Pre {
		try LoggerError("ConfigBackup", "The cut restore cannot be undone: its marker or its backup is invalid.")
		return false
	}
	if !_ConfigBackup_Undo(ConfigDir, Pre, Read["added"], Marker)
		return false
	try LoggerSuccess("ConfigBackup", "The settings from before the cut restore are back.")
	_ConfigBackup_Untold(true)
	return true
}

; Whether an undone restore is still to be told. Reading it forgets it.
_ConfigBackup_Untold(Undone := false) {
	static Untold := false
	Was := Untold, Untold := Undone
	return Was
}

; Says once that a cut restore was undone. The start calls it later than ConfigBackup_Recover,
; which runs before the language of the settings is known.
; @param NotifyFn {Func} Test seam, called like NotifierSend.
ConfigBackup_TellUndone(NotifyFn := NotifierSend) {
	if !_ConfigBackup_Untold()
		return
	try NotifyFn.Call(t("dialog.backup.restore_undone"), Map("level", "warning"))
	catch as Err
		try LoggerError("ConfigBackup", "The notice of an undone restore was not shown: {1}.", RTrim(Err.Message, "."))
}
