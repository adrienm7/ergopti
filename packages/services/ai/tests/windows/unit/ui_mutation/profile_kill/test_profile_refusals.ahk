; tests/unit/ai/ui_mutation/profile_kill/test_profile_refusals.ahk

; ==============================================================================
; MODULE: AI Profile Refusals
; DESCRIPTION:
; What the profile commands answer when a piece they need is refused, moves
; while they work or is not there yet.
; ==============================================================================

#Requires AutoHotkey v2.0


; The message Action raises, or "" when it raises nothing.
_PRJ_Message(Action) {
	try Action.Call()
	catch Error as Failure
		return Failure.Message
	return ""
}

_PRJ_OverrideFrameRefused() {
	_PRF_Stub(MenuRenderer_TemplateRows, (*) => false)
	AssertEqual("Declared per-application profile controls were refused.",
		_PRJ_Message(_LLM_Menu_PerAppProfileRows), "the failed menu build names the rows it lacks")
}
Test("profile refusals: refused per-application rows name themselves", _PRF_With.Bind(_PRJ_OverrideFrameRefused))

; Another action replaces the menu state while the file system answers.
_PRJ_ReplacedWhileLookingForTheFile() {
	global _LLM_Menu
	Looks := [], Reads := []
	; The write admission looks at the file too: only the capture's own look counts.
	_PRF_Stub(ConfigFullStateCanPersist, (*) => true)
	_PRF_Stub(FSStrictExists, (Path) => (Looks.Push(Path), _LLM_Menu := _LLM_Menu.Clone(), 1))
	_PRF_Stub(FSConfigReadUtf8Exact, (Path) => (Reads.Push(Path), ""))
	AssertEqual(0, _LLM_Menu_CaptureProfileSource(), "the state the dialog opened on is gone")
	AssertEqual(1, Looks.Length, "the state moved during the capture, not before it")
	AssertEqual(0, Reads.Length, "its configuration is not read for a state that is gone")
}
Test("profile refusals: a state replaced during the capture is dropped before the file is read",
	_PRF_World.Bind(_PRJ_ReplacedWhileLookingForTheFile))

_PRJ_FileNotWrittenYet() {
	global ConfigurationFile
	_PRF_Stub(ConfigFullStateCanPersist, (*) => true)
	; Which values an empty file stands for is the matter of the projection.
	_PRF_Stub(_LLM_Menu_ProfileSourceProjectionMatches, (*) => true)
	FileDelete(ConfigurationFile)
	Source := _LLM_Menu_CaptureProfileSource()
	AssertTrue(Source is Map, "a configuration never saved is a valid source")
	AssertEqual(0, Source["present"])
	AssertEqual("", Source["content"], "an absent file has no content")
}
Test("profile refusals: a configuration that was never saved is captured as empty",
	_PRF_World.Bind(_PRJ_FileNotWrittenYet))

_PRJ_PortDefaultMissing() {
	global LLM_Defaults
	Expected := "The owned Ollama port default is unavailable."
	Read := _LLM_Menu_ProfileProjectionDefault.Bind("llm.ollama_port")
	LLM_Defaults := unset
	AssertEqual(Expected, _PRJ_Message(Read), "defaults not loaded yet")
	LLM_Defaults := 5
	AssertEqual(Expected, _PRJ_Message(Read), "defaults that are no Map")
	LLM_Defaults := Map()
	AssertEqual(Expected, _PRJ_Message(Read), "defaults without the port")
	LLM_Defaults := Map("llm_ollama_owned_port", 11500)
	AssertEqual(11500, Read.Call())
}
Test("profile refusals: a missing port default is named, whatever is missing",
	_PRF_World.Bind(_PRJ_PortDefaultMissing))

_PRJ_CreationAnswersThroughCritical() {
	_PRF_Stub(_LLM_Menu_CaptureProfileSource, (*) => Map())
	_PRF_Stub(_PromptEdWeb_TryOpen, (*) => (AssertEqual(0, A_IsCritical, "the editor opens interruptible"), true))
	Critical("On")
	try Opened := LLM_Menu_PromptCreateProfile()
	finally Critical("Off")
	AssertEqual(true, Opened, "an uninterruptible caller still learns that the editor opened")
}
Test("profile refusals: the creation answers a caller that cannot be interrupted",
	_PRF_With.Bind(_PRJ_CreationAnswersThroughCritical))

_PRJ_NoNativeOwnerToPublish() {
	global _LLM_Menu, _LLM_Menu_ProfileHotkeyOwner
	SavedMenu := _LLM_Menu, SavedOwner := _LLM_Menu_ProfileHotkeyOwner
	try {
		_LLM_Menu := 0
		for Owner in [0, Map("ready", true)] {
			_LLM_Menu_ProfileHotkeyOwner := Owner
			AssertEqual(true, _LLM_Menu_PublishCurrentNativeProfileOwner(),
				"without a native owner there is nothing to publish, whatever the menu state")
		}
		_LLM_Menu_ProfileHotkeyOwner := Map("native", true)
		AssertEqual(false, _LLM_Menu_PublishCurrentNativeProfileOwner(), "a native owner needs the menu state")
	} finally _LLM_Menu := SavedMenu, _LLM_Menu_ProfileHotkeyOwner := SavedOwner
}
Test("profile refusals: only a native owner needs the menu state to publish", _PRF_With.Bind(_PRJ_NoNativeOwnerToPublish))

; A configuration written by hand may give a profile any id.
_PRJ_AnyProfileCanBeRemoved() {
	for Id in ["mutated", "1", "u 1"] {
		State := Map("user_profiles", [_PRF_Stored("id", Id)], "profile_id", Id)
		AssertEqual(true, _LLM_Menu_DeleteProfileCandidate(State, Id), "the profile « " . Id . " » goes")
		AssertEqual(0, State["user_profiles"].Length)
		AssertEqual("basic", State["profile_id"], "the built-in prompt takes over")
	}
}
Test("profile refusals: a profile of any id can be removed", _PRJ_AnyProfileCanBeRemoved)
