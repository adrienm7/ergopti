; updater/engine/config_backup_code.ahk

; ==============================================================================
; MODULE: Updater / The Personal Code Of A Configuration
; DESCRIPTION:
; What a configuration made on another computer would run here, and how it comes
; in without that. The Windows port of
; common/updater/engine/config_backup/personal_code.lua.
;
; FEATURES & RATIONALE:
; 1. Code is the files the shared rules name, by extension or by name, and every
;    key bound to an action that starts a program: its value is a line of the
;    settings, named « <binding>__<action> » on every system. The actions are
;    those the catalogue marks `launches`.
; 2. What is already here, to the byte, asks nothing, and neither does code only another
;    system runs: it comes in for the day the settings go back there. Who refuses the code
;    refuses that one too.
; 3. The settings are read again once changed: whatever still starts a program or
;    turns the code of this computer on refuses the whole.
; ==============================================================================





; ================================
; ================================
; ======= 1/ What It Holds =======
; ================================
; ================================

; Whether a file is code.
; @param Extensions {Array} code_runs for what this computer runs, code_extensions for any computer.
_ConfigBackup_IsCode(Relative, Rules, Extensions) {
	if _ConfigBackup_EndsWith(Extensions, Relative)
		return true
	SplitPath(Relative, &Name)
	for _, CodeFile in Rules["code_files"]
		if StrLower(Name) == CodeFile
			return true
	return false
}

_ConfigBackup_IsSettings(Relative, Rules) {
	SplitPath(Relative, &Name)
	return StrLower(Name) == Rules["settings_file"]
}

; What a configuration to bring in would run and that is not already here.
; @returns {Map|String} code (Boolean) and launchers, how many keys start a program; "" for nothing.
ConfigBackup_HoldsCode(ConfigDir, Source, Rules := ConfigBackup_Rules()) {
	Code := false, Launchers := 0
	for _, Relative in _ConfigBackup_Travelling(Source, Rules) {
		Incoming := _ConfigBackup_Join(Source, Relative), Current := _ConfigBackup_Join(ConfigDir, Relative)
		if _ConfigBackup_IsCode(Relative, Rules, Rules["code_runs"])
			Code := Code || !FSSameBytes(Incoming, Current)
		else if _ConfigBackup_IsSettings(Relative, Rules) {
			try Launchers += _ConfigBackup_ForeignLaunchers(Incoming, Current).Length
			catch
				; Settings nobody can read may hold such a key
				Launchers += 1
		}
	}
	return Code || Launchers ? Map("code", Code, "launchers", Launchers) : ""
}

; Changes the private copy of some settings; every other line stays as it is.
; @throws {Error} When it cannot.
_ConfigBackup_Rewrite(Incoming, Updates) {
	if !FSWriteDurable(Incoming, TOML_BuildConfigDocumentCandidate(FSReadStrict(Incoming), Updates, [])["content"])
		throw Error("the saved settings could not be written")
}

; The current settings, for comparison: none when they are missing or unreadable.
_ConfigBackup_CurrentSettings(Current) {
	if FileExist(Current) {
		try return TOML_ParseDocument(FSReadStrict(Current))
		catch as Err
			LoggerWarn("ConfigBackup", "The current settings are unreadable: {1}.", RTrim(Err.Message, "."))
	}
	return Map()
}





; ============================================
; ============================================
; ======= 2/ Keys That Start a Program =======
; ============================================
; ============================================

; The « __<action> » endings of the values that start a program.
_ConfigBackup_LaunchSuffixes() {
	static Suffixes := 0
	if !Suffixes {
		Suffixes := []
		for Id, Action in GestureActionCatalogueData().Actions
			if Action.HasOwnProp("Launches")
				Suffixes.Push("__" . Id)
	}
	return Suffixes
}

; Whether a text could hold such a key. An escape can spell any name.
_ConfigBackup_MayLaunch(Text) {
	if InStr(Text, "\u") || InStr(Text, "\x")
		return true
	for _, Suffix in _ConfigBackup_LaunchSuffixes()
		if InStr(Text, Suffix, true)
			return true
	return false
}

