; tests/unit/core/lifecycle/engine/test_lifecycle_tray.ahk

; ==============================================================================
; MODULE: Lifecycle Tray Tests
; DESCRIPTION:
; The commands of the tray's developer rows, the icon of a pause, and the two builds
; of the tray menu at boot with what each arms once it is published.
; The child of tests/support/core/lifecycle_child/child.ahk runs the real lifecycle.ahk
; over recorders: no exit, reload or key is real.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../support/core/lifecycle_child/report.ahk





; ===========================
; ===========================
; ======= 1/ The Rows =======
; ===========================
; ===========================

_LCXM_Commands() {
	AssertLifecycleReport("Commands", [
		"«Ui_MsgBox(ergopti.windowspy_not_found)»«Run(PARENT\WindowSpy.ahk)»«ConsoleWindow_Open(list_vars)»"
			. "«ConsoleWindow_Open(key_history)»«HealthCheck_ShowWindow»«Edit»«NotifierSend(menu.reloading)»",
		"«TrayApplyStateIcon(0,on.ico) | TrayPublishStateTip(0) | MenuPopulation_Resume»",
		"«TrayApplyStateIcon(1,off.ico) | TrayPublishStateTip(1) | MenuPopulation_Resume»"
	])
}
Test("tray: each developer row opens its own window, and the icon tells a pause (lifecycle-tray)",
	_LCXM_Commands)





; =============================
; =============================
; ======= 2/ The Builds =======
; =============================
; =============================

_LCXM_TrayBuilds() {
	Begun := "«BootProfile_StageBegin(tray menu) | InitSubMenus | initMenu(authorize)"
	Shown := " | TrayApplyStateIcon(0,on.ico) | TrayPublishStateTip(0) | MenuPopulation_Resume"
	Menu := "1 ready=11 building=0 details=0 " . Begun . Shown . " | BootProfile_StageEnd(tray menu,*) | BootProfile_Mark(*) | AiOffVariant_ScheduleRefresh"
	Shell := "«BootProfile_StageBegin(tray global commands) | initMenu(authorize,1)"
	Ready := " | MenuPopulation.Start | NotifyReady"
	Asked := " | _TrayRootScheduleBootProjectionIfDisabled"
	Later := " | SetTimer(BoundFunc,-200)"
	Scans := "«_HS_PreScanExtensions | _HS_PreScanPersonal | RebuildTrayMenu(0,0)»"
	AssertLifecycleReport("TrayBuilds", [
		"plain: " . Menu . Ready . Asked . "(1,200)" . Later . "» <I *900 ms*pending=false*>",
		"language: " . Menu . Ready . Asked . "(1,200)" . Later . " | SetTimer(BuildLanguageMenuDeferred,-70)» <I *900 ms*pending=false*>",
		"input: " . Menu . "» <I *900 ms*pending=true*>",
		"no api: " . Menu . Ready . Asked . "(1,200)» <I *900 ms*pending=false*>",
		"no ia: " . Menu . Ready . "» <I *900 ms*pending=false*>",
		"refused: 0 ready=10 building=0 details=1 " . Begun . " | BootProfile_StageAbort(tray menu,*0*)» <*>",
		"text: 0 ready=10 building=0 details=1 " . Begun . " | BootProfile_StageAbort(tray menu,*1*)» <*>",
		"ai off: " . Menu . Ready . Asked . "(0,200)» <D * | I *900 ms*pending=false*>",
		"retired rows=0 published rows=1 *already has a build owner*",
		"shell: 1 ready=1 " . Shell . Shown . " | BootProfile_StageEnd(tray global commands,*)» <I *900 ms*>",
		"shell refused: 0 ready=1 " . Shell . " | BootProfile_StageAbort(tray global commands,*)» <*>",
		"shell raise: raised broken ready=1 " . Shell . " | TrayMenuStage_Abort | BootProfile_StageAbort(tray global commands,why)» <*>",
		"111 _TrayRootBuildShell00 _TrayRootBuildBoot00 ",
		"000: 0 " . Scans . " <E *>",
		"100: 0 " . Scans . " <E *>",
		"010: 0 " . Scans . " <I *pause*>",
		"raise00: 0 " . Scans . " <E *broken*>",
		"raise01: 0 " . Scans . " <>"
	])
	; The icon shows the menu that is published, and a click waits for all of it.
	AssertLifecycleOrder("TrayBuilds", 1, "InitSubMenus", "initMenu", "TrayApplyStateIcon", "BootProfile_StageEnd", "NotifyReady")
	AssertLifecycleOrder("TrayBuilds", 14, "_HS_PreScanExtensions", "RebuildTrayMenu")
	AssertLifecycleOrder("TrayBuilds", 14, "_HS_PreScanPersonal", "RebuildTrayMenu")
}
Test("tray: a menu is announced once published, and a refused one is retried (lifecycle-tray)",
	_LCXM_TrayBuilds)
