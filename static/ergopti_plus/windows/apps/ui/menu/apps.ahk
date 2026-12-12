; apps/ui/menu/apps.ahk

; ==============================================================================
; MODULE: Applications Submenu
; DESCRIPTION:
; The tray's Applications submenu: the bundled App Cloner and Encryptor, the
; same two apps macOS ships as bundles next to its driver. Each row starts its
; app as a process of its own (windows/apps/bundled_apps.ahk) with the active
; locale and the shared locales folder, as macOS's menu_apps.lua hands them to
; its bundles.
;
; FEATURES & RATIONALE:
; 1. A process of its own: the key derivation and the dialogs would otherwise
;    hold this script's thread, and with it the keyboard hook.
; 2. Opening Encryptor also writes its Send To shortcut, the Windows drop
;    target: files sent to it, or dropped on it, reach the same program. The
;    shortcut is rewritten at each opening, so it follows an update's paths.
; 3. Each row shows the app's own icon on its left, as the language rows show
;    their flag: the menu renderer's row "icon". The icon is the one drawn for
;    the macOS bundle (static/img/apps, tools/codegen/codegen-windows-app-icons.cjs),
;    loaded once per session, so a rebuild reads no file.
; ==============================================================================

#Requires AutoHotkey v2.0+

; The bundled apps, in the order macOS lists its bundles (alphabetical).
global BUNDLED_APPS := [
	Map("id", "app-cloner", "name", "App Cloner", "description_key", "menu.apps.clone_desc"),
	Map("id", "encryptor", "name", "Encryptor", "description_key", "menu.apps.encrypt_desc", "send_to", true)
]





; ==================================
; ==================================
; ======= 1/ Launch ================
; ==================================
; ==================================

/**
 * The program and arguments that start one bundled app.
 * @param {Map} App One of BUNDLED_APPS.
 * @param {Map} Env compiled, script_path (A_ScriptFullPath), ahk_path, entry, locales_dir, locale.
 * @returns {Map} executable and args.
 */
BundledApps_Command(App, Env) {
	Args := ["/force"]
	if !Env["compiled"]
		Args.Push(Env["entry"])
	for Word in ["--bundled-app", App["id"], "--locales-dir", Env["locales_dir"]]
		Args.Push(Word)
	if Env["locale"] != "" {
		Args.Push("--locale")
		Args.Push(Env["locale"])
	}
	return Map("executable", Env["compiled"] ? Env["script_path"] : Env["ahk_path"], "args", Args)
}

/**
 * The real launch environment of this driver.
 * @returns {Map}
 */
BundledApps_Environment() {
	global _SharedDir
	return Map("compiled", A_IsCompiled, "script_path", A_ScriptFullPath, "ahk_path", A_AhkPath,
		"entry", A_ScriptDir . "\apps\bundled_app_entry.ahk",
		"locales_dir", _SharedDir . "\core\i18n\data\locales", "locale", I18nGetLocale())
}

/**
 * Starts one bundled app.
 * @param {Map} App One of BUNDLED_APPS.
 * @param {Map} Env Optional launch environment (a test seam).
 * @param {Func} StartFn Optional starter (a test seam).
 * @param {Func} ShortcutFn Optional shortcut writer (a test seam).
 * @returns {Boolean}
 */
