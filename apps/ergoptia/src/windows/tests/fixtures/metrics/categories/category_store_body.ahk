; tests/fixtures/metrics/categories/category_store_body.ahk

; ==============================================================================
; MODULE: Application Category Store Child
; DESCRIPTION:
; The life of the application categories over files kept in memory: opening, reading
; again, remembering what was seen, and what another thread does meanwhile.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include category_doubles.ahk





; ==========================
; ==========================
; ======= 1/ Opening =======
; ==========================
; ==========================

State() => KLAppCat.file_path . " " . KLAppCat.metrics_root . " " . KLAppCat.dirty . " " . KLAppCat.write_owner . " " . KLAppCat.categories.Count

Case_Untouched() {
	Same("  0 0 0 0 0", Untouched)
}

Case_Open() {
	Closed()
	Same("root", KL_AppCat_StoreDir())
	Same(false, KL_AppCat_IsInitialized())
	Same(false, KL_AppCat_Init(""))
	Same("error KLAppCat Initialization requires a store directory.", Logs())
	Same("unknown 0 0", KL_AppCat_Get("a.exe") . " " . KL_AppCat_Set("a.exe", "x") . " " . KL_AppCat_Reload())
	Line := "error KLAppCat '{1}' called before KL_AppCat_Init() — file_path not set."
	Same(Format(Line, "KL_AppCat_Get") . ", " . Format(Line, "KL_AppCat_Set") . ", " . Format(Line, "KL_AppCat_Reload"), Logs())
	KLAppCat.dirty := true
	Same(true, KL_AppCat_Init("root"))
	Same(STORE . " root 0 0 " . KLAppCatConst.DEFAULTS.Count + 1, State())
	Same("mine 1, mine 1", Record("code.exe"))
	Same("neutral 0, -", Record("chrome.exe"))
	Same(true, KL_AppCat_RequireInit("any"))
	Same(false, KL_AppCat_Init("root"))
	Same("error KLAppCat Duplicate initialization refused.", Logs())
	Closed(), Files.Clear()
	Same(true, KL_AppCat_Init("root", "metrics"))
	Same(STORE . " metrics 0 0 " . KLAppCatConst.DEFAULTS.Count, State())
	Same("stage " . STORE, Calls())
	Same("productive 0, productive 0", Record("code.exe"))
	Same(true, KLAppCat.store_model["source"] == Files[STORE])
}

Case_OpenRefused() {
	Closed()
	Yes := (*) => true
	for Row in [[[0, Refuse], "Cannot inspect app_categories.json: it broke."], [[(*) => 0, Yes], "Cannot read existing app_categories.json; original preserved."],
		[[(*) => "[]", Yes], "Invalid app_categories.json; original preserved: App categories require a JSON object.."],
		[[0, (*) => false, (*) => 0], "Cannot create app_categories.json without replacing an existing path."]] {
		Same(false, KL_AppCat_InitWithIo("root", Row[1]*), "opening " . A_Index)
		Same("error KLAppCat " . Row[2], Logs())
		Same("  0 0 0", State())
	}
	Files[STORE] := '{"code.exe":"x"}'
	Same(true, KL_AppCat_Load(STORE, &Records, , , , &Model))
	Files.Clear(), Logs()
	Same("1 1", KL_AppCat_Load(STORE, &Records, , , , &Model) . " " . KL_AppCat_Load(STORE, &Records, , , , &Model), "made, then read")
	Files[STORE] := '{"code.exe":"x"}'
	Same(true, KL_AppCat_Init("root"))
	Same("error KLAppCat Refused '" . STORE . "', which uses the old flat string form: The entry of 'code.exe' is a flat string, not a { type, score } record. "
		. "The file stays untouched and is not migrated; applications are classified from the defaults and no category is saved until it is replaced or removed.",
		Logs())
	Same("1 productive", _KL_AppCat_StoreRefused() . " " . KL_AppCat_Get("code.exe"))
}





; ================================
; ================================
; ======= 2/ Reading again =======
; ================================
; ================================

