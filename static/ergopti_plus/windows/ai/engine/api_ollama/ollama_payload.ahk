; ai/engine/api_ollama/ollama_payload.ahk

; ==============================================================================
; MODULE: Ollama API — Payload Helpers
; DESCRIPTION:
; JSON serialization and deserialization helpers for the Ollama API. Builds
; /api/chat request payloads, parses streaming JSONL lines and full responses,
; and provides the JSON escape/unescape utilities shared by all request paths.
; ==============================================================================

; =====================================
; =====================================
; ======= 6/ Payload Helpers ==========
; =====================================
; =====================================

/**
 * Escapes a string for embedding in a JSON value. Written via ``FSWrite``
 * (UTF-8-RAW) into the curl payload file — accents pass through as UTF-8.
 */
_LLM_Ollama_EscapeJSON(s) {
	out := ""
	loop parse s {
		ch := A_LoopField
		code := Ord(ch)
		if (ch = "\") {
			out .= "\\"
		} else if (ch = '"') {
			out .= '\"'
		} else if (ch = "`n") {
			out .= "\n"
		} else if (ch = "`r") {
			out .= "\r"
		} else if (ch = "`t") {
			out .= "\t"
		} else if (code < 0x20) {
			out .= Format("\u{:04X}", code)
		} else {
			out .= ch
		}
	}
	return out
}

_LLM_Ollama_IsLineMode(system_prompt, is_batch) {
	if is_batch
		return false
	if (InStr(system_prompt, "TAIL_CORRECTED") or InStr(system_prompt, "NEXT_WORDS"))
		return false
	return true
}

_LLM_Ollama_StopsArray(stop_sequences, line_mode, is_batch) {
	if (stop_sequences != "" and Type(stop_sequences) == "Array" and stop_sequences.Length > 0)
		return stop_sequences
	return (line_mode && !is_batch) ? LLM_ApiCommon_GetStopSequences("line") : LLM_ApiCommon_GetStopSequences("batch")
}

_LLM_Ollama_StopsJson(stop_sequences, line_mode, is_batch) {
	stops := _LLM_Ollama_StopsArray(stop_sequences, line_mode, is_batch)
	out := ""
	for _, s in stops {
		escaped := _LLM_Ollama_EscapeJSON(s)
		if (escaped = "")
			continue
		if (out != "")
			out .= ","
		out .= '"' escaped '"'
	}
	return out
}

/**
 * Builds the ``messages`` array for /api/chat, the shape of the shared
 * prompt_builder_core.build_messages: the instructions, with an empty
 * {context}, are the system turn and the typed text is the user turn, LAST in
 * the prompt. Two triggers then share every token up to the old text, so the
 * server's prompt cache keeps the whole instruction block (a template with the
 * text in its middle was prefilled again after it at every trigger).
 */
_LLM_Ollama_BuildMessages(system_prompt, full_text, tail_text, model) {
	messages := []
	sys := system_prompt
	user := full_text
	tail := (tail_text != "") ? tail_text : full_text
	if (InStr(sys, "PREFIX") and InStr(sys, "TAIL")) {
		user := Format('PREFIX: "{1}"`nTAIL: "{2}"', full_text, tail)
	} else if InStr(sys, "{context}") {
		sys := StrReplace(sys, "{context}", "")
	}
	; The reasoning switch-off goes with the instructions, so nothing follows
	; the typed text.
	if RegExMatch(model, "i)qwen3|deepseek|(?:^|:)r1|think|reasoning") {
		if !InStr(sys, "/no_think")
			sys := Trim(sys, " `t`r`n") != "" ? sys . "`n`n/no_think" : "/no_think"
	}
	if Trim(sys, " `t`r`n") == ""
		sys := ""
	if (sys != "")
		messages.Push(Map("role", "system", "content", sys))
	messages.Push(Map("role", "user", "content", user))
	return messages
}

/**
 * Serialises parameters into an Ollama /api/chat JSON payload (macOS parity).
 */
LLM_BuildOllamaPayload(model, system_prompt, full_text, temperature, streaming := false, stop_sequences := "", max_tokens := "", is_batch := false, tail_text := "") {
	line_mode := _LLM_Ollama_IsLineMode(system_prompt, is_batch)
	; Output-token cap = the shared PromptBuilder budget threaded from the engine
	; (single cross-driver source). No local re-derivation and no literal: an unset
	; ("") or out-of-range value resolves to PB_DEFAULT_MAX_TOKENS, the one shared
	; constant codegen'd from the domain DEFAULT_MAX_TOKENS.
	num_predict := (max_tokens is Number and max_tokens > 0) ? Integer(max_tokens) : PB_DEFAULT_MAX_TOKENS
	msgs := _LLM_Ollama_BuildMessages(system_prompt, full_text, tail_text, model)
	msgs_json := ""
	for _, m in msgs {
		if (msgs_json != "")
			msgs_json .= ","
		msgs_json .= '{"role":"' m["role"] '","content":"' _LLM_Ollama_EscapeJSON(m["content"]) '"}'
	}
	stream_field := streaming ? "true" : "false"
	return '{"model":"' _LLM_Ollama_EscapeJSON(model) '",'
		. '"messages":[' msgs_json '],'
		. '"stream":' stream_field ','
		. '"think":' LLM_OllamaThink(model) ','
		. '"keep_alive":"' (LLM_OLLAMA_KEEP_ALIVE != "" ? LLM_OLLAMA_KEEP_ALIVE : "30m") '",'
		. '"options":{"temperature":' Format("{:g}", temperature)
		. ',"num_predict":' num_predict
		. ',"thinking_budget":0'
		. ',"stop":[' _LLM_Ollama_StopsJson(stop_sequences, line_mode, is_batch) . ']}}'
}

