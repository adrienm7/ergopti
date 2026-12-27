; tests/fixtures/keyboard/key_world_one_shot.ahk

; ==============================================================================
; MODULE: What A One-Shot Shift Waits For And Sends
; DESCRIPTION:
; Added to key_file_world.ahk for one_shot_shift.ahk: a capture that ends as the
; case says, its ownership, the AltGr of a layout without one, and the light of
; Caps Lock. A state kept between two presses stays from a case to the next.
;
; SETUP: got=<kind>/<text>   what the capture reads: text/a, control/Enter,
;                            timeout, invalid; reason=<why> it was malformed
;        ended=<reason>      how it ended (EndKey by default); mods=<^!+#> held then
;        limit=<ms>          the time limit (2000 by default, 0 for none)
;        on=lifted           the AltGr was let go since the capture ended
; PRESSES: one_shot, restart, cancel, caps, armed? (is a Shift pending); « kana » and « no_kana » switch the
;          repair of a layout without an AltGr.
; TRACE: hook(<options>,<end keys>) … wait … send(<text>)
; ==============================================================================

#Requires AutoHotkey v2.0

global OneShotShiftEnabled := false, CapsWordEnabled := false, ScriptInformation := Map("MagicKey", "M")
global KeyOwnedHook := 0

KeyFileVariant("one_shot", KeyFileAlways, (*) => OneShotShift())
KeyFileVariant("restart", KeyFileAlways, (*) => KeyTrace(OneShotShiftRestart() ? "restarted" : "refused"))
KeyFileVariant("cancel", KeyFileAlways, (*) => (KeyTrace("cancel"), OneShotShiftFix()))
KeyFileVariant("armed?", KeyFileAlways, (*) => KeyTrace(OneShotShiftEnabled ? "armed" : "idle"))
KeyFileVariant("caps", KeyFileAlways, (*) => ToggleCapsLock())
KeyFileVariant("kana", KeyFileAlways, (*) => KeyKana(true))
KeyFileVariant("no_kana", KeyFileAlways, (*) => KeyKana(false))
KeyKana(On) {
	global _ALTGR_KANA_FIXUP := On
	KeyTrace("kana:" . On)
}

; The capture.

class KeyHook {
	__New(Options, EndKeys) => KeyNote("hook(" . Options . "," . EndKeys . ")")
	KeyOpt(Keys, Options) => KeyNote("own(" . Keys . "," . Options . ")")
	Wait() => KeyNote("wait")
	EndReason => KeySetting("ended", "EndKey")
	EndMods => KeySetting("mods", "")
	Timeout {
		set => KeyNote("limit(" . Format("{:g}", Value) . ")")
	}
}
; The file asks for a native hook: this child script hooks nothing.
InputHook.DefineProp("Call", {Call: (Native, Options, EndKeys) => KeyHook(Options, EndKeys)})
_SIHO_ScalarEndKeys() => "every_character"
TapHoldOneShotTimeoutMs() => Integer(KeySetting("limit", "2000"))
TapHoldValidOneShotTimeoutMs(Ms) => Ms
TapHoldOneShotHookTimeoutOption() => TapHoldOneShotTimeoutMs() == 0 ? "" : " T" . Format("{:g}", TapHoldOneShotTimeoutMs() / 1000)

SIHO_StartOwned(Hook, Owner, Exclusive := false) {
	global KeyOwnedHook
	if IsObject(KeyOwnedHook)
		return 0
	if !KeyNote("start(" . Owner . (Exclusive ? ",alone" : "") . ")")
		return 0
	KeyOwnedHook := {Hook: Hook, Owner: Owner}
	return 5
}
SIHO_IsOwned(Token, Hook) => KeyMeet("owned") && Token == 5 && KeyOwnedHook.Hook == Hook
SIHO_HookOf(Owner) => IsObject(KeyOwnedHook) && KeyOwnedHook.Owner == Owner ? KeyOwnedHook.Hook : 0
SIHO_StopOwned(Token, Hook) {
	global KeyOwnedHook := 0
	return KeyNote("stop") && Token == 5
}
_SIHO_ReadScalar(Hook, NamedKeys) {
	Got := StrSplit(KeySetting("got", "text/a"), "/")
	Text := Got.Length > 1 ? Got[2] : ""
	KeyMeet("read")
	return {Kind: Got[1], Text: Got[1] == "text" ? Text : "", Name: Got[1] == "control" ? Text : "", Reason: KeySetting("reason", "")}
}

; The AltGr of a layout without one.

KS_AltGrKeyName() => "SC138"
KS_AltGrSendKey() => "vkDF"
_SIHO_CustomModifierCapture(Hook, KeyName, SendKey) => KeyNote("watch(" . KeyName . "," . SendKey . ")") ? {send_key: SendKey} : 0
_SIHO_CustomModifierSettle(Custom, Hook, Token) => KeyNote("settle") && Token == 5
_SIHO_CustomModifierRelease(Custom, Hook) => KeyNote("unwatch")
_SIHO_CustomModifierReplay(Custom, KeyName, SendKey, &Restore) {
	Restore := KeyListed("on", "lifted")
	return KeyNote("replay(" . KeyName . "," . SendKey . ")")
}

; What it types.

_TapHoldOneShotTable() => KeyNote("table")
TapHoldOneShotResult(Scalar, MagicKey) {
	KeyMeet("result")
	return Scalar == "" ? "" : Scalar == MagicKey ? "magic" : Scalar == "." ? "_:" : ""
}
TextCaseTitle(Text) => StrUpper(Text)
ActivateHotstrings() => KeyNote("flush")
SendNewResult(Text, OnlyText := true, UpdateRing := true) => KeyNote(
	"send(" . Text . (OnlyText ? "" : ",keys") . (UpdateRing ? "" : ",unrecorded") . ")")

UpdateCapsLockLED() => KeyNote("light(" . (_HardwareCapsLockOn ? "on" : "off") . (CapsWordEnabled ? ",caps_word" : "") . ")")
