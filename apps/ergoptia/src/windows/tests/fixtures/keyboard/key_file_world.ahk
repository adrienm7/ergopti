; tests/fixtures/keyboard/key_file_world.ahk

; ==============================================================================
; MODULE: What Surrounds A Key File
; DESCRIPTION:
; The recorders a key file runs against in the child script of
; unit/keyboard/engine/keys/key_file_support.ahk. Each case resets them, presses
; keys, and writes on one line what the key asked for, in order.
;
; SETUP (« name=value » joined by « ; »):
;   tap.<key>, mod.<key>, layer.<key>, ms.<key>  the key's settings (200 ms by default)
;   on=layer,kana        the layer is on; a Kana AltGr is held
;   on=critical          the press comes in a thread that cannot be interrupted
;   owned=<key>,…        keys whose press an owner holds
;   down=<name>:<n>,…    keys held, for the first n questions when n is given
;   tap=0                the owner answers a hold; early=1 it typed the tap itself
;   elapsed=<ms>         how long the press lasted (100 by default)
;   prior=0              another key came in between
;   timeout=<name>,…     waits for these releases end without one
;   deny=<call>,…        calls that answer false
;   at=<call>#<n>><what> on the nth such call: retire (cleanup), suspend, or press <hotkey>;
;                        « owner » is the capture of an owner, which leaves no trace
;
; PRESSES (joined by « , »): « ^SC00F », « SC00F up », « SC01D & SC138 ».
;
; TRACE: the calls, joined by spaces; « ~ » when the key also reaches the system;
; « native » when no hotkey takes the key, « nothing » when one takes it and sends nothing;
; « critical_changed » when it leaves the thread more or less interruptible than it was.
; ==============================================================================

#Requires AutoHotkey v2.0

global TapHold := Map(), LayerEnabled := false, _TH_SyntheticEpoch := 0
global STUCK_MODIFIER_RELEASE_TIMEOUT_SEC := 9
global KEY_REPEAT_INITIAL_DELAY_MS := 400, KEY_REPEAT_INTERVAL_MS := 30
global KeyWorld := 0, KeyFileVariants := []

KeyFileAlways(*) => true
KeyFileVariant(Name, Criterion, Handler) => KeyFileVariants.Push({Name: Name, Criterion: Criterion, Handler: Handler})
KeyFileRemap(Key) => KeyNote("remap(" . Key . ")")

; Stands for platform/input/created_hotkeys.ahk: lists what the file creates.
class CreatedHotkeys {
	__New(Criterion := KeyFileAlways, Level := 0) {
		this.Criterion := Criterion
	}
	Create(Name, Handler) => KeyFileVariant(Name, this.Criterion, Handler)
}

KeyFilePlay(File) {
	Text := ""
	Loop Parse, RTrim(FileRead(File, "UTF-8"), "`n"), "`n" {
		Fields := StrSplit(A_LoopField, "`t")
		KeyWorldReset(Fields[1])
		for Pressed in StrSplit(Fields[2], ",") {
			try KeyPress(Pressed)
			catch Error as Err
				KeyTrace("error:" . Err.Message)
		}
		Suspend(false)
		Text .= RTrim(KeyWorld.Trace) . "`n"
	}
	FileAppend(Text, "*", "UTF-8-RAW")
	ExitApp(0)
}

KeyWorldReset(Setup) {
	global KeyWorld, TapHold, LayerEnabled, _TH_SyntheticEpoch
	KeyWorld := {Trace: "", Calls: Map(), Settings: Map(), Lists: Map(), At: []}
	Loop Parse, Setup, ";" {
		if (A_LoopField == "")
			continue
		Equals := InStr(A_LoopField, "=")
		Name := SubStr(A_LoopField, 1, Equals - 1), Value := SubStr(A_LoopField, Equals + 1)
		if (Name == "at")
			KeyWorld.At.Push(Value)
		KeyWorld.Settings[Name] := Value
		KeyWorld.Lists[Name] := Map()
		for Entry in StrSplit(Value, ",") {
			Parts := StrSplit(Entry, ":")
			KeyWorld.Lists[Name][Parts[1]] := Parts.Length > 1 ? Integer(Parts[2]) : 1000
		}
	}
	TapHold := KeyWorld.Settings
	LayerEnabled := KeyListed("on", "layer")
	_TH_SyntheticEpoch := 0
}

KeyListed(Name, Entry) => KeyWorld.Lists.Has(Name) && KeyWorld.Lists[Name].Has(Entry)
KeySetting(Name, Default) => KeyWorld.Settings.Get(Name, Default)
KeyTrace(Text) => KeyWorld.Trace .= Text . " "

