; shortcuts/engine/sequences/runtime.ahk

; ==============================================================================
; MODULE: Double-Tap and Chord-Sequence Shortcuts (Windows)
; DESCRIPTION:
; The Windows runtime of the sequence engine (ADR 013): reads the bindings of
; config.toml [shortcuts.sequences], registers a hotkey for each first chord,
; watches lone modifier taps when a binding starts with one, captures the next
; keys while a sequence waits, and turns the engine's decisions into actions,
; replays, the which-key tooltip and the unknown-continuation notice.
;
; FEATURES & RATIONALE:
; 1. No cost for ordinary keys: only the first chords are hotkeys. The
;    capture InputHook exists only while a sequence waits, and the modifier
;    watcher only when a binding starts with a lone modifier.
; 2. A double tap that keeps its first press re-sends the chord from its
;    hotkey: a hook hotkey never sees the script's own Send, so the chord
;    reaches the application once.
; 3. A modifier whose tap-hold types something (TapHoldTapAction) is never a
;    lone tap, and Right Alt, AltGr on most layouts, is never Alt.
; 4. Every callback checks A_IsSuspended: Suspend() disarms the hotkeys only. A
;    sequence that waits when the pause comes ends at the first callback, so the
;    capture never keeps the keyboard of a paused driver.
; 5. Explicit lifecycle: start once, reload after a configuration change, stop
;    at exit; a second start is refused.
; ==============================================================================

#Include %A_LineFile%\..\engine.ahk
#Include %A_LineFile%\..\release_runtime.ahk
#Include %A_LineFile%\..\listing.ahk

global SHORTCUT_SEQUENCES_RUNTIME := ""

; The roles a physical modifier taps alone, by key name. Right Alt is absent.
global SHORTCUT_SEQUENCES_MODIFIER_ROLES := Map("LShift", "shift", "RShift", "shift", "LControl", "primary",
	"RControl", "primary", "LAlt", "alt", "LWin", "meta", "RWin", "meta")
; The tap-hold key of each modifier (common/tap_hold/data/defaults.toml, ahk column).
global SHORTCUT_SEQUENCES_TAP_HOLD_IDS := Map("LShift", "left_shift", "RShift", "right_shift",
	"LControl", "left_ctrl", "RControl", "right_ctrl", "LAlt", "left_alt", "LWin", "win")





; =====================================
; =====================================
; ======= 1/ Configuration ============
; =====================================
; =====================================

/**
 * Reads the bindings: the user's own, then the triggers the manifest binds out
 * of the box and the user's table does not name, so a conflict refuses the
 * default and never the user's choice. Port of config.lua bindings().
 * @param {Map} Cache The parsed config.toml.
 * @param {Array} Rows The manifest rows { id, default }; the manifest's own when absent.
 * @returns {Array} Maps { trigger, action, swallow?, scope?, apps?, shipped? }.
 */
ShortcutSequencesReadBindings(Cache, Rows := 0) {
	if !(Rows is Array)
		Rows := ManifestFeaturesForSection(ConfigKey.SHORTCUTS_SEQUENCES)
	Raw := (Cache is Map) ? Cache.Get(ConfigKey.SHORTCUTS_SEQUENCES, "") : ""
	if !(Raw is Map)
		Raw := Map()
	Bindings := []
	for Trigger, Value in Raw {
		if (Value is String) && SubStr(Trim(Value), 1, 1) == "{"
			Value := TOML_ParseInlineTable(Trim(Value), TomlCoerceValueExt)
		if Value is Map {
			Binding := Map("trigger", Trigger, "action", Value.Get("action", ""), "swallow", Value.Get("swallow", false) == true)
			if Value.Has("scope") {
				Binding["scope"] := Value["scope"]
				Binding["apps"] := Value.Get("apps", [])
			}
		} else {
			Binding := Map("trigger", Trigger, "action", Value is String ? Value : "")
		}
		if Binding["action"] != ShortcutSequencesData().NoAction
			Bindings.Push(Binding)
	}
	for Row in Rows {
		if !Raw.Has(Row["id"]) && Row["default"] != ShortcutSequencesData().NoAction
			Bindings.Push(Map("trigger", Row["id"], "action", Row["default"], "shipped", true))
	}
	return Bindings
}

