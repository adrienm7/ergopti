; ai/engine/api_ollama/ollama_streaming.ahk

; ==============================================================================
; MODULE: Ollama API — Streaming via curl
; DESCRIPTION:
; Streaming generation for the Ollama backend. Spawns a curl child with -N
; (no-buffer) to consume JSONL tokens one at a time, firing on_partial per
; token and on_success at end-of-stream. Also provides orphan temp-file cleanup.
; ==============================================================================





; =====================================
; =====================================
; ======= 3/ Async Generation =========
; =====================================
; =====================================

/**
 * Non-blocking Ollama generation. Returns immediately; calls
 * ``on_success(text)`` when the model finishes responding, or ``on_fail()``
 * on HTTP / parse failure while the captured origin remains current.
 * Origin supersession retires custody without public delivery.
 *
 * The transport is a curl child process, not WinHTTP: WinHTTP's async ``Send()``
 * returned HTTP 200 with an empty ``content`` on this driver despite valid JSON
 * payloads. A SetTimer poll (_LLM_Ollama_PollCurl) watches the child every
 * LLM_OLLAMA_POLL_MS and reads its stdout file once the process exits, which
 * keeps the dispatch non-blocking without any COM object in the picture.
 *
 * @param {string}   model         - Ollama model tag.
 * @param {string}   system_prompt - System instruction.
 * @param {string}   user_text     - User context.
 * @param {number}   temperature   - Sampling temperature.
 * @param {function} on_success    - Callback receiving the generated text.
 * @param {function} on_fail       - Failure callback while the captured origin is current.
 * @param {string}   payload       - A complete /api/chat body the caller wrote
 *                                   (LLM_OllamaChat_Async); "" builds it from
 *                                   the other parameters.
 * @param {Func|Integer} CurrentFn - Bounded, non-blocking requester admission, or 0.
 *   May run in the short publication Critical: no file/network/menu I/O or
 *   synchronous callback dispatch. A native focus peek must remain non-blocking.
 * @param {Integer} Concurrent - True for one candidate of a request the plan
 *   sends at once (LLM_RequestPlanBatching "concurrent"): it takes its own slot
 *   beside the others instead of coalescing, so Ollama's parallel slots decode
 *   the candidates together. False keeps the single-flight coalescing.
 * @returns {Integer} The request id, for correlating log lines. Aborting is
 *                    always all-or-nothing via LLM_OllamaCancelAllAsync, which
 *                    retires every slot, concurrent candidates included.
 */
LLM_OllamaGenerate_Async(model, system_prompt, full_text, temperature, on_success, on_fail, stop_sequences := "", max_tokens := "", is_batch := false, tail_text := "", payload := "", CurrentFn := 0, Concurrent := false) {
	global _LLM_Ollama_AsyncCounter, _LLM_Ollama_Pending, LLM_OLLAMA_BASE_URL
	if !HasMethod(CurrentFn, "Call") && !(CurrentFn is Integer && CurrentFn == 0)
		throw TypeError("Ollama requester admission must be callable or 0.")
	if !(Concurrent is Integer) || (Concurrent != 0 && Concurrent != 1)
		throw TypeError("Ollama concurrent admission must be a boolean.")
	if HasMethod(CurrentFn, "Call") {
		on_success := _LLM_Ollama_InvokeRequesterCurrent.Bind(CurrentFn, on_success, "on_success")
		on_fail := _LLM_Ollama_InvokeRequesterCurrent.Bind(CurrentFn, on_fail, "on_fail")
	}
	_LLM_Ollama_AsyncCounter += 1
	req_id := _LLM_Ollama_AsyncCounter
	if !_LLM_Ollama_RequesterCurrent(CurrentFn)
		return req_id
	job := Map(
		"req_id", req_id,
		"model", model,
		"system_prompt", system_prompt,
		"full_text", full_text,
		"temperature", temperature,
		"on_success", on_success,
		"on_fail", on_fail,
		"stop_sequences", stop_sequences,
		"max_tokens", max_tokens,
		"is_batch", is_batch,
		"tail_text", tail_text,
		"payload", payload,
		"requester_current", CurrentFn
	)
	try {
		job["origin_custody"] := LLM_OllamaCaptureOriginCustody()
		job["presence_generation"] := LLM_AuxGeneration()
		job["base_url"] := job["origin_custody"].Call("origin")
		job["origin_owned"] := job["origin_custody"].Call("owned")
		job["on_success"] := LLM_OllamaInvokeOriginCurrent.Bind(job["origin_custody"], job["base_url"], on_success, "on_success")
		job["on_fail"] := LLM_OllamaInvokeOriginCurrent.Bind(job["origin_custody"], job["base_url"], on_fail, "on_fail")
	} catch {
		_LLM_InvokeCallback(on_fail, "on_fail")
		return req_id
	}
	; Origin capture may admit a newer request. The final bounded lifecycle /
	; focus predicate and RAM publication share one transaction; origin capture,
	; terminal callbacks and diagnostics remain outside it.
	global _LLM_Ollama_Async
	Busy := false, Queued := false, displaced := "", Entry := 0
	PreviousCritical := Critical("On")
	try {
		if !_LLM_Ollama_RequesterCurrent(CurrentFn)
			return req_id
		; A concurrent candidate never waits behind its siblings: coalescing keeps
		; one pending job, so the second candidate would displace the first.
		if Concurrent
			Entry := _LLM_Ollama_ReserveAsync(job)
		else if (_LLM_Ollama_Async.Count > 0) {
			Busy := true
			if _LLM_Ollama_Pending is Map && _LLM_Ollama_Pending["req_id"] > req_id {
				; Only a published newer job supersedes this invocation. A refused
				; newer call may advance the counter without acquiring this slot.
				displaced := job["on_fail"]
			} else {
				if (_LLM_Ollama_Pending is Map and _LLM_Ollama_Pending.Has("on_fail"))
					displaced := _LLM_Ollama_Pending["on_fail"]
				; Publish before settling: a displaced callback can admit a newer
				; job and must never find its old owner still parked here.
				_LLM_Ollama_Pending := job
				Queued := true
			}
		} else
			Entry := _LLM_Ollama_ReserveAsync(job)
	} finally Critical(PreviousCritical)
	if Busy {
		; A still-current independent older job also receives one failure when
		; a newer published owner wins; requester/origin wrappers suppress stale
		; delivery. No callback or logger runs inside queue publication.
		_LLM_InvokeCallback(displaced, "on_fail")
		if Queued
			try LoggerInfo("LLM.ollama", "Ollama busy — coalescing request #{1} until slot free.", req_id)
		return req_id
	}
	_LLM_Ollama_DispatchAsync(job, Entry)
	return req_id
}

/**
 * Non-blocking /api/chat request with a body the caller wrote whole: the
 * screen reading's image request and its answer requests, whose messages carry
 * images or must not stop at a line break. Same slot, coalescing, transport and
 * callbacks as LLM_OllamaGenerate_Async.
 * @param {string}   payload    - The complete JSON body.
 * @param {function} on_success - Callback receiving the generated text.
 * @param {function} on_fail    - Failure callback while the captured origin is current.
 * @param {Func|Integer} CurrentFn - Original requester admission retained through origin capture and dispatch.
 * @returns {Integer} The request id.
 */
LLM_OllamaChat_Async(payload, on_success, on_fail, CurrentFn := 0) {
	if !(payload is String) || payload == ""
		throw ValueError("LLM_OllamaChat_Async needs a JSON body.")
	return LLM_OllamaGenerate_Async("", "", "", 0, on_success, on_fail, "", "", false, "", payload, CurrentFn)
}

; Called only inside the slot-admission transaction, before any yielding work.
_LLM_Ollama_ReserveAsync(job) {
	global _LLM_Ollama_Async, LLM_OLLAMA_TIMEOUT
	req_id := job["req_id"]
	Entry := Map(
		"pid", 0, "process_owner", 0,
		"presence_owner", 0, "presence_pending", false,
		"presence_admitted", false, "presence_model", "",
		"tmp_payload", "", "tmp_stdout", "",
		"tmp_status", "", "tmp_exit", "",
		"on_success", job["on_success"], "on_fail", job["on_fail"],
		"cancelled", false, "start_tick", A_TickCount,
		"timeout_ms", LLM_OLLAMA_TIMEOUT + 5000, "payload_snip", "",
		"redact", job.Get("payload", "") != "",
		"base_url", job.Get("base_url", ""),
		"origin_custody", job.Get("origin_custody", 0),
		"origin_owned", job.Get("origin_owned", false),
		"presence_generation", job.Get("presence_generation", LLM_AuxGeneration()),
		"requester_current", job["requester_current"])
	_LLM_Ollama_Async[req_id] := Entry
	return Entry
}

