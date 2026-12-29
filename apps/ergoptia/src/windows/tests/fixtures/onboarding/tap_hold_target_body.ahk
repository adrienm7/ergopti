; tests/fixtures/onboarding/tap_hold_target_body.ahk

; The tap-hold file read well, but its fingerprint cannot be computed: the
; transition owner then answers false instead of what the import would replace.

global _SharedDir := A_ScriptDir

TapHoldImportImage(*) => Map("source_present", 1, "source_content", "mine", "content", "imported")
TapHoldImportBackup(*) => ""
ConfigTransitionExpectedOld(*) => false
ConfigTransitionPresentTarget(*) => Map("written", 1)
LoggerInfo(*) => 0
LoggerError(Tag, Text, Values*) => FileAppend(Format(Text, Values*) . "`n", "*", "UTF-8")

Answer := _Onboarding_TapHoldTarget("tap_hold.toml", ["caps_lock"])
FileAppend("answer=" . (Answer is String ? Answer : "a target"), "*", "UTF-8")
ExitApp(0)
