; metrics/engine/keystats.ahk

; ==============================================================================
; MODULE: Keystats (AHK)
; DESCRIPTION:
; Windows port of the Hammerspoon keystats. Mirrors the on-disk format
; specified in ../KEYSTATS_SPEC.md byte-for-byte:
;
;   <config_dir>/metrics/by_device/<device_id>/device.json
;   <config_dir>/metrics/by_device/<device_id>/data.sql      (append-only SQL)
;   <config_dir>/metrics/by_device/<device_id>/today.log     (JSONL hot path)
;   <config_dir>/metrics/by_device/<device_id>/state.json    (small offset/counter file)
;
; FEATURES & RATIONALE:
; 1. SQLite-free hot path: this driver never opens db.sqlite. The launcher
;    (re)builds the cache from every device's data.sql on demand.
; 2. data.sql is the single source of truth on disk — Git-friendly,
;    sync-safe, identical to the Hammerspoon side so a Mac and a PC sharing
;    a cloud folder cumulate naturally.
; 3. Per-device subdirectory: each machine writes to its own folder (keyed
;    on a UUID derived from MachineGuid) so concurrent writers cannot
;    corrupt each other's files.
; 4. Crash-safe: today_log_offset is persisted in state.json on every
;    successful ingest tick. Replay is idempotent thanks to per-device
;    PRIMARY KEY (device_id, id) on every event table.
;
; SCOPE OF THIS PORT:
; The current iteration covers raw event persistence (typing, app_switch,
; window_switch, shortcut, hotstring, llm, system, session). The rich
; aggregation walker (n-grams, bursts, sessions, ergonomic streaks) is NOT
; yet ported; agg_* / ngram_* tables stay empty on Windows-only setups
; until the dedicated walker port lands. Mac users sharing a synced
; metrics folder cover this gap automatically: the HS walker on the Mac
; ingests the PC's data.sql via foreign-sync and populates the agg_*/
; ngram_* tables for every device's events.
;
; HOT PATH LATENCY (KL_AppendLog):
; Every cost on the keystroke flush path was scrutinised:
;   - Persistent FileObject handle for today.log (Section 3 KL_OpenTodayFh).
;     A FileAppend()-per-keystroke would re-open + close the file every
;     time, adding ~1 ms each on NTFS once an antivirus filter driver
;     hooks the path. Caching the handle drops that to a memcpy.
;   - Pre-encoded device_id SQL literal cached in Keystats._device_id_lit.
;     Every INSERT used to call KL_SqlStr() on the same UUID; we now read
;     a static string instead.
;   - No fh.Flush() per call — OS-level write buffering already provides
;     sub-frame durability, and the ingest tick Flush()es before reading.
;   - JSON encoder is iterative (single string accumulator) so a flush of
;     50 events stays under one allocation per character.
;   - The only AHK-level work on the per-keystroke append is: array push
;     into Keystats.buffer_events, two scalar increments. Real fsync
;     happens at most every 5 s in the ingest tick, never inline.
;
; PASSWORD FIELD FILTER:
; Marked TODO_UIA below. The proper Windows implementation uses UIA's
; IsPasswordPattern in combination with the focused control type and class
; name. See KEYSTATS_SPEC §6 — to be done in a dedicated session.
; ==============================================================================

#Requires Autohotkey v2.0+





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

#Include constants.ahk





; ===============================
; ===============================
; ======= 2/ Module State =======
; ===============================
; ===============================

class Keystats {
    static initialized      := false
	static lifecycle_generation := 0
    static device_id        := ""
    static device_obj       := Map()
    static metrics_dir      := ""
    static by_device_dir    := ""
    static device_json_path := ""
    static data_sql_path    := ""
    static today_log_path   := ""
    static gitignore_path   := ""
    static state_json_path  := ""

    ; Persisted state (state.json).
    static next_event_id    := 1
    static today_log_offset := 0
    static today_log_date   := ""
    static rollover_pending := 0
    static data_sql_receipt := 0
    ; The purge whose rows are still in this device's files, "" when none is
    ; (privacy/ledger_purge.ahk). state.json holds it.
    static ledger_purge := ""
    ; Ownership latch for the multi-batch midnight transaction. It prevents
    ; an ingest timer from starting a second rollover while the first one is
    ; still draining/rotating yesterday's durable JSONL file.
    static rollover_in_progress := false

    ; Per-flush typing buffer.
    static buffer_events    := []          ; Array of [char, delay_ms, meta_obj]
    static buffer_text      := ""
	; Only complete Unicode scalars may enter text/events and the UTF-8 codec.
	static scalar_fragment := false
	static scalar_history := false
	static scalar_epoch := 1
    static rich_chunks      := []
    static last_time        := 0
    static last_flush_time  := 0
	; A_TickCount of the open row's last keystroke (or of its opening when it
	; holds only pointer activity); 0 while no row is open. The flush tick
	; publishes the open row once it is idle for the shared row rule's cut.
	static row_activity_tick := 0
	; Timestamp of the open row's first keystroke, or of its opening when it
	; holds only pointer activity; "" while no row is open. It dates the row,
	; whenever it is written (the shared row rule).
	static row_opened_at := ""
	; Serialises detached typing snapshots without holding Critical across focus
	; classification or queue publication. A re-entrant fire must retry later;
	; otherwise two rejected snapshots can restore in reverse screen order.
	static _flush_in_progress := false
	; Lifecycle-rejected detached snapshots retain their reserved event ids here
	; instead of merging back into newer physical input. This preserves the true
	; prefix -> completion -> following-input order across Suspend/retry.
	static _retry_snapshots := []
    static session_app      := "Unknown"
    static session_title    := ""
    static session_layout   := ""
    static session_url      := ""
    static session_field_role := ""
    static session_clicks   := 0
    static session_scrolls  := 0
    static mouse_distance   := 0

    ; Synthetic keystroke tagging. When the script auto-types (hotstring
    ; expansion, LLM acceptance) the resulting keystrokes still flow through
    ; the InputHook. KL_MarkSynthetic flags the hook so it stamps s=1 and
    ; st=<source> into each captured keystroke's meta; the reader keeps that
    ; output out of the manual `chars` count and the walker attributes the
    ; n-gram source (esrc). Cleared shortly after the burst (KL_ClearSynthetic).
    static synth_active     := 0
    static synth_type       := "none"
    ; Exact owners preserve both nesting order and source attribution. A scalar
    ; depth cannot restore the outer source when an inner timer releases first.
    static synth_owners     := []
    ; True while ANY held level of the burst is expanding the user's own personal
    ; data (an IBAN, a card number, an SSN). The hook records a placeholder per
    ; character instead of the character itself — see KL_Hook_RecordedChar. It is
    ; a latch, not a per-level value: with two fires overlapping, the cheapest
    ; correct answer is the conservative one, because redacting a public
    ; character costs an n-gram and leaking a private one costs the secret. It
    ; is released with the LAST level (KL_ClearSynthetic), never before.
    static synth_private    := false
    ; Set to true by KL_Stop() before the final flush so the suspend guard in
    ; KL_AppendLog and KL_IngestOnce is bypassed during shutdown (quit-while-paused
    ; would otherwise silently discard the buffered metrics).
    static _shutting_down   := false

    ; Timers (lifecycle).
    static _ingest_timer    := unset
    static _midnight_timer  := unset
	static _initial_ingest_timer := unset
	; True while KL_Init published the ingest timers unarmed for a boot that arms
	; them at ready (KL_IngestStart).
	static _ingest_deferred := false

    ; In-RAM queue of entries awaiting ingest. Populated by KL_AppendLog
    ; alongside the JSONL today.log write, drained by KL_IngestOnce.
    ; This avoids the round-trip through KL_JsonDecode (COM ScriptControl
    ; is x86-only and silently returns empty Maps on 64-bit AHK) which
    ; would otherwise leave data.sql empty even when today.log fills.
    static _pending_entries := []
	; "<journal date>@<offset>" of the last pass that read today.log to its end,
	; "" when unknown: an idle tick then skips the file entirely.
	static _ingest_drained_mark := ""
	; A_TickCount of the last durable handoff or committed ingest; 0 before any.
	static _journal_handoff_tick := 0
	; Privacy-safe session counters exposed only through KL_HealthSnapshot().
	static health_events_session := 0
	static health_privacy_hits := 0

    ; ─── Hot-path latency caches ─────────────────────────────────────────
    ; Keeping today.log open across calls eliminates the open+close cost
    ; on every keystroke flush (NTFS + antivirus filter drivers turn that
    ; into milliseconds otherwise). The handle is reopened on day rollover.
    static _today_fh        := unset
    static _today_fh_date   := ""
    ; Pre-escaped device_id literal — avoids re-running KL_SqlStr on every
    ; INSERT (the device_id never changes during a process lifetime).
    static _device_id_lit   := ""
}

