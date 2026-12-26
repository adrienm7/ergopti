; tests/unit/metrics/engine/privacy_edges/test_collection_choice.ahk

; ==============================================================================
; MODULE: Collection Choice Tests
; DESCRIPTION:
; Whether typing is counted is the person's own choice: it is written down first,
; holds only once the file took it, and stays as it was when it did not.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

; Runs a body over a configuration file of its own, the choice off.
_MCN_Run(Body) {
	global ConfigurationFile, _SaveFullConfigReady
	Path := ConfigurationFile, Ready := IsSet(_SaveFullConfigReady) ? _SaveFullConfigReady : unset, Choice := MetricsShortcuts.enabled
	try {
		ConfigurationFile := _FSWL_Path() . "-choice.toml", _SaveFullConfigReady := true
		AssertEqual("absent", ConfigMigrateBoot(ConfigurationFile)["status"])
		MetricsShortcuts.enabled := false
		Body.Call()
	} finally {
		if FileExist(ConfigurationFile)
			FileDelete(ConfigurationFile)
		ConfigurationFile := Path, _SaveFullConfigReady := Ready?, MetricsShortcuts.enabled := Choice
	}
}

_MCN_Written() {
	Seen := "", Told := ""
	Writer(Answer) => (Path, Updates) => (Seen .= Updates[1].Section . "." . Updates[1].Key . "=" . (Updates[1].Value is TOML_Bool ? Updates[1].Value.Value : "no choice") . "/" . MetricsShortcuts.enabled . " ", Answer)
	Notify(Message, Options := "") => (Told .= Message, 1)
	Ask(Target, Answer) => MS_CommitPreference("enabled", Target, Writer(Answer), Notify) . " " . MetricsShortcuts.enabled
	AssertEqual("1 1 metrics.enabled=1/0 ", Ask("yes", 1) . " " . Seen, "it is written before it holds")
	Seen := ""
	AssertEqual("1 0 metrics.enabled=0/1 ", Ask(0, 1) . " " . Seen)
	AssertEqual("", Told)
	AssertEqual("0 0", Ask(true, 0), "a refused file changes nothing")
	AssertTrue(Told != "", "and the person is told")
}
Test("Collection choice: it holds once it is written down (collection-choice-written)", _MCN_Run.Bind(_MCN_Written))

_MCN_Unknown() {
	Failure := 0
	try _MS_BuildPreferencePlan("Other", true)
	catch ValueError as Err
		Failure := Err
	AssertTrue(IsObject(Failure))
	AssertEqual("Unknown metrics preference 'Other'.", Failure.Message)
	AssertEqual("enabled ", _MS_PreferenceConfigKey("enabled") . " " . _MS_PreferenceConfigKey("Enabled"), "a name is written one way")
	global _SaveFullConfigReady := false
	global _LOGGER_ERROR_ENABLED, _LOGGER_TEST_SINK, _LOGGER_DEDUP_KEY := ""
	Told := "", Lines := "", Errors := _LOGGER_ERROR_ENABLED, Sink := _LOGGER_TEST_SINK
	try {
		_LOGGER_ERROR_ENABLED := true, LoggerSetTestSink((Line) => Lines .= Line)
		AssertEqual(0, MS_CommitPreference("enabled", true, 0, (Message, *) => (Told .= Message, 1)))
	} finally _LOGGER_ERROR_ENABLED := Errors, LoggerSetTestSink(Sink)
	AssertContains(Lines, "Could not persist the 'enabled' metrics preference: ")
	AssertEqual("0 1", MetricsShortcuts.enabled . " " . (Told != ""))
}
Test("Collection choice: an unknown name or a missing file changes nothing (collection-choice-unknown)", _MCN_Run.Bind(_MCN_Unknown))
