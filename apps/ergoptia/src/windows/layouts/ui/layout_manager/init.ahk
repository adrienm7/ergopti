; layouts/ui/layout_manager/init.ahk

; ==============================================================================
; MODULE: Layout Manager WebView2 Host
; DESCRIPTION:
; Hosts the shared layout manager page (common/ui/layout_manager) on Windows
; through WebView2: the « Install or remove layouts… » row of the layout submenu
; opens it, and it lists, installs, updates, uninstalls and selects the
; layouts of the registry through layouts/engine/keylayout/catalogue.ahk.
;
; FEATURES & RATIONALE:
; 1. The same rules as the macOS and Linux hosts
;    (common/layouts/engine/manager_bridge.lua): an allowlist of actions, each
;    checked against the catalogue or the installed layouts before it runs,
;    and one page state for the three drivers.
; 2. Selecting a layout writes [layout] emulated_layout (the Ergopti layouts
;    select the built-in emulation instead) and reloads, the only moment the
;    emulation registers its hotkeys.
; 3. Singleton window; every WebView2 callback is fenced by a session epoch,
;    so a late callback of a closed window never writes into its successor.
; 4. The unified layout editor (packages/layout/editor/docs/layout-editor.md « Windows host »)
;    has its own window (editor_window.ahk): the page's « Layout editor » button
;    posts open_editor and opens it on its editor tab, and the tray root's
;    « Ergopti Studio… » opens it directly. LayoutManager_HandleEditorAction answers the editor's actions:
;    source_open and source_save go to source_store.ahk, composer_save with a
;    source and composer_emulate to composer.ahk, nav_save to the navigation
;    layer editor's own save; WebView2's own file chooser opens files, so
;    source_pick is refused here.
; 5. « Install for all users » registers the layout's Windows DLLs, which also
;    adds it to the input sources: the page builds the four images from the
;    layout source the driver ships (<id>\sources\<id>.toml) with the layout
;    editor's own compiler, and the composer's elevated registration installs
;    them (LayoutComposer_InstallDll, one UAC prompt), as the editor's
;    « Install » does.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\core\ui\engine\webview\availability.ahk
#Include %A_LineFile%\..\..\..\..\core\ui\engine\webview\reading_preferences.ahk
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\engine\keylayout\emulation_recents.ahk





; ====================================
; ====================================
; ======= 1/ State and actions =======
; ====================================
; ====================================

global _LayMgrWeb_Gui        := 0
global _LayMgrWeb_Controller := unset
global _LayMgrWeb_WebView    := unset
global _LayMgrWeb_MsgSub     := unset
global _LayMgrWeb_NavSub     := unset
global _LayMgrWeb_ResetDone  := false
global _LayMgrWeb_SessionEpoch := 0
global _LayMgrWeb_ReadyEpoch := 0
; An in-flight subscription must return before its controller and HWND retire.
global _LayMgrWeb_SubscriptionOwner := 0
global _LayMgrWeb_RetiredHosts := []
; The current presentation owns its own paths and push port.
global _LayMgrWeb_PresentationDeps := 0
; Result of the last operation, shown by the page (0 when none).
global _LayMgrWeb_Result := 0
; A durable catalogue operation still waits for its terminal runtime refresh.
global _LayMgrWeb_RuntimeRefresh := 0

; Virtual host mapped to _SharedDir (apps.manifest.json).
global LAYMGR_VHOST := "ergopti.layoutmanager"
global LAYMGR_HOST_ACCESS_ALLOW := 1

; The only actions the page may send (the page and the Lua hosts declare the
; same list; tools/test/test-layout-manager-page.cjs pins the three). The
; layout editor's own window has its list in editor_window.ahk.
global LAYMGR_ACTIONS := Map("ready", true, "refresh", true, "install", true, "update", true,
	"uninstall", true, "select", true, "install_system", true, "add_source", true,
	"open_homepage", true, "close", true, "open_editor", true)

; The actions that change the installed or selected layout, refused while a
; runtime refresh is pending.
global LAYMGR_MUTATIONS := Map("install", true, "update", true, "uninstall", true, "select", true,
	"composer_save", true, "composer_remove", true, "composer_emulate", true, "nav_save", true)

; A JSON boolean: AutoHotkey's true is the integer 1, which the page's strict
; `=== true` would read as a number.
class LayMgrJsonBool {
	__New(Value) {
		this.Value := Value ? true : false
	}
}

global LAYMGR_JSON_TRUE := LayMgrJsonBool(true)
global LAYMGR_JSON_FALSE := LayMgrJsonBool(false)

/**
 * The JSON boolean of a truth value.
 * @param {Any} Value
 * @returns {LayMgrJsonBool}
 */
LayMgrJsonBool_Of(Value) {
	global LAYMGR_JSON_TRUE, LAYMGR_JSON_FALSE
	return Value ? LAYMGR_JSON_TRUE : LAYMGR_JSON_FALSE
}





; =============================
; =============================
; ======= 2/ Page state =======
; =============================
; =============================

/**
 * The Ergopti registry layouts the built-in emulation provides.
 * @returns {Map} Registry id -> true.
 */
LayoutManager_BuiltinIds() {
	global ERGOPTI_LAYOUT_ID, ERGOPTI_PLUS_LAYOUT_ID
	return Map(ERGOPTI_LAYOUT_ID, true, ERGOPTI_PLUS_LAYOUT_ID, true)
}

/**
 * The registry id of the layout typing uses now: the emulated registry layout,
 * the built-in Ergopti emulation (Ergopti or Ergopti+), or "" for the system's.
 * @param {Map} FeaturesSource - Features Map to read; the live one by default.
 * @returns {string}
 */
LayoutManager_ActiveId(FeaturesSource := unset) {
	global Features, ERGOPTI_LAYOUT_ID, ERGOPTI_PLUS_LAYOUT_ID
	if !IsSet(FeaturesSource) {
		if !IsSet(Features)
			return ""
		FeaturesSource := Features
	}
	Selected := KeylayoutEmulation_SelectedId(FeaturesSource)
	if (Selected != "")
		return Selected
	; The selection alone: a layer switch selects no layout.
	if !ErgoptiLayout_LayoutIsSelected(FeaturesSource)
		return ""
	return ErgoptiLayout_BuiltinVariant(FeaturesSource)
}

; JSON of the page state. JSON_NULL stands for none.
_LayMgrWeb_Json(Value) {
	global JSON_NULL
	if (Value == JSON_NULL)
		return "null"
	if Value is LayMgrJsonBool
		return Value.Value ? "true" : "false"
	if (Value is Map) {
		Out := ""
		for Key, Item in Value
			Out .= (A_Index > 1 ? "," : "") . JsonStringLiteral(Key) . ":" . _LayMgrWeb_Json(Item)
		return "{" . Out . "}"
	}
	if (Value is Array) {
		Out := ""
		for Item in Value
			Out .= (A_Index > 1 ? "," : "") . _LayMgrWeb_Json(Item)
		return "[" . Out . "]"
	}
	if (Value is Integer) || (Value is Float)
		return String(Value)
	return JsonStringLiteral(Value)
}

/**
 * The read-only registry ports of KbdRegister_Inspect and KbdRegister_Installed,
 * on the 64-bit view where the layout DLLs are registered.
 * @returns {Map} "reg_read" and "reg_subkeys".
 */
LayoutManager_RegistryPorts() {
	return Map("reg_read", LayoutInstallRegRead64, "reg_subkeys", LayoutInstallRegSubkeys64)
}

/**
 * The keyboard layouts Studio registered as Windows DLLs, as the page lists
 * them (the `native` field of the page state).
 * @param {Map} Registry - LayoutManager_RegistryPorts or a fake.
 * @returns {Array} Maps dll, name, author and klid.
 */
LayoutManager_NativeLayouts(Registry) {
	Rows := []
	for Found in KbdRegister_Installed(Registry)
		Rows.Push(Map("dll", Found["dll"], "name", Found["text"] != "" ? Found["text"] : Found["dll"],
			"author", Found["company"], "klid", Found["klid"]))
	return Rows
}

/**
 * The state the page renders (the shape every host sends).
 * @param {string} LocalDir - Folder from LayoutRegistry_LocalDir; the configured one by default.
 * @param {Map} Registry - The registry ports the native layouts are read with;
 *   LayoutManager_RegistryPorts when it is not a Map.
 * @returns {Map}
 */
