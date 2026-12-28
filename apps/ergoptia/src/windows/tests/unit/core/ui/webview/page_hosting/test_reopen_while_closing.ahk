; tests/unit/core/ui/webview/page_hosting/test_reopen_while_closing.ahk

; ==============================================================================
; MODULE: Reopening a Window That Is Closing Tests
; DESCRIPTION:
; A window closed while its browser is being created lives until the browser
; answers. Asked for again before that, a new one takes its place and opens once
; the first has given everything back: two browsers created at once would refuse
; the second while the first of a session starts.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\page_host_double.ahk

; Runs Body(Story) with a browser that calls Story.During[N](Host) while the Nth is created.
_RWC_With(Body) {
	global WebView2
	HadWebView2 := IsSet(WebView2)
	Saved := Map()
	for Name in ["_RuntimeAvailable", "_ShowWindow", "_CreateController"]
		Saved[Name] := WebViewHost.Prototype.GetOwnPropDesc(Name)
	SavedInstances := WebViewHost._Instances, SavedManifest := WebViewHost._ManifestCache
	Story := {Steps: [], During: Map(), Hosts: []}
	Create(Host, PlaceholderHwnd, Loader) {
		Story.Hosts.Push(Host)
		Rank := Story.Hosts.Length
		Story.Steps.Push("create " . Host.Opts["Title"])
		if Story.During.Has(Rank)
			Story.During[Rank].Call(Host)
		return _HBCT_Controller(PlaceholderHwnd, [])
	}
	WebViewHost.Prototype.DefineProp("_RuntimeAvailable", {Call: (*) => true})
	WebViewHost.Prototype.DefineProp("_ShowWindow", {Call: (Host, Window, *) => Window.Show("Hide w320 h240")})
	WebViewHost.Prototype.DefineProp("_CreateController", {Call: Create})
	WebViewHost._Instances := Map(), WebViewHost._ManifestCache := Map("private", _HBCT_Entry())
	try {
		if !HadWebView2
			WebView2 := {}
		Body(Story)
	} finally {
		for Host in Story.Hosts
			Host.Close()
		for Name, Desc in Saved
			WebViewHost.Prototype.DefineProp(Name, Desc)
		WebViewHost._Instances := SavedInstances, WebViewHost._ManifestCache := SavedManifest
		if !HadWebView2
			WebView2 := unset
	}
}

_RWC_Opts(Story, Title, More*) => Map("Title", Title, "SkipI18nSeed", true,
	"OnClosed", (*) => Story.Steps.Push("closed " . Title), More*)
_RWC_Steps(Story) => ArrayJoin(Story.Steps, ",")

_RWC_OpensOnceTheFirstIsGone(Story) {
	Asked := 0, Again := 0
	Reopen(Host) {
		Host._OnClose(Host.Gui)
		Asked := WebViewHost.TryOpen("private", _RWC_Opts(Story, "second"))
		Story.Steps.Push("asked")
		AssertFalse(Asked == Host, "the closing window is not handed back")
		AssertEqual(0, Asked.Gui, "the new one waits")
		AssertTrue(WebViewHost.IsOpen("private"))
		Again := WebViewHost.TryOpen("private", _RWC_Opts(Story, "third"))
	}
	Story.During[1] := Reopen
	First := WebViewHost.TryOpen("private", _RWC_Opts(Story, "first"))
	AssertEqual("create first,asked,closed first,create second", _RWC_Steps(Story),
		"the second opens once the first gave everything back")
	AssertTrue(First.ResetDone, "the closed window stays closed")
	AssertTrue(Again == Asked, "a third request joins the one that waits")
	AssertTrue(Asked.HasOwnProp("Controller") && Asked.Gui != 0, "the new window holds its page")
	AssertFalse(Asked.CloseRequested || Asked.ResetDone || Asked.BuildActive)
	AssertTrue(WebViewHost._Instances["private"] == Asked, "and is the one brought forward next")
	Asked.Close()
	AssertEqual(2, Story.Hosts.Length, "a request is served once")
}
Test("page host: a window asked for while it closes opens once the first is gone (host-reopen-while-closing)",
	(*) => _RWC_With(_RWC_OpensOnceTheFirstIsGone))

