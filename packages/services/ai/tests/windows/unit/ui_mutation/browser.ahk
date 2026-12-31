; tests/unit/ai/ui_mutation/browser.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: browser
; DESCRIPTION:
; Includes the behavioral tests that the mutation campaign asks of
; the model browser, model rows and local server panel.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include browser/browser_support.ahk
#Include browser/test_browser_page_payload.ahk
#Include browser/test_browser_page_actions.ahk
#Include browser/test_browser_page_session.ahk
#Include browser/test_browser_page_window.ahk
#Include browser/panel_fixture.ahk
#Include browser/test_panel_construction.ahk
#Include browser/test_panel_rows.ahk
#Include browser/test_panel_actions.ahk
#Include browser/test_panel_repair.ahk
#Include browser/test_panel_models.ahk
#Include browser/test_g8kill_panel.ahk
#Include browser/test_g8kill_ledger.ahk
#Include browser/test_g8kill_browser.ahk
#Include browser/test_browser_message_without_action.ahk
#Include browser/test_browser_flush_and_retire.ahk
