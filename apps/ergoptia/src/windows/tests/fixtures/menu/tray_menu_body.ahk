; tests/fixtures/menu/tray_menu_body.ahk

; ==============================================================================
; MODULE: Tray Menu Tables Child
; DESCRIPTION:
; Loads menu/ui/tray_menu.ahk in a process of its own, as the boot does: the
; category tables it declares, what it reads from the manifest, and its touchpad
; row over a recorded double of the registry owner.
; Writes one line per case to the file named on the command line.
;
; FEATURES & RATIONALE:
; 1. The suite's own process has changed these tables by the time a test reads
;    them; here they are read as declared.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

; No catalogue is there to load: each text is its own key.
global _SharedDir := A_ScriptDir . "\no_shared_folder"

#Include ../../../menu/ui/tray_menu.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class Child {
	static calls := []
	static answers := Map()
}

; Records a call as "name argument argument" and answers what the case asked for, 1 by default.
Called(Name, Args*) {
	Text := Name
	for Value in Args
		Text .= " " . (IsObject(Value) ? Type(Value) : Value)
	Child.calls.Push(Text)
	Answer := Child.answers.Get(Name, 1)
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}

Expect(Wanted, Got, What) {
	if Wanted !== Got
		throw Error(What . ": expected <" . Wanted . ">, got <" . Got . ">")
}

Calls() {
	Text := ""
	for Call in Child.calls
		Text .= (A_Index > 1 ? " | " : "") . Call
	return Text
}

PersonalFileScanMaxDepth() => 1
MagicKeyMarker() => "★"
MenuManifest_LoadHotstringGroups() => {all: "every group", standard: "the common groups", ergopti: "the Ergopti groups"}
_MR_DynamicHotstringsKeyMap() => "the dynamic names"
_MR_DynamicHotstringsOrder() => "the dynamic order"
LoggerWarn(Area, Message, Args*) => 1
NotifyPausedRefusal(What) => Called("paused", What)
Ui_MsgBox(Text, Title, Options) => Called("dialog", Text, Title, Options)
GestureAutoConfigureRegistry(OnDone) => Called("configure", OnDone.Name)

Settle() {
	global _I18nCacheLoaded := true, _I18nFallbacksWarmed := true
	Child.calls := [], Child.answers := Map()
}

; A table as "key=value" pairs, in the order of its keys.
Pairs(Table) {
	Text := ""
	for Key, Value in Table
		Text .= (A_Index > 1 ? " " : "") . Key . "=" . Value
	return Text
}





; ========================
; ========================
; ======= 2/ Cases =======
; ========================
; ========================

Case_Tables() {
	Flat := ""
	for Category in _FLAT_HOTSTRING_V1_CATS
		Flat .= Category . " "
	Expect("Autocorrection DistancesReduction SFBsReduction Rolls MagicKey ", Flat, "the categories drawn as flat lists, in order")
	Expect("Autocorrection=autocorrection DistancesReduction=distances_reduction MagicKey=magic_key Rolls=rolls SFBsReduction=sfbs_reduction",
		Pairs(_V1CatToV2CatMap), "the settings name of each")
	Expect("Autocorrection=hotstrings.autocorrection DistancesReduction=hotstrings.distances_reduction DynamicHotstrings=hotstrings.dynamic"
		. " Gestures=gestures Layout=layout MagicKey=hotstrings.magic_key Personal=hotstrings.personal Rolls=hotstrings.rolls"
		. " SFBsReduction=hotstrings.sfbs_reduction Shortcuts=shortcuts", Pairs(_LegacyTopCategoryMap), "the section of each menu category")
	Expect("Map 0", Type(SubMenus) . " " . SubMenus.Count, "no submenu exists before the first build")
}

Case_FromTheManifest() {
	Expect("every group | the common groups | the Ergopti groups", HotstringCategories . " | " . HotstringCategoriesStd . " | "
		. HotstringCategoriesErgopti, "the hotstring groups are the manifest's")
	Expect("the dynamic names | the dynamic order", _LegacyDynamicHotstringsKeyMap . " | " . _DYNAMIC_HOTSTRINGS_ORDER,
		"so are the dynamic rows")
	Expect("menu.global.suspend", MenuSuspend, "the pause row has its caption before the first build")
}

Case_Touchpad() {
	GestureAutoConfigureAction()
	Expect("configure _GestureAutoConfigureActionDone", Calls(), "a configuration that starts says nothing yet")
	Settle(), Child.answers["configure"] := false
	GestureAutoConfigureAction()
	Expect("configure _GestureAutoConfigureActionDone | dialog dialog.gestures.auto_configure_error common.error_title Icon!", Calls(), "one that does not is told")
	Settle(), _GestureAutoConfigureActionDone(false)
	Expect("dialog dialog.gestures.auto_configure_error common.error_title Icon!", Calls(),
		"so is one that fails later")
	Settle(), _GestureAutoConfigureActionDone(true)
	Expect("", Calls(), "one that ends well needs no dialog")
	Suspend(true)
	try GestureAutoConfigureAction()
	finally Suspend(false)
	Expect("paused The touchpad auto-configure", Calls(), "a paused driver leaves the touchpad alone")
}





; ======================
; ======================
; ======= 3/ Run =======
; ======================
; ======================

Child_Main() {
	Report := ""
	for Body in [Case_Tables, Case_FromTheManifest, Case_Touchpad] {
		Settle()
		try {
			Body.Call()
			Report .= "pass " . Body.Name . "`n"
		} catch Any as Failure
			Report .= "FAIL " . Body.Name . ": " . (Failure is Error ? Failure.Message . " [" . Failure.Line . "]" : "") . "`n"
	}
	FileAppend(Report . "end`n", A_Args[1], "UTF-8-RAW")
}

; A child that a change makes endless must not hold the suite
SetTimer(() => ExitApp(3), -EnvGet("ERGOPTI_TEST_SETTLE_MS"))
Child_Main()
ExitApp(0)