; Counts a call and does what the case planned for it; answers whether it is allowed.
KeyMeet(Call) {
	global _TH_SyntheticEpoch
	KeyWorld.Calls[Call] := KeyWorld.Calls.Get(Call, 0) + 1
	for Plan in KeyWorld.At {
		Parts := StrSplit(Plan, ">", , 2)
		if (Parts[1] != Call . "#" . KeyWorld.Calls[Call])
			continue
		if (Parts[2] == "retire")
			_TH_SyntheticEpoch += 1
		else if (Parts[2] == "suspend")
			Suspend(true)
		else if (SubStr(Parts[2], 1, 6) == "press ")
			KeyPress(SubStr(Parts[2], 7))
		else
			throw Error("unknown plan " . Plan)
	}
	return !KeyListed("deny", RegExReplace(Call, "\(.*"))
}
KeyNote(Call) {
	KeyTrace(Call)
	return KeyMeet(Call)
}

; Fires the variant AutoHotkey fires: an exact chord before a wildcard, then the
; earliest created whose criterion holds.
KeyPress(Pressed) {
	Bare := RegExReplace(Pressed, "^[\^!+#]+")
	for Wanted in [Pressed, "*" . Bare]
		for Variant in KeyFileVariants {
			if (StrReplace(StrReplace(Variant.Name, "~"), "$") != Wanted || !Variant.Criterion.Call(Variant.Name))
				continue
			if InStr(Variant.Name, "~")
				KeyTrace(InStr(Variant.Name, "&") ? RegExReplace(Variant.Name, "[A-Za-z0-9 ]") : "~")
			Before := KeyWorld.Trace, WasCritical := Critical(KeyListed("on", "critical") ? "On" : "Off")
			try {
				Variant.Handler.Call(Variant.Name)
				if (KeyWorld.Trace == Before)
					KeyTrace("nothing")
				if (!A_IsCritical == KeyListed("on", "critical"))
					KeyTrace("critical_changed")
			} finally Critical(WasCritical)
			return
		}
	KeyTrace("native")
}

; The key's settings.

KeyKnown(KeyId) {
	static Names := ",caps_lock,left_shift,left_ctrl,left_alt,space,alt_gr,right_ctrl,right_shift,tab,enter,backspace,escape,delete,win,copilot,context_menu,"
	if (KeyId == "" || !InStr(Names, "," . KeyId . ","))
		throw Error("unknown key <" . KeyId . ">")
	return KeyId
}
TapHoldTapAction(Config, KeyId) => Config.Get("tap." . KeyKnown(KeyId), "")
TapHoldHoldModifier(Config, KeyId) => Config.Get("mod." . KeyKnown(KeyId), "")
TapHoldHoldLayer(Config, KeyId) => Config.Get("layer." . KeyKnown(KeyId), "")
TapHoldDuration(Config, KeyId) => Config.Get("ms." . KeyKnown(KeyId), 200) / 1000
TapHoldIsActive(Config, KeyId) => TapHoldTapAction(Config, KeyId) . TapHoldHoldModifier(Config, KeyId) . TapHoldHoldLayer(Config, KeyId) != ""
TapHoldTapMaxMs(KeyId, DurationSec) => Round(DurationSec * 1000) + (KeyKnown(KeyId) == "" ? 0 : 0)
TapMinDurationMs() => 40
; A modifier key held as its own modifier is that key; any other gives the left one.
ResolveHoldModifierKey(Modifier, KeyId) {
	KeyKnown(KeyId)
	if (Modifier == "")
		return ""
	if (KeyId == "right_shift" && Modifier == "shift")
		return "RShift"
	if (KeyId == "right_ctrl" && Modifier == "ctrl")
		return "RCtrl"
	return Map("ctrl", "LCtrl", "shift", "LShift", "alt", "LAlt", "alt_gr", IsSet(KS_AltGrKeyName) ? KS_AltGrKeyName() : "RAlt", "win", "LWin")[Modifier]
}

; The owners of a press.

KeyResult(KeyId) => Map("activated", true, "released", true, "tap", KeySetting("tap", "1") == "1",
	"elapsed_ms", Integer(KeySetting("elapsed", "100")))
