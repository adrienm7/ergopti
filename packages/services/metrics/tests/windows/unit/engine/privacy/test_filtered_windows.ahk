; tests/unit/metrics/engine/privacy/test_filtered_windows.ahk

; ==============================================================================
; MODULE: Filtered Window Tests
; DESCRIPTION:
; Which windows are never recorded: the applications the user excluded, private
; browsing, the password prompts of the system, and any window the driver cannot
; identify. Each filter is alone in its test, so another cannot answer for it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/privacy_home.ahk

; Both questions, on the focused window and on one that has already lost the focus.
_KFW_Both(Expected, Process, Title, Message) {
	PrivacyHome_Focus(Process, Title)
	AssertEqual(Expected, MF_ShouldFilter(), Message . " (focused)")
	AssertEqual(Expected, MF_ShouldFilterFor(Process, Title), Message . " (left)")
}

_KFW_Excluded(Home) {
	_KFW_Both(false, "Editor.exe", "Letter", "nothing is excluded")
	MetricsFilters.disabled_apps := Map("editor.exe", true)
	_KFW_Both(true, "Editor.exe", "Letter", "the user excluded it")
	_KFW_Both(false, "Editor2.exe", "Letter", "another application")
	MetricsFilters.disabled_apps := Map("", true)
	_KFW_Both(false, "", "Letter", "a window without a process matches no entry")
}
Test("Filtered windows: an excluded application is never recorded (filtered-windows)",
	PrivacyHome_Run.Bind(_KFW_Excluded))

_KFW_Private(Home) {
	Private := ["Bank - Microsoft Edge InPrivate", "New Incognito Tab", "Mozilla Firefox Private Browsing",
		"Bank (Private)", "Banque - Navigation privée", "Onglet Privé", "Bank - Privater Modus", "bank inprivate"]
	Ordinary := ["Letter", "", "InPrivately", "Incognitos", "Private", "Privater"]
	for Title in Private
		_KFW_Both(false, "browser.exe", Title, "the filter is off: " . Title)
	MetricsFilters.private_browsing := true
	for Title in Private
		_KFW_Both(true, "browser.exe", Title, Title)
	for Title in Ordinary
		_KFW_Both(false, "browser.exe", Title, "<" . Title . "> says nothing private")
}
Test("Filtered windows: a private browsing window is never recorded (filtered-windows)",
	PrivacyHome_Run.Bind(_KFW_Private))

_KFW_SameTitleAgain(Home) {
	MetricsFilters.private_browsing := true
	for Title in ["Letter", "Letter", "New Incognito Tab", "New Incognito Tab", "Letter", "LETTER"]
		_KFW_Both(Title = "New Incognito Tab", "browser.exe", Title, "asked again: " . Title)
	MetricsFilters.private_browsing := false
	_KFW_Both(false, "browser.exe", "New Incognito Tab", "the last answer does not outlive the filter")
}
Test("Filtered windows: the answer follows the title at each question (filtered-windows)",
	PrivacyHome_Run.Bind(_KFW_SameTitleAgain))

_KFW_SystemPrompts(Home) {
	Processes := ["Consent.exe", "logonui.exe", "CredentialUIBroker.exe", "credui.exe", "winlogon.exe"]
	Classes := ["Credential Dialog Xaml Host", "ConsentUI", "LogonUI"]
	for Process in Processes
		_KFW_Both(false, Process, "Letter", "the filter is off: " . Process)
	MetricsFilters.system_auth := true
	for Process in Processes
		_KFW_Both(true, Process, "Letter", Process)
	_KFW_Both(false, "editor.exe", "Letter", "an ordinary application")
	for ClassName in Classes {
		PrivacyHome_Focus("editor.exe", "Letter", ClassName)
		AssertTrue(MF_ShouldFilter(), ClassName)
		PrivacyHome_Focus("", "Letter", ClassName)
		AssertTrue(MF_ShouldFilter(), ClassName . " without a process")
	}
	PrivacyHome_Focus("", "", "")
	AssertFalse(MF_ShouldFilter(), "nothing known matches no entry")
	MetricsFilters.system_auth := false
	PrivacyHome_Focus("editor.exe", "Letter", "ConsentUI")
	AssertFalse(MF_ShouldFilter())
}
Test("Filtered windows: a password prompt of the system is never recorded (filtered-windows)",
	PrivacyHome_Run.Bind(_KFW_SystemPrompts))

_KFW_Unknown(Home) {
	PrivacyHome_Focus("editor.exe", "Letter")
	MetricsFocusCache.state.valid := false
	AssertTrue(MF_ShouldFilter(), "a window that was not identified")
	MetricsFocusCache.state := {hwnd: 0}
	AssertTrue(MF_ShouldFilter(), "an answer without a verdict")
	MetricsFocusCache.state := 0
	AssertTrue(MF_ShouldFilter(), "no answer at all")
	PrivacyHome_Focus("editor.exe", "Letter")
	MetricsFilters.secure_field := true
	AssertTrue(MF_ShouldFilter(), "a field nothing proves ordinary")
	MetricsFilters.secure_field := false
	AssertFalse(MF_ShouldFilter())
}
Test("Filtered windows: a window that is not identified is never recorded (filtered-windows)",
	PrivacyHome_Run.Bind(_KFW_Unknown))

