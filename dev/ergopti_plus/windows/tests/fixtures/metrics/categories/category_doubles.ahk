; tests/fixtures/metrics/categories/category_doubles.ahk

; ==============================================================================
; MODULE: Application Category Doubles
; DESCRIPTION:
; Loads the application categories over files kept in memory, so that a write can
; be refused, or another thread come, between any two steps of an edit.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../child_watch.ahk

; The files by path. Each step that writes one is recorded, and Child.answers can refuse it.
global Files := Map(), STORE := "root\app_categories.json", _ConfigDir := "root\"

FSStrictExists(Path) => Child.answers.Has("exists") ? Child.answers["exists"].Call(Path) : Files.Has(Path)
FSReadUtf8Exact(Path) => Child.answers.Has("read") ? Child.answers["read"].Call(Path) : Files[Path]
FSRead(Path) => FSReadUtf8Exact(Path)
FSResolveDirectoryPath(Path) => Path == "C:\" ? Path : RTrim(Path, "\") == "alias" ? "root" : RTrim(Path, "\")
FSUtf8ExactMatches(Path, Expected) => Child.answers.Get("matches", Files[Path] == Expected)
SetTimer(Callback, Period) => Called("timer", Callback, Period)
_KLPF_ReapStaleTemps(Path, MaxAgeMs) => 0
StaleTempAgeMs() => 0

FSWriteCreateDurable(Path, Content) {
	Answer := Called("stage " . Spelled(Path))
	if !Answer || Files.Has(Path)
		return 0
	Files[Path] := Content
	return Answer
}

FSConfigAtomicMoveReplace(Source, Destination, &NativeError := 0, AdmissionFn := 0) => Moved("replace", Source, Destination, AdmissionFn)
FSConfigAtomicMoveCreate(Source, Destination, AdmissionFn := 0) => Moved("create", Source, Destination, AdmissionFn)

Moved(Kind, Source, Destination, AdmissionFn) {
	if !AdmissionFn.Call()
		return 0
	Answer := Called(Kind . " " . Destination)
	if Answer is Integer && Answer == 1
		Files[Destination] := Files.Delete(Source)
	return Answer
}

FSDeleteStrict(Path) {
	Called("delete " . Spelled(Path))
	Files.Delete(Path)
}

#Include ../../../../core/text/engine/json.ahk
#Include ../../../../metrics/engine/json.ahk
#Include ../../../../metrics/engine/apps/categories.ahk

; A temporary name without what changes from one run to the next.
Spelled(Path) => RegExReplace(StrReplace(Path, A_ScriptHwnd, "HWND"), "-\d+\.", "-N.")
global STAGE := "stage " . STORE . ".appcat.HWND-N.tmp", UNSTAGE := StrReplace(STAGE, "stage", "delete", , , 1)

; A store of these records, "name type score" each.
Text(Records*) {
	Apps := ""
	for Record in Records {
		Parts := StrSplit(Record, " ")
		Apps .= (A_Index > 1 ? "," : "") . '"' . Parts[1] . '":{"type":"' . Parts[2] . '","score":' . Parts[3] . "}"
	}
	return '{"schema":"ergopti.app_categories","version":1,"apps":{' . Apps . "}}"
}

Refuse(*) {
	throw Error("it broke")
}

; The message Body ends with, or its answer.
Told(Body) {
	try return Body.Call()
	catch Error as Failure
		return Type(Failure) . ": " . Failure.Message
}

Closed() {
	KLAppCat.categories := Map(), KLAppCat.file_path := "", KLAppCat.metrics_root := "", KLAppCat.dirty := false
	KLAppCat.write_owner := 0, KLAppCat.store_model := 0
	if KLAppCat.HasOwnProp("save_fn")
		KLAppCat.DeleteProp("save_fn")
}

; Before each case: the store is open on two records.
Reset() {
	Files.Clear(), Closed()
	Files[STORE] := Text("Code.exe mine 1", "other.exe x -1")
	KL_AppCat_Init("root")
	KLAppCat.save_fn := KL_AppCat_DeferredSave
	Calls(), Logs()
}

; The record of an application: "type score", in memory then on the disk.
Record(Name) {
	Spell(Records) => Records.Has(Name) ? Records[Name]["type"] . " " . Records[Name]["score"] : "-"
	return Spell(KLAppCat.categories) . ", " . (Files.Has(STORE) ? Spell(_KL_AppCat_DecodeStore(Files[STORE])["categories"]) : "no file")
}

global LATER := "timer KL_AppCat_DeferredSave -5000"