; The engine options read from the configuration cache, each absent value from its source.
_ShortcutSequencesOptions(Cache) {
	Bindings := ShortcutSequencesReadBindings(Cache)
	Groups := Map()
	if (Cache is Map) && Cache.Has(ConfigKey.SHORTCUTS_SEQUENCE_GROUPS) && (Cache[ConfigKey.SHORTCUTS_SEQUENCE_GROUPS] is Map) {
		for Prefix, Label in Cache[ConfigKey.SHORTCUTS_SEQUENCE_GROUPS] {
			if (Label is String) && Label != ""
				Groups[Prefix] := Label
		}
	}
	Setting(Key, Leaf) {
		Value := IniCacheGet(Cache, ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS, Leaf)
		return Value == "_" ? ManifestDefaultFor(Key) : Value
	}
	; The timing registry's [shortcut_sequences] key is the setting's leaf.
	Defaults := Map(
		ConfigLeaf.DOUBLE_TAP_WINDOW_MS, TimingsGet("shortcut_sequences", "double_tap_window_ms"), ; config-key-literal-ok: a timing registry key
		ConfigLeaf.NEXT_KEY_TIMEOUT_MS, TimingsGet("shortcut_sequences", "next_key_timeout_ms"), ; config-key-literal-ok: a timing registry key
		ConfigLeaf.HINT_DELAY_MS, TimingsGet("shortcut_sequences", "hint_delay_ms")) ; config-key-literal-ok: a timing registry key
	Timing(Leaf) {
		Value := IniCacheGet(Cache, ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS, Leaf)
		if Value == "_"
			return Defaults[Leaf]
		if !(Value is Integer) || Value < 0
			throw ValueError("shortcut sequences: " . Leaf . " must be a whole number of milliseconds, got " . String(Value), -1)
		return Value
	}
	Slots := []
	if IsSet(KeyboardShortcutAssignments) {
		for Slot, Action in KeyboardShortcutAssignments {
			if Action != "none" && Action != ""
				Slots.Push(Slot)
		}
	}
	Lone := TapHoldLoneTapMaxMs()
	return Map(
		"bindings", Bindings,
		"groups", Groups,
		"slots", Slots,
		"driver", "windows",
		"leader", Setting(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_LEADER, ConfigLeaf.LEADER),
		"unknown", Setting(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_UNKNOWN_CONTINUATION, ConfigLeaf.UNKNOWN_CONTINUATION),
		"hints_on", Setting(ConfigKey.SHORTCUTS_SEQUENCE_SETTINGS_SHOW_HINTS, ConfigLeaf.SHOW_HINTS) == true,
		"double_window_ms", Timing(ConfigLeaf.DOUBLE_TAP_WINDOW_MS),
		"step_wait_ms", Timing(ConfigLeaf.NEXT_KEY_TIMEOUT_MS),
		"hint_wait_ms", Timing(ConfigLeaf.HINT_DELAY_MS),
		; A strict tap-hold (0) still lets a modifier tap alone for the hold delay.
		"modifier_tap_max_ms", Lone > 0 ? Lone : TimingsGet("tap_hold", "default_activation_ms"))
}





; ==================================
; ==================================
; ======= 2/ Display ===============
; ==================================
; ==================================

; The visible name of a step's key.
_ShortcutSequencesKeyLabel(Key) {
	Signs := ShortcutSequencesData().KeySigns
	if Signs.Has(Key)
		return Signs[Key]
	if StrLen(Key) == 1
		return StrUpper(Key)
	return KeyNameLabel(Key)
}

; Names one step with the Windows modifier names (« Ctrl + K »). Port of display.lua.
ShortcutSequencesStepLabel(Step, Leader := "") {
	Data := ShortcutSequencesData()
	if Step == Data.LeaderToken
		return Leader != "" ? ShortcutSequencesStepLabel(Leader) : t("shortcut_sequences.leader_unset")
	if Step == Data.CancelKey
		return KeyNameLabel("escape")
	Part := ShortcutSequenceParseStep(Step)
	if Part.Has("refusal")
		throw ValueError("sequence display: " . Part["refusal"], -1)
	if Part["kind"] == "key"
		return _ShortcutSequencesKeyLabel(Part["key"])
	Native := SlotRoleNative(Part["kind"] == "slot" ? Step : Step . "_a")
	if !Native.Has("modifiers")
		throw ValueError("sequence display: " . Step . " has no Windows keys", -1)
	Modifiers := KeyNameModifiersLabel(Native["modifiers"])
	return Part["kind"] == "modifier" ? Modifiers : Modifiers . " + " . _ShortcutSequencesKeyLabel(Part["key"])
}