; Starts one /api/chat request via curl (UTF-8 file body). WinHTTP async ``Send()``
; returned HTTP 200 with ``content: ""`` on this driver despite valid JSON payloads.
_LLM_Ollama_DispatchAsync(job, Entry) {
	global _LLM_Ollama_Async, LLM_OLLAMA_BASE_URL, LLM_OLLAMA_TIMEOUT, _LLM_Ollama_PreflightPort
	req_id := job["req_id"]
	try {
		payload := (job.Get("payload", "") != "") ? job["payload"] : LLM_BuildOllamaPayload(
			job["model"], job["system_prompt"], job["full_text"], job["temperature"],
			false, job["stop_sequences"], job["max_tokens"], job["is_batch"], job["tail_text"])
		if !_LLM_Ollama_Async.Has(req_id) || _LLM_Ollama_Async[req_id] != Entry
			return
		; Reap any crash-orphaned payload files before writing a new one. The
		; non-streaming path is the hot path that actually creates these PII files,
		; so the sweeper must run here too — coupling it only to the (currently
		; dead) streaming path left orphans accumulating forever after a hard kill.
		_LLM_Ollama_ScheduleOrphanSweep()
		uid := _LLM_Ollama_NextStreamUid()
		try tmp_dir := _LLM_Ollama_TempDir()
		catch as Err {
			try LoggerError("LLM.ollama", "Private curl directory unavailable: {1}", Err.Message)
			if _LLM_Ollama_DeleteAsyncOwned(req_id, Entry) {
				_LLM_Ollama_CleanupCurlFiles(Entry)
				_LLM_InvokeCallback(Entry["on_fail"], "on_fail")
				_LLM_Ollama_DrainPending()
			}
			return
		}
		if !_LLM_Ollama_Async.Has(req_id) || _LLM_Ollama_Async[req_id] != Entry
			return
		tmp_payload := tmp_dir . "\ergopti_ollama_" . uid . ".json"
		tmp_stdout := tmp_dir . "\ergopti_ollama_" . uid . ".out"
		terminal := _LLM_CurlTerminalPaths(tmp_stdout)
		_LLM_Ollama_TrimAsyncRegistry()
		; Preparation can yield to cancellation or another public request. Keep the
		; original reservation rather than publishing a fresh owner after it returns.
		if !_LLM_Ollama_Async.Has(req_id) || _LLM_Ollama_Async[req_id] != Entry
			return
		Entry["tmp_payload"] := tmp_payload
		Entry["tmp_stdout"] := tmp_stdout
		Entry["tmp_status"] := terminal["status"]
		Entry["tmp_exit"] := terminal["exit"]
		if job.Get("payload", "") != "" {
			Port := _LLM_Ollama_PreflightPort
			ScheduleFn := _LLM_CurlArtifactPortFn(Port, "schedule", _LLM_Ollama_SchedulePreflight)
			ScheduleFn.Call(() => _LLM_Ollama_Preflight(req_id, payload, job, Port), -1)
		}
		else
			SetTimer(() => _LLM_Ollama_DoSpawn(req_id, payload, tmp_payload, tmp_stdout, job), -1)
	} catch as Err {
		; Retire only this reservation before propagating preparation failures.
		if _LLM_Ollama_DeleteAsyncOwned(req_id, Entry) {
			_LLM_Ollama_CleanupCurlFiles(Entry)
			_LLM_Ollama_DrainPending()
		}
		throw Err
	}
}

; Deferred preflight owns one-shot delivery and exact callback cancellation.
; A repeating timer would retry private work outside its admission lifecycle.
_LLM_Ollama_SchedulePreflight(Callback, Period) {
	if !(Period is Integer) || Period > 0
		throw ValueError("_LLM_Ollama_SchedulePreflight: expected a negative one-shot period or zero cancellation.")
	if Period == 0
		return SetTimer(Callback, 0)
	return SetTimer(Callback, -Abs(Period))
}

; A chat slot stays reserved while the existing auxiliary curl owner probes tags.
; No payload bytes are written until a strict receipt admits the selected model.
_LLM_Ollama_Preflight(req_id, payload, job, Port := 0) {
	global _LLM_Ollama_Async, LLM_OLLAMA_BASE_URL
	if !_LLM_Ollama_Async.Has(req_id)
		return
	Entry := _LLM_Ollama_Async[req_id]
	if Entry["cancelled"] || A_IsSuspended {
		_LLM_Ollama_PresenceFail(req_id, Entry, "request_cancelled")
		return
	}
	try Root := JsonParse(payload)
	catch {
		_LLM_Ollama_PresenceFail(req_id, Entry, "invalid_chat_payload")
		return
	}
	Model := (Root is Map) ? Root.Get("model", "") : ""
	if LLM_LocalModelNormalize(Model) == "" {
		_LLM_Ollama_PresenceFail(req_id, Entry, "invalid_chat_model")
		return
	}
	if Entry.Get("presence_generation", 0) != LLM_AuxGeneration()
			|| !_LLM_Ollama_PresenceStillCurrent(Entry) {
		_LLM_Ollama_PresenceFail(req_id, Entry, "request_superseded")
		return
	}
	Owner := LLM_AuxBegin("ollama_chat_presence:" . req_id,
		Map("backend", "ollama", "endpoint", Entry["base_url"], "origin_custody", Entry.Get("origin_custody", 0), "identity", Model))
	Entry["presence_owner"] := Owner
	Entry["presence_pending"] := true
	Owner["on_retired"] := _LLM_Ollama_PresenceRetired.Bind(req_id, Entry)
	ListFn := _LLM_CurlArtifactPortFn(Port, "list_models", LLM_OllamaListModels_Async)
	try ListFn.Call(_LLM_Ollama_OnPresence.Bind(req_id, Entry, payload, job, Model, Owner, Port), Owner, true)
	catch {
		_LLM_Ollama_PresenceFail(req_id, Entry, "model_list_unavailable")
		_LLM_AuxRetireOwner(Owner, true)
	}
}

_LLM_Ollama_PresenceFail(req_id, Entry, Failure) {
	global _LLM_Ollama_Async
	if !_LLM_Ollama_Async.Has(req_id) || _LLM_Ollama_Async[req_id] != Entry
		return
	Entry["presence_pending"] := false
	_LLM_Ollama_Async.Delete(req_id)
	_LLM_Ollama_CleanupCurlFiles(Entry)
	if !Entry["cancelled"]
		_LLM_InvokeCallback(Entry["on_fail"], "on_fail", Failure)
	_LLM_Ollama_DrainPending()
}

; Invalidation and acknowledged cancellation retire the exact reserved slot too.
_LLM_Ollama_PresenceRetired(req_id, Entry) {
	if Entry.Get("presence_pending", false)
		_LLM_Ollama_PresenceFail(req_id, Entry, "request_superseded")
}

_LLM_Ollama_OnPresence(req_id, Entry, payload, job, Model, Owner, Port, Receipt) {
	global _LLM_Ollama_Async, LLM_OLLAMA_BASE_URL
	if !_LLM_Ollama_Async.Has(req_id) || _LLM_Ollama_Async[req_id] != Entry
		return
	if !Entry.Get("presence_pending", false)
		return
	if Entry["cancelled"] || A_IsSuspended || !LLM_AuxIsCurrent(Owner)
			|| Entry["presence_generation"] != LLM_AuxGeneration()
			|| !_LLM_Ollama_PresenceStillCurrent(Entry) {
		_LLM_Ollama_PresenceFail(req_id, Entry, "request_superseded")
		return
	}
	Entry["presence_pending"] := false
	if !(Receipt is Map) || Receipt.Get("ok", false) != true {
		_LLM_Ollama_PresenceFail(req_id, Entry,
			(Receipt is Map) ? Receipt.Get("reason", "model_list_unavailable") : "model_list_unavailable")
		return
	}
	if !Receipt["names"].Has(LLM_LocalModelNormalize(Model)) {
		_LLM_Ollama_PresenceFail(req_id, Entry, LLM_LocalModelFailure(Model, Entry["base_url"]))
		return
	}
	Entry["presence_admitted"] := true
	Entry["presence_model"] := Model
	SpawnFn := _LLM_CurlArtifactPortFn(Port, "spawn", _LLM_Ollama_DoSpawn)
	SpawnFn.Call(req_id, payload, Entry["tmp_payload"], Entry["tmp_stdout"], job)
}

_LLM_Ollama_RequesterCurrent(Current) {
	if Current is Integer && Current == 0
		return true
	Valid := Current.Call()
	return (Valid is Integer) && Valid == true
}

_LLM_Ollama_InvokeRequesterCurrent(Current, Callback, Kind, Args*) {
	if _LLM_Ollama_RequesterCurrent(Current)
		_LLM_InvokeCallback(Callback, Kind, Args*)
}

_LLM_Ollama_PresenceStillCurrent(Entry) {
	Current := Entry["requester_current"]
	if !_LLM_Ollama_RequesterCurrent(Current)
		return false
	if Entry.Has("origin_custody")
		Admitted := Entry.Get("presence_generation", 0) == LLM_AuxGeneration()
			&& LLM_OllamaOriginCustodyCurrent(Entry["origin_custody"], Entry.Get("base_url", ""))
	else if Entry.Get("origin_owned", false) || LLM_OllamaManagedOriginRequired()
		return false
	else if !Entry.Get("presence_admitted", false)
		Admitted := true
	else
		Admitted := Entry.Get("presence_generation", 0) == LLM_AuxGeneration()
			&& LLM_OllamaOriginMatches(Entry.Get("base_url", ""))
	return Admitted && _LLM_Ollama_RequesterCurrent(Current)
}

