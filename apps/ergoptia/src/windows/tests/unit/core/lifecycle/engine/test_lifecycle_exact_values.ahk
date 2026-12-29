; tests/unit/core/lifecycle/engine/test_lifecycle_exact_values.ahk

; ==============================================================================
; MODULE: Lifecycle Exact Value Tests
; DESCRIPTION:
; Small promises a second reading of the lifecycle found untested: a character of two
; code units is compared as itself, an empty control file costs no decoding, only a
; callback hears a failed pause hand-off, and an ended reload leaves the very value
; that means « none ».
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../support/core/lifecycle_child/terminal_fixture.ahk

_LEV_AWideCharacterEqualsItself() {
	Wide := Chr(0x1F600)
	AssertEqual(1, DriverControl_SameToken(Wide, Wide))
	AssertEqual(1, DriverControl_SameToken("a" . Wide . "b", "a" . Wide . "b"))
	AssertEqual(0, DriverControl_SameToken(Wide, Chr(0x1F601)), "their first halves are the same")
}
Test("driver control: a character of two code units equals itself (lifecycle-exact-values)",
	_LEV_AWideCharacterEqualsItself)

_LEV_AnEmptyFileIsNotDecoded() {
	Spec := _TDC_Spec(), Token := _TDC_Corpus()["token"]
	for Name, Read in Map("a request", () => DriverControl_ParseRequest(Spec, "", Token, &Reason, &Echoed),
			"a completion", () => DriverControl_Completion(Spec, "", 7),
			"a pending result", () => DriverControl_Resolve(Spec, "", 7, 100, &Kind)) {
		Before := JsonDecodeTally()["document_passes"]
		AssertEqual("", Read.Call(), Name)
		AssertEqual(Before, JsonDecodeTally()["document_passes"], Name . " without a text has nothing to decode")
	}
}
Test("driver control: an empty file is refused before it is decoded (lifecycle-exact-values)",
	_LEV_AnEmptyFileIsNotDecoded)

; Answers any method it does not have, so that only asking for « Call » tells it is no callback.
class _LEV_NoCallback {
	Calls := 0
	__Call(Name, Params) => this.Calls += 1
}

_LEV_OnlyACallbackHearsAFailure() {
	Listener := _LEV_NoCallback()
	AssertEqual(0, SuspendHandoffReload(true, "marker", (*) => 1, () => 0, 0, Listener), "the reload did not start")
	AssertEqual(0, SuspendHandoffReload(true, "", (*) => 1, () => 1, 0, Listener), "a pause without a marker")
	AssertEqual(0, _SuspendHandoffConsumeFailure(Listener, "probe", "marker"))
	AssertEqual(0, Listener.Calls, "an object that is no callback is told nothing")
}
Test("suspend hand-off: only a callback hears a failure (lifecycle-exact-values)", _LEV_OnlyACallbackHearsAFailure)

_LEV_AnEndedReloadIsNone(Bundle, Port, Lines) {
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
Test("reload terminal: a reload that ended leaves none, the value a claim compares (lifecycle-exact-values)",
	() => _RTE_With("none", _LEV_AnEndedReloadIsNone))
