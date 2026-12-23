; tests/fixtures/core/action_picker_native_engine_body.ahk

; ==============================================================================
; MODULE: Action Picker Installed Engine Child
; DESCRIPTION:
; The public picker and delivered frontend run on the actual installed WebView2.
; A hidden real controller retains the private browser across Close/reopen.
; Catalogue/discovery and logging are passive; no browser/Promise API is replaced.
; ==============================================================================

#Requires AutoHotkey v2.0

; The document wait and its one page budget (a unit test drives it with a fake view).
#Include %A_LineFile%\..\action_picker_native_page_wait.ahk

; The smoke owns no user catalogue, AI settings or external program discovery.
t(Key) => Key
GestureActionPickerItems() => []
GestureActionParameterPrompt(Action) => Action
GestureSendKeysErrorText(Kind) => Kind
SendKeysVocabularyJson() => "[]"
LLM_Menu_PromptChoices() => []
LLM_Vision_BackendChoices() => []
LLM_Translate_ShippedChoices() => []
GestureClearPickedParameter() => 0
HotPath_Now() => 0
HotPath_LogIfSlow(*) => 0
LoggerTrace(*) => 0
LoggerDone(*) => 0
LoggerSuccess(*) => 0
LoggerDebug(*) => 0
LoggerWarn(*) => _APNR_RecordFailure("A real browser operation reported a warning.")
LoggerError(*) => _APNR_RecordFailure("A real browser operation reported an error.")

Gui_Create(Options := "", Title := "") {
	global _APNR
	Window := Gui(Options, Title)
	_APNR.Windows.Push(Window), _APNR.Hwnds.Push(Window.Hwnd)
	return Window
}

; Static phase names and existing counters only: never log evaluated scripts.
; A failed diagnostic cannot mask the original browser/cleanup exception.
_APNR_Phase(Name) {
	global _APNR
	_APNR.Phase := Name, _APNR.PhaseSerial += 1
	try FileAppend("PHASE action-picker-native " . KL_JsonEncode(Map("ordinal", _APNR.PhaseSerial,
		"phase", Name, "elapsed_ms", (A_TickCount - _APNR.DiagnosticStarted) & 0xFFFFFFFF,
		"page", _APNR.PageCalls, "script", _APNR.ScriptCalls,
		"frames", _APNR.Frames.Length, "browser_handles", _APNR.Browsers.Length)) . "`n", "*", "UTF-8-RAW")
	catch as DiagnosticFailure {
		if !IsObject(_APNR.DiagnosticFailure)
			_APNR.DiagnosticFailure := DiagnosticFailure
	}
}

_APNR_RecordFailure(Message) {
	global _APNR
	if !IsObject(_APNR.Failure)
		_APNR.Failure := Error(Message)
}

_APNR_OnError(Failure, *) {
	global _APNR
	if !IsObject(_APNR.Failure)
		_APNR.Failure := Failure is Error ? Failure : Error("An asynchronous browser failure was observed.")
	try FileAppend("DIAG action-picker-native async type=" . Type(Failure) . "`n", "*", "UTF-8-RAW")
	return true
}

_APNR_Timeout() {
	global _APNR
	FileAppend("DIAG action-picker-native deadline exceeded phase=" . _APNR.Phase
		. " ordinal=" . _APNR.PhaseSerial . "`n", "*", "UTF-8-RAW")
	ExitApp(2)
}

_APNR_Hash(Path) => CryptoSha256Bytes(FSReadBytesStrict(Path))