; Deferred spawn: writes the payload file and launches curl outside the
; Critical region. The slot in _LLM_Ollama_Async was reserved synchronously
; in _LLM_Ollama_DispatchAsync so the coalescing count is correct throughout.
_LLM_Ollama_DoSpawn(req_id, payload, tmp_payload, tmp_stdout, job, Port := 0) {
	global _LLM_Ollama_Async, LLM_OLLAMA_BASE_URL, LLM_OLLAMA_TIMEOUT
	WriteFn := _LLM_CurlArtifactPortFn(Port, "write", FSWrite)
	DeleteFn := _LLM_CurlArtifactPortFn(Port, "delete", FSDelete)
	RunFn := _LLM_CurlArtifactPortFn(Port, "run", _LLM_CurlArtifactRun)
	PollFn := _LLM_CurlArtifactPortFn(Port, "poll", _LLM_Ollama_PollCurl)
	; This SetTimer(-1) tick is the only step of the dispatch chain that runs
	; OUTSIDE the Critical region where the slot was reserved, so it is the
	; one place a Suspend or a cancel (LLM_OllamaCancelAllAsync) landing in the
	; gap between reservation and this callback firing can still slip a real
	; HTTP POST + PII payload write out the door — no curl PID exists yet for
	; the cancel path to kill. Mirrors the "cancelled" re-check that
	; _LLM_Ollama_PollCurl already does on every tick
	; (F23: deferred-spawn-ignores-cancel-suspend).
	if !_LLM_Ollama_Async.Has(req_id) {
		; Entry vanished before this tick fired (e.g. evicted by
		; _LLM_Ollama_TrimAsyncRegistry, which already fired on_fail for it) —
		; mirror the sibling poll functions' silent return so the async
		; contract's "exactly once" callback guarantee is not violated by a
		; double on_fail.
		return
	}
	if (A_IsSuspended or _LLM_Ollama_Async[req_id]["cancelled"]
			or !_LLM_Ollama_PresenceStillCurrent(_LLM_Ollama_Async[req_id])) {
		try LoggerInfo("LLM.ollama", "Deferred spawn for req {1} skipped — {2}.",
			req_id, A_IsSuspended ? "suspended" : "cancelled before dispatch")
		_LLM_Ollama_Async.Delete(req_id)
		_LLM_InvokeCallback(job.Has("on_fail") ? job["on_fail"] : "", "on_fail")
		_LLM_Ollama_DrainPending()
		return
	}
	curl_exe := A_WinDir . "\System32\curl.exe"
	if !_HTTP_CurlRuntimeLimitSupported(curl_exe) {
		try LoggerWarn("LLM.ollama", "curl cannot enforce the live response-size limit.")
		_LLM_Ollama_Async.Delete(req_id)
		_LLM_InvokeCallback(job.Has("on_fail") ? job["on_fail"] : "", "on_fail")
		_LLM_Ollama_DrainPending()
		return
	}
	if !WriteFn.Call(tmp_payload, payload) {
		LLM_CurlCleanupPaths([tmp_payload], DeleteFn)
		try LoggerWarn("LLM.ollama", "Failed to write curl payload file.")
		_LLM_Ollama_Async.Delete(req_id)
		_LLM_InvokeCallback(job.Has("on_fail") ? job["on_fail"] : "", "on_fail")
		_LLM_Ollama_DrainPending()
		return
	}
	pid := 0
	ProcessOwner := 0
	entry := 0
	launch_blocked := false
	try {
		PreviousCritical := Critical("On")
		try {
			if !_LLM_Ollama_Async.Has(req_id) {
				launch_blocked := true
			} else {
				entry := _LLM_Ollama_Async[req_id]
				if (A_IsSuspended or entry["cancelled"] or !_LLM_Ollama_PresenceStillCurrent(entry)) {
					launch_blocked := true
				} else {
					; --disable must come first: it alone stops curl from reading
					; the user's personal .curlrc (headers, output, TLS options).
					cmdLine := '"' . curl_exe . '" --disable -s -S -m '
						. Max(1, Ceil(LLM_OLLAMA_TIMEOUT / 1000)) . ' '
						. _LLM_CurlMaxFileSizeArg() . '-X POST '
						. '-H "Content-Type: application/json" '
						. '--data-binary @' . _Q(tmp_payload) . ' '
						. _Q(entry["base_url"] . "/api/chat") . ' '
						. '-o ' . _Q(tmp_stdout)
					cmdLine := _LLM_CurlOwnedCommand(cmdLine,
						entry["tmp_status"], entry["tmp_exit"])
					ProcessOwner := _LLM_CurlRunOwned(RunFn,
						cmdLine, "", "Hide", &pid, Port)
					entry["pid"] := pid
					entry["process_owner"] := ProcessOwner
				}
			}
		} finally Critical(PreviousCritical)
	} catch as err {
		if ProcessOwner is Map
			_LLM_CurlReleaseProcess(ProcessOwner, true, Port)
		LLM_CurlCleanupPaths([tmp_payload], DeleteFn)
		try LoggerWarn("LLM.ollama", "curl launch failed: {1}.", err.Message)
		if _LLM_Ollama_Async.Has(req_id) {
			_LLM_Ollama_Async.Delete(req_id)
			_LLM_InvokeCallback(job.Has("on_fail") ? job["on_fail"] : "", "on_fail")
		}
		_LLM_Ollama_DrainPending()
		return
	}
	if launch_blocked {
		LLM_CurlCleanupPaths([tmp_payload], DeleteFn)
		if !(entry is Map)
			return
		if !_LLM_Ollama_Async.Has(req_id) or _LLM_Ollama_Async[req_id] != entry
			return
		try LoggerInfo("LLM.ollama", "Deferred spawn for req {1} skipped — {2}.",
			req_id, A_IsSuspended ? "suspended" : "cancelled before launch")
		_LLM_Ollama_Async.Delete(req_id)
		_LLM_InvokeCallback(job.Has("on_fail") ? job["on_fail"] : "", "on_fail")
		_LLM_Ollama_DrainPending()
		return
	}
	if entry is Map && !_LLM_Ollama_PresenceStillCurrent(entry) {
		_LLM_CurlReleaseProcess(ProcessOwner, true, Port)
		_LLM_Ollama_CleanupCurlFiles(entry)
		if _LLM_Ollama_Async.Has(req_id) && _LLM_Ollama_Async[req_id] == entry
			_LLM_Ollama_Async.Delete(req_id)
		_LLM_Ollama_DrainPending()
		return
	}
	; A body the caller wrote may carry a screenshot: it is never quoted in a log
	payload_snip := (job.Get("payload", "") != "") ? ""
		: (StrLen(payload) > 160 ? SubStr(payload, 1, 160) . "…" : payload)
	if _LLM_Ollama_Async.Has(req_id) {
		_LLM_Ollama_Async[req_id]["payload_snip"] := payload_snip
	} else
		_LLM_CurlReleaseProcess(ProcessOwner, true, Port)
	PollFn.Call(req_id)
}

; Sends the latest coalesced job once the in-flight slot is free.
_LLM_Ollama_DrainPending() {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending
	; A paused driver must never re-dispatch (network POST + PII temp-file write).
	; SetTimer poll ticks bypass native Suspend, so this guard is the chokepoint.
	if A_IsSuspended
		return
	; Taking the queued job and reserving its active slot are one RAM handoff.
	PreviousCritical := Critical("On")
	try {
		if (_LLM_Ollama_Async.Count > 0) || !(_LLM_Ollama_Pending is Map)
			return
		job := _LLM_Ollama_Pending
		_LLM_Ollama_Pending := ""
		Entry := _LLM_Ollama_ReserveAsync(job)
	} finally Critical(PreviousCritical)
	_LLM_Ollama_DispatchAsync(job, Entry)
}

/**
 * Cancels every in-flight curl stream. The streaming poll tick discovers the
 * flag on its next iteration and reaps the temp files it owns; stale responses
 * are additionally ignored via the engine's request_id (macOS parity).
 */
LLM_OllamaCancelStreams() {
	global _LLM_Ollama_ActiveStreams
	for _, h in _LLM_Ollama_ActiveStreams
		try LLM_OllamaCancelStream(h)
	_LLM_Ollama_ActiveStreams := []
}

/**
 * Cancel every in-flight async request. The engine calls this on each new
 * prediction fire so previous variants don't keep landing into the tooltip
 * after the user has typed more characters.
 */
LLM_OllamaCancelAllAsync() {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending
	; Flip the flags now — the poll ticks read them — but snapshot the pids and
	; kill them off-thread: this runs under the per-keystroke Critical, where a
	; blocking TerminateProcess starves the keyboard hook.
	Kills := []
	for _id, entry in _LLM_Ollama_Async {
		entry["cancelled"] := true
		if entry.Get("presence_owner", 0) is Map
			Kills.Push(Map("cancel", _LLM_AuxRetireOwner.Bind(entry["presence_owner"], true)))
		if entry.Has("process_owner") and entry["process_owner"] is Map
			Kills.Push(Map("cancel", _LLM_CurlReleaseProcess.Bind(
				entry["process_owner"], true)))
	}
	LLM_DeferCancelKills(Kills)
	LLM_OllamaCancelStreams()
	; Drop any coalesced-but-not-yet-dispatched job. Otherwise the already-armed
	; poll tick discovers the cancelled in-flight entry, deletes it, and calls
	; _LLM_Ollama_DrainPending() which re-dispatches the pending job — a fresh
	; curl POST + PII temp-file write — AFTER the driver was suspended (the engine
	; calls this from Ergopti_OnSuspendEnter -> LLM_Engine_StopGeneration). Honour
	; the async contract by failing the displaced job once while its origin remains current.
	if (_LLM_Ollama_Pending is Map) {
		displaced := _LLM_Ollama_Pending.Has("on_fail") ? _LLM_Ollama_Pending["on_fail"] : ""
		; Drop the slot before firing so a callback that re-enters the dispatcher
		; cannot find — and fail — the same job twice.
		_LLM_Ollama_Pending := ""
		_LLM_InvokeCallback(displaced, "on_fail")
	}
}

/**
 * Marks the model ready after a successful inference (warmup may have timed out
 * on slow CPU loads while real predictions still work).
 */
LLM_OllamaNoteInferenceSuccess() {
	global _LLM_Ollama_IsReady
	if _LLM_Ollama_IsReady
		return
	_LLM_Ollama_IsReady := true
	try LoggerInfo("LLM.ollama", "Model ready — first successful prediction.")
	; First real prediction succeeded — backoff can safely reset for the next cycle
	LLM_OllamaCancelWarmupRetry(true)
}