BundledApps_Launch(App, Env := 0, StartFn := 0, ShortcutFn := 0) {
	if !IsObject(Env)
		Env := BundledApps_Environment()
	Command := BundledApps_Command(App, Env)
	if App.Get("send_to", false) {
		; The drop target: Explorer appends the files it is given after "--".
		Fields := Map("target", Command["executable"],
			"arguments", BundledAppsNative_CommandLine(Command["args"]) . " --",
			"description", t(App["description_key"]))
		try (IsObject(ShortcutFn) ? ShortcutFn : BundledAppsNative_WriteShortcut).Call(
			A_AppData . "\Microsoft\Windows\SendTo\" . App["name"] . ".lnk", Fields)
		catch as Err {
			; The app still opens from the tray; only the drop target is missing.
			try LoggerWarn("Menu", "The Send To shortcut of '{1}' could not be written: {2}", App["name"], Err.Message)
		}
	}
	LoggerInfo("Menu", "Opening bundled app '{1}'…", App["name"])
	try {
		(IsObject(StartFn) ? StartFn : BundledAppsNative_Start).Call(Command["executable"], Command["args"])
	} catch as Err {
		LoggerError("Menu", "Bundled app '{1}' could not start: {2}", App["name"], Err.Message)
		return false
	}
	LoggerSuccess("Menu", "Bundled app '{1}' opened.", App["name"])
	return true
}




; ==================================
; ==================================
; ======= 2/ Icons =================
; ==================================
; ==================================

/**
 * The file of one bundled app's menu icon.
 * @param {Map} App One of BUNDLED_APPS.
 * @returns {String}
 */
BundledApps_IconPath(App) {
	global _StaticDir
	return _StaticDir . "\img\apps\" . App["id"] . ".ico"
}

/**
 * The icon a bundled app's row carries: loaded once at the menu's small-icon
 * size, then reused. The "*" keeps the handle ours: the menu draws a copy.
 * @param {Map} App One of BUNDLED_APPS.
 * @param {Func} LoadFn Optional loader (Path, Options) -> handle (a test seam).
 * @returns {String} "HICON:*<handle>", or "" when the icon cannot be loaded: the
 *     row is still shown, without an icon, and the error is logged.
 */
BundledApps_MenuIcon(App, LoadFn := 0) {
	Cache := BundledApps_IconCache()
	if Cache.Has(App["id"])
		return Cache[App["id"]]
	Path := BundledApps_IconPath(App)
	Icon := ""
	try {
		if !FileExist(Path)
			throw Error("the file " . Path . " is missing")
		Size := SysGet(49) ; SM_CXSMICON: the menu's icon size at the display scale.
		Handle := (IsObject(LoadFn) ? LoadFn : _BundledApps_LoadIcon).Call(Path, "w" . Size . " h" . Size)
		if !Handle
			throw Error("no icon could be read from " . Path)
		Icon := "HICON:*" . Handle
	} catch as Err {
		LoggerError("Menu", "The icon of bundled app '{1}' could not be loaded; its row is shown without one: {2}",
			App["name"], Err.Message)
	}
	Cache[App["id"]] := Icon
	return Icon
}

/**
 * The session cache of each app's menu icon by id: the "HICON:*" handle the row
 * carries, or "" once loading failed, so the failure is logged once and not at
 * every rebuild. Created with the first lookup, so it needs no initialization.
 * @returns {Map}
 */
BundledApps_IconCache() {
	static Cache := Map()
	return Cache
}

; Loads an .ico as an icon handle at the requested size.
_BundledApps_LoadIcon(Path, Options) {
	Handle := LoadPicture(Path, Options, &ImageType)
	if Handle && ImageType != 1
		throw Error(Path . " was read as image type " . ImageType . ", not as an icon")
	return Handle
}




; ==================================
; ==================================
; ======= 3/ Submenu ===============
; ==================================
; ==================================

/**
 * List provider: one row per bundled app, labelled as on macOS, with its icon.
 * @returns {Array}
 */
BundledApps_Rows() {
	Rows := []
	for App in BUNDLED_APPS
		Rows.Push(Map("label", App["name"] . " — " . t(App["description_key"]),
			"icon", BundledApps_MenuIcon(App), "action", _BundledApps_Action(App)))
	return Rows
}

; A menu calls its action with (ItemName, ItemPos, Menu): a Bind of the launch
; would hand those to its test seams. Each row gets its own scope, too, so it
; never launches the loop's last app.
_BundledApps_Action(App) {
	return (*) => BundledApps_Launch(App)
}

; Builds the Applications submenu from the manifest's apps_menu.
_MI_BuildAppsMenu() {
	return MenuRenderer_Build("apps_menu", "Applications", "", "", Map("apps_installed", (*) => BundledApps_Rows()))
}

; The row stays live while paused, as on macOS and Linux (EDD-1).
_MI_StageApps() {
	TrayMenuStage_Add(t("menu.apps.title"), _MI_BuildAppsMenu())
}
