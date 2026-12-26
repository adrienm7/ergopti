; tests/support/module_test_files.ahk
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Files of the Tests the Modules Keep
; DESCRIPTION:
; Lists the tests kept beside their module, for the tests that judge every test.
; ==============================================================================

; The files of one driver's unit tests that modules keep beside their code, for the
; tests that judge every test: windows/tests/ does not hold them.
ModuleTestFiles(Driver, Ext) {
	Files := []
	Loop Files, RepoPaths.Abs("packages") . "\*", "D" {
		Loop Files, A_LoopFileFullPath . "\*", "D" {
			Loop Files, A_LoopFileFullPath . "\tests\" . Driver . "\unit\*." . Ext, "FR"
				Files.Push(A_LoopFileFullPath)
		}
	}
	if Files.Length == 0
		throw Error("No module keeps a " . Driver . " test: the folders moved.")
	return Files
}
