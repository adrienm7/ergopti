; keyboard/engine/gifs/window.ahk

; ==============================================================================
; MODULE: GIF Search Window (Windows)
; DESCRIPTION:
; Hosts the shared page of the GIF search (common/ui/gif_search) on WebView2 and gives
; its session (keyboard/engine/gifs/session.ahk) what Windows has: a key sealed for the
; account of the user, the managed network requests, the clipboard and the browser.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\session.ahk

/**
 * Opens the search of GIFs and memes, or brings forward the window already open.
 * @param {Func} OpenFn Test seam: OpenFn(Opts) with WebViewHost.TryOpen's result.
 * @param {Func} PortsFn Test seam: PortsFn(Catalog), what this computer gives the session.
 * @returns {Boolean} Whether a window is open.
 */
GifSearch_OpenWindow(OpenFn := 0, PortsFn := GifSearch_Ports) {
	if !HasMethod(OpenFn, "Call")
		OpenFn := (Opts) => WebViewHost.TryOpen(WindowApp.GIF_SEARCH, Opts)
	Catalog := JsonParse(FSReadStrict(_SharedDir . "\keyboard\data\gif_sites.json"))
	Page := { Host: 0 }
	Ports := PortsFn(Catalog)
	Ports["Catalog"] := Catalog
	Ports["Push"] := (Json) => _GifSearch_Tell(Page.Host, Json)
	Session := GifSearchSession(Ports)
	LoggerInfo("Gifs", "Opening the search of GIFs and memes.")
	Deliver(Host, Message) {
		Page.Host := Host
		Answer := Session.Handle(Message)
		if Answer["close"]
			Host.Close()
		else if Answer["reply"] != ""
			_GifSearch_Tell(Host, Answer["reply"])
	}
	; A configuration window too: it opens while paused, and a search then has no answer.
	Host := OpenFn.Call(Map("RunsWhilePaused", true,
		"OnReady", (ReadyHost) => Deliver(ReadyHost, "ready"),
		"OnMessage", Deliver,
		"OnClosed", (*) => Session.Closed := true))
	return IsObject(Host)
}

_GifSearch_Tell(Host, Json) {
	if IsObject(Host)
		Host.Eval("window.receiveGifSearch(" . Json . ")")
}

/**
 * What this computer gives the session.
 * @param {Map} Catalog gif_sites.json.
 * @param {String} Folder The folder of the choices, and of the picture copied last.
 * @param {Func} RequestFn Starts a request, GifSearchRequest unless a test stands in for the network.
 * @returns {Map} GifSearchSession's ports, without the catalog and the page.
 */
GifSearch_Ports(Catalog, Folder := AppFoldersRoot(), RequestFn := GifSearchRequest) {
	Path := Folder . Catalog["file"], Limits := Catalog["limits"]
	Requests := { Search: 0, Picture: 0 }
	Ask(Purpose, Address, Output, Done) {
		; A new request takes the place of the last one of its kind.
		if IsObject(Requests.%Purpose%)
			Requests.%Purpose%.Stop()
		Requests.%Purpose% := RequestFn(Address, Limits, Output, Done)
	}
	return Map(
		"Load", () => _GifSearch_ReadChoices(Path),
		"Save", (Json) => _GifSearch_WriteChoices(Path, Json),
		"Seal", LLM_ApiToken_Encrypt,
		"Open", _GifSearch_OpenKey,
		"Search", (Address, Done) => Ask("Search", Address, "", Done),
		"Take", (Address, Done) => Ask("Picture", Address, Folder . "picture.download",
			(Status, *) => Done(Status == Catalog["answered"] && GifSearch_Copy(Folder, "picture.download", Catalog))),
		"Visit", (Address) => ExternalUrl_OpenHttp(Address),
		"Language", I18nGetLocale)
}

; The key behind a reference, or "" when this Windows account cannot open it.
_GifSearch_OpenKey(Reference) {
	Key := LLM_ApiToken_Decrypt(Reference)
	return Key is String && !LLM_ApiToken_Unusable(Key) ? Key : ""
}