; What the probe answers, taken whole or refused whole.
_KFW_Probes(Home) {
	Good := {ok: true, hwnd: 9, process_name: "Editor.exe", title: "", class: "Window"}
	Taken := _MF_NormalizeFocusProbe(Good, 55)
	AssertTrue(Taken.valid)
	AssertEqual(55, Taken.last_at)
	AssertEqual(9, Taken.hwnd)
	AssertEqual("Editor.exe", Taken.process_name)
	AssertEqual("Window", Taken.class)
	AssertEqual("", Taken.title . Taken.failure_reason)
	AssertFalse(Taken.timed_out)
	Refused := [["probe_failed", 0], ["probe_failed", {}], ["probe_failed", {ok: false}],
		["gone", {ok: false, failure_reason: "gone"}]]
	for Name in ["hwnd", "process_name", "title", "class"] {
		Partial := Good.Clone()
		Partial.DeleteProp(Name)
		Refused.Push(["malformed_probe", Partial])
	}
	for Name, Bad in Map("hwnd", 0, "process_name", "", "class", "", "title", 5) {
		Wrong := Good.Clone()
		Wrong.%Name% := Bad
		Refused.Push(["malformed_probe", Wrong])
	}
	for Name in ["process_name", "class", "hwnd"] {
		Wrong := Good.Clone()
		Wrong.%Name% := Name = "hwnd" ? "none" : 5
		Refused.Push(["malformed_probe", Wrong])
	}
	for Case_ in Refused {
		State := _MF_NormalizeFocusProbe(Case_[2], 55)
		AssertFalse(State.valid, Case_[1] . " " . A_Index)
		AssertEqual(Case_[1], State.failure_reason)
		AssertEqual(55, State.last_at)
		AssertEqual(0, State.hwnd)
		AssertEqual("", State.process_name . State.title . State.class, "a refused answer keeps no name")
		AssertFalse(State.timed_out)
	}
	AssertTrue(_MF_NormalizeFocusProbe({ok: false, timed_out: 5}, 55).timed_out == true)
}
Test("Filtered windows: a partial answer of the system is refused whole (filtered-windows)",
	PrivacyHome_Run.Bind(_KFW_Probes))

; Only another window, or losing or finding it, starts a new privacy epoch.
_KFW_Epochs(Home) {
	PrivacyHome_Focus("editor.exe", "Letter")
	MetricsFocusCache.refresh_generation := 4, MetricsFocusCache.generation := 10
	Same := _MF_PublishFocusState(MetricsFocusCache.state.Clone())
	AssertTrue(Same.published)
	AssertFalse(Same.semantic_changed || Same.diagnostic_changed || Same.became_valid || Same.became_invalid)
	AssertEqual(10, MetricsFocusCache.generation)
	AssertEqual(5, MetricsFocusCache.refresh_generation, "an older question may no longer answer")
	Epoch := 10
	for Name, Value in Map("hwnd", 8, "process_name", "Editor.exe", "title", "letter", "class", "window") {
		Next := MetricsFocusCache.state.Clone()
		Next.%Name% := Value
		AssertTrue(_MF_PublishFocusState(Next).semantic_changed, Name)
		AssertEqual(++Epoch, MetricsFocusCache.generation, Name)
		AssertTrue(MetricsFocusCache.state == Next)
	}
	Lost := MetricsFocusCache.state.Clone()
	Lost.valid := false, Lost.failure_reason := "gone"
	Result := _MF_PublishFocusState(Lost)
	AssertTrue(Result.semantic_changed && Result.diagnostic_changed && Result.became_invalid && !Result.became_valid)
	Late := Lost.Clone()
	Late.timed_out := true
	Result := _MF_PublishFocusState(Late)
	AssertTrue(Result.diagnostic_changed && !Result.semantic_changed && !Result.became_invalid && !Result.became_valid)
	Found := Late.Clone()
	Found.valid := true
	Result := _MF_PublishFocusState(Found)
	AssertTrue(Result.became_valid && !Result.became_invalid)
}
Test("Filtered windows: another window starts another privacy epoch (filtered-windows)",
	PrivacyHome_Run.Bind(_KFW_Epochs))

