; tests/meta/keyboard/tap_hold/test_taphold_hold_gate_arms_without_tap.ahk

; ==============================================================================
; MODULE: Tap-Hold Hold-Gate Reachability (taphold-hold-option-unreachable)
; DESCRIPTION:
; The tray picker offers the same 32 hold options for every tap-hold key, and
; the writer, the loader, the persisted TOML and the menu checkmark all agree on
; what was chosen. Only the #HotIf gate disagreed: six hold gates additionally
; required a non-empty tap action, so picking « Natif / Rien » as the tap and a
; modifier (or the nav layer) as the hold matched NO variant at all. The choice
; persisted, got its checkmark, and the key stayed fully native.
;
; ROOT CAUSE ENCODED: tap and hold are independent settings, so a hold must arm
; on the hold alone. Eight keys (CapsLock, Space, Escape, Enter, Backspace,
; Delete, Win) always did; Left Alt, Right Ctrl and Tab carried the conjunct.
;
; SCOPE: source introspection. tap_hold/engine/*.ahk register #HotIf hotkeys
; at load and cannot be #Included by the headless runner, so the gate text is
; scanned instead of being exercised.
; ==============================================================================

#Requires AutoHotkey v2.0




; =====================================================================
; =====================================================================
; ======= 1/ Derive the key set from source ===========================
; =====================================================================
; =====================================================================

; The picker's key ids come from TapHoldKeyDefs(), the Windows column of the
; shared key catalogue ([tap_hold.catalog] in common/tap_hold/data/defaults.toml).
; Reading them from there rather than hardcoding today's sixteen means a key
; added to the picker tomorrow is checked the day it is added — the failure mode
; this repo hits most often is an invariant fixed at one site with one sibling
; forgotten.
_THG_PickerKeyIds() {
	Ids := []
	for _, KeyDef in TapHoldKeyDefs()
		Ids.Push(KeyDef["id"])
	return Ids
}




; =====================================================================
; =====================================================================
; ======= 2/ A hold gate must arm on the hold alone ===================
; =====================================================================
; =====================================================================

_THG_HoldGatesDoNotRequireATapAction() {
	Src := _DriverDirsConcat("tap_hold/engine", "keyboard/engine")
	Ids := _THG_PickerKeyIds()
	Assert(Ids.Length > 0,
		"prerequisite: the tap-hold picker key ids must be derivable from _TH_KeyDefs — with none found this guard would check nothing")

	Examined := 0
	for Line in StrSplit(Src, "`n", "`r") {
		Gate := Trim(Line)
		if (SubStr(Gate, 1, 6) != "#HotIf")
			continue
		for _, Id in Ids {
			ModGate := 'TapHoldHoldModifier(TapHold, "' . Id . '") != ""'
			LayGate := 'TapHoldHoldLayer(TapHold, "' . Id . '") != ""'
			if (InStr(Gate, ModGate) = 0 and InStr(Gate, LayGate) = 0)
				continue
			Examined += 1
			TapGate := 'TapHoldTapAction(TapHold, "' . Id . '") != ""'
			Assert(InStr(Gate, TapGate) = 0,
				"key '" . Id . "': a hold gate must arm on the hold alone. Requiring a non-empty tap action makes tap = « Natif / Rien » + hold = <modifier|nav> match no #HotIf variant, so the hold the tray menu just persisted and checkmarked does nothing at all (taphold-hold-option-unreachable). Offending gate: " . Gate)
		}
	}
	Assert(Examined > 0,
		"prerequisite: at least one hold gate must have been examined — a scan that matches nothing proves nothing")
}
Test("tap-holds: a hold gate never requires a configured tap action (taphold-hold-option-unreachable)",
	_THG_HoldGatesDoNotRequireATapAction)




; =====================================================================
; =====================================================================
; ======= 3/ Every picker key owns its modifier immediately ===========
; =====================================================================
; =====================================================================

_THG_KeySourceFiles() {
	return Map(
		"escape", "escape.ahk", "tab", "tab.ahk",
		"caps_lock", "capslock.ahk", "left_shift", "lshift_lctrl.ahk",
		"left_ctrl", "lshift_lctrl.ahk", "win", "win.ahk",
		"left_alt", "lalt.ahk", "space", "space.ahk",
		"alt_gr", "altgr.ahk|altgr_criteria.ahk", "right_ctrl", "rctrl.ahk",
		"right_shift", "rshift.ahk", "enter", "enter.ahk",
		"backspace", "backspace.ahk", "delete", "delete.ahk",
		"copilot", "copilot\copilot.ahk", "context_menu", "context_menu.ahk")
}

_THG_KeyModifierResolvers() {
	return Map(
		"escape", "_EscapeHoldModKey()", "tab", "_TabHoldModKey()",
		"caps_lock", "_CapsLockHoldModKey()", "left_shift", "_LShiftHoldModKey()",
		"left_ctrl", "_LCtrlHoldModKey()", "win", "_WinHoldModKey()",
		"left_alt", "_LAltHoldModKey()", "space", "_SpaceHoldModKey()",
		"alt_gr", "_AltGrHoldModKey()", "right_ctrl", "_RCtrlHoldModKey()",
		"right_shift", "_RShiftHoldModKey()", "enter", "_EnterHoldModKey()",
		"backspace", "_BackspaceHoldModKey()", "delete", "_DeleteHoldModKey()",
		"copilot", "_CopilotHoldModKey()", "context_menu", "_ContextMenuHoldModKey()")
}

_THG_EveryPickerKeyUsesTheImmediateModifierOwner() {
	Ids := _THG_PickerKeyIds()
	Assert(Ids.Length > 0, "prerequisite: the picker key ids must be derivable from _TH_KeyDefs")
	Files := _THG_KeySourceFiles()
	Resolvers := _THG_KeyModifierResolvers()
	SplitPath(A_ScriptDir, , &DriverRoot)
	AssertEqual(Ids.Length, Files.Count,
		"the immediate-modifier source inventory must name every picker key")
	for _, Id in Ids {
		Assert(Files.Has(Id), "missing source inventory for picker key '" . Id . "'")
		; A key whose criteria live apart (altgr_criteria.ahk) lists both files.
		KeySrc := ""
		for _, File in StrSplit(Files[Id], "|")
			KeySrc .= _StripFullLineComments(FileRead(DriverRoot . "\keyboard\engine\keys\" . File, "UTF-8"))
		Assert(InStr(KeySrc, 'TapHoldHoldModifier(TapHold, "' . Id . '")') > 0,
			"key '" . Id . "' offers modifier holds but never reads the configured modifier")
		; A typing key enters the common owner through TapHoldOwnHoldModifier,
		; which takes the hold at key-down unless the key is itself on a tap.
		OwnerPos := InStr(KeySrc, 'TapHoldOwnImmediateModifier("' . Id . '",')
		if !OwnerPos
			OwnerPos := InStr(KeySrc, 'TapHoldOwnHoldModifier("' . Id . '",')
		Assert(OwnerPos > 0,
			"key '" . Id . "' must enter the common modifier owner from its physical key-down")
		OwnerCall := SubStr(KeySrc, OwnerPos, 300)
		ResolverIsDirect := InStr(OwnerCall, Resolvers[Id]) > 0
		ResolverIsLocal := InStr(OwnerCall, ", ModKey,") > 0
			and InStr(SubStr(KeySrc, Max(1, OwnerPos - 200), 200), "ModKey := " . Resolvers[Id]) > 0
		Assert(ResolverIsDirect or ResolverIsLocal,
			"key '" . Id . "' must pass the live configured resolver into the common owner, not a hard-coded modifier")
	}
}
Test("tap-holds: every picker key uses immediate configured-modifier ownership (tap-hold-modifier-immediate)",
	_THG_EveryPickerKeyUsesTheImmediateModifierOwner)

_THG_SpecialTapBranchesYieldToConfiguredModifiers() {
	Cases := [
		{File: "lalt.ahk", Id: "left_alt", Action: "one_shot_shift"},
		{File: "lalt.ahk", Id: "left_alt", Action: "tab"},
		{File: "lalt.ahk", Id: "left_alt", Action: "alt_tab_monitor"},
		{File: "rctrl.ahk", Id: "right_ctrl", Action: "backspace"},
		{File: "rctrl.ahk", Id: "right_ctrl", Action: "tab"},
		{File: "rctrl.ahk", Id: "right_ctrl", Action: "one_shot_shift"},
		{File: "tab.ahk", Id: "tab", Action: "alt_tab_monitor"}
	]
	SplitPath(A_ScriptDir, , &DriverRoot)
	for Item in Cases {
		Src := _StripFullLineComments(_DriverHotkeysAsDeclared(FileRead(DriverRoot . "\keyboard\engine\keys\" . Item.File, "UTF-8")))
		Needle := '#HotIf TapHoldTapAction(TapHold, "' . Item.Id . '") == "' . Item.Action . '"'
		Pos := InStr(Src, Needle)
		Assert(Pos > 0, Item.File . " must retain the special tap branch for " . Item.Action)
		GateEnd := InStr(Src, "`n", , Pos)
		Gate := SubStr(Src, Pos, GateEnd - Pos)
		Assert(InStr(Gate, 'TapHoldHoldModifier(TapHold, "' . Item.Id . '") == ""') > 0,
			Item.File . " special tap '" . Item.Action . "' must yield to a configured modifier owner instead of hard-coding its legacy hold")
	}
}
Test("tap-holds: special taps cannot bypass the configured modifier (tap-hold-modifier-immediate)",
	_THG_SpecialTapBranchesYieldToConfiguredModifiers)

_THG_NativeModifierHoldsKeepPhysicalEdges() {
	Src := _DriverSourceNoComments()
	Assert(Src != "",
		"prerequisite: the driver source must be readable for native modifier wiring")
	Cases := [
		{Id: "left_shift", Resolver: "_LShiftHoldModKey", Handler: "_LShiftHandleHold",
			Sc: "SC02A", Native: "LShift"},
		{Id: "right_shift", Resolver: "_RShiftHoldModKey", Handler: "_RShiftHandleHold",
			Sc: "SC036", Native: "RShift"},
		{Id: "left_ctrl", Resolver: "_LCtrlHoldModKey", Handler: "_LCtrlHandleHold",
			Sc: "SC01D", Native: "LCtrl"},
		; Right Ctrl held as Ctrl was the forgotten sibling: its synthetic RCtrl
		; lost Ctrl+arrows on a mechanical keyboard while Left Ctrl kept them.
		{Id: "right_ctrl", Resolver: "_RCtrlHoldModKey", Handler: "_RCtrlHandleHold",
			Sc: "SC11D", Native: "RCtrl"},
		; Alt and Win held as themselves were synthetic too; a lone tap of either
		; must mask its release, or the menu bar or the Start menu opens.
		{Id: "left_alt", Resolver: "_LAltHoldModKey", Handler: "_LAltHandleHold",
			Sc: "SC038", Native: "LAlt", Mask: true},
		{Id: "win", Resolver: "_WinHoldModKey", Handler: "_WinHandleHold",
			Sc: "SC15B", Native: "LWin", Mask: true}
	]
	for Item in Cases {
		Gate := '#HotIf ' . Item.Resolver . '() == "' . Item.Native . '"'
		GatePos := InStr(Src, Gate)
		Assert(GatePos > 0,
			Item.Id . " must select a dedicated native-modifier pass-through variant")
		Variant := SubStr(Src, GatePos, 700)
		Assert(InStr(Variant, "~*$" . Item.Sc . "::") > 0,
			Item.Id . " must deliver its physical modifier edge before the following key is admitted")
		Assert(InStr(Variant, Item.Handler . "(true)") > 0,
			Item.Id . " native variant must tell the common owner not to reinject its already-pass-through modifier (native-modifier-passthrough-race)")
		HandlerBody := _DriverFuncBody(Item.Handler)
		Assert(HandlerBody != "", Item.Handler . " must exist in the driver source")
		Assert(InStr(HandlerBody, "TapHoldOwnImmediateModifier(") > 0
			and InStr(HandlerBody, "PhysicalModifierPassthrough") > 0,
			Item.Id . " native and remapped variants must share one owner wrapper with an explicit pass-through verdict")
		if Item.HasOwnProp("Mask")
			Assert(InStr(HandlerBody, "TextSendMenuMask(") > 0,
				Item.Id . " native variant must mask its release so a lone tap opens no menu")
	}
}
Test("tap-holds: native modifier holds preserve their physical chord edge (native-modifier-passthrough-race)",
	_THG_NativeModifierHoldsKeepPhysicalEdges)




; =====================================================================
; =====================================================================
; ======= 4/ Tab keeps its native tap =================================
; =====================================================================
; =====================================================================

; Tab's hold gates now arm without a configured tap, so _TabDispatch owns the
; native fallback: without it the SC00F hotkey would swallow the keystroke
; entirely whenever a hold is configured and the tap is « Natif / Rien ».
; Escape, Enter, Backspace, Delete and Space already resolve their tap this way.
_THG_TabDispatchFallsBackToNative() {
	Body := _DriverFuncBody("_TabDispatch")
	Assert(Body != "", "_TabDispatch must exist in keyboard/engine/keys/tab.ahk")
	Assert(InStr(Body, "TapHoldEmitKeyTap") > 0,
		"_TabDispatch must emit the native Tab when no tap action is configured — its hold gates arm on the hold alone, so an unhandled empty action turns the tap into a silent no-op instead of a Tab (taphold-hold-option-unreachable)")
	Assert(InStr(Body, "_TapHoldFireAction") > 0,
		"_TabDispatch must still route a configured tap action through the shared dispatcher")
}
Test("tap-holds: Tab still emits a native Tab when no tap action is configured (taphold-hold-option-unreachable)",
	_THG_TabDispatchFallsBackToNative)
