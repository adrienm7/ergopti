; clipboard/engine/runtime.ahk

; ==============================================================================
; MODULE: Clipboard History Runtime
; DESCRIPTION:
; The one clipboard history of the driver: starts it once the driver is ready,
; gives it the user's settings, follows each change of them without a reload,
; and stops it with the driver.
;
; FEATURES & RATIONALE:
; 1. The settings are read from Features, which every writer publishes (the
;    menu, the scope commands, the boot from an imported file).
; 2. Turned off, nothing listens to the clipboard and everything kept is gone.
; 3. The history is opened after the driver is ready: a driver prepared by a
;    reload never reads a file the running one still writes.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * What the driver holds of the clipboard history.
 */
class ClipboardHistoryRuntime {
	; 0 until ClipboardHistory_Start.
	static Service := 0
	static Watcher := 0
	static Listening := false
	; clipboard.json as written, which the page reads too.
	static RulesJson := ""
	static Clean := false
	; Whether the session's lock is watched; the watch lasts as long as the driver.
	static LockWatched := false
}





; ===========================
; ===========================
; ======= 1/ Settings =======
; ===========================
; ===========================

; The value of one setting, as the driver runs with it.
_ClipboardHistory_Setting(Path) {
	global Features
	Found := FeatureLocateV2(Features, Path)
	if !(Found is Map)
		throw Error("The clipboard setting " . Path . " is not in the manifest.")
	return Found["v2_node"][Found["key"]]
}

/**
 * Applies the settings as they are now: nothing when the history is not started.
 */
ClipboardHistory_Follow() {
	Runtime := ClipboardHistoryRuntime
	if !Runtime.Service
		return
	Chosen := ClipboardHistory_ReadSettings(_ClipboardHistory_Setting)
	Runtime.Clean := Chosen["clean"]
	if !Chosen["enabled"]
		ClipboardHistoryWindow.Close()
	_ClipboardHistory_Listen(Chosen["enabled"])
	Runtime.Service.Configure(Chosen["enabled"], Chosen["settings"])
	LoggerInfo("ClipboardHistory", "The settings of the clipboard history are applied: it is {1}.",
		Chosen["enabled"] ? "on" : "off")
}

; Hears the clipboard, or no longer.
_ClipboardHistory_Listen(On) {
	Runtime := ClipboardHistoryRuntime
	if Runtime.Listening == On
		return
	if On
		Runtime.Watcher.Start()
	else
		Runtime.Watcher.Stop()
	Runtime.Listening := On
}

/**
 * Turns one of the switches over from its menu row, live.
 * @param {String} Path The configuration key of a clipboard switch.
 * @returns {Object} { handled, ok } for ToggleFeatureV2.
 */
ClipboardHistory_ToggleFeature(Path) {
	return { handled: true, ok: _ClipboardHistory_Write(Path, !_ClipboardHistory_Setting(Path)) }
}

/**
 * Keeps one of the limits chosen in the menu, live.
 * @param {String} Path The configuration key of a clipboard limit.
 * @param {Number} Value
 * @returns {Boolean} Whether it was written.
 */
ClipboardHistory_StoreChoice(Path, Value) {
	return _ClipboardHistory_Write(Path, Value)
}

_ClipboardHistory_Write(Path, Value) {
	global Features
	if WriteFeatureV2(Features, Path, Value) != true
		return false
	ClipboardHistory_Follow()
	return MenuFollowLiveChange("ClipboardHistory")
}





; ============================
; ============================
; ======= 2/ Lifecycle =======
; ============================
; ============================

/**
 * The folder of the history: in the application's own folder of this computer,
 * which « erase everything » at the uninstall removes whole, the key included.
 * @returns {String}
 */
ClipboardHistory_Folder() => AppFoldersRoot() . Identifiers.ClipboardHistory.STORE

/**
 * Opens the history. A second start is a defect of the caller.
 * @param {Object} Ports ClipboardHistoryService's, the real store by default.
 */
ClipboardHistory_Start(Ports := 0) {
	global _SharedDir
	Runtime := ClipboardHistoryRuntime
	if Runtime.Service
		throw Error("The clipboard history is already started.")
	LoggerStart("ClipboardHistory", "Starting the clipboard history…")
	Runtime.RulesJson := FSReadStrict(_SharedDir . "\clipboard\clipboard.json")
	Chosen := ClipboardHistory_ReadSettings(_ClipboardHistory_Setting)
	Runtime.Clean := Chosen["clean"]
	Service := ClipboardHistoryService(IsObject(Ports) ? Ports : ClipboardStore(ClipboardHistory_Folder()),
		JsonParse(Runtime.RulesJson), Chosen["enabled"], Chosen["settings"])
	Service.ChangedFn := ClipboardHistory_MenuStale
	Runtime.Service := Service, Runtime.Watcher := ClipboardWatcher(Service)
	Service.Start()
	_ClipboardHistory_Listen(Chosen["enabled"])
	if !Runtime.LockWatched {
		Runtime.LockWatched := true
		try GameChatPorts_WatchSessionLock(ClipboardHistory_OnSessionChange)
		catch as Err
			LoggerWarn("ClipboardHistory", "The session's lock is not watched ({1}); the window asks at each message.", Err.Message)
	}
	LoggerSuccess("ClipboardHistory", "The clipboard history is started: it is {1}.", Chosen["enabled"] ? "on" : "off")
}

/** The session was locked or unlocked: the window never survives it. */
ClipboardHistory_OnSessionChange() {
	ClipboardHistoryWindow.Close()
}

/** Writes what is left and stops; nothing when it is not started. */
ClipboardHistory_Stop() {
	Runtime := ClipboardHistoryRuntime
	if !Runtime.Service
		return
	_ClipboardHistory_Listen(false)
	ClipboardHistoryWindow.Close()
	Runtime.Service.Stop()
	Runtime.Service := 0, Runtime.Watcher := 0
	LoggerInfo("ClipboardHistory", "The clipboard history is stopped.")
}
