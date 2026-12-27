; tests/fixtures/keyboard/key_world_space.ahk

; ==============================================================================
; MODULE: What A Typed Space Reaches
; DESCRIPTION:
; Added to key_file_world.ahk for the tap of Space: the space on screen, the
; hotstring engine it is fed to, and the hotstring it completes. The prefix
; watcher is apart, in key_world_space_watcher.ahk: a driver without it types
; and expands all the same.
;
; SETUP: match=<property>,…  the space completes a hotstring that has them:
;                            plain, category, section, replacement, private,
;                            public, repeat, norepeat
;        fired=0             the hotstring declines; pending: it is typed later
;        effect=none         the dispatcher reports no effect
;        deny=type           the space cannot be sent
; ==============================================================================

#Requires AutoHotkey v2.0

global HSE_LastEndChar := ""

KeyShown(Text) => StrReplace(Text, " ", "_")

TextPressKeyFed(Key) => KeyNote("type(" . Key . ")" . (A_IsCritical ? "" : ",interruptible"))

HSE_FeedChar(Char, IsPhysical := false) {
	global HSE_LastEndChar := Char
	KeyNote("feed(" . KeyShown(Char) . (IsPhysical ? ",physical" : "") . ")")
	if !KeyWorld.Lists.Has("match")
		return ""
	Spec := {Trigger: "btw"}
	for Name, Value in Map("category", ["Category", "cat"], "section", ["Section", "sec"], "replacement", ["Replacement", "bytheway"],
		"private", ["IsPrivate", true], "public", ["IsPrivate", false], "repeat", ["IsRepeat", true], "norepeat", ["IsRepeat", false])
		if KeyListed("match", Name)
			Spec.%Value[1]% := Value[2]
	return Spec
}

_HSE_MirrorLiteralEditToLlm(DeleteFromEnd, InsertedText := "") => KeyNote("context(" . DeleteFromEnd . "," . KeyShown(InsertedText) . ")")

HSE_DispatchMatch(Spec, EndChar, &CommittedEffect := 0, ForceConsumeEndChar := false, NativeSendFn := unset, GateNowTick := 0) {
	KeyNote("expand(" . (IsObject(Spec) ? Spec.Trigger : "nothing") . "," . KeyShown(EndChar) . (ForceConsumeEndChar ? ",consumed" : "") . "," . GateNowTick . ")")
	if (KeySetting("effect", "") != "none")
		CommittedEffect := "effect"
	Fired := KeySetting("fired", "1")
	return Fired == "pending" ? Map("Pending", true) : Integer(Fired)
}

; The tick Space went down at, which a hotstring's own delay is measured from.
TapHoldRollTapDownTick() => 4321

HotstringDispatchOutcome(Verdict) => Verdict is Map ? "pending" : Verdict ? "fired" : "declined"
HotPath_SpanTrace(Name) {
	KeyNote("span(" . Name . ")")
	return 77
}
HotPath_SpanDone(Name, StartTicks, Detail := "") => KeyNote("spanned(" . Name . "," . StartTicks . "," . Detail . ")")