Case_Reload() {
	KL_AppCat_Get("before.exe"), Calls()
	Files[STORE] := Text("code.exe work 2")
	Same(true, KL_AppCat_Reload())
	Same("work 2, work 2", Record("code.exe"))
	Same("-, -", Record("other.exe"))
	Same("-, -", Record("before.exe"))
	Same("0 0", KLAppCat.dirty . " " . KLAppCat.write_owner . Calls())
	Seen(Path) {
		KL_AppCat_Get("late.exe"), KL_AppCat_Get("both.exe")
		KLAppCat.categories["edited.exe"] := Map("type", "z", "score", 1)
		return Files[Path]
	}
	Files[STORE] := Text("both.exe x 1")
	Calls()
	Same(true, KL_AppCat_Reload(Seen))
	Same("unknown 0, -", Record("late.exe"), "an application seen while the file was read is kept")
	Same("x 1, x 1", Record("both.exe"))
	Same("-, -", Record("edited.exe"))
	Same("1 " . LATER . ", " . LATER . ", " . LATER, KLAppCat.dirty . " " . Calls())
	KeepsCritical(() => KL_AppCat_Reload())
}

Case_ReloadRefused() {
	Same(false, KL_AppCat_Reload((*) => "[]"))
	Same("mine 1 0", SubStr(Record("code.exe"), 1, 6) . " " . KLAppCat.write_owner)
	Lose(Path) => (KLAppCat.write_owner := 0, Text("code.exe work 2"))
	Same(false, KL_AppCat_Reload(Lose))
	Same("mine 1, mine 1", Record("code.exe"), "a reading that was overtaken changes nothing")
	KLAppCat.write_owner := Map()
	Same(false, KL_AppCat_Reload())
	KLAppCat.write_owner := 0
	Same(false, KL_AppCat_Reload(0, Refuse))
	Files.Clear()
	Same(false, KL_AppCat_Reload(0, 0, (*) => 0))
}

Case_Content() {
	Same(true, InStr(_KL_AppCat_SnapshotContent(), '"Code.exe":{"type":"mine","score":1}', true) > 0)
	KLAppCat.store_model["path"] := "elsewhere"
	Same(true, InStr(_KL_AppCat_SnapshotContent(), '"code.exe":{"type":"mine","score":1}', true) > 0, "another file's spelling is not used")
	KLAppCat.store_model := 0
	Same(true, InStr(_KL_AppCat_SnapshotContent(), '"code.exe":{"type":"mine","score":1}', true) > 0)
	KeepsCritical(_KL_AppCat_SnapshotContent)
	Same(true, InOneStep(KLAppCat, "categories", _KL_AppCat_SnapshotContent))
	Same("0 0", _KL_AppCat_OwnerModel(Map("model", 0, "path", STORE)) . " " . _KL_AppCat_OwnerModel(Map("model", Map("path", "x"), "path", STORE)))
	Model := Map("path", STORE)
	Same(true, _KL_AppCat_OwnerModel(Map("model", Model, "path", STORE)) == Model)
}





; =========================
; =========================
; ======= 3/ Saving =======
; =========================
; =========================

Case_Schedule() {
	Same("1 " . LATER, _KL_AppCat_ScheduleDeferredSave() . " " . Calls())
	Child.answers["timer"] := Refuse
	Same("0 error KLAppCat Could not schedule deferred category persistence: it broke.", _KL_AppCat_ScheduleDeferredSave() . " " . Logs())
	Calls()
	KLAppCat.save_fn := 0
	Same("0 ", _KL_AppCat_ScheduleDeferredSave() . " " . Calls() . Logs())
	KLAppCat.DeleteProp("save_fn")
	Same("0 ", _KL_AppCat_ScheduleDeferredSave() . " " . Calls() . Logs())
}

Case_See() {
	Same("mine unknown unknown", KL_AppCat_Get("CODE.exe") . " " . KL_AppCat_Get("") . " " . KL_AppCat_Get("Unknown"))
	Same("0 ", KLAppCat.dirty . " " . Calls())
	Same("unknown 1 " . LATER, KL_AppCat_Get("New.exe") . " " . KLAppCat.dirty . " " . Calls())
	Same("unknown 0, -", Record("new.exe"))
	Same("unknown ", KL_AppCat_Get("new.exe") . " " . Calls(), "it is planned once")
	for Prepare in [() => KLAppCat.save_fn := 0, () => KLAppCat.DeleteProp("save_fn")] {
		Prepare()
		KL_AppCat_Get("new" . A_Index . ".exe")
		Same("timer  -5000 1", Calls() . " " . IsObject(KLAppCat.save_fn))
	}
	Mine := KLAppCat.save_fn := (*) => 0
	KL_AppCat_Get("new3.exe")
	Same(true, KLAppCat.save_fn == Mine)
}