; Polls a non-streaming curl child until stdout is ready or the slot times out.
_LLM_Ollama_PollCurl(req_id, Port := 0) {
	global _LLM_Ollama_Async, LLM_OLLAMA_POLL_MS
	if !_LLM_Ollama_Async.Has(req_id)
		return
	entry := _LLM_Ollama_Async[req_id]
	CleanupFn := _LLM_CurlArtifactPortFn(Port, "cleanup", _LLM_Ollama_CleanupCurlFiles)
	if !_LLM_Ollama_PresenceStillCurrent(entry)
		entry["cancelled"] := true
	Terminal := Map("complete", false, "exit", -1,
		"status", 0, "body_read", false, "body", "")
	ReadTerminalFn := _LLM_CurlArtifactPortFn(Port,
		"read_terminal", _LLM_CurlReadTerminal)
	if entry.Has("tmp_status") and entry.Has("tmp_exit") and entry.Has("tmp_stdout")
		Terminal := ReadTerminalFn.Call(
			entry["tmp_status"], entry["tmp_exit"], entry["tmp_stdout"])
	if _LLM_CurlTerminalComplete(Terminal) {
		_LLM_CurlReleaseEntryProcess(entry, false, Port)
		if entry["cancelled"] {
			CleanupFn.Call(entry)
			_LLM_Ollama_DeleteAsyncOwned(req_id, entry)
			_LLM_Ollama_DrainPending()
			return
		}
		on_success := entry["on_success"]
		on_fail := entry["on_fail"]
		body := Terminal["body"]
		if !_LLM_Ollama_PresenceStillCurrent(entry)
			entry["cancelled"] := true
		CleanupFn.Call(entry)
		if !_LLM_Ollama_DeleteAsyncOwned(req_id, entry) || entry["cancelled"] {
			_LLM_Ollama_DrainPending()
			return
		}
		if !_LLM_CurlTerminalOk(Terminal) or body == "" {
			try LoggerWarn("LLM.ollama", "curl terminal failure (exit={1}, status={2}, body_chars={3}).",
				Terminal["exit"], Terminal["status"], StrLen(body))
			Failure := entry.Get("presence_admitted", false)
				? LLM_LocalModelResponseFailure(Terminal, entry["base_url"]) : 0
			if Failure is Map {
				RequestedModel := entry["presence_model"]
				if LLM_LocalModelNormalize(Failure["model"]) != LLM_LocalModelNormalize(RequestedModel) {
					try LoggerWarn("LLM.ollama", "Rejected an Ollama missing-model response for an unrequested model (request={1}).", req_id)
					Failure := Map("reason", "model_identity_mismatch")
				} else {
					; The admitted request owns recovery identity and spelling.
					Failure := LLM_LocalModelFailure(RequestedModel, entry["base_url"])
				}
			}
			if Failure is Map
				_LLM_InvokeCallback(on_fail, "on_fail", Failure)
			else
				_LLM_InvokeCallback(on_fail, "on_fail")
			_LLM_Ollama_DrainPending()
			return
		}
		try _LLM_OllamaParseAsyncBody(body, on_success, on_fail, entry)
		_LLM_Ollama_DrainPending()
		return
	}
	if entry["cancelled"] {
		_LLM_CurlReleaseEntryProcess(entry, true, Port)
		CleanupFn.Call(entry)
		_LLM_Ollama_DeleteAsyncOwned(req_id, entry)
		_LLM_Ollama_DrainPending()
		return
	}
	if (entry.Has("start_tick") and entry.Has("timeout_ms") and _LLM_DeadlineExpired(entry["start_tick"], entry["timeout_ms"])) {
		_LLM_CurlReleaseEntryProcess(entry, true, Port)
		elapsed := entry.Has("start_tick") ? TickElapsed(entry["start_tick"]) : 0
		try LoggerWarn("LLM.ollama", "curl request timed out after {1} ms.", elapsed)
		on_fail := entry["on_fail"]
		CleanupFn.Call(entry)
		if !_LLM_Ollama_DeleteAsyncOwned(req_id, entry) || entry["cancelled"] {
			_LLM_Ollama_DrainPending()
			return
		}
		_LLM_InvokeCallback(on_fail, "on_fail")
		_LLM_Ollama_DrainPending()
		return
	}
	SetTimer(() => _LLM_Ollama_PollCurl(req_id, Port), -LLM_OLLAMA_POLL_MS)
}


; File reads and artifact cleanup may yield to cancellation or slot eviction.
; Retire the captured owner only, then let the caller decide public delivery.
_LLM_Ollama_DeleteAsyncOwned(req_id, Entry) {
	global _LLM_Ollama_Async
	PreviousCritical := Critical("On")
	try {
		if !_LLM_Ollama_Async.Has(req_id) || _LLM_Ollama_Async[req_id] != Entry
			return false
		_LLM_Ollama_Async.Delete(req_id)
		return true
	} finally Critical(PreviousCritical)
}

_LLM_Ollama_CleanupCurlFiles(entry) {
	if !(entry is Map)
		return
	Paths := []
	for Key in ["tmp_payload", "tmp_stdout", "tmp_status", "tmp_exit"] {
		if entry.Has(Key)
			Paths.Push(entry[Key])
	}
	LLM_CurlCleanupPaths(Paths)
}

/**
 * Default async-response parser — extracts the ``response`` field from
 * Ollama's /api/generate reply and hands the unescaped text to on_success.
 */
_LLM_OllamaParseAsyncBody(body, on_success, on_fail, entry := "") {
	if entry is Map && !_LLM_Ollama_PresenceStillCurrent(entry)
		return
	Redact := (entry is Map) && entry.Get("redact", false)
	text := LLM_ParseOllamaChatResponse(body, Redact)
	; LLM_ParseOllamaChatResponse returns a structured Map("error", true, ...)
	; on a JSON parse failure (malformed body) instead of an empty string, so
	; that case must be checked before the empty-string "parse miss" branch —
	; otherwise on_fail would receive the raw Map as if it were prediction text.
	if (text is Map) and text.Has("error") {
		try LoggerWarn("LLM.ollama", "Ollama response parse failed: {1}.", text.Has("message") ? text["message"] : "unknown error")
		_LLM_InvokeCallback(on_fail, "on_fail", text)
		return
	}
	if (text == "") {
		if Redact {
			try LoggerWarn("LLM.ollama", "Ollama returned an empty prediction (parse miss; body_chars={1}).", StrLen(body))
		} else {
			snip := StrLen(body) > 120 ? SubStr(body, 1, 120) . "…" : body
			payload_hint := ""
			if (entry is Map) and entry.Has("payload_snip")
				payload_hint := " Payload: «" . entry["payload_snip"] . "»."
			try LoggerWarn("LLM.ollama", "Ollama returned an empty prediction (parse miss). Body: «{1}».{2}", snip, payload_hint)
		}
		_LLM_InvokeCallback(on_fail, "on_fail", Map("error", true, "message", "empty prediction"))
		return
	}
	; A caller-written body (the screen reading) answers with what is on the
	; user's screen: its size is logged, never its text
	snip := Redact ? "…" : (StrLen(text) > 60 ? SubStr(text, 1, 60) . "…" : text)
	try LoggerInfo("LLM.ollama", "Prediction received ({1} chars): «{2}».", StrLen(text), snip)
	if entry is Map && !_LLM_Ollama_PresenceStillCurrent(entry)
		return
	try LLM_OllamaNoteInferenceSuccess()
	if !(entry is Map) || _LLM_Ollama_PresenceStillCurrent(entry)
		_LLM_InvokeCallback(on_success, "on_success", text)
}

/**
 * Generic async poll for non-/api/generate requests (e.g. health probe).
 * Calls ``on_ok(status, body)`` on response received, ``on_err()`` otherwise.
 *
 * The ``deadline`` argument is the absolute A_TickCount at which we MUST
 * give up — without it, a WinHTTP request whose ``WaitForResponse(0)``
 * never flips ``true`` (the COM proxy silently breaks under heavy load,
 * or the server is unreachable AND WinHTTP fails to honour its own
 * timeout) would re-arm ``SetTimer`` every 50 ms forever. With Ollama
 * not installed, the 10 s tray health probe paired with that unbounded
 * poll produced a continuous stream of timer callbacks that saturated
 * the AHK message loop and caused the InputHook to drop keystrokes —
 * the user's typing felt like characters were being eaten at random.
 */
_LLM_Ollama_PollGeneric(http, on_ok, on_err, start_tick := 0, timeout_ms := 0, poll_ms := 0) {
	; First entry — record the start tick once so subsequent recursive ticks
	; can compute elapsed time correctly across the 32-bit A_TickCount wrap.
	; 3000 ms is generous enough for any local Ollama call (the WinHTTP
	; per-phase timeout is 2 s) but short enough to guarantee the timer chain
	; ends within a few hundred milliseconds of the request actually failing.
	if (start_tick == 0)
		start_tick := A_TickCount
	if (timeout_ms == 0)
		timeout_ms := 3000
	; Default poll cadence — callers that don't care use LLM_OLLAMA_POLL_MS
	; (50 ms, optimal for prediction latency). The health probe overrides
	; this with 500 ms because reactivity on a 10 s timer is irrelevant.
	if (poll_ms == 0)
		poll_ms := LLM_OLLAMA_POLL_MS

	ready := false
	try {
		ready := http.WaitForResponse(0)
	} catch as com_err {
		; Same abandonment contract as the two sibling polls. A COM exception here
		; means the connection dropped (WiFi cut, Ollama restarted): the bare `try`
		; this replaces swallowed it and re-queued, so a dead request kept polling
		; every 50 ms until the 90 s deadline — a busy-loop against a socket that
		; was never going to answer, with no diagnostic anywhere
		; (ollama-com-exception-busy-loop).
		try LoggerWarn("LLM.ollama", "WaitForResponse threw COM error in poll — abandoning: {1}", com_err.Message)
		try http.Abort()
		_LLM_InvokeCallback(on_err, "on_err")
		return
	}
	if !ready {
		if _LLM_DeadlineExpired(start_tick, timeout_ms) {
			; Abort the in-flight request before dropping our reference — a
			; server that accepts the connection but never responds would
			; otherwise keep the COM object + socket resident until WinHTTP's
			; own timeout fires, long after we have stopped polling it.
			try http.Abort()
			_LLM_InvokeCallback(on_err, "on_err")
			return
		}
		SetTimer(() => _LLM_Ollama_PollGeneric(http, on_ok, on_err, start_tick, timeout_ms, poll_ms), -poll_ms)
		return
	}
	try {
		status := http.Status
		body := http.ResponseText
	} catch {
		_LLM_InvokeCallback(on_err, "on_err")
		return
	}
	_LLM_InvokeCallback(on_ok, "on_ok", status, body)
}

