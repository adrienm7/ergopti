; tests/unit/layouts/engine/keylayout/test_catalogue_refresh_edges.ahk

; ==============================================================================
; MODULE: Catalogue Refresh Edge Behaviour
; DESCRIPTION:
; What a clone asks git, what an index without an ETag asks the registry, and
; what a caller or the log is told when a response or its cache is unusable.
; ==============================================================================

#Requires AutoHotkey v2.0





; Runs Body with the git seam open and the two shell entry points replaced.
_CRE_WithShell(Git, Body, Spawned) {
	global _LayoutCatalogueRegistryChangesFn
	Saved := _LayoutCatalogueRegistryChangesFn
	Spawn(This, Program, Args, *) {
		Spawned.Push({Program: Program, Args: Args})
		return {start: (*) => false}
	}
	try {
		_LayoutCatalogueRegistryChangesFn := 0
		ShellRunner_FindOnPath.DefineProp("Call", {call: (This, *) => Git})
		ShellRunner_SpawnTreeOwned.DefineProp("Call", {call: Spawn})
		Body.Call()
	} finally {
		ShellRunner_FindOnPath.DeleteProp("Call")
		ShellRunner_SpawnTreeOwned.DeleteProp("Call")
		_LayoutCatalogueRegistryChangesFn := Saved
	}
}

_CRE_Git() {
	Answers := [], Spawned := []
	Keep(Changes, GitError) => Answers.Push(GitError)
	_CRE_WithShell("", () => _LayoutCatalogueRegistryChanges(Keep), Spawned)
	AssertEqual("git is not on the PATH", Answers[1])
	AssertEqual(0, Spawned.Length, "nothing is started without git")
	_CRE_WithShell("C:\git.exe", () => _LayoutCatalogueRegistryChanges(Keep), Spawned)
	AssertEqual("git status could not start", Answers[2], "a refused start is answered")
	AssertEqual("C:\git.exe", Spawned[1].Program)
	AssertEqual("-C", Spawned[1].Args[2])
	Folder := Spawned[1].Args[3]
	AssertEqual(RTrim(LayoutRegistry_BundledDir(), "\"), Folder, "no trailing backslash reaches the argument list")
}
Test("layout catalogue refresh edges: a clone asks git for its registry folder only", _CRE_Git)

_CRE_NoEtag(Dir) {
	_CRB_Write(Dir . "index.json", '{"layouts":[]}')
	Request := _CRB_Request(), Queue := []
	Request.Status := 304
	LayoutCatalogue_Refresh(Dir, (*) => 0, _CRB_Transport(Request, Queue), 0, false)
	while Queue.Length
		Queue.RemoveAt(1)[1].Call()
	AssertContains(ArrayJoin(Request.Calls, "`n"), "send", "PRECONDITION: the request went out")
	AssertFalse(InStr(ArrayJoin(Request.Calls, "`n"), "If-None-Match"), "an index without an ETag is asked unconditionally")
}
Test("layout catalogue refresh edges: no conditional request without an ETag", () => _CRB_WithDir(_CRE_NoEtag))

; Delivers one index response to a fresh owner of Dir and returns its outcomes.
_CRE_Deliver(Dir, Response) {
	global _LayoutCatalogueLast
	Previous := _LayoutCatalogueLast, Outcomes := []
	try {
		Owner := _LayoutCatalogueAcquireRefresh(Dir, (Outcome) => Outcomes.Push(Outcome))
		_LayoutCatalogueOnIndex(Owner, Dir, 0, 0, 200, "", "", Response)
	} finally _LayoutCatalogueLast := Previous
	return Outcomes
}

_CRE_Oversize(Dir) {
	Outcomes := _CRE_Deliver(Dir, {ReadText: (*) => false, Remove: (*) => 1, Path: ""})
	AssertContains(Outcomes[1]["error"]["detail"], "exceeds the download bound")
}
Test("layout catalogue refresh edges: an index past its bound says so", () => _CRB_WithDir(_CRE_Oversize))

_CRE_StaleEtag(Dir) {
	DirCreate(Dir . "index.etag")
	Outcomes := []
	Response := {ReadText: (*) => '{"layouts":[]}', Publish: (*) => 1, Remove: (*) => 1, Path: ""}
	Lines := _CRB_Logged(() => (Outcomes := _CRE_Deliver(Dir, Response)))
	AssertEqual("network", Outcomes[1]["source"], "the fresh index is served all the same")
	AssertTrue(_CRB_HasLine(Lines, "[ERROR]", "cannot remove"), "the stale ETag is reported")
}
Test("layout catalogue refresh edges: an ETag that cannot be removed is reported", () => _CRB_WithDir(_CRE_StaleEtag))
