; tests/unit/onboarding/test_webview_page.ahk

; ==============================================================================
; MODULE: Onboarding Page Exchange Tests
; DESCRIPTION:
; Every message of the wizard's page and what the page receives for it, the
; pause, a wizard replaced while its reply waits, and each failure told or
; logged. Run in a private child over passive ports.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\fixtures\onboarding\onboarding_child.ahk





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

_OWP_Expect(Mode, Lines*) {
	AssertEqual(OnboardingChildLines(Lines), OnboardingChildRun("onboarding\ui\webview.ahk", "webview_page_body.ahk", Mode), Mode)
}

_OWP_Strings() => '{"_meta.flag":"' . Chr(0x1F1EB) . Chr(0x1F1F7) . '","title":"Été Wizard"}'
_OWP_Preview() => 'window.applyStrings({locale:"fr",strings:' . _OWP_Strings() . '})'
_OWP_Locales() => '[{code:"fr",name:"Français",flag:"' . Chr(0x1F1EB) . Chr(0x1F1F7)
	. '",flag_url:"https://ergopti.assets/flags/fr.png"},{code:"de",name:"Deutsch",flag:"",flag_url:""}]'
_OWP_Picks(Folder) => "picks *" . Folder . " 3 <dialog.config_folder.title> <dialog.config_folder.window_title> 0"
_OWP_Init() => 'window.initData({platform:"windows",capabilities:{gesture_registration:true},locale:"fr",locales:'
	. _OWP_Locales() . ',default_config_dir:"C:\\Default\\",empty_config_dir:"C:\\Default\\",config_dir:"C:\\Now\\",'
	. 'current:{1 values},magic_key_default:"native-1036",metrics_path:"C:/Now/metrics",import_detected:[found],strings:'
	. _OWP_Strings() . "})"
; One script the browser ran, with what the log keeps of it.
_OWP_Ran(Js) => "runs " . Js . "`ndebug Onboarding: native script call completed (script_length=" . StrLen(Js) . ")."
_OWP_Commits(Folder, Rows, Import) => "catalogue`ninfo Committing " . Rows . " wizard answer row(s) and 1 tap-hold key(s).`n"
	. "import " . Import . "`ncommits fr <" . Folder . "> rows=" . Rows . " keys=caps teardown=1"
_OWP_Reads(Folder) => "catalogue`nreads " . Folder . "config.toml by catalogue"





; ===========================
; ===========================
; ======= 2/ Messages =======
; ===========================
; ===========================