/**
 * Drops the oldest registry entry when the in-flight count is over the
 * cap. Defensive: in normal flow the engine cancels stale variants well
 * before this triggers, but a runaway request would otherwise leak its
 * COM object indefinitely.
 */
_LLM_Ollama_TrimAsyncRegistry() {
	global _LLM_Ollama_Async, LLM_OLLAMA_MAX_INFLIGHT
	if (_LLM_Ollama_Async.Count < LLM_OLLAMA_MAX_INFLIGHT)
		return
	; AHK v2 Maps do NOT guarantee insertion order — always find the
	; numerically smallest key explicitly so the truly oldest request is
	; killed, not a random one (trim-async-registry-map-order fix).
	oldest_id := 0x7FFFFFFFFFFFFFFF
	for id in _LLM_Ollama_Async
		if (id < oldest_id)
			oldest_id := id
	if !_LLM_Ollama_Async.Has(oldest_id)
		return
	oldest_entry := _LLM_Ollama_Async[oldest_id]
	; Detach before cleanup or callbacks: either boundary can re-enter dispatch,
	; and the terminated owner must no longer participate in successor trimming.
	_LLM_Ollama_Async.Delete(oldest_id)
	; Kill the curl child so it does not keep writing to the temp file
	; after we abandon the registry entry — the PID would otherwise
	; accumulate until it expires naturally (up to 3 min).
	_LLM_CurlReleaseEntryProcess(oldest_entry, true)
	_LLM_Ollama_CleanupCurlFiles(oldest_entry)
	; Honour the async contract: exactly one of on_success / on_fail must
	; fire. Without this the caller (e.g. the prediction engine slot state
	; machine) hangs forever waiting for a callback that will never arrive.
	if oldest_entry.Has("on_fail") and oldest_entry["on_fail"] is Func
		_LLM_InvokeCallback(oldest_entry["on_fail"], "on_fail")
}





; =====================================
; =====================================
; ======= 5/ Streaming via curl =======
; =====================================
; =====================================

/**
 * Streaming variant of LLM_OllamaGenerate_Async. Fires curl as a child
 * process with ``-N`` (no-buffer) so Ollama's JSONL stream is consumed
 * one token at a time. on_partial is invoked with the accumulated text
 * after each new token; on_success is invoked with the final text once
 * the stream ends; on_fail fires on a non-zero curl exit code or a parse
 * miss for every line of the stream.
 *
 * Why curl: WinHTTP's COM wrapper does not surface incremental response
 * bytes until the server closes the connection. The HS side has the same
 * constraint and solves it with ``hs.task + curl -N``; we follow the
 * exact same pattern.
 *
 * @param {string}   model         - Ollama model tag.
 * @param {string}   system_prompt - System instruction.
 * @param {string}   user_text     - User context.
 * @param {number}   temperature   - Sampling temperature.
 * @param {function} on_partial    - Called as on_partial(accumulated_text) per token.
 * @param {function} on_success    - Called as on_success(final_text) at end-of-stream.
 * @param {function} on_fail       - Called on any failure.
 * @returns {Object} A handle retaining the exact process object; callers pass it
 *                   to LLM_OllamaCancelStream to terminate the curl process.
 */
LLM_OllamaGenerate_Streaming(model, system_prompt, full_text, temperature, on_partial, on_success, on_fail, stop_sequences := "", max_tokens := "", is_batch := false, tail_text := "", Port := 0) {
	global _LLM_Ollama_ActiveStreams
	; Origin admission, payload configuration and executable inspection may all
	; pump cancellation. Reserve one identity before any of those yielding calls.
	PreviousCritical := Critical("On")
	try {
		handle := { Pid: 0, ProcessOwner: 0, Cancelled: false,
			TmpPayload: "", TmpStdout: "", TmpHeaders: "", OriginGeneration: LLM_AuxGeneration() }
		_LLM_Ollama_ActiveStreams.Push(handle)
	} finally Critical(PreviousCritical)
	try {
		try Custody := LLM_OllamaCaptureOriginCustody()
		catch {
			handle.Cancelled := true
			_LLM_Ollama_RemoveStreamHandle(handle)
			_LLM_InvokeCallback(on_fail, "on_fail")
			return handle
		}
		Origin := Custody.Call("origin")
		handle.Origin := Origin
		handle.OriginCustody := Custody
		handle.OriginOwned := Custody.Call("owned")
		on_partial := LLM_OllamaInvokeOriginCurrent.Bind(Custody, Origin, on_partial, "on_partial")
		on_success := LLM_OllamaInvokeOriginCurrent.Bind(Custody, Origin, on_success, "on_success")
		on_fail := LLM_OllamaInvokeOriginCurrent.Bind(Custody, Origin, on_fail, "on_fail")
		if A_IsSuspended
			handle.Cancelled := true
		if _LLM_Ollama_StopStaleStream(handle, on_fail)
			return handle
		; Build the streaming payload — ``stream:true`` selects JSONL (/api/chat).
		payload := LLM_BuildOllamaPayload(model, system_prompt, full_text, temperature, true, stop_sequences, max_tokens, is_batch, tail_text)
		curl_exe := A_WinDir . "\System32\curl.exe"
		if !_HTTP_CurlRuntimeLimitSupported(curl_exe) {
			try LoggerWarn("LLM.ollama", "curl cannot enforce the live response-size limit.")
			_LLM_Ollama_RemoveStreamHandle(handle)
			_LLM_InvokeCallback(on_fail, "on_fail")
			return handle
		}
		if A_IsSuspended
			handle.Cancelled := true
		if _LLM_Ollama_StopStaleStream(handle, on_fail)
			return handle
		TempDirFn := _LLM_CurlArtifactPortFn(Port, "temp_dir", _LLM_Ollama_TempDir)
		WriteFn := _LLM_CurlArtifactPortFn(Port, "write", FSWrite)
		RunFn := _LLM_CurlArtifactPortFn(Port, "run", _LLM_CurlArtifactRun)
	} catch as Err {
		; Earlier reservation also owns synchronous preparation failures. Preserve
		; the original exception without leaving an unlaunchable active stream.
		_LLM_Ollama_RemoveStreamHandle(handle)
		throw Err
	}

	; Write the payload to a temp file (curl --data-binary @file). Avoids
	; command-line length limits and shell escaping headaches with the JSON
	; quotes. The filename mixes the tick count with a per-call counter so
	; two streams fired in the same millisecond can't share a file.
	_LLM_Ollama_ScheduleOrphanSweep()
	uid := _LLM_Ollama_NextStreamUid()
	try tmp_dir := TempDirFn.Call()
	catch as Err {
		try LoggerError("LLM.ollama", "Private curl directory unavailable: {1}", Err.Message)
		_LLM_InvokeCallback(on_fail, "on_fail")
		_LLM_Ollama_RemoveStreamHandle(handle)
		return handle
	}
	if (A_IsSuspended or handle.Cancelled or !_LLM_Ollama_StreamOriginCurrent(handle)) {
		_LLM_Ollama_RemoveStreamHandle(handle)
		_LLM_InvokeCallback(on_fail, "on_fail")
		return handle
	}
	tmp_payload := tmp_dir . "\ergopti_ollama_" . uid . ".json"
	tmp_stdout := tmp_dir . "\ergopti_ollama_" . uid . ".out"
	handle.TmpPayload := tmp_payload
	handle.TmpStdout := tmp_stdout
	handle.TmpHeaders := tmp_stdout . ".headers"
	if !WriteFn.Call(tmp_payload, payload) {
		_LLM_InvokeCallback(on_fail, "on_fail")
		_LLM_Ollama_CleanupStreamFiles(handle)
		_LLM_Ollama_RemoveStreamHandle(handle)
		return handle
	}

	; Launch curl.exe directly (not cmd /c): hidden cmd often lacks curl on PATH and
	; shell redirects (> file) silently produce empty/missing stdout — logs showed
	; "Streaming finished with empty response. No stdout file."
	; --disable must come first: it alone stops curl from reading the user's
	; personal .curlrc (headers, output, TLS options).
	cmdLine := '"' . curl_exe . '" --disable -N -s -S -m '
		. Max(1, Ceil(LLM_OLLAMA_TIMEOUT / 1000)) . ' '
		. _LLM_CurlMaxFileSizeArg() . '-X POST '
		. '-H "Content-Type: application/json" '
		. '--data-binary @' . _Q(tmp_payload) . ' '
		. _Q(handle.Origin . "/api/chat") . ' '
		. '--dump-header ' . _Q(handle.TmpHeaders) . ' '
		. '-o ' . _Q(tmp_stdout)

	launch_blocked := false
	ProcessOwner := 0
	try {
		PreviousCritical := Critical("On")
		try {
			if (A_IsSuspended or handle.Cancelled or !_LLM_Ollama_StreamOriginCurrent(handle)) {
				launch_blocked := true
			} else {
				ProcessOwner := _LLM_CurlRunOwned(RunFn,
					cmdLine, "", "Hide", &pid, Port)
				handle.Pid := pid
				handle.ProcessOwner := ProcessOwner
			}
		} finally Critical(PreviousCritical)
	} catch {
		if IsSet(ProcessOwner) and ProcessOwner is Map
			_LLM_CurlReleaseProcess(ProcessOwner, true, Port)
		_LLM_InvokeCallback(on_fail, "on_fail")
		_LLM_Ollama_CleanupStreamFiles(handle)
		_LLM_Ollama_RemoveStreamHandle(handle)
		return handle
	}
	if launch_blocked {
		_LLM_Ollama_CleanupStreamFiles(handle)
		_LLM_Ollama_RemoveStreamHandle(handle)
		_LLM_InvokeCallback(on_fail, "on_fail")
		return handle
	}

	; Polling loop: read what's appeared in tmp_stdout so far, parse new
	; JSONL lines, fire on_partial for each. When the process exits, fire
	; on_success with the accumulated text.
	state := Map("acc", "", "last_pos", 0, "start_tick", A_TickCount,
		"timeout_ms", LLM_OLLAMA_TIMEOUT + 5000)
	_LLM_Ollama_StreamPoll(handle, state, on_partial, on_success, on_fail)
	return handle
}

