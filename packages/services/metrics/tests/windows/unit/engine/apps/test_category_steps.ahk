; tests/unit/metrics/engine/apps/test_category_steps.ahk

; ==============================================================================
; MODULE: Application Category Step Tests
; DESCRIPTION:
; An application's category, from the question to the file, with each step refused
; or overtaken in turn; the files, the page and the dialogs are doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("App category steps: opening, reading again, saving and leaving (category-steps)", ChildCases_Run.Bind("categories\category_store_body.ahk", 16))
Test("App category steps: one edit, wherever it is stopped (category-steps)", ChildCases_Run.Bind("categories\category_edits_body.ahk", 12))
Test("App category editor: who asks, and what a closed page leaves (category-editor)", ChildCases_Run.Bind("categories\apps_editor_body.ahk", 12))
Test("App category editor: its windows go with their request (category-editor)", ChildCases_Run.Bind("categories\apps_editor_dialogs_body.ahk", 5))