; Names the steps typed so far.
ShortcutSequencesPathLabel(Steps, Leader := "") {
	Text := ""
	for Index, Step in Steps
		Text .= (Index > 1 ? ", " : "") . ShortcutSequencesStepLabel(Step, Leader)
	return Text
}

; Fills the named placeholders of a translated text.
_ShortcutSequencesFill(Text, Values) {
	for Name, Value in Values
		Text := StrReplace(Text, "{" . Name . "}", Value)
	if RegExMatch(Text, "\{[a-z_]+\}")
		throw ValueError("sequence display: an unfilled placeholder", -1, Text)
	return Text
}





; ==================================
; ==================================
; ======= 3/ Runtime ===============
; ==================================
; ==================================

/**
 * Starts the runtime from the configuration cache.
 * @param {Map} Cache The parsed config.toml (_IniCache).
 */
ShortcutSequencesStart(Cache) {
	global SHORTCUT_SEQUENCES_RUNTIME
	if SHORTCUT_SEQUENCES_RUNTIME != ""
		throw Error("shortcut sequences: start called twice", -1)
	Options := _ShortcutSequencesOptions(Cache)
	; While the Shortcuts category is off the engine holds no binding: no hotkey, no
	; watcher and no pair for the tap-holds.
	On := IsCategoryGated("Shortcuts")
	Bound := Options.Clone()
	if !On
		Bound["bindings"] := []
	Engine := ShortcutSequenceEngine(Bound)
	for Problem in Engine.Problems()
		LoggerWarn("Shortcuts", "Shortcut sequence {1} not bound: {2} {3}.", Problem["trigger"], Problem["kind"], Problem["other"])
	Runtime := Map("engine", Engine, "options", Options, "on", On, "handles", [], "generation", _ShortcutSequencesNextGeneration(), "capture", "",
		"watcher", "", "hints_shown", false, "modifier_down", "", "modifier_at", 0, "modifier_clean", false,
		"held", Map(), "held_steps", Map(),
		"chord", ReleaseChord(Engine.ReleasePairs(), Options["modifier_tap_max_ms"]),
		"layout_switch", LayoutSwitchHotkey())
	SHORTCUT_SEQUENCES_RUNTIME := Runtime
	Roles := Engine.ReleasePairs().Length > 0
	for Entry in Engine.FirstSteps() {
		Part := ShortcutSequenceParseStep(Entry["step"])
		if Part["kind"] == "modifier" {
			Roles := true
			continue
		}
		Chord := _KeyboardSlotChord(Entry["step"])
		Handle := Chord != "" ? HotkeyRegistrarBind(Chord, _ShortcutSequencesOnChord.Bind(Entry["step"])) : ""
		if Handle == ""
			LoggerError("Shortcuts", "Shortcut sequence step {1} could not be bound as a hotkey.", Entry["step"])
		else
			Runtime["handles"].Push(Handle)
	}
	; The watcher holds the keyboard hook, which only one driver may own.
	if Roles
		ReloadTakeOver_Own(_ShortcutSequencesOwnWatcher.Bind(Runtime))
	_ShortcutSequencesWatchPointer()
	LoggerInfo("Shortcuts", "Shortcut sequences started ({1} first step(s)).", Engine.FirstSteps().Length)
}

; The number of a new decision, never given twice: a timer the runtime before a reload
; armed still comes, and must not pass for one of the runtime that took its place.
_ShortcutSequencesNextGeneration() {
	static Last := 0
	return Last += 1
}

; Stops the runtime; start may run again.
ShortcutSequencesStop() {
	global SHORTCUT_SEQUENCES_RUNTIME
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	if Runtime == ""
		return
	Runtime["generation"] := _ShortcutSequencesNextGeneration()
	_ShortcutSequencesCancel(Runtime)
	if Runtime["watcher"] != "" {
		Runtime["watcher"].Stop()
		Runtime["watcher"] := ""
	}
	for Handle in Runtime["handles"]
		HotkeyRegistrarUnbind(Handle)
	SHORTCUT_SEQUENCES_RUNTIME := ""
	LoggerInfo("Shortcuts", "Shortcut sequences stopped.")
}

