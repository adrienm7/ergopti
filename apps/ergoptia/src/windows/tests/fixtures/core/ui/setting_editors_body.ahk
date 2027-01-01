; tests/fixtures/core/ui/setting_editors_body.ahk

; ==============================================================================
; MODULE: Setting Editors
; DESCRIPTION:
; Opens the small editors, saves what they give and flips the settings of the
; hotstring engine, over stand-ins of the windows, of the key capture, of the
; configuration and of the engine. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

Told(Value) {
	if Value is Func || Value is Dialog
		return Value is Dialog ? Value.name : "function"
	if !IsObject(Value)
		return Value is String ? "'" . Value . "'" : String(Value)
	Text := ""
	for Name, Item in (Value is Map || Value is Array ? Value : Value.OwnProps())
		Text .= (A_Index > 1 ? "," : "") . (Value is Array ? "" : Name . "=") . Told(Item)
	return (Value is Array ? "[" : "{") . Text . (Value is Array ? "]" : "}")
}
class Dialog {
	__New(Name, Owner := 0) => (this.name := Name, this.owner := Owner, this.events := Map(), this.children := [])
	Text := ""
	Add(Kind, Options, Text) => (Story.Say(this.name . ".add(" . Kind . "," . Options . "," . Text . ")"), Child := Dialog(Kind, this), Child.Text := Text, this.children.Push(Child), Child)
	OnEvent(Name, Handler) => this.events[Name] := Handler
	Show(Options) => Story.Ask("show", 1, Options)
	Destroy() => Story.Ask("destroy", 1, this.name)
}
global Opened := 0
Gui_Create(Options := "none", Name := "") {
	global Opened := Dialog("window")
	return (Story.Ask("window", 1, Options . "," . Name), Opened)
}
WMPresentWindow(Window) => Story.Say("present " . Window.name)
_SIHO_ScalarEndKeys() => Story.Ask("end keys", "{Enter}")
_SIHO_ReadScalar(IH, Keys) => Story.Ask("captured", {Reason: "", Kind: "text", Text: "x"}, Keys)
MagicKeyShown(Key) => "<" . Key . ">"
class Capture {
	__New(Options, EndKeys) => Story.Ask("capture", 1, Options . "," . EndKeys)
	Start() => Story.Ask("start", 1)
	Stop() => Story.Ask("stop", 1)
	Wait() => Story.Ask("wait", 1)
}
InputHook.DefineProp("Call", {call: (Self, Options := "", EndKeys := "") => Capture(Options, EndKeys)})
Ui_MsgBox(Text, Title, Options) => Story.Ask("box", 1, Text . "," . Title . "," . Options)
Ui_InputBox(Text, Title, Options, Prefill) => Story.Ask("input", {Result: "OK", Value: "4"}, Text . "," . Title . "," . Options . "," . Prefill)
ConfigCommitBuilt(Path, Context, BuildFn, WriterFn, NotifyFn) {
	Plan := BuildFn(), Story.Say("plan(" . Path . "," . Context . "," . Told(Plan.updates) . "," . Told(WriterFn) . ")")
	if !(Answer := Story.Ask("commit", 1))
		NotifyFn("text", "options")
	else
		Plan.publish.Call()
	return Answer
}
global Desired := false, Switches := Map()
_FeatureUsesDesiredState(Features) => Desired
_FeatureBuildSinglePlan(Features, Key, Value, Fourth) => {updates: ["desired", Key, Value, Fourth], publish: () => Story.Say("published")}
ReadFeatureStateV2(Key) => Map("enabled", Story.Ask("state", true, Key))
global HSE_AdvanceRuntimeDecisionGeneration := () => Story.Say("generation")
HSE_InvalidateRuntimeDecisionProjection() => Story.Say("projection")
ReloadPreservingSuspend() => Story.Ask("reload", 1)
RebuildTrayMenu() => Story.Ask("menu", 1)
TooltipHide(Why, Now) => Story.Say("hide(" . Why . "," . Now . ")")
LLM_Engine_CancelTimer() => Story.Say("cancel timer")
NotifyFeature(Text, On) => Story.Say("notify(" . Text . "," . On . ")")
HSE_ValidIdleResetSeconds(Value) => Story.Ask("valid", 1, Value)
HSE_ValidCascadeMaxArrows(Value) => Story.Ask("valid", 1, Value)
HSE_ValidReminderMode(Value) => Story.Ask("valid", 1, Value)
HSE_ValidAnswerMode(Value) => Story.Ask("valid", 1, Value)
HSE_AnswerModeIsKnown(Key) => Key == "typed_sums"
HSE_AnswerModePublish(Key, Value) {
	global HSE_TypedSums := Value
}
HSE_ValidBackspaceRestoreWindowMs(Value) => Story.Ask("valid", 1, Value)
HSE_IdleResetSecondsCurrent() => 2.5
HSE_BackspaceRestoreEnabledCurrent() => Story.Ask("current", 1)
HSE_BackspaceRestoreWindowMsCurrent() => 900
HSE_ClickResetsWordCurrent() => Story.Ask("current", 1)
HSE_MagicKeySpaceEnabledCurrent() => Story.Ask("current", 1)
HSE_QuickRatesDailyCurrent() => Story.Ask("current", 1)
QuickRates_Sync() => 0
HSE_WordResetFlagCurrent(Key) => Story.Ask("current", 1, Key)
HSE_PreviewSwitchCurrent(Key) => Story.Ask("current", Switches.Get(Key, 1), Key)
HSE_PreviewSwitchIsKnown(Key) => InStr(Key, "preview") = 1
HSE_PreviewSwitchPublish(Key, Value) => (Switches[Key] := Value, Story.Say("switch(" . Key . "," . Value . ")"))
_MR_FormatFreeNumber(Value) => "#" . Value
ManifestDefaultFor(Key) => "default of " . Key
_PiEdWeb_TryOpen(&Reason) => (Reason := "no runtime", Story.Ask("page", 1))
WebView_RefuseUnavailable(What, Reason) => (Story.Say("refuse(" . What . "," . Reason . ")"), 0)
#Include ..\..\..\..\core\ui\ui\editors.ahk