_KFW_MovedTitle(Home) {
	PrivacyHome_Focus("browser.exe", "Letter")
	State := MetricsFocusCache.state, Asked := []
	Answer := {ok: true, title: "Letter"}
	MetricsFocusCache.title_read_fn := (Hwnd) => (Asked.Push(Hwnd), Answer)
	State.last_at := 1000, MetricsFocusCache.title_checked_at := 1000
	AssertFalse(_MF_FocusTitleMoved(State, 1000 + MF_FOCUS_TTL_MS - 1))
	AssertEqual(0, Asked.Length, "a fresh window is not asked again")
	State.last_at := 900
	AssertFalse(_MF_FocusTitleMoved(State, 1000 + MF_FOCUS_TTL_MS - 1), "nor one asked just now")
	AssertEqual(0, Asked.Length)
	AssertFalse(_MF_FocusTitleMoved(State, 1000 + MF_FOCUS_TTL_MS))
	AssertEqual(1, Asked.Length)
	AssertEqual(7, Asked[1])
	AssertEqual(1000 + MF_FOCUS_TTL_MS, MetricsFocusCache.title_checked_at)
	Answer.title := "LETTER"
	AssertTrue(_MF_FocusTitleMoved(State, 5000), "a title that differs by case is another title")
	Answer.title := "Letter", Answer.ok := false
	AssertTrue(_MF_FocusTitleMoved(State, 9000), "a title that cannot be read may have changed")
}
Test("Filtered windows: a new title is seen before the next key is recorded (filtered-windows)",
	PrivacyHome_Run.Bind(_KFW_MovedTitle))

_KFW_ExcludedList(Home) {
	AssertEqual(0, MF_DisabledCount())
	AssertEqual(0, MF_DisabledList().Length)
	MetricsFilters.disabled_apps := Map("b.exe", true, "a.exe", true)
	AssertEqual(2, MF_DisabledCount())
	AssertEqual("a.exe", MF_DisabledList()[1])
	AssertEqual("b.exe", MF_DisabledList()[2])
	Plan := _MF_BuildDisabledAppsPlan([" C.exe ", "c.EXE", "", "d.exe"])
	AssertEqual(1, Plan.updates.Length)
	AssertEqual("metrics", Plan.updates[1].Section)
	AssertEqual(2, Plan.updates[1].Value.Length, "an application is listed once, in lower case")
	AssertEqual("c.exe", Plan.updates[1].Value[1])
	AssertEqual("d.exe", Plan.updates[1].Value[2])
	AssertFalse(Plan.HasOwnProp("durable_outcome"))
	AssertEqual(2, MF_DisabledCount(), "nothing changes before the file is written")
	Outcome := Map()
	AssertTrue(_MF_BuildDisabledAppsPlan([], 0, Outcome).durable_outcome == Outcome)
	Plan.publish.Call()
	AssertTrue(MetricsFilters.disabled_apps.Has("c.exe") && MetricsFilters.disabled_apps.Has("d.exe"))
	AssertEqual(2, MF_DisabledCount())
	Plan := _MF_BuildDisabledAppTogglePlan("C.exe", Outcome)
	AssertFalse(Outcome["new_state"])
	AssertEqual(1, Plan.updates[1].Value.Length)
	AssertEqual("d.exe", Plan.updates[1].Value[1])
	Plan := _MF_BuildDisabledAppTogglePlan("E.exe", Outcome)
	AssertTrue(Outcome["new_state"])
	AssertEqual(3, Plan.updates[1].Value.Length)
	AssertEqual("metrics", Plan.updates[1].Section)
	AssertEqual(2, MF_DisabledCount())
	Plan.publish.Call()
	AssertTrue(MetricsFilters.disabled_apps.Has("e.exe"))
	AssertFalse(MF_ToggleDisabledApp(""))
}
Test("Filtered windows: the list of excluded applications changes with the file (filtered-windows)",
	PrivacyHome_Run.Bind(_KFW_ExcludedList))

_KFW_Toggles(Home) {
	for Prop in ["private_browsing", "secure_field", "system_auth"] {
		Plan := _MF_BuildFilterTogglePlan(Prop)
		AssertEqual("metrics", Plan.updates[1].Section)
		AssertTrue(Plan.updates[1].Value == true)
		AssertTrue(Plan.updates[1].Key != "")
		AssertFalse(MetricsFilters.%Prop%)
		Plan.publish.Call()
		AssertTrue(MetricsFilters.%Prop%)
		AssertFalse(_MF_BuildFilterTogglePlan(Prop).updates[1].Value)
	}
	AssertThrows(() => _MF_BuildFilterTogglePlan("never_clear"), "a filter without a setting has no switch")
	MetricsFilters.never_clear := true
	MetricsFilters.private_browsing := false
	MetricsFiltersApplyManifestDefaults()
	AssertTrue(MetricsFilters.private_browsing && MetricsFilters.secure_field && MetricsFilters.system_auth,
		"every filter is on until the user says otherwise")
	AssertFalse(MetricsFilters.never_clear)
	AssertEqual(0, Home.Lines.Length)
}
Test("Filtered windows: each filter has its switch and starts on (filtered-windows)",
	PrivacyHome_Run.Bind(_KFW_Toggles))