#Include system/health.ahk
#Include capture/collection.ahk



; ============================================
; ===== 2.1) Synthetic keystroke tagging =====
; ============================================

; Flag the hook so the keystrokes the script is about to auto-type (hotstring
; expansion, LLM acceptance) are stamped synthetic in their per-keystroke meta.
; `source` is "hotstring" or "llm". Always pair with a deferred KL_ClearSynthetic
; so the flag can never leak onto subsequent manual typing.
;
; `is_private` is what stops the driver from dictating the user's IBAN to its own
; keystats. The expansion is typed by us but OBSERVED by our InputHook like any
; other keystroke — that is the whole reason this function exists — so the
; per-character typing row carries the replacement verbatim unless the fire says
; otherwise. Linux takes the same argument through the same door
; (`append_synthetic_events(…, is_private)`).
; @param source {String} "hotstring", "llm" or "case-transform".
; @param is_private {Boolean} True when the burst about to be typed is the user's
;     personal data.
KL_MarkSynthetic(source, is_private := false) {
    Owner := Map("source", source, "private", is_private ? true : false)
    local _c := Critical("On")
    try {
        if IsSet(KL_Roi_DiscardWord)
            KL_Roi_DiscardWord()
        Keystats.scalar_fragment := false
        Keystats.scalar_epoch += 1
        Keystats.synth_owners.Push(Owner)
        Keystats.synth_active := Keystats.synth_owners.Length
        Keystats.synth_type := source
        if is_private
            Keystats.synth_private := true
    } finally {
        Critical(_c)
    }
    return Owner
}

; Clear the synthetic flag once the auto-typed burst has been captured. Takes a
; variadic param so it can be passed directly as a SetTimer callback.
KL_ClearSynthetic(Owner, *) {
    local _c := Critical("On")
    try {
        OwnerIndex := 0
        if Owner is Map {
            for Index, Candidate in Keystats.synth_owners {
                if ObjPtr(Candidate) == ObjPtr(Owner) {
                    OwnerIndex := Index
                    break
                }
            }
        }
        if !OwnerIndex
            return false
        Keystats.scalar_fragment := false
        Keystats.scalar_epoch += 1
        Keystats.synth_owners.RemoveAt(OwnerIndex)
        Keystats.synth_active := Keystats.synth_owners.Length
        ; Only reset the type label once every held level is released. The
        ; privacy latch is released on the same condition and never earlier: an
        ; outer public fire finishing first must not un-redact the inner private
        ; one that is still typing.
        if Keystats.synth_active {
            Keystats.synth_type := Keystats.synth_owners[-1]["source"]
        } else {
            Keystats.synth_type := "none"
            Keystats.synth_private := false
        }
        return true
    } finally {
        Critical(_c)
    }
}





; =====================================
; =====================================
; ======= 3/ Filesystem Helpers =======
; =====================================
; =====================================

KL_MkdirP(path) {
    ; AHK DirCreate is mkdir -p equivalent — no-op if directory exists.
    try DirCreate(path)
}

; Delete scratch files left next to ``path`` by a previous run that was killed
; between FileAppend and the rename. The old fixed ``.tmp`` name self-cleaned
; because every write reused it; per-invocation names do not, so debris is
; reaped here instead. Only files older than ``MaxAgeMs`` are touched, which
; makes it safe against a concurrent live writer — its scratch file is
; milliseconds old. Best-effort throughout: this runs on the save path, and a
; failure to tidy up must never take the save down with it.
; @param path {String} Final destination path whose siblings are scanned.
; @param MaxAgeMs {Integer} Minimum age, in ms, before a scratch file is reaped.
_KL_ReapStaleTemps(path, MaxAgeMs) {
    SplitPath(path, &Name, &Dir)
    if (Dir = "" or Name = "")
        return
    try {
        Loop Files, Dir . "\" . Name . ".*.tmp" {
            if (DateDiff(A_Now, A_LoopFileTimeModified, "Seconds") * 1000 >= MaxAgeMs)
                && FSAtomicTempOwnerIsGone(A_LoopFileName, Name)
                try FileDelete(A_LoopFileFullPath)
        }
    }
}

KL_WriteAtomic(path, content) {
    ; Write via .tmp + atomic rename so a crash mid-write cannot corrupt the
    ; final file. The previous implementation did FileDelete(path) + FileMove
    ; which left a window where ``path`` did not exist; an antivirus scanner
    ; or file indexer holding a transient handle on the freshly-deleted name
    ; would then make FileMove fail with "Failed", taking the whole timer
    ; tick down with it.
    ;
    ; MoveFileExW with MOVEFILE_REPLACE_EXISTING (1) | MOVEFILE_WRITE_THROUGH
    ; (8) is the documented atomic-rename primitive on NTFS — kernel-level
    ; rename that swaps the directory entry without an unlink-then-create
    ; window. We retry once on transient failure (AV briefly holds the file)
    ; before bubbling up; that is enough in practice to absorb scanner
    ; flakiness without masking real I/O errors.
    ; The scratch name must be unique per invocation. It used to be a fixed
    ; ``path . ".tmp"``, which made it a shared resource between every writer
    ; of the same target — and there are several, on threads that interrupt one
    ; another. KL_SaveState is reached from the ingest timer, from
    ; KL_DayRollover and from KL_Stop (OnExit, which pre-empts a running timer),
    ; and the ``Sleep(TimingsGet("keystats", "stop_poll_ms"))`` retry below is a yield point that hands control to
    ; exactly those threads. The losing interleaving is:
    ;
    ;   A: FileAppend(tmp) → MoveFileExW fails (AV lock) → Sleep 50 …yields…
    ;   B: FileDelete(tmp) → FileAppend(tmp) → MoveFileExW succeeds, tmp gone
    ;   A: wakes, retries MoveFileExW on a tmp that no longer exists → ERROR 2
    ;
    ; which is exactly what the field logs show: ERROR_FILE_NOT_FOUND (2) and
    ; ERROR_SHARING_VIOLATION (32) from KL_SaveState, only on days with many
    ; restarts. Worse than the noise, A and B could both hold the same tmp open
    ; and interleave their FileAppend, renaming spliced JSON onto state.json.
    ; A per-invocation name removes the shared resource outright.
    static MOVEFILE_REPLACE_EXISTING := 0x1
    static MOVEFILE_WRITE_THROUGH    := 0x8
    static FLAGS := MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH
    ; Age delays orphan cleanup; the producer-window check protects slow writes.
    static WriteSeq := 0

    WriteSeq += 1
    ; A_ScriptHwnd keeps the name unique across processes too: #SingleInstance
    ; Force replaces an instance only at the END of the successor's load, so two
    ; drivers can briefly be alive and writing the same metrics directory. It is
    ; a built-in rather than a GetCurrentProcessId DllCall on purpose — the
    ; OS-call purity ratchet (tests/meta/suite/test_ahk_os_purity_ratchet.ahk) counts
    ; direct OS calls outside adapters/, and this needs none.
    tmp := path . "." . A_ScriptHwnd . "-" . WriteSeq . ".tmp"
    ; Debris comes only from a run killed mid-write, so one sweep per target and
    ; process finds all of it. Sweeping on every save listed the folder each
    ; ingest commit: a server round trip on a network configuration folder.
    static Reaped := Map()
    if !Reaped.Has(path) {
        Reaped[path] := true
        _KL_ReapStaleTemps(path, StaleTempAgeMs())
    }
    ; A rename only makes the stage atomic; it cannot tell whether an out-of-
    ; space write produced every byte. Publish only a flushed, byte-exact stage
    ; so state.json/device.json can never be atomically replaced with valid-
    ; prefix JSON after a short write.
    if !FSWriteDurable(tmp, content)
        throw Error("Atomic state stage write was incomplete.")
    if !FSUtf8ExactMatches(tmp, content) {
        try FileDelete(tmp)
        throw Error("Atomic state stage bytes did not verify.")
    }

    if !DllCall("Kernel32\MoveFileExW", "Str", tmp, "Str", path,
            "UInt", FLAGS, "Int") {
        ; Retry once after a brief pause to ride out a transient AV / indexer
        ; lock on ``path``. Sleep on the timer thread is acceptable here —
        ; SaveState already runs off the hot keyboard path.
        Sleep(TimingsGet("keystats", "state_rename_retry_ms"))
        if !DllCall("Kernel32\MoveFileExW", "Str", tmp, "Str", path,
                "UInt", FLAGS, "Int") {
            err := A_LastError
            try FileDelete(tmp)
            throw OSError(err, A_ThisFunc,
                "MoveFileExW failed for '" . path . "'.")
        }
    }
}