LayoutManager_PageState(LocalDir := unset, Registry := 0) {
	global _ConfigDir, _LayMgrWeb_Result, JSON_NULL, LAYOUT_CATALOGUE_SOURCE_BUNDLED
	if !IsSet(LocalDir)
		LocalDir := LayoutRegistry_LocalDir(_ConfigDir)
	Last := LayoutCatalogue_Last()
	Index := Last["index"]
	Source := Last["source"]
	if !(Index is Map) {
		; Before the first refresh the page lists the index shipped with the
		; driver, and says so rather than "no catalogue".
		Index := LayoutCatalogue_BundledIndex()
		if (Index is Map)
			Source := LAYOUT_CATALOGUE_SOURCE_BUNDLED
	}
	RecordError := JSON_NULL
	try Installed := LayoutCatalogue_ReadInstalled(LocalDir)
	catch as Err {
		Installed := Map()
		RecordError := Err.Message
	}
	; A registry that cannot be read lists no DLL; the record error says so.
	try Native := LayoutManager_NativeLayouts((Registry is Map) ? Registry : LayoutManager_RegistryPorts())
	catch as Err {
		Native := []
		LoggerError("LayoutManager", "The keyboard layouts registered by Studio cannot be listed: {1}", Err.Message)
		RecordError := Err.Message
	}
	global _LayMgrWeb_RuntimeRefresh
	Busy := (_LayMgrWeb_RuntimeRefresh is Map) ? _LayMgrWeb_RuntimeRefresh : LayoutCatalogue_Busy()
	; shortcut_menu_path: the extension file this driver loads as a layout's
	; shortcut menu (shortcuts/ui/menu/shortcuts.ahk); the page counts it and never
	; derives it from the platform.
	return Map(
		"platform", LAYOUT_CATALOGUE_PLATFORM,
		"shortcut_menu_path", "shortcuts/menu.ahk",
		"index", (Index is Map) ? Index : JSON_NULL,
		"source", Source,
		"error", (Last["error"] is Map) ? Last["error"] : JSON_NULL,
		"installed", Installed,
		"native", Native,
		"provided", Map(),
		"builtin", LayoutManager_BuiltinIds(),
		"active", LayoutManager_ActiveId(),
		"busy", (Busy is Map) ? Busy : JSON_NULL,
		"result", (_LayMgrWeb_Result is Map) ? _LayMgrWeb_Result : JSON_NULL,
		"record_error", RecordError,
		"capabilities", LayoutManager_Capabilities()
	)
}

/**
 * What the page offers beside install and select (the shape every host
 * declares, common/layouts/engine/manager_bridge.lua). « Install for all
 * users » registers the layout's Windows DLLs, which the page builds from the
 * layout source the driver ships beside it: it is offered for every Windows
 * layout of the shipped catalogue that has one, the others are greyed. That
 * registration adds the layout to the input sources, so Windows declares no
 * separate « add to the input sources »; an emulated layout is never added
 * to the keyboard list.
 * @param {Func} HasSourceFn Optional port: HasSourceFn(Id) is true when the
 *   driver ships that layout's source; the shipped files by default.
 * @returns {Map}
 */
LayoutManager_Capabilities(HasSourceFn := 0) {
	if !HasMethod(HasSourceFn, "Call")
		HasSourceFn := (Id) => FileExist(LayoutManager_SystemSourcePath(Id)) != ""
	Ids := []
	Index := LayoutCatalogue_BundledIndex()
	if (Index is Map) && Index.Has("layouts") && (Index["layouts"] is Array)
		for Entry in Index["layouts"]
			if (Entry is Map) && LayoutRegistry_IsValidId(Entry.Get("id", "")) && _LayoutComposer_Supports(Entry)
					&& HasSourceFn.Call(Entry["id"])
				Ids.Push(Entry["id"])
	return Map(
		"install_system", Map("scope", "listed", "ids", Ids,
			"reason", "layout_manager.reason_system_install_windows"),
		"add_source", Map("scope", "none", "reason", "layout_manager.reason_add_source_windows")
	)
}

/**
 * Where the driver ships the layout source of a catalogue layout, the one the
 * page builds its Windows DLL images from.
 * @param {String} Id - Registry id.
 * @returns {String}
 * @throws {ValueError} When Id is not a registry id.
 */
LayoutManager_SystemSourcePath(Id) {
	if !LayoutRegistry_IsValidId(Id)
		throw ValueError("Invalid registry layout id.", -1, Id)
	return LayoutRegistry_BundledDir() . Id . "\sources\" . Id . ".toml"
}

/**
 * The layout source the driver ships for a catalogue layout.
 * @param {String} Id - Registry id.
 * @returns {String} The TOML text.
 * @throws {Error} When the source is missing, unreadable or larger than a source may be.
 */
LayoutManager_SystemSource(Id) {
	Path := LayoutManager_SystemSourcePath(Id)
	Text := FSReadUtf8ExactBounded(Path, LayoutRegistry_Composer()["max_source_bytes"])
	if !(Text is String)
		throw Error("Cannot read the layout source " . Path . " (missing, unreadable or larger than its bound).")
	return Text
}

/**
 * Whether a declared capability covers one layout.
 * @param {Map} Capability - { scope, ids? } from LayoutManager_Capabilities.
 * @param {String} Id
 * @returns {Boolean}
 */
LayoutManager_CapabilityCovers(Capability, Id) {
	if !(Capability is Map)
		return false
	Scope := Capability.Get("scope", "")
	if (Scope == "all")
		return true
	if (Scope != "listed")
		return false
	for Listed in Capability["ids"]
		if (Listed == Id)
			return true
	return false
}

; The translated strings the page shows (strings.json next to the page).
_LayMgrWeb_Strings() {
	global _SharedDir
	Path := _SharedDir . "\ui\layout_manager\strings.json"
	Text := FSRead(Path)
	if !(Text is String)
		throw Error("Cannot read " . Path)
	Strings := Map()
	for Key in JsonParse(Text)["keys"]
		Strings[Key] := t(Key)
	return Strings
}





; ==========================
; ==========================
; ======= 3/ Actions =======
; ==========================
; ==========================

/**
 * Handles one page message. Anything outside LAYMGR_ACTIONS, or naming a
 * layout the catalogue or the installed record does not know, is refused.
 * @param {Map} Payload - Decoded message.
 * @param {Map} Deps - "local_dir", "push" (FunctionName, Payload), "install",
 *   "uninstall", "select", "system_source" (Id) -> the layout source text,
 *   "install_system" (Native) -> Map ok, code, detail (LayoutComposer_InstallDll),
 *   "refresh", "open_url", "close"; the production ones by default.
 * @param {Integer} SessionEpoch - The scheduling session; the current one for direct callers.
 * @returns {boolean} Whether the message was accepted.
 */
