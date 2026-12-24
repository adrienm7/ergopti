; tests/unit/layouts/engine/keylayout/catalogue_behaviour_support.ahk

; ==============================================================================
; MODULE: Catalogue Behaviour Fixtures
; DESCRIPTION:
; Temporary folders, index entries that really describe their text, recording
; callbacks and scripted transfers, shared by the catalogue behaviour tests.
; The network is a request whose answer, waits and aborts each test scripts.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_CRB_TempDir() {
	Dir := A_Temp . "\catalogue_behaviour_" . A_TickCount . "_" . Random(1000, 9999) . "\"
	DirCreate(Dir)
	return Dir
}

; Runs Body(Dir) in a temporary folder with the one-operation slot idle after it.
_CRB_WithDir(Body) {
	Dir := _CRB_TempDir()
	try Body.Call(Dir)
	finally {
		_LayoutCatalogueRelease()
		DirDelete(Dir, true)
	}
}

_CRB_Write(Path, Text) {
	SplitPath(Path, , &Parent)
	DirCreate(Parent)
	File := FileOpen(Path, "w", "UTF-8-RAW")
	File.Write(Text)
	File.Close()
}

_CRB_Read(Path) => FileRead(Path, "UTF-8-RAW")

; The error Fn raised, 0 when it returned.
_CRB_Caught(Fn) {
	try Fn()
	catch as Err
		return Err
	return 0
}

_CRB_AssertRefused(Fragment, Fn, Label) {
	Err := _CRB_Caught(Fn)
	AssertTrue(IsObject(Err), Label . ": refused")
	AssertContains(Err.Message, Fragment, Label)
	return Err
}

_CRB_Bytes(Text) => StrPut(Text, "UTF-8") - 1

; An index entry that really describes Text.
_CRB_Entry(Id, Text := "<keyboard/>", Extra*) {
	Entry := Map("id", Id, "file", Id . "/" . Id . ".keylayout", "sha256", CryptoSha256(Text),
		"size", _CRB_Bytes(Text), "version", "1.0", "platforms", ["macos", "windows"])
	loop Extra.Length // 2
		Entry[Extra[A_Index * 2 - 1]] := Extra[A_Index * 2]
	return Entry
}

_CRB_Index(Entries*) => Map("layouts", Entries)

; A finish or completion callback that keeps its arguments, padded to four.
_CRB_Recorder(Calls) {
	Record(Args*) {
		while Args.Length < 4
			Args.Push("")
		Calls.Push(Args)
	}
	return Record
}

; Runs Body with every log line kept, repeats included.
_CRB_Logged(Body) {
	global _LOGGER_REPEAT_ENABLED
	Previous := _LOGGER_REPEAT_ENABLED, Lines := []
	_LOGGER_REPEAT_ENABLED := false
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body()
	finally {
		LoggerClearTestSink()
		_LOGGER_REPEAT_ENABLED := Previous
	}
	return Lines
}

_CRB_HasLine(Lines, Needles*) {
	for Line in Lines {
		All := true
		for Needle in Needles
			All := All && InStr(Line, Needle, true)
		if All
			return true
	}
	return false
}

; A request whose answer, waits and aborts are scripted, recording each call.
class _CRB_Request {
	Calls := []
	Status := 200
	Body := ""
	Ready := true
	Sent := true
	AbortAnswer := 1
	Waits := 0
	Aborts := 0
	WaitError := ""
	Path := ""
	SetManagedRouting(Owner, IsCurrent) {
		this.Calls.Push("routing"), this.IsCurrent := IsCurrent
	}
	SetDeadline(Started, Budget) {
		this.Calls.Push("deadline " . Budget), this.Started := Started
	}
	Open(Method, Url, Async) {
		this.Calls.Push("open " . Method . " " . Url . " " . Async)
	}
	SetRequestHeader(Name, Value) {
		this.Calls.Push("header " . Name . "=" . Value)
	}
	SetProxy(Proxy) {
		this.Calls.Push("proxy " . Proxy)
	}
	SetTimeouts(Resolve, Connect, Send, Receive) {
		this.Calls.Push("timeouts " . Resolve . " " . Connect . " " . Send . " " . Receive)
	}
	SetOutputFile(Path) {
		this.Path := Path
	}
	SetMaxResponseBytes(Bytes) {
		this.Calls.Push("bound " . Bytes)
	}
	Send() {
		this.Calls.Push("send")
		if this.Body != ""
			_CRB_Write(this.Path, this.Body)
		return this.Sent
	}
	WaitForResponse(Seconds) {
		this.Waits += 1
		if this.WaitError != ""
			throw Error(this.WaitError)
		return this.Ready
	}
	GetResponseHeader(Name) => Name == "ETag" ? '"tag"' : ""
	Abort() {
		this.Aborts += 1
		return this.AbortAnswer
	}
}

; Queue receives every scheduled poll as [Fn, DelayMs]; the test runs them.
_CRB_Transport(Request, Queue, Managed := false) {
	Transport := Map("request", () => Request, "schedule", (Fn, DelayMs) => Queue.Push([Fn, DelayMs]))
	if Managed
		Transport["managed"] := true
	else
		Transport["resolve_proxy"] := (Urls, Callback) => Callback.Call(Map(Urls[1], "proxy:1"))
	return Transport
}

; A transport answering each URL with its body, or HTTP 404; Urls keeps the order.
_CRB_Serving(Served, Urls) {
	Make() {
		Request := _CRB_Request()
		Request.DefineProp("Open", {Call: (Self, Method, Url, Async) => (Urls.Push(Url),
			Self.Status := Served.Has(Url) ? 200 : 404, Self.Body := Served.Get(Url, "missing"))})
		return Request
	}
	return Map("request", Make, "schedule", (Fn, DelayMs) => Fn.Call(),
		"resolve_proxy", (Asked, Callback) => Callback.Call(Map(Asked[1], "")))
}