; Ends what waits without running or typing anything: no key is captured, no list shown.
_ShortcutSequencesCancel(Runtime) {
	Runtime["engine"].Cancel()
	_ShortcutSequencesStopCapture(Runtime)
	_ShortcutSequencesHideHints(Runtime)
}

; Rebuilds the runtime after a configuration change.
ShortcutSequencesReload(Cache) {
	ShortcutSequencesStop()
	ShortcutSequencesStart(Cache)
}

/**
 * Follows the Shortcuts category gate just published, live.
 * @returns {Boolean} False when the configuration could not be read; logged.
 */
ShortcutSequencesFollowCategory() {
	global ConfigurationFile
	try ShortcutSequencesReload(ParseConfigTomlFile(ConfigurationFile))
	catch as Err {
		LoggerError("Shortcuts", "The shortcut sequences could not follow the Shortcuts switch: {1}.", Err.Message)
		return false
	}
	return true
}

/**
 * Every double tap, sequence and release, refused ones included, for a window that
 * draws them. The configuration is read only while nothing runs.
 * @returns {Array} See ShortcutSequenceListing.
 */
ShortcutSequencesList() {
	global SHORTCUT_SEQUENCES_RUNTIME, ConfigurationFile
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	if Runtime == ""
		return ShortcutSequenceListing(_ShortcutSequencesOptions(ParseConfigTomlFile(ConfigurationFile)), false)
	return ShortcutSequenceListing(Runtime["options"], Runtime["on"] && !A_IsSuspended)
}

; The lowercased process name of the active window, "" when none.
_ShortcutSequencesApp() => StrLower(PLC_GetForegroundApp()["appId"])

; Presses a neutral slot through the text sender; false when it has no keystroke.
ShortcutSequencesPress(Step) {
	Native := SlotRoleNative(Step)
	if !Native.Has("modifiers")
		return false
	return TextPressKey(_ShortcutSequencesKeyName(Step), Native["modifiers"])
}

; Applies one decision; returns whether the key is swallowed.
_ShortcutSequencesApply(Runtime, Decision) {
	Engine := Runtime["engine"]
	if Decision.Get("replay", "") != "" {
		loop Decision.Get("replay_times", 1) {
			if ShortcutSequencesPress(Decision["replay"])
				continue
			LoggerError("Shortcuts", "Cannot replay {1}: no keystroke for it.", Decision["replay"])
			break
		}
	}
	if Engine.Waiting() {
		_ShortcutSequencesStartCapture(Runtime)
		if Runtime["hints_shown"]
			_ShortcutSequencesShowHints(Runtime)
	} else {
		_ShortcutSequencesStopCapture(Runtime)
		_ShortcutSequencesHideHints(Runtime)
	}
	if Decision.Has("fire") {
		Binding := Decision["fire"]
		LoggerDebug("Shortcuts", "Shortcut sequence fired its action {1}.", Binding["action"])
		TimerArmOneShotMs(_ShortcutSequencesRun.Bind(Binding["action"], "sequence__" . Binding["trigger"]), 1)
	}
	if Decision.Get("cancelled", "") == "unknown" && Runtime["options"]["unknown"] == "report"
		NotifierSend(_ShortcutSequencesFill(t("shortcut_sequences.unknown"),
			Map("keys", ShortcutSequencesPathLabel(Decision["unknown"], _ShortcutSequencesLeader(Runtime)))),
			Map("title", t("menu.shortcuts.sequences")))
	_ShortcutSequencesArm(Runtime)
	return Decision.Get("consume", false) == true
}

; Runs a sequence's action, which CapsWord hears of here: the sequence swallowed
; its keys.
_ShortcutSequencesRun(ActionId, BindingId) {
	CapsWordAutoOffRunAction(ActionId, () => GestureInvokeAction(ActionId, BindingId))
}

_ShortcutSequencesLeader(Runtime) => Runtime["options"]["leader"]

; Arms the engine's next deadline and the delayed which-key list.
_ShortcutSequencesArm(Runtime) {
	Runtime["generation"] := _ShortcutSequencesNextGeneration()
	Generation := Runtime["generation"]
	Deadline := Runtime["engine"].NextDeadline()
	if Deadline != ""
		TimerArmOneShotMs(_ShortcutSequencesOnTimer.Bind(Generation), Max(1, Deadline - A_TickCount + 1))
	if Runtime["engine"].Waiting() && Runtime["options"]["hints_on"] && !Runtime["hints_shown"]
		TimerArmOneShotMs(_ShortcutSequencesOnHintTimer.Bind(Generation), Max(1, Runtime["options"]["hint_wait_ms"]))
}

