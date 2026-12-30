; ai/graph.ahk

; ==============================================================================
; MODULE: AI Runtime Include Graph
; DESCRIPTION:
; The AI runtime the entry loads in one place: providers, local servers, the
; prediction engine and its keyboard bridge, the agent, the Ollama installer,
; the AI tooltip and the IA menu. About a seventh of the driver's code, so about
; a seventh of the parse that runs before the first statement
; ({ergoptia.docs}/design/windows-ai-parse-split.md).
;
; FEATURES & RATIONALE:
; 1. One include point: a variant of the driver that leaves the AI runtime out
;    when the AI is off swaps this file, not 45 lines of the entry.
; 2. Order is load order: LLM_Defaults_Load runs before the state maps that
;    read the defaults.
; 3. The pieces read without the runtime stay outside: the action gate, the
;    token encryption the proxy uses, the navigation event owner, the
;    automation adapter, the defaults reader, the download progress window the
;    updater shares and the action catalogue (ai/catalogue.ahk) are included
;    by the entry or their callers before this file. The prompt editor opens
;    from the IA menu only, so it loads with it.
;    tools/test/test-ahk-ai-runtime-boundary.cjs ratchets the references from
;    the rest of the driver into this graph.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../_generated/prompt_builder.ahk
#Include engine/api/common.ahk
#Include engine/api/token_crypto.ahk
#Include engine/api/ollama.ahk
#Include engine/prediction/rewrite.ahk
#Include engine/api/parser_overlap.ahk
#Include engine/api/parser.ahk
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
#Include engine/prediction/tone_action.ahk
#Include engine/prediction/vision_action.ahk
#Include engine/prediction/translate_action.ahk
#Include engine/agent/agent.ahk
#Include engine/agent/connectors.ahk
#Include engine/agent/action.ahk
#Include engine/prediction/engine.ahk
#Include engine/bridge.ahk
#Include engine/ollama/install_files_port.ahk
#Include engine/ollama/deps_checker.ahk
#Include ../core/ui/ui/tooltip/tooltip_llm.ahk
#Include ui/prompt_editor/init.ahk
#Include ui/menu/_index.ahk
#Include ui/model_browser/init.ahk

/** False: the AI runtime is in the parse (ai/graph_off.ahk answers true). */
AiGraph_IsOff() {
	return false
}
