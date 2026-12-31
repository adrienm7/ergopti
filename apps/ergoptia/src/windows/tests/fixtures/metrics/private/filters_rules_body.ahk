; tests/fixtures/metrics/private/filters_rules_body.ahk

; ==============================================================================
; MODULE: Privacy Filter Rules Child
; DESCRIPTION:
; What the metrics leave out: the choices as they are read and stored, the
; excluded applications, and each reason a window is not recorded.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include filters_doubles.ahk





; ==========================
; ==========================
; ======= 1/ Choices =======
; ==========================
; ==========================

Choices() {
	F := MetricsFilters
	return F.private_browsing . " " . F.secure_field . " " . F.system_auth . " " . F.never_clear
}

Case_Untouched() {
	; Before the configuration is read, everything private is left out
	Same("1 1 1 0 0", Untouched)
}

Case_Defaults() {
	Paths := ["metrics.private_filter_enabled", "metrics.secure_filter_enabled", "metrics.system_auth_filter_enabled", "metrics.never_clear"]
	for Off in Paths {
		Entries := Map()
		for Path in Paths
			Entries[Path] := Map("default", Path != Off)
		Child.answers["manifest"] := Entries
		MetricsFiltersApplyManifestDefaults()
		Same((A_Index != 1) . " " . (A_Index != 2) . " " . (A_Index != 3) . " " . (A_Index != 4), Choices(), Off)
	}
	Same("", Logs())
	Reset()
	Child.answers["manifest"] := Map("metrics.never_clear", Map("default", true), "metrics.private_filter_enabled", Map("default", false),
		"metrics.system_auth_filter_enabled", Map("default", false))
	MetricsFiltersApplyManifestDefaults()
	Same("0 1 0 1", Choices(), "an unknown default stays private")
	Same("error MetricsFilters No manifest entry for 'metrics.secure_filter_enabled' — keeping the fail-closed placeholder for 'secure_field'.", Logs())
}

Case_Store() {
	MF_LoadFromIni()
	Child.answers["save"] := "whole"
	Same("whole", MF_SaveToIni())
	Same("load, save", Calls())
	for Row in [[1, true], [2, false], [1.0, false], ["1", false], [0, false]] {
		Child.answers["save"] := Row[1], Child.answers["saved"] := Row[1]
		Same(Row[2], MF_SaveToIni("updates"), "answer " . A_Index)
		Same(Row[2], MF_CommitFilterToggle("system_auth"), "built answer " . A_Index)
	}
	Calls()
	MF_SaveBuiltToIni("context", _MF_BuildFilterTogglePlan.Bind("secure_field"))
	Same("save context 1 metrics.secure_filter_enabled 0 0 0", Calls())
	MF_SaveToIni("updates", "context", "writer", "notify", "publish", "finalize", "compensate")
	MF_SaveToIni("updates")
	Same("save updates context writer notify publish finalize compensate, save updates the metrics filters 0 0 0 0 0", Calls())
}

Case_Toggle() {
	Same(true, MF_CommitFilterToggle("private_browsing", "writer", "notify"))
	Same("0 1 1 0 save the 'private_browsing' metrics filter 1 metrics.private_filter_enabled 0 writer notify", Choices() . " " . Calls())
	MF_CommitFilterToggle("private_browsing")
	MF_CommitFilterToggle("secure_field")
	MF_CommitFilterToggle("system_auth")
	Same("1 0 0 0", Choices())
	Same("save the 'private_browsing' metrics filter 1 metrics.private_filter_enabled 1 0 0, "
		. "save the 'secure_field' metrics filter 1 metrics.secure_filter_enabled 0 0 0, "
		. "save the 'system_auth' metrics filter 1 metrics.system_auth_filter_enabled 0 0 0", Calls())
	Child.answers["saved"] := 0
	Same(false, MF_CommitFilterToggle("secure_field"))
	Same("1 0 0 0", Choices(), "a refused choice is not applied")
	Message := ""
	try MF_CommitFilterToggle("never_clear")
	catch ValueError as Err
		Message := Err.Message
	Same("Unknown metrics-filter property 'never_clear'.", Message)
}





; ========================================
; ========================================
; ======= 2/ Excluded applications =======
; ========================================
; ========================================

Case_Choose() {
	Same(1, MF_CommitDisabledApps([" B.exe ", "a.EXE", "", "b.exe", "  ", 7], "writer", "notify"))
	Same("save the disabled metrics applications 1 metrics.disabled_apps [b.exe+a.exe+7] writer notify, advance metrics:disabled_apps", Calls())
	Same("3 [7+a.exe+b.exe]", MF_DisabledCount() . " " . Joined(MF_DisabledList()))
	Child.answers["saved"] := 0
	Same(false, MF_CommitDisabledApps([]))
	Same("3 save the disabled metrics applications 1 metrics.disabled_apps [] 0 0", MF_DisabledCount() . " " . Calls())
}

