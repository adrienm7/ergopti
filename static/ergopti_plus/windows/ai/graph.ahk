; ai/graph.ahk

; ==============================================================================
; MODULE: AI Runtime Include Graph
; DESCRIPTION:
; The AI runtime the entry loads in one place: providers, local servers, the
; prediction engine and its keyboard bridge, the agent, the Ollama installer,
; the AI tooltip and the IA menu. About a seventh of the driver's code, so about
; a seventh of the parse that runs before the first statement
; (docs/design/windows-ai-parse-split.md).
;
; FEATURES & RATIONALE:
; 1. One include point: a variant of the driver that leaves the AI runtime out
;    when the AI is off swaps this file, not 45 lines of the entry.
; 2. Order is load order: LLM_Defaults_Load runs between the files it needs
;    (LLM_GetSharedPath) and those whose state maps read the defaults.
; 3. The pieces read without the runtime stay outside: the action gate, the
;    token encryption the proxy uses, the navigation event owner, the
;    automation adapter, the defaults reader and the prompt editor are
;    included by the entry or their callers before this file.
;    tools/test/test-ahk-ai-runtime-boundary.cjs ratchets the references from
;    the rest of the driver into this graph.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../_generated/prompt_builder.ahk
#Include engine/api/common.ahk
#Include engine/api/token_crypto.ahk
#Include engine/api/ollama.ahk
#Include engine/prediction/rewrite.ahk
#Include engine/api/parser.ahk
#Include engine/api/remote_formats.ahk
#Include ../../_shared/ai/data/local_server_auth.ahk
#Include ../../_shared/ai/data/api_url_template.ahk
#Include ../../_shared/ai/data/model_capabilities.ahk
#Include ../../_shared/ai/data/thinking_off.ahk
#Include ../../_shared/ai/data/local_server_fingerprint.ahk
#Include ../../_shared/ai/data/local_server_discovery.ahk
#Include ../../_shared/ai/data/local_server_ports.ahk
#Include ../../_shared/ai/data/local_server_menu.ahk
#Include engine/local_servers/models.ahk
#Include engine/local_servers/port_scan.ahk
#Include engine/local_servers/local_servers.ahk
#Include engine/api/remote.ahk
#Include engine/settings/models.ahk
; LLM_GetSharedPath is now available — load the cross-platform defaults before
; prediction_engine.ahk and menu_llm.ahk initialise their state maps.
LLM_Defaults_Load()
BootProfile_Stamp("LLM defaults loaded")
#Include ../_generated/llm_profiles_data.ahk
#Include engine/settings/profiles.ahk
#Include engine/api/option_validation.ahk
#Include engine/prediction/prompt_action.ahk
#Include engine/prediction/tone.ahk
#Include engine/prediction/tone_action.ahk
#Include engine/prediction/vision.ahk
#Include engine/prediction/vision_action.ahk
#Include engine/prediction/translate.ahk
#Include engine/prediction/translate_action.ahk
#Include engine/agent/agent.ahk
#Include engine/agent/connectors.ahk
#Include engine/agent/action.ahk
#Include engine/prediction/engine.ahk
#Include engine/bridge.ahk
#Include engine/ollama/webview.ahk
#Include engine/ollama/install_files_port.ahk
#Include engine/ollama/deps_checker.ahk
#Include ../core/ui/ui/tooltip/tooltip_llm.ahk
#Include ui/menu/_index.ahk
#Include ui/model_browser/init.ahk
