; tests/unit/ai/ui_mutation/test_g4kill_snapshots.ahk

; ==============================================================================
; MODULE: AI Settings Source Snapshot Mutation Tests
; DESCRIPTION:
; What a settings snapshot of ai/ui/menu/settings.ahk reports when the engine
; or the configuration file cannot be read.
; ==============================================================================

#Requires AutoHotkey v2.0


; A missing engine or engine key is an ordinary refusal, not a failed read.
_G4K_PrivacyEngineRefusal() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		global _LLM_Engine
		Warnings := []
		_SET_Stubs([LoggerWarn, (Self, Args*) => Warnings.Push(Args)], _Check)
		_Check() {
			global _LLM_Engine
			for Key in ["enabled", "backend", "disable_url_bars"] {
				_SET_MatchEngine()
				_LLM_Engine.Delete(Key)
				AssertTrue(_LLM_Menu_PrivacySnapshot("disable_url_bars")["blocked"], Key)
				AssertEqual(0, Warnings.Length, "no read failed without " . Key)
			}
			_LLM_Engine := unset
			AssertTrue(_LLM_Menu_PrivacySnapshot("disable_url_bars")["blocked"], "no engine")
			AssertEqual(0, Warnings.Length, "no read failed without an engine")
			_LLM_Engine := "not a map"
			AssertTrue(_LLM_Menu_PrivacySnapshot("disable_url_bars")["blocked"], "a text engine")
			AssertEqual(0, Warnings.Length, "no read failed with a text engine")
			_SET_MatchEngine()
		}
	}
}
Test("g4kill snapshots: an incomplete engine blocks a privacy row without a read failure", _G4K_PrivacyEngineRefusal)

; Answers the first read with the real source, then fails.
_G4K_SecondReadFails(Reads, Path, *) {
	Reads[1] += 1
	if Reads[1] > 1
		throw Error("disk gone")
	return Map("path", Path, "bytes", FSReadBytesStrict(Path))
}

_G4K_PrivacyLateFailure() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		Reads := [0]
		_SET_Stubs([_LLM_Menu_EnableReadSource, _G4K_SecondReadFails.Bind(Reads, Fx.Path),
			LoggerWarn, (*) => 0],
			() => AssertTrue(_LLM_Menu_PrivacySnapshot("disable_url_bars")["blocked"],
				"a source that cannot be confirmed blocks the row"))
		AssertEqual(2, Reads[1], "the failure happened on the confirming read")
	}
}
Test("g4kill snapshots: a privacy row is blocked when the confirming read fails", _G4K_PrivacyLateFailure)

_G4K_NoSourceReported() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		_SET_Stubs([_LLM_Menu_EnableReadSource, (*) => _SET_DiskGone()], _Check)
		_Check() {
			AssertEqual(0, _LLM_Menu_InfoBarSnapshot()["source"], "no source was captured")
			AssertEqual(0, _LLM_Menu_IndentSnapshot()["source"], "no source was captured")
		}
	}
}
Test("g4kill snapshots: an unreadable file leaves no captured source", _G4K_NoSourceReported)