_ShortcutSequencesOnTimer(Generation) {
	global SHORTCUT_SEQUENCES_RUNTIME
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	if Runtime == "" || Runtime["generation"] != Generation
		return
	; This timer is the only one: a wait it left would last until a key after the resume.
	if A_IsSuspended {
		_ShortcutSequencesCancel(Runtime)
		return
	}
	_ShortcutSequencesApply(Runtime, Runtime["engine"].Tick(A_TickCount))
}

_ShortcutSequencesOnHintTimer(Generation) {
	global SHORTCUT_SEQUENCES_RUNTIME
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	if A_IsSuspended || Runtime == "" || Runtime["generation"] != Generation || !Runtime["engine"].Waiting()
		return
	_ShortcutSequencesShowHints(Runtime)
}

; Shows or refreshes the which-key list: the typed keys, then one line per continuation.
_ShortcutSequencesShowHints(Runtime) {
	Engine := Runtime["engine"]
	Entries := Engine.Hints(_ShortcutSequencesApp())
	if Entries.Length == 0
		return
	Leader := _ShortcutSequencesLeader(Runtime)
	Text := _ShortcutSequencesFill(t("shortcut_sequences.waiting"), Map("keys", ShortcutSequencesPathLabel(Engine.PathDisplay(), Leader)))
	for Entry in Entries {
		if Entry.Has("action")
			Label := GestureActionDisplayLabel(Entry["action"])
		else
			Label := Runtime["options"]["groups"].Get(Entry["prefix"], t("shortcut_sequences.group_unnamed"))
		Text .= "`n" . _ShortcutSequencesFill(t("shortcut_sequences.hint_line"),
			Map("key", ShortcutSequencesStepLabel(Entry["step"]), "label", Label))
	}
	Runtime["hints_shown"] := true
	TooltipShow(Text)
}

_ShortcutSequencesHideHints(Runtime) {
	if !Runtime["hints_shown"]
		return
	Runtime["hints_shown"] := false
	TooltipHide("shortcut_sequences")
}

; The name a slot's key is read and sent by.
_ShortcutSequencesKeyName(Step) {
	Native := SlotRoleNative(Step)
	if !Native.Has("key")
		return ""
	; A key named by its scan code is read by it: its sign depends on the layout.
	Key := Native["key"]
	return RegExMatch(Key, "^sc\d+$") ? Key : ShortcutSequencesData().KeySigns.Get(Key, Key)
}

; Polls a held first chord's key until it is up, only while it is held: the
; release a registrar hotkey does not report.
_ShortcutSequencesWatchRelease(Step, *) {
	global SHORTCUT_SEQUENCES_RUNTIME
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	if Runtime == "" || !Runtime["held_steps"].Has(Step)
		return
	Key := _ShortcutSequencesKeyName(Step)
	if Key == "" || KS_IsUp(Key) {
		Runtime["held_steps"].Delete(Step)
		return
	}
	TimerArmOneShotMs(_ShortcutSequencesWatchRelease.Bind(Step), TimingsGet("shortcut_sequences", "release_poll_ms"))
}

; A first chord's hotkey.
_ShortcutSequencesOnChord(Step, *) {
	global SHORTCUT_SEQUENCES_RUNTIME
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	if Runtime == "" || A_IsSuspended {
		ShortcutSequencesPress(Step)
		return
	}
	; A hotkey repeats while its chord is held: a press its key was not released
	; after is an auto-repeat, never the second tap of a double tap.
	IsRepeat := Runtime["held_steps"].Has(Step)
	if !IsRepeat {
		Runtime["held_steps"][Step] := true
		_ShortcutSequencesWatchRelease(Step, Runtime["generation"])
	}
	Consumed := _ShortcutSequencesApply(Runtime, Runtime["engine"].Press(Step, A_TickCount, _ShortcutSequencesApp(), IsRepeat))
	; The double tap that keeps its first press, or a scope that excludes this
	; application: the chord reaches the application once.
	if !Consumed
		ShortcutSequencesPress(Step)
}





; ========================================
; ========================================
; ======= 4/ Capture and lone taps =======
; ========================================
; ========================================

