; tests/unit/core/lifecycle/engine/reload/test_reload_exact_values.ahk

; ==============================================================================
; MODULE: Reload Exact Value Tests
; DESCRIPTION:
; Two small promises of a reload: only a callback hears a failed pause hand-off, and an
; ended reload leaves the very value that means « none ».
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../support/core/lifecycle_child/terminal_fixture.ahk

; Answers any method it does not have, so that only asking for « Call » tells it is no callback.
class _REV_NoCallback {
	Calls := 0
	__Call(Name, Params) => this.Calls += 1
}

_REV_OnlyACallbackHearsAFailure() {
	Listener := _REV_NoCallback()
	AssertEqual(0, SuspendHandoffReload(true, "marker", (*) => 1, () => 0, 0, Listener), "the reload did not start")
	AssertEqual(0, SuspendHandoffReload(true, "", (*) => 1, () => 1, 0, Listener), "a pause without a marker")
	AssertEqual(0, _SuspendHandoffConsumeFailure(Listener, "probe", "marker"))
	AssertEqual(0, Listener.Calls, "an object that is no callback is told nothing")
}
Test("suspend hand-off: only a callback hears a failure (reload-exact-values)", _REV_OnlyACallbackHearsAFailure)

_REV_AnEndedReloadIsNone(Bundle, Port, Lines) {
	global _ReloadTerminalHandoff
	AssertEqual(1, ReloadTerminalHandoffCancel(ReloadTerminalHandoffPrepare(Bundle)))
	AssertEqual(false, _ReloadTerminalHandoff, "after a withdrawal")
	Port["probe"]["alive"] := false
	AssertEqual(1, ReloadTerminalInvoke(Bundle, 0, _RTP_LaunchReturnsAtOnce, Port))
	AssertEqual(1, ReloadTerminalHandoffRefuse(ReloadTerminalHandoffPending(), "a refusal"))
	_RTP_RunArmed(Port)
	AssertEqual(false, _ReloadTerminalHandoff, "after a refusal")
	AssertEqual(1, ReloadTerminalInvoke(Bundle, 0, _RTP_LaunchReturnsAtOnce, _RTP_NewPort()))
	Record := ReloadTerminalHandoffClaim("Reload")
	AssertEqual(1, ReloadTerminalHandoffFinish(Record))
	AssertEqual(false, _ReloadTerminalHandoff, "after a reload")
}
Test("reload terminal: a reload that ended leaves none, the value a claim compares (reload-exact-values)",
	() => _RTE_With("none", _REV_AnEndedReloadIsNone))
