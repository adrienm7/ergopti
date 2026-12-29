; tests/fixtures/onboarding/start_at_login_silent_body.ahk

; A computer whose protection drops the new shortcut without an error.
FileCreateShortcut(*) => ""

#Include %A_LineFile%\..\start_at_login_body.ahk
