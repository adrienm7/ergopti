; tests/unit/ai/servers/test_ollama_model_offer_ports.ahk

; ==============================================================================
; MODULE: Missing Model Offer Ports
; DESCRIPTION:
; The offer of a missing local model through its shipped dialog, notice and
; download ports: who is asked, once, and what a changed source stops. A
; private child replaces the services by recording stand-ins.
; ==============================================================================

#Requires AutoHotkey v2.0

for _LOMP_Row in [["asked", "downloads only after a yes, one question at a time"], ["ask-fails", "notifies when it cannot ask"],
	["installed", "downloads through the runtime that owns the model"], ["install-refused", "reports a refused download"],
	["automatic", "notifies once for a model while typing"], ["source", "stops as soon as its source changes"]]
	Test("missing model offer: " . _LOMP_Row[2] . " (ollama-model-offer-ports)",
		_LOCH_Verdict.Bind(_LOMP_Row[1], "LLM_LocalModelOffer", "ollama_model_offer_body.ahk",
			"#Include " . _SharedDir . "\ai\data\local_model_policy.ahk`n"))