_OWP_Messages() {
	_OWP_Expect("Messages", "debug Previewing locale 'fr'.", '"previewLocale": ' . _OWP_Preview(),
		'"localeSelected": nothing sent',
		'"resolveMetricsPath": window.setMetricsPath({request:1,path:"D:/M/metrics"})',
		'"resolveMetricsPath": window.setMetricsPath({request:2,path:"C:/Default/metrics"})',
		"error resolveMetricsPath refused: request number missing.", '"resolveMetricsPath": nothing sent',
		"later -1", _OWP_Reads("D:\L\ahk\"),
		'"loadExistingConfig": window.applyCurrentValues({request:3,values:{1 values}})',
		"later -1", _OWP_Reads("C:\Default\ahk\"),
		'"loadExistingConfig": window.applyCurrentValues({request:4,values:{1 values}})',
		"error loadExistingConfig refused: request number missing.", '"loadExistingConfig": nothing sent',
		_OWP_Picks("C:\Now"), '"pickConfigDir": window.setConfigDir("D:\\Chosen")',
		_OWP_Picks(""), '"pickConfigDir": window.setConfigDir("D:\\Chosen")',
		"warn setReadingPreference refused: 'nothing' is not a reading choice.", '"setReadingPreference": nothing sent',
		"warn setReadingPreference refused: '' is not a reading choice.", '"setReadingPreference": nothing sent',
		"error script.reading_font has no value ''; it is unchanged.", '"setReadingPreference": nothing sent',
		"error script.reading_font has no value 'big'; it is unchanged.", '"setReadingPreference": nothing sent',
		"later -1", "registers", '"registerGesturesAuto": window.setGestureRegisterStatus(false)',
		"later -1", "tutorial", '"registerGesturesManual": nothing sent', '"finish": nothing sent',
		"later -1", _OWP_Commits("D:\F", 2, 1), '"finish": nothing sent', '"nothing": nothing sent',
		"later -1", _OWP_Reads("C:\Now\"),
		'"ready": ' . _OWP_Init(), "language=fr")
}
Test("onboarding page: each message gets its answer, long work off the message's stack (onboarding-page)", _OWP_Messages)

_OWP_Paused() {
	_OWP_Expect("Suspended", "paused An onboarding page action", "paused An onboarding page action", "paused: nothing sent",
		"picks=0", "auto=0 manual=0", "later -300", "paused result: nothing sent", _OWP_Picks("C:\Now"), "picked=0",
		"info Gesture auto-configuration completed (ok=true).", "resumed: window.setGestureRegisterStatus(true)",
		"warn Dropping stale gesture auto-config completion (epoch=9).", "stale result: nothing sent")
}
Test("onboarding page: a paused driver says so and answers once resumed (onboarding-page)", _OWP_Paused)

_OWP_Replaced() {
	None := "answers 0`nreplaced: nothing sent"
	_OWP_Expect("Replaced", "catalogue", None, _OWP_Reads("C:\Now\"), None, "catalogue", None, "catalogue", None,
		"catalogue", "info Committing 0 wizard answer row(s) and 1 tap-hold key(s).", None,
		"error Finish refused: the language is not a shipped locale.", None, "debug Previewing locale 'fr'.", None,
		"debug Previewing locale 'fr'.", "answers ", "replaced: " . _OWP_Preview(),
		"error The wizard cannot start: why.", None,
		"error The wizard cannot start: why.", "told onboarding.error.open_failed", None, _OWP_Reads("C:\Now\"),
		"answers 0", "title=kept language=fr altgr=1")
}
Test("onboarding page: a wizard replaced meanwhile gets nothing meant for the first (onboarding-page)", _OWP_Replaced)

_OWP_Failures() {
	Cannot := "error The wizard cannot start: "
	Told := "told onboarding.error.open_failed"
	_OWP_Expect("Failures", "catalogue", "plan: the onboarding catalogue is unavailable: no catalogue",
		"catalogue", "plan: the answers carry no operations",
		"catalogue", "error loadExistingConfig refused: no catalogue.", "load=0",
		"error loadExistingConfig refused: the folder is not a valid absolute path.", "load=0",
		_OWP_Reads("D:\L\ahk\"), "load=0", _OWP_Reads("C:\Now\"), Cannot . "unreadable.", Told, "destroyed",
		"catalogue", Cannot . "the onboarding catalogue is unavailable: no catalogue.", Told, Cannot . "why.", Told, "closed=1",
		_OWP_Picks("C:\Now"), "error Native configuration-folder selection failed: no dialog",
		_OWP_Picks("C:\Now"), "cancelled=0 unshipped=",
		"error Finish refused: the language is not a shipped locale.", "told onboarding.error.invalid_answers",
		"finish=0 0", "failures: nothing sent")
}
Test("onboarding page: each failure names its reason and sends no neutral page (onboarding-page)", _OWP_Failures)





; ===========================
; ===========================
; ======= 3/ Sessions =======
; ===========================
; ===========================

_OWP_Sessions() {
	Warned := "warn Page did not signal ready within timeout — SafetyFlush injecting initData."
	_OWP_Expect("Sessions", "session 4", "eval 0", "flush 0 ready=0", "safety 0", "safety again 0", "call 0", "init 0",
		"preview 0", "metrics 0", "load 0", "finish 0", "auto 0 manual 0", "session 5", "read", "later -1",
		_OWP_Ran("script();"), "eval 1", "later -1", "flush 1 ready=1", Warned, _OWP_Reads("C:\Now\"), "later -1",
		"safety ", "safety again ", "called", "call 1", _OWP_Reads("C:\Now\"), "later -1", "init 1",
		"debug Previewing locale 'fr'.", "later -1", "preview ", "builds", "later -1", "metrics 1", _OWP_Reads("D:\L\ahk\"),
		"later -1", "load 1", _OWP_Commits("", 0, 0), "finish 1", "registers", "tutorial", "auto  manual ",
		_OWP_Reads("C:\Now\"), "later -1", _OWP_Ran("eval();"), _OWP_Ran(_OWP_Init()), _OWP_Ran(_OWP_Init()),
		_OWP_Ran(_OWP_Preview()), _OWP_Ran('window.setMetricsPath({request:1,path:"D:/M/metrics"})'),
		_OWP_Ran("window.applyCurrentValues({request:1,values:{1 values}})"), "failed 0")
}
Test("onboarding page: an earlier wizard's callback does nothing, the current one's all (onboarding-page)", _OWP_Sessions)

_OWP_Unnamed() {
	_OWP_Expect("Unnamed", "warn Page did not signal ready within timeout — SafetyFlush injecting initData.",
		_OWP_Reads("C:\Now\"), "safety ", "safety: " . _OWP_Init(), "flush 1", "metrics 1",
		'metrics: window.setMetricsPath({request:1,path:"D:/M/metrics"})', _OWP_Reads("D:\L\ahk\"), "load 1",
		"load: window.applyCurrentValues({request:1,values:{1 values}})", "registers",
		"info Gesture auto-configuration completed (ok=true).", "registered: window.setGestureRegisterStatus(true)",
		"tutorial", _OWP_Commits("", 0, 0), "finish 1")
}
Test("onboarding page: a call that names no wizard serves the one on screen (onboarding-page)", _OWP_Unnamed)





; =======================================
; =======================================
; ======= 4/ Sources and teardown =======
; =======================================
; =======================================

_OWP_Titles() {
	_OWP_Expect("Titles", "debug Previewing locale 'de'.", "de: kept", "debug Previewing locale 'fr'.",
		"fr: App - Configuration", "debug Previewing locale 'fr'.", "untranslated: kept",
		'previews: window.applyStrings({locale:"de",strings:{}}) ' . _OWP_Preview() . " " . _OWP_Preview())
}
Test("onboarding page: the caption follows a previewed language that names it (onboarding-page)", _OWP_Titles)

_OWP_Sources() {
	Native := "magic native-1036", Emulated := "magic emulated-1036"
	_OWP_Expect("Sources", "locales " . _OWP_Locales(), "strings " . _OWP_Strings() . " {}",
		Native, Emulated, Native, Emulated, Native, Native, Emulated, Native, "no default folder <>",
		"saves reading_spacing=wide", "warn setReadingPreference refused: 'size' is not a reading choice.", "10")
}
Test("onboarding page: languages, magic key and reading choice come from the host (onboarding-page)", _OWP_Sources)

_OWP_Teardown() {
	_OWP_Expect("Teardown", "later -1", "runs one();",
		"debug Onboarding: native script call completed (script_length=6).",
		"unsubscribed", "controller closed", "view released", "torn down", "after: late();")
}
Test("onboarding page: the browser stops talking before it closes (onboarding-page)", _OWP_Teardown)
