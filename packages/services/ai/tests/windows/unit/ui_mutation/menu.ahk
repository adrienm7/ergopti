; tests/unit/ai/ui_mutation/menu.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: menu
; DESCRIPTION:
; Includes the behavioral tests that the mutation campaign asks of
; the tray menu, actions, agent submenu, tab accept and bootstrap.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include menu/menu_support.ahk
#Include menu/test_menu_main_state.ahk
#Include menu/test_menu_main_build.ahk
#Include menu/test_menu_main_scope.ahk
#Include actions/actions_fixture.ahk
#Include actions/test_actions_bootstrap.ahk
#Include actions/test_actions_toggle.ahk
#Include actions/test_actions_save.ahk
#Include actions/test_actions_setters.ahk
#Include actions/test_actions_sourced.ahk
#Include actions/test_actions_probes.ahk
#Include actions/test_actions_lifecycle.ahk
#Include actions/test_tabaccept_commit.ahk
#Include actions/test_tabaccept_chords.ahk
#Include actions/test_tabaccept_plan.ahk
#Include actions/test_tabaccept_binding.ahk
#Include menu/test_agentinit_agent_menu.ahk
#Include menu/test_agentinit_init_restore.ahk
#Include menu/test_agentinit_init_runtime.ahk
#Include menu/test_agentinit_init_boot.ahk
#Include menu/test_agentinit_blank_values.ahk
#Include menu/test_g2kill_init.ahk
#Include menu/test_g2kill_labels.ahk
#Include menu/test_g2kill_models.ahk
#Include menu/test_g5kill_logs.ahk
#Include menu/test_g5kill_refusals.ahk
#Include menu/test_g5kill_graph.ahk
#Include actions/test_g6kill_inputs.ahk
#Include actions/test_g6kill_isolated.ahk
#Include menu/test_idxkill_state.ahk
#Include menu/test_state_at_load.ahk
#Include menu/test_off_reason.ahk
#Include menu/test_refused_choice_notice.ahk
