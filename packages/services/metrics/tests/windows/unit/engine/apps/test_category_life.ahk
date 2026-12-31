; tests/unit/metrics/engine/apps/test_category_life.ahk

; ==============================================================================
; MODULE: App Category Store Life Tests
; DESCRIPTION:
; The category store from its first start to the exit: what a refused file changes,
; which application is remembered, and what is still to be written at each point.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/category_home.ahk

_KCL_Text(Home) => FileRead(Home.Path, "UTF-8")

_KCL_NotStarted(Home) {
	AssertFalse(KL_AppCat_IsInitialized())
	AssertFalse(KL_AppCat_Init(""))
	AssertEqual(1, CategoryHome_Logged(Home, "Initialization requires a store directory."))
	AssertEqual("unknown", KL_AppCat_Get("code.exe"))
	AssertFalse(KL_AppCat_Set("code.exe", "mine"))
	AssertFalse(KL_AppCat_Reload())
	for Name in ["KL_AppCat_Get", "KL_AppCat_Set", "KL_AppCat_Reload"]
		AssertEqual(1, CategoryHome_Logged(Home, "'" . Name . "' called before KL_AppCat_Init()"))
	AssertFalse(KL_AppCat_Save())
	AssertEqual(0, KLAppCat.categories.Count)
}
Test("App category life: nothing is remembered before the store is open (category-life)",
	CategoryHome_Run.Bind(_KCL_NotStarted))

_KCL_FirstStart(Home) {
	KLAppCat.dirty := true
	AssertTrue(KL_AppCat_Init(Home.Root))
	AssertTrue(KL_AppCat_IsInitialized())
	AssertEqual(Home.Path, KLAppCat.file_path)
	AssertEqual(Home.Root, KLAppCat.metrics_root)
	AssertFalse(KLAppCat.dirty)
	AssertEqual(KLAppCatConst.DEFAULTS.Count, _KL_AppCat_DecodeStore(_KCL_Text(Home))["categories"].Count)
	AssertEqual(Home.Path, KLAppCat.store_model["path"])
	AssertFalse(KL_AppCat_Init(Home.Root))
	AssertEqual(1, CategoryHome_Logged(Home, "Duplicate initialization refused."))
	KLAppCat.file_path := ""
	AssertTrue(KL_AppCat_Init(Home.Root, "elsewhere"))
	AssertEqual("elsewhere", KLAppCat.metrics_root)
}
Test("App category life: the first start writes what the driver ships (category-life)",
	CategoryHome_Run.Bind(_KCL_FirstStart))

; An edit that a kill cut leaves its file: the next start removes it, not one just begun.
_KCL_LeftEdit(Home) {
	Left := Home.Path . ".appcat.4294967295-1.tmp", Begun := Home.Path . ".appcat.4294967295-2.tmp"
	for Path in [Left, Begun]
		FileAppend("apps", Path)
	FileSetTime("20250101", Left)
	AssertTrue(KL_AppCat_Init(Home.Root))
	AssertEqual("0 1", FSExists(Left) . " " . FSExists(Begun))
}
Test("App category life: the start removes the file of an edit that was cut (category-life)",
	CategoryHome_Run.Bind(_KCL_LeftEdit))

_KCL_RefusedFiles(Home) {
	Throwing := (*) => _KCL_Throw("no access")
	AssertFalse(KL_AppCat_InitWithIo(Home.Root, 0, Throwing))
	AssertEqual(1, CategoryHome_Logged(Home, "Cannot inspect app_categories.json: no access."))
	AssertFalse(KL_AppCat_InitWithIo(Home.Root, (*) => false, (*) => true))
	AssertEqual(1, CategoryHome_Logged(Home, "Cannot read existing app_categories.json"))
	AssertFalse(KL_AppCat_InitWithIo(Home.Root, (*) => "[]", (*) => true))
	AssertEqual(1, CategoryHome_Logged(Home, "Invalid app_categories.json; original preserved"))
	AssertFalse(KL_AppCat_InitWithIo(Home.Root, 0, 0, (*) => 0))
	AssertEqual(1, CategoryHome_Logged(Home, "without replacing an existing path"))
	AssertFalse(KL_AppCat_IsInitialized(), "a refused file opens nothing")
	AssertFalse(FileExist(Home.Path))
}
_KCL_Throw(Text) {
	throw Error(Text)
}
Test("App category life: a file that cannot be used opens no store (category-life)",
	CategoryHome_Run.Bind(_KCL_RefusedFiles))