LayoutManager_HandleMessage(Payload, Deps := 0, SessionEpoch := unset) {
	global LAYMGR_ACTIONS, _LayMgrWeb_Result, _LayMgrWeb_RuntimeRefresh, _LayMgrWeb_SessionEpoch
	global _LayMgrWeb_PresentationDeps
	if !IsSet(SessionEpoch)
		SessionEpoch := _LayMgrWeb_SessionEpoch
	if !(Payload is Map) || !Payload.Has("action") || !(Payload["action"] is String)
			|| !LAYMGR_ACTIONS.Has(Payload["action"]) {
		LoggerWarn("LayoutManager", "Refused a layout manager message outside the allowlist.")
		return false
	}
	Action := Payload["action"]
	if !_LayMgrWeb_CommandCurrent(SessionEpoch, Action)
		return false
	if !(Deps is Map)
		Deps := _LayMgrWeb_DefaultDeps()
	if !_LayMgrWeb_CommandCurrent(SessionEpoch, Action)
		return false
	; Each retained callback owns the admitting page, even when Deps is reused.
	Deps := Deps.Clone()
	Deps["session_epoch"] := SessionEpoch
	_LayMgrWeb_PresentationDeps := Deps
	global LAYMGR_MUTATIONS
	if (_LayMgrWeb_RuntimeRefresh is Map) && LAYMGR_MUTATIONS.Has(Action) {
		LoggerWarn("LayoutManager", "Refused a layout mutation while runtime refresh is pending.")
		return false
	}
	if (Action == "ready") {
		_LayMgrWeb_Result := 0
		; The page offers the layout editor's window only for a host that stores its files.
		Initial := Map("strings", _LayMgrWeb_Strings(),
			"state", LayoutManager_PageState(Deps["local_dir"], Deps.Get("registry", 0)),
			"source_editor", LayMgrJsonBool_Of(true))
		if !_LayMgrWeb_CommandCurrent(SessionEpoch, Action)
			return false
		_LayMgrWeb_PushPayload(Deps, "initData", Initial)
		if !_LayMgrWeb_CommandCurrent(SessionEpoch, Action)
			return false
		Deps["refresh"].Call(_LayMgrWeb_PushState.Bind(Deps))
		return true
	}
	if (Action == "open_editor")
		return Deps.Get("open_editor", LayoutEditorWindow_OpenOnEdit).Call()
	if (Action == "refresh") {
		Deps["refresh"].Call(_LayMgrWeb_PushState.Bind(Deps))
		return true
	}
	if (Action == "close") {
		Deps["close"].Call()
		return true
	}
	if (Action == "uninstall" && Payload.Has("dll"))
		return _LayMgrWeb_UninstallNative(Deps, Payload["dll"], SessionEpoch)
	Id := Payload.Has("id") ? Payload["id"] : ""
	if !LayoutRegistry_IsValidId(Id) {
		LoggerWarn("LayoutManager", "Refused a layout manager '{1}' without a valid layout id.", Action)
		return false
	}
	State := LayoutManager_PageState(Deps["local_dir"], Deps.Get("registry", 0))
	if !_LayMgrWeb_CommandCurrent(SessionEpoch, Action)
		return false
	Entry := LayoutCatalogue_Entry(State["index"], Id)
	if (Action == "open_homepage") {
		Source := (Entry is Map) ? Entry : State["installed"].Get(Id, 0)
		Homepage := (Source is Map) ? Source.Get("homepage", "") : ""
		if !RegExMatch(Homepage, "D)^https://\S+$") {
			LoggerWarn("LayoutManager", "Refused to open the homepage of '{1}': none is published over https.", Id)
			return false
		}
		if !_LayMgrWeb_CommandCurrent(SessionEpoch, Action)
			return false
		return Deps["open_url"].Call(Homepage)
	}
	; Windows declares no « add to the input sources »: « Install for all
	; users » adds the layout there.
	if (Action == "add_source") {
		LoggerWarn("LayoutManager", "Refused to add '{1}' to the input sources: this host does not offer it.", Id)
		return false
	}
	; The declared action: refused for a layout outside the declaration, even
	; when the page offered the button.
	if (Action == "install_system") {
		if !LayoutManager_CapabilityCovers(State["capabilities"][Action], Id) || !(Entry is Map) {
			LoggerWarn("LayoutManager", "Refused to {1} '{2}': this host does not offer it for that layout.", Action, Id)
			return false
		}
		if !_LayMgrWeb_CommandCurrent(SessionEpoch, Action)
			return false
		return _LayMgrWeb_InstallSystem(Deps, Id, Payload)
	}
	if (Action == "install" || Action == "update") {
		if !(Entry is Map) {
			LoggerWarn("LayoutManager", "Refused to {1} '{2}': the catalogue does not list it.", Action, Id)
			return false
		}
		if !_LayMgrWeb_CommandCurrent(SessionEpoch, Action)
			return false
		Deps["install"].Call(Id, _LayMgrWeb_OnDone.Bind(Deps, Id, Action))
		if _LayMgrWeb_CommandCurrent(SessionEpoch, Action)
			_LayMgrWeb_PushState(Deps)
		return true
	}
	if (Action == "select" && State["builtin"].Has(Id)) {
		if !_LayMgrWeb_CommandCurrent(SessionEpoch, Action)
			return false
		Deps["select"].Call(Id)
		return true
	}
	if !State["installed"].Has(Id) {
		LoggerWarn("LayoutManager", "Refused to {1} '{2}': it is not installed.", Action, Id)
		return false
	}
	if (Action == "uninstall") {
		if !_LayMgrWeb_CommandCurrent(SessionEpoch, Action)
			return false
		Outcome := Deps["uninstall"].Call(Id)
		_LayMgrWeb_OnDone(Deps, Id, Action, Outcome["ok"], Outcome.Get("code", ""), Outcome.Get("detail", ""))
		return true
	}
	if !_LayMgrWeb_CommandCurrent(SessionEpoch, Action)
		return false
	Deps["select"].Call(Id)
	return true
}

/**
 * « Install for all users » of one catalogue layout, in two messages. The
 * first, without images, hands the page the layout source the driver ships
 * (compileSystemLayout); the second carries the four DLL images the page built
 * from it, checked here against that same shipped source, then staged and
 * registered elevated (one UAC prompt), which adds the layout to the input
 * sources. The page words the result; a cancelled prompt is elevation_refused
 * and nothing is retried or downloaded in its place.
 * @param {Map} Deps - "push", "system_source" (Id) -> the source text and
 *   "install_system" (Native) -> Map ok, code, detail.
 * @param {String} Id - A layout the declared capability covers.
 * @param {Map} Payload - The page's message.
 * @returns {Boolean} Whether the message was accepted.
 */
_LayMgrWeb_InstallSystem(Deps, Id, Payload) {
	global LAYOUT_COMPOSER_FAILURE_INVALID
	Action := "install_system"
	Fail(Code, Detail) {
		_LayMgrWeb_PublishResult(Deps, Map("id", Id, "action", Action, "ok", false, "code", Code, "detail", Detail))
		_LayMgrWeb_PushState(Deps)
		return true
	}
	try Source := Deps["system_source"].Call(Id)
	catch as Err {
		LoggerError("LayoutManager", "The layout source of '{1}' cannot be read: {2}", Id, Err.Message)
		return Fail(LAYOUT_COMPOSER_FAILURE_INVALID, Err.Message)
	}
	if !Payload.Has("dlls") {
		LoggerInfo("LayoutManager", "Sending the page the layout source of '{1}' to build its Windows images.", Id)
		_LayMgrWeb_PushPayload(Deps, "compileSystemLayout", Map("id", Id, "source", Source))
		return true
	}
	; The images must be the ones the shipped source names, whatever the page sent.
	try Native := LayoutComposer_CheckNative(Payload, TOML_ParseDocument(Source))
	catch as Err {
		LoggerError("LayoutManager", "The Windows images of '{1}' were refused: {2}", Id, Err.Message)
		return Fail(LAYOUT_COMPOSER_FAILURE_INVALID, Err.Message)
	}
	LoggerStart("LayoutManager", "Installing '{1}' for all users ({2}.dll)…", Id, Native["dll"])
	Outcome := Deps["install_system"].Call(Native)
	if !Outcome["ok"] {
		LoggerError("LayoutManager", "'{1}' was not installed for all users ({2}).", Id, Outcome["code"])
		return Fail(Outcome["code"], Outcome["detail"])
	}
	LoggerSuccess("LayoutManager", "Installed '{1}' for all users.", Id)
	_LayMgrWeb_PublishResult(Deps, Map("id", Id, "action", Action, "ok", true))
	_LayMgrWeb_PushState(Deps)
	return true
}

/**
 * Removes a keyboard layout Studio registered as a Windows DLL: the page lists
 * it from its Ergopti_kbd_<dll> uninstall entry (LayoutManager_NativeLayouts),
 * the user confirms, then the elevated helper runs its uninstall (one UAC
 * prompt), as Windows Settings › Apps would.
 * @param {Map} Deps - The page's collaborators: "registry", "confirm" (Text) ->
 *   Boolean and "uninstall_native" (Dll) -> Map code, detail; the production ones by default.
 * @param {Any} Dll - The DLL name the page sent.
 * @param {Integer} SessionEpoch - The page session.
 * @returns {Boolean} Whether the message was accepted.
 */
_LayMgrWeb_UninstallNative(Deps, Dll, SessionEpoch) {
	Registry := Deps.Get("registry", 0)
	if !(Registry is Map)
		Registry := LayoutManager_RegistryPorts()
	Row := 0
	if (Dll is String)
		for Candidate in LayoutManager_NativeLayouts(Registry)
			if Candidate["dll"] == Dll
				Row := Candidate
	if !(Row is Map) {
		LoggerWarn("LayoutManager", "Refused to uninstall a keyboard layout DLL Ergopti did not register.")
		return false
	}
	Id := "native:" . Dll
	Confirm := Deps.Get("confirm", _LayMgrWeb_Confirm)
	if !Confirm.Call(Format(t("layout_manager.confirm_uninstall_native"), Row["name"], Dll)) {
		LoggerInfo("LayoutManager", "The removal of the keyboard layout {1}.dll was cancelled.", Dll)
		return true
	}
	if !_LayMgrWeb_CommandCurrent(SessionEpoch, "uninstall")
		return false
	LoggerStart("LayoutManager", "Uninstalling the keyboard layout {1}.dll registered by Studio…", Dll)
	Outcome := Deps.Get("uninstall_native", (Name) => LayoutComposer_UninstallDll(0, Name)).Call(Dll)
	Ok := Outcome["code"] == ""
	if Ok
		LoggerSuccess("LayoutManager", "Uninstalled the keyboard layout {1}.dll.", Dll)
	else
		LoggerError("LayoutManager", "The keyboard layout {1}.dll was not uninstalled ({2}).", Dll, Outcome["code"])
	; The row is gone once removed: the page names the layout from the result.
	Result := Map("id", Id, "action", "uninstall", "ok", Ok, "name", Row["name"])
	if !Ok {
		Result["code"] := Outcome["code"]
		Result["detail"] := Outcome["detail"]
	}
	_LayMgrWeb_PublishResult(Deps, Result)
	_LayMgrWeb_PushState(Deps)
	return true
}

; The removal's own question, before Windows asks for the administrator right.
_LayMgrWeb_Confirm(Text) {
	global _LayMgrWeb_Gui
	Options := "YesNo Icon! Default2" . (_LayMgrWeb_Gui ? " Owner" . _LayMgrWeb_Gui.Hwnd : "")
	return Ui_MsgBox(Text, t("layout_manager.window_title"), Options) = "Yes"
}