_LLM_Ollama_StreamOriginCurrent(Handle) {
	if Handle.HasOwnProp("OriginCustody")
		return Handle.OriginGeneration == LLM_AuxGeneration()
			&& LLM_OllamaOriginCustodyCurrent(Handle.OriginCustody, Handle.Origin)
	if !Handle.HasOwnProp("Origin")
		return !LLM_OllamaManagedOriginRequired()
	if Handle.OriginOwned || LLM_OllamaManagedOriginRequired()
		return false
	return true
}

; Read a growing JSONL file without asking the UTF-8 decoder to cross a
; temporary EOF. A poll only advances through the last complete LF-delimited
; record; bytes after it stay on disk and are read again once curl has appended
; the rest of any multibyte code point. The terminal pass drains its immutable
; remainder in bounded slices, accepting one valid short final record without a
; newline.
_LLM_Ollama_ReadStreamText(Path, State, Final := false, MaxReadBytes := 0) {
	global LLM_OLLAMA_STREAM_MAX_READ_BYTES, SR_ERROR_FILE_NOT_FOUND
	ReadLimit := MaxReadBytes
	if (ReadLimit = 0)
		ReadLimit := LLM_OLLAMA_STREAM_MAX_READ_BYTES
	if !IsInteger(ReadLimit) || ReadLimit < 1
		throw ValueError("Ollama stream read limit must be a positive integer.")
	; The final-flush scheduler reads this receipt after every call. Clear a
	; previous slice's value before any early return (missing/empty file included)
	; so it cannot re-arm indefinitely from stale state.
	State["stream_bytes_pending"] := false
	try Fh := FileOpen(Path, "r")
	catch OSError as Err {
		; curl creates its output after launch. Only file-not-found is pending;
		; invalid directories, sharing refusals and other I/O failures propagate.
		if Err.Number == SR_ERROR_FILE_NOT_FOUND
			return ""
		throw Err
	}
	try {
		Offset := State["last_pos"]
		Fh.Pos := Offset
		Available := Fh.Length - Offset
		if Available <= 0
			return ""
		ReadBytes := Min(Available, ReadLimit)
		Raw := Buffer(ReadBytes)
		BytesRead := Fh.RawRead(Raw)
		if BytesRead <= 0
			return ""
		; A terminal read may consume one unterminated final record, but only
		; when it fits in the per-tick ceiling. Earlier complete records still
		; drain in bounded slices through the same delimiter search as live polls.
		ConsumeBytes := (Final && Available <= ReadLimit) ? BytesRead : 0
		if !ConsumeBytes {
			loop BytesRead {
				ByteIndex := BytesRead - A_Index
				if NumGet(Raw, ByteIndex, "UChar") = 0x0A {
					ConsumeBytes := ByteIndex + 1
					break
				}
			}
		}
		if ConsumeBytes = 0 {
			; Keeping a too-long partial line at the old cursor made every timer
			; re-read and reverse-scan the whole growing response. JSONL protocol
			; records have an explicit independent ceiling, so fail the stream
			; instead of monopolising the resident input thread until curl exits.
			if BytesRead >= ReadLimit
				throw Error("Ollama stream record exceeds " . ReadLimit . " bytes.")
			return ""
		}
		; StrGet repairs invalid UTF-8 into U+FFFD. Validate the admitted record
		; bytes first so repaired text cannot become a successful prediction.
		if !HTTPIsValidUtf8(Raw, ConsumeBytes)
			throw Error("Ollama stream output contains invalid UTF-8.")
		; A raw NUL is valid UTF-8 but invalid JSON. Never hide its suffix.
		Text := StrGet(Raw.Ptr, -ConsumeBytes, "UTF-8")
		if RegExMatch(Text, "\x00")
			throw Error("Ollama stream output contains a raw NUL byte.")
		State["last_pos"] := Offset + ConsumeBytes
		State["stream_bytes_pending"] := Available > ConsumeBytes
		return Text
	} finally {
		Fh.Close()
	}
}

; curl writes headers before response bytes. Admit only a complete final HTTP
; response, retaining informational/partial blocks as pending and using the
; canonical parser and header-size ceiling rather than a second status grammar.
_LLM_Ollama_ReadStreamHttpStatus(Handle, State) {
	global HTTP_CURL_MAX_HEADER_BYTES, SR_ERROR_FILE_NOT_FOUND
	if State.Has("http_status")
		return State["http_status"]
	try Raw := FileRead(Handle.TmpHeaders, "RAW m" . (HTTP_CURL_MAX_HEADER_BYTES + 1))
	catch OSError as Err {
		if Err.Number == SR_ERROR_FILE_NOT_FOUND
			return 0
		throw Err
	}
	if Raw.Size > HTTP_CURL_MAX_HEADER_BYTES
		throw Error("Streaming HTTP headers exceeded the response-header ceiling.")
	if Raw.Size == 0
		return 0
	Headers := StrGet(Raw.Ptr, -Raw.Size, "UTF-8")
	if RegExMatch(Headers, "\x00")
		throw Error("Streaming HTTP headers contain a raw NUL byte.")
	if !RegExMatch(Headers, "(?:`r`n`r`n|`n`n)\z")
		return 0
	Status := _HTTP_CurlParseHeaders(Headers)["status"]
	if Status == 101
		throw Error("Streaming HTTP upgrade responses are unsupported.")
	if Status >= 100 && Status < 200
		return 0
	if Status < 200 || Status >= 300
		throw Error("Streaming HTTP response was refused (status=" . Status . ").")
	State["http_status"] := Status
	return Status
}

/**
 * Polling tick for the streaming child process. Reads the tail of the
 * stdout temp file, parses any new JSONL lines, and fires on_partial /
 * on_success accordingly. Stops when the process is gone or the
 * cancellation flag flips.
 */
_LLM_Ollama_StreamPoll(handle, state, on_partial, on_success, on_fail) {
	global LLM_OLLAMA_POLL_MS
	if _LLM_Ollama_StopStaleStream(handle, on_fail)
		return
	if (state.Has("start_tick") and state.Has("timeout_ms") and _LLM_DeadlineExpired(state["start_tick"], state["timeout_ms"])) {
		_LLM_CurlReleaseProcess(handle.ProcessOwner, true)
		_LLM_Ollama_CleanupStreamFiles(handle)
		_LLM_Ollama_RemoveStreamHandle(handle)
		elapsed := state.Has("start_tick") ? TickElapsed(state["start_tick"]) : 0
		try LoggerWarn("LLM.ollama", "Streaming timed out after {1} ms.", elapsed)
		_LLM_InvokeCallback(on_fail, "on_fail")
		return
	}
	; Read whatever new bytes appeared.
	try {
		HttpStatus := _LLM_Ollama_ReadStreamHttpStatus(handle, state)
		if _LLM_Ollama_StopStaleStream(handle, on_fail)
			return
		if HttpStatus {
			chunk := _LLM_Ollama_ReadStreamText(handle.TmpStdout, state)
			; The filesystem read can pump cancellation before its bytes are admitted.
			if _LLM_Ollama_StopStaleStream(handle, on_fail)
				return
			if chunk != ""
				_LLM_Ollama_ConsumeStreamChunk(chunk, state,
					_LLM_Ollama_StreamPartial.Bind(handle, on_partial))
		}
	} catch as Err {
		state["failed"] := true
		state["stream_error"] := "Stream output read failed: " . Err.Message
	}
	; A partial callback may itself retire the stream before this tick resumes.
	if _LLM_Ollama_StopStaleStream(handle, on_fail)
		return
	if state.Get("failed", false) {
		_LLM_CurlReleaseProcess(handle.ProcessOwner, true)
		try LoggerError("LLM.ollama", "{1}", state.Get("stream_error", "Streaming failed."))
		_LLM_Ollama_CleanupStreamFiles(handle)
		_LLM_Ollama_RemoveStreamHandle(handle)
		_LLM_InvokeCallback(on_fail, "on_fail")
		return
	}
	; Still alive? Schedule the next tick.
	if !_LLM_CurlProcessExited(handle.ProcessOwner) {
		SetTimer(() => _LLM_Ollama_StreamPoll(handle, state, on_partial, on_success, on_fail), -LLM_OLLAMA_POLL_MS)
		return
	}
	; A provider done frame cannot authorize success after a failed transfer.
	; Capture status before release retires the only exact native query handle.
	try {
		ExitCode := _LLM_CurlProcessExitCode(handle.ProcessOwner)
		if ExitCode != 0 {
			state["failed"] := true
			state["stream_error"] := "Streaming curl exited with code " . ExitCode . "."
		} else if !state.Has("http_status") {
			state["failed"] := true
			state["stream_error"] := "Streaming HTTP response ended without a complete final status."
		}
	} catch as Err {
		state["failed"] := true
		state["stream_error"] := "Streaming process exit receipt failed: " . Err.Message
	}
	_LLM_CurlReleaseProcess(handle.ProcessOwner)
	; Process exited: flush whatever is left on disk before declaring the
	; result. The child's stdout can lag its exit by a few ms, so hand off to
	; the re-armed flush tick (no blocking Sleep) which retries the read a
	; bounded number of times until content appears or the file is confirmed
	; empty.
	_LLM_Ollama_StreamFinalFlush(handle, state, on_partial, on_success, on_fail)
}