Replace(Function, By) => Function.DefineProp("Call", {call: (Self, Values*) => By(Values*)})
Replace(ValueCheckEntryFor, (Key) => "entry of " . Key)
Replace(ValueCheckValue, (Entry, Value) => Map("ok", Story.Ask("check", 1, Entry . "," . Value)))
Replace(ValueCheckParseEntry, (Entry, Value, Default := "none") => Map("ok", Story.Ask("parse", 1, Entry . "," . Value . "," . Default), "value", Value . "!"))
Replace(ValueCheckShowRefusal, (Key, Typed, Value) => Story.Say("refusal(" . Key . "," . Told(Typed) . "," . Value . ")"))
Replace(ValueCheckMessageParts, (Entry, Typed) => "parts of " . Entry)
Replace(ValueCheckRenderMessage, (Parts, Translate) => Translate(Parts) . "?")

global ScriptInformation := Map("MagicKey", "★", "MagicKeyDefault", "ù"), ConfigurationFile := "c.toml", Features := 0, HSE_RepeatEnabled := 1
Settings() {
	Text := ""
	for Name in ["IdleResetSeconds", "BackspaceRestoreEnabled", "BackspaceRestoreWindowMs", "CascadeMaxArrows", "ReminderMode", "MagicKeySpaceEnabled", "QuickRatesDaily", "TypedSums", "ClickResetsWord", "ArrowResetsWord", "ShortcutResetsWord", "TapHoldResetsWord", "RepeatEnabled"]
		if IsSet(%"HSE_" . Name%) && %"HSE_" . Name% != "kept"
			Text .= " " . Name . "=" . Told(%"HSE_" . Name%)
	return Text . " key " . ScriptInformation["MagicKey"] . " " . Told(Features)
}
Fresh() {
	global HSE_IdleResetSeconds := "kept", HSE_BackspaceRestoreEnabled := "kept", HSE_BackspaceRestoreWindowMs := "kept", HSE_CascadeMaxArrows := "kept", HSE_ReminderMode := "kept", HSE_MagicKeySpaceEnabled := "kept", HSE_QuickRatesDaily := "kept", HSE_TypedSums := "kept", HSE_ClickResetsWord := "kept", HSE_ArrowResetsWord := "kept", HSE_ShortcutResetsWord := "kept", HSE_TapHoldResetsWord := "kept", HSE_RepeatEnabled := 1
	global Features := Map("hotstrings", Map(), "shortcuts", Map()), Desired := false, _MagicKeyEditorInputHook := "", _MagicKeyEditorStopDebt := false, _MagicKeyEditorGui := ""
	ScriptInformation["MagicKey"] := "★", Suspend(0), Critical("Off"), Switches.Clear()
}
Kept() => " editor " . (IsObject(_MagicKeyEditorInputHook) ? "open" : "closed") . (IsObject(_MagicKeyEditorGui) ? " shown" : "") . (_MagicKeyEditorStopDebt ? " in debt" : "") . Settings()
; One piece of work from the start, then with each call refused in turn.
Run(Label, Work, Said := 0, Every := false) {
	Before() => (Fresh(), Told(Work()) . Kept())
	Every ? Story.Each(Label, Before, Said) : Story.One(Label, Before, Said)
}
; The same work of a caller that must not be interrupted.
Held(Work) {
	Critical(7)
	Answer := Work(), State := A_IsCritical, Critical("Off")
	return Told(Answer) . " critical " . State
}