; A command belongs to the page session that sent it. A pause stops typing, not
; configuration (EDD-1): a paused driver still installs, selects and removes a
; layout, and the emulation it selects stays inert until the resume.
_LayMgrWeb_CommandCurrent(SessionEpoch, Action) {
	global _LayMgrWeb_SessionEpoch
	return SessionEpoch == _LayMgrWeb_SessionEpoch
}

_LayMgrWeb_PresentationCurrent(Deps) {
	global _LayMgrWeb_SessionEpoch
	return Deps.Get("session_epoch", _LayMgrWeb_SessionEpoch) == _LayMgrWeb_SessionEpoch
}

; A result belongs to one page; committing an install remains independent of it.
_LayMgrWeb_PublishResult(Deps, Result) {
	global _LayMgrWeb_Result
	PreviousCritical := Critical("On")
	try {
		if !_LayMgrWeb_PresentationCurrent(Deps)
			return false
		_LayMgrWeb_Result := Result
	} finally Critical(PreviousCritical)
	return true
}

_LayMgrWeb_OnDone(Deps, Id, Action, Ok, CodeOrDetail := "", Detail := "") {
	global _LayMgrWeb_RuntimeRefresh, _LayMgrWeb_SessionEpoch
	; Direct internal callers acquire the same owner as message callbacks.
	if !Deps.Has("session_epoch") {
		Deps := Deps.Clone()
		Deps["session_epoch"] := _LayMgrWeb_SessionEpoch
	}
	if !Ok {
		_LayMgrWeb_PublishResult(Deps, Map("id", Id, "action", Action, "ok", false,
			"code", String(CodeOrDetail), "detail", String(Detail)))
		_LayMgrWeb_PushState(Deps)
		return false
	}
	if !Deps.Has("after") {
		_LayMgrWeb_PublishResult(Deps, Map("id", Id, "action", Action, "ok", true))
		_LayMgrWeb_PushState(Deps)
		return true
	}
	Pending := Map("id", Id, "action", Action)
	_LayMgrWeb_RuntimeRefresh := Pending
	_LayMgrWeb_PublishResult(Deps, 0)
	_LayMgrWeb_PushState(Deps)
	Finish(Ready) {
		global _LayMgrWeb_RuntimeRefresh, _LayMgrWeb_PresentationDeps
		if _LayMgrWeb_RuntimeRefresh != Pending
			return false
		_LayMgrWeb_RuntimeRefresh := 0
		Accepted := (Ready is Integer) && Ready == 1
		Result := Map("id", Id, "action", Action, "ok", Accepted)
		if !Accepted
			Result["code"] := "other"
		_LayMgrWeb_PublishResult(Deps, Result)
		; A replacement page may have observed the operation as busy. Retire
		; that projection with fresh state while preserving its own result.
		if _LayMgrWeb_PresentationCurrent(Deps)
			_LayMgrWeb_PushState(Deps)
		else if _LayMgrWeb_PresentationDeps is Map
			_LayMgrWeb_PushState(_LayMgrWeb_PresentationDeps)
		return true
	}
	try Started := Deps["after"].Call(Id, Action, Finish)
	catch as Err {
		LoggerError("LayoutManager", "Runtime refresh failed after catalogue publication: {1}.", Err.Message)
		Started := false
	}
	if !(Started is Integer) || Started != 1 {
		Finish(false)
		return false
	}
	return true
}

_LayMgrWeb_PushState(Deps, *) {
	if !_LayMgrWeb_PresentationCurrent(Deps)
		return false
	State := LayoutManager_PageState(Deps["local_dir"], Deps.Get("registry", 0))
	if !_LayMgrWeb_PresentationCurrent(Deps)
		return false
	return _LayMgrWeb_PushPayload(Deps, "updateState", State)
}

_LayMgrWeb_PushPayload(Deps, Name, Payload) {
	global _LayMgrWeb_SessionEpoch
	if !_LayMgrWeb_PresentationCurrent(Deps)
		return false
	if Deps["push"] == _LayMgrWeb_Push
		return _LayMgrWeb_Push(Name, Payload, Deps.Get("session_epoch", _LayMgrWeb_SessionEpoch))
	Deps["push"].Call(Name, Payload)
	return true
}

; The configuration folder the editor's files go to: the test's, else the driver's.
_LayMgrWeb_ConfigDir(Deps) {
	global _ConfigDir
	return Deps.Has("config_dir") ? Deps["config_dir"] : _ConfigDir
}

/**
 * The layout editor's strings in the active locale: the whole catalogue, as
 * the macOS and Linux hosts seed it in window._i18n_strings before the page
 * runs; this host sends it with sourceData, the first message the editor reads.
 * The Studio reads keys of many families (layout_editor.*, layout_analysis.*,
 * layout_optimizer.*, the layer editor's layer_editor.key.* key names, the
 * action labels), so a prefix filter here dropped every family it did not
 * list and the « Edit » tab showed layer_editor.key.shift for Shift.
 * @returns {Map} Every catalogue key -> its translation (active over en over fr).
 */
LayoutManager_EditorStrings() {
	global _I18nCache, _I18nCacheEn
	_I18nEnsureLoaded()
	Strings := Map()
	for Cache in [_I18nCache, _I18nCacheEn]
		for Key in Cache
			if !Strings.Has(Key)
				Strings[Key] := I18nLookup(Key)
	return Strings
}

; Answers the editor's source_open: the last saved source, else text null.
_LayMgrWeb_SourceOpen(Deps) {
	global JSON_NULL
	Data := SourceStore_Open(SourceStore_SharedSettings(), _LayMgrWeb_ConfigDir(Deps), Deps.Get("source_ports", 0))
	if !Data.Has("text")
		Data["text"] := JSON_NULL, Data["filename"] := JSON_NULL
	Data["strings"] := Deps.Get("editor_strings", LayoutManager_EditorStrings).Call()
	return _LayMgrWeb_PushPayload(Deps, "sourceData", Data)
}

; « Apply the navigation layer »: the window-free layers.toml save, then
; the pause-preserving reload that applies it.
_LayMgrWeb_ApplyNav(Text) {
	global _SharedDir, _ConfigDir
	return NavLayerSave_SaveAndApply(Text, _SharedDir, _ConfigDir, ReloadPreservingSuspend)
}

/**
 * Answers a layout editor change refused while a runtime refresh is pending:
 * the page waits for exactly one answer per change, so a refusal without one
 * left « Install », « Emulate » or « Apply » pending until the window closed,
 * and every later one refused as busy by the page itself (LTP-04). macOS and
 * Linux answer a busy registry with the same code.
 * @param {Map} Deps - "push" (FunctionName, Payload).
 * @param {String} Action - composer_save, composer_emulate or nav_save.
 */
_LayMgrWeb_AnswerBusy(Deps, Action) {
	global LAYOUT_CATALOGUE_FAILURE_BUSY
	Detail := "a layout change is still being applied"
	if (Action == "composer_save" || Action == "composer_emulate")
		_LayMgrWeb_PushPayload(Deps, "composerResult", Map("action", Action, "ok", LayMgrJsonBool_Of(false),
			"code", LAYOUT_CATALOGUE_FAILURE_BUSY, "detail", Detail))
	else if (Action == "nav_save")
		_LayMgrWeb_PushPayload(Deps, "navResult", Map("saved", LayMgrJsonBool_Of(false),
			"applied", LayMgrJsonBool_Of(false),
			"errors", [Map("code", LAYOUT_CATALOGUE_FAILURE_BUSY, "detail", Detail)]))
}

/**
 * Answers one action of the layout editor (its own window, editor_window.ahk):
 * source_open, source_save, source_export, source_pick, nav_save,
 * composer_open, composer_save and composer_emulate. The caller checked its
 * allowlist.
 * @param {String} Action - The page's action.
 * @param {Map} Payload - Decoded message.
 * @param {Map} Deps - "push" (FunctionName, Payload), "local_dir", and the
 *   optional "config_dir", "source_ports", "export_ports", "apply_nav" and
 *   composer ports.
 * @returns {Boolean} Whether the action was accepted.
 */