/**
 * Parses one NDJSON line from a /api/chat stream (``message.content`` tokens).
 */
_LLM_Ollama_ParseStreamLine(line) {
	Result := Map("ok", false, "token", "", "done", false, "error", "")
	if (line == "") {
		Result["error"] := "Empty stream envelope."
		return Result
	}
	try {
		obj := JsonParse(line)
		if !(obj is Map) {
			Result["error"] := "Stream envelope is not a JSON object."
			return Result
		}
		if obj.Has("error") {
			ProviderError := obj["error"]
			Result["error"] := Type(ProviderError) = "String" && ProviderError != ""
				? "Ollama stream error: " . TextHeadWithinUnits(ProviderError, 200)
				: "Ollama reported a stream error."
			return Result
		}
		if !obj.Has("message") or !(obj["message"] is Map) {
			Result["error"] := "Stream envelope is missing message."
			return Result
		}
		msg := obj["message"]
		if !msg.Has("content") or Type(msg["content"]) != "String" {
			Result["error"] := "Stream message is missing string content."
			return Result
		}
		; AHK aliases JSON true and numeric one. Preserve the canonical parser's
		; last decoded member identity before admitting a terminal marker.
		Done := false
		if obj.Has("done") {
			Marker := JsonObjectMemberSpans(line)["done"]["text"]
			if Marker != "true" && Marker != "false" {
				Result["error"] := "Stream envelope has a non-Boolean done marker."
				return Result
			}
			Done := Marker == "true"
		}
		content := msg["content"]
		Result["ok"] := true
		Result["token"] := content
		Result["done"] := Done
		return Result
	} catch as e {
		Result["error"] := "Malformed stream JSON: " . e.Message
		return Result
	}
}

/**
 * Extracts assistant text from a /api/chat JSON reply (non-streaming).
 * @param {String} raw Original response body.
 * @param {Boolean} Redact Keep private response bytes out of diagnostics and errors.
 * @returns {String|Map} Assistant text or a typed failure.
 */
LLM_ParseOllamaChatResponse(raw, Redact := false) {
	if (raw == "")
		return ""
	try obj := JsonParse(raw)
	catch as e {
		if Redact {
			try LoggerError("LLM.ollama", "JSON parse failed in ChatResponse ({1} chars).", StrLen(raw))
			return Map("error", true, "message", "JSON parse failed.")
		}
		err_substr := TextHeadWithinUnits(raw, 200)
		try LoggerError("LLM.ollama", "JSON parse failed in ChatResponse: {1}. Raw (200c): {2}", e.Message, err_substr)
		return Map("error", true, "message", "JSON parse failed: " . e.Message)
	}
	if !(obj is Map)
		return ""
	if obj.Has("error") {
		ProviderError := obj["error"]
		return Map("error", true, "message", !Redact && ProviderError is String && ProviderError != ""
			? "Ollama error: " . TextHeadWithinUnits(ProviderError, 200) : "Ollama reported an error.")
	}
	; A canonical chat message owns an empty result too. Reasoning is not an
	; assistant answer, and a legacy-looking field elsewhere cannot replace it.
	if obj.Has("message") {
		msg := obj["message"]
		return msg is Map && msg.Has("content") && msg["content"] is String
			? Trim(msg["content"]) : ""
	}
	; Legacy /api/generate compatibility belongs only to the decoded root.
	return obj.Has("response") && obj["response"] is String ? obj["response"] : ""
}

/**
 * Extracts the "response" field from a legacy Ollama /api/generate JSON reply.
 */
LLM_ParseOllamaResponse(raw) {
	if RegExMatch(raw, '"response"\s*:\s*"((?:[^"\\]|\\.)*)"', &m)
		return LLM_UnescapeJSON(m[1])
	return ""
}

/**
 * Decodes captured contents from a valid JSON string token.
 * @param {string} s - Escaped JSON string value.
 * @returns {string} Unescaped string.
 */
LLM_UnescapeJSON(s) {
	return JsonStringDecodeContents(s)
}
