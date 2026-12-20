; tests/meta/core/logger/test_dedup_tick.ahk

; ==============================================================================
; MODULE: Logger Error Deduplication Tick Guard
; DESCRIPTION:
; Static source guard for the logger deduplication tick-time fix in
; core/logger/engine/logger.ahk.
;
; ROOT CAUSE ENCODED:
; The original error deduplication only compared the tag and body strings, so a
; recurring error that was silent for more than a minute would be suppressed
; forever once it had fired once. The fix adds a _LastErrTime static (storing
; the tick count) and only suppresses a repeat if the same tag+body occurred
; within the last 5000 ms, so identical errors are de-bounced rather than
; permanently silenced. The tick is read through _LoggerNowMs(), which is
; A_TickCount outside the tests that drive the clock of the corpus replay.
; ==============================================================================

#Requires AutoHotkey v2.0

_TLDT_StripLineComments(Src) {
	Out := ""
	for Line in StrSplit(Src, "`n", "`r") {
		if !RegExMatch(Line, "^\s*;")
			Out .= Line . "`n"
	}
	return Out
}





; ==============================================================
; ==============================================================
; ======= 1/ _LastErrTime static and 5000ms window check =======
; ==============================================================
; ==============================================================

_TLDT_DedupTickTime() {
	; Move-resilient: scan the lib dir via the framework helper. "_LastErrTime"
	; and "A_TickCount - _LastErrTime" are unique to logger.ahk within lib.
	Src := _TLDT_StripLineComments(_DriverDirsConcat("shortcuts/engine", "metrics/engine", "keyboard/engine", "onboarding/engine", "hotstrings/engine", "diagnostics/engine/reports", "diagnostics/engine/field_run", "apps/engine", "ai/engine", "tray", "menu/engine", "settings/engine", "platform/input", "core/ui/engine", "core/timing/engine", "core/text/engine", "core/network/engine", "core/logger/engine", "core/lifecycle/engine", "core/i18n/engine", "core/fs/engine"))

	; The static must be declared
	Assert(InStr(Src, "_LastErrTime") > 0,
		"core/logger/engine/logger.ahk must declare _LastErrTime static to track when the last error was logged (logger-dedup-tick)")

	; The 5000 ms window must be present
	Assert(InStr(Src, "5000") > 0,
		"core/logger/engine/logger.ahk must use a 5000 ms suppression window for error deduplication (logger-dedup-tick)")

	; The elapsed time since the streak started must be what the window bounds
	Assert(InStr(Src, "Now - _LastErrTime") > 0,
		"core/logger/engine/logger.ahk must compare (Now - _LastErrTime) to enforce the 5000 ms dedup window")

	; And that clock must be the tick count in production
	NowBody := _TLDT_StripLineComments(_DriverFuncBody("_LoggerNowMs"))
	Assert(NowBody != "", "core/logger/engine/logger.ahk must define _LoggerNowMs()")
	Assert(InStr(NowBody, "A_TickCount") > 0,
		"_LoggerNowMs() must read A_TickCount when no test clock is installed")
}
Test("logger: error deduplication uses _LastErrTime tick-time with 5000 ms window", _TLDT_DedupTickTime)
