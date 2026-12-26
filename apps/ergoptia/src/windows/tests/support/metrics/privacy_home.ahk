; tests/support/metrics/privacy_home.ahk

; ==============================================================================
; MODULE: Privacy Filter Home
; DESCRIPTION:
; Runs a test body over a focused window the test chooses, with every privacy
; filter off, then puts the filters and the focus cache back.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param Body {Func} Called with a Home: Lines {Array} of what was logged.
PrivacyHome_Run(Body) {
	global _LOGGER_DEDUP_KEY
	Filters := ["private_browsing", "secure_field", "system_auth", "never_clear", "disabled_apps"]
	Focus := ["state", "generation", "refresh_generation", "lifecycle_generation", "running", "timer_fn", "hooks",
		"event_callback", "event_mode", "event_refresh_pending", "title_checked_at", "title_read_fn"]
	Saved := Map()
	for Name in Filters
		Saved[Name] := MetricsFilters.%Name%
	for Name in Focus
		Saved["focus:" . Name] := MetricsFocusCache.%Name%
	Home := {Lines: []}
	try {
		for Name in Filters
			MetricsFilters.%Name% := Name = "disabled_apps" ? Map() : false
		MetricsFocusCache.running := false, MetricsFocusCache.event_mode := false
		MetricsFocusCache.timer_fn := 0, MetricsFocusCache.hooks := [], MetricsFocusCache.event_callback := 0
		MetricsFocusCache.title_read_fn := 0, MetricsFocusCache.title_checked_at := 0
		_LOGGER_DEDUP_KEY := ""
		LoggerSetTestSink((Line) => Home.Lines.Push(Line))
		Body.Call(Home)
	} finally {
		LoggerClearTestSink()
		for Name in Filters
			MetricsFilters.%Name% := Saved[Name]
		for Name in Focus
			MetricsFocusCache.%Name% := Saved["focus:" . Name]
	}
}

; Makes this window the focused one.
PrivacyHome_Focus(Process, Title := "", ClassName := "Window") {
	MetricsFocusCache.state := {valid: true, last_at: A_TickCount, hwnd: 7, process_name: Process, title: Title,
		class: ClassName, failure_reason: "", timed_out: false}
}

; How many logged lines hold a text.
PrivacyHome_Logged(Home, Text) {
	Count := 0
	for Line in Home.Lines
		Count += InStr(Line, Text, true) ? 1 : 0
	return Count
}