LayoutManager_HandleEditorAction(Action, Payload, Deps) {
	global LAYMGR_MUTATIONS, _LayMgrWeb_RuntimeRefresh
	if (_LayMgrWeb_RuntimeRefresh is Map) && LAYMGR_MUTATIONS.Has(Action) {
		LoggerWarn("LayoutManager", "Refused a layout editor change while runtime refresh is pending.")
		_LayMgrWeb_AnswerBusy(Deps, Action)
		return false
	}
	if (Action == "source_open") {
		_LayMgrWeb_SourceOpen(Deps)
		return true
	}
	if (Action == "source_save") {
		if !(Payload.Get("filename", 0) is String) || !(Payload.Get("text", 0) is String) {
			LoggerWarn("LayoutManager", "Refused a layout editor save without its file name and text.")
			return false
		}
		Save := Map("filename", Payload["filename"], "text", Payload["text"])
		; What the page compiled from a source for the emulation picker (source_store.ahk).
		if Payload.Has("compiled")
			Save["compiled"] := Payload["compiled"]
		Result := SourceStore_Save(SourceStore_SharedSettings(), _LayMgrWeb_ConfigDir(Deps), Save,
			Deps.Get("source_ports", 0))
		Result["ok"] := LayMgrJsonBool_Of(Result["ok"])
		_LayMgrWeb_PushPayload(Deps, "sourceResult", Result)
		return true
	}
	if (Action == "source_export") {
		if !(Payload.Get("filename", 0) is String) || !(Payload.Get("data", 0) is String) {
			LoggerWarn("LayoutManager", "Refused a layout editor download without its file name and bytes.")
			return false
		}
		Result := SourceStore_Export(SourceStore_SharedSettings(),
			Map("filename", Payload["filename"], "data", Payload["data"]), Deps.Get("export_ports", 0))
		Result["ok"] := LayMgrJsonBool_Of(Result["ok"])
		_LayMgrWeb_PushPayload(Deps, "exportResult", Result)
		return true
	}
	if (Action == "source_pick") {
		LoggerWarn("LayoutManager", "Refused a layout editor file pick: this host lets the page pick files.")
		return false
	}
	if (Action == "nav_save") {
		if !(Payload.Get("text", 0) is String) {
			LoggerWarn("LayoutManager", "Refused a navigation layer save without its layers.toml text.")
			return false
		}
		Result := Deps.Get("apply_nav", _LayMgrWeb_ApplyNav).Call(Payload["text"])
		_LayMgrWeb_PushPayload(Deps, "navResult", Map("saved", LayMgrJsonBool_Of(Result.Get("saved", false)),
			"applied", LayMgrJsonBool_Of(Result.Get("applied", false)), "errors", Result.Get("errors", [])))
		return true
	}
	if (Action == "composer_open" || Action == "composer_save" || Action == "composer_emulate")
		return LayoutComposer_Handle(Action, Payload, Deps)
	LoggerWarn("LayoutManager", "Refused the layout editor action '{1}'.", Action)
	return false
}

/**
 * Selects a layout through the acknowledged configuration handoff.
 * @param {String} Id Registry layout identifier.
 * @param {Map} Options Configuration lifecycle ports for owner tests.
 * @returns {Boolean} Whether the successor launch was accepted.
 */
LayoutManager_Select(Id, Options := unset) {
	Receipt := IsSet(Options) ? LayoutManager_SelectTransition(Id, Options) : LayoutManager_SelectTransition(Id)
	return Receipt["status"] == "pending" || Receipt["status"] == "committed"
}

/**
 * Selects a layout and reports its terminal outcome. Launch acceptance only
 * means the successor started: the configuration is rolled back if it later
 * refuses the handoff, so success is reported when the reload commits.
 * @param {String} Id Registry layout identifier.
 * @param {Func} OnDone Called once with (Ok, Detail) at the terminal outcome.
 * @param {Map} Options Configuration lifecycle ports for owner tests.
 * @returns {Boolean} Whether the successor launch was accepted.
 */
LayoutManager_SelectSettled(Id, OnDone, Options := unset) {
	Settled := false
	Settle(Ok, Detail := "") {
		if Settled
			return
		Settled := true
		OnDone.Call(Ok, Detail)
	}
	Lifecycle := IsSet(Options) ? Options.Clone() : Map()
	ReloadFn := Lifecycle.Get("reload", ReloadPreservingSuspend)
	Lifecycle["reload"] := (OnCommitted, Bundle, Refused) => ReloadFn.Call(
		(*) => (OnCommitted.Call(), Settle(true)),
		Bundle,
		(Reason := "") => (Refused.Call(Reason), Settle(false, "the driver refused the layout handoff")))
	Receipt := LayoutManager_SelectTransition(Id, Lifecycle)
	if Receipt["status"] == "committed" {
		Settle(true)
		return true
	}
	if Receipt["status"] == "pending"
		return true
	Settle(false, "the layout could not be selected")
	return false
}

/**
 * Makes a stored layout the emulated one ([layout] emulated_layout), the
 * « Emulate without installing » of the layout editor, and reports its terminal
 * outcome as LayoutManager_SelectSettled. The selection is the one gate of the
 * layer switches, which keep the user's choice.
 * @param {String} Id Registry layout identifier (the composer's).
 * @param {Func} OnDone Called once with (Ok, Detail) at the terminal outcome.
 * @param {Map} Options Configuration lifecycle ports for owner tests.
 * @returns {Boolean} Whether the successor launch was accepted.
 */
LayoutManager_EmulateSettled(Id, OnDone, Options := unset) {
	return LayoutManager_SelectSettled(Id, OnDone, IsSet(Options) ? Options : Map())
}

/**
 * Retains the selected configuration until successor completion or rollback.
 * The resident input owner keeps its admitted layout while the reload is pending.
 * @param {String} Id Registry layout identifier.
 * @param {Map} Options Configuration lifecycle ports for owner tests.
 * @returns {Map} Pending or terminal configuration receipt.
 */
LayoutManager_SelectTransition(Id, Options := unset) {
	; "" is the menu's « none »: the system layout types.
	if Id != "" && !LayoutRegistry_IsValidId(Id)
		throw ValueError("The layout selection requires a valid registry identifier.")
	if !IsSet(Options)
		Options := Map()
	if !(Options is Map)
		throw TypeError("The layout selection requires explicit lifecycle options.")
	global ConfigurationFile
	Path := Options.Has("path") ? Options["path"] : ConfigurationFile
	SnapshotFn := Options.Get("snapshot_fn", _LayMgrWeb_BuiltinVariantSnapshot)
	if !HasMethod(SnapshotFn, "Call")
		throw TypeError("The selected helper source requires a callable intent witness.")
	Expected := Options.Has("expected") ? Options["expected"] : SnapshotFn.Call(Path)
	LoggerInfo("LayoutManager", "Selecting the '{1}' layout through the owned reload handoff.", Id)
	return ConfigScopeCommitOperations("keyboard_layout", "select",
		_LayMgrWeb_SelectionOperations.Bind(Id, Path, Expected, SnapshotFn), Options)
}

; The layout a snapshot's values emulate, "" for none.
_LayMgrWeb_SnapshotLayout(Values) {
	Variant := Values.Get(ConfigKey.LAYOUT_ERGOPTI_VARIANT, "none")
	Selected := Values.Get(ConfigKey.LAYOUT_EMULATED_LAYOUT, "")
	return Selected != "" ? Selected : (Variant == "none" ? "" : Variant)
}

; Built-in selections keep the existing empty-emulation contract and overlays.
; A selection writes only its source: the selection is the one gate of the
; layer switches, which it never writes (maintainer decision of 2026-11-23).
; A layout selected also leads the recent layouts the « Layout to emulate »
; menu offers, in the same write, and the one left joins them, as macOS and
; Linux record it (layouts/engine/emulation/settings.lua choice_values);
; « None » is never recorded.
_LayMgrWeb_SelectionOperations(Id, Path, Expected, SnapshotFn) {
	global ERGOPTI_PLUS_LAYOUT_ID
	Current := SnapshotFn.Call(Path)
	if !(Expected is Map) || !(Current is Map)
			|| !Expected.Get("valid", false) || !Current.Get("valid", false)
			|| Expected.Get("path", "") != Path || Current.Get("path", "") != Path
			|| Expected["presence"] != Current["presence"]
			|| StrCompare(Expected["content"], Current["content"], true) != 0
			|| !ManifestValuesEqual(Expected["values"], Current["values"])
		throw Error("The selected helper source intent changed or could not be admitted.")
	Stored := Current.Get("recents", [])
	Followed := EmulationRecents_Replacing(Stored, _LayMgrWeb_SnapshotLayout(Current["values"]), Id)
	Recents := ManifestSparseOperation(ConfigKey.LAYOUT_EMULATED_LAYOUT_RECENTS, Followed)
	if Id == "" {
		Rows := [
			ManifestSparseOperation(ConfigKey.LAYOUT_EMULATED_LAYOUT, ""),
			ManifestSparseOperation(ConfigKey.LAYOUT_ERGOPTI_VARIANT, "none"),
		]
		if Followed.Length != Stored.Length || (Stored.Length && Followed[1] !== Stored[1])
			Rows.Push(Recents)
		return Rows
	}
	if LayoutManager_BuiltinIds().Has(Id)
		return [
			ManifestSparseOperation(ConfigKey.LAYOUT_EMULATED_LAYOUT, ""),
			ManifestSparseOperation(ConfigKey.LAYOUT_ERGOPTI_VARIANT, Id),
			Recents,
		]
	return [ManifestSparseOperation(ConfigKey.LAYOUT_EMULATED_LAYOUT, Id), Recents]
}

