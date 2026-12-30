; tests/fixtures/onboarding/finish_commit_body.ahk

; The wizard commit runs whole in this private child over owners that only say
; what they were asked and answer what the scenario gives them, so each answer
; an owner should never give is seen refused. Nothing is written.

global _SharedDir := A_ScriptDir, _PathsFile := "paths.toml", _DefaultLogsDir := "logs", _AhkSubDir := "ahk\"
global _ConfigDir := "", _DefaultConfigDir := "", ConfigurationFile := ""
global _ob_locale := "en", ONBOARDING_FIRST_RUN_LOCALE := "en"
; What the owners answer, set anew for each row, and the events of the row.
global _FCW := {}, _FCW_Seen := []

_FCW_Note(Text) => _FCW_Seen.Push(Text)
_FCW_Say(Text) => FileAppend(Text . "`n", "*", "UTF-8")

; As the shipped owner: an empty path is no folder.
ConfigTransitionNormalizeConfigDir(Path) => Path == "" ? false : Path
ConfigTransitionAcquireLifecycleBundle(Locator, Paths) {
	_FCW_Note("critical=" . A_IsCritical)
	if _FCW.detailed
		_FCW_Note("claimed" . _FCW_Names(Paths, (Path) => Path))
	return Map("kind", "bundle_acquired", "bundle", { paths: Paths })
}
ConfigTransitionResultIs(Result, Kind) => Result.Get("kind", "") == Kind
ConfigSchemaPrepareOwnedSource(*) => true
ConfigMigrateStampNewFile(Updates, *) => (Updates.Push({ Section: "_meta", Key: "schema_version", Value: 1 }), Updates)
_ConfigPrepareTypedUpdates(Updates) => Updates
TOML_BuildConfigUpdatedContent(Path, Updates) {
	if _FCW.detailed
		_FCW_Note("written" . _FCW_Names(Updates, (Row) => Row.Key))
	return _FCW.rendered
}
ConfigMigrateBoot(*) => _FCW.admission
ConfigTransitionExpectedOld(*) => _FCW.expected
ConfigTransitionPresentTarget(Path, *) => Map("path", Path)
ConfigTransitionCurrentLogsOverride() => ""
ConfigTransitionPathsTomlContent(*) => "locator"
ConfigTransitionCommitOwned(Locator, Targets, *) {
	if _FCW.detailed
		_FCW_Note("published" . _FCW_Names(Targets, (Target) => Target["path"]))
	return _FCW.committed
}
ConfigTransitionSettleRefusedReload(*) => 0
ConfigTransitionLogFailure(Tag, *) => _FCW_Note("failure logged for " . Tag)
ReloadPreservingSuspend(Teardown, *) {
	if _FCW.detailed
		_FCW_Note("reload asked with teardown " . Teardown)
	return _FCW.reloaded
}
ConfigTransitionRollbackOwned(*) => _FCW.rolledBack
ConfigTransitionRetainBarrier(*) => _FCW.retained
TapHoldConfigPathBeside(Path) => "tap_hold.toml"
TapHoldImportImage(*) => Map("source_present", 0, "source_content", "", "content", "keys")
TapHoldImportBackup(*) => ""
TapHoldRecommendedLayer(*) => Map("layer_id", "nav")
TapHoldPresetEntersLayer(*) => true
KeymapLayers_UserFilePathFromVocabulary(*) => "layers.toml"
TapHoldLayerImportImage(*) => _FCW.layer ? Map("content", "layer", "source_content", "") : _FCW_Fail()
_FCW_Fail() {
	throw Error("the layer became unreadable")
}
_ConfigWriteTerminalRelease(*) => _FCW_Note("released")
_Onboarding_Translate(Code, Key) => Key
Ui_MsgBox(Text, *) => _FCW_Note("told " . Text)
LoggerInfo(*) => 0
LoggerError(Tag, Text, Values*) => _FCW.logged ? _FCW_Note("logged " . Format(Text, Values*)) : 0
; Makes a folder with its parents, as the built-in does, but for the one folder
; the scenario refuses.
DirCreate(Path) {
	if Path == _FCW.refused
		throw Error("the settings folder is refused")
	Failure := DllCall("shell32\SHCreateDirectoryExW", "Ptr", 0, "Str", RTrim(Path, "\"), "Ptr", 0, "Int")
	if Failure && !DirExist(Path)
		throw OSError(Failure, -1, Path)
}

; The file names, or other names, of a list.
_FCW_Names(List, NameFn) {
	Text := ""
	for Item in List {
		SplitPath(NameFn.Call(Item), &Name)
		Text .= " " . Name
	}
	return Text
}

; Owners that all answer well.
_FCW_Reset() {
	global _FCW, _FCW_Seen, _ConfigDir, _DefaultConfigDir, ConfigurationFile
	_FCW := { rendered: Map("kind", "rendered", "content", "new", "source_present", 1, "source_content", "old"),
		admission: (Old, Present, New) => Old == "old" && Present == 1 && New == "new", expected: Map(),
		committed: Map("kind", "committed_new"), reloaded: 1, rolledBack: Map("kind", "recovered_old"), retained: 1,
		detailed: false, folder: "", keys: [], layer: true, logged: false, refused: "" }
	_FCW_Seen := []
	_ConfigDir := _DefaultConfigDir := A_ScriptDir . "\", ConfigurationFile := A_ScriptDir . "\config.toml"
}

; Commits once and says what came of it.
_FCW_Row(Label, Change := 0) {
	_FCW_Reset()
	if Change
		Change.Call()
	Critical("On")
	Result := _Onboarding_Commit("fr", _FCW.folder, [], _FCW.keys)
	Kept := A_IsCritical
	Critical("Off")
	Text := ""
	for Event in _FCW_Seen
		Text .= ", " . Event
	_FCW_Say(Label . ": " . Result . Text . (Kept ? "" : ", critical lost"))
}

_FCW_Rendered() {
	for Label, Change in Map("1 not rendered", (R) => R["kind"] := "refused", "2 no content", (R) => R.Delete("content"),
		"3 odd content", (R) => R["content"] := 3, "4 no presence", (R) => R.Delete("source_present"),
		"5 odd presence", (R) => R["source_present"] := "1", "6 no source", (R) => R.Delete("source_content"),
		"7 odd source", (R) => R["source_content"] := 3)
		_FCW_Row(Label, _FCW_Alter.Bind(Change))
}
_FCW_Alter(Change) => Change.Call(_FCW.rendered)

_FCW_Admitted() {
	_FCW_Row("no judge", () => _FCW.admission := 0)
	_FCW_Row("refused", () => _FCW.admission := (*) => false)
	_FCW_Row("no fingerprint", () => _FCW.expected := false)
	_FCW_Row("admitted")
}

_FCW_Committed() {
	Answer(Extra*) => (*) => _FCW.committed := Map("kind", "refused", Extra*)
	_FCW_Row("undone", Answer())
	_FCW_Row("not retained", Answer("barrier_retained", 0))
	_FCW_Row("odd answer", Answer("barrier_retained", "1"))
	_FCW_Row("retained", Answer("barrier_retained", 1))
}

_FCW_Reloaded() {
	Answer(Reloaded, Kind, Retained) => (*) => (_FCW.reloaded := Reloaded, _FCW.rolledBack := Map("kind", Kind),
		_FCW.retained := Retained)
	_FCW_Row("refused", Answer(0, "recovered_old", 1))
	_FCW_Row("odd answer", Answer("1", "recovered_old", 1))
	_FCW_Row("odd number", Answer(2, "recovered_old", 1))
	_FCW_Row("nothing left", Answer(0, "absent", 1))
	_FCW_Row("not undone", Answer(0, "unknown", 1))
	_FCW_Row("not held", Answer(0, "unknown", 0))
}

; No folder typed: the default one, or the one in use when no default is known.
_FCW_Folder() {
	global _ConfigDir, _DefaultConfigDir
	Shown() => _FCW_Say("folder=" . _ConfigDir . " file=" . ConfigurationFile)
	_FCW_Row("no default", () => _DefaultConfigDir := "")
	Shown()
	_FCW_Row("default unknown", ForgetDefault)
	Shown()
	_FCW_Row("no folder at all", () => _ConfigDir := _DefaultConfigDir := "")
	Shown()
	ForgetDefault() {
		global _DefaultConfigDir := unset
	}
}

; Every file claimed before the commit, and what is then published.
_FCW_Files() {
	Asked(Folder, Keys, Layer) => (*) => (_FCW.detailed := true, _FCW.folder := Folder, _FCW.keys := Keys,
		_FCW.layer := Layer)
	_FCW_Row("answers", Asked("", [], true))
	_FCW_Row("moved", Asked(A_ScriptDir . "\moved\", [], true))
	_FCW_Say("made=" . (DirExist(A_ScriptDir . "\moved\ahk") ? 1 : 0))
	_FCW_Row("keys", Asked("", ["left_alt"], true))
	_FCW_Row("keys without their layer", Asked("", ["left_alt"], false))
}

; The settings folder itself is refused, never the one below it.
_FCW_Refused() {
	global _FCW
	Folder := A_ScriptDir . "\moved\"
	_FCW_Row("refused", () => (_FCW.folder := _FCW.refused := Folder, _FCW.logged := true))
	_FCW_Say("made=" . (DirExist(Folder) ? 1 : 0) . " file=" . ConfigurationFile)
}

OnError((Failure, *) => (_FCW_Say("failed " . Failure.Message), ExitApp(1)))
%"_FCW_" . A_Args[1]%()
ExitApp(0)
