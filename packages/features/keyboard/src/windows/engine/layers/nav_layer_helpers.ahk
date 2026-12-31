; keyboard/engine/layers/nav_layer_helpers.ahk

; ==============================================================================
; MODULE: Navigation Layer Helpers
; DESCRIPTION:
; Pure state-management functions for the navigation layer. Extracted here
; from keyboard/engine/layers/nav_layer.ahk so the logic is testable without
; loading hotkey-registration code.
;
; FEATURES & RATIONALE:
; 1. ActivateLayer / DisableLayer: toggle the LayerEnabled global and update
;    the tray indicator without changing native character case.
; 2. SetNumberOfRepetitions / ResetNumberOfRepetitions: manage the numeric
;    multiplier read by ActionLayer to repeat navigation keystrokes.
; 3. ActionLayer: fire a SendInput payload then reset the repetition counter,
;    so every navigation keystroke is self-contained.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Layer state helpers =======
; ======================================
; ======================================

; Raised A_MaxHotkeysPerInterval ceiling used while the nav layer is engaged
; and restored on release — bursts (holding Ctrl+Shift+Right, scrolling the
; wheel right as the layer engages/disengages) must never trigger AHK's "too
; many hotkeys" warning. Single-sourced here so nav_layer.ahk's boot-time
; raise reads this same value instead of hardcoding its own number — the
; previous version had ActivateLayer LOWER this on key-down (exactly when
; bursts are about to happen) and DisableLayer raise it to a DIFFERENT
; hardcoded number on release, permanently clobbering the boot-time raise on
; every hold cycle.
global NAV_LAYER_MAX_HOTKEYS_PER_INTERVAL := 1000
global _TH_LayerOwner := 0
; The layer's pointer hotkeys (wheel, mouse buttons), their criterion, the
; Hotkey and HotIf ports that registered them, and whether they are On
; (NavLayerSyncPointerRows).
global _NavLayerPointerLabels := []
global _NavLayerPointerCriterion := 0
global _NavLayerPointerHotkeyFn := 0
global _NavLayerPointerHotIfFn := 0
global _NavLayerPointerRowsOn := false

; Takes the pointer rows nav_layer_table.ahk registered Off, once per process.
; @param Labels {Array} Hotkey labels, registered Off under Criterion.
; @param Criterion {Func} Their HotIf callback.
; @param HotkeyFn {Func} The Hotkey port that registered them.
; @param HotIfFn {Func} The HotIf port that registered them.
NavLayerAdoptPointerRows(Labels, Criterion, HotkeyFn, HotIfFn) {
	global _NavLayerPointerLabels, _NavLayerPointerCriterion, _NavLayerPointerRowsOn
	global _NavLayerPointerHotkeyFn, _NavLayerPointerHotIfFn
	if (_NavLayerPointerLabels.Length > 0)
		throw Error("The navigation layer's pointer rows were already adopted.", -1)
	_NavLayerPointerLabels := Labels.Clone()
	_NavLayerPointerCriterion := Criterion
	_NavLayerPointerHotkeyFn := HotkeyFn
	_NavLayerPointerHotIfFn := HotIfFn
	_NavLayerPointerRowsOn := false
}

; Turns the layer's pointer hotkeys On while the layer is active and Off
; otherwise. While one of them is enabled, AutoHotkey's hook thread evaluates
; its criterion on the script thread for every wheel notch and click and waits
; for the answer, so scrolling lagged in every application whenever the script
; was busy. Their criterion still decides while they are On (a combination
; lifts the layer without passing here).
NavLayerSyncPointerRows() {
	global LayerEnabled, _NavLayerPointerLabels, _NavLayerPointerCriterion, _NavLayerPointerRowsOn
	global _NavLayerPointerHotkeyFn, _NavLayerPointerHotIfFn
	PreviousCritical := Critical("On")
	try {
		; Read with the switch: a layer that ended in between left them On.
		Wanted := (IsSet(LayerEnabled) && LayerEnabled) ? true : false
		if (_NavLayerPointerLabels.Length == 0 || Wanted == _NavLayerPointerRowsOn)
			return
		; HotIf is process-wide: reset it even when a toggle throws.
		_NavLayerPointerHotIfFn.Call(_NavLayerPointerCriterion)
		try {
			for Label in _NavLayerPointerLabels
				_NavLayerPointerHotkeyFn.Call(Label, Wanted ? "On" : "Off")
		} finally _NavLayerPointerHotIfFn.Call()
		_NavLayerPointerRowsOn := Wanted
	} finally Critical(PreviousCritical)
}

ActivateLayer(Owner := 0) {
	global LayerEnabled, _TH_LayerOwner
	PreviousCritical := Critical("On")
	try {
		if A_IsSuspended || (IsObject(Owner) && (!TapHoldOwnerCurrent(Owner) || Owner.Closed))
			return false
		if IsObject(Owner) && !Owner.Held {
			; A pair's second key can hold the layer its first key already holds.
			Owner.LayerBelow := LayerEnabled ? _TH_LayerOwner : 0
			Owner.Held := true
		}
		LayerEnabled := true
		_TH_LayerOwner := Owner
		A_MaxHotkeysPerInterval := NAV_LAYER_MAX_HOTKEYS_PER_INTERVAL
		ResetNumberOfRepetitions()
	} finally Critical(PreviousCritical)
	NavLayerSyncPointerRows()
	UpdateCapsLockLED()
	return LayerEnabled && !A_IsSuspended
		&& (!IsObject(Owner) || (TapHoldOwnerCurrent(Owner) && _TH_LayerOwner == Owner))
}