KL_AppendLine(path, line) {
    ; Append a single JSONL line with explicit newline. UTF-8 always.
    ; Slow fallback path — AppendLog uses the cached file handle instead.
    FileAppend(line . "`n", path, "UTF-8")
}

#Include journal/io.ahk


#Include journal/ledger_version.ahk
#Include journal/sql_append.ahk






; ==================================
; ==================================
; ======= 4/ Path Resolution =======
; ==================================
; ==================================

KL_ResolveTmpdir() {
    tmp := EnvGet("TMP")
    if (tmp = "")
        tmp := EnvGet("TEMP")
    if (tmp = "")
        tmp := A_Temp
    return RTrim(tmp, "\/") . "\"
}

KL_ResolvePaths(metrics_dir, device_id) {
    md := metrics_dir
    if !RegExMatch(md, "[\\/]$")
        md .= "\"
    by_dev := md . "by_device\" . device_id . "\"

    Keystats.metrics_dir      := md
    Keystats.by_device_dir    := by_dev
    Keystats.device_json_path := by_dev . "device.json"
    Keystats.data_sql_path    := by_dev . "data.sql"
    Keystats.today_log_path   := by_dev . "today.log"
    Keystats.state_json_path  := by_dev . "state.json"
    Keystats.gitignore_path   := md   . ".gitignore"
}

KL_EnsureGitignore() {
    if FileExist(Keystats.gitignore_path)
        return
    body := "# Local hot-path log — never commit, never sync.`n"
         .  "# One writer per device; another machine appending here would`n"
         .  "# corrupt the file. Ingested into data.sql by the keystats.`n"
         .  "today.log`n"
    FileAppend(body, Keystats.gitignore_path, "UTF-8")
}





#Include capture/device.ahk





; ====================================
; ====================================
; ======= 6/ State persistence =======
; ====================================
; ====================================





