; tests/support/updater/webview_double.ahk

; ==============================================================================
; MODULE: Browser Double Of The Updater's Windows
; DESCRIPTION:
; What the updater's tests put in place of WebView2: a browser that opens no
; page, remembers what the window asked of it and what the page would receive,
; and lets a test speak as the page.
;
; FEATURES & RATIONALE:
; 1. The windows, their timers and their events stay the real ones: only the
;    browser objects are replaced, so a case runs the code a user runs.
; 2. A real browser answers late and lets anything happen meanwhile. Every
;    request made to the double can run a hook first: a case closes, replaces
;    or navigates the window exactly there.
; ==============================================================================

#Requires AutoHotkey v2.0

; The vendored binding, which no test loads; set only while a double runs.
global WebView2 := unset

class UpdaterBrowser {
	; Runs Fn(Browser) while every window that opens gets this browser. The
	; caller closes its windows; the browser checks that none kept a controller.
	static Run(Fn) {
		global WebView2, _WebView_SharedEnv, _WebView_SharedEnvRetired, _ReadingPrefsViews
		Saved := {Env: _WebView_SharedEnv, Retired: _WebView_SharedEnvRetired, Views: _ReadingPrefsViews}
		PreviousCritical := Critical("Off")
		Browser := UpdaterBrowser()
		try {
			WebView2 := Browser
			_WebView_SharedEnv := Browser, _WebView_SharedEnvRetired := false, _ReadingPrefsViews := Map()
			Fn.Call(Browser)
			AssertEqual(0, A_IsCritical, "the caller's thread stays interruptible")
			for Controller in Browser.Controllers
				AssertEqual(1, Controller.Closes, "each browser is closed once with its window")
		} finally {
			WebView2 := unset
			_WebView_SharedEnv := Saved.Env, _WebView_SharedEnvRetired := Saved.Retired
			_ReadingPrefsViews := Saved.Views
			Critical(PreviousCritical)
		}
	}

	Controllers := []
	; The requests received, in order.
	Asked := []
	; What to run at a request, once: its name to a function.
	Hooks := Map()

	; The last opened window's browser and page.
	Controller => this.Controllers[this.Controllers.Length]
	Page => this.Controller.Page

	Reached(Name) {
		this.Asked.Push(Name)
		if this.Hooks.Has(Name)
			this.Hooks.Delete(Name).Call()
	}

	; How many requests of one kind were made.
	Count(Name) {
		Total := 0
		for Asked in this.Asked
			Total += Asked == Name
		return Total
	}

	create(Hwnd, Callback := 0, Environment := 0) {
		AssertTrue(DllCall("IsWindow", "Ptr", Hwnd, "Int"), "the browser opens in a real window")
		AssertTrue(Environment == this, "the browser shares the session's environment")
		New := UpdaterBrowserController(this, Hwnd)
		this.Controllers.Push(New)
		this.Reached("create")
		return New
	}
}

class UpdaterBrowserController {
	Closes := 0
	Fills := 0
	; The reasons given to each focus request.
	Focused := []

	__New(Browser, Hwnd) {
		this.Browser := Browser
		this.ParentWindow := Hwnd
		this.Page := UpdaterBrowserPage(Browser)
	}

	CoreWebView2 {
		get {
			this.Browser.Reached("page")
			return this.Page
		}
	}

	Fill() {
		this.Fills += 1
		this.Browser.Reached("fill")
	}

	MoveFocus(Reason) {
		this.Focused.Push(Reason)
		this.Browser.Reached("focus")
	}

	Close() {
		this.Closes += 1
		this.Page.Alive := false
		this.Browser.Reached("close")
	}
}

class UpdaterBrowserPage {
	static Serial := 0
	Alive := true
	; What the page received: the scripts of its birth, then those run in it.
	Seeds := []
	Scripts := []
	; Whether the browser says that a script ran.
	ScriptsRun := true
	Folders := Map()
	Address := ""
	OnMessage := 0
	OnNavigation := 0

	__New(Browser) {
		this.Browser := Browser
		this.Ptr := ++UpdaterBrowserPage.Serial
		this.Options := {AreDevToolsEnabled: true, AreDefaultContextMenusEnabled: true,
			IsStatusBarEnabled: true, AreBrowserAcceleratorKeysEnabled: true, IsSwipeNavigationEnabled: true}
	}

	Settings {
		get {
			this.Browser.Reached("settings")
			return this.Options
		}
	}

	Source {
		get {
			this.Browser.Reached("source")
			if !this.Alive
				throw Error("The page is closed")
			return this.Address
		}
	}

	WebMessageReceived(Handler) {
		this.OnMessage := Handler
		this.Browser.Reached("messages")
		return {Page: this}
	}

	NavigationCompleted(Handler) {
		this.OnNavigation := Handler
		this.Browser.Reached("navigations")
		return {Page: this}
	}

	SetVirtualHostNameToFolderMapping(Host, Folder, Access) {
		this.Folders[Host] := Folder . "|" . Access
		this.Browser.Reached("folder")
	}

	AddScriptToExecuteOnDocumentCreated(Script) {
		this.Seeds.Push(Script)
		this.Browser.Reached("seed")
	}

	Navigate(Address) {
		this.Address := Address
		this.Browser.Reached("navigate")
	}

	ExecuteScriptAsync(Script) {
		this.Scripts.Push(Script)
		this.Browser.Reached("script")
		return UpdaterBrowserOutcome(this.ScriptsRun)
	}

	; Speaks as the page: hands Text to the window, then runs what it deferred.
	; @param Message {String|Object} The text, or the whole arguments object.
	; @param Sender {Object} Another page, when this one is not the sender.
	Post(Message, Sender := this) {
		this.OnMessage.Call({Ptr: Sender.Ptr},
			IsObject(Message) ? Message : UpdaterBrowserMessage(this.Address, Message))
		TestTimerTurn()
	}

	; Says that the document finished loading, then runs what the window deferred.
	Loaded() {
		this.OnNavigation.Call({Ptr: this.Ptr}, {})
		TestTimerTurn()
	}
}

; One message as the browser hands it over; the hooks run at each read.
class UpdaterBrowserMessage {
	__New(Address, Text, OnSource := 0, OnRead := 0) {
		this.Address := Address
		this.Text := Text
		this.OnSource := OnSource
		this.OnRead := OnRead
	}

	Source {
		get {
			if IsObject(this.OnSource)
				this.OnSource.Call()
			return this.Address
		}
	}

	TryGetWebMessageAsString() {
		if IsObject(this.OnRead)
			this.OnRead.Call()
		return this.Text
	}
}

class UpdaterBrowserOutcome {
	__New(Ran) => this.Ran := Ran
	onSettled(Success, Failure) {
		if this.Ran
			Success.Call("null")
		else
			Failure.Call(Error("The script did not run"))
	}
}
