; layouts/ui/layout_manager/editor_window.ahk

; ==============================================================================
; MODULE: Layout Editor Window (WebView2 host)
; DESCRIPTION:
; Hosts the unified layout editor alone in its own window
; (_shared/ui/layout_editor_window), as macOS and Linux do: the menu's « Create
; or edit a layout… » and the layout manager's « Layout editor » button open
; it. The editor's actions are answered by the layout manager's own handler
; (LayoutManager_HandleEditorAction in init.ahk), so both windows apply the
; same rules.
;
; FEATURES & RATIONALE:
; 1. WebViewHost singleton under the manifest id layout_editor_window (named in
;    the one TryOpen call, which reads its size from apps.manifest.json): a
;    second request brings the open editor to the front and keeps its unsaved
;    work.
; 2. On ready the page receives initData (its strings, the platform, the
;    host's capabilities), then the last saved source with the editor's
;    strings (sourceData), since this host does not seed window._i18n_strings.
; 3. An install or an emulation from the editor refreshes an open layout
;    manager window, which lists the composed layout.
; 4. The editor's downloads (XKB archive, KLC, DLL images, macOS bundle) are
;    built in the page with the export data the app ships; source_export hands
;    their bytes to SourceStore_Export, which writes them to the Downloads folder.
; 5. Ergopti Studio reads the user's own typing (keystats_ngrams), only when the
;    user asks: a keystats worker projects the local store read only
;    (KLPF_RequestStudio, mode "studio") and its JSON is pushed to this window
;    alone as keystatsNgrams; an absent store or a failed read answers with the
;    refusal codes of _shared/metrics/data/studio_ngrams.json. The last complete
;    read is saved in the keystats cache folder (KLR_StudioSnapshotWrite) and
;    pushed at once when a window opens, before the worker's fresh read.
; 6. « Typed with the Ergopti+ shortcuts » reads a built-in corpus's text, which
;    the app does not ship: the host downloads it from the repository's static
;    folder through the layout registry's WinHTTP owner into its cache folder,
;    named by its SHA-256, and the page checks it (studio_corpus_text, as the
;    macOS and Linux hosts do with _shared/layouts/engine/composer/studio_corpus_text.lua).
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\_generated\identifiers.ahk

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ State and actions =======
; ====================================
; ====================================

; The only actions the page may send (the page declares the same list;
; tools/test/test-layout-manager-page.cjs pins both).
; The last complete Ergopti Studio projection: Map("stamp", "json"), or 0.
global _LayEdWin_StudioCache := 0

global LAYOUT_EDITOR_WINDOW_ACTIONS := Map("ready", true, "close", true,
	"composer_open", true, "composer_save", true, "composer_emulate", true,
	"source_open", true, "source_save", true, "source_pick", true, "source_saved", true, "source_export", true,
	"nav_save", true, "keystats_ngrams", true, "open_link", true,
	"studio_layouts", true, "studio_layout_save", true, "studio_layout_remove", true, "studio_corpus", true,
	"studio_profile_load", true, "studio_profile_save", true, "studio_workspace_load", true,
	"studio_workspace_save", true, "studio_hotstrings", true, "studio_corpus_text", true, "lua_export", true,
	"kbd_setup_stub", true)
; A catalogue section id the Studio sends (« group.section »); how many one read may
; name is _shared/hotstrings/data/studio_hotstrings.json's max_sections.
global LAYOUT_EDITOR_STUDIO_SECTION_PATTERN := "D)^[a-z0-9_]+\.[a-z0-9_]+$"
; The reads waiting for one built-in corpus text download, by cache file: Path -> [OnDone, ...].
global _LayEdWin_CorpusWaiting := Map()





; ==========================
; ==========================
; ======= 2/ Actions =======
; ==========================
; ==========================

/**
 * The translated strings the page shows itself (strings.json next to the page).
 * @returns {Map} Key -> translation.
 */
LayoutEditorWindow_Strings() {
	global _SharedDir
	Path := _SharedDir . "\ui\layout_editor_window\strings.json"
	Text := FSRead(Path)
	if !(Text is String)
		throw Error("Cannot read " . Path)
	Strings := Map()
	for Key in JsonParse(Text)["keys"]
		Strings[Key] := t(Key)
	return Strings
}

/**
 * Handles one message of the layout editor window.
 * @param {Map} Payload - Decoded message.
 * @param {Map} Deps - "push" (FunctionName, Payload), "local_dir", "close" and
 *   the ports LayoutManager_HandleEditorAction takes.
 * @returns {Boolean} Whether the message was accepted.
 */
LayoutEditorWindow_HandleMessage(Payload, Deps) {
	global LAYOUT_EDITOR_WINDOW_ACTIONS
	if !(Payload is Map) || !(Payload.Get("action", 0) is String)
			|| !LAYOUT_EDITOR_WINDOW_ACTIONS.Has(Payload["action"]) {
		LoggerWarn("LayoutEditorWindow", "Refused a layout editor message outside the allowlist.")
		return false
	}
	Action := Payload["action"]
	if (Action == "ready") {
		Deps["push"].Call("initData", Map("strings", LayoutEditorWindow_Strings(),
			"state", LayoutManager_PageState(Deps["local_dir"], Deps.Get("registry", 0)),
			"source_editor", LayMgrJsonBool_Of(true), "source_pick", LayMgrJsonBool_Of(false),
			"nav_apply", LayMgrJsonBool_Of(true), "emulate", LayMgrJsonBool_Of(true),
			"source_export", LayMgrJsonBool_Of(true), "source_saved", LayMgrJsonBool_Of(true), "keystats", LayMgrJsonBool_Of(true),
			"studio_store", LayMgrJsonBool_Of(true), "studio_workspace", LayMgrJsonBool_Of(true),
			"lua_export", LayMgrJsonBool_Of(LayoutEditorWindow_LuaExportHost(Deps["vendor_dir"]) is Map),
			"setup_stub", LayMgrJsonBool_Of(true), "studio_hotstrings", LayMgrJsonBool_Of(true),
			"studio_corpus_text", LayMgrJsonBool_Of(true)))
		return LayoutManager_HandleEditorAction("source_open", Map("action", "source_open"), Deps)
	}
	if (Action == "close") {
		Deps["close"].Call()
		return true
	}
	if (Action == "keystats_ngrams")
		return LayoutEditorWindow_ReadKeystats(Deps)
	if (Action == "source_saved")
		return LayoutEditorWindow_SavedSources(Payload, Deps)
	if (Action == "studio_layouts" || Action == "studio_layout_save" || Action == "studio_layout_remove")
		return LayoutEditorWindow_StudioLayouts(Action, Payload, Deps)
	if (Action == "studio_corpus")
		return LayoutEditorWindow_StudioCorpus(Payload, Deps)
	if (Action == "studio_profile_load" || Action == "studio_profile_save")
		return LayoutEditorWindow_StudioProfile(Action, Payload, Deps)
	if (Action == "studio_workspace_load" || Action == "studio_workspace_save")
		return LayoutEditorWindow_StudioWorkspace(Action, Payload, Deps)
	if (Action == "studio_hotstrings")
		return LayoutEditorWindow_StudioHotstrings(Payload, Deps)
	; The app ships no corpus text: the host downloads the one the Studio asks for.
	if (Action == "studio_corpus_text")
		return LayoutEditorWindow_StudioCorpusText(Payload, Deps)
	; The downloads' export adapter runs in the host's Lua, as on macOS and Linux:
	; here the shipped export step executable. initData offers lua_export only
	; when that executable matches its identity; until then the page keeps fengari.
	if (Action == "lua_export")
		return LayoutEditorWindow_LuaExport(Payload, Deps)
	; The Windows package's generic installer is a file of the app, read here
	; and handed to the page, never bytes inside one of its scripts.
	if (Action == "kbd_setup_stub")
		return LayoutEditorWindow_SetupStub(Payload, Deps)
	; The Studio's analysis panels open their « i » links in the system browser:
	; an https URL only.
	if (Action == "open_link") {
		Url := Payload.Get("url", "")
		if !(Url is String) || !RegExMatch(Url, "D)^https://\S+$") {
			LoggerWarn("LayoutEditorWindow", "Refused a Studio link that is not an https URL.")
			return false
		}
		return Deps["open_url"].Call(Url)
	}
	return LayoutManager_HandleEditorAction(Action, Payload, Deps)
}

/**
 * Reads Ergopti Studio's « My typing » counts for this window. The keystats
 * journals are never written: a worker projects them read only, and its staged
 * JSON goes to this window alone. The last complete read is also saved in the
 * keystats cache folder, so a later window (after a restart too) shows it at
 * once, then the fresh read when its worker ends: the page answers twice.
 * @param {Map} Deps - "metrics_dir", "stamp" (MetricsDir), "request_studio"
 *   (MetricsDir, OnTerminal), "push_raw" (FunctionName, Json), "read_stage" (Path),
 *   "read_snapshot" (MetricsDir) and "write_snapshot" (MetricsDir, Stamp, Json)
 *   (KLR_StudioSnapshot*), "purge_generation" () (KL_MetricsPurgeGeneration).
 * @returns {Boolean} Whether the read was accepted.
 */
LayoutEditorWindow_ReadKeystats(Deps) {
	global _LayEdWin_StudioCache
	Codes := KLR_StudioContract()["codes"]
	MetricsDir := Deps["metrics_dir"]
	if (MetricsDir == "") || !DirExist(MetricsDir) {
		_LayEdWin_StudioCache := 0
		_LayEdWin_PushRefusal(Deps, Codes["absent"])
		return true
	}
	; An unchanged keystats folder answers from the last projection, at once.
	Stamp := Deps["stamp"].Call(MetricsDir)
	if (Stamp != "") && (_LayEdWin_StudioCache is Map) && (_LayEdWin_StudioCache["stamp"] == Stamp) {
		_LayEdWin_PushNgrams(Deps, _LayEdWin_StudioCache["json"])
		return true
	}
	; The saved read first: « My typing » is the default corpus and must not
	; wait for the worker, which replays what was typed since (30 s and more
	; measured on a 1.1 GB reader image).
	Saved := 0
	try Saved := Deps["read_snapshot"].Call(MetricsDir)
	catch as Err
		LoggerError("LayoutEditorWindow", "The saved Ergopti Studio read is ignored: {1}", Err.Message)
	if (Saved is Map) {
		_LayEdWin_PushNgrams(Deps, Saved["json"])
		if (Stamp != "") && (Saved["stamp"] == Stamp) {
			_LayEdWin_StudioCache := Saved
			return true
		}
	}
	Generation := Deps["purge_generation"].Call()
	return Deps["request_studio"].Call(MetricsDir,
		_LayEdWin_OnStudioTerminal.Bind(Deps, Codes, MetricsDir, Stamp, Generation))
}

; The worker's one terminal: its staged JSON, read before the stage is deleted.
_LayEdWin_OnStudioTerminal(Deps, Codes, MetricsDir, Stamp, Generation, Status, Stage) {
	global _LayEdWin_StudioCache
	if (Status != "ok") || (Stage == "") {
		LoggerWarn("LayoutEditorWindow", "Ergopti Studio could not read the typing statistics ({1}).", Status)
		_LayEdWin_PushRefusal(Deps, Codes["unreadable"])
		return
	}
	Json := Deps["read_stage"].Call(Stage)
	if !(Json is String) || (SubStr(Json, 1, 1) != "{") {
		LoggerError("LayoutEditorWindow", "The Ergopti Studio projection staged no JSON object.")
		_LayEdWin_PushRefusal(Deps, Codes["unreadable"])
		return
	}
	; A metrics purge that overlapped the read may have run after the worker read
	; what it deletes: that read is neither shown, kept nor saved; read again.
	if (Deps["purge_generation"].Call() != Generation) {
		LoggerInfo("LayoutEditorWindow", "A metrics purge overlapped the Ergopti Studio read; reading the typing statistics again.")
		_LayEdWin_StudioCache := 0
		LayoutEditorWindow_ReadKeystats(Deps)
		return
	}
	_LayEdWin_StudioCache := Stamp != "" ? Map("stamp", Stamp, "json", Json) : 0
	_LayEdWin_PushNgrams(Deps, Json)
	if (Stamp == "")
		return
	Saved := false
	try Saved := Deps["write_snapshot"].Call(MetricsDir, Stamp, Json)
	catch as Err {
		LoggerError("LayoutEditorWindow", "The Ergopti Studio read could not be saved: {1}", Err.Message)
		return
	}
	if !Saved
		LoggerError("LayoutEditorWindow", "The Ergopti Studio read could not be saved in the keystats cache folder.")
}

; Hands one projection JSON (encoded by SQLite, never re-parsed) to the page.
_LayEdWin_PushNgrams(Deps, Json) {
	Deps["push_raw"].Call("keystatsNgrams", '{"ok":true,"ngrams":' . Json . "}")
}

/**
 * Answers source_saved { request [, filename] } with sourceSaved { request,
 * ok, sources | filename, text | code, detail }: the sources the editor saved,
 * or one of them, for the « Start from » panel
 * (_shared/layouts/engine/manager_bridge.lua handle_saved).
 * @param {Map} Payload - The message; request is the page's request number.
 * @param {Map} Deps - "push" (FunctionName, Payload), "config_dir" and
 *   optionally "source_ports".
 * @returns {Boolean} Whether the message was accepted.
 */
LayoutEditorWindow_SavedSources(Payload, Deps) {
	Request := Payload.Get("request", 0), Name := Payload.Get("filename", "")
	if !(Request is Integer) || Request < 1 || !(Name is String) {
		LoggerWarn("LayoutEditorWindow", "Refused a saved layouts request without its request number.")
		return false
	}
	Settings := SourceStore_SharedSettings(), Ports := Deps.Get("source_ports", 0)
	Answer := Map("request", Request, "ok", LayMgrJsonBool_Of(true))
	try {
		if (Name != "") {
			Answer["text"] := SourceStore_SavedText(Settings, Deps["config_dir"], Name, Ports)
			Answer["filename"] := Name
		} else {
			Answer["sources"] := []
			for Entry in SourceStore_Saved(Settings, Deps["config_dir"], "", Ports)
				Answer["sources"].Push(Map("file", Entry["file"], "name", Entry["name"]))
		}
	} catch as Err {
		LoggerError("LayoutEditorWindow", "The saved layout sources cannot be read: {1}.", Err.Message)
		Answer := Map("request", Request, "ok", LayMgrJsonBool_Of(false),
			"code", Settings["failures"]["saved"], "detail", Err.Message)
	}
	return Deps["push"].Call("sourceSaved", Answer)
}

/**
 * Answers one of the Studio's personal-layout messages (the Comparer's
 * LAYOUT_ANALYSIS_HOST.store), through StudioStore_* (source_store.ahk).
 * @param {String} Action - studio_layouts, studio_layout_save or studio_layout_remove.
 * @param {Map} Payload - The message; request is the page's request number.
 * @param {Map} Deps - "push" (FunctionName, Payload),
 *   "config_dir" and optionally "studio_ports" (the store's file ports).
 * @returns {Boolean} Whether the message was accepted.
 */
LayoutEditorWindow_StudioLayouts(Action, Payload, Deps) {
	Request := Payload.Get("request", 0)
	if !(Request is Integer) || Request < 1 {
		LoggerWarn("LayoutEditorWindow", "Refused an Ergopti Studio layout message without its request number.")
		return false
	}
	Settings := StudioStore_SharedSettings()
	Ports := Deps.Get("studio_ports", 0)
	if (Action == "studio_layouts") {
		Result := StudioStore_List(Settings, Deps["config_dir"], Ports)
		Answer := Map("request", Request, "ok", LayMgrJsonBool_Of(Result["ok"]))
		if Result["ok"]
			Answer["layouts"] := Result["layouts"]
		else
			Answer["code"] := Result["code"], Answer["detail"] := Result["detail"]
		return Deps["push"].Call("studioLayouts", Answer)
	}
	Result := (Action == "studio_layout_save")
		? StudioStore_Save(Settings, Deps["config_dir"], Payload, Ports)
		: StudioStore_Remove(Settings, Deps["config_dir"], Payload, Ports)
	Answer := Map("request", Request, "ok", LayMgrJsonBool_Of(Result["ok"]), "detail", Result.Get("detail", ""))
	if !Result["ok"]
		Answer["code"] := Result["code"]
	return Deps["push"].Call("studioLayoutResult", Answer)
}

/**
 * Runs one built-in corpus's generated tables in the Studio page, then
 * answers studioCorpus (the Comparer's LAYOUT_ANALYSIS_HOST.loadCorpus) with
 * what the page did: ok once the tables ran to their end, the corpus failure
 * code when the page could not run them, as macOS and Linux answer a script
 * their webview refused (_shared/layouts/engine/manager_bridge.lua).
 * @param {Map} Payload - { request, id }.
 * @param {Map} Deps - "push", "run_script" (Text, OnResult(Succeeded, Result)),
 *   "shared_dir" and optionally "studio_ports".
 * @returns {Boolean} Whether the message was accepted.
 */
LayoutEditorWindow_StudioCorpus(Payload, Deps) {
	Request := Payload.Get("request", 0)
	if !(Request is Integer) || Request < 1 {
		LoggerWarn("LayoutEditorWindow", "Refused an Ergopti Studio corpus request without its request number.")
		return false
	}
	Settings := StudioStore_SharedSettings()
	Result := StudioStore_Corpus(Settings, Deps["shared_dir"], Payload, Deps.Get("studio_ports", 0))
	if !Result["ok"]
		return Deps["push"].Call("studioCorpus", Map("request", Request, "ok", LayMgrJsonBool_Of(false),
			"code", Result["code"], "detail", Result["detail"]))
	; The tables end on a last value: WebView2 answers it once they ran to their
	; end, and null when they threw or did not parse.
	Code := Settings["failures"]["corpus"]
	Id := Payload["id"]
	Deps["run_script"].Call(Result["text"] . "`n;true",
		(Succeeded, Value) => _LayEdWin_CorpusSettled(Deps, Request, Id, Code, Succeeded && Value == "true"))
	return true
}

; Answers studioCorpus once the page ran, or could not run, a corpus's tables.
_LayEdWin_CorpusSettled(Deps, Request, Id, Code, Ran) {
	if Ran
		return Deps["push"].Call("studioCorpus", Map("request", Request, "ok", LayMgrJsonBool_Of(true)))
	LoggerError("LayoutEditorWindow", "The Ergopti Studio page could not run the tables of the corpus {1}.", Id)
	return Deps["push"].Call("studioCorpus", Map("request", Request, "ok", LayMgrJsonBool_Of(false),
		"code", Code, "detail", "the page refused the corpus script"))
}

/**
 * Answers the editor's request for the generic Windows layout installer
 * (StudioStore_SetupStub, source_store.ahk) with kbdSetupStub {request, ok,
 * data} or {request, ok false, code, detail}.
 * @param {Map} Payload - { request }.
 * @param {Map} Deps - "push", "shared_dir" and optionally "studio_ports".
 * @returns {Boolean} Whether the message was accepted.
 */
LayoutEditorWindow_SetupStub(Payload, Deps) {
	Request := Payload.Get("request", 0)
	if !(Request is Integer) || Request < 1 {
		LoggerWarn("LayoutEditorWindow", "Refused a Windows installer request without its request number.")
		return false
	}
	Result := StudioStore_SetupStub(StudioStore_SharedSettings(), Deps["shared_dir"], Deps.Get("studio_ports", 0))
	if !Result["ok"]
		return Deps["push"].Call("kbdSetupStub", Map("request", Request, "ok", LayMgrJsonBool_Of(false),
			"code", Result["code"], "detail", Result["detail"]))
	return Deps["push"].Call("kbdSetupStub", Map("request", Request, "ok", LayMgrJsonBool_Of(true),
		"data", Result["data"]))
}

/**
 * The built-in corpus text fields of the studio table of the layout defaults,
 * checked as the macOS and Linux hosts check them (studio_corpus_text.lua).
 * @returns {Map} folder, cache_folder, max_bytes and failure.
 */
LayoutEditorWindow_CorpusTextSettings() {
	static Settings := 0
	if Settings is Map
		return Settings
	Studio := _LayoutRegistryReadJson("layouts\data\defaults.json")["studio"]
	if !(Studio.Get("corpus_text_cache_folder", 0) is String)
			|| !RegExMatch(Studio["corpus_text_cache_folder"], "D)^[a-z0-9_]+$")
		throw ValueError("layouts defaults: studio.corpus_text_cache_folder is not a plain name")
	; A text's path is its public URL, corpus/<file>: the repository folder it is
	; downloaded from is the parent of the paths manifest's corpus folder.
	if !RegExMatch(RepoPaths.Ids["corpus"], "^(.+)/corpus$", &CorpusParent)
		throw ValueError("the paths manifest's corpus folder is not named corpus")
	MaxBytes := Studio.Get("max_corpus_text_bytes", 0)
	if !(MaxBytes is Integer) || MaxBytes <= 0
		throw ValueError("layouts defaults: studio.max_corpus_text_bytes is not a positive integer")
	Failure := Studio["failures"].Get("corpus_text", "")
	if !(Failure is String) || !RegExMatch(Failure, "D)^[a-z_]+$")
		throw ValueError("layouts defaults: studio.failures.corpus_text names no refusal code")
	Settings := Map("folder", CorpusParent[1], "cache_folder", Studio["corpus_text_cache_folder"],
		"max_bytes", MaxBytes, "failure", Failure)
	return Settings
}

/**
 * Checks one built-in corpus text request of the page: a .txt or .tsv file
 * under corpus/, a lower case SHA-256 and a size within the defaults' bound.
 * @param {Map} Settings - From LayoutEditorWindow_CorpusTextSettings.
 * @param {Map} Payload - { path, sha256, bytes, refresh }.
 * @returns {Map|String} Map(path, sha256, bytes, ext, refresh), or why it is refused.
 */
LayoutEditorWindow_CheckCorpusText(Settings, Payload) {
	Path := Payload.Get("path", 0)
	if !(Path is String) || !RegExMatch(Path, "D)^corpus/[A-Za-z0-9_\-/.]+\.(txt|tsv)$", &Match)
			|| InStr(Path, "..") || InStr(Path, "//")
		return "the path does not name a corpus text"
	Sha256 := Payload.Get("sha256", 0)
	if !(Sha256 is String) || !RegExMatch(Sha256, "D)^[0-9a-f]{64}$")
		return "the SHA-256 is not 64 lower case hex digits"
	Bytes := Payload.Get("bytes", 0)
	if !(Bytes is Integer) || Bytes < 1 || Bytes > Settings["max_bytes"]
		return "the size is not a whole number within the corpus text bound"
	Refresh := Payload.Get("refresh", false)
	if !(Refresh is Integer) || (Refresh != 0 && Refresh != 1)
		return "refresh is not a boolean"
	return Map("path", Path, "sha256", Sha256, "bytes", Bytes, "ext", Match[1], "refresh", Refresh == 1)
}

/**
 * Answers the Studio's request for a built-in corpus's text (the Comparer's
 * LAYOUT_ANALYSIS_HOST.loadCorpusText) with studioCorpusText {request, ok, data}
 * (base64) or {request, ok false, code, detail}; the page checks the bytes
 * against the size and SHA-256 the codegen pinned.
 * @param {Map} Payload - { request, path, sha256, bytes, refresh }.
 * @param {Map} Deps - "push" and optionally "read_corpus_text" (Settings, Text,
 *   OnDone) and "corpus_ports" (LayoutEditorWindow_ReadCorpusText's ports).
 * @returns {Boolean} Whether the message was accepted.
 */
LayoutEditorWindow_StudioCorpusText(Payload, Deps) {
	Request := Payload.Get("request", 0)
	if !(Request is Integer) || Request < 1 {
		LoggerWarn("LayoutEditorWindow", "Refused a built-in corpus text request without its request number.")
		return false
	}
	Settings := LayoutEditorWindow_CorpusTextSettings()
	Answer(Ok, DataOrCode, Detail := "") {
		if Ok
			return Deps["push"].Call("studioCorpusText", Map("request", Request, "ok", LayMgrJsonBool_Of(true),
				"data", DataOrCode))
		return Deps["push"].Call("studioCorpusText", Map("request", Request, "ok", LayMgrJsonBool_Of(false),
			"code", DataOrCode, "detail", Detail))
	}
	Text := LayoutEditorWindow_CheckCorpusText(Settings, Payload)
	if !(Text is Map) {
		LoggerWarn("LayoutEditorWindow", "Refused a built-in corpus text request: {1}.", Text)
		return Answer(false, Settings["failure"], Text)
	}
	if Deps.Has("read_corpus_text")
		Deps["read_corpus_text"].Call(Settings, Text, Answer)
	else
		LayoutEditorWindow_ReadCorpusText(Settings, Text, Answer, Deps.Get("corpus_ports", 0))
	return true
}

/**
 * Reads a built-in corpus's text: the cache file of the right size
 * (<cache>\<cache_folder>\<sha256>.<ext>), else (or with refresh) a download
 * from the repository's static folder on the registry's branch to a temporary
 * file, stopped past the size the page asked for, checked for its size and
 * renamed into place. Two reads of one text share one download.
 * @param {Map} Settings - From LayoutEditorWindow_CorpusTextSettings.
 * @param {Map} Text - From LayoutEditorWindow_CheckCorpusText.
 * @param {Func} OnDone - OnDone(true, Base64) or OnDone(false, Code, Detail).
 * @param {Map} Ports - "cache_dir" () => folder with its trailing backslash,
 *   "url" (Folder, Path) and "request" (LayoutRegistry_Request's arguments);
 *   the cache folder, LayoutRegistry_RawUrlIn and LayoutRegistry_Request by default.
 */
LayoutEditorWindow_ReadCorpusText(Settings, Text, OnDone, Ports := 0) {
	global _LayEdWin_CorpusWaiting, LAYOUT_REGISTRY_USER_AGENT
	Defaults := Map("cache_dir", AppFoldersCacheDir, "url", LayoutRegistry_RawUrlIn, "request", LayoutRegistry_Request)
	if Ports is Map
		for Name, Port in Ports
			Defaults[Name] := Port
	Folder := Defaults["cache_dir"].Call() . Settings["cache_folder"] . "\"
	CachePath := Folder . Text["sha256"] . "." . Text["ext"]
	if _LayEdWin_CorpusWaiting.Has(CachePath) {
		_LayEdWin_CorpusWaiting[CachePath].Push(OnDone)
		return
	}
	if !Text["refresh"] && FSSize(CachePath) == Text["bytes"] {
		try {
			Bytes := FSReadBytesStrict(CachePath)
			if Bytes.Size == Text["bytes"] {
				OnDone.Call(true, CryptoBase64Encode(Bytes))
				return
			}
		} catch as Err
			LoggerWarn("LayoutEditorWindow", "The cached built-in corpus text {1} is unreadable: {2}.", CachePath, Err.Message)
		LoggerWarn("LayoutEditorWindow", "The cached built-in corpus text {1} is downloaded again.", CachePath)
	}
	_LayEdWin_CorpusWaiting[CachePath] := [OnDone]
	Settle(Ok, DataOrDetail) {
		global _LayEdWin_CorpusWaiting
		Waiting := _LayEdWin_CorpusWaiting.Has(CachePath) ? _LayEdWin_CorpusWaiting.Delete(CachePath) : []
		for Callback in Waiting {
			if Ok
				Callback.Call(true, DataOrDetail)
			else
				Callback.Call(false, Settings["failure"], DataOrDetail)
		}
	}
	; A missing network is no fault (maintainer report 2026-12-18): INFO, proven
	; only by the request's managed-network report.
	Fail(Detail, NetworkKind := "") {
		LogFailure := NetworkKind == "offline" ? LoggerInfo : LoggerError
		LogFailure("LayoutEditorWindow", "The built-in corpus text {1} was not downloaded: {2}.", Text["path"], Detail)
		Settle(false, Detail)
	}
	Url := Defaults["url"].Call(Settings["folder"], Text["path"])
	Partial := CachePath . ".download"
	LoggerStart("LayoutEditorWindow", "Downloading the built-in corpus text {1}.", Text["path"])
	try {
		DirCreate(Folder)
		if !FSDelete(CachePath) || !FSDelete(Partial)
			throw Error("cannot clear the previous copy of " . CachePath)
	} catch as Err {
		Fail(Err.Message)
		return
	}
	Downloaded(Status, Etag, Err, OutputOwner) {
		if (Status != 200)
			return Fail((Status == 0 ? Err : "HTTP " . Status) . " (" . Url . ")",
				LayoutRegistry_NetworkKind(OutputOwner, () => _LayEdWin_CorpusWaiting.Has(CachePath)))
		Size := FSSize(OutputOwner.Path)
		if (Size != Text["bytes"])
			return Fail(Format("{1} has {2} bytes instead of {3}", Url, Size, Text["bytes"]))
		if !OutputOwner.Publish(CachePath)
			return Fail("cannot rename the download into " . CachePath)
		try Bytes := FSReadBytesStrict(CachePath)
		catch as ReadErr
			return Fail(CachePath . " could not be read: " . ReadErr.Message)
		if (Bytes.Size != Text["bytes"])
			return Fail(CachePath . " changed after its download")
		LoggerSuccess("LayoutEditorWindow", "Downloaded the built-in corpus text {1} ({2} bytes).", Text["path"], Bytes.Size)
		Settle(true, CryptoBase64Encode(Bytes))
	}
	Defaults["request"].Call(Url, Partial, Map("User-Agent", LAYOUT_REGISTRY_USER_AGENT),
		LayoutRegistry_Settings()["download_timeout_sec"] * 1000, Text["bytes"], 0, Downloaded)
}

/**
 * Answers the Comparer's fingering profile messages (store.loadProfile and
 * store.saveProfile), through StudioStore_Profile* (source_store.ahk).
 * @param {String} Action - studio_profile_load or studio_profile_save.
 * @param {Map} Payload - { request } and, to save, { text } or { reset: true }.
 * @param {Map} Deps - "push", "config_dir" and optionally "studio_ports".
 * @returns {Boolean} Whether the message was accepted.
 */
LayoutEditorWindow_StudioProfile(Action, Payload, Deps) {
	Request := Payload.Get("request", 0)
	if !(Request is Integer) || Request < 1 {
		LoggerWarn("LayoutEditorWindow", "Refused an Ergopti Studio profile message without its request number.")
		return false
	}
	Settings := StudioStore_SharedSettings()
	Ports := Deps.Get("studio_ports", 0)
	if (Action == "studio_profile_load") {
		Result := StudioStore_ProfileLoad(Settings, Deps["config_dir"], Ports)
		Answer := Map("request", Request, "ok", LayMgrJsonBool_Of(Result["ok"]))
		if !Result["ok"]
			Answer["code"] := Result["code"], Answer["detail"] := Result["detail"]
		else if (Result["profile"] != "")
			Answer["profile"] := Result["profile"]
		return Deps["push"].Call("studioProfile", Answer)
	}
	Result := StudioStore_ProfileSave(Settings, Deps["config_dir"], Payload, Ports)
	Answer := Map("request", Request, "ok", LayMgrJsonBool_Of(Result["ok"]), "detail", Result["detail"])
	if !Result["ok"]
		Answer["code"] := Result["code"]
	return Deps["push"].Call("studioProfileResult", Answer)
}

/**
 * Answers the editor's workspace messages (its tabs and their unsaved edits,
 * layout_editor/workspace.js), through StudioStore_Workspace* (source_store.ahk).
 * @param {String} Action - studio_workspace_load or studio_workspace_save.
 * @param {Map} Payload - { request } and, to save, { text }.
 * @param {Map} Deps - "push", "config_dir" and optionally "studio_ports".
 * @returns {Boolean} Whether the message was accepted.
 */
LayoutEditorWindow_StudioWorkspace(Action, Payload, Deps) {
	Request := Payload.Get("request", 0)
	if !(Request is Integer) || Request < 1 {
		LoggerWarn("LayoutEditorWindow", "Refused an Ergopti Studio workspace message without its request number.")
		return false
	}
	Settings := StudioStore_SharedSettings()
	Ports := Deps.Get("studio_ports", 0)
	if (Action == "studio_workspace_load") {
		Result := StudioStore_WorkspaceLoad(Settings, Deps["config_dir"], Ports)
		Answer := Map("request", Request, "ok", LayMgrJsonBool_Of(Result["ok"]))
		if !Result["ok"]
			Answer["code"] := Result["code"], Answer["detail"] := Result["detail"]
		else if (Result["workspace"] != "")
			Answer["workspace"] := Result["workspace"]
		return Deps["push"].Call("studioWorkspace", Answer)
	}
	; A workspace is never reset from the page: only a text is saved.
	Result := StudioStore_WorkspaceSave(Settings, Deps["config_dir"], Map("text", Payload.Get("text", 0)), Ports)
	Answer := Map("request", Request, "ok", LayMgrJsonBool_Of(Result["ok"]), "detail", Result["detail"])
	if !Result["ok"]
		Answer["code"] := Result["code"]
	return Deps["push"].Call("studioWorkspaceResult", Answer)
}

_LayEdWin_PushRefusal(Deps, Code) {
	Deps["push_raw"].Call("keystatsNgrams", '{"ok":false,"code":' . JsonStringLiteral(Code) . "}")
}

/**
 * The editor's export step host this build ships (windows/platform/script_native/ergopti_lua_export.c,
 * committed with its identity in vendor/ by the same path as the PAC evaluator),
 * checked against that identity's SHA-256 before it is offered or run.
 * @param {String} VendorDir - The driver's vendor folder.
 * @returns {Map|String} Map("exe", Path), or why the host is not offered.
 */
LayoutEditorWindow_LuaExportHost(VendorDir) {
	IdentityPath := VendorDir . "\" . Identifiers.WindowsVendor.LUA_EXPORT_IDENTITY
	; Until the Windows CI's executable is committed, this build has no host: the
	; page then builds its downloads with fengari, as before.
	if !FileExist(IdentityPath)
		return "this build ships no export step host (" . Identifiers.WindowsVendor.LUA_EXPORT_IDENTITY . " is absent)"
	Text := FSRead(IdentityPath)
	if !(Text is String)
		return "the export step host identity cannot be read"
	try Identity := JsonParse(Text)
	catch as Err
		return "the export step host identity is not JSON: " . Err.Message
	Digest := Identity is Map ? Identity.Get("exe_sha256", "") : ""
	if !(Digest is String) || !RegExMatch(Digest, "D)^[0-9a-f]{64}$")
		return "the export step host identity names no executable digest"
	ExePath := VendorDir . "\" . Identifiers.WindowsVendor.LUA_EXPORT_EXE
	if !FileExist(ExePath)
		return "the export step host executable is missing"
	try Actual := CryptoSha256Bytes(FSReadBytesStrict(ExePath))
	catch as Err
		return "the export step host executable cannot be read: " . Err.Message
	if (Actual !== Digest)
		return "the export step host executable does not match its identity"
	return Map("exe", ExePath)
}

/**
 * Runs one export step of the editor's XKB and KLC downloads in the host
 * executable, as the macOS and Linux hosts run export_step.lua with their own
 * Lua: the input is staged in a private file (the process runner has no stdin),
 * the step runs for at most the layout defaults' export_step_timeout_ms, and
 * luaExportResult answers { request, ok, output } or { request, ok, code, detail }.
 * @param {Map} Payload - { request, step, input }.
 * @param {Map} Deps - "push", "vendor_dir", "shared_dir", "export_settings"
 *   () => Map(timeout_ms, failure), "write_input" (Text) => Path, "remove_input"
 *   (Path), "spawn" (Exe, Args, OnDone) => handle and "after" (Ms, Fn).
 * @returns {Boolean} Whether the step was started.
 */
LayoutEditorWindow_LuaExport(Payload, Deps) {
	Request := Payload.Get("request", 0)
	Step := Payload.Get("step", "")
	Input := Payload.Get("input", 0)
	if !(Request is Integer) || Request < 1 || !(Step is String) || !(Input is String) {
		LoggerWarn("LayoutEditorWindow", "Refused an export step without its request number, step or input text.")
		return false
	}
	HostExe := LayoutEditorWindow_LuaExportHost(Deps["vendor_dir"])
	if !(HostExe is Map) {
		LoggerWarn("LayoutEditorWindow", "Refused an export step: {1}.", HostExe)
		return false
	}
	Settings := Deps["export_settings"].Call()
	Failure := Settings["failure"]
	Answer(Ok, Fields) {
		Fields["request"] := Request
		Fields["ok"] := LayMgrJsonBool_Of(Ok)
		return Deps["push"].Call("luaExportResult", Fields)
	}
	try InputPath := Deps["write_input"].Call(Input)
	catch as Err {
		LoggerError("LayoutEditorWindow", "The export step input could not be staged: {1}.", Err.Message)
		return Answer(false, Map("code", Failure, "detail", "the step's input cannot be staged"))
	}
	State := Map("done", false, "handle", 0)
	Finish(ExitCode, Stdout, *) {
		if State["done"]
			return
		State["done"] := true
		Deps["remove_input"].Call(InputPath)
		if (ExitCode == 0) {
			LoggerInfo("LayoutEditorWindow", "Export step {1} ended.", Step)
			return Answer(true, Map("output", Stdout))
		}
		; A refusal is one « code<TAB>detail » line on stdout. The page names the
		; layout defaults' export code alone, the one the macOS and Linux hosts
		; answer: the host's own lua_export_host stays in the log and the detail.
		Line := Trim(StrSplit(Stdout, "`n")[1], "`r ")
		Parts := StrSplit(Line, "`t", , 2)
		HostCode := Parts.Length == 2 ? Parts[1] : "exit " . ExitCode
		Detail := Parts.Length == 2 ? Parts[2] : "the export step host exited " . ExitCode
		LoggerWarn("LayoutEditorWindow", "Export step {1} refused ({2}): {3}.", Step, HostCode, Detail)
		return Answer(false, Map("code", Failure, "detail", Detail))
	}
	TimedOut(*) {
		if State["done"]
			return
		State["done"] := true
		if IsObject(State["handle"])
			State["handle"].terminate()
		Deps["remove_input"].Call(InputPath)
		LoggerWarn("LayoutEditorWindow", "Export step {1} stopped after {2} ms.", Step, Settings["timeout_ms"])
		return Answer(false, Map("code", Failure, "detail", "the export step did not end in time"))
	}
	LoggerInfo("LayoutEditorWindow", "Export step {1} started.", Step)
	State["handle"] := Deps["spawn"].Call(HostExe["exe"], [Deps["shared_dir"], Step, InputPath], Finish)
	if !State["handle"].start() {
		State["done"] := true
		Deps["remove_input"].Call(InputPath)
		LoggerError("LayoutEditorWindow", "Export step {1} ended: the host could not be started.", Step)
		return Answer(false, Map("code", Failure, "detail", "the export step host could not be started"))
	}
	Deps["after"].Call(Settings["timeout_ms"], TimedOut)
	return true
}

/**
 * The export step's bounds from the layout defaults (source.export_step_timeout_ms
 * and source.failures.export), checked.
 * @returns {Map} Map("timeout_ms", Integer, "failure", String).
 */
LayoutEditorWindow_ExportSettings() {
	Source := _LayoutRegistryReadJson("layouts\data\defaults.json")["source"]
	Timeout := Source.Get("export_step_timeout_ms", 0)
	Failure := Source["failures"].Get("export", "")
	if !(Timeout is Integer) || Timeout <= 0
		throw ValueError("layouts defaults: source.export_step_timeout_ms is not a positive integer")
	if !(Failure is String) || !RegExMatch(Failure, "D)^[a-z_]+$")
		throw ValueError("layouts defaults: source.failures.export names no refusal code")
	return Map("timeout_ms", Timeout, "failure", Failure)
}

; A private staging folder per step, removed with its file once the step ends.
_LayEdWin_WriteExportInput(Text) {
	return FSWritePrivateRetained(A_Temp, "ergopti_lua_export_" . A_TickCount . "_" . Random(1, 0x7FFFFFFF),
		"input.json", Text)
}

_LayEdWin_RemoveExportInput(Path) {
	SplitPath(Path, , &Folder)
	if !FSDelete(Path) {
		LoggerWarn("LayoutEditorWindow", "The export step input {1} could not be removed.", Path)
		return
	}
	try {
		DirDelete(Folder)
	} catch as Err {
		LoggerWarn("LayoutEditorWindow", "The export step folder {1} could not be removed: {2}.", Folder, Err.Message)
	}
}


; The most section ids one Studio hotstrings read may name, the bound the
; macOS and Linux hosts read from the same file.
_LayEdWin_StudioMaxSections() {
	global _SharedDir
	Path := _SharedDir . "\hotstrings\data\studio_hotstrings.json"
	Text := FSRead(Path)
	if !(Text is String)
		throw Error("Cannot read " . Path)
	Bound := JsonParse(Text)["max_sections"]
	if !(Bound is Integer) || Bound < 1
		throw ValueError("The Studio hotstrings bound in " . Path . " is not a positive whole number.")
	return Bound
}

/**
 * Answers « Typed with the Ergopti+ shortcuts »: which of the catalogue's
 * sections the page sent are enabled, and the user's personal hotstrings, end
 * characters and cascade bound (packages/analysis/analyzer/docs/layout-analysis.md), as the macOS
 * and Linux hosts do (_shared/hotstrings/engine/studio_hotstrings.lua).
 * @param {Map} Payload - { request, sections: catalogue section ids }.
 * @param {Map} Deps - "push" and optionally "read_hotstrings" (Sections) -> Map,
 *   which throws when the hotstrings cannot be read.
 * @returns {Boolean} Whether the message was accepted.
 */
LayoutEditorWindow_StudioHotstrings(Payload, Deps) {
	global LAYOUT_EDITOR_STUDIO_SECTION_PATTERN
	static MaxSections := _LayEdWin_StudioMaxSections()
	Request := Payload.Get("request", 0)
	if !(Request is Integer) || Request < 1 {
		LoggerWarn("LayoutEditorWindow", "Refused a Studio hotstrings read without its request number.")
		return false
	}
	Sections := Payload.Get("sections", 0)
	Valid := Sections is Array && Sections.Length <= MaxSections
	if Valid {
		for Id in Sections {
			if !(Id is String) || !RegExMatch(Id, LAYOUT_EDITOR_STUDIO_SECTION_PATTERN) {
				Valid := false
				break
			}
		}
	}
	if !Valid
		return Deps["push"].Call("studioHotstrings", Map("request", Request, "ok", LayMgrJsonBool_Of(false),
			"code", "hotstrings_request_invalid", "detail", "the section ids are invalid"))
	Reader := Deps.Get("read_hotstrings", LayoutEditorWindow_ReadHotstrings)
	try Hotstrings := Reader.Call(Sections)
	catch as Err {
		LoggerError("LayoutEditorWindow", "The Studio could not read the hotstrings: {1}", Err.Message)
		return Deps["push"].Call("studioHotstrings", Map("request", Request, "ok", LayMgrJsonBool_Of(false),
			"code", "hotstrings_unreadable", "detail", Err.Message))
	}
	return Deps["push"].Call("studioHotstrings", Map("request", Request, "ok", LayMgrJsonBool_Of(true),
		"hotstrings", Hotstrings))
}

/**
 * The user's hotstrings for the Studio, from the driver's own state: the
 * effective Features gates (master and category gates applied), the personal
 * file (ReadPersonalToml) and the adopted personal files (PersonalFileControls),
 * the end characters (HotstringsTerminatorStrings' sources) and HSE_CascadeMaxArrows.
 * @param {Array} Sections - Checked catalogue section ids, « group.section ».
 * @returns {Map} { sections, personal, terminators, cascade_max_arrows }.
 */
LayoutEditorWindow_ReadHotstrings(Sections) {
	global Features, HSE_CascadeMaxArrows
	Enabled := []
	for Id in Sections {
		Parts := StrSplit(Id, ".")
		if _LayEdWin_FeatureEnabled(Parts[1], Parts[2])
			Enabled.Push(Id)
	}
	Personal := []
	Document := ReadPersonalToml()
	for Section in Document["sections_order"] {
		if !Document["sections"].Has(Section) || !_LayEdWin_FeatureEnabled("personal", Section)
			continue
		Inherited := _LayEdWin_PersonalPriority(Section)
		for Entry in Document["sections"][Section]["entries"] {
			if !Entry.Get("enabled", true) || !_LayEdWin_StudioLiteralEntry(Entry)
				continue
			Personal.Push(_LayEdWin_StudioEntry(Entry["trigger"], Entry["output"], Entry["is_word"],
				Entry["auto_expand"], Entry["is_case_sensitive"], Entry["is_case_sensitive_strict"],
				Entry["final_result"], Entry["priority"] != "" ? Entry["priority"] : Inherited))
		}
	}
	for Id, Owner in PersonalFileControls.owners {
		for Section in Owner.counts {
			if !Owner.Enabled(Section)
				continue
			Inherited := Owner.Resolve(Section).Priority
			for Row in _LayEdWin_PersonalFileRows(Owner, Section) {
				M := Row.Match
				; A short « trigger = "output" » entry, with the loader's flags
				; (LoadExtTomlFile): a whole word, expanded by an end character,
				; any case, the section's priority.
				if Row.Short {
					; The loader leaves out an entry TOML refuses, and says so.
					if HS_DecodeEntryTexts(M[1] != "" ? M[1] : M[2], M[3], &Trigger, &Output)
						Personal.Push(_LayEdWin_StudioEntry(Trigger, Output, true, false, false, false, true, Inherited))
					continue
				}
				; Turned off in the editor: the loader registers nothing for it.
				if HS_EntryLineDisabled(Row.Line)
					continue
				; An action, a template or a private entry types no fixed text.
				if RegExMatch(Row.Line, '\b(action|template|is_private)\s*=\s*(true|")')
					continue
				if !HS_DecodeEntryTexts(M[1], M[2], &Trigger, &Output)
					continue
				Personal.Push(_LayEdWin_StudioEntry(Trigger, Output,
					M[3] == "true", M[4] == "true", M[5] == "true", M[7] == "true", M[6] == "true",
					_ParseEntryPriority(Row.Line, Inherited)))
			}
		}
	}
	if !(HSE_CascadeMaxArrows is Integer)
		throw Error("the cascade bound is not a whole number")
	return Map("sections", Enabled, "personal", Personal, "terminators", _LayEdWin_StudioTerminators(),
		ConfigLeaf.CASCADE_MAX_ARROWS, HSE_CascadeMaxArrows)
}

/**
 * The entries of one section of an adopted personal file, in file order, as the
 * loader reads them (LoadExtTomlFile): the inline-table entries, and the short
 * « trigger = "output" » ones the inline-table pattern misses.
 * @param {Object} Owner - A PersonalFileControls owner (parsedContent).
 * @param {String} Section - The section name, as PersonalFileControls.SectionName gives it.
 * @returns {Array} { Line, Match, Short } per entry.
 */
_LayEdWin_PersonalFileRows(Owner, Section) {
	global HS_TOML_SECTION_HEADER_PATTERN, _HOTSTRING_ENTRY_PATTERN, _HOTSTRING_SIMPLE_ENTRY_PATTERN
	Rows := []
	Current := ""
	loop parse, Owner.parsedContent, "`n`r" {
		Line := Trim(A_LoopField, " `t")
		if (Line == "") || (SubStr(Line, 1, 1) == "#")
			continue
		if RegExMatch(TOML_StripInlineComment(Line), HS_TOML_SECTION_HEADER_PATTERN, &Header) {
			Current := PersonalFileControls.SectionName(Header[1])
			continue
		}
		if (Current != Section)
			continue
		if RegExMatch(Line, _HOTSTRING_ENTRY_PATTERN, &Match)
			Rows.Push({ Line: Line, Match: Match, Short: false })
		else if RegExMatch(TOML_StripInlineComment(Line), _HOTSTRING_SIMPLE_ENTRY_PATTERN, &Simple)
			Rows.Push({ Line: Line, Match: Simple, Short: true })
	}
	return Rows
}

/**
 * Whether a main personal-file entry types fixed text, as the macOS and Linux
 * hosts judge it (studio_hotstrings.lua literal): a template, an action or a
 * private entry does not. The reader keeps a written `template = false`, which
 * is still a literal entry, so the flag's value decides, not its presence.
 * @param {Map} Entry - One entry of ReadPersonalToml.
 * @returns {Boolean}
 */
_LayEdWin_StudioLiteralEntry(Entry) {
	return Entry.Has("trigger") && Entry["trigger"] != "" && Entry.Has("output") && !Entry.Get("template", false)
		&& !Entry.Has("action") && !Entry.Get("is_private", false)
}

/** Whether Features enables one hotstring section (gates already applied). */
_LayEdWin_FeatureEnabled(Group, Section) {
	global Features
	if !Features.Has("hotstrings") || !Features["hotstrings"].Has(Group)
		return false
	Node := Features["hotstrings"][Group]
	if !(Node is Map) || !Node.Has(Section) || !(Node[Section] is Map)
		return false
	return Node[Section].Get("enabled", false) ? true : false
}

/** The priority a personal-file entry without its own inherits (section, file, personal tier). */
_LayEdWin_PersonalPriority(Section) {
	Resolved := HotstringsResolve("personal", Section)
	return (Resolved.HasOwnProp("Priority") && Resolved.Priority != "") ? Resolved.Priority
		: _HSE_SourcePriority("personal")
}

/** One personal hotstring as the page reads it (shortcut_typing.js personalMappings). */
_LayEdWin_StudioEntry(Trigger, Output, IsWord, AutoExpand, CaseSensitive, Strict, FinalResult, Priority) {
	if !(Priority is Number)
		throw Error("a personal hotstring has no numeric priority")
	return Map("trigger", Trigger, "output", Output, "is_word", LayMgrJsonBool_Of(IsWord),
		"auto_expand", LayMgrJsonBool_Of(AutoExpand), "is_case_sensitive", LayMgrJsonBool_Of(CaseSensitive),
		"is_case_sensitive_strict", LayMgrJsonBool_Of(Strict), "final_result", LayMgrJsonBool_Of(FinalResult),
		"priority", Priority)
}

/**
 * The enabled end characters, each swallowed or kept, built-in then the user's
 * own; the magic key's slot is written ★, the marker the Studio's stream types.
 */
_LayEdWin_StudioTerminators() {
	global HSE_Terminators, _HotstringsTerminatorRecords
	Owner := _HotstringsTerminatorRecords
	Out := []
	for Definition in HSE_Terminators.all() {
		if Definition.Get("type", "") == "separator" || !Definition.Has("key")
			continue
		if Owner is Object && Owner.Builtin.Has(Definition["key"])
			State := Owner.Builtin[Definition["key"]]
		else
			State := { Enabled: !!Definition["default_enabled"], Consume: !!Definition["consume"] }
		if !State.Enabled
			continue
		Chars := Definition["key"] == "star" ? ["★"] : Definition["chars"].Clone()
		Out.Push(Map("chars", Chars, "consume", LayMgrJsonBool_Of(State.Consume)))
	}
	if Owner is Object {
		for Record in Owner.Records {
			if Record.Enabled
				Out.Push(Map("chars", [Record.Char], "consume", LayMgrJsonBool_Of(Record.Consume)))
		}
	}
	return Out
}





; ===================================
; ===================================
; ======= 3/ Window lifecycle =======
; ===================================
; ===================================

/**
 * Opens the layout editor window, or brings the open one to the front.
 * @returns {Boolean} Whether the window is shown.
 */
LayoutEditorWindow_Open(*) {
	return _LayEdWin_TryOpen() ? true : false
}

; Whether a « Navigation layer » entry waits for the Studio's page to show it.
global _LayEdWin_NavWanted := false
; The Studio tab an entry waits for the page to show ("" when none).
global _LayEdWin_TabWanted := ""

/**
 * Opens Ergopti Studio on its editor tab: the layout manager's « Layout
 * editor », as on macOS and Linux. An open Studio left on « Comparer » or
 * « Optimiser » comes back to the editor, with its unsaved work.
 * @returns {Boolean} Whether the window is shown.
 */
LayoutEditorWindow_OpenOnEdit(*) {
	global _LayEdWin_TabWanted
	_LayEdWin_TabWanted := "edit"
	Host := _LayEdWin_TryOpen()
	if !Host
		return false
	; A page that already answered its ready takes it now; a new one on its ready.
	if Host.ReadyFired
		_LayEdWin_PushTab(Host)
	return true
}

/**
 * Opens Ergopti Studio on the source's navigation layer: the « Navigation
 * layer » menu row, gesture and shortcut (open_layer_editor). The page imports
 * the user's layers.toml as that layer when the source has none.
 * @returns {Boolean} Whether the window is shown.
 */
LayoutEditorWindow_OpenOnNav(*) {
	global _LayEdWin_NavWanted
	_LayEdWin_NavWanted := true
	Host := _LayEdWin_TryOpen()
	if !Host
		return false
	; A page that already answered its ready takes it now; a new one on its ready.
	if Host.ReadyFired
		_LayEdWin_PushNav(Host)
	return true
}

; The window's host, opened or brought to the front, or "" after the shared
; WebView2 refusal, which already told the user and logged the reason.
; The Studio is configuration: it saves, installs and emulates while paused, as
; on macOS and Linux (EDD-1, LTP-03).
_LayEdWin_TryOpen() {
	return WebViewHost.TryOpen("layout_editor_window", Map(
		"Title", t("layout_editor.title"),
		"RunsWhilePaused", true,
		"OnReady", _LayEdWin_OnReady,
		"OnMessage", _LayEdWin_OnMessage))
}

; Sends the page the tab an entry asked for, once.
_LayEdWin_PushTab(Host) {
	global _LayEdWin_TabWanted
	if _LayEdWin_TabWanted == ""
		return
	Tab := _LayEdWin_TabWanted
	_LayEdWin_TabWanted := ""
	_LayEdWin_Push(Host, "studioTab", Tab)
}

; Sends the page the navigation layer a « Navigation layer » entry asked for, once.
_LayEdWin_PushNav(Host) {
	global _LayEdWin_NavWanted
	if !_LayEdWin_NavWanted
		return
	_LayEdWin_NavWanted := false
	try {
		Nav := NavLayerSave_StudioNav()
	} catch as Err {
		LoggerError("LayoutEditorWindow", "The navigation layer could not be read for the Studio: {1}.", Err.Message)
		Nav := Map("error", Err.Message)
	}
	_LayEdWin_Push(Host, "studioNav", Nav)
}

; The ports of one window: pushes go to that exact host only.
_LayEdWin_Deps(Host) {
	global _ConfigDir, _SharedDir, _VendorDir
	return Map(
		"push", _LayEdWin_Push.Bind(Host),
		"local_dir", LayoutRegistry_LocalDir(_ConfigDir),
		"close", () => Host.Close(),
		"metrics_dir", KL_MetricsDirFor(_ConfigDir),
		"stamp", KLR_StudioStoreStamp,
		"request_studio", KLPF_RequestStudio,
		"push_raw", _LayEdWin_PushRaw.Bind(Host),
		"read_stage", FSRead,
		"read_snapshot", KLR_StudioSnapshotRead,
		"write_snapshot", KLR_StudioSnapshotWrite,
		"purge_generation", KL_MetricsPurgeGeneration,
		"open_url", (Url) => ExternalUrl_OpenHttp(Url),
		"config_dir", _ConfigDir,
		"shared_dir", _SharedDir,
		"run_script", (Text, OnResult) => Host.EvalForResult(Text, OnResult),
		"vendor_dir", _VendorDir,
		"export_settings", LayoutEditorWindow_ExportSettings,
		"write_input", _LayEdWin_WriteExportInput,
		"remove_input", _LayEdWin_RemoveExportInput,
		"spawn", (Exe, Args, OnDone) => ShellRunner_Spawn(Exe, Args, OnDone),
		"after", (Ms, Fn) => SetTimer(Fn, -Ms)
	)
}

; Evaluates window.<Name>(<Json>) with an already encoded JSON object: the
; Studio's counts arrive encoded by SQLite and are never re-parsed here.
_LayEdWin_PushRaw(Host, Name, Json) {
	Host.Eval("if(window." . Name . ")window." . Name . "(" . Json . ")")
	return true
}

; Evaluates window.<Name>(Payload) in the host; an install or an emulation
; also refreshes an open layout manager, which lists the composed layout.
_LayEdWin_Push(Host, Name, Payload) {
	global _LayMgrWeb_PresentationDeps
	Host.Eval("if(window." . Name . ")window." . Name . "(" . _LayMgrWeb_Json(Payload) . ")")
	if (Name == "composerResult") && (_LayMgrWeb_PresentationDeps is Map)
		_LayMgrWeb_PushState(_LayMgrWeb_PresentationDeps)
	return true
}

; Both native navigation and the page's own ready reach WebViewHost, which
; calls this once per page.
_LayEdWin_OnReady(Host) {
	try LayoutEditorWindow_HandleMessage(Map("action", "ready"), _LayEdWin_Deps(Host))
	catch as Err
		LoggerError("LayoutEditorWindow", "The layout editor could not be initialized: {1}.", Err.Message)
	_LayEdWin_PushTab(Host)
	_LayEdWin_PushNav(Host)
}

; The page's own ready is already answered by _LayEdWin_OnReady.
_LayEdWin_OnMessage(Host, Payload) {
	if Payload.Get("action", "") == "ready"
		return
	LayoutEditorWindow_HandleMessage(Payload, _LayEdWin_Deps(Host))
}
