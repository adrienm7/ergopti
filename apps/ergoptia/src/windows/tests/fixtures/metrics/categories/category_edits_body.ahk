; tests/fixtures/metrics/categories/category_edits_body.ahk

; ==============================================================================
; MODULE: Application Category Edits Child
; DESCRIPTION:
; An edit of an application's category, with each of its steps refused in turn and
; with what another thread may do between two of them.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include category_doubles.ahk





; ========================
; ========================
; ======= 1/ Image =======
; ========================
; ========================

Case_Image() {
	Model := _KL_AppCat_ReadImage(STORE)
	Same("1 1 mine", Model["present"] . " " . (Model["source"] == Files[STORE]) . " " . Model["categories"]["code.exe"]["type"])
	Same(true, _KL_AppCat_ImageCurrent(Model))
	Child.answers["read"] := (*) => 0
	Same("Error: The app category source is not readable as exact UTF-8.", Told(() => _KL_AppCat_ReadImage(STORE)))
	Same(false, _KL_AppCat_ImageCurrent(Model))
	Child.answers.Delete("read")
	Files[STORE] .= " "
	Same(false, _KL_AppCat_ImageCurrent(Model))
	Files.Delete(STORE)
	Same(false, _KL_AppCat_ImageCurrent(Model))
	Model := _KL_AppCat_ReadImage(STORE)
	Same("0  0 1", Model["present"] . " " . Model["source"] . " " . Model["categories"].Count . " " . _KL_AppCat_ImageCurrent(Model))
	Files[STORE] := ""
	Same(false, _KL_AppCat_ImageCurrent(Model))
}

Case_Guards() {
	Same("1 1 0 0 0 0", _KL_AppCat_CallGuard(0) . " " . _KL_AppCat_CallGuard(() => 1) . " " . _KL_AppCat_CallGuard(() => 0) . " "
		. _KL_AppCat_CallGuard(() => 2) . " " . _KL_AppCat_CallGuard(() => "1") . " " . _KL_AppCat_CallGuard(() => 1.0))
	Same("MethodError", StrSplit(Told(() => _KL_AppCat_CallGuard(5)), ":")[1], "a number is no check")
	Owner := _KL_AppCat_AcquireWrite()
	Same("1 1 0", _KL_AppCat_WriterCurrent(Owner) . " " . _KL_AppCat_WriteAdmission(Owner, 0) . " " . _KL_AppCat_WriteAdmission(Owner, () => 0))
	Same(false, _KL_AppCat_WriteAdmission(Owner, () => (KLAppCat.file_path := "elsewhere", 1)), "the check itself lost the store")
	Same(false, _KL_AppCat_WriteAdmission(Owner, () => (Called("asked"), 1)))
	Same("", Calls(), "a writer that lost the store asks nothing")
	KLAppCat.file_path := STORE
	for Name, Other in Map("write_owner", 0, "file_path", "elsewhere", "categories", Map(), "store_model", 0) {
		Saved := KLAppCat.%Name%
		KLAppCat.%Name% := Other
		Same(false, _KL_AppCat_WriterCurrent(Owner), Name)
		KLAppCat.%Name% := Saved
	}
}





; ========================
; ========================
; ======= 2/ Write =======
; ========================
; ========================

; One write of new text; answers "answer steps, whether the text is there and nothing is left".
Write(Source := unset, Full := 0, Admission := 0) {
	Owner := _KL_AppCat_AcquireWrite()
	Answer := Told(() => _KL_AppCat_WriteOwned(Owner, "new", Source?, Full, Admission))
	_KL_AppCat_ReleaseWrite(Owner)
	return Answer . " " . Calls() . ", " . (Files.Get(STORE, "") == "new") . " " . Files.Count
}

; Answers yes, but runs Body at its Nth question.
At(N, Body) {
	Asked := 0
	return Ask
	Ask(*) {
		if ++Asked == N
			return Body.Call()
		return 1
	}
}