_KCL_Discoveries(Home) {
	AssertTrue(KL_AppCat_Init(Home.Root))
	KLAppCat.save_fn := unset
	AssertEqual("unknown", KL_AppCat_Get(""))
	AssertEqual("unknown", KL_AppCat_Get("Unknown"))
	AssertFalse(KLAppCat.dirty, "no program, nothing to remember")
	AssertEqual("productive", KL_AppCat_Get("CODE.EXE"))
	AssertFalse(KLAppCat.dirty)
	AssertFalse(KLAppCat.HasOwnProp("save_fn"))
	try {
		AssertEqual("unknown", KL_AppCat_Get("New.exe"))
		AssertTrue(KLAppCat.dirty)
		AssertTrue(IsObject(KLAppCat.save_fn), "a write is planned")
		AssertEqual(0, KLAppCat.categories["new.exe"]["score"])
		AssertTrue(KL_AppCat_Save())
		AssertFalse(KLAppCat.dirty)
		AssertContains(_KCL_Text(Home), '"new.exe":{"type":"unknown","score":0}')
	} finally SetTimer(KLAppCat.save_fn, 0)
}
Test("App category life: an application seen for the first time is remembered (category-life)",
	CategoryHome_Run.Bind(_KCL_Discoveries))

_KCL_Edits(Home) {
	AssertTrue(KL_AppCat_Init(Home.Root))
	for Bad in [["", "x"], [5, "x"], ["code.exe", ""], ["code.exe", 5]]
		AssertFalse(KL_AppCat_Set(Bad*))
	Before := _KCL_Text(Home)
	AssertFalse(KL_AppCat_Set("code.exe", " "))
	AssertEqual(1, CategoryHome_Logged(Home, "Category edit did not commit"))
	AssertEqual(Before, _KCL_Text(Home))
	AssertEqual(0, KLAppCat.write_owner, "a refused edit lets the next one in")
	Previous := Critical(37)
	try {
		AssertTrue(KL_AppCat_Set("Code.exe", "mine"))
		AssertEqual(37, A_IsCritical)
	} finally Critical(Previous)
	AssertEqual("mine", KL_AppCat_Get("code.exe"))
	AssertFalse(KLAppCat.dirty)
	AssertContains(_KCL_Text(Home), '"code.exe":{"type":"mine","score":0}')
	Snapshot := KL_AppCat_EditorSnapshot("code.exe", Home.Root)
	AssertEqual("mine", Snapshot["current_type"])
	AssertEqual(0, Snapshot["current_score"])
	AssertTrue(KL_AppCat_CommitEdit(Snapshot, "work", 2))
	AssertTrue(KL_AppCat_Set("code.exe", "home"))
	AssertEqual(2, KLAppCat.categories["code.exe"]["score"], "a new label keeps the score")
	AssertContains(_KCL_Text(Home), '"code.exe":{"type":"home","score":2}')
}
Test("App category life: an edit is on the disk before it is used (category-life)",
	CategoryHome_Run.Bind(_KCL_Edits))

_KCL_OneWriter(Home) {
	AssertTrue(KL_AppCat_Init(Home.Root))
	KL_AppCat_Get("new.exe")
	Before := _KCL_Text(Home)
	Previous := Critical(37)
	try {
		Owner := _KL_AppCat_AcquireWrite()
		AssertEqual(37, A_IsCritical)
		AssertTrue(IsObject(Owner))
		AssertFalse(IsObject(_KL_AppCat_AcquireWrite()))
		AssertFalse(KL_AppCat_Save())
		AssertFalse(KL_AppCat_Set("code.exe", "mine"))
		AssertFalse(KL_AppCat_Reload())
		AssertFalse(KL_AppCat_PrepareShutdown(), "an edit under way is waited for")
		AssertFalse(KL_AppCat_EditorStoreSnapshot(Home.Root))
		AssertTrue(KLAppCat.dirty)
		AssertEqual(Before, _KCL_Text(Home))
		_KL_AppCat_ReleaseWrite(Map())
		AssertTrue(KLAppCat.write_owner == Owner, "only its owner gives the store back")
		_KL_AppCat_ReleaseWrite(Owner)
		AssertEqual(37, A_IsCritical)
	} finally Critical(Previous)
	AssertTrue(KL_AppCat_PrepareShutdown())
	AssertContains(_KCL_Text(Home), "new.exe")
	AssertTrue(KL_AppCat_PrepareShutdown(), "nothing left to write")
}
Test("App category life: one writer at a time, and the exit waits for it (category-life)",
	CategoryHome_Run.Bind(_KCL_OneWriter))