; Non-blocking end-of-stream flush. Reads any bytes the child wrote after exit;
; if the accumulator is still empty but the stdout file is non-empty (flush
; lag), it re-arms itself as a one-shot timer instead of Sleep()ing so the AHK
; message pump keeps pumping. Bounded by _LLM_OLLAMA_STREAM_FLUSH_MAX_RETRIES.
_LLM_Ollama_StreamFinalFlush(handle, state, on_partial, on_success, on_fail, ReadFn := 0) {
	global _LLM_OLLAMA_STREAM_FLUSH_MAX_RETRIES, _LLM_OLLAMA_STREAM_FLUSH_RETRY_MS
	if _LLM_Ollama_StopStaleStream(handle, on_fail)
		return
	if !IsObject(ReadFn)
		ReadFn := _LLM_Ollama_ReadStreamText
	try {
		HttpStatus := _LLM_Ollama_ReadStreamHttpStatus(handle, state)
		if _LLM_Ollama_StopStaleStream(handle, on_fail)
			return
		if !HttpStatus
			throw Error("Streaming HTTP response ended without a complete final status.")
		chunk := ReadFn.Call(handle.TmpStdout, state, true)
	} catch as Err {
		state["failed"] := true
		state["stream_error"] := "Final stream output read failed: " . Err.Message
	}
	; File I/O can pump cancellation before any returned bytes are admitted.
	if _LLM_Ollama_StopStaleStream(handle, on_fail)
		return
	try {
		if !state.Get("failed", false) && chunk != ""
			_LLM_Ollama_ConsumeStreamChunk(chunk, state,
				_LLM_Ollama_StreamPartial.Bind(handle, on_partial))
	} catch as Err {
		state["failed"] := true
		state["stream_error"] := "Final stream output read failed: " . Err.Message
	}
	if _LLM_Ollama_StopStaleStream(handle, on_fail)
		return
	; The process has stopped, but a response can still contain many bounded
	; JSONL records. Yield between slices instead of collapsing the final tail
	; into one FileRead-sized allocation on the AHK timer thread.
	if !state.Get("failed", false) && state.Get("stream_bytes_pending", false) {
		SetTimer(() => _LLM_Ollama_StreamFinalFlush(handle, state, on_partial,
			on_success, on_fail, ReadFn), -1)
		return
	}
	retries := state.Has("flush_retries") ? state["flush_retries"] : 0
	; Retry when the output file is still empty — curl may have just finished
	; but not yet flushed its OS write buffer. Conversely, if the file exists
	; and has data, we have already drained it above; no retry needed.
	more_to_read := true
	try more_to_read := (!FileExist(handle.TmpStdout)
		or FileGetSize(handle.TmpStdout) = 0)
	catch as Err {
		state["failed"] := true
		state["stream_error"] := "Final stream size check failed: " . Err.Message
	}
	if _LLM_Ollama_StopStaleStream(handle, on_fail)
		return
	if (!state.Get("failed", false) and state["acc"] == "" and more_to_read
			and retries < _LLM_OLLAMA_STREAM_FLUSH_MAX_RETRIES) {
		state["flush_retries"] := retries + 1
		SetTimer(() => _LLM_Ollama_StreamFinalFlush(handle, state, on_partial, on_success, on_fail, ReadFn), -_LLM_OLLAMA_STREAM_FLUSH_RETRY_MS)
		return
	}
	; Flush any leftover (last JSON line that did not end with \n).
	; Without this the final token of a response that lacks a trailing newline
	; is silently lost, producing "Streaming finished with empty response".
	; Clear the stored leftover BEFORE passing it to ConsumeStreamChunk — that
	; function prepends state["leftover"] itself, so leaving it set would double
	; the content and corrupt the accumulated result.
	if (!state.Get("failed", false) and state.Has("leftover")
			and state["leftover"] != "") {
		_resid := state["leftover"]
		state["leftover"] := ""
		_LLM_Ollama_ConsumeStreamChunk(_resid . "`n", state,
			_LLM_Ollama_StreamPartial.Bind(handle, on_partial))
	}
	if _LLM_Ollama_StopStaleStream(handle, on_fail)
		return
	Result := _LLM_Ollama_StreamTerminalResult(state)
	hint := ""
	if !Result["ok"] and Result["error"] == "Streaming finished with empty response."
		hint := _LLM_Ollama_StreamFailHint(handle.TmpStdout)
	_LLM_Ollama_CleanupStreamFiles(handle)
	_LLM_Ollama_RemoveStreamHandle(handle)
	if !_LLM_Ollama_StreamOriginCurrent(handle)
		return
	if handle.Cancelled {
		_LLM_InvokeCallback(on_fail, "on_fail")
		return
	}
	if !Result["ok"] {
		try LoggerWarn("LLM.ollama", "{1}{2}", Result["error"],
			hint != "" ? " " . hint : "")
		_LLM_InvokeCallback(on_fail, "on_fail")
		return
	}
	try LLM_OllamaNoteInferenceSuccess()
	if handle.Cancelled
		_LLM_InvokeCallback(on_fail, "on_fail")
	else if _LLM_Ollama_StreamOriginCurrent(handle)
		_LLM_InvokeCallback(on_success, "on_success", Result["text"])
}


; Both live reads and final drains can yield to cancellation or origin changes.
; Retire the exact child before removing artifacts; origin currency alone does
; not carry an explicit cancellation, and final flush may reuse a released owner.
_LLM_Ollama_StopStaleStream(handle, on_fail) {
	if _LLM_Ollama_StreamDeliveryCurrent(handle)
		return false
	_LLM_CurlReleaseProcess(handle.ProcessOwner, true)
	_LLM_Ollama_CleanupStreamFiles(handle)
	_LLM_Ollama_RemoveStreamHandle(handle)
	try LoggerInfo("LLM.ollama", "Streaming retired after cancellation or origin withdrawal.")
	if handle.Cancelled
		_LLM_InvokeCallback(on_fail, "on_fail")
	return true
}

; The JSONL parser can pump messages too. Authorize its one partial handoff at
; the actual sink, after parsing and after any yielding origin reader.
_LLM_Ollama_StreamDeliveryCurrent(handle) {
	OriginCurrent := _LLM_Ollama_StreamOriginCurrent(handle)
	return OriginCurrent && !handle.Cancelled
}

_LLM_Ollama_StreamPartial(handle, OnPartial, Text) {
	if !_LLM_Ollama_StreamDeliveryCurrent(handle)
		return false
	_LLM_InvokeCallback(OnPartial, "on_partial", Text)
	return true
}

_LLM_Ollama_StreamTerminalResult(state) {
	if state.Get("failed", false)
		return Map("ok", false, "text", "",
			"error", state.Get("stream_error", "Streaming failed."))
	if !state.Get("done", false)
		return Map("ok", false, "text", "",
			"error", "Stream ended before Ollama's done marker.")
	if state["acc"] == ""
		return Map("ok", false, "text", "",
			"error", "Streaming finished with empty response.")
	return Map("ok", true, "text", state["acc"], "error", "")
}

_LLM_Ollama_RemoveStreamHandle(handle) {
	global _LLM_Ollama_ActiveStreams
	; Stream handles are object literals ({ Pid, Cancelled, … }), not Map instances —
	; ``handle is Map`` always fails and made this function a permanent no-op,
	; leaving _LLM_Ollama_ActiveStreams grow without bound across streaming calls
	if !IsObject(handle) or !handle.HasOwnProp("Pid")
		return
	next := []
	for _, h in _LLM_Ollama_ActiveStreams {
		; Compare by object reference, not by PID — Windows reuses PIDs of
		; short-lived processes; a PID collision would silently remove the
		; wrong (still-active) handle from the registry.
		if h != handle
			next.Push(h)
	}
	_LLM_Ollama_ActiveStreams := next
}

_LLM_Ollama_StreamFailHint(stdout_path) {
	if (stdout_path == "" or !FileExist(stdout_path))
		return "No stdout file."
	try {
		raw := FileRead(stdout_path, "UTF-8-RAW")
		if (raw == "")
			return "Stdout empty."
		if InStr(raw, '"error"')
			return "Ollama error: " . TextHeadWithinUnits(raw, 200)
		if InStr(raw, '"thinking"') and !InStr(raw, '"response":"') 
			return "Model returned thinking-only tokens (enable think:false)."
		return "Stdout snippet: " . SubStr(raw, 1, 120)
	} catch {
		return ""
	}
}

/**
 * Parses a chunk of JSONL stream output, extracts the ``response`` field
 * from each complete line, and appends to state["acc"]. Calls on_partial
 * once per chunk with the up-to-date accumulated text.
 */