KeyOwnerCall(Kind, Fields*) {
	Text := ""
	for Field in Fields
		Text .= (Text == "" ? "" : ",") . Field
	KeyNote(Kind . "(" . Text . ")")
}
TapHoldOwnImmediateModifier(KeyId, KeyName, ModKey, Sec, Wait := 0, Down := 0, Tick := 0, Press := 0, Release := 0, Cancel := 0, Passthrough := false, Suspended := 0, Owner := 0) {
	KeyOwnerCall("hold", KeyKnown(KeyId), KeyName, ModKey, Round(Sec * 1000) . (Passthrough ? ",through" . (Passthrough is String ? ":" . Passthrough : "") : ""))
	return KeyResult(KeyId)
}
TapHoldOwnImmediateLayer(KeyId, KeyName, Sec, Seams*) {
	KeyOwnerCall("layer", KeyKnown(KeyId), KeyName, Round(Sec * 1000))
	return KeyResult(KeyId)
}
KeyRollResult(KeyId, TapFn) {
	if (KeySetting("early", "0") != "1")
		return KeyResult(KeyId)
	KeyTrace("early:")
	TapFn.Call()
	return Map("activated", false, "released", true, "tap", false, "elapsed_ms", 100, "decision", "tap")
}
TapHoldOwnHoldModifier(KeyId, KeyName, ModKey, Sec, TapFn) {
	KeyOwnerCall("roll_hold", KeyKnown(KeyId), KeyName, ModKey, Round(Sec * 1000))
	return KeyRollResult(KeyId, TapFn)
}
TapHoldOwnHoldLayer(KeyId, KeyName, Sec, TapFn) {
	KeyOwnerCall("roll_layer", KeyKnown(KeyId), KeyName, Round(Sec * 1000))
	return KeyRollResult(KeyId, TapFn)
}
TapHoldPressIsOwned(KeyId) => KeyListed("owned", KeyKnown(KeyId))
_TapHoldClaimPress(KeyId) => KeyNote("claim(" . KeyKnown(KeyId) . ")")
_TapHoldEndPressClaim(KeyId) => KeyNote("unclaim(" . KeyKnown(KeyId) . ")")
TapHoldNewOwner() {
	Owner := {Epoch: _TH_SyntheticEpoch}
	KeyMeet("owner")
	return Owner
}
TapHoldOwnerCurrent(Owner) => Owner.Epoch == _TH_SyntheticEpoch
TapHoldPriorKeyIsSelf(KeyId) => KeyMeet("prior(" . KeyKnown(KeyId) . ")") && KeySetting("prior", "1") == "1"
TapHoldKanaAltGrHeld() => KeyListed("on", "kana")

; What a key sends.

TapHoldDispatchTap(KeyId, TapFn, Proven := false) {
	if !KeyNote("tap(" . KeyKnown(KeyId) . ")")
		return false
	Result := TapFn.Call()
	if (Result is Integer && !Result) ; a callback with no verdict answers ""
		KeyTrace("untapped")
	return Result
}
_TapHoldFireAction(KeyId) => TapHoldDispatchTap(KeyId, _TapHoldInvokeConfiguredAction.Bind(KeyId))
_TapHoldInvokeConfiguredAction(KeyId) => KeyNote("action:" . TapHoldTapAction(TapHold, KeyId))
TapHoldEmitKeyTap(Key, Mods := []) => KeyNote("tapkey(" . Key . ")")
TextPressKey(Key, Mods := "") {
	Names := ""
	for Name in Mods is Array ? Mods : [Mods]
		Names .= (Names == "" ? "" : " ") . Name
	return KeyNote("press(" . Key . (Names == "" ? "" : "," . Names) . ")")
}
TextSendMenuMask() => KeyNote("mask")
UpdateLastSentCharacter(Character) => KeyNote("last(" . Character . ")")
TapHoldReleasePhysicalKey(Key) => KeyNote("lift(" . Key . ")")
TapHoldSyntheticKeyDown(Key, Owner) => KeyNote("down(" . Key . ")") && TapHoldOwnerCurrent(Owner)
TapHoldSyntheticKeyUp(Key, Owner) => KeyNote("up(" . Key . ")")
_TapHoldReleaseOwnedModifier(Key, Owner) => KeyNote("release(" . Key . ")") && TapHoldOwnerCurrent(Owner)
_LAltBackspaceTap() => KeyNote("thumb_backspace")
BackSpaceLogic(Epoch) => KeyNote("backspace_logic") && KeyListed("on", "chord")
OneShotShift() => KeyNote("one_shot")
OneShotShiftFix() => KeyNote("one_shot_off")
AltTabMonitor() => KeyNote("alt_tab")
ToggleCapsLock() => KeyNote("caps_lock")

; The keyboard and the clock.

KS_IsDown(Name) {
	KeyMeet("is_down(" . Name . ")")
	return KeyListed("down", Name) && KeyWorld.Lists["down"][Name] >= KeyWorld.Calls["is_down(" . Name . ")"]
}
KS_IsUp(Name) => !KS_IsDown(Name)
KS_WaitReleased(Name, Sec := 0) {
	KeyNote("wait(" . Name . "," . Round(Sec * 1000) . ")")
	return !KeyListed("timeout", Name)
}
Sleep(Ms) => KeyNote("sleep(" . Ms . ")")
TickElapsed(Before, After := 0) => Integer(KeySetting("elapsed", "100"))
ShortcutSequencesUnderPartner(KeyId) => KeyMeet("partner(" . KeyKnown(KeyId) . ")") && KeyListed("partner", KeyId)

; The log: errors only, since they are what a user can report.

LoggerIsDebugEnabled() => KeyListed("on", "debug")
; A line with values is prepared on the key's own thread, so none is when debug is off.
LoggerDebug(Tag, Message, Args*) {
	if LoggerIsDebugEnabled()
		KeyTrace("debug[" . Format(Message, Args*) . "]")
	else if (Args.Length > 0)
		KeyTrace("needless_debug")
}
LoggerError(Tag, Message, Args*) => KeyTrace("logged_error")
LoggerWarn(Tag, Message, Args*) => KeyTrace("logged_warning")