Case_ChooseFromList() {
	MetricsFilters.disabled_apps := Map("a.exe", true, "b.exe", true)
	Receipt := Map("name", "list")
	Same(1, MF_CommitDisabledApps(["c.exe"], 0, 0, Receipt))
	Same("claim list 2, save the disabled metrics applications 1 metrics.disabled_apps [c.exe] 0 0, advance metrics:disabled_apps", Calls())
	Child.answers["claim"] := false
	Same(false, MF_CommitDisabledApps(["d.exe"], 0, 0, Receipt))
	Same("claim list 1, save the disabled metrics applications no plan 0 [c.exe]", Calls() . " " . Joined(MF_DisabledList()),
		"a list that is no longer shown changes nothing")
	Child.answers["claim"] := true
	Outcome := Map()
	Child.answers["durable"] := Outcome
	Receipt["durable_mode"] := true
	Same(1, MF_CommitDisabledApps(["d.exe"], 0, 0, Receipt))
	Same("durable list, claim list 1", SubStr(Calls(), 1, 26))
	Same("1 1", Outcome["seen"] . " " . Outcome["applied"])
	for Answer in [0, 2, 1.0, "1"] {
		Child.answers["saved"] := Answer
		MF_CommitDisabledApps(["e.exe"], 0, 0, Receipt)
		Same(false, Outcome["applied"], "answer " . A_Index)
	}
}

Case_ToggleApp() {
	Same(false, MF_ToggleDisabledApp(""))
	Same("", Calls())
	Same(true, MF_ToggleDisabledApp("B.exe", "writer", "notify"))
	Same("save the disabled metrics application 1 metrics.disabled_apps [b.exe] writer notify, advance metrics:disabled_apps", Calls())
	Same(true, MF_ToggleDisabledApp("a.exe"))
	Same("save the disabled metrics application 1 metrics.disabled_apps [a.exe+b.exe] 0 0, advance metrics:disabled_apps", Calls())
	Same("[a.exe+b.exe]", Joined(MF_DisabledList()))
	Child.answers["saved"] := 0
	Same(false, MF_ToggleDisabledApp("c.exe"))
	Same(false, MF_ToggleDisabledApp("a.exe"))
	Same("[a.exe+b.exe]", Joined(MF_DisabledList()))
	Child.answers["saved"] := 1
	Same(false, MF_ToggleDisabledApp("A.EXE"))
	Same("[b.exe]", Joined(MF_DisabledList()))
}





; =============================
; =============================
; ======= 3/ Predicates =======
; =============================
; =============================

; Whether this window is left out, whoever asks.
Left(Process, Title := "Title", Cls := "Class") {
	MetricsFocusCache.state := _MF_NormalizeFocusProbe(Front(Process, Title, Cls), 1000)
	return MF_ShouldFilter() . " " . MF_ShouldFilterFor(Process, Title)
}

Case_Ordinary() {
	Same("0 0", Left("app.exe"))
	Same("0 0", Left("app.exe", ""))
	Same(false, MF_ShouldFilterFor("", ""))
	Same("password, password", Calls())
	MetricsFocusCache.state := 0
	Same(true, MF_ShouldFilter())
	MetricsFocusCache.state := {process_name: "app.exe", title: "", class: "Class", hwnd: 80}
	Same(true, MF_ShouldFilter())
	MetricsFocusCache.state := _MF_NormalizeFocusProbe(0, 1000)
	Same(true, MF_ShouldFilter())
	Same("", Calls(), "a window that is not known is left out")
}

Case_Excluded() {
	MetricsFilters.disabled_apps := Map("app.exe", true)
	Same("1 1", Left("App.EXE"))
	Same("", Calls())
	Same("0 0", Left("other.exe"))
}

Case_Password() {
	Child.answers["password"] := true
	Same("1 0", Left("app.exe"))
	MetricsFilters.secure_field := false
	Calls()
	Same("0 0", Left("app.exe"))
	Same("", Calls())
	MetricsFilters.secure_field := true, Child.answers["password"] := Refuse
	Same("1 0", Left("app.exe"))
	Same("warn MetricsFilters KL_IsFocusedFieldPassword unavailable — defaulting to secure: it broke.", Logs())
}

Case_SystemWindows() {
	for Process in ["consent.exe", "LogonUI.exe", "CredentialUIBroker.exe", "credui.exe", "winlogon.exe"]
		Same("1 1", Left(Process), Process)
	for Cls in ["Credential Dialog Xaml Host", "ConsentUI", "LogonUI"]
		Same("1 0", Left("app.exe", "Title", Cls), Cls)
	MetricsFilters.system_auth := false
	Same("0 0", Left("consent.exe", "Title", "ConsentUI"))
}

Case_PrivateWindows() {
	for Title in ["News - InPrivate - Edge", "Incognito", "News (private browsing)", "Page (Private)", "Page — Navigation privée", "Page - Privé", "Privater Modus"]
		Same("1 1", Left("app.exe", Title), Title)
	Same("1 1", Left("app.exe", "Privater Modus"), "the same title again")
	for Title in ["Incognitos", "Private", "Unincognito", "InPrivately", "Private Browsings", "News"]
		Same("0 0", Left("app.exe", Title), Title)
	MetricsFilters.private_browsing := false
	Same("0 0", Left("app.exe", "Incognito"))
	MetricsFilters.private_browsing := true
	Same("1 1", Left("app.exe", "Incognito"))
}

global Untouched := Choices() . " " . MetricsFilters.disabled_apps.Count

Child_RunCases(Reset, Case_Untouched, Case_Defaults, Case_Store, Case_Toggle, Case_Choose, Case_ChooseFromList, Case_ToggleApp, Case_Ordinary,
	Case_Excluded, Case_Password, Case_SystemWindows, Case_PrivateWindows)