Run("magic key", MagicKeyEditor, , true), Run("magic key of a caller in a hurry", () => Held(MagicKeyEditor))
Suspended() => (Suspend(1), 1)
Resumed() => (Suspend(0), 1)
Closed() => (Told((Opened.events["Close"])(Opened)), 1)
for Step in ["end keys", "start", "show", "wait", "stop"] {
	Run("magic key, a pause at " . Step, MagicKeyEditor, Map(Step . "1", Suspended)), Run("magic key, a resume at " . Step, () => (Suspend(1), MagicKeyEditor()), Map(Step . "1", Resumed))
	if Step != "end keys" && Step != "stop"
		Run("magic key, closed at " . Step, MagicKeyEditor, Map(Step . "1", Closed)), Run("magic key, closed in vain at " . Step, MagicKeyEditor, Map(Step . "1", Closed, "stop1", Error("busy")))
}
Run("magic key while paused", () => (Suspend(1), MagicKeyEditor())), Run("magic key, nothing typed", MagicKeyEditor, Map("captured1", {Reason: "", Kind: "cancel", Text: "z"})), Run("magic key, half a character", MagicKeyEditor, Map("captured1", {Reason: "a half", Kind: "", Text: ""}))
Again(Debt, Window) {
	global _MagicKeyEditorInputHook := InputHook(), _MagicKeyEditorGui := Window, _MagicKeyEditorStopDebt := Debt
	return MagicKeyEditor()
}
Run("magic key asked again", () => Again(false, Dialog("first"))), Run("magic key asked again without a window", () => Again(false, "")), Run("magic key asked after a debt", () => Again(true, Dialog("first"))), Run("magic key asked after a debt that stays", () => Again(true, Dialog("first")), Map("stop1", Error("busy")))
Successor() {
	global _MagicKeyEditorInputHook := InputHook(), _MagicKeyEditorGui := Dialog("successor")
	return 1
}
for Step in ["end keys", "start", "show", "wait", "stop"]
	Run("magic key, a successor at " . Step, MagicKeyEditor, Map(Step . "1", Successor))
Run("magic key, a successor at a stop that fails", MagicKeyEditor, Map("stop1", () => (Successor(), [][1])))
Stop(Own, Settle) {
	global _MagicKeyEditorInputHook := Own, _MagicKeyEditorStopDebt := true
	return _MagicKeyEditorStopOwned(IsObject(Own) ? Own : InputHook(), Settle)
}
for Settle in [false, true]
	Run("stop of nothing " . Settle, Stop.Bind("", Settle)), Run("stop " . Settle, Stop.Bind(InputHook(), Settle))
Run("stop as it is", () => _MagicKeyEditorStopOwned(InputHook()))

; What is saved, by both ways a configuration is published.
Saves := Map("magic key", (Rest*) => ModifyMagicKey(Dialog("editor"), "k", Rest*), "link", (Rest*) => ModifyLink(Dialog("editor"), "https://x", Rest*), "repeat key", ToggleRepeatKeyEnabled, "idle", (Rest*) => SetHotstringsIdleResetSeconds(3, Rest*), "arrows", (Rest*) => SetHotstringsCascadeMaxArrows(4, Rest*), "reminder", (Rest*) => SetHotstringsReminderMode("strict", Rest*),
	"undo", ToggleHotstringsBackspaceRestore, "undo window", (Rest*) => SetHotstringsBackspaceRestoreWindowMs(700, Rest*), "click", ToggleHotstringsClickResetsWord, "arrow", (Rest*) => ToggleHotstringsWordResetFlag("arrow_resets_word", Rest*), "shortcut", (Rest*) => ToggleHotstringsWordResetFlag("shortcut_resets_word", Rest*), "tap", (Rest*) => ToggleHotstringsWordResetFlag("tap_hold_resets_word", Rest*), "a wrong flag", (Rest*) => ToggleHotstringsWordResetFlag("other", Rest*))
