; tests/unit/ai/ui_mutation/menu/test_g5kill_logs.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu_main evidence lines
; DESCRIPTION:
; The log lines ai/ui/menu/menu_main.ahk leaves for a field report: which path
; published the IA submenu, what a build staged and emitted, and that a restore
; was applied live. Every one is read back with its arguments.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Recorded lines =========
; ===================================
; ===================================

; The recorded lines of one level whose template contains Fragment.
_G5K_Lines(S, Level, Fragment) {
	Out := []
	for Line in S.Level(Level) {
		if InStr(Line[3], Fragment)
			Out.Push(Line)
	}
	return Out
}

_G5K_PublishFallbackLogged() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu_Handle
		Child := Menu()
		_LLM_Menu_Handle := Child
		Seen := {Swap: 1, Throws: false}
		S.Stub(_LLM_Menu_ReplacePublishedRow, (Sub, Fn) => Seen.Swap)
		S.Stub(initMenu, (Args*) => Seen.Throws ? _MNU_Throw() : "published")
		_LLM_Menu_PublishRoot(Child, (*) => 1)
		AssertEqual(0, _G5K_Lines(S, "debug", "retained root projection").Length, "a swapped row re-stages nothing")
		Seen.Swap := -1
		AssertEqual("published", _LLM_Menu_PublishRoot(Child, (*) => 1))
		Lines := _G5K_Lines(S, "debug", "retained root projection")
		AssertEqual(1, Lines.Length, "the full re-stage is named")
		AssertEqual("LLM", Lines[1][2])
		Seen.Throws := true
		AssertThrows(() => _LLM_Menu_PublishRoot(Child, (*) => 1), "a failed projection reaches the coordinator")
	}
}
Test("menu g5kill: the root re-stage is logged and its failure is not swallowed", _G5K_PublishFallbackLogged)

_G5K_SubmenuLines() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu
		C := _MNU_SubmenuPorts(S)
		_LLM_Menu := Map("enabled", true, "backend", "api")
		LLM_Menu_BuildSubmenu()
		AssertEqual(0, _G5K_Lines(S, "info", "Ollama not installed").Length, "no warning row, no warning line")
		Staging := _G5K_Lines(S, "info", "pre-emit staging")
		AssertEqual(1, Staging.Length, "the staging time is reported")
		AssertTrue(Staging[1][4] is Integer && Staging[1][4] >= 0 && Staging[1][4] < 60000,
			"an elapsed time in milliseconds")
		Emitting := _G5K_Lines(S, "info", "emitting {1} settings row(s)")
		AssertEqual(1, Emitting.Length, "the row count is announced")
		AssertEqual(C.Layout.Length, Emitting[1][4])
		_LLM_Menu["backend"] := "ollama"
		S.Logs := []
		LLM_Menu_BuildSubmenu()
		Warned := _G5K_Lines(S, "info", "Ollama not installed")
		AssertEqual(1, Warned.Length, "the warning row is logged once")
		AssertEqual("LLM", Warned[1][2])
	}
}
Test("menu g5kill: a submenu build logs its warning row, timing and row count", _G5K_SubmenuLines)

_G5K_BuildDuration() {
	_MNU_Run(Body)
	Body(S) {
		global _LLM_Menu, _LLM_Menu_Handle, _LLM_Menu_InTray
		C := _MNU_BuildPorts(S)
		_LLM_Menu := Map("enabled", true)
		_LLM_Menu_Handle := Menu(), _LLM_Menu_InTray := false
		LLM_Menu_Build()
		Built := _G5K_Lines(S, "info", "IA submenu built with")
		AssertEqual(1, Built.Length, "a published build reports its size and duration")
		AssertEqual(1, Built[1][4], "the item count of the published child")
		AssertTrue(Built[1][5] is Integer && Built[1][5] >= 0 && Built[1][5] < 60000,
			"an elapsed time in milliseconds")
	}
}
Test("menu g5kill: a published build logs its item count and duration", _G5K_BuildDuration)

_G5K_ScopeApplied() {
	_MNU_Run(Body)
	Body(S) {
		global ConfigurationFile
		C := _MNU_ScopePorts(S)
		ConfigurationFile := "X:\live.toml"
		C.Status := "refused"
		_LLM_ApplyScope("recommended", Map())
		AssertEqual(0, _G5K_Lines(S, "info", "applied live").Length, "nothing was applied")
		C.Status := "committed"
		_LLM_ApplyScope("recommended", Map())
		Lines := _G5K_Lines(S, "info", "applied live")
		AssertEqual(1, Lines.Length, "a committed restore is logged")
		AssertEqual("recommended", Lines[1][4])
		AssertThrows(() => _LLM_ApplyScope("m", Map("follow", () => _MNU_Throw())),
			"a failed follow is not swallowed")
	}
}
Test("menu g5kill: a committed restore is logged and a failed follow surfaces", _G5K_ScopeApplied)
