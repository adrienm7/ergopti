; shortcuts/shortcuts.ahk

; ==============================================================================
; MODULE: Shortcuts
; DESCRIPTION:
; Defines all keyboard shortcuts (Win, Alt, Ctrl) built on top
; of the Ergopti layout. Includes CapsWord helpers and the AddShortcut/
; RetrieveScancode utilities that resolve layout-aware scan codes at runtime.
;
; ARCHITECTURE:
; This file is the entry-point only. Implementation is split across sub-modules
; under shortcuts/engine/ for navigability.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Sub-module includes =======
; ======================================
; ======================================

#Include engine/utils.ahk
#Include engine/win.ahk
#Include engine/auto_click_matcher.ahk
#Include engine/auto_click_policy.ahk
#Include engine/keep_awake_presets.ahk
#Include engine/auto_click_session.ahk
#Include engine/ocr_capture.ahk
#Include engine/ocr_capture_action.ahk
#Include engine/keep_awake_library_window.ahk
#Include engine/auto_click.ahk
#Include engine/workflows/step_value.ahk
#Include engine/workflows/model.ahk
#Include engine/workflows/interpreter.ahk
#Include engine/workflows/runner.ahk
#Include engine/workflows/screen.ahk
#Include engine/workflows/effects.ahk
#Include engine/workflows/editor_host.ahk
#Include engine/capsword_touch.ahk
#Include engine/capsword_auto_off.ahk
#Include engine/capsword.ahk
