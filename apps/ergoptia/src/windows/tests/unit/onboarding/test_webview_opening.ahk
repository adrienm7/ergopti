; tests/unit/onboarding/test_webview_opening.ahk

; ==============================================================================
; MODULE: Onboarding Window Opening Tests
; DESCRIPTION:
; What opening the wizard shows, hands to the browser and leaves behind when it
; succeeds, when a part of it is missing, and when the window is closed or
; replaced while it waits. Run in a private child over passive ports.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\fixtures\onboarding\onboarding_child.ahk





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

_OWO_Expect(Mode, Lines*) {
	AssertEqual(OnboardingChildLines(Lines), OnboardingChildRun("onboarding\ui\webview.ahk", "webview_open_body.ahk", Mode), Mode)
}

; The state an opening leaves; a wizard on screen keeps AltGr to its text fields.
_OWO_State(Label, Session, Retired, Window, Browser, AltGr) => Label . ": session=" . Session . " retired=" . Retired
	. " ready=0 queued=0 window=" . Window . " browser=" . Browser . " altgr=" . AltGr

_OWO_Start() => "start Launching wizard via WebView2 (shared frontend)…"
; The window, sized to a work area smaller than the manifest's wizard.
_OWO_Built() => _OWO_Start() . "`nwindow +Resize +MinSize800x300 | Configuration`ncontrol Text <x0 y0 w800 h564> <>"
_OWO_Shown() => _OWO_Built() . "`nshow w800 h564 Center margins=0,0 dressed=1"
_OWO_Browser() => _OWO_Shown() . "`nbrowser in 9 with <folder>\vendor\64bit\WebView2Loader.dll"
_OWO_Cancelled() => "controller closed`ninfo Wizard opening cancelled after its window was closed or replaced.`nview released"





; ===========================
; ===========================
; ======= 2/ Openings =======
; ===========================
; ===========================

_OWO_Whole() {
	Url := "https://ergopti.onboarding/onboarding/index.html?cb=<tick>"
	_OWO_Expect("Whole", _OWO_State("at start", 0, 0, "none", 0, 1), _OWO_Browser(),
		"serves ergopti.onboarding from <folder>\shared\ui access=1",
		"serves ergopti.assets from <folder>\images access=1",
		'seed window._i18n_locale="fr";window.__ergopti_reading={};',
		"settings AreBrowserAcceleratorKeysEnabled=0 AreDefaultContextMenusEnabled=0 AreDevToolsEnabled=0 "
		. "IsStatusBarEnabled=0 IsSwipeNavigationEnabled=0 tracked=1",
		"navigates " . Url, "filled", "focused",
		"success Wizard shown via WebView2 — rendering shared frontend at " . Url . ".", "later -700",
		_OWO_State("whole opened=1", 1, 0, "Configuration", 1, 1), "steps nothing interrupts=2", "refitted",
		"warn Page did not signal ready within timeout — SafetyFlush injecting initData.",
		"catalogue", "reads C:\Now\config.toml by catalogue", "later -1",
		"unsubscribed", "controller closed", "destroyed Configuration", _OWO_State("closed", 2, 1, "none", 0, 0))
}
Test("onboarding opening: a new wizard starts fresh, locked down, and closes whole (onboarding-opening)", _OWO_Whole)

_OWO_Sizes() {
	_OWO_Expect("Sizes", "640x480 at least 640x300", "400x282 at least 400x282")
}
Test("onboarding opening: a large screen keeps the wizard's own size, a dense one bounds it (onboarding-opening)", _OWO_Sizes)

_OWO_Refused() {
	_OWO_Expect("Refused",
		"error The onboarding wizard cannot open: WebView2 is required (WebView2Loader.dll is missing).",
		"told webview.required", _OWO_State("no browser opened=0", 0, 0, "none", 0, 1), _OWO_Start(),
		"error The wizard cannot be sized from apps.manifest.json: Item has no value..",
		_OWO_State("no size opened=0", 1, 0, "none", 0, 1),
		"presented already open", _OWO_State("second click opened=1", 1, 0, "already open", 0, 1),
		_OWO_State("same moment opened=1", 1, 0, "already open", 0, 1), _OWO_Built(), "destroyed Configuration",
		_OWO_State("overtaken opened=0", 2, 0, "already open", 0, 1))
}
Test("onboarding opening: one wizard at a time, and none without its parts (onboarding-opening)", _OWO_Refused)

_OWO_Interrupted() {
	_OWO_Expect("Interrupted",
		_OWO_Built(), "destroyed Configuration", _OWO_State("window closed opened=0", 2, 1, "none", 0, 0),
		_OWO_Built(), "destroyed Configuration", _OWO_State("window retired opened=0", 4, 1, "none", 0, 0),
		_OWO_Shown(), "destroyed Configuration", _OWO_State("show closed opened=0", 6, 1, "none", 0, 0),
		_OWO_Shown(), _OWO_State("show retired opened=0", 8, 1, "Configuration", 0, 0),
		_OWO_Browser(), "destroyed Configuration", _OWO_Cancelled(),
		_OWO_State("browser closed opened=0", 10, 1, "none", 0, 0),
		_OWO_Browser(), _OWO_Cancelled(), _OWO_State("browser retired opened=0", 12, 1, "Configuration", 0, 0))
}
Test("onboarding opening: a wizard closed while it opens starts nothing more (onboarding-opening)", _OWO_Interrupted)

_OWO_Failing() {
	_OWO_Expect("Failing",
		_OWO_Shown(), "destroyed Configuration", _OWO_State("show fails threw=no display", 2, 1, "none", 0, 0),
		_OWO_Browser(), "error WebView2 create failed: no runtime — the wizard cannot be shown.",
		"destroyed Configuration", _OWO_State("browser fails opened=0", 4, 1, "none", 0, 0),
		_OWO_Shown(), "destroyed Configuration", _OWO_State("closed then fails opened=0", 6, 1, "none", 0, 0),
		_OWO_Shown(), _OWO_State("retired then fails opened=0", 8, 1, "Configuration", 0, 0))
}
Test("onboarding opening: a failed opening leaves no window and frees the next one (onboarding-opening)", _OWO_Failing)
