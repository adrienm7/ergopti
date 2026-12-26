; tests/support/metrics/category_home.ahk

; ==============================================================================
; MODULE: Category Store Home
; DESCRIPTION:
; Runs a test body over an empty category store in a fresh folder, with its timer
; held and its log lines collected, then puts the whole store state back.
; ==============================================================================

#Requires AutoHotkey v2.0

; @param Body {Func} Called with a Home: Root, Path {String} and Lines {Array}.
CategoryHome_Run(Body) {
	static Serial := 0
	global _LOGGER_DEDUP_KEY
	Names := ["categories", "file_path", "metrics_root", "dirty", "save_fn", "write_owner", "store_model"]
	Saved := Map()
	for Name in Names
		if KLAppCat.HasOwnProp(Name)
			Saved[Name] := KLAppCat.%Name%
	Timer := (*) => 0
	Home := {Root: A_Temp . "\ergopti_category_home_" . A_ScriptHwnd . "_" . ++Serial, Lines: []}
	Home.Path := Home.Root . "\app_categories.json"
	DirCreate(Home.Root)
	try {
		KLAppCat.categories := Map(), KLAppCat.file_path := "", KLAppCat.metrics_root := "", KLAppCat.dirty := false
		KLAppCat.save_fn := Timer, KLAppCat.write_owner := 0, KLAppCat.store_model := 0
		_LOGGER_DEDUP_KEY := ""
		LoggerSetTestSink((Line) => Home.Lines.Push(Line))
		Body.Call(Home)
	} finally {
		LoggerClearTestSink()
		SetTimer(Timer, 0)
		for Name in Names {
			if Saved.Has(Name)
				KLAppCat.%Name% := Saved[Name]
			else if KLAppCat.HasOwnProp(Name)
				KLAppCat.DeleteProp(Name)
		}
		DirDelete(Home.Root, true)
	}
}

; How many logged lines hold a text.
CategoryHome_Logged(Home, Text) {
	Count := 0
	for Line in Home.Lines
		Count += InStr(Line, Text, true) ? 1 : 0
	return Count
}
