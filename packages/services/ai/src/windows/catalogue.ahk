; ai/catalogue.ahk

; ==============================================================================
; MODULE: AI Action Catalogue Include Graph
; DESCRIPTION:
; The pure AI ports the rest of the driver reads whether or not the AI runtime
; is loaded: the built-in profile order and option validation, the prompt,
; tone, screen and translation parameter parsers with their action lists,
; the remote formats they validate against, and the AI preferences the global
; scope reset removes.
;
; FEATURES & RATIONALE:
; 1. The gesture registry, the action picker and the parameter prompts list
;    and validate AI actions from these files, so a driver variant that leaves
;    ai/graph.ahk out of the parse while the AI is off
;    (apps/ergoptia/docs/design/windows-ai-parse-split.md) keeps them.
; 2. Nothing here calls a provider or owns a timer: global initializers are
;    constants, so this file loads before the runtime and before
;    LLM_Defaults_Load without reading a default.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../../_shared/ai/data/display_policy.ahk
#Include ../_generated/llm_profiles_data.ahk
#Include engine/api/remote_formats.ahk
#Include engine/settings/profiles.ahk
#Include engine/settings/scope_reset.ahk
#Include engine/api/option_validation.ahk
#Include engine/prediction/prompt_action.ahk
#Include engine/prediction/tone.ahk
#Include engine/prediction/vision.ahk
#Include engine/prediction/translate.ahk