; What the file of the choices holds, or 0 when there is none or when it is damaged.
_GifSearch_ReadChoices(Path) {
	Kept := FSReadWithStatus(Path)
	if Kept["status"] == FS_STATUS_ABSENT
		return 0
	try {
		Choices := JsonParse(Kept["content"])
		if Choices is Map
			return Choices
	}
	LoggerWarn("Gifs", "The choices of the GIF search are damaged: the search starts off again.")
	return 0
}

_GifSearch_WriteChoices(Path, Json) {
	static Sequence := 0
	Sequence += 1
	if FSWriteReplaceOwned(Path, Json, "." . A_ScriptHwnd . "-" . Sequence . ".tmp", &Detail)
		return true
	LoggerWarn("Gifs", "The choices of the GIF search could not be written ({1}).", Detail)
	return false
}

/**
 * Puts the picture just brought on the clipboard, under a name that says what it is.
 * @param {String} Folder With its trailing backslash.
 * @param {String} Name The file the picture was brought to.
 * @param {Map} Catalog gif_sites.json: the name the picture takes, and how each kind starts.
 * @returns {Boolean}
 */
GifSearch_Copy(Folder, Name, Catalog) {
	PictureName := Catalog["picture_name"]
	try {
		Brought := FSOpenRead(Folder . Name), Start := Buffer(Min(Brought.Length, Catalog["picture_start_bytes"]))
		Brought.RawRead(Start), Brought.Close()
		Kind := CB_PictureKind(Start, Catalog["pictures"])
		if Kind == ""
			throw Error("not a picture")
		; One picture at most: the last one goes.
		Loop Files Folder . PictureName . ".*"
			FSDelete(A_LoopFileFullPath)
		Path := Folder . PictureName . "." . Kind
		if !FSAtomicMoveReplace(Folder . Name, Path)
			throw Error("the picture could not take its name")
		return CB_WriteFile(Path)
	} catch as Err {
		LoggerWarn("Gifs", "A picture did not reach the clipboard ({1}).", Err.Message)
		return false
	}
}

/**
 * One request of the GIF search, followed until it ends.
 */
class GifSearchRequest {
	/**
	 * @param {String} Address
	 * @param {Map} Limits gif_sites.json's.
	 * @param {String} Output The file the bytes go to, or "" to read a text.
	 * @param {Func} Done Done(Status, Text), status 0 when no whole answer came.
	 * @param {Func} RequestFn Test seam: CurlAsyncRequest.
	 */
	__New(Address, Limits, Output, Done, RequestFn := CurlAsyncRequest) {
		this.Done := Done, this.Stopped := false, this.Sent := false
		this.Http := RequestFn()
		this.Tick := ObjBindMethod(this, "Look")
		try {
			this.Http.SetManagedRouting(0, () => !this.Stopped)
			this.Http.SetDeadline(A_TickCount, Limits["timeout_ms"])
			this.Http.Open("GET", Address, true)
			if Output != ""
				this.Http.SetOutputFile(Output)
			this.Http.SetMaxResponseBytes(Limits["bytes"][Output == "" ? "search" : "picture"])
			this.Sent := this.Http.Send()
		} catch as Err
			LoggerWarn("Gifs", "A request of the GIF search was not sent ({1}).", Type(Err))
		TimerSetCallback(this.Tick, TimingsGet("adapters", "http_managed_wait_poll_ms"))
	}

	; Ends the request when it answered, or when nothing can come any more.
	Look() {
		if this.Sent && !this.Http.WaitForResponse(0) && !this.Http.Aborted
			return
		TimerSetCallback(this.Tick, 0)
		if !this.Stopped
			this.Done.Call(this.Sent && !this.Http.Aborted ? this.Http.Status : 0, this.Http.ResponseText)
		this.Stopped := true
	}

	; Drops the request: nobody waits for its answer.
	Stop() {
		if this.Stopped
			return
		this.Stopped := true
		TimerSetCallback(this.Tick, 0)
		this.Http.Abort()
	}
}