; Adds every value of an action that starts a program, by its rendered path.
; @param Section {String} The rendered path of Node.
; @param Listed {Boolean} Whether Node is inside a list, where one key cannot be taken out.
_ConfigBackup_AddLaunchers(Found, Node, Section := "", Listed := false) {
	for Key, Value in Node {
		if Node is Map {
			for _, Suffix in _ConfigBackup_LaunchSuffixes()
				if StrLen(Key) > StrLen(Suffix) && SubStr(Key, -StrLen(Suffix)) == Suffix
					Found[Section . "." . TOML_RenderKey(Key)] := {Section: Section, Key: Key, Value: Value, Listed: Listed}
		}
		if Value is Map || Value is Array
			_ConfigBackup_AddLaunchers(Found, Value, (Section == "" ? "" : Section . ".") . TOML_RenderKey(String(Key)), Listed || Node is Array)
	}
	return Found
}

; The values of a settings file that start a program and are not those of this computer.
; @returns {Array} Of {Section, Key, Value, Listed}.
; @throws {Error} For settings that may hold some and cannot be read.
_ConfigBackup_ForeignLaunchers(Incoming, Current) {
	Text := FSReadStrict(Incoming), Foreign := []
	if !_ConfigBackup_MayLaunch(Text)
		return Foreign
	Mine := _ConfigBackup_AddLaunchers(Map(), _ConfigBackup_CurrentSettings(Current))
	for Path, Launcher in _ConfigBackup_AddLaunchers(Map(), TOML_ParseDocument(Text)) {
		Same := Mine.Has(Path) && Launcher.Value is String && Mine[Path].Value is String && Mine[Path].Value == Launcher.Value
		if !Same
			Foreign.Push(Launcher)
	}
	return Foreign
}

; Takes these values out of settings that come in: such a key then starts nothing.
; @throws {Error} When one stays.
_ConfigBackup_LeaveLaunchersOut(Incoming, Current) {
	Foreign := _ConfigBackup_ForeignLaunchers(Incoming, Current), Updates := []
	if !Foreign.Length
		return
	for _, Launcher in Foreign {
		if Launcher.Listed
			throw Error("a key that starts a program is in a list")
		Updates.Push({Section: Launcher.Section, Key: Launcher.Key, Delete: 1})
	}
	_ConfigBackup_Rewrite(Incoming, Updates)
	if _ConfigBackup_ForeignLaunchers(Incoming, Current).Length
		throw Error("a key that starts a program stayed")
}





; ===================================
; ===================================
; ======= 3/ Without the Code =======
; ===================================
; ===================================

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
; that were not on: who refuses the code of a file did not agree to that either.
; @param Incoming {String} The private copy of these settings, changed in place.
; @throws {Error} When they cannot be held back.
_ConfigBackup_HoldBack(Incoming, Current, Switches) {
	Document := TOML_ParseDocument(FSReadStrict(Incoming)), Here := _ConfigBackup_CurrentSettings(Current)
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
	_ConfigBackup_Rewrite(Incoming, Updates)
	Document := TOML_ParseDocument(FSReadStrict(Incoming))
	for _, Parts in Held
		for _, Found in _ConfigBackup_Spelled(Document, Parts)
			if !_ConfigBackup_IsOn(Found.Value, false)
				throw Error("a switch stayed on")
}

; Takes the code out of what comes in, the keys that start a program, and the switches that
; would run the code here.
; @returns {Array} The files that stay.
_ConfigBackup_WithoutCode(ConfigDir, Source, Files, Rules) {
	Kept := []
	for _, Relative in Files {
		if _ConfigBackup_IsCode(Relative, Rules, Rules["code_extensions"])
			continue
		if _ConfigBackup_IsSettings(Relative, Rules) {
			Incoming := _ConfigBackup_Join(Source, Relative), Current := _ConfigBackup_Join(ConfigDir, Relative)
			_ConfigBackup_HoldBack(Incoming, Current, Rules["code_switches"])
			_ConfigBackup_LeaveLaunchersOut(Incoming, Current)
		}
		Kept.Push(Relative)
	}
	return Kept
}