; =========================================
; ===== 6.1) Event-id collision guard =====
; =========================================
; A Reload mid-burst can lose the final flush window, leaving the persisted
; next_event_id in state.json LAGGING the true max id already written to
; data.sql. On the next launch KL_AllocEventId would then re-mint ids that
; already exist, and the schema's `INSERT OR IGNORE INTO events_* (device_id,
; id, ...)` SILENTLY DROPS the colliding rows — permanent, invisible data
; loss. The defence does not trust state.json alone: at startup it scans the
; existing data.sql and the uncommitted today.log tail for the highest id
; already published for THIS device, then starts after it. Parsing and resolve
; helpers remain pure so the recovery arithmetic stays unit-testable.

#Include journal/event_id.ahk





#Include json.ahk

#Include journal/journal.ahk
#Include system/shutdown.ahk





; ========================================
; ========================================
; ======= 8/ Hot path — append_log =======
; ========================================
; ========================================

KL_AppendLog(entry, &RejectedBySuspend := false, PublishGuard := unset,
	PublishCommit := unset, FrozenClose := unset, PublishRefuse := unset) {
	RejectedBySuspend := false
    ; Hot path. Optimisations applied (see Section 2 latency caches):
    ;  - persistent FileObject handle: avoids open/close ≈ 0.5-2 ms each
    ;    that NTFS + AV filter drivers tax on every keystroke flush;
    ;  - direct fh.Write() instead of FileAppend(): bypasses the PATH
    ;    re-resolution and locale-encoding negotiation that FileAppend
    ;    redoes on every call;
    ;  - no FormatTime when timestamp is already set by the caller.
    if !Keystats.initialized
        return false
    if !(entry is Map) || !entry.Has("type")
        return false
    ; Pause must silence everything. Native Suspend only disarms hotkeys/hotstrings,
    ; but the keystats feeds on an InputHook + ~10 SetTimer / OnClipboardChange
    ; sources that bypass it. KL_AppendLog is the single chokepoint every telemetry
    ; source funnels through, so one guard here silences ALL keystroke / sensor /
    ; clipboard capture while the driver is paused (nothing reaches today.log or the
    ; _pending_entries data.sql queue). system_event lifecycle markers (e.g. the
    ; "paused" marker itself) are exempt so the pause transition stays diagnosable.
    ; See project_suspend_pause_invariant.
	if (A_IsSuspended && entry["type"] != "system_event" && !Keystats._shutting_down) {
		; Callers that detached mutable state need to distinguish a lifecycle
		; refusal (safe to retry) from a privacy/validation drop (must never be
		; replayed in a later foreground context).
		RejectedBySuspend := true
		return false
	}
	; A stopped focus invalidator cannot classify new telemetry. Only an exact,
	; content-free closing row can carry its previously accepted interval instead.
	FrozenClosing := IsSet(FrozenClose)
	if FrozenClosing && !_KL_IsFrozenSessionClose(entry, FrozenClose, PublishCommit?)
		return false
    ; Privacy filters — drop anything captured while the focused window is
    ; on the user's exclusion list, in private browsing, or in a system-
    ; auth dialog. The check is cached for ~250 ms so the per-keystroke
    ; cost is negligible. Wrapped in try so an unloaded module degrades
    ; gracefully (filters stay off rather than crashing the hot path).
    ; A shutdown drain closes intervals the live check already admitted; the
    ; window focused while the driver exits (often none, during a reload) says
    ; nothing about them. Their payload still names the window it measured, so
    ; the payload check below keeps judging them. Rows with typed content keep
    ; the live check: the password classifier stays up for the final flush.
    static ShutdownClosingTypes := Map("app_switch", true, "window_switch", true, "roi_snapshot", true)
    filtered := false
    try {
        ; A purge names no window, and the one in front does not decide it.
        Purge := entry["type"] = "system_event" && entry.Has("utc") && entry["action"] == KLMaintenance.TOMBSTONE_ACTION
        if !FrozenClosing && !Purge && !(Keystats._shutting_down && ShutdownClosingTypes.Has(entry["type"]))
            filtered := MF_ShouldFilter()
    } catch {
        ; Module not loaded or error — fail closed (treat as filtered) so sensitive
        ; data is never logged when the privacy module is unavailable.
        filtered := true
        try LoggerWarn("Keystats", "MF_ShouldFilter unavailable — defaulting to filtered.")
    }
    if filtered {
		RefusalCritical := Critical("On")
		try {
			KL_RecordPrivacyHit()
			if IsSet(PublishRefuse)
				PublishRefuse.Call()
		} finally Critical(RefusalCritical)
		if Keystats._shutting_down
			try LoggerWarn("Keystats", Format("Shutdown event '{1}' refused by the current privacy predicate.", entry["type"]))
        return false
	}
    ; MF_ShouldFilter() above evaluated MetricsFocusCache, which MF_RefreshFocus
    ; repoints within MF_FOCUS_TTL_MS (50 ms). The PAYLOAD, however, describes
    ; whatever window its producer saw, and every producer lags that cache:
    ; app_switch / window_switch carry the OUTGOING prev_app / prev_title by
    ; design, while every other type carries Keystats.session_app /
    ; session_title, which only KL_Hook_RefreshContext writes and only under its
    ; own 1000 ms TTL on a 250 ms timer. So for up to ~1.25 s after switching
    ; away from an excluded or private-browsing window the live check passed
    ; while the row still stamped that window's process name and verbatim title
    ; — precisely the identifiers the filter exists to suppress. Scoping the
    ; re-check to the two switch types (F9) left the typing / shortcut /
    ; hotstring / mouse / ergo siblings leaking the same stale pair, so it now
    ; runs for every entry against whatever context that entry actually carries:
    ; the verdict and the payload can no longer describe two different windows.
    ctx_app   := ""
    ctx_title := ""
    if (entry["type"] = "app_switch") {
        ctx_app := entry.Has("prev_app") ? entry["prev_app"] : ""
    } else if (entry["type"] = "window_switch") {
        ctx_app   := entry.Has("app") ? entry["app"] : ""
        ctx_title := entry.Has("prev_title") ? entry["prev_title"] : ""
    } else {
        ctx_app   := entry.Has("app") ? entry["app"] : ""
        ctx_title := entry.Has("title") ? entry["title"] : ""
    }
    if (ctx_app != "" || ctx_title != "") {
        outgoing_filtered := false
        try {
            outgoing_filtered := MF_ShouldFilterFor(ctx_app, ctx_title)
        } catch {
            ; Module not loaded or error — fail closed, same contract as the
            ; live-focus check above.
            outgoing_filtered := true
            try LoggerWarn("Keystats", "MF_ShouldFilterFor unavailable — defaulting to filtered.")
        }
        if outgoing_filtered {
			RefusalCritical := Critical("On")
			try {
				KL_RecordPrivacyHit()
				if IsSet(PublishRefuse)
					PublishRefuse.Call()
			} finally Critical(RefusalCritical)
            return false
		}
    }
	if !entry.Has("timestamp")
		entry["timestamp"] := KL_NowTimestamp()
	; Queue the live Map for the ingest tick — no JSON round-trip needed
	; for entries originating in this process. The JSON stringification and disk
	; append are deferred to KL_IngestOnce so we never block the keystroke thread.
	; Privacy checks and timestamp formatting above can yield. Pair the final
	; lifecycle recheck with the shared-queue mutation so Suspend cannot land in
	; the one-statement gap and publish a row after the pause boundary.
	AppendCritical := Critical("On")
	try {
		if (A_IsSuspended && entry["type"] != "system_event" && !Keystats._shutting_down) {
			RejectedBySuspend := true
			return false
		}
		; Async producers may do privacy/context preparation above, then discover
		; that their immutable UI owner was replaced. Recheck at the exact queue
		; mutation; the optional commit is memory-only and shares that transaction.
		if IsSet(PublishGuard) && !PublishGuard.Call() {
			; Preserve the historical output name for callers: native pause and
			; owner revocation are retryable lifecycle refusals. Privacy and
			; validation drops above leave it false and must never be replayed.
			RejectedBySuspend := true
			return false
		}
		; A supplied guard may synchronously reenter, replace an owner, or alter
		; the row. Check its immutable preimage after that call, before allocating.
		if FrozenClosing && !_KL_IsFrozenSessionClose(entry, FrozenClose, PublishCommit?)
			return false
		KL_AssignStableEventId(entry)
		if FrozenClosing && !_KL_IsFrozenSessionClose(entry, FrozenClose, PublishCommit?, true)
			return false
		Keystats._pending_entries.Push(entry)
		Keystats.health_events_session += 1
		if IsSet(PublishCommit)
			PublishCommit.Call()
	} finally {
		Critical(AppendCritical)
	}
	return true
}





; ========================================
; ========================================
; ======= 9/ flush_buffer (typing) =======
; ========================================
; ========================================

; Queue a detached typing snapshot when its lifecycle owner was invalidated.
; It must stay separate from newer live input: merging would replay characters
; typed after an accepted completion under the older snapshot's reserved id.
_KL_RestoreBufferSnapshot(Snapshot, AttemptFlushTick, PreviousFlushTime := unset) {
    PreviousCritical := Critical("On")
    try {
		InsertAt := Keystats._retry_snapshots.Length + 1
		for Index, Queued in Keystats._retry_snapshots {
			if (Queued.EventId > Snapshot.EventId) {
				InsertAt := Index
				break
			}
		}
		Keystats._retry_snapshots.InsertAt(InsertAt, Snapshot)
		if (Keystats.last_flush_time == AttemptFlushTick)
			Keystats.last_flush_time := IsSet(PreviousFlushTime) ? PreviousFlushTime : Snapshot.LastFlushTime
    } finally {
        Critical(PreviousCritical)
    }
}

#Include %A_LineFile%\..\journal\buffer_snapshot.ahk

; ClosedOnly publishes the rows the shared row rule already closed and leaves
; the open row in place: the flush tick's mode until that row is idle.
; Dropped says that a false return left nothing to retry: the privacy filter refused
; the snapshot, which is gone.
KL_FlushBuffer(PublishGuard := unset, &DeferredByActiveFlush := false, ClosedOnly := false,
		&Dropped := false) {
	DeferredByActiveFlush := false
	Dropped := false
	if !Keystats.initialized
		return false

	; Claim one detached-snapshot owner in the same short transaction as the
	; generation check and reference swap. The expensive classification below is
	; deliberately outside Critical, but a sibling flush then leaves the live
	; buffer untouched and tells its fire-log owner to retry.
	previous_critical := Critical("On")
	try {
		if IsSet(PublishGuard) && !PublishGuard.Call()
			return false
		if Keystats._flush_in_progress {
			DeferredByActiveFlush := true
			return false
		}
		PreviousFlushTime := Keystats.last_flush_time
		RetryingSnapshot := Keystats._retry_snapshots.Length > 0
		if RetryingSnapshot {
			Snapshot := Keystats._retry_snapshots.RemoveAt(1)
			AttemptFlushTick := A_TickCount
			Keystats._flush_in_progress := true
		} else {
		if ClosedOnly
			return true
		if (Keystats.buffer_events.Length = 0
			&& Keystats.session_clicks = 0
			&& Keystats.session_scrolls = 0 && Keystats.mouse_distance = 0)
			return true

		Keystats._flush_in_progress := true
		AttemptFlushTick := A_TickCount
		Snapshot := _KL_DetachBufferSnapshot()
		}
		Keystats.last_flush_time := AttemptFlushTick
	} finally {
		Critical(previous_critical)
	}

	Published := false
	try {
		Published := _KL_PublishBufferSnapshot(
			Snapshot, AttemptFlushTick, PublishGuard?, PreviousFlushTime, &Dropped)
	} finally {
		ReleaseCritical := Critical("On")
		try Keystats._flush_in_progress := false
		finally Critical(ReleaseCritical)
	}
	; A successful retry precedes the live buffer in screen order. Drain the
	; latter now so a caller asking for a flush (notably output preparation and
	; shutdown) still gets the historical all-buffer contract.
	if (Published && RetryingSnapshot)
		return KL_FlushBuffer(PublishGuard?, , ClosedOnly, &Dropped)
	return Published
}

; Builds and publishes one already-detached typing snapshot. The lifecycle
; owner is checked after classification and immediately before publication; a
; rejected owner restores the snapshot while the outer serialisation latch is
; still held.
_KL_PublishBufferSnapshot(Snapshot, AttemptFlushTick, PublishGuard := unset, PreviousFlushTime := unset,
		&Dropped := false) {
	Dropped := false
	if (Snapshot.Events.Length = 0 && Snapshot.Clicks = 0 && Snapshot.Scrolls = 0 && Snapshot.Distance = 0)
		return true
	total_time_ms := 0
	total_chars := 0
	for _, ev in Snapshot.Events {
		meta := ev[3]
		if !(meta is Map) || !meta.Has("s") || !meta["s"] {
			d := ev[2]
			if (d > KeystatsConst.WPM_MAX_DELAY_MS)
				d := KeystatsConst.WPM_MAX_DELAY_MS
			total_time_ms += d
			total_chars += 1
		}
	}
	wpm := KL_Wpm(total_chars, total_time_ms)
	app_cat := "unknown"
	try app_cat := KL_AppCat_Get(Snapshot.App)
	entry := Map(
		"_event_id", Snapshot.EventId,
		"type", "typing",
		"timestamp", Snapshot.OpenedAt,
		"text", Snapshot.Text,
		"rich_text", "",
		"app", Snapshot.App,
		"app_category", app_cat,
		"title", Snapshot.Title,
		"url", Snapshot.Url,
		"field_role", Snapshot.FieldRole,
		"layout", Snapshot.Layout,
		"is_fullscreen", 0,
		"in_meeting", 0,
		"mouse_clicks", Snapshot.Clicks,
		"mouse_scrolls", Snapshot.Scrolls,
		"mouse_distance_px", Snapshot.Distance,
		"pause_before_ms", Snapshot.Pause,
		"wpm", Round(wpm, 1),
		"events", Snapshot.Events
	)
	if IsSet(PublishGuard) && !PublishGuard.Call() {
		_KL_RestoreBufferSnapshot(Snapshot, AttemptFlushTick, PreviousFlushTime?)
		return false
	}
	Accepted := KL_AppendLog(entry, &RejectedBySuspend, PublishGuard?)
	; Only an explicit lifecycle refusal restores the buffer. A false return can
	; also mean a privacy/validation drop; replaying that text after resume under a
	; different foreground window would defeat the filter that rejected it.
	if RejectedBySuspend {
		_KL_RestoreBufferSnapshot(Snapshot, AttemptFlushTick, PreviousFlushTime?)
		return false
	}
	Dropped := !Accepted
	return Accepted
}





; ===================================================
; ===================================================
; ======= 10/ Public log_* event entry points =======
; ===================================================
; ===================================================

KL_LogAppSwitch(prev_app, next_app, duration_ms := 0, prev_title := "",
	PublishGuard := unset, PublishCommit := unset, PublishRefuse := unset, &RejectedBySuspend := false, AppendFn := unset,
	Timestamp := "") {
	RejectedBySuspend := false
    ; The outgoing title classifies private browsing without persisting that
    ; title in an app-switch record. Live focus already names the destination.
    Filtered := true
    try Filtered := MF_ShouldFilterFor(prev_app, prev_title)
    catch as Err
        try LoggerWarn("Keystats", "Outgoing app-switch privacy could not be classified: {1}.", Err.Message)
    if Filtered {
		RefusalCritical := Critical("On")
		try {
			KL_RecordPrivacyHit()
			if IsSet(PublishRefuse)
				PublishRefuse.Call()
		} finally Critical(RefusalCritical)
        return false
    }
    Writer := IsSet(AppendFn) ? AppendFn : KL_AppendLog
    Entry := Map(
        "type",        "app_switch",
        "prev_app",    prev_app,
        "next_app",    next_app,
        "duration_ms", duration_ms
    )
    ; A calendar closure stamps the closed day; every other row is stamped now.
    if Timestamp != ""
        Entry["timestamp"] := Timestamp
    return Writer.Call(Entry, &RejectedBySuspend, PublishGuard?, PublishCommit?, , PublishRefuse?)
}

KL_LogWindowSwitch(app_name, prev_title, next_title, duration_ms := 0,
	PublishGuard := unset, PublishCommit := unset, PublishRefuse := unset, &RejectedBySuspend := false, AppendFn := unset,
	Timestamp := "") {
	RejectedBySuspend := false
    Writer := IsSet(AppendFn) ? AppendFn : KL_AppendLog
    Entry := Map(
        "type",        "window_switch",
        "app",         app_name,
        "prev_title",  prev_title,
        "next_title",  next_title,
        "duration_ms", duration_ms
    )
    if Timestamp != ""
        Entry["timestamp"] := Timestamp
    return Writer.Call(Entry, &RejectedBySuspend, PublishGuard?, PublishCommit?, , PublishRefuse?)
}


KL_LogSystemEvent(action, metadata := unset) {
    e := Map("type", "system_event", "action", action)
    if IsSet(metadata) && (metadata is Map) {
        for k, v in metadata
            e[k] := v
    }
    KL_AppendLog(e)
}

; KL_LogHotstring — the FIRED-hotstring row — lives in
; metrics/engine/journal/hotstring_log.ahk. It was split out so the
; headless test suite can drive it against a recording KL_AppendLog: it is the
; one row that can carry the user's personal data, and this file installs OS
; hooks at load, so nothing here is includable from a test.

; Logs that a hotstring tooltip was shown to the user. Mirrors HS init.lua:1196.
; The call site (prefix watcher) drives suggested/dismissed pairing — there
; is at most one suggestion live at any time per device.
KL_LogHotstringSuggested(trigger, replacement, h_type := "unknown", app_name := "") {
    if !Keystats.initialized
        return
    app := (app_name != "") ? app_name : Keystats.session_app
    KL_AppendLog(Map(
        "type",        "hotstring_suggested",
        "app",         app,
        "trigger",     trigger,
        "replacement", replacement,
        "h_type",      KL_HotstringFamily(h_type)
    ))
}

; Token-aware sibling for a tooltip post-present callback. All privacy/context
; work in KL_AppendLog stays outside Critical; only the final owner guard,
; in-memory queue push and state commit are atomic.
KL_LogHotstringSuggestedGuarded(trigger, replacement, h_type, PublishGuard,
	PublishCommit, app_name := "") {
    if !Keystats.initialized
        return false
    app := (app_name != "") ? app_name : Keystats.session_app
    RejectedBySuspend := false
    return KL_AppendLog(Map(
        "type",        "hotstring_suggested",
        "app",         app,
        "trigger",     trigger,
        "replacement", replacement,
        "h_type",      KL_HotstringFamily(h_type)
    ), &RejectedBySuspend, PublishGuard, PublishCommit)
}

; Logs that a previously-suggested hotstring tooltip was dismissed without
; firing. Mirrors HS init.lua:1214.
KL_LogHotstringDismissed(trigger, replacement, h_type := "unknown", app_name := "") {
    if !Keystats.initialized
        return
    app := (app_name != "") ? app_name : Keystats.session_app
    KL_AppendLog(Map(
        "type",        "hotstring_dismissed",
        "app",         app,
        "trigger",     trigger,
        "replacement", replacement,
        "h_type",      KL_HotstringFamily(h_type)
    ))
}

KL_LogLlm(kind, payload) {
    e := Map("type", "llm_" . kind)
    if (payload is Map) {
        for k, v in payload
            e[k] := v
    }
    KL_AppendLog(e)
}

/**
 * Logs a FAILED LLM prediction attempt — same envelope as KL_LogLlm but the
 * predictions array is empty and ``failure_reason`` captures what went
 * wrong. Without this event a tail of the log shows only successes and
 * "are predictions silently dropping?" becomes impossible to answer.
 *
 * Mirrors keystats.log_llm_failed on the HS side (modules/keystats/init.lua).
 *
 * @param {Map} payload - Fields: app, context, backend, model, system_prompt,
 *     user_prompt, failure_reason, elapsed_ms.
 */
KL_LogLlmFailed(payload) {
    e := Map("type", "llm_generation_failed", "predictions", [])
    if (payload is Map) {
        for k, v in payload
            e[k] := v
    }
    KL_AppendLog(e)
}

; ─── Acceptance-rate events ─────────────────────────────────────────────
; Three matched events that let a tail of the log compute "what fraction
; of suggestions did the user accept?". Mirrors keystats.log_llm_suggested
; / log_llm_dismissed / log_llm_accepted on the HS side.

KL_LogLlmSuggested(app_name, count) {
    KL_AppendLog(Map(
        "type", "llm_suggested",
        "app",  app_name,
        "count", count
    ))
}

KL_LogLlmDismissed(app_name, all_predictions) {
    KL_AppendLog(Map(
        "type", "llm_dismissed",
        "app",  app_name,
        "all_predictions", all_predictions
    ))
}

KL_LogLlmAccepted(prediction_text, app_name, all_predictions, chosen_index) {
    KL_AppendLog(Map(
        "type", "llm_accepted",
        "app",  app_name,
        "prediction", prediction_text,
        "all_predictions", all_predictions,
        "chosen_index", chosen_index,
        ; ``net_saved_chars`` matches the HS field — same accounting,
        ; AHK side doesn't track backspaces, so ``deletes`` is 0 by
        ; construction here.
        "net_saved_chars", StrLen(prediction_text)
    ))
}

#Include journal/llm_journal.ahk

#Include system/session_events.ahk





#Include privacy/vault.ahk
#Include privacy/text_cipher.ahk
#Include privacy/text_migration_sql.ahk
#Include privacy/text_migration_check.ahk
#Include privacy/text_migration.ahk
#Include privacy/vault_keeper.ahk
#Include ../adapters/transfer_files.ahk
#Include transfer/transfer.ahk
#Include ../../settings/engine/backup/backup_file.ahk
#Include ../../settings/engine/backup/backup_job.ahk
#Include transfer/backup.ahk
#Include journal/sql.ahk





; ===============================
; ===============================
; ======= 12/ Ingest Tick =======
; ===============================
; ===============================

#Include journal/ingest.ahk

#Include journal/rollover.ahk
#Include journal/next_driver.ahk

KL_MidnightCheck() {
    global _ConfigDir
    if A_IsSuspended
        return
    if (Keystats.today_log_date != "" && Keystats.today_log_date != KL_Today()) {
        ; Rows are bucketed by their timestamp date: close the closed day's share
        ; of the open foreground interval before the rollover drains its journal.
        KL_Hook_SplitContextAtMidnight(Keystats.today_log_date)
        KL_DayRollover()
    }
    KL_VaultKeeper_Tick()
    KL_Backup_Daily(KL_MetricsDirFor(_ConfigDir), _ConfigDir)
}





#Include capture/password.ahk





; ======================================
; ======================================
; ======= 14/ Bootstrap data.sql =======
; ======================================
; ======================================

; The ledger ready for its first or next batch. Its heading is written whole or not at all,
; and a part of one, left by a first start that was cut, is written again: a batch after half
; a statement would make the whole history unreadable.
KL_BootstrapDataSql() {
    header := "-- ergopti metrics — device " . Keystats.device_id
        .  " — schema_version " . LEDGER_VERSION . "`n"
        .  "-- This file is APPEND-ONLY. Do not edit by hand.`n"
        .  "-- The launcher rebuilds db.sqlite from this file on demand.`n"
        .  "PRAGMA foreign_keys = OFF;`n"
    if FileExist(Keystats.data_sql_path) {
        ; Only a file shorter than the heading is read: a history can be very large.
        Written := FSSize(Keystats.data_sql_path) < StrPut(Chr(0xFEFF) . header, "UTF-8") ? FSRead(Keystats.data_sql_path) : 0
        if !(Written is String) || Written == header || !(Written == SubStr(header, 1, StrLen(Written)))
            return KL_AdmitExistingDataSql()
    }
    try KL_WriteAtomic(Keystats.data_sql_path, header)
    catch as err {
        try LoggerError("Keystats", "Could not create data.sql: {1}", err.Message)
        return false
    }

    ; A brand-new ledger contains no legacy/mixed rows: every later local row is
    ; emitted under the cipher posture already in force. Commit that trustworthy
    ; O(1) fact now so the deferred boot sync never proof-scans an empty ledger.
    return KL_Mig_RecordNewLedgerPosture()
}