Case_Write() {
	Same("1 " . STAGE . ", replace " . STORE . ", 1 1", Write())
	Reset()
	Files[STORE] := Chr(0xFEFF) . Files[STORE]
	Same("1 " . STAGE . ", replace " . STORE . ", 1 1", Write(), "a mark at the start of the file is no change")
	Reset()
	Files[STORE] .= " "
	Same("0 , 0 1", Write(), "the file is not the one that was read")
	Files.Delete(STORE)
	Same("0 , 0 0", Write())
	Same("1 " . STAGE . ", create " . STORE . ", 1 1", Write(_KL_AppCat_ReadImage(STORE)))
}

Case_WriteUnknown() {
	for Model in [0, Map("path", "elsewhere", "source", "")] {
		Reset()
		KLAppCat.store_model := Model
		Same("Error: Versioned app categories require their admitted store metadata. , 0 1", Write())
		Files[STORE] := '{"a.exe":{"type":"x","score":0}}'
		Same("1 " . STAGE . ", replace " . STORE . ", 1 1", Write(), "an older layout is upgraded")
	}
}

Case_WriteRefused() {
	Lose() => (KLAppCat.write_owner := 0, 1)
	Change() => (Files[STORE] := "foreign", 1)
	No() => 0
	Before := " , 0 1", After := " " . STAGE . ", " . UNSTAGE . ", 0 1"
	for Row in [[At(1, No), 0, Before], [At(1, Lose), 0, Before], [At(1, Change), 0, Before], [At(2, No), 0, After], [At(2, Lose), 0, After],
		[At(2, Change), 0, After], [0, At(1, No), Before], [0, At(1, Lose), Before], [0, At(2, No), After], [0, At(2, Lose), After]] {
		Reset()
		Same("0" . Row[3], Write(_KL_AppCat_ReadImage(STORE), Row[1], Row[2]), "step " . A_Index)
	}
	for Answer in [0, "1", 2, 1.0] {
		Reset()
		Child.answers[STAGE] := Answer
		Same("0 " . STAGE . (Answer ? ", " . UNSTAGE : "") . ", 0 1", Write(), "a stage that is not sure " . A_Index)
	}
	Reset()
	Child.answers[STAGE] := Refuse
	Same("Error: it broke " . STAGE . ", 0 1", Write(), "nothing was made, nothing is removed")
	Child.answers[STAGE] := 1, Child.answers["matches"] := false
	Same("Error: The app category stage bytes did not verify." . After, Write())
	Child.answers.Delete("matches")
	for Answer in [0, "1", 2] {
		Reset()
		Child.answers["replace " . STORE] := Answer
		Same("0 " . STAGE . ", replace " . STORE . ", " . UNSTAGE . ", 0 1", Write(), "a move that is not sure " . A_Index)
	}
}





; =========================
; =========================
; ======= 3/ Editor =======
; =========================
; =========================