; Applies what an installed, updated or removed layout changes, in place when it
; can, as macOS and Linux do (maintainer decision, 2026-11-25: a layout install
; keeps the layout manager open). The extension packs found on disk now are
; compared with the boot's (_HotstringExtensionPacks), on the pack ids, folders
; and files as macOS compares its generations (extension_packs.same): an
; unchanged catalogue needs no reload, the case of an Ergopti layout whose pack
; ships with the app. Only a layout that had loaded packs or whose installed
; record names an extension can change them, so no other layout scans. A changed one
; is applied live (HotstringExtensions_ApplyLive); a refusal or an error reloads
; the driver, whose boot discovers the committed roots, even for a layout that is
; not selected. A changed emulated layout reloads its emulation
; in place and the tray follows; a boot that cannot (KeylayoutEmulation_ReloadInPlace)
; reloads the driver. A launch acknowledgement is deliberately separate from
; terminal completion.
_LayMgrWeb_After(Id, Action, OnDone, Options := unset) {
	global _ConfigDir, _HotstringExtensionPacks
	if !IsSet(Options)
		Options := Map()
	LocalDir := Options.Has("local_dir") ? Options["local_dir"] : LayoutRegistry_LocalDir(_ConfigDir)
	Selected := Options.Get("selected", KeylayoutEmulation_SelectedId).Call() == Id
	Committed := Options.Has("packs") ? Options["packs"].Call() : _HotstringExtensionPacks
	HadPacks := false
	for Pack in Committed {
		if Pack.id == Id
			HadPacks := true
	}
	Installed := LayoutCatalogue_ReadInstalled(LocalDir)
	MayChangePacks := HadPacks || (Installed.Has(Id) && Installed[Id].Has("extension"))
	PacksChanged := false, PacksApplied := false
	try {
		if MayChangePacks {
			Found := Options.Get("scan", _LayMgrWeb_ScanPacks).Call()
			PacksChanged := !LayoutManager_SamePacks(Committed, Found)
			if PacksChanged
				PacksApplied := Options.Get("apply_packs", _LayMgrWeb_ApplyPacks).Call(Found) == true
		}
	} catch as Err {
		; The boot that follows reads the packs again and reports the damaged one.
		LoggerError("LayoutManager", "The extension packs could not be applied after the '{1}' layout changed ({2}); reloading.",
			Id, Err.Message)
		PacksChanged := true
	}
	; The stored choice is kept (decided on 2026-11-12, as macOS and Linux): the
	; emulation stops, the menu names the layout « cannot be emulated », and
	; installing it again resumes it. Neither path ever reinstalls it.
	if Selected && Action == "uninstall"
		LoggerInfo("LayoutManager", "The emulated '{1}' layout was uninstalled; it stays chosen and is no longer emulated.", Id)
	if !PacksChanged || PacksApplied {
		if PacksApplied
			LoggerSuccess("LayoutManager", "The '{1}' layout's extension packs were applied without a reload.", Id)
		if !Selected {
			OnDone.Call(true)
			return true
		}
		if Options.Get("reload_emulation", KeylayoutEmulation_ReloadInPlace).Call(Id) {
			Options.Get("rebuild", RebuildTrayMenu).Call()
			LoggerSuccess("LayoutManager", "The '{1}' layout's change was applied without a reload.", Id)
			OnDone.Call(true)
			return true
		}
		LoggerInfo("LayoutManager", "The emulation of '{1}' cannot change in this process; reloading.", Id)
	} else {
		LoggerInfo("LayoutManager", "The '{1}' layout's extension packs need a boot; reloading.", Id)
	}
	Refused(Reason) {
		LoggerError("LayoutManager", "Runtime refresh refused after catalogue publication: {1}.", Reason)
		OnDone.Call(false)
	}
	ReloadFn := Options.Get("reload", ReloadPreservingSuspend)
	Started := ReloadFn.Call((*) => OnDone.Call(true), 0, Refused)
	if !(Started is Integer) || Started != 1 {
		OnDone.Call(false)
		return false
	}
	return true
}

; The packs the extension roots hold now, as the next boot discovers them.
_LayMgrWeb_ScanPacks() => HotstringExtensions_Scan(_HotstringExtensions_CurrentRoots())

; Uses the packs found now in this process; the menu forgets the ones it listed.
_LayMgrWeb_ApplyPacks(Packs) {
	return HotstringExtensions_ApplyLive(Packs,
		() => (_HS_InvalidatePersonalCache(), _HS_InvalidateCaches(), RebuildHotstringsLive()))
}

/**
 * Whether two discovered pack lists hold the same packs, folders and files, the
 * signature macOS compares (extension_packs.same): an installed generation is a
 * new folder, so an update reads as a change too.
 * @param {Array} A Packs from HotstringExtensions_Scan.
 * @param {Array} B Packs from HotstringExtensions_Scan.
 * @returns {Boolean}
 */
LayoutManager_SamePacks(A, B) {
	if !(A is Array) || !(B is Array)
		throw TypeError("Comparing extension packs requires two pack lists.")
	return _LayMgrWeb_PackSignature(A) == _LayMgrWeb_PackSignature(B)
}

; The scan lists packs from a Map, so the signature sorts them by id.
_LayMgrWeb_PackSignature(Packs) {
	Rows := []
	for Pack in Packs {
		Row := Pack.id . "`t" . StrLower(Pack.dir)
		for PackFile in Pack.toml_files
			Row .= "`tt:" . StrLower(PackFile.path)
		for PackFile in (Pack.HasOwnProp("bound_files") ? Pack.bound_files : [])
			Row .= "`tb:" . StrLower(PackFile.path)
		Rows.Push(Row)
	}
	Joined := ""
	for Row in Rows
		Joined .= Row . "`n"
	return Sort(Joined)
}

_LayMgrWeb_DefaultDeps() {
	global _ConfigDir
	return Map(
		"local_dir", LayoutRegistry_LocalDir(_ConfigDir),
		"push", _LayMgrWeb_Push,
		"refresh", (OnDone) => LayoutCatalogue_Refresh(LayoutRegistry_LocalDir(_ConfigDir), OnDone),
		"install", (Id, OnDone) => LayoutCatalogue_Install(Id, LayoutRegistry_LocalDir(_ConfigDir), OnDone),
		"uninstall", (Id) => LayoutCatalogue_Uninstall(Id, LayoutRegistry_LocalDir(_ConfigDir)),
		"select", LayoutManager_Select,
		"system_source", LayoutManager_SystemSource,
		"install_system", (Native) => LayoutComposer_InstallDll(0, Native),
		"open_url", (Url) => ExternalUrl_OpenHttp(Url),
		"close", _LayMgrWeb_Close,
		"after", _LayMgrWeb_After
	)
}





; ===================================
; ===================================
; ======= 4/ Window lifecycle =======
; ===================================
; ===================================

/**
 * The statement the page runs before its own scripts: the interface language
 * its root names and the reader's font and spacing, as every other window's
 * host and the macOS and Linux page builders seed them. This window had
 * neither, so it kept the default font and read as French (LTP-01).
 * @returns {String}
 */
_LayMgrWeb_SeedScript() {
	global _I18nLocale
	return "window._i18n_locale=" . JsonStringLiteral(_I18nLocale) . ";" . ReadingPrefs_SeedScript()
}

/**
 * Creates the native layout window before attaching its WebView controller.
 * @returns {Gui} The window with the shared-policy translated caption.
 */
_LayMgrWeb_NewWindow() {
	return Gui_Create("+Resize +MinSize560x400", t("layout_manager.window_title"))
}

/**
 * Opens the layout manager, or focuses it when it is already open.
 * @returns {boolean} Whether the window is shown.
 */