_RWC_ClosedAndAskedInTurn(Story) {
	Last := 0
	Reopen(Title, Host) {
		Host.Close()
		Last := WebViewHost.TryOpen("private", _RWC_Opts(Story, Title))
	}
	Story.During[1] := Reopen.Bind("second"), Story.During[2] := Reopen.Bind("third")
	WebViewHost.TryOpen("private", _RWC_Opts(Story, "first"))
	AssertEqual("create first,closed first,create second,closed second,create third", _RWC_Steps(Story))
	AssertTrue(WebViewHost._Instances["private"] == Last)
	AssertTrue(Last.HasOwnProp("Controller"))
}
Test("page host: a window closed and asked for in turn ends open (host-reopen-while-closing)",
	(*) => _RWC_With(_RWC_ClosedAndAskedInTurn))

_RWC_WaitingClosed(Story) {
	Story.During[1] := (Host) => (Host.Close(), WebViewHost.TryOpen("private", _RWC_Opts(Story, "second")).Close())
	WebViewHost.TryOpen("private", _RWC_Opts(Story, "first"))
	AssertEqual("create first,closed second,closed first", _RWC_Steps(Story), "a request withdrawn opens nothing")
	AssertFalse(WebViewHost.IsOpen("private"))
}
Test("page host: a window closed while it waits never opens (host-reopen-while-closing)",
	(*) => _RWC_With(_RWC_WaitingClosed))

_RWC_WithdrawnThenAsked(Story) {
	Last := 0
	Reopen(Host) {
		Host.Close()
		WebViewHost.TryOpen("private", _RWC_Opts(Story, "second")).Close()
		Last := WebViewHost.TryOpen("private", _RWC_Opts(Story, "third"))
		Story.Steps.Push("asked")
	}
	Story.During[1] := Reopen
	WebViewHost.TryOpen("private", _RWC_Opts(Story, "first"))
	AssertEqual("create first,closed second,asked,closed first,create third", _RWC_Steps(Story),
		"the last request waits too: the first browser is still being created")
	AssertTrue(WebViewHost._Instances["private"] == Last)
}
Test("page host: a request withdrawn then made again still waits its turn (host-reopen-while-closing)",
	(*) => _RWC_With(_RWC_WithdrawnThenAsked))

_RWC_AskedByTheOwner(Story) {
	Waiting := 0, FromOwner := 0
	First := _RWC_Opts(Story, "first")
	First["OnClosed"] := (*) => FromOwner := WebViewHost.TryOpen("private", _RWC_Opts(Story, "owner"))
	Story.During[1] := (Host) => (Host.Close(), Waiting := WebViewHost.TryOpen("private", _RWC_Opts(Story, "second")))
	WebViewHost.TryOpen("private", First)
	AssertTrue(FromOwner == Waiting, "an owner told of the close finds the window that waits")
	AssertEqual("create first,create second", _RWC_Steps(Story), "one window opens")
}
Test("page host: an owner reopening at the close joins the waiting window (host-reopen-while-closing)",
	(*) => _RWC_With(_RWC_AskedByTheOwner))

_RWC_FirstRefused(Story) {
	Refuse(Host) {
		Host.Close()
		WebViewHost.TryOpen("private", _RWC_Opts(Story, "second"))
		throw Error("no controller")
	}
	Story.During[1] := Refuse
	WebViewHost.TryOpen("private", _RWC_Opts(Story, "first"))
	AssertEqual("create first,closed first,create second", _RWC_Steps(Story), "the first's refusal is not the second's")
	AssertTrue(WebViewHost.IsOpen("private"))
}
Test("page host: a browser refused to a closed window leaves the next one its chance (host-reopen-while-closing)",
	(*) => _RWC_With(_RWC_FirstRefused))

_RWC_SeveralNeverWait(Story) {
	Other := 0
	Story.During[1] := (Host) => (Host.Close(),
		Other := WebViewHost.TryOpen("private", _RWC_Opts(Story, "other", "AllowMultiple", true)))
	WebViewHost.TryOpen("private", _RWC_Opts(Story, "first"))
	AssertEqual("create first,create other,closed first", _RWC_Steps(Story), "a window of several is built at once")
	AssertTrue(Other.HasOwnProp("Controller"))
	AssertEqual(0, WebViewHost._Instances.Count)
}
Test("page host: a window of several does not wait for a closing one (host-reopen-while-closing)",
	(*) => _RWC_With(_RWC_SeveralNeverWait))