; The Windows modifier names of slot_roles.json held now, as the applications see
; them: a Ctrl held by a tap-hold counts. Right Alt is AltGr, never Alt.
_ShortcutSequencesHeldModifiers() {
	global _TextSenderKeyIsDown
	Mods := []
	if _TextSenderKeyIsDown.Call("Ctrl")
		Mods.Push("ctrl")
	if _TextSenderKeyIsDown.Call("LAlt")
		Mods.Push("alt")
	if _TextSenderKeyIsDown.Call("LWin") || _TextSenderKeyIsDown.Call("RWin")
		Mods.Push("win")
	if _TextSenderKeyIsDown.Call("Shift")
		Mods.Push("shift")
	return Mods
}

; The step key of a GetKeyName spelling, "" for a key no step carries.
_ShortcutSequencesKeyOfName(Name) {
	static Named := Map("space", true, "enter", true, "capslock", true, "escape", true)
	for Key, Sign in ShortcutSequencesData().KeySigns {
		if Sign == Name
			return Key
	}
	return Named.Has(Name) || StrLen(Name) == 1 ? Name : ""
}

; The step a key press is under the modifiers held now.
_ShortcutSequencesStepOf(VK, SC) {
	Key := _ShortcutSequencesKeyOfName(StrLower(GetKeyName(Format("vk{:x}sc{:x}", VK, SC))))
	if Key == "" || Key == "escape"
		return Key
	Mods := _ShortcutSequencesHeldModifiers()
	if Mods.Length == 0
		return Key
	Slot := SlotRoleFromNative(Mods, Key)
	return Slot is String ? Slot : ""
}

_ShortcutSequencesStartCapture(Runtime) {
	if Runtime["capture"] != ""
		return
	Capture := InputHook("L0 I")
	Capture.KeyOpt("{All}", "NS")
	Capture.KeyOpt("{LShift}{RShift}{LControl}{RControl}{LAlt}{RAlt}{LWin}{RWin}", "-S")
	Capture.OnKeyDown := _ShortcutSequencesOnCaptureDown
	Capture.OnKeyUp := _ShortcutSequencesOnCaptureUp
	Runtime["capture"] := Capture
	Runtime["held"] := Map()
	Capture.Start()
}

_ShortcutSequencesStopCapture(Runtime) {
	if Runtime["capture"] == ""
		return
	Capture := Runtime["capture"]
	Runtime["capture"] := ""
	Capture.Stop()
}

_ShortcutSequencesOnCaptureDown(Capture, VK, SC) {
	global SHORTCUT_SEQUENCES_RUNTIME, SHORTCUT_SEQUENCES_MODIFIER_ROLES, _TextSenderKeyIsDown
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	Name := GetKeyName(Format("vk{:x}sc{:x}", VK, SC))
	if SHORTCUT_SEQUENCES_MODIFIER_ROLES.Has(Name) || Name == "RAlt"
		return
	Code := Format("vk{:x}sc{:x}", VK, SC)
	if Runtime == "" || A_IsSuspended || Runtime["capture"] != Capture {
		TextPressKey(Code, _ShortcutSequencesHeldModifiers())
		if Runtime != "" && A_IsSuspended
			_ShortcutSequencesCancel(Runtime)
		return
	}
	IsRepeat := Runtime["held"].Has(Code)
	Runtime["held"][Code] := true
	Step := _ShortcutSequencesStepOf(VK, SC)
	; Alt pressed and released with its key swallowed would open the menu bar.
	if _TextSenderKeyIsDown.Call("LAlt")
		TextSendMenuMask()
	Consumed := Step != "" && _ShortcutSequencesApply(Runtime,
		Runtime["engine"].Press(Step, A_TickCount, _ShortcutSequencesApp(), IsRepeat))
	if !Consumed
		TextPressKey(Code, _ShortcutSequencesHeldModifiers())
}

_ShortcutSequencesOnCaptureUp(Capture, VK, SC) {
	global SHORTCUT_SEQUENCES_RUNTIME
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	if Runtime == ""
		return
	; The keys of the first chord come up with no press seen by the capture.
	Code := Format("vk{:x}sc{:x}", VK, SC)
	if Runtime["held"].Has(Code)
		Runtime["held"].Delete(Code)
}

; Starts the watcher of a runtime that still runs: a configuration read again
; before the take-over has replaced it, and the new runtime asks for its own.
_ShortcutSequencesOwnWatcher(Runtime, StartFn := _ShortcutSequencesStartWatcher) {
	global SHORTCUT_SEQUENCES_RUNTIME
	if SHORTCUT_SEQUENCES_RUNTIME == Runtime
		StartFn.Call(Runtime)
}