LayoutManager_Open(*) {
	global _LayMgrWeb_Gui, _LayMgrWeb_Controller, _LayMgrWeb_WebView, _LayMgrWeb_MsgSub, _LayMgrWeb_NavSub
	global _LayMgrWeb_ResetDone, _LayMgrWeb_SessionEpoch, _VendorDir, _SharedDir, LAYMGR_VHOST
	global LAYMGR_HOST_ACCESS_ALLOW
	_LayMgrWeb_RetryRetiredHosts()
	if !WebView_RequireAvailable("layout manager")
		return false
	if (_LayMgrWeb_Gui != 0) {
		WMPresentWindow(_LayMgrWeb_Gui)
		return true
	}
	LoggerStart("LayoutManager", "Opening the layout manager…")
	_LayMgrWeb_SessionEpoch += 1
	SessionEpoch := _LayMgrWeb_SessionEpoch
	_LayMgrWeb_ResetDone := false
	g := _LayMgrWeb_NewWindow()
	WebView_DressWindow(g)
	g.MarginX := 0
	g.MarginY := 0
	Placeholder := g.Add("Text", "x0 y0 w720 h560", "")
	g.OnEvent("Close", _LayMgrWeb_SessionCall.Bind(SessionEpoch, _LayMgrWeb_Close))
	g.OnEvent("Size", _LayMgrWeb_SessionCall.Bind(SessionEpoch, _LayMgrWeb_OnResize))
	; Native Show can deliver Close before returning. Its original callback
	; must already own this exact window so cancellation can destroy it.
	_LayMgrWeb_Gui := g
	; Shown before the control: a hidden Gui has a zero client rect.
	g.Show("w720 h560 Center")
	if SessionEpoch != _LayMgrWeb_SessionEpoch || _LayMgrWeb_Gui != g {
		try g.Destroy()
		LoggerInfo("LayoutManager", "Layout manager opening cancelled while its window was being shown.")
		return false
	}
	try {
		CreatedController := WebView2.create(Placeholder.Hwnd, , WebView_SharedEnvironment(_VendorDir . "\64bit\WebView2Loader.dll"))
	} catch as Err {
		LoggerError("LayoutManager", "WebView2 create failed: {1}", Err.Message)
		if SessionEpoch == _LayMgrWeb_SessionEpoch && _LayMgrWeb_Gui == g
			_LayMgrWeb_Close()
		return false
	}
	; SDK creation pumps messages while awaiting COM. Claim only the exact GUI
	; before giving its native Close callback custody of this controller.
	PreviousCritical := Critical("On")
	try {
		Admitted := _LayMgrWeb_StartupCurrent(SessionEpoch, g)
		if Admitted
			_LayMgrWeb_Controller := CreatedController
	} finally Critical(PreviousCritical)
	if !Admitted {
		CreatedController.Close()
		LoggerInfo("LayoutManager", "Layout manager opening cancelled after its window was closed or replaced.")
		return false
	}
	Controller := CreatedController
	View := Controller.CoreWebView2
	; A Close during the property getter already retired the published controller.
	; The abandoned frame must neither close it twice nor publish over a successor.
	PreviousCritical := Critical("On")
	try {
		Admitted := _LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller)
		if Admitted
			_LayMgrWeb_WebView := View
	} finally Critical(PreviousCritical)
	if !Admitted
		return false
	try {
		s := View.Settings
		if !_LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
			return false
		s.AreDevToolsEnabled := false
		if !_LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
			return false
		s.AreDefaultContextMenusEnabled := false
		if !_LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
			return false
		s.IsStatusBarEnabled := false
		if !_LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
			return false
		s.AreBrowserAcceleratorKeysEnabled := false
		if !_LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
			return false
		s.IsSwipeNavigationEnabled := false
	}
	; Optional settings may throw as before; cancellation is still terminal.
	if !_LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
		return false
	Host := _LayMgrWeb_BeginSubscriptions(SessionEpoch, g, Controller, View)
	if !IsObject(Host)
		return false
	if !_LayMgrWeb_Subscribe(Host, "message", _LayMgrWeb_OnWebMessage.Bind(SessionEpoch))
		return false
	if !_LayMgrWeb_Subscribe(Host, "navigation", _LayMgrWeb_OnNavigationCompleted.Bind(SessionEpoch))
		return false
	View.SetVirtualHostNameToFolderMapping(LAYMGR_VHOST, _SharedDir, LAYMGR_HOST_ACCESS_ALLOW)
	if !_LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
		return false
	ReadingPrefs_Track(View)
	View.AddScriptToExecuteOnDocumentCreated(_LayMgrWeb_SeedScript())
	if !_LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
		return false
	View.Navigate("https://" . LAYMGR_VHOST . "/ui/layout_manager/index.html?cb=" . A_TickCount)
	if !_LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
		return false
	Controller.Fill()
	if !_LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
		return false
	WebView_TakeFocus(Controller)
	if !_LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
		return false
	LoggerSuccess("LayoutManager", "Layout manager opened.")
	return _LayMgrWeb_StartupCurrent(SessionEpoch, g, Controller, View)
}


; RAM-only admission for a partially configured native host. Browser calls stay
; outside Critical, and a returned old frame never adopts current globals.
_LayMgrWeb_StartupCurrent(SessionEpoch, Window, Controller := 0, View := 0) {
	global _LayMgrWeb_SessionEpoch, _LayMgrWeb_Gui, _LayMgrWeb_ResetDone
	global _LayMgrWeb_Controller, _LayMgrWeb_WebView
	if SessionEpoch != _LayMgrWeb_SessionEpoch || _LayMgrWeb_Gui != Window || _LayMgrWeb_ResetDone
		return false
	if IsObject(Controller) && (!IsSet(_LayMgrWeb_Controller) || _LayMgrWeb_Controller != Controller)
		return false
	return !IsObject(View) || (IsSet(_LayMgrWeb_WebView) && _LayMgrWeb_WebView == View)
}


_LayMgrWeb_BeginSubscriptions(Epoch, Window, Controller, View) {
	global _LayMgrWeb_SubscriptionOwner
	Host := {epoch: Epoch, gui: Window, controller: Controller, view: View,
		message: 0, navigation: 0, in_flight: false, retired: false, closing: false, closed: false}
	PreviousCritical := Critical("On")
	try {
		if !_LayMgrWeb_StartupCurrent(Epoch, Window, Controller, View) || IsObject(_LayMgrWeb_SubscriptionOwner)
			return 0
		_LayMgrWeb_SubscriptionOwner := Host
		return Host
	} finally Critical(PreviousCritical)
}

; The SDK creates its unsubscribe handle after add_Event returns. Native Close
; can retire the GUI while that call pumps, but cannot close its controller yet.
_LayMgrWeb_Subscribe(Host, Kind, Handler) {
	global _LayMgrWeb_SubscriptionOwner, _LayMgrWeb_MsgSub, _LayMgrWeb_NavSub
	PreviousCritical := Critical("On")
	try {
		if Host.retired || _LayMgrWeb_SubscriptionOwner != Host
				|| !_LayMgrWeb_StartupCurrent(Host.epoch, Host.gui, Host.controller, Host.view)
			return false
		Host.in_flight := true
	} finally Critical(PreviousCritical)
	Subscription := 0, Failed := false, FailureType := ""
	try {
		Subscription := Kind == "message" ? Host.view.WebMessageReceived(Handler)
			: Host.view.NavigationCompleted(Handler)
	} catch Any as Failure {
		Failed := true, FailureType := Type(Failure)
	} finally {
		PreviousCritical := Critical("On")
		try {
			Host.%Kind% := Subscription
			; Host retains the handle before this alias disappears; clearing the
			; alias cannot invoke its destructor inside the short RAM claim.
			Subscription := 0
			Host.in_flight := false
			Current := !Host.retired && _LayMgrWeb_SubscriptionOwner == Host
				&& _LayMgrWeb_StartupCurrent(Host.epoch, Host.gui, Host.controller, Host.view)
			if Current && !Failed {
				if Kind == "message"
					_LayMgrWeb_MsgSub := Host.message
				else
					_LayMgrWeb_NavSub := Host.navigation
			}
		} finally Critical(PreviousCritical)
	}
	if Failed && Current
		_LayMgrWeb_Reset(Host)
	if Host.retired
		_LayMgrWeb_RetryRetiredHosts()
	if Failed
		try LoggerError("LayoutManager", "Browser subscription failed (error_type={1}).", FailureType)
	return !Failed && Current && !Host.retired
}

_LayMgrWeb_QueueRetiredHost(Host) {
	global _LayMgrWeb_RetiredHosts
	PreviousCritical := Critical("On")
	try {
		for Pending in _LayMgrWeb_RetiredHosts
			if Pending == Host
				return
		_LayMgrWeb_RetiredHosts.Push(Host)
	} finally Critical(PreviousCritical)
}

; Close refusals retain the exact controller and HWND, never a pathname-like
; lookup of the current singleton. A successor can be opened independently.
_LayMgrWeb_RetryRetiredHosts() {
	global _LayMgrWeb_RetiredHosts
	PreviousCritical := Critical("On")
	try Pending := _LayMgrWeb_RetiredHosts.Clone()
	finally Critical(PreviousCritical)
	for Host in Pending {
		PreviousCritical := Critical("On")
		try {
			if Host.in_flight || Host.closing
				continue
			Host.closing := true
		} finally Critical(PreviousCritical)
		Settled := false
		try {
			; No local alias may keep either SDK handle beyond controller Close.
			Host.message := 0
			Host.navigation := 0
			if !Host.closed && IsObject(Host.controller) {
				Host.controller.Close()
				Host.closed := true
			}
			if IsObject(Host.gui)
				Host.gui.Destroy()
			Host.gui := 0, Host.controller := 0, Host.view := 0
			Settled := true
		} catch Any as Failure {
			try LoggerWarn("LayoutManager", "Native layout host retirement remains pending (error_type={1}).", Type(Failure))
		} finally {
			PreviousCritical := Critical("On")
			try {
				Host.closing := false
				if Settled {
					Count := _LayMgrWeb_RetiredHosts.Length
					Loop Count {
						Index := Count - A_Index + 1
						if _LayMgrWeb_RetiredHosts[Index] == Host
							_LayMgrWeb_RetiredHosts.RemoveAt(Index)
					}
				}
			} finally Critical(PreviousCritical)
		}
	}
}