Ways(Name, Save) {
	Run("save " . Name, Save, , true), Run("save " . Name . ", a text for an answer", Save, Map("commit1", "1", "menu1", "1", "reload1", "1"))
	Run("save " . Name . " in the desired state", () => (Desire(), Save())), Run("save " . Name . " in a hurry", () => Held(Save)), Run("save " . Name . " without the settings", () => (Blank(), Save()))
	Run("save " . Name . " with callbacks", () => Save(1, (Values*) => Story.Say("told " . Told(Values)), () => Story.Ask("mine", 1))), Run("save " . Name . " refused, with callbacks", () => Save((*) => 1, (Values*) => Story.Say("told " . Told(Values)), () => 1), Map("commit1", 0)), Run("save " . Name . ", its callback refused", () => Save(0, 0, () => Story.Ask("mine", 0)))
}
Desire() {
	global Desired := true
	Features["hotstrings"]["repeat_key_enabled"] := "live"
}
Blank() {
	global Features := Map()
}
for Name, Save in Saves
	Ways(Name, Save)
Ways("space", ToggleHotstringsMagicKeySpace), Ways("sums", (Rest*) => SetHotstringsAnswerMode("typed_sums", "write", Rest*))
Alone(Published) {
	global HSE_AdvanceRuntimeDecisionGeneration
	Kept := HSE_AdvanceRuntimeDecisionGeneration, HSE_AdvanceRuntimeDecisionGeneration := unset
	Published ? (Known(), _EditorPublishDesiredRepeatKey(() => Story.Say("published"))) : _EditorPublishRepeatKey(1), HSE_AdvanceRuntimeDecisionGeneration := Kept
	return HSE_RepeatEnabled
}
Known() {
	global Features := Map("hotstrings", Map("repeat_key_enabled", "live"))
}
Run("publish the repeat key without its engine", () => Alone(false)), Run("publish the wanted repeat key without its engine", () => Alone(true))
Run("save the repeat key from off", () => (Off(), ToggleRepeatKeyEnabled())), Run("save the magic key without a window", () => ModifyMagicKey(0, "k"))
Off() {
	global HSE_RepeatEnabled := 0
}

; Free values, and the preview switches.
Asks := Map("idle", PromptHotstringsIdleResetSeconds, "undo window", PromptHotstringsBackspaceRestoreWindowMs)
Questions(Name, Work) {
	Run("ask " . Name, Work, , true), Run("ask " . Name . " cancelled", Work, Map("input1", {Result: "Cancel", Value: "4"})), Run("ask " . Name . " in a hurry", () => Held(Work))
	Run("ask " . Name . " with callbacks", () => Work((Values*) => (Story.Say("asked " . Told(Values)), {Result: "OK", Value: "9"}), 1, 0, () => Story.Ask("mine", 1))), Run("ask " . Name . " refused, with callbacks", () => Work(0, 0, (Values*) => Story.Say("told " . Told(Values))), Map("parse1", 0))
}
for Name, Work in Asks
	Questions(Name, Work)
for Key in ["preview_star_enabled", "preview_autocorrect_enabled", "preview_ai_enabled", "preview_colored_tooltips", "preview_category_glyphs", "preview_announcements", "preview_other", "other"]
	Run("switch " . Key, ToggleHotstringsPreviewSwitch.Bind(Key)), Run("switch on " . Key, ToggleHotstringsPreviewSwitch.Bind(Key), Map("current1", 0))
Run("switch refused", () => ToggleHotstringsPreviewSwitch("preview_ai_enabled"), , true), Run("switch with callbacks", () => ToggleHotstringsPreviewSwitch("preview_ai_enabled", 1, 0, () => Story.Ask("mine", 1)))

; The personal information, and the link's window.
Run("save failure", _PersonalInfoReportSaveFailure, , true), Run("save failure told", () => _PersonalInfoReportSaveFailure((Values*) => Story.Say("told " . Told(Values)))), Run("personal information", PersonalInformationEditor), Run("personal information refused", PersonalInformationEditor, Map("page1", 0))
Link(Url := "") {
	if Url != ""
		Features["shortcuts"]["chatgpt_url"] := Url
	GPTLinkEditor()
	return Told((Opened.events["Close"])(Opened)) . Told((Opened.events["Escape"])(Opened))
}
Clicked() => (Link("https://a"), Opened.children[2].Text := "https://b", (Opened.children[3].events["Click"])())
Run("link window", Link), Run("link window of a link", () => Link("https://a")), Run("link window without the settings", () => (Blank(), GPTLinkEditor())), Run("link clicked", Clicked)