; Watches every key without blocking any, for lone modifier taps.
_ShortcutSequencesStartWatcher(Runtime) {
	Watcher := InputHook("L0 V I")
	Watcher.KeyOpt("{All}", "N")
	Watcher.OnKeyDown := _ShortcutSequencesOnWatchDown
	Watcher.OnKeyUp := _ShortcutSequencesOnWatchUp
	Runtime["watcher"] := Watcher
	Watcher.Start()
}

; A key seen while paused ends what was held: its release may be the one that
; goes by unwatched, as the pause shortcut's own modifier does.
_ShortcutSequencesForgetModifiers(Runtime) {
	Runtime["modifier_down"] := ""
	Runtime["modifier_clean"] := false
	Runtime["chord"].DownAt.Clear()
}

; A physical modifier with a tap-hold tap or a tap dance of its own is never a lone tap.
_ShortcutSequencesTapHoldTaps(Name) {
	global SHORTCUT_SEQUENCES_TAP_HOLD_IDS
	if !SHORTCUT_SEQUENCES_TAP_HOLD_IDS.Has(Name) || !IsSet(TapHold)
		return false
	KeyId := SHORTCUT_SEQUENCES_TAP_HOLD_IDS[Name]
	Tap := TapHoldTapAction(TapHold, KeyId)
	return (Tap != "" && Tap != "none") || TapDanceHas(TapHold, KeyId)
}

_ShortcutSequencesOnWatchDown(Watcher, VK, SC) {
	global SHORTCUT_SEQUENCES_RUNTIME, SHORTCUT_SEQUENCES_MODIFIER_ROLES
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	if Runtime == ""
		return
	if A_IsSuspended {
		_ShortcutSequencesForgetModifiers(Runtime)
		return
	}
	Name := GetKeyName(Format("vk{:x}sc{:x}", VK, SC))
	Id := _ShortcutSequencesPhysicalId(Name, SC)
	if Id != ""
		_ShortcutSequencesModifierEdge(Runtime, Id, true)
	else if !(SC & 0x200)
		Runtime["chord"].Spoil()
	; AltGr's fake left Ctrl carries the 0x200 flag in its scan code.
	if SHORTCUT_SEQUENCES_MODIFIER_ROLES.Has(Name) && !(SC & 0x200) {
		Runtime["modifier_clean"] := Runtime["modifier_down"] == ""
		Runtime["modifier_down"] := SHORTCUT_SEQUENCES_MODIFIER_ROLES[Name]
		Runtime["modifier_at"] := A_TickCount
		return
	}
	Runtime["modifier_clean"] := false
	if Runtime["capture"] == "" && Runtime["engine"].Counter.Id != ""
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Interrupt())
}

_ShortcutSequencesOnWatchUp(Watcher, VK, SC) {
	global SHORTCUT_SEQUENCES_RUNTIME, SHORTCUT_SEQUENCES_MODIFIER_ROLES
	Runtime := SHORTCUT_SEQUENCES_RUNTIME
	if Runtime == ""
		return
	if A_IsSuspended {
		_ShortcutSequencesForgetModifiers(Runtime)
		return
	}
	Name := GetKeyName(Format("vk{:x}sc{:x}", VK, SC))
	Id := _ShortcutSequencesPhysicalId(Name, SC)
	if Id != ""
		_ShortcutSequencesModifierEdge(Runtime, Id, false)
	if !SHORTCUT_SEQUENCES_MODIFIER_ROLES.Has(Name)
		return
	Role := SHORTCUT_SEQUENCES_MODIFIER_ROLES[Name]
	if Runtime["modifier_down"] != Role
		return
	Lone := Runtime["modifier_clean"] && A_TickCount - Runtime["modifier_at"] <= Runtime["options"]["modifier_tap_max_ms"]
	Runtime["modifier_down"] := ""
	Runtime["modifier_clean"] := false
	if !Lone
		return
	; A tap the tap-hold engine claims already did something: never a step, and
	; it ends a run of taps like any other key.
	if _ShortcutSequencesTapHoldTaps(Name) {
		if Runtime["engine"].Counter.Id != ""
			_ShortcutSequencesApply(Runtime, Runtime["engine"].Interrupt())
	} else
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press(Role, A_TickCount, _ShortcutSequencesApp()))
}