DisableLayer(Owner := 0) {
	global LayerEnabled, _TH_LayerOwner
	PreviousCritical := Critical("On")
	try {
		if IsObject(Owner) {
			if !TapHoldOwnerCurrent(Owner)
				return false
			if Owner.Closed
				return Owner.ReleaseOk
			if _TH_LayerOwner != Owner {
				; Released under a key that still holds the layer: that key must
				; not give it back to this one.
				if Owner.Held
					Owner.Held := false, Owner.Closed := true
				return false
			}
			Owner.Held := false, Owner.Closed := true, Owner.ReleaseOk := true
			Below := Owner.LayerBelow
			while IsObject(Below) && (Below.Closed || !TapHoldOwnerCurrent(Below))
				Below := Below.LayerBelow
			if IsObject(Below) {
				; The key that held the layer first still does, as on Linux and macOS.
				_TH_LayerOwner := Below
				return true
			}
		}
		LayerEnabled := false
		_TH_LayerOwner := 0
		A_MaxHotkeysPerInterval := NAV_LAYER_MAX_HOTKEYS_PER_INTERVAL
	} finally Critical(PreviousCritical)
	NavLayerSyncPointerRows()
	UpdateCapsLockLED()
	return true
}

; The tray text the active layer replaced, held until the layer restores it
; (Owner is 0 while no layer shows its name).
class _NavLayerIndicator {
	static Owner := 0
}

; Publishes the layer's translated status through the tray presentation owner.
; Capture before the first publication and retain that exact text until its
; restoration is acknowledged. A refused write may already have taken effect,
; so retain ownership for a later cleanup attempt instead of claiming success.
; Indicator failure never prevents layer deactivation or physical key release.
; @param IsActive {Boolean} Whether the navigation layer is visibly active.
; @returns {Boolean} Whether the requested tray state was acknowledged.
NavigationLayerUpdateIndicator(IsActive, ReadFn := 0, WriteFn := 0, LabelFn := 0) {
	Owner := _NavLayerIndicator.Owner
	if !IsObject(ReadFn)
		ReadFn := TrayMenuGetTooltip
	if !IsObject(WriteFn)
		WriteFn := TrayMenuSetTooltip
	if !IsObject(LabelFn)
		LabelFn := () => t("layer_editor.window_title")
	try {
		if IsActive {
			if !IsObject(Owner)
				Owner := _NavLayerIndicator.Owner := {PreviousText: ReadFn.Call()}
			if WriteFn.Call(LabelFn.Call()) != true
				throw Error("The navigation layer indicator publication was not acknowledged")
		} else if IsObject(Owner) {
			if WriteFn.Call(Owner.PreviousText) != true
				throw Error("The navigation layer indicator restoration was not acknowledged")
			_NavLayerIndicator.Owner := 0
		}
		return true
	} catch as Err {
		try LoggerWarn("NavLayer", "Navigation layer indicator failed: {1}.", Err.Message)
		return false
	}
}

; Retargets the text the active layer restores, so a state change while the
; layer holds the tray (a pause) is not undone when the layer ends.
; @param Text {String} The tray text to restore.
; @returns {Boolean} Whether the layer holds the tray (the caller writes nothing).
NavigationLayerIndicatorRebase(Text) {
	if !IsObject(_NavLayerIndicator.Owner)
		return false
	_NavLayerIndicator.Owner.PreviousText := Text
	return true
}

_TapHoldLayerWaitRelease(KeyName, TimeoutSec) {
	return KS_WaitReleased(KeyName, TimeoutSec)
}

_TapHoldLayerKeyIsDown(KeyName) {
	return GetKeyState(KeyName, "P")
}

_TapHoldLayerTickNow() {
	return A_TickCount
}

_TapHoldLayerIsSuspended() {
	return A_IsSuspended
}