; Every file the delivered page names (its scripts and stylesheets, read from
; index.html itself) plus the strings i18n.js fetches. A fixed list once missed
; value_check.js: script.js stopped at its first top-level read of it, so the
; page never registered its DOMContentLoaded listeners and a click picked nothing.
_APNR_PageAssets() {
	global _APNR_SourceShared
	Page := "ui\action_picker\index.html"
	Assets := [Page, "core\i18n\data\locales\en.json", "core\i18n\data\locales\fr.json"]
	Html := FileRead(_APNR_SourceShared . "\" . Page, "UTF-8")
	Position := 1
	while Position := RegExMatch(Html, '(?:src|href)="([^"]+)"', &Match, Position) {
		Position += Match.Len
		Reference := Match[1]
		_APNR_Require(!InStr(Reference, ":") && !InStr(Reference, "?"),
			"The delivered page may name only files of the shared tree: " . Reference)
		Parts := StrSplit("ui\action_picker\" . StrReplace(Reference, "/", "\"), "\")
		Resolved := []
		for Part in Parts {
			if Part == ".."
				Resolved.Pop()
			else if Part != "."
				Resolved.Push(Part)
		}
		Relative := ""
		for Part in Resolved
			Relative .= (A_Index > 1 ? "\" : "") . Part
		Assets.Push(Relative)
	}
	; A pattern matching nothing would mount the page and its strings alone, and
	; the page would stop at its first script again.
	_APNR_Require(Assets.Length > 3, "The asset scan found no script or stylesheet in index.html.")
	return Assets
}

_APNR_CopyAssets() {
	global _APNR, _SharedDir, _APNR_SourceShared
	for Relative in _APNR_PageAssets() {
		Source := _APNR_SourceShared . "\" . Relative, Target := _SharedDir . "\" . Relative
		_APNR_Require(FileExist(Source), "A file the delivered page names is missing: " . Relative)
		SplitPath(Target, , &Directory)
		DirCreate(Directory)
		FileCopy(Source, Target, false)
		Hash := _APNR_Hash(Source)
		_APNR_Require(_APNR_Hash(Target) == Hash, "A delivered page asset differs in the private mount.")
		_APNR.Assets[Relative] := Hash
	}
}

_APNR_Confirm(Id) {
	global _APNR
	_APNR_Require(Id == "none", "The actual page must preserve the selected action.")
	_APNR.Confirmed += 1
}

; Each observed native core proves its environment identity before we retain
; a stable browser handle. A new browser PID is allowed by the real SDK.
_APNR_CaptureBrowser(Core) {
	global _APNR
	_APNR_Phase("browser-capture-before")
	_APNR.CaptureDebt += 1
	Unknown := "{00000000-0000-0000-C000-000000000046}"
	Actual := ComObjQuery(Core.Environment.Ptr, Unknown)
	Expected := ComObjQuery(_APNR.Environment.Ptr, Unknown)
	_APNR_Require(ComObjValue(Actual) == ComObjValue(Expected),
		"A picker must belong to the exact environment created with the private profile.")
	Pid := Core.BrowserProcessId
	Handle := DllCall("OpenProcess", "UInt", 0x100001, "Int", false, "UInt", Pid, "Ptr")
	_APNR_Require(Handle != 0, "Capture each actual private browser by stable process handle.")
	try _APNR.Browsers.Push({Pid: Pid, Handle: Handle})
	catch {
		DllCall("CloseHandle", "Ptr", Handle)
		throw
	}
	_APNR.CaptureDebt -= 1
	_APNR.UnobservedBrowser := false
	_APNR_Phase("browser-capture-after")
}

_APNR_Page(Title) {
	global _APNR, _ActPickWeb_WebView, _ActPickWeb_Gui, _ActPickWeb_Controller
	global _ActPickWeb_MsgSub, _ActPickWeb_NavSub, _ActPickWeb_SessionEpoch
	_APNR.PageCalls += 1
	_APNR_Phase("page-enter")
	_APNR_Require(IsObject(_ActPickWeb_Gui) && IsSet(_ActPickWeb_WebView)
		&& IsSet(_ActPickWeb_Controller) && IsSet(_ActPickWeb_MsgSub) && IsSet(_ActPickWeb_NavSub),
		"The public frontdoor must publish a complete real web picker, not its native fallback.")
	View := _ActPickWeb_WebView, Window := _ActPickWeb_Gui, Epoch := _ActPickWeb_SessionEpoch
	_APNR_CaptureBrowser(View)
	_APNR_Phase("page-browser-captured")
	Data := _APNR_AwaitDocument(View, Title, () => _APNR_Require(
		_ActPickWeb_Gui == Window && _ActPickWeb_SessionEpoch == Epoch,
		"The document observation must retain its exact session."))
	_APNR_Require(InStr(Data["source"], "https://ergopti.actionpicker/ui/action_picker/index.html?cb=") == 1,
		"The rendered page must be the actual HTTPS virtual-host document.")
	_APNR.Frames.Push(Map("epoch", Epoch, "hwnd", Window.Hwnd, "browser_pid", View.BrowserProcessId,
		"source", Data["source"], "title_match", true, "none_row", true))
	_APNR_Phase("page-ready")
	return {Window: Window, Hwnd: Window.Hwnd, Epoch: Epoch, View: View}
}

_APNR_WaitClosed(Frame) {
	global _APNR, _ActPickWeb_SessionEpoch, _ActPickWeb_Gui, _ActPickWeb_ResetDone
	global _ActPickWeb_Controller, _ActPickWeb_WebView, _ActPickWeb_MsgSub, _ActPickWeb_NavSub
	_APNR_Phase("window-close-wait-before")
	Started := A_TickCount
	while DllCall("User32\IsWindow", "Ptr", Frame.Hwnd, "Int") || _ActPickWeb_SessionEpoch <= Frame.Epoch {
		if IsObject(_APNR.Failure)
			throw _APNR.Failure
		_APNR_Require(((A_TickCount - Started) & 0xFFFFFFFF) < EnvGet("ERGOPTI_TEST_SETTLE_MS"),
			"The actual Close/confirm callback must destroy its window and revoke the session.")
		Sleep(10)
	}
	_APNR_Require(!IsObject(_ActPickWeb_Gui) && _ActPickWeb_ResetDone
		&& !IsSet(_ActPickWeb_Controller) && !IsSet(_ActPickWeb_WebView)
		&& !IsSet(_ActPickWeb_MsgSub) && !IsSet(_ActPickWeb_NavSub),
		"Physical window closure must also retire all published browser resources.")
	_APNR_Phase("window-close-wait-after")
}

_APNR_Run() {
	global _APNR, _ActPickWeb_SessionEpoch, _ActPickWeb_Gui
	_APNR.UnobservedBrowser := true
	_APNR_Phase("first-open-before")
	ShowActionPicker("Private native picker one", "none", _APNR_Confirm)
	_APNR_Phase("first-open-after")
	_APNR_Phase("first-page-before")
	First := _APNR_Page("Private native picker one")
	_APNR_Phase("first-page-after")
	_APNR_Require(_APNR.Windows.Length == 1 && _APNR.Confirmed == 0,
		"The first public open must create exactly one real picker without confirmation.")
	_APNR_Phase("first-native-close-before")
	DllCall("User32\SendMessageW", "Ptr", First.Hwnd, "UInt", 0x10, "UPtr", 0, "Ptr", 0, "Ptr")
	_APNR_Phase("first-native-close-sent")
	_APNR_WaitClosed(First)
	_APNR_Phase("first-native-close-after")
	_APNR.NativeClose := true
	_APNR_Require(_APNR.Confirmed == 0, "WM_CLOSE must not invoke the selected-action callback.")
	_APNR.UnobservedBrowser := true
	_APNR_Phase("reopen-before")
	ShowActionPicker("Private native picker two", "none", _APNR_Confirm)
	_APNR_Phase("reopen-after")
	_APNR_Phase("second-page-before")
	Second := _APNR_Page("Private native picker two")
	_APNR_Phase("second-page-after")
	_APNR_Require(_APNR.Windows.Length == 2 && Second.Window != First.Window && Second.Epoch > First.Epoch,
		"Reopen must create a new real window/session, without native fallback.")
	; A real page click crosses the shipped bridge; no native handler is invoked
	; directly. This is DOM interaction, not physical mouse/keyboard input.
	_APNR_Phase("confirm-script-submit-before")
	Pending := Second.View.ExecuteScriptAsync("document.querySelector('[data-id=none]').click();true")
	_APNR_Phase("confirm-script-submit-after")
	Pending.onSettled((*) => 0, (*) => 0)
	; Do not await this script: its real confirm callback closes the target page.
	_APNR_Phase("confirm-close-before")
	_APNR_WaitClosed(Second)
	_APNR_Phase("confirm-close-after")
	_APNR_Require(_APNR.Confirmed == 1, "Only the reopened page may confirm exactly once.")
	_APNR.ReopenedConfirmed := true
}

_APNR_Close(*) {
	global _APNR, _WebView_SharedEnv, _WebView_SharedEnvRetired
	if _APNR.Closed
		return
	Primary := 0
	_APNR_Phase("cleanup-before")
	try _ActPickWeb_Close()
	catch as Failure
		Primary := Failure
	; Always attempt every acquired HWND, even if logical close refused.
	for Index, Window in _APNR.Windows {
		try {
			if DllCall("User32\IsWindow", "Ptr", _APNR.Hwnds[Index], "Int")
				Window.Destroy()
		} catch as Failure {
			if !IsObject(Primary)
				Primary := Failure
		}
	}
	try {
		if IsObject(_APNR.Keeper)
			_APNR.Keeper.Close()
	} catch as Failure {
		if !IsObject(Primary)
			Primary := Failure
	}
	_APNR.Keeper := 0
	_WebView_SharedEnvRetired := true
	_WebView_SharedEnv := 0
	_APNR.Environment := 0
	try {
		if IsObject(_APNR.KeeperGui)
			_APNR.KeeperGui.Destroy()
	} catch as Failure {
		if !IsObject(Primary)
			Primary := Failure
	}
	_APNR.KeeperGui := 0
	_APNR.BrowserRetired := _APNR.Browsers.Length > 0 && !_APNR.UnobservedBrowser && _APNR.CaptureDebt == 0
	for Browser in _APNR.Browsers {
		try {
			State := DllCall("WaitForSingleObject", "Ptr", Browser.Handle, "UInt", 0, "UInt")
			if State == 258 {
				_APNR_Require(DllCall("TerminateProcess", "Ptr", Browser.Handle, "UInt", 0),
					"The exact retained private browser handle must retire.")
				State := DllCall("WaitForSingleObject", "Ptr", Browser.Handle, "UInt", 5000, "UInt")
			}
			_APNR_Require(State == 0, "Every captured private browser process exit must be observed.")
		} catch as Failure {
			_APNR.BrowserRetired := false
			if !IsObject(Primary)
				Primary := Failure
		} finally {
			if Browser.Handle
				DllCall("CloseHandle", "Ptr", Browser.Handle)
			Browser.Handle := 0
		}
	}
	; No profile deletion is authorized until every captured browser exited.
	if _APNR.BrowserRetired && _APNR.ProfileOwned
		WebView_RetireProfile(_APNR.Profile)
	; An attached exit watcher covers its initial PID only. AbandonProfile would
	; retire that watched owner, so it cannot preserve a later unobserved browser.
	; Keep the profile unretired on capture debt or unproven creation instead.
	if _APNR.BrowserRetired {
		Started := A_TickCount
		while (DirExist(_APNR.Profile) || FileExist(_APNR.Profile . ".retired"))
				&& ((A_TickCount - Started) & 0xFFFFFFFF) < EnvGet("ERGOPTI_TEST_SETTLE_MS")
			Sleep(10)
		_APNR.ProfileRetired := !DirExist(_APNR.Profile) && !FileExist(_APNR.Profile . ".retired")
	}
	_APNR.Closed := true
	_APNR_Phase("cleanup-after")
	try FileAppend("DIAG action-picker-native cleanup handles=" . _APNR.Browsers.Length
		. " capture_debt=" . _APNR.CaptureDebt . " unobserved=" . _APNR.UnobservedBrowser
		. " profile_owned=" . _APNR.ProfileOwned . " browser_retired=" . _APNR.BrowserRetired
		. " profile_retired=" . _APNR.ProfileRetired . "`n", "*", "UTF-8-RAW")
	catch as Failure {
		if !IsObject(Primary)
			Primary := Failure
	}
	if IsObject(Primary)
		throw Primary
	_APNR_Require(_APNR.BrowserRetired && _APNR.ProfileRetired,
		"A pass requires both captured browser exit and private profile retirement.")
}

_APNR_Main() {
	global _APNR, _VendorDir, _SharedDir, _APNR_Driver, WEBVIEW_SHARED_UDIR, _ActPickWeb_ProgramCapturing
	global _I18nLocale := "en", _LLM_Menu := Map("n_predictions", 3)
	if A_Args.Length != 3
		ExitApp(2)
	Persistent(true)
	_APNR := {Root: A_Args[1], Failure: 0, Windows: [], Hwnds: [], KeeperGui: 0, Keeper: 0, Environment: 0, BrowserVersion: "", PrivateFolder: false,
		Browsers: [], BrowserPid: 0, BrowserRetired: false, ProfileRetired: false, Profile: "", ProfileOwned: false, CaptureDebt: 0, UnobservedBrowser: false,
		Closed: false, Confirmed: 0, NativeClose: false, ReopenedConfirmed: false, Frames: [], Assets: Map(),
		Phase: "initialized", PhaseSerial: 0, DiagnosticStarted: A_TickCount, PageCalls: 0, ScriptCalls: 0,
		PrimaryPhase: "", DiagnosticFailure: 0}
	OnError(_APNR_OnError)
	OnExit(_APNR_Close)
	Primary := 0
	try {
		_APNR_Require(_APNR_Hash(A_ScriptFullPath) == A_Args[2] && _APNR_Hash(A_AhkPath) == A_Args[3],
			"The child source and interpreter must match the launcher's measured inputs.")
		_APNR_Phase("assets-before")
		_APNR_CopyAssets()
		_APNR_Phase("assets-after")
		_VendorDir := _APNR_Driver . "\vendor"
		_APNR_Phase("profile-before")
		_APNR.Profile := WebView_NewProfilePath("ergopti_action_picker_native_")
		FSCreateDirectoryExclusiveStrict(_APNR.Profile)
		_APNR.ProfileOwned := true
		WEBVIEW_SHARED_UDIR := _APNR.Profile
		_APNR_Phase("profile-after")
		_ActPickWeb_ProgramCapturing := true
		SetTimer(_APNR_Timeout, -60000)
		_APNR.UnobservedBrowser := true
		_APNR_Phase("environment-create-before")
		Environment := WebView_SharedEnvironment(_VendorDir . "\64bit\WebView2Loader.dll")
		_APNR_Phase("environment-create-after")
		_APNR.BrowserVersion := Environment.BrowserVersionString
		_APNR.PrivateFolder := StrCompare(RTrim(Environment.UserDataFolder, "\"), RTrim(_APNR.Profile, "\"), false) == 0
		_APNR_Require(_APNR.PrivateFolder && _APNR.BrowserVersion != "",
			"The real installed environment must report the exact private profile and browser version.")
		_APNR.KeeperGui := Gui("+ToolWindow -Caption")
		_APNR_Phase("keeper-create-before")
		_APNR.Keeper := WebView2.create(_APNR.KeeperGui.Hwnd, , Environment)
		_APNR_Phase("keeper-create-after")
		_APNR.Keeper.IsVisible := false
		Core := _APNR.Keeper.CoreWebView2
		_APNR.BrowserPid := Core.BrowserProcessId
		_APNR.Environment := Core.Environment
		_APNR_CaptureBrowser(Core)
		_APNR_Phase("profile-watch-before")
		WebView_WatchProfile(_APNR.Profile, Core)
		_APNR_Phase("profile-watch-after")
		Core := 0, Environment := 0
		_APNR_Phase("public-lifecycle-before")
		_APNR_Run()
		_APNR_Phase("public-lifecycle-after")
	} catch as Failure {
		Primary := Failure
		_APNR.PrimaryPhase := _APNR.Phase
	} finally {
		SetTimer(_APNR_Timeout, 0)
		try _APNR_Close()
		catch as Failure {
			if !IsObject(Primary) {
				Primary := Failure
				_APNR.PrimaryPhase := _APNR.Phase
			}
		}
		OnExit(_APNR_Close, 0)
		OnError(_APNR_OnError, 0)
	}
	if !IsObject(Primary) && IsObject(_APNR.Failure)
		Primary := _APNR.Failure
	if !IsObject(Primary) && IsObject(_APNR.DiagnosticFailure)
		Primary := _APNR.DiagnosticFailure
	if IsObject(Primary) {
		FileAppend("FAIL action-picker-native " . Primary.Message . " [" . Primary.File . ":" . Primary.Line
			. "] type=" . Type(Primary) . " primary_phase=" . _APNR.PrimaryPhase
			. " last_phase=" . _APNR.Phase . " ordinal=" . _APNR.PhaseSerial . "`n", "*", "UTF-8-RAW")
		ExitApp(1)
	}
	Receipt := Map("child_pid", DllCall("GetCurrentProcessId"), "source_sha256", A_Args[2], "runtime_sha256", A_Args[3],
		"browser_handles", _APNR.Browsers.Length, "browser_pid", _APNR.BrowserPid, "browser_retired", _APNR.BrowserRetired, "profile_retired", _APNR.ProfileRetired,
		"native_close", _APNR.NativeClose, "reopened_confirmed", _APNR.ReopenedConfirmed,
		"private_folder", _APNR.PrivateFolder, "browser_version", _APNR.BrowserVersion, "windows", _APNR.Windows.Length, "confirmed", _APNR.Confirmed, "frames", _APNR.Frames, "assets", _APNR.Assets)
	FileAppend("RECEIPT action-picker-native " . KL_JsonEncode(Receipt) . "`n", "*", "UTF-8-RAW")
	ExitApp(0)
}

_APNR_Main()