_LLM_Ollama_ConsumeStreamChunk(chunk, state, on_partial) {
	; Split on newlines; the last fragment may be incomplete — buffer it
	; back into state["leftover"] for the next chunk.
	leftover := state.Has("leftover") ? state["leftover"] : ""
	full := leftover . chunk
	lines := StrSplit(full, "`n", "`r")
	new_acc := state["acc"]
	; If the chunk ends mid-line, the last piece is incomplete and we
	; buffer it back for the next tick. Reading the very last character
	; via ``SubStr(chunk, StrLen(chunk), 1)`` is unambiguous; the
	; previous ``SubStr(chunk, -1)`` form was reading the last UTF-16
	; code unit, which on chunks ending with ``\r\n`` would miss the
	; \n and mistakenly keep the empty trailing string as "leftover".
	last_char := (StrLen(chunk) > 0) ? SubStr(chunk, StrLen(chunk), 1) : ""
	if (last_char != "`n") {
		state["leftover"] := lines[lines.Length]
		lines.RemoveAt(lines.Length)
	} else {
		state["leftover"] := ""
	}
	for _, line in lines {
		if (line == "")
			continue
		if state.Get("done", false) {
			state["failed"] := true
			state["stream_error"] := "Ollama returned a record after its terminal marker."
			break
		}
		Parsed := _LLM_Ollama_ParseStreamLine(line)
		if !Parsed["ok"] {
			state["failed"] := true
			state["stream_error"] := Parsed["error"]
			break
		}
		if Parsed["token"] != ""
			new_acc .= Parsed["token"]
		if Parsed["done"]
			state["done"] := true
	}
	if (new_acc != state["acc"]) {
		state["acc"] := new_acc
		if !state.Get("failed", false)
			_LLM_InvokeCallback(on_partial, "on_partial", new_acc)
	}
}

/**
 * Cancels an in-flight streaming request — terminates the curl process
 * and lets the polling tick clean up the temp files on its next iteration.
 *
 * @param {Object} handle - The handle returned by LLM_OllamaGenerate_Streaming.
 */
LLM_OllamaCancelStream(handle) {
	if (handle == "" or !IsObject(handle))
		return
	handle.Cancelled := true
	; Deferred for the same reason as the async cancellation: this is reached from
	; the per-keystroke Critical via LLM_OllamaCancelStreams, and killing the curl
	; child is OS work that must not run with the message pump suspended.
	if handle.HasOwnProp("ProcessOwner") and handle.ProcessOwner is Map
		LLM_DeferCancelKills([Map("cancel",
			_LLM_CurlReleaseProcess.Bind(handle.ProcessOwner, true))])
}

_LLM_Ollama_CleanupStreamFiles(handle) {
	if (handle == "" or !IsObject(handle))
		return
	LLM_CurlCleanupPaths([handle.TmpPayload, handle.TmpStdout, handle.TmpHeaders])
}

; Per-call counter so two streams fired in the same millisecond cannot
; collide on the temp filenames. Combined with A_TickCount this is enough
; for uniqueness across the lifetime of a single script instance.
global _LLM_Ollama_StreamCounter := 0
global _LLM_Ollama_InstanceNonce := ""

_LLM_Ollama_NextStreamUid() {
	global _LLM_Ollama_StreamCounter
	_LLM_Ollama_StreamCounter += 1
	return A_TickCount . "_" . _LLM_Ollama_StreamCounter
}

_LLM_Ollama_InstanceNonceValue() {
	global _LLM_Ollama_InstanceNonce
	PreviousCritical := Critical("On")
	try {
		if _LLM_Ollama_InstanceNonce != ""
			return _LLM_Ollama_InstanceNonce
		Guid := Buffer(16, 0)
		Result := DllCall("Ole32\CoCreateGuid", "Ptr", Guid.Ptr, "HRESULT")
		if Result != 0
			throw Error(Format("CoCreateGuid failed for the curl directory (HRESULT 0x{:08X}).",
				Result & 0xFFFFFFFF))
		Nonce := ""
		loop Guid.Size
			Nonce .= Format("{:02x}", NumGet(Guid, A_Index - 1, "UChar"))
		_LLM_Ollama_InstanceNonce := Nonce
		return Nonce
	} finally {
		Critical(PreviousCritical)
	}
}

_LLM_Ollama_BuildTempDir(RootDir, Pid, Nonce) {
	if Type(RootDir) != "String" or RootDir == ""
		throw ValueError("Curl temp root must be a non-empty string.")
	if !(Pid is Integer) or Pid <= 0
		throw ValueError("Curl temp owner PID must be positive.")
	if Type(Nonce) != "String" or !RegExMatch(Nonce, "i)^[0-9a-f]{32}$")
		throw ValueError("Curl temp instance nonce must contain 32 hexadecimal characters.")
	return RTrim(RootDir, "\/") . "\ergopti_llm_" . Pid . "_" . StrLower(Nonce)
}

; Per-instance hardened temp directory for the curl payload + stdout files. The
; payload carries the user's typed context (potential PII), so it must not land
; in the shared %TEMP% root where a sibling process / clipboard manager / sync
; agent can read it. PID plus a per-process GUID nonce prevents a restarted
; instance from adopting a crashed predecessor's directory after PID reuse.
_LLM_Ollama_TempDir() {
	dir := _LLM_Ollama_BuildTempDir(A_Temp,
		DllCall("GetCurrentProcessId"), _LLM_Ollama_InstanceNonceValue())
	if !FileExist(dir) {
		try DirCreate(dir)
		catch as Err
			throw Error("Could not create the private curl directory: " . Err.Message)
	}
	if !InStr(FileExist(dir), "D")
		throw Error("Private curl directory is unavailable.")
	return dir
}

; Wipes every owned Ollama and remote curl artifact older than 60 s. Runs on
; a throttled background timer (see _LLM_Ollama_ScheduleOrphanSweep), never on
; the synchronous dispatch path, so a previous AHK instance that crashed mid-stream
; (Power loss, hard kill, …) never leaks files indefinitely. The 60 s
; window is generous — typical predictions complete in 1-3 s and any
; legitimate in-flight stream on a fresh AHK instance is younger than that.
_LLM_Ollama_StreamCleanupOrphans(RootDir := "", CurrentDir := "") {
	now := A_Now
	if (RootDir = "")
		RootDir := A_Temp
	if CurrentDir != ""
		my_dir := CurrentDir
	else {
		try my_dir := _LLM_Ollama_TempDir()
		catch as Err {
			try LoggerWarn("LLM.ollama", "Orphan cleanup skipped: {1}", Err.Message)
			return
		}
	}
	; Legacy A_Temp-root files (older builds wrote artifacts straight into
	; %TEMP%). NON-recursive ("F") — never walk the whole %TEMP% subtree: it holds
	; 100k+ entries on a busy box and a recursive sweep took ~19 s per pass.
	; The family wildcard intentionally owns every sidecar extension (.json,
	; .conf, .out, .out.status and .out.exit), rather than maintaining an
	; incomplete extension list which silently leaks newly added receipts.
	loop files, RootDir . "\ergopti_ollama_*", "F"
		_LLM_Ollama_TryDeleteIfOld(A_LoopFilePath, A_LoopFileTimeModified, now)
	loop files, RootDir . "\ergopti_remote_*", "F"
		_LLM_Ollama_TryDeleteIfOld(A_LoopFilePath, A_LoopFileTimeModified, now)
	; Per-instance hardened dirs of prior instances. Scope the walk to our own
	; ergopti_llm_* dirs, one level deep ("D") — a bounded handful, not all of %TEMP%.
	; The current instance's own files are reaped by _LLM_Ollama_CleanupCurlFiles.
	loop files, RootDir . "\ergopti_llm_*", "D" {
		inst_dir := A_LoopFilePath
		if (inst_dir == my_dir)
			continue
		loop files, inst_dir . "\ergopti_ollama_*", "F"
			_LLM_Ollama_TryDeleteIfOld(A_LoopFilePath, A_LoopFileTimeModified, now)
		loop files, inst_dir . "\ergopti_remote_*", "F"
			_LLM_Ollama_TryDeleteIfOld(A_LoopFilePath, A_LoopFileTimeModified, now)
		; Reap the now-empty dir of a dead instance so PID dirs (160+ leaked) do not
		; pile up and slow every future sweep. DirDelete(recurse=false) only deletes
		; when empty, so a live sibling (it recreates the dir lazily) is never harmed.
		try DirDelete(inst_dir, false)
	}
}

; Schedules the orphan sweep OFF the synchronous dispatch path. A SetTimer callback
; runs only after the caller's (Critical) dispatch returns, so a slow filesystem can
; never freeze the keyboard mid-prediction. Throttled because orphans (from crashed
; PRIOR instances) are never urgent — the live instance reaps its own files inline.
_LLM_Ollama_ScheduleOrphanSweep() {
	global _LLM_Ollama_LastSweepTick, _LLM_OLLAMA_ORPHAN_SWEEP_MS
	now := A_TickCount
	; Wrap-safe delta: A_TickCount overflows at ~49.7 days.
	if (_LLM_Ollama_LastSweepTick != 0
			and ((now - _LLM_Ollama_LastSweepTick + 0x100000000) & 0xFFFFFFFF) < _LLM_OLLAMA_ORPHAN_SWEEP_MS)
		return
	_LLM_Ollama_LastSweepTick := now
	; -1 = fire once, as soon as the message pump is free (outside any Critical).
	SetTimer(_LLM_Ollama_StreamCleanupOrphans, -1)
}

_LLM_Ollama_TryDeleteIfOld(path, file_time, now) {
	try {
		age_s := DateDiff(now, file_time, "Seconds")
		if (age_s > 60)
			LLM_CurlCleanupPaths([path])
	} catch as Err {
		try LoggerWarn("LLM.ollama", "Could not inspect an old curl artifact: {1}.", Err.Message)
	}
}

; Tiny helper: wrap a path in double quotes for CMD. Not exported.
_Q(s) {
	return '"' . s . '"'
}