Case_Save() {
	KL_AppCat_Get("new.exe"), Calls()
	Same(true, KL_AppCat_Save())
	Same(STAGE . ", replace " . STORE, Calls())
	Same("unknown 0, unknown 0", Record("new.exe"))
	Same("0 0 1", KLAppCat.dirty . " " . KLAppCat.write_owner . " " . (KLAppCat.store_model["source"] == Files[STORE]))
	Wrote := ""
	Same(true, KL_AppCat_Save((Path, Content) => Wrote := Path . (Content == Files[STORE])))
	Same(STORE . "1", Wrote)
	KL_AppCat_Get("new2.exe"), Calls()
	Same(false, KL_AppCat_Save((*) => KL_AppCat_Get("late.exe")), "what was seen meanwhile is still to write")
	Same("1 " . LATER . ", " . LATER, KLAppCat.dirty . " " . Calls())
	KeepsCritical(() => KL_AppCat_Save((*) => 0))
}

Case_SaveRefused() {
	KL_AppCat_Get("new.exe"), Calls()
	Same(false, KL_AppCat_Save(Refuse))
	Same("1 0 " . LATER . " error KLAppCat Failed to persist app_categories.json: it broke", KLAppCat.dirty . " " . KLAppCat.write_owner . " " . Calls()
		. " " . Logs())
	Files[STORE] .= " "
	Same(false, KL_AppCat_Save())
	Same("error KLAppCat Failed to persist app_categories.json: The app category source changed or its write was refused.", Logs())
	Calls()
	KLAppCat.write_owner := Map()
	Same("0 " . LATER, KL_AppCat_Save() . " " . Calls())
	KLAppCat.dirty := false
	Same("0 ", KL_AppCat_Save() . " " . Calls())
	KLAppCat.write_owner := 0, KLAppCat.dirty := true, KLAppCat.file_path := ""
	Same("0 ", KL_AppCat_Save() . " " . Calls())
	KLAppCat.file_path := STORE, KLAppCat.save_fn := 0
	Same("0 ", KL_AppCat_Save(Refuse) . " " . Calls())
	KLAppCat.DeleteProp("save_fn")
	Same("0 ", KL_AppCat_Save(Refuse) . " " . Calls())
	KLAppCat.store_model := _KL_AppCat_RefusedModel("x", STORE)
	Same("1 0 ", KL_AppCat_Save() . " " . KLAppCat.dirty . " " . Calls(), "a refused file is never replaced")
}

Case_Exit() {
	Same("1 timer KL_AppCat_DeferredSave 0", KL_AppCat_PrepareShutdown() . " " . Calls())
	KLAppCat.dirty := true
	Same(false, KL_AppCat_PrepareShutdown(Refuse))
	Calls()
	Same("1 timer KL_AppCat_DeferredSave 0, " . STAGE . ", replace " . STORE, KL_AppCat_PrepareShutdown() . " " . Calls())
	Child.answers["timer"] := Refuse
	Same(true, KL_AppCat_PrepareShutdown())
	Calls()
	KLAppCat.write_owner := Map()
	Same("0 ", KL_AppCat_PrepareShutdown() . " " . Calls())
	KLAppCat.write_owner := 0, KLAppCat.save_fn := 0
	Same("1 ", KL_AppCat_PrepareShutdown() . " " . Calls())
	KLAppCat.DeleteProp("save_fn")
	Same("1 ", KL_AppCat_PrepareShutdown() . " " . Calls())
}

Case_Deferred() {
	KL_AppCat_DeferredSave()
	Suspended(KL_AppCat_DeferredSave)
	Same("", Calls() . Logs())
	KLAppCat.dirty := true
	Suspended(KL_AppCat_DeferredSave)
	Same(LATER . " debug KLAppCat Deferred save re-armed — driver paused.", Calls() . " " . Logs())
	KL_AppCat_DeferredSave()
	Same(STAGE . ", replace " . STORE . " 0", Calls() . " " . KLAppCat.dirty)
}





