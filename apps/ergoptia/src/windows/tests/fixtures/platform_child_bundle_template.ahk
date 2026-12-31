; tests/fixtures/platform_child_bundle_template.ahk

; ==============================================================================
; MODULE: Compiled Keyless Files Fixture
; DESCRIPTION:
; Loads bundle_template.ahk as a compiled build does: beside the function the
; bundle builder writes, which names the texts shipped without their keys. A
; source checkout has no such function, so only another process can hold one.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\core\lifecycle\engine\bundle_template.ahk

global Archive := Map(
	"C:\staging\texts\a.json", '{`n`t"a": "un",`n`t"b.c": "deux: \"x\": y",`n`t"d": "trois"`n}`n',
	"C:\staging\texts\b.json", '{`n"é 😀",`n"",`n`t"e": "three"`n}`n')

_Bundle_CompiledKeyless() => { Template: "texts/a.json", Files: ["texts/b.json"] }
FSReadStrict(Path) => Archive[Path]
FSWrite(Path, Text) => (Out("write " . Path), Out(StrReplace(Text, "`n", "/")), true)

ChildMain(Map("restore", () => Out("restored " . _Bundle_RestoreKeys("C:\staging"))))
