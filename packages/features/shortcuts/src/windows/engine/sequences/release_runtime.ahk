; shortcuts/engine/sequences/release_runtime.ahk

; ==============================================================================
; MODULE: Two Modifiers Released Together (Windows)
; DESCRIPTION:
; The Windows side of the release shortcuts (ADR 013): turns what the modifier
; watcher of runtime.ahk and the mouse dispatcher see into the recognizer's
; events, runs the bound action, keeps the system's own layout switch from
; running with it, and tells the tap-holds which press is no tap.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\release_chord.ahk
#Include %A_LineFile%\..\layout_switch.ahk

; The physical id of every modifier key, for the ones released together: AltGr
; included, since a chord held under it is another one.
global SHORTCUT_SEQUENCES_PHYSICAL_IDS := Map("LShift", "left_shift", "RShift", "right_shift",
	"LControl", "left_ctrl", "RControl", "right_ctrl", "LAlt", "left_alt", "RAlt", "alt_gr",
	"LWin", "win", "RWin", "right_win")
; The name of each key a release names, as the physical key state reads it.
global SHORTCUT_SEQUENCES_RELEASE_KEY_NAMES := Map("left_shift", "LShift", "right_shift", "RShift", "left_ctrl", "LCtrl")





; =============================================
; =============================================
; ======= 1/ Watching the two modifiers =======
; =============================================
; =============================================

; A click or the wheel under a held modifier is a chord with it, never its tap.
; The dispatcher keeps one subscription for the driver's life.
_ShortcutSequencesWatchPointer() {
	static Subscribed := false
	if Subscribed
		return
	Subscribed := true
	for Event in [HookDispatcherConst.EVT_MS_LDOWN, HookDispatcherConst.EVT_MS_RDOWN, HookDispatcherConst.EVT_MS_MDOWN,
			HookDispatcherConst.EVT_MS_X1DOWN, HookDispatcherConst.EVT_MS_X2DOWN, HookDispatcherConst.EVT_MS_WUP,
			HookDispatcherConst.EVT_MS_WDN]
		HookDispatcher.Register(Event, _ShortcutSequencesOnPointer, "ShortcutSequences")
}

_ShortcutSequencesOnPointer(*) {
	global SHORTCUT_SEQUENCES_RUNTIME
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	if Runtime == ""
		return
	Runtime["modifier_clean"] := false
	Runtime["chord"].Spoil()
}

; The physical id of a watched modifier, "" for any other key. AltGr's fake left
; Ctrl carries the 0x200 flag in its scan code: AltGr is that press.
_ShortcutSequencesPhysicalId(Name, SC) {
	global SHORTCUT_SEQUENCES_PHYSICAL_IDS
	return (SC & 0x200) && Name == "LControl" ? "" : SHORTCUT_SEQUENCES_PHYSICAL_IDS.Get(Name, "")
}

; One edge of a physical modifier: two bound ones let go together run their action.
_ShortcutSequencesModifierEdge(Runtime, Id, IsDown) {
	Chord := Runtime["chord"]
	if IsDown {
		; An auto-repeat of a held key is no second press.
		if Chord.DownAt.Has(Id)
			return
		Chord.Down(Id, A_TickCount)
		_ShortcutSequencesKeepLayout(Runtime)
		return
	}
	Pair := Chord.Up(Id, A_TickCount)
	if Pair == "" || Runtime["engine"].Waiting()
		return
	Binding := Runtime["engine"].ReleaseBinding(Pair, _ShortcutSequencesApp())
	if Binding == ""
		return
	_ShortcutSequencesApply(Runtime, Runtime["engine"].Interrupt())
	_ShortcutSequencesApply(Runtime, Map("fire", Binding))
}

; Windows switches the keyboard layout when its Ctrl+Shift goes up with no key in
; between. While that hotkey and a bound pair are both on these keys, a key that
; does nothing goes down under them, so the chord runs its action only.
_ShortcutSequencesKeepLayout(Runtime) {
	Held := Runtime["chord"].DownAt
	for Pair in Runtime["engine"].ReleasePairs() {
		if Held.Has(Pair[1]) && Held.Has(Pair[2]) && LayoutSwitchUsesPair(Runtime["layout_switch"], Pair) {
			TextSendMenuMask()
			return
		}
	}
}

/**
 * Whether a tap-hold key is pressed under the one it is bound with: letting both
 * go runs that shortcut, never the key's own tap.
 * @param {String} KeyId "left_ctrl", "left_shift" or "right_shift".
 * @param {Func} IsUp Test seam: whether a key is up, by its name.
 * @returns {Boolean}
 */
ShortcutSequencesUnderPartner(KeyId, IsUp := 0) {
	global SHORTCUT_SEQUENCES_RUNTIME, SHORTCUT_SEQUENCES_RELEASE_KEY_NAMES
	if !IsSet(SHORTCUT_SEQUENCES_RUNTIME) || SHORTCUT_SEQUENCES_RUNTIME == ""
		return false
	if !IsObject(IsUp)
		IsUp := KS_IsUp
	for Pair in SHORTCUT_SEQUENCES_RUNTIME["engine"].ReleasePairs() {
		for Index, Key in Pair {
			if Key == KeyId && !IsUp.Call(SHORTCUT_SEQUENCES_RELEASE_KEY_NAMES[Pair[3 - Index]])
				return true
		}
	}
	return false
}