; A new application is seen once per session, so a write that failed is the only
; thing left to bring its category to the disk: it plans the next one itself.
_KCL_FailedWriteIsRetried(Home) {
	Fired := []
	Retry := (*) => Fired.Push(KL_AppCat_Save())
	Delay := KLAppCatConst.DEFERRED_SAVE_RETRY_MS
	AssertTrue(KL_AppCat_Init(Home.Root))
	KLAppCat.save_fn := (*) => 0
	KL_AppCat_Get("new.exe")
	try {
		KLAppCat.save_fn := Retry
		KLAppCatConst.DEFERRED_SAVE_RETRY_MS := 10
		AssertFalse(KL_AppCat_Save((*) => _KCL_Throw("locked")), "a locked file takes no write")
		AssertTrue(KLAppCat.dirty, "the category is still to be written")
		AssertFalse(InStr(_KCL_Text(Home), "new.exe"))
		Started := A_TickCount
		while Fired.Length == 0 && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(10)
		AssertEqual(1, Fired.Length, "the failed write plans the next one")
		AssertContains(_KCL_Text(Home), '"new.exe":{"type":"unknown","score":0}', "and that one reaches the disk")
		AssertFalse(KLAppCat.dirty)
	} finally {
		SetTimer(Retry, 0)
		KLAppCatConst.DEFERRED_SAVE_RETRY_MS := Delay
	}
}
Test("App category life: a write that failed is tried again (category-life)",
	CategoryHome_Run.Bind(_KCL_FailedWriteIsRetried))

_KCL_ForeignChange(Home) {
	AssertTrue(KL_AppCat_Init(Home.Root))
	KL_AppCat_Get("new.exe")
	Foreign := '{"schema":"ergopti.app_categories","version":1,"apps":{"other.exe":{"type":"x","score":1}}}'
	FileDelete(Home.Path)
	FileAppend(Foreign, Home.Path, "UTF-8-RAW")
	AssertFalse(KL_AppCat_Save(), "a file another device wrote is not replaced")
	AssertEqual(1, CategoryHome_Logged(Home, "Failed to persist app_categories.json"))
	AssertTrue(KLAppCat.dirty)
	AssertEqual(Foreign, _KCL_Text(Home))
	AssertFalse(KL_AppCat_Set("code.exe", "mine"))
	AssertEqual("productive", KL_AppCat_Get("code.exe"))
	AssertTrue(KL_AppCat_Reload())
	AssertEqual("x", KL_AppCat_Get("other.exe"))
	AssertFalse(KLAppCat.dirty)
	AssertTrue(KL_AppCat_Set("code.exe", "mine"))
	AssertContains(_KCL_Text(Home), "other.exe", "what the other device wrote is kept")
}
Test("App category life: a file changed elsewhere is read again, never replaced (category-life)",
	CategoryHome_Run.Bind(_KCL_ForeignChange))

_KCL_Snapshots(Home) {
	AssertFalse(KL_AppCat_EditorStoreSnapshot(Home.Root), "no store is open")
	AssertEqual(1, CategoryHome_Logged(Home, "Category editor snapshot refused"))
	AssertTrue(KL_AppCat_Init(Home.Root))
	for Bad in ["", 5]
		AssertFalse(KL_AppCat_EditorSnapshot(Bad, Home.Root))
	for Bad in ["", 5]
		AssertFalse(KL_AppCat_EditorStoreSnapshot(Bad))
	Snapshot := KL_AppCat_EditorSnapshot("New.exe", Home.Root)
	AssertEqual("New.exe", Snapshot["app"])
	AssertEqual("unknown", Snapshot["current_type"])
	AssertEqual(0, Snapshot["current_score"])
	AssertFalse(KLAppCat.categories.Has("new.exe"), "asking remembers nothing")
	Yes := (*) => 1
	for Ports in [[Yes, 0], [0, Yes], [(*) => 0, Yes], [Yes, (*) => 0], [(*) => "1", Yes]]
		AssertFalse(KL_AppCat_CommitEdit(Snapshot, "mine", 1, Ports*))
	for Bad in [[0, "mine", 1], [Snapshot, " ", 1], [Snapshot, "mine", 5]]
		AssertFalse(KL_AppCat_CommitEdit(Bad*))
	AssertFalse(InStr(_KCL_Text(Home), "mine"))
	AssertEqual(0, KLAppCat.write_owner)
	AssertTrue(KL_AppCat_CommitEdit(Snapshot, "mine", 1, Yes, Yes))
	AssertEqual("mine", KL_AppCat_Get("new.exe"))
	AssertEqual(1, KLAppCat.categories["new.exe"]["score"])
	AssertFalse(KLAppCat.dirty)
	FileDelete(Home.Path)
	AssertFalse(KL_AppCat_CommitEdit(Snapshot, "other", 1), "the file the user saw is gone")
	AssertFalse(FileExist(Home.Path))
}
Test("App category life: an edit from the dashboard needs the store it was shown (category-life)",
	CategoryHome_Run.Bind(_KCL_Snapshots))