Case_Root() {
	Same("root", _KL_AppCat_NativeRoot("root\"))
	Same("ROOT", _KL_AppCat_NativeRoot("ROOT"))
	Same("root", _KL_AppCat_NativeRoot("alias"))
	Foreign := "Error: The category editor does not own this metrics root."
	Same(Foreign, Told(() => _KL_AppCat_NativeRoot("elsewhere")))
	for Bad in ["", 5]
		Same("Error: Category editing requires its initialized native metrics store.", Told(_KL_AppCat_NativeRoot.Bind(Bad)))
	KLAppCat.file_path := "root\APP_categories.json"
	Same(Foreign, Told(() => _KL_AppCat_NativeRoot("root")))
	KLAppCat.file_path := ""
	Same("Error: Category editing requires its initialized native metrics store.", Told(() => _KL_AppCat_NativeRoot("root")))
}

Case_StoreSnapshot() {
	Snapshot := KL_AppCat_EditorStoreSnapshot("root")
	Same("4 " . STORE . " root 1 1", Snapshot.Count . " " . Snapshot["path"] . " " . Snapshot["root"] . " "
		. (Snapshot["store"]["source"] == Files[STORE]) . " " . (Snapshot["resident_categories"] == KLAppCat.categories))
	Same("1 0", _KL_AppCat_SnapshotCurrent(Snapshot) . " " . _KL_AppCat_SnapshotCurrent(Snapshot, Map()))
	for Name, Other in Map("write_owner", Map(), "file_path", "elsewhere", "categories", Map()) {
		Saved := KLAppCat.%Name%
		KLAppCat.%Name% := Other
		Same(false, _KL_AppCat_SnapshotCurrent(Snapshot), Name)
		KLAppCat.%Name% := Saved
		Child.answers["read"] := Changed.Bind(Name, Other)
		Same(false, KL_AppCat_EditorStoreSnapshot("root"), Name . " changed while the file was read")
		KLAppCat.%Name% := Saved
		Child.answers.Delete("read")
	}
	Changed(Name, Other, Path) => (KLAppCat.%Name% := Other, Files[Path])
	KLAppCat.write_owner := Map()
	Same(false, KL_AppCat_EditorStoreSnapshot("elsewhere"))
	Same("", Logs(), "an edit under way is waited for, not told")
	KLAppCat.write_owner := 0
	Same(false, KL_AppCat_EditorStoreSnapshot("elsewhere"))
	Same("error KLAppCat Category editor snapshot refused: The category editor does not own this metrics root..", Logs())
}

Case_Snapshot() {
	Ask(App) {
		S := KL_AppCat_EditorSnapshot(App, "root")
		return S["app"] . " " . S["key"] . " " . S["current_type"] . " " . S["current_score"]
	}
	Same("Code.EXE code.exe mine 1", Ask("Code.EXE"))
	Same("chrome.exe chrome.exe neutral 0", Ask("chrome.exe"))
	Same("New.exe new.exe unknown 0", Ask("New.exe"))
	Same(false, KLAppCat.categories.Has("new.exe"))
	for Bad in ["", 5]
		Same(false, KL_AppCat_EditorSnapshot(Bad, "root"))
	Same("", Logs())
	Same(false, KL_AppCat_EditorSnapshot("a.exe", "elsewhere"))
}





; =========================
; =========================
; ======= 4/ Commit =======
; =========================
; =========================

Case_Commit() {
	KL_AppCat_Get("found.exe")
	Files[STORE] := Text("Code.exe mine 1", "third.exe y 0")
	Known := KLAppCat.categories
	Snapshot := KL_AppCat_EditorSnapshot("CODE.exe", "root")
	Calls()
	Same(true, KL_AppCat_CommitEdit(Snapshot, "work", 2))
	Same(STAGE . ", replace " . STORE, Calls())
	Same("work 2, work 2", Record("code.exe"))
	Same("y 0, y 0", Record("third.exe"))
	Same("unknown 0, unknown 0", Record("found.exe"), "an application seen meanwhile is kept")
	Same("-, -", Record("other.exe"), "a record removed from the file does not come back")
	Same("neutral 0, -", Record("chrome.exe"))
	Same(true, InStr(Files[STORE], '"Code.exe":', true) > 0, "a name keeps its spelling")
	Same("0 0 1", KLAppCat.dirty . " " . KLAppCat.write_owner . " " . (KLAppCat.categories == Known))
	Same(true, KLAppCat.store_model["source"] == Files[STORE])
	Snapshot := KL_AppCat_EditorSnapshot("code.exe", "root")
	Same(true, KL_AppCat_CommitEdit(Snapshot, "again", 0, () => 1, () => 1))
	Same("again 0, again 0", Record("code.exe"))
	KeepsCritical(() => KL_AppCat_CommitEdit(KL_AppCat_EditorSnapshot("code.exe", "root"), "again", 0))
}

; An application seen for the first time while the edit is being written.
Case_CommitLate() {
	Snapshot := KL_AppCat_EditorSnapshot("code.exe", "root")
	Child.answers["replace " . STORE] := (*) => (KL_AppCat_Get("late.exe"), KLAppCat.categories["kept.exe"] := Map("type", "z", "score", 1), 1)
	Same(true, KL_AppCat_CommitEdit(Snapshot, "work", 2))
	Same("unknown 0, -", Record("late.exe"))
	Same("-, -", Record("kept.exe"), "only what was just seen waits for the next write")
	Same("1 " . STAGE . ", replace " . STORE . ", " . LATER . ", " . LATER, KLAppCat.dirty . " " . Calls())
	Reset()
	Snapshot := KL_AppCat_EditorSnapshot("code.exe", "root")
	Child.answers["replace " . STORE] := (*) => (KLAppCat.write_owner := 0, 1)
	Same(false, KL_AppCat_CommitEdit(Snapshot, "work", 2))
	Same("mine 1, work 2", Record("code.exe"), "a writer that lost the store changes no memory")
}

Case_CommitRefused() {
	Yes := () => 1
	Snapshot := KL_AppCat_EditorSnapshot("code.exe", "root")
	Nameless := Snapshot.Clone()
	Nameless["app"] := ""
	Unnamed := KL_AppCat_EditorStoreSnapshot("root")
	Foreign := Snapshot.Clone()
	Foreign["root"] := "alias"
	for Args in [[Snapshot, "work", 2, Yes, 0], [Snapshot, "work", 2, 0, Yes], [Snapshot, "work", 2, 5, 5], [Snapshot, "work", 2, "0", "0"],
		[0, "work", 2], [Nameless, "work", 2], [Unnamed, "work", 2], [Foreign, "work", 2], [Snapshot, " ", 2], [Snapshot, "work", 3],
		[Snapshot, "work", 2, () => 0, Yes], [Snapshot, "work", 2, () => (KLAppCat.write_owner := 7, 1), Yes],
		[Snapshot, "work", 2, Yes, () => 0]] {
		Same(0, KL_AppCat_CommitEdit(Args*), "edit " . A_Index)
		KLAppCat.write_owner := 0
	}
	Same("mine 1, mine 1", Record("code.exe") . Calls() . Logs())
	KL_AppCat_CommitEdit(Snapshot, "work", 2, () => Called("page") ? 0 : 0, Yes)
	Same("page", Calls(), "a page that is gone is asked once")
	Foreign["root"] := "elsewhere"
	Same(false, KL_AppCat_CommitEdit(Foreign, "work", 2))
	Same("error KLAppCat Category edit did not commit: The category editor does not own this metrics root..", Logs())
	KLAppCat.write_owner := Map()
	Same(false, KL_AppCat_CommitEdit(Snapshot, "work", 2))
	Same(true, IsObject(KLAppCat.write_owner), "another writer is left alone")
	KLAppCat.write_owner := 0
	Child.answers["matches"] := false
	Same(false, KL_AppCat_CommitEdit(Snapshot, "work", 2))
	Same("0 error KLAppCat Category edit did not commit: The app category stage bytes did not verify..", KLAppCat.write_owner . " " . Logs())
	Same("mine 1, mine 1", Record("code.exe"))
}

Case_Project() {
	Out := KL_AppCat_ProjectAt("root\", ["CODE.exe", "absent.exe", "chrome.exe"])
	Same("1 mine 1", Out.Count . " " . Out["CODE.exe"]["type"] . " " . Out["CODE.exe"]["score"])
	Files["C:\app_categories.json"] := Text("a.exe x 1")
	Same(1, KL_AppCat_ProjectAt("C:\", ["a.exe"]).Count)
	Files[STORE] := '{"a.exe":"x"}'
	Same(0, KL_AppCat_ProjectAt("root", ["a.exe"]).Count)
	Same("warn KLAppCat The dashboard shows no category edit: The entry of 'a.exe' is a flat string, not a { type, score } record.", Logs())
	Files[STORE] := "[]"
	Same("TypeError: App categories require a JSON object.", Told(() => KL_AppCat_ProjectAt("root", ["a.exe"])))
}

Child_RunCases(Reset, Case_Image, Case_Guards, Case_Write, Case_WriteUnknown, Case_WriteRefused, Case_Root, Case_StoreSnapshot, Case_Snapshot,
	Case_Commit, Case_CommitLate, Case_CommitRefused, Case_Project)