; Own one hold-layer gesture from the physical key-down through release.  The
; layer is published before the first interruptible wait, so a second key that
; arrives immediately is routed by the layer.  A quick isolated release is
; reported as a tap only after DisableLayer has run.  The press stays claimed
; (TapHoldPressIsOwned) for the whole gesture, so its auto-repeat is swallowed.
; @param KeyId {String} Canonical tap-hold key id of the layer key.
; @param KeyName {String} Key name the release wait watches.
; @param CancelTapFn {Func} When given (a key combination's own layer hold),
;        takes (KeyId, GuardMs) and returns the reason another key's activity
;        cancels the tap, "" for none, as TapHoldOwnImmediateModifier asks it:
;        a layer key struck under the hold makes the press a hold, as the
;        shared pair policy decides (maintainer decision THD-3 of 2026-11-21).
;        The keys' own hotkeys leave it out: TapHoldDispatchTap asks the same
;        tracker before their tap.
TapHoldOwnImmediateLayer(KeyId, KeyName, TapThresholdSec, WaitReleaseFn := 0,
	KeyIsDownFn := 0, TickNowFn := 0, ActivateFn := 0, DisableFn := 0,
	IsSuspendedFn := 0, Owner := 0, CancelTapFn := 0) {
	if !IsObject(Owner)
		Owner := TapHoldNewOwner()
	if !TapHoldOwnerCurrent(Owner)
		return Map("activated", false, "tap", false, "elapsed_ms", 0)
	DefaultDisable := !IsObject(DisableFn)
	if !IsObject(WaitReleaseFn)
		WaitReleaseFn := _TapHoldLayerWaitRelease
	if !IsObject(KeyIsDownFn)
		KeyIsDownFn := _TapHoldLayerKeyIsDown
	if !IsObject(TickNowFn)
		TickNowFn := _TapHoldLayerTickNow
	if !IsObject(ActivateFn)
		ActivateFn := () => ActivateLayer(Owner)
	if !IsObject(DisableFn)
		DisableFn := () => DisableLayer(Owner)
	if !IsObject(IsSuspendedFn)
		IsSuspendedFn := _TapHoldLayerIsSuspended

	_TapHoldClaimPress(KeyId)
	try {
		StartedAt := TickNowFn.Call()
		if !TapHoldOwnerCurrent(Owner) || A_IsSuspended
			return Map("activated", false, "tap", false, "elapsed_ms", 0)
		if !ActivateFn.Call()
			return Map("activated", false, "tap", false, "elapsed_ms", 0)

		if !TapHoldOwnerCurrent(Owner)
			return Map("activated", false, "tap", false, "elapsed_ms", 0)
		Released := false, ReleaseProved := false
		try {
			loop {
				if !TapHoldOwnerCurrent(Owner) || IsSuspendedFn.Call()
					break
				if WaitReleaseFn.Call(KeyName, STUCK_MODIFIER_RELEASE_TIMEOUT_SEC) {
					Released := true
					break
				}
				if !TapHoldOwnerCurrent(Owner) || IsSuspendedFn.Call()
					break
				if !KeyIsDownFn.Call(KeyName) {
					Released := true
					break
				}
			}
		} finally {
			if TapHoldOwnerCurrent(Owner) {
				Disabled := DisableFn.Call()
				ReleaseProved := !DefaultDisable || ((Disabled is Integer) && Disabled == 1)
			}
		}

		ElapsedMs := TickElapsed(StartedAt, TickNowFn.Call())
		Suspended := IsSuspendedFn.Call()
		; A release sooner than the shared tap minimum is a key bounce, as for a key
		; held as a modifier: owned here, no key held as the layer can miss it.
		Tap := Released and ReleaseProved and !Suspended and !A_IsSuspended
			and TapHoldOwnerCurrent(Owner) and ElapsedMs >= TapMinDurationMs()
			and ElapsedMs <= TapThresholdSec * 1000
		if (Tap && IsObject(CancelTapFn)) {
			GuardMs := TapThresholdSec * 1100
			if (GuardMs < 250)
				GuardMs := 250
			Tap := CancelTapFn.Call(KeyId, GuardMs) == ""
		}
		return Map(
			"activated", true,
			"tap", Tap,
			"elapsed_ms", ElapsedMs)
	} finally {
		_TapHoldEndPressClaim(KeyId)
	}
}

ResetNumberOfRepetitions() {
	SetNumberOfRepetitions(1)
}

SetNumberOfRepetitions(NewNumber) {
	global NumberOfRepetitions := NewNumber
}

; Wrapper used by nav_layer.ahk hotkeys to read the repetition counter without
; coupling hotkey code to the global variable name directly.
AppState_GetNumberOfRepetitions() {
	global NumberOfRepetitions
	return NumberOfRepetitions
}

; Wrapper used by layout.ahk / nav_layer_helpers to update the repetition
; counter through a single named write path.
AppState_SetNumberOfRepetitions(N) {
	global NumberOfRepetitions := N
}

; Every nav-layer key routes through here, and almost every payload moves the
; caret or deletes text. The send is a SendInput at SendLevel 0, which the
; prefix watcher's InputHook filters out by design (``I1``), so none of the
; eight physical reset sites ever see it: without the declaration below the
; hotstring engine still believed the caret sat where the user stopped typing,
; and the next expansion backspaced over text at the NEW position.
;
; Every layer hotkey carries *, so it maps its key under a held modifier as the
; Linux engine does, and the held modifiers combine with the action: Shift held
; and the layer's Left select. A plain Send would lift them, hence {Blind}; with
; nothing held the payload stays bare, the exact shape the buffers track.
ActionLayer(action) {
	Payload := TapHoldAnyModifierHeld() ? "{Blind}" . action : action
	; The adapter's key-press path owns declaration + SendInput as one Critical
	; transaction, then performs tooltip effects and error logging after release.
	_TextSenderSendBatch(Payload, "key press")
	ResetNumberOfRepetitions()
}
