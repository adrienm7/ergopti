; tests/unit/diagnostics/engine/test_error_net_lines.ahk

; ==============================================================================
; MODULE: Fatal Error Lines
; DESCRIPTION:
; The one line a failed start prints and the template an uncaught error is
; keyed by, for errors that carry only part of their facts.
; ==============================================================================

#Requires AutoHotkey v2.0

_ENLN_Smoke() {
	Bare := {Message: "broken"}
	AssertEqual("startup-smoke: uncaught Object during phase 'boot': broken",
		ErrorNet_StartupSmokeFatalLine(Bare, "boot"), "an error without a site names none")
	AssertEqual("startup-smoke: uncaught Object during phase 'boot' in Loader: broken",
		ErrorNet_StartupSmokeFatalLine({Message: "broken", What: "Loader"}, "boot"))
	AssertEqual("startup-smoke: uncaught String during phase 'x': a b",
		ErrorNet_StartupSmokeFatalLine("a`r`nb", "x"))
}
Test("fatal lines: a failed start is one line naming only what is known (error-net-smoke)", _ENLN_Smoke)

_ENLN_Describe() {
	AssertEqual("broken", ErrorNet_Describe({Message: "broken"}))
	AssertEqual("broken (detail)", ErrorNet_Describe({Message: "broken", Extra: "detail"}))
	AssertEqual("broken at f.ahk:", ErrorNet_Describe({Message: "broken", File: "C:\x\f.ahk"}))
	AssertEqual("broken at f.ahk:7", ErrorNet_Describe({Message: "broken", File: "C:\x\f.ahk", Line: 7}))
}
Test("fatal lines: missing facts add nothing to a description (error-net-partial)", _ENLN_Describe)

_ENLN_Template() {
	Thrown := {What: "Run{1}", File: "C:\x\f.ahk", Line: 3}
	Template := _ErrorNet_UncaughtTemplate(Thrown)
	AssertEqual("Uncaught Object in Run{1} (f.ahk:3): detail", Format(Template, "detail"),
		"braces in a site are literal, only the detail is filled in")
}
Test("fatal lines: a site with braces stays literal (error-net-template)", _ENLN_Template)
