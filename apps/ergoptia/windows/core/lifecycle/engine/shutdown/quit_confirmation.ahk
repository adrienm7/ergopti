; core/lifecycle/engine/shutdown/quit_confirmation.ahk

; ==============================================================================
; MODULE: Quit Confirmation (Windows)
; DESCRIPTION:
; `script.confirm_quit` (Configuration menu) and the question the tray's Quit
; row asks when it is on, port of
; _shared/core/lifecycle/engine/shutdown/quit_confirmation.lua.
;
; FEATURES & RATIONALE:
; 1. Only the tray's Quit row asks. The script_quit shortcut and gesture, a
;    logoff, a shutdown, an update, a reload and a second launch end through
;    other paths and never wait on a question.
; 2. One question at a time: MsgBox waits on its own thread, so a second click
;    would open a second box; it is ignored.
; ==============================================================================

#Requires AutoHotkey v2.0

; Whether boot or the menu has published the choice: the tray's Quit row can be
; clicked while the driver still starts, before there is one.
global _QuitConfirmationReady := false
global _QuitConfirmationEnabled := false
global _QuitConfirmationAsking := false

; Reads the setting once at boot. A malformed value keeps the default, logged.
; @param Cache {Map} The parsed config.toml.
QuitConfirmation_Init(Cache) {
	_QuitConfirmation_Publish(QuitConfirmation_Default())
	if !ConfigTomlTryReadBootValue(Cache, "script", ConfigLeaf.CONFIRM_QUIT, &Raw)
		Raw := IniCacheGet(Cache, "script", ConfigLeaf.CONFIRM_QUIT)
	if (Raw == "_")
		return
	if !(Raw is Integer) || (Raw != 0 && Raw != 1) {
		LoggerError("QuitConfirmation", "{1} must be a boolean; Quit keeps the default.", ConfigKey.SCRIPT_CONFIRM_QUIT)
		return
	}
	_QuitConfirmation_Publish(Raw == 1)
}

; @returns {Boolean} The manifest's default.
QuitConfirmation_Default() {
	Entry := ManifestFindEntryByPath(ConfigKey.SCRIPT_CONFIRM_QUIT)
	if !(Entry is Map) || !Entry.Has("default")
		throw ValueError("The features manifest declares no default for " . ConfigKey.SCRIPT_CONFIRM_QUIT . ".")
	return Entry["default"] ? true : false
}

; Whether the tray's Quit row asks first, as the Configuration menu ticks it.
; @returns {Boolean}
QuitConfirmation_IsEnabled(*) {
	global _QuitConfirmationReady, _QuitConfirmationEnabled
	if !_QuitConfirmationReady
		return QuitConfirmation_Default()
	return _QuitConfirmationEnabled
}

; Saves the choice: config.toml first, then the live value, then the menu.
; @param Enabled {Boolean}
; @returns {Boolean} False when config.toml refused it (the choice is unchanged).
QuitConfirmation_SetEnabled(Enabled, WriterFn := 0, NotifyFn := 0, RebuildFn := RebuildTrayMenu) {
	global ConfigurationFile
	Enabled := Enabled ? true : false
	Updates := [{ Section: "script", Key: ConfigLeaf.CONFIRM_QUIT, Value: Enabled }]
	if !ConfigCommitUpdates(ConfigurationFile, Updates, "the Quit confirmation setting", WriterFn, NotifyFn,
			_QuitConfirmation_Publish.Bind(Enabled)) {
		LoggerError("QuitConfirmation", "The Quit confirmation setting could not be saved; it is unchanged.")
		return false
	}
	LoggerInfo("QuitConfirmation", "Quit confirmation {1}.", Enabled ? "enabled" : "disabled")
	RebuildFn.Call()
	return true
}

_QuitConfirmation_Publish(Enabled, *) {
	global _QuitConfirmationReady, _QuitConfirmationEnabled
	_QuitConfirmationEnabled := Enabled
	_QuitConfirmationReady := true
}

; The tray's Quit row, and the one clicked while the driver still starts. It
; takes the menu's arguments and passes none on.
QuitConfirmation_FromTray(*) {
	return QuitConfirmation_Run(ActivateExitApp, _QuitConfirmation_Ask)
}

; Quits at once, or after the question when the setting is on.
; @param QuitFn {Func} The driver's own quit request.
; @param AskFn {Func} fn() -> Boolean, whether the user confirms.
; @returns {Any} What QuitFn answered, false when nothing was quit.
QuitConfirmation_Run(QuitFn, AskFn) {
	global _QuitConfirmationAsking
	if !QuitConfirmation_IsEnabled()
		return QuitFn.Call()
	if _QuitConfirmationAsking
		return false
	_QuitConfirmationAsking := true
	try Confirmed := AskFn.Call()
	finally _QuitConfirmationAsking := false
	if !Confirmed {
		LoggerInfo("QuitConfirmation", "Quit cancelled by the user; the application keeps running.")
		return false
	}
	return QuitFn.Call()
}

_QuitConfirmation_Ask() {
	return Ui_MsgBox(t("dialog.quit.question"), t("dialog.quit.title"), "OKCancel Icon?") == "OK"
}
