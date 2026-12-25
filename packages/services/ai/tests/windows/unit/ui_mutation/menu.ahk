; tests/unit/ai/ui_mutation/menu.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu
; DESCRIPTION:
; Includes the behavioural tests that the mutation campaign asks of
; the tray menu, actions, agent submenu, tab accept and bootstrap.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include menu/menu_support.ahk
#Include menu/menu_main_state.ahk
#Include menu/menu_main_build.ahk
#Include menu/menu_main_scope.ahk
#Include actions/actions_fixture.ahk
#Include actions/actions_bootstrap.ahk
#Include actions/actions_toggle.ahk
#Include actions/actions_save.ahk
#Include actions/actions_setters.ahk
#Include actions/actions_sourced.ahk
#Include actions/actions_probes.ahk
#Include actions/actions_lifecycle.ahk
#Include actions/tabaccept_commit.ahk
#Include actions/tabaccept_chords.ahk
#Include actions/tabaccept_plan.ahk
#Include actions/tabaccept_binding.ahk
#Include menu/agentinit_agent_menu.ahk
#Include menu/agentinit_init_restore.ahk
#Include menu/agentinit_init_runtime.ahk
#Include menu/agentinit_init_boot.ahk