; =============================
; =============================
; ======= 15/ Lifecycle =======
; =============================
; =============================

; @param metrics_dir {String} The metrics folder.
; @param DeferIngest {Boolean} True for the driver boot: the ingest timers are
;   published unarmed and KL_IngestStart arms them once the driver is ready.
;   Armed here, the first ingest replayed the journal into data.sql 250 ms
;   later, in the middle of the boot, and held its thread on that durable append
;   for up to 450 ms (field log, 3 December 2026).
KL_Init(metrics_dir, DeferIngest := false) {
    if Keystats.initialized
		return true

    KL_MkdirP(metrics_dir)

    obj := KL_ResolveDevice(metrics_dir)
    Keystats.device_obj := obj
    Keystats.device_id  := obj["device_id"]

    Keystats._device_id_lit := KL_SqlStr(Keystats.device_id)
    KL_ResolvePaths(metrics_dir, Keystats.device_id)
    KL_MkdirP(Keystats.by_device_dir)
    KL_MkdirP(KL_ResolveTmpdir() . "ergopti_metrics\" . Keystats.device_id)
    _KL_Clean("the journal state", KL_ForgetTypedState.Bind(Keystats.state_json_path))
    _KL_CleanLeft(metrics_dir)
    KL_EnsureGitignore()
    KL_WriteDeviceJson(obj)
    ; The metrics vault's file sits at the folder's root, shared by every
    ; device that syncs it; this device's key and its copy of that file stay in
    ; the local app folder. Its paths outlive a metrics generation, as the
    ; category store does; the file is read again, since a sync may have changed it.
    if !KL_Vault_IsInitialized()
        KL_Vault_Init(metrics_dir, AppFoldersRoot())
    KL_Vault_Load()
    state_loaded := KL_LoadState()
	; A prepared rotation must finish before an old offset is read against the
	; deleted journal. Admission also keeps new producers behind this recovery.
	if _KL_RolloverPending() {
		RecoveryScope := _KL_JournalEnter()
		if !IsObject(RecoveryScope) {
			try LoggerError("Keystats", "Initialization refused: pending journal rotation could not finish.")
			return false
		}
		_KL_JournalLeave(RecoveryScope)
	}
	KL_EndTornRecord(Keystats.today_log_path)

    ; Harden next_event_id against id reuse: never trust state.json alone. A
    ; Reload mid-burst can leave the persisted counter lagging the true max id
    ; already in data.sql; re-minting those ids would be silently dropped by
    ; the schema's INSERT OR IGNORE. Resolve to one past the highest persisted
    ; id so a new event can never collide with an existing one.
    ; A valid persisted counter plus the unconsumed journal protects ordinary
    ; recovery. Without that counter, out-of-order historical rows require a
    ; bounded-memory scan of the complete SQL source, not just its last bytes.
    try {
        if state_loaded {
            sql_text := _KL_ReadRecoveryText(Keystats.data_sql_path, 0,
                KeystatsConst.DATA_SQL_SCAN_TAIL_BYTES)
            sql_max_id := KL_ScanMaxEventId(sql_text, Keystats._device_id_lit)
        } else {
            if FileExist(Keystats.data_sql_path)
                try LoggerWarn("Keystats", "Allocation state unavailable; recovering identities from complete SQL history.")
            sql_max_id := KL_RecoverSqlEventId(Keystats.data_sql_path, Keystats._device_id_lit)
        }
    ; Entries receive their id before JSONL publication. If the process died
    ; before advancing the journal offset, reserve past those durable ids too;
    ; otherwise a producer firing early in the next boot could collide with an
    ; uncommitted line before the ingest timer replays it.
        journal_max_id := _KL_RecoverJournalEventId(Keystats.today_log_path, Keystats.today_log_offset)
    } catch as Err {
        try LoggerError("Keystats", "Initialization refused: event identity recovery failed ({1}).", Type(Err))
        return false
    }
    max_id := Max(
        sql_max_id,
        journal_max_id)
    Keystats.next_event_id := KL_ResolveStartId(Keystats.next_event_id, max_id)

    if (Keystats.today_log_date = "")
        Keystats.today_log_date := KL_Today()
	if !KL_BootstrapDataSql() {
		try LoggerError("Keystats",
			"Initialization refused because the durable ledger is unavailable.")
		return false
	}

	InitCritical := Critical("On")
	try {
		Keystats._shutting_down := false
		Keystats.health_events_session := 0
		Keystats.health_privacy_hits := 0
		Keystats.lifecycle_generation += 1
		Keystats.initialized := true
	} finally {
		Critical(InitCritical)
	}
	try {
		; The category store outlives a metrics generation: the live master switch
		; drains keystats (KL_Stop) and opens it again in the same process, and
		; the store's own shutdown preparation already settled it then.
		if !KL_AppCat_IsInitialized() && !KL_AppCat_Init(KL_AppCat_StoreDir(), metrics_dir)
			throw Error("application category initialization failed")

		; Initialise the walker batch dicts. KL_LoadState() above already
		; restored the per-app n-gram context (KLW.ctx) if state.json had one.
		try KLW_ResetBatch()

		; Publish every exact timer identity before native admission. This includes
		; the initial one-shot so a later initialization failure can cancel it too.
		if !KL_TimerGroupStart(Keystats, [
			; A stall span: the ingest reads today.log on the thread that answers
			; the keyboard hook every 5 s.
			Map("property", "_ingest_timer", "callback", HotPath_TimerSpan("KL.IngestTick", KL_IngestOnce.Bind()),
				"period", KeystatsConst.INGEST_TICK_MS, "arm", !DeferIngest),
			Map("property", "_midnight_timer", "callback", KL_MidnightCheck.Bind(),
				"period", KeystatsConst.MIDNIGHT_CHECK_TICK_MS),
			Map("property", "_initial_ingest_timer",
				"callback", KL_IngestOnce.Bind(), "period", -TimingsGet("keystats", "initial_ingest_delay_ms"),
				"arm", !DeferIngest)
		], SetTimer, "core")
			throw Error("keystats timer cleanup debt blocks initialization")
		Keystats._ingest_deferred := DeferIngest ? true : false

		; Bring data.sql in line with the at-rest posture the config just restored.
		; A no-op unless they disagree, and deferred either way: the comparison is
		; cheap but the rewrite it may start is not, and neither belongs on the boot
		; critical path. A paused boot retains the request and KL_Mig_OnResume
		; replays it, so only a refused timer on a running boot is a failure.
		if !KL_Mig_RequestPostureSync(KL_MIG_BOOT_DELAY_MS) && !KLMigration.paused
			throw Error("at-rest posture sync could not be scheduled")
		; A purge a stop interrupted, or an older version left to the readers, is finished.
		if Keystats.ledger_purge != ""
			KL_LedgerPurge_Arm(KL_MIG_BOOT_DELAY_MS)
	} catch as Err {
		try KL_TimerGroupStop(Keystats,
			["_initial_ingest_timer", "_ingest_timer", "_midnight_timer"],
			SetTimer, "core")
		RollbackCritical := Critical("On")
		try Keystats.initialized := false
		finally Critical(RollbackCritical)
		try LoggerError("Keystats", "Initialization rolled back: {1}.", Err.Message)
		return false
	}
	return true
}

/**
 * Arms the ingest timers a boot's KL_Init published unarmed, once the driver is
 * ready. Events produced before it stay in today.log and the pending queue; the
 * first ingest replays them as it always did.
 * @returns {Boolean} False when keystats is not initialized (metrics off).
 */
KL_IngestStart() {
	if !Keystats.initialized
		return false
	if !Keystats._ingest_deferred
		throw Error("keystats ingest is already armed: KL_IngestStart follows only a deferring KL_Init")
	if !HasMethod(Keystats._ingest_timer, "Call") || !HasMethod(Keystats._initial_ingest_timer, "Call")
		throw Error("keystats ingest timers were not published by KL_Init")
	PreviousCritical := Critical("On")
	try {
		TimerArmOneShotMs(Keystats._initial_ingest_timer, TimingsGet("keystats", "initial_ingest_delay_ms"))
		TimerSetCallback(Keystats._ingest_timer, KeystatsConst.INGEST_TICK_MS)
		Keystats._ingest_deferred := false
	} finally Critical(PreviousCritical)
	return true
}

/**
 * Starts the capture modules after KL_Init, in the boot's order: the one list
 * the boot and the live metrics master switch share. Each module subscribes to
 * the shared hook or arms its own timers, so a start adds no work per key that
 * the boot did not already add.
 * @param StepFn {Func} Called with each module's label once it started (the
 *   boot profiler), or 0.
 * @returns {Array} The labels of the modules that refused to start.
 */
KL_CaptureStart(StepFn := 0) {
	if !Keystats.initialized
		throw Error("keystats capture cannot start before KL_Init")
	Refused := []
	for Module in [
		["keyboard capture", KL_Hook_Start],
		["session watchers", KL_Watchers_Start],
		["mouse", KL_Mouse_Start],
		["sensors", KL_Sensors_Start],
		["window topology", KL_Topo_Start],
		["audio and video", KL_AV_Start],
		["network", KL_Net_Start],
		["clipboard", KL_Clip_Start],
		["regions of interest", KL_Roi_Start]
	] {
		; A start returns false when it refused; the older ones return nothing.
		Started := Module[2].Call()
		if (Started is Integer) && !Started
			Refused.Push(Module[1])
		if HasMethod(StepFn, "Call")
			StepFn.Call(Module[1])
	}
	return Refused
}

/**
 * Stops keystats in a running process, for the live metrics master switch: the
 * shutdown drain (KL_Stop) closes every capture module, flushes the journal and
 * closes the ledger, then the shutdown lease is released, so a later KL_Init
 * opens a new generation. A refused drain keeps the lease and the caller falls
 * back to the reload, whose exit drain retries it.
 * @returns {Boolean} True once keystats is stopped and can start again.
 */
KL_LiveStop() {
	if !KL_Stop()
		return false
	PreviousCritical := Critical("On")
	try {
		if Keystats._shutting_down {
			Keystats._shutting_down := false
			Keystats.lifecycle_generation += 1
		}
	} finally Critical(PreviousCritical)
	; Metrics that are off keep no typed word of a dead driver in the temporary folder.
	; The dashboards' own snapshots stay, as the history they show does.
	KLPF_InitializeCleanup()
	KL_Backup_ArmWhileOff(RTrim(Keystats.metrics_dir, "\"))
	LoggerInfo("Keystats", "Metrics are off: the files dead drivers left are removed, the history and its dashboards' snapshots stay.")
	return true
}

/**
 * Removes what a start with the metrics on removes, when they are off: what a stopped driver
 * left of the typed words, and what an older version kept in this computer's state. The
 * history stays.
 * @param MetricsDir {String} The metrics folder.
 */
KL_CleanWhileOff(MetricsDir) {
	if !DirExist(MetricsDir)
		return
	_KL_CleanLeft(MetricsDir)
	KL_Backup_ArmWhileOff(MetricsDir, KL_MIG_BOOT_DELAY_MS)
	Host := KL_HostSignature()
	loop files MetricsDir . "\by_device\*", "D" {
		Device := KL_JsonDecode(FSRead(A_LoopFileFullPath . "\device.json"))
		; Another computer writes its own state.
		if Device is Map && Device.Get("host_signature", "") == Host {
			_KL_Clean("by_device\" . A_LoopFileName . "\state.json", KL_ForgetTypedState.Bind(A_LoopFileFullPath . "\state.json"))
			if KL_LedgerPurge_WaitsWhileOff(A_LoopFileFullPath, MetricsDir)
				KL_LedgerPurge_ArmWhileOff(MetricsDir)
		}
	}
}

; What a stopped driver left in the metrics folder and beside the saved copies.
_KL_CleanLeft(MetricsDir) {
	_KL_Clean("the cut imports", KL_Transfer_ReapImports.Bind(MetricsDir))
	_KL_Clean("the saved copies", KLPF_ReapLeftCopies.Bind(MetricsDir))
}

; Runs one clean-up. One that fails keeps neither the others nor the journal from going on.
; @param Name {String} What it cleans, for the log.
; @param CleanFn {Func} Answers false when something is left.
_KL_Clean(Name, CleanFn) {
	try {
		if CleanFn.Call() == false
			throw Error("a file is in use")
	} catch as Err
		LoggerError("Keystats", "The clean-up of {1} failed ({2}).", Name, Err.Message)
}

/** Emits shutdown stage resources without including event contents or foreground context. */
_KL_StopTimingMark(Phase, Timing) {
	Wall := BootClockWallMs()
	Cpu := BootClockCpuMs()
	Elapsed := Wall - Timing.Wall
	CpuText := (Cpu < 0 || Timing.Cpu < 0) ? "unknown" : Format("{:.3f}", Cpu - Timing.Cpu)
	HotPath_RecordLatency("Shutdown." . Phase, Elapsed, 5)
	try LoggerInfo("Keystats", Format(
		"Shutdown stage '{1}': wall={2:.3f} ms, process_cpu={3} ms.", Phase, Elapsed, CpuText))
	Timing.Wall := Wall
	Timing.Cpu := Cpu
}

KL_Stop(Token := 0) {
	Timing := { Wall: BootClockWallMs(), Cpu: BootClockCpuMs() }
	if !KL_DataSqlShutdownReady() {
		try LoggerError("Keystats", "Shutdown retained pending SQL append compensation.")
		return false
	}
	if !Keystats.initialized
		return true
	Scope := _KL_JournalEnter(Token)
	if !IsObject(Scope)
		return false
	try {
	    if !Keystats.initialized
			return true
	    ; Raise the shutdown bypass BEFORE any teardown. Every *_Stop() below drains a
	    ; CLOSING lifecycle event (session_end, idle_end, vpn_disconnected,
	    ; screen_recording_end, the final roi_snapshot) through KL_AppendLog, whose
	    ; pause guard would otherwise discard them on a quit or reload issued while the
	    ; driver is paused — leaving events_session with a session_start and no
	    ; session_end, which poisons every active-time aggregate downstream. Reload is
	    ; the driver's standard apply-settings path, so this fired routinely. Setting
	    ; the flag only just before the trailing KL_FlushBuffer() protected the two
	    ; explicit flushes but none of the six module drains that carry most of the
	    ; shutdown write traffic.
		if !KL_BeginShutdown()
			return false
	    ; Drop any in-flight ledger rewrite before the shutdown drain: its staging
	    ; file describes a data.sql that the flush below is about to extend, and the
	    ; ingest guard bypasses on _shutting_down, so leaving it armed would publish a
	    ; ledger missing the closing batch.
	    try KL_Mig_Cancel()
		PrefetchStopped := KLPF_CancelAll()
		_KL_StopTimingMark("prepare", Timing)
	    ; Release the keystroke hook FIRST so no late event lands in a
	    ; buffer we are about to flush + serialise.
		HookStopped := false
	    try HookStopped := KL_Hook_Stop()
		catch as Err
			try LoggerError("Keystats", "Shutdown hook teardown failed: {1}.", Err.Message)
		_KL_StopTimingMark("hook", Timing)
	    ; Drain idle / session state and unhook OnMessage handlers so the
	    ; JSONL never ends with a dangling session_start / idle_start.
		WatchersStopped := false
		try WatchersStopped := KL_Watchers_Stop()
		catch as Err
			try LoggerError("Keystats", "Shutdown watcher teardown failed: {1}.", Err.Message)
		_KL_StopTimingMark("watchers", Timing)
	    try KL_Mouse_Stop()
		SensorsStopped := false
		try SensorsStopped := KL_Sensors_Stop()
		TopologyStopped := false
		try TopologyStopped := KL_Topo_Stop()
		AvStateStopped := false
		try AvStateStopped := KL_AV_Stop()
		NetworkStopped := false
		try NetworkStopped := KL_Net_Stop()
	    try KL_Clip_Stop()
		RoiStopped := false
		try RoiStopped := KL_Roi_Stop()
		TimersStopped := KL_TimerGroupStop(Keystats,
			["_initial_ingest_timer", "_ingest_timer", "_midnight_timer"],
			SetTimer, "core")
		_KL_StopTimingMark("sensors_and_timers", Timing)
	    ; _shutting_down was raised at the top of this function (see the comment
	    ; there) so the module drains above could emit their closing events too.
		FlushComplete := KL_FlushBuffer()
		JournalResult := _KL_JournalPendingEntries(0, Scope.Token)
		_KL_StopTimingMark("flush_and_journal", Timing)
		if !FlushComplete or !JournalResult["ok"] {
			try LoggerError("Keystats",
				"Shutdown retained durable debt (flush={1}, journal={2}).",
				FlushComplete, JournalResult["ok"])
			return false
		}
		if !KL_AppCat_PrepareShutdown() {
			try LoggerError("Keystats",
				"Shutdown retained pending app-category persistence debt.")
			return false
		}
		_KL_StopTimingMark("categories", Timing)
	    ; force := true — the typing-idle guard would otherwise return before the
	    ; pending drain, and there is no next tick left to defer to. Looped because
	    ; each pass drains at most INGEST_BATCH_LINES and the RAM-only queue is only
	    ; flushed once the reader reaches EOF, so a backlog has to be walked out.
		LeftToNext := KL_NextDriverIngests()
		if LeftToNext
			try LoggerInfo("Keystats", "The next driver ingests today.log from byte {1}: its last events are on the disk.",
				Keystats.today_log_offset)
		IngestComplete := LeftToNext
	    loop LeftToNext ? 0 : KeystatsConst.SHUTDOWN_INGEST_MAX_PASSES {
	        ingest_result := KL_IngestOnce(true, false, Scope.Token)
	        ; A rollover result carries no "eof" key — nothing left to walk either way.
			if !ingest_result["ok"] {
				try LoggerError("Keystats", "Shutdown ingest failed ({1}).",
					KL_GetMap(ingest_result, "reason", "unknown"))
				break
			}
			if KL_GetMap(ingest_result, "eof", true) {
				IngestComplete := true
	            break
			}
	    }
		StateSaved := LeftToNext || KL_SaveState()
		_KL_StopTimingMark("ingest_and_state", Timing)
		HandleClosed := KL_CloseTodayFh(Scope.Token)
		_KL_StopTimingMark("handle", Timing)
		if !HookStopped or !TimersStopped or !SensorsStopped or !TopologyStopped or !AvStateStopped
			or !NetworkStopped or !RoiStopped or !PrefetchStopped or !WatchersStopped
			or !IngestComplete or !StateSaved or !HandleClosed {
			try LoggerError("Keystats",
				"Shutdown incomplete (core_timers={1}, sensors={2}, topology={3}, av={4}, network={5}, roi={6}, prefetch={7}, watchers={8}, ingest={9}, state={10}, close={11}, hook={12}).",
				TimersStopped, SensorsStopped, TopologyStopped, AvStateStopped,
				NetworkStopped, RoiStopped, PrefetchStopped, WatchersStopped,
				IngestComplete, StateSaved, HandleClosed, HookStopped)
			return false
		}
	    Keystats.initialized := false
		return true
	} finally {
		_KL_JournalLeave(Scope)
	}
}





; ============================================
; ============================================
; ======= 16/ Convenience / Public API =======
; ============================================
; ============================================

KL_GetSqlitePath() {
    ; The launcher uses this path to (re)build db.sqlite from data.sql on
    ; demand. The keystats itself never opens the SQLite file.
    return KL_ResolveTmpdir() . "ergopti_metrics\" . Keystats.device_id . "\db.sqlite"
}

KL_GetDeviceShortId() {
    if (Keystats.device_id = "")
        return ""
    return SubStr(Keystats.device_id, 1, 8) . "…"
}

; Setters mirroring HS CoreState — wire them from your event handlers.
KL_SetSessionApp(name) {
    Keystats.session_app := name
}
KL_SetSessionTitle(title) {
    Keystats.session_title := title
}
KL_SetSessionLayout(layout) {
    Keystats.session_layout := layout
}
KL_SetSessionUrl(url) {
    Keystats.session_url := url
}
KL_SetSessionFieldRole(role) {
    Keystats.session_field_role := role
}
KL_BumpMouseClick() {
    Keystats.session_clicks += 1
}
KL_BumpMouseScroll() {
    Keystats.session_scrolls += 1
}
KL_BumpMouseDistance(px) {
    Keystats.mouse_distance += px
}
