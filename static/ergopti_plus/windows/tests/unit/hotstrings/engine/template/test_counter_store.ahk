; tests/unit/hotstrings/engine/template/test_counter_store.ahk

; ==============================================================================
; MODULE: Hotstring Template Counters (Windows)
; DESCRIPTION:
; {counter:NAME} reads the next value without persisting it; the run commits
; the renderer's values after its last operation (counters.ahk). The file is
; the layout macOS writes ({"counters":{...},"version":1}); a damaged or newer
; file refuses the counter instead of restarting at 1, and is left untouched.
; ==============================================================================

#Requires AutoHotkey v2.0

_TCS_Path() {
	Folder := A_Temp . "\ergopti_template_counters_" . ProcessExist()
	DirCreate(Folder)
	Path := Folder . "\counters.json"
	if FileExist(Path)
		FileDelete(Path)
	return Path
}

_TCS_ReadAndCommit() {
	Path := _TCS_Path()
	AssertEqual(1, HsTplCountersNext(Path, "invoice"), "an absent file starts at one")
	AssertFalse(FileExist(Path) != "", "reading writes nothing")
	AssertTrue(HsTplCountersCommit(Path, [Map("counter", "invoice", "value", 1)]), "a commit writes")
	AssertEqual('{"counters":{"invoice":1},"version":1}' . "`n", FileRead(Path, "UTF-8"), "in the shared layout")
	AssertEqual(2, HsTplCountersNext(Path, "invoice"), "the next value follows the committed one")
	AssertEqual(1, HsTplCountersNext(Path, "other"), "each name counts on its own")
	AssertTrue(HsTplCountersCommit(Path, [Map("counter", "b", "value", 7), Map("counter", "invoice", "value", 2)]),
		"several commits")
	AssertEqual('{"counters":{"b":7,"invoice":2},"version":1}' . "`n", FileRead(Path, "UTF-8"),
		"names sorted, the others kept")
	AssertTrue(HsTplCountersCommit(Path, []), "nothing to commit is a success")
}
Test("hotstring template counters: read without persisting, commit in the shared layout (template-counters)",
	_TCS_ReadAndCommit)

_TCS_DamagedFileRefused() {
	Path := _TCS_Path()
	for Content in ["{not json", '{"counters":{"a":1},"version":2}', '{"counters":{"a":-1},"version":1}',
			'{"a":1}'] {
		FileOpen(Path, "w", "UTF-8-RAW").Write(Content)
		AssertEqual("", HsTplCountersNext(Path, "a"), "an untrusted file refuses the counter: " . Content)
		AssertFalse(HsTplCountersCommit(Path, [Map("counter", "a", "value", 2)]), "and is never rewritten")
		AssertEqual(Content, FileRead(Path, "UTF-8"), "the file is left alone")
	}
}
Test("hotstring template counters: a damaged or newer file refuses instead of restarting (template-counters)",
	_TCS_DamagedFileRefused)

_TCS_RendererUsesTheStore() {
	Path := _TCS_Path()
	Compiled := HsTplAdmitEntry("{counter:n}-{counter:n}", 1, false)
	Env := {Os: "windows", Now: Map(), Timestamp: 0, Provider: HsTplValuesProvider(Map()),
		Counter: HsTplCountersNext.Bind(Path)}
	Result := HsTplRender(HsTplSharedRegistry(), Compiled, Env)
	AssertEqual("1-1", Result["ops"][1]["text"], "one value per expansion even when used twice")
	AssertEqual(1, Result["commits"].Length, "one commit")
	AssertFalse(FileExist(Path) != "", "rendering persists nothing")
	FileOpen(Path, "w", "UTF-8-RAW").Write("{not json")
	Result := HsTplRender(HsTplSharedRegistry(), Compiled, Env)
	AssertEqual("counter_unavailable", Result.Get("reason", ""), "a damaged file refuses the expansion")
}
Test("hotstring template counters: the renderer reads the store and a damaged file refuses (template-counters)",
	_TCS_RendererUsesTheStore)