_LayMgrWeb_OnWebMessage(SessionEpoch, Handler, Args) {
	global _LayMgrWeb_SessionEpoch
	if (SessionEpoch != _LayMgrWeb_SessionEpoch)
		return
	try Msg := Args.TryGetWebMessageAsString()
	catch as Err {
		LoggerWarn("LayoutManager", "Unreadable layout manager message: {1}", Err.Message)
		return
	}
	try Payload := JsonParse(Msg)
	catch {
		LoggerWarn("LayoutManager", "Refused a layout manager message that is not JSON.")
		return
	}
	SetTimer(_LayMgrWeb_SessionCall.Bind(SessionEpoch, LayoutManager_HandleMessage, Payload), -1)
}

_LayMgrWeb_OnNavigationCompleted(SessionEpoch, Handler, Args) {
	SetTimer(_LayMgrWeb_SessionCall.Bind(SessionEpoch, LayoutManager_HandleMessage, Map("action", "ready")), -1)
}

_LayMgrWeb_SessionCall(SessionEpoch, Callback, Params*) {
	global _LayMgrWeb_SessionEpoch, _LayMgrWeb_ReadyEpoch
	if (SessionEpoch != _LayMgrWeb_SessionEpoch)
		return false
	IsReady := Callback == LayoutManager_HandleMessage && Params.Length > 0
		&& Params[1] is Map && Params[1].Get("action", "") == "ready"
	if IsReady {
		if _LayMgrWeb_ReadyEpoch == SessionEpoch
			return false
		; Claim before dispatch: both native navigation and the page emit ready.
		_LayMgrWeb_ReadyEpoch := SessionEpoch
	}
	; Preserve the scheduling epoch across dependency reads and page snapshots.
	if Callback == LayoutManager_HandleMessage && Params.Length > 0 {
		if Params.Length == 1
			Params.Push(0)
		Params.Push(SessionEpoch)
	}
	try Callback(Params*)
	catch as Err {
		if IsReady && _LayMgrWeb_ReadyEpoch == SessionEpoch
			_LayMgrWeb_ReadyEpoch := 0
		throw Err
	}
	return true
}

; Fire-and-forget push to the page; the window may already be gone.
_LayMgrWeb_Push(FunctionName, Payload, ExpectedEpoch := unset) {
	global _LayMgrWeb_WebView, _LayMgrWeb_SessionEpoch
	if !IsSet(ExpectedEpoch)
		ExpectedEpoch := _LayMgrWeb_SessionEpoch
	if ExpectedEpoch != _LayMgrWeb_SessionEpoch || !IsSet(_LayMgrWeb_WebView)
		return false
	View := _LayMgrWeb_WebView, Epoch := ExpectedEpoch
	Script := "if(window." . FunctionName . ")window." . FunctionName . "(" . _LayMgrWeb_Json(Payload) . ")"
	if Epoch != _LayMgrWeb_SessionEpoch || !IsSet(_LayMgrWeb_WebView) || View != _LayMgrWeb_WebView
		return false
	WebView_RunScriptAsync(View, Script, "LayoutManager")
	return true
}

_LayMgrWeb_OnResize(GuiObj, MinMax, Width, Height) {
	global _LayMgrWeb_Controller
	if (MinMax == -1)
		return
	if IsSet(_LayMgrWeb_Controller)
		try WebView_FitToWindow(_LayMgrWeb_Controller)
}

_LayMgrWeb_Close(Params*) {
	Window := Params.Length && Params[1] is Gui ? Params[1] : 0
	_LayMgrWeb_Reset(0, Window)
}

; Retire the exact logical host before unsubscribe, Close, Hide or Destroy can
; deliver another public opening. A pending add_Event keeps its HWND alive.
_LayMgrWeb_Reset(ExpectedHost := 0, ExpectedWindow := 0) {
	global _LayMgrWeb_Gui, _LayMgrWeb_Controller, _LayMgrWeb_WebView, _LayMgrWeb_MsgSub, _LayMgrWeb_NavSub
	global _LayMgrWeb_ResetDone, _LayMgrWeb_SessionEpoch, _LayMgrWeb_PresentationDeps, _LayMgrWeb_SubscriptionOwner
	PreviousCritical := Critical("On")
	try {
		if _LayMgrWeb_ResetDone
			return
		if IsObject(ExpectedWindow) && _LayMgrWeb_Gui != ExpectedWindow
			return
		if IsObject(ExpectedHost) && (_LayMgrWeb_SubscriptionOwner != ExpectedHost
				|| !_LayMgrWeb_StartupCurrent(ExpectedHost.epoch, ExpectedHost.gui, ExpectedHost.controller, ExpectedHost.view))
			return
		Host := IsObject(_LayMgrWeb_SubscriptionOwner) ? _LayMgrWeb_SubscriptionOwner
			: {epoch: _LayMgrWeb_SessionEpoch, gui: _LayMgrWeb_Gui, controller: 0, view: 0,
				message: 0, navigation: 0, in_flight: false, retired: false, closing: false, closed: false}
		if IsSet(_LayMgrWeb_Controller)
			Host.controller := _LayMgrWeb_Controller
		if IsSet(_LayMgrWeb_WebView)
			Host.view := _LayMgrWeb_WebView
		if IsSet(_LayMgrWeb_MsgSub)
			Host.message := _LayMgrWeb_MsgSub
		if IsSet(_LayMgrWeb_NavSub)
			Host.navigation := _LayMgrWeb_NavSub
		Presentation := _LayMgrWeb_PresentationDeps
		Host.retired := true
		_LayMgrWeb_ResetDone := true
		_LayMgrWeb_SessionEpoch += 1
		_LayMgrWeb_Gui := 0, _LayMgrWeb_SubscriptionOwner := 0, _LayMgrWeb_PresentationDeps := 0
		_LayMgrWeb_Controller := unset, _LayMgrWeb_WebView := unset
		_LayMgrWeb_MsgSub := unset, _LayMgrWeb_NavSub := unset
	} finally Critical(PreviousCritical)
	_LayMgrWeb_QueueRetiredHost(Host)
	if IsObject(Host.gui)
		try Host.gui.Hide()
	_LayMgrWeb_RetryRetiredHosts()
}

; Snapshot both typed variant and independent source/layer intent without mutating them.
_LayMgrWeb_BuiltinVariantSnapshot(Path) {
	Snapshot := Map("path", Path, "valid", false, "presence", false, "content", "", "values", Map())
	try {
		Snapshot["presence"] := FSStrictExists(Path)
		Snapshot["content"] := Snapshot["presence"] ? FSReadUtf8Exact(Path) : ""
		if !(Snapshot["content"] is String)
			return Snapshot
		Document := TOML_ParseDocument(Snapshot["content"])
		Legacy := _TOML_DocumentLookup(Document, ["layout", "ergopti_plus"])
		if Legacy["found"] || Legacy["blocked"]
			return Snapshot
		for Field in [ConfigKey.LAYOUT_ERGOPTI_VARIANT, ConfigKey.LAYOUT_EMULATED_LAYOUT, ConfigKey.LAYOUT_ERGOPTI_BASE,
			ConfigKey.LAYOUT_ERGOPTI_ALT_GR, "category_enabled.layout"] {
			Read := _TOML_DocumentLookup(Document, StrSplit(Field, "."))
			if Read["blocked"]
				return Snapshot
			Value := Read["found"] ? Read["value"] : ManifestDefaultFor(Field)
			if Field == ConfigKey.LAYOUT_ERGOPTI_BASE || Field == ConfigKey.LAYOUT_ERGOPTI_ALT_GR || Field == "category_enabled.layout" {
				if Read["found"] && !(Value is TOML_Bool)
					return Snapshot
				if Value is TOML_Bool
					Value := Value.Value
			} else if Field == ConfigKey.LAYOUT_ERGOPTI_VARIANT {
				if !(Value is String) || (StrCompare(Value, "none", true) != 0 && StrCompare(Value, "ergopti", true) != 0 && StrCompare(Value, "ergopti_plus", true) != 0)
					return Snapshot
			} else if !(Value is String) || (Value != "" && !LayoutRegistry_IsValidId(Value))
				return Snapshot
			Snapshot["values"][Field] := Value
		}
		; The recent layouts a selection moves its layout to the head of: a list in
		; another shape is outdated, read as none and replaced by the selection.
		Recents := _TOML_DocumentLookup(Document, StrSplit(ConfigKey.LAYOUT_EMULATED_LAYOUT_RECENTS, "."))
		if Recents["blocked"]
			return Snapshot
		Snapshot["recents"] := Recents["found"] && EmulationRecents_IsValid(Recents["value"]) ? Recents["value"] : []
		Snapshot["valid"] := _TOML_WriteSourceMatches(Path, Snapshot["presence"], Snapshot["content"])
	} catch {
		Snapshot["valid"] := false
	}
	return Snapshot
}
