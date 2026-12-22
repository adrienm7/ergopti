; hotstrings/engine/import_detection.ahk

; ==============================================================================
; MODULE: Import Tool Detection
; DESCRIPTION:
; Finds which of the applications Ergoptia imports from keep their data in
; their default folder on this computer: the import dialog and the setup wizard
; name them, as a page cannot look at the disk itself. The folders are those of
; _shared/hotstrings/data/import_sources.json. Mirrors
; _shared/hotstrings/engine/catalogue/import_detection.lua; both replay
; _shared/tests/corpus/import_detection/cases.json.
;
; FEATURES & RATIONALE:
; 1. Existence only: FileExist, which matches a last segment ending in * by
;    itself. No file is opened: the user chooses what is read.
; 2. Private: the log says how many tools were found, never which nor where.
; 3. Optional: a failure is logged and answers « none », so neither the wizard
;    nor the editor ever loses its window to it.
; ==============================================================================

; The catalogue, relative to the shared root.
global IMPORT_DETECTION_CATALOGUE := "\hotstrings\data\import_sources.json"
; This driver's key in the catalogue's locations.
global IMPORT_DETECTION_SYSTEM := "windows"

; The tools of a catalogue whose data is on this computer, in catalogue order.
; @param Catalogue Map Decoded import_sources.json.
; @param EnvFn Func EnvFn(Name) -> the variable's value, "" when unset.
; @param ExistFn Func ExistFn(Pattern) -> "" when nothing matches.
; @returns {Array} One Map "id", "path" per tool; the path to choose is the
;   folder itself for a pattern.
ImportDetection_Find(Catalogue, EnvFn := EnvGet, ExistFn := FileExist) {
	global IMPORT_DETECTION_SYSTEM
	Found := []
	for Source in Catalogue["sources"] {
		for Location in Source["locations"].Get(IMPORT_DETECTION_SYSTEM, []) {
			Base := RTrim(EnvFn.Call(Location["base"]), "\")
			; A relative base names no folder of the user's.
			if !RegExMatch(Base, "^(?:[A-Za-z]:|\\\\)")
				continue
			Folder := Base
			for Position, Segment in Location["segments"] {
				Path := Folder . "\" . Segment
				if (Position < Location["segments"].Length)
					Folder := Path
			}
			if (ExistFn.Call(Path) == "")
				continue
			Found.Push(Map("id", Source["id"], "path", SubStr(Path, -1) == "*" ? Folder : Path))
			break
		}
	}
	return Found
}

; The import_detected value of a page's init payload.
; @returns {String} A JSON array of { id, path }, "[]" when nothing was found or
;   the look-up failed (logged).
ImportDetection_PayloadJson(FindFn := ImportDetection_Find) {
	global _SharedDir, IMPORT_DETECTION_CATALOGUE
	try {
		Found := FindFn.Call(JsonParse(FSReadStrict(_SharedDir . IMPORT_DETECTION_CATALOGUE)))
	} catch as Err {
		try LoggerError("Hotstrings", "The installed import sources could not be looked up: {1}.", Err.Message)
		return "[]"
	}
	try LoggerInfo("Hotstrings", "Import sources found on this computer: {1}.", Found.Length)
	Out := ""
	for Entry in Found
		Out .= (Out == "" ? "" : ",") . "{" . '"id":' . JsonStringLiteral(Entry["id"])
			. ',"path":' . JsonStringLiteral(Entry["path"]) . "}"
	return "[" . Out . "]"
}