; =========================
; =========================
; ======= 4/ Naming =======
; =========================
; =========================

Case_Name() {
	Same(true, KL_AppCat_Set("CODE.exe", "work"))
	Same(STAGE . ", replace " . STORE, Calls())
	Same("work 1, work 1", Record("code.exe"))
	Same(true, InStr(Files[STORE], '"Code.exe":', true) > 0)
	Same("0 0 1", KLAppCat.dirty . " " . KLAppCat.write_owner . " " . (KLAppCat.store_model["source"] == Files[STORE]))
	Same(true, KL_AppCat_Set("New.exe", "work"))
	Same("work 0, work 0", Record("new.exe"))
	KeepsCritical(() => KL_AppCat_Set("a.exe", "x"))
	Calls()
	Child.answers["replace " . STORE] := (*) => (KL_AppCat_Get("late.exe"), 1)
	Same(true, KL_AppCat_Set("code.exe", "home"))
	Same("1 " . STAGE . ", replace " . STORE . ", " . LATER . ", " . LATER, KLAppCat.dirty . " " . Calls())
	Same("unknown 0, -", Record("late.exe"))
}

Case_NameRefused() {
	for Args in [["", "x"], [5, "x"], ["a.exe", ""], ["a.exe", 5]]
		Same(false, KL_AppCat_Set(Args*), "edit " . A_Index)
	KLAppCat.write_owner := Map()
	Same(false, KL_AppCat_Set("a.exe", "x"))
	KLAppCat.write_owner := 0
	Same("", Calls() . Logs())
	Same(false, KL_AppCat_Set("a.exe", " "))
	Same("0 error KLAppCat Category edit did not commit: An app category edit requires a name, a label and a score in range..",
		KLAppCat.write_owner . " " . Logs())
	Child.answers["replace " . STORE] := 0
	Same("0 ", KL_AppCat_Set("code.exe", "x") . " " . Logs())
	Lost := Map("write_owner", 0, "file_path", "elsewhere", "categories", Map())
	for Name, Other in Lost {
		Reset()
		Child.answers["replace " . STORE] := Losing.Bind(Name, Other)
		Same(false, KL_AppCat_Set("code.exe", "x"), Name)
		Same(true, Record("code.exe") != "x 1, x 1", Name . ": a writer that lost the store changes no memory")
	}
	Losing(Name, Other, *) => (KLAppCat.%Name% := Other, 1)
}

Case_Owner() {
	Owner := _KL_AppCat_AcquireWrite()
	Same("4 " . STORE . " 1 1 1", Owner.Count . " " . Owner["path"] . " " . (Owner["categories"] == KLAppCat.categories) . " "
		. (Owner["model"] == KLAppCat.store_model) . " " . _KL_AppCat_MapsEqual(Owner["snapshot"], KLAppCat.categories))
	Same(false, _KL_AppCat_AcquireWrite())
	_KL_AppCat_ReleaseWrite(Map())
	Same(true, KLAppCat.write_owner == Owner)
	_KL_AppCat_ReleaseWrite(Owner)
	Same(0, KLAppCat.write_owner)
	KLAppCat.file_path := ""
	Same(false, _KL_AppCat_AcquireWrite())
	KLAppCat.file_path := STORE
	KeepsCritical(() => _KL_AppCat_ReleaseWrite(_KL_AppCat_AcquireWrite()))
	Same(true, InOneStep(KLAppCat, "write_owner", () => _KL_AppCat_ReleaseWrite(_KL_AppCat_AcquireWrite())))
}

Case_StoreVersion() {
	for Head in ['"version":2', '"version":1.0', '"version":true', '"version":"1"', '"other":1']
		Same("ValueError: Unsupported app category store version.",
			Told(_KL_AppCat_DecodeStore.Bind('{"schema":"ergopti.app_categories",' . Head . ',"apps":{}}')), Head)
}

global Untouched := State() . " " . KLAppCat.store_model . " " . KLAppCat.HasOwnProp("save_fn")

Child_RunCases(Reset, Case_Untouched, Case_Open, Case_OpenRefused, Case_Reload, Case_ReloadRefused, Case_Content, Case_Schedule, Case_See, Case_Save,
	Case_SaveRefused, Case_Exit, Case_Deferred, Case_Name, Case_NameRefused, Case_Owner, Case_StoreVersion)
