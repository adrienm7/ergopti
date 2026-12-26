; tests/fixtures/platform_child_sticky_modifier.ahk

; ==============================================================================
; MODULE: Sticky Modifier Fixture
; DESCRIPTION:
; Loads keyboard/engine/layers/sticky_modifiers.ahk over recorders for the key
; capture, its ownership, the AltGr key of the layout and the key sender, so no
; key is captured or pressed on the machine.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\keyboard\engine\layers\sticky_modifiers.ahk

; What the next press meets: the AltGr key of the layout, how the capture ends
; and what each owner answers.
global World := Map()

class Capture {
	EndReason := "", EndKey := "", EndMods := ""
	; Whether any key ends the capture, as the sticky action asks before it starts.
	AnyKeyEnds := false
	KeyOpt(Keys, Options) {
		if (Keys == "{All}" && Options == "E")
			this.AnyKeyEnds := true
	}
	Wait() {
		global World
		Out("wait")
		this.EndReason := World["reason"], this.EndKey := "F6", this.EndMods := World["mods"]
		if World["pause"]
			Suspend(true)
	}
}
InputHook.DefineProp("Call", {Call: (Self, Options) => (Out("capture " . Options), Capture())})
TapHoldOneShotHookTimeoutOption() => " T2"
KS_AltGrKeyName() => World["altgr"]
KS_AltGrSendKey() => World["altgr"] == "RAlt" ? "RAlt" : "vk15"
_SIHO_CustomModifierCapture(Hook, KeyName, SendKey) {
	Out("own AltGr " . KeyName . " " . SendKey)
	return World["custom"] ? {} : 0
}
_SIHO_CustomModifierSettle(Custom, Hook, Token) => (Out("settle " . Token), World["settle"])
_SIHO_CustomModifierRelease(Custom, Hook) => Out("release AltGr")
_SIHO_CustomModifierReplay(Custom, KeyName, SendKey, &Restore) {
	Out("replay " . KeyName . " " . SendKey)
	Restore := World["restore"]
	return World["replay"]
}
SIHO_StartOwned(Hook, Owner, Exclusive) => (Out("start " . Owner . " " . Exclusive . " on any key " . Hook.AnyKeyEnds), World["token"])
SIHO_StopOwned(Token, Hook) => (Out("stop " . Token), World["stop"])
TextPressKey(Key, Held) {
	Line := "press " . Key
	for Name in Held
		Line .= " " . Name
	Out(Line)
	return World["press"]
}

; Runs one sticky action in a world that differs from a plain success by Changes.
Press(ActionId, Changes*) {
	global World := Map("altgr", "RAlt", "reason", "EndKey", "mods", "", "pause", false, "custom", true,
		"settle", true, "restore", false, "replay", true, "token", 7, "stop", true, "press", 5)
	World.Set(Changes*)
	Answer := StickyModifier(ActionId)
	Suspend(false)
	Out("answer " . Answer)
}

Plain() {
	Press("sticky_ctrl")
	Press("sticky_ctrl", "press", 0)
	Suspend(true)
	Press("sticky_ctrl")
}
Refusals() {
	Press("sticky_ctrl", "token", 0)
	Press("sticky_ctrl", "reason", "Timeout")
	Press("sticky_ctrl", "stop", false)
	Press("sticky_ctrl", "pause", true)
}
CapturedModifiers() {
	Press("sticky_ctrl", "mods", "^")
	Press("sticky_ctrl", "mods", "+")
	Press("sticky_shift", "mods", "^!+#")
	Press("sticky_hyper", "mods", "^!+#")
}
OwnAltGr() {
	Press("sticky_ctrl", "altgr", "SC138")
	Press("sticky_ctrl", "altgr", "SC138", "restore", true)
	Press("sticky_altgr", "altgr", "SC138", "restore", true)
	Press("sticky_ctrl_altgr", "altgr", "SC138", "restore", true)
	Press("sticky_altgr_ctrl", "altgr", "SC138", "restore", true)
}
OwnAltGrRefusals() {
	Press("sticky_ctrl", "altgr", "SC138", "custom", false)
	Press("sticky_ctrl", "altgr", "SC138", "token", 0)
	Press("sticky_ctrl", "altgr", "SC138", "reason", "Timeout")
	Press("sticky_ctrl", "altgr", "SC138", "settle", false)
	Press("sticky_ctrl", "altgr", "SC138", "replay", false)
}

ChildMain(Map("plain", Plain, "refusals", Refusals, "captured", CapturedModifiers,
	"altgr", OwnAltGr, "altgr_refusals", OwnAltGrRefusals))
