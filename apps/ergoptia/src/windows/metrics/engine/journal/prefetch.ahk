; metrics/engine/journal/prefetch.ahk

; ==============================================================================
; MODULE: Keystats Prefetch (AHK)
; DESCRIPTION:
; Builds the JSON blob the metrics_typing / metrics_apps webview pages
; consume on load. Mirrors the « load_and_inject » codepath of
; ui/metrics_typing/init.lua on macOS, except that we cannot push JS
; into Edge --app= externally (no JS bridge without WebView2). Instead
; we serialise the projection to a sidecar file the page reads via
; ``fetch('./prefetch.json')`` on load.
;
; FEATURES & RATIONALE:
; 1. Single chokepoint: every dashboard launch goes through
;    KLPF_BuildAndWrite which (a) materialises an in-memory SQLite
;    database from data.sql, (b) projects the manifest + range data,
;    (c) writes a single JSON file the page picks up.
; 2. Per-asset prefetch: each dashboard reads its own prefetch file
;    located alongside its index.html. This avoids a stale "typing"
;    blob being served to the "apps" dashboard or vice versa.
; 3. Atomic write: the JSON is written to a .tmp sibling and renamed
;    so a half-flushed file can never reach the page mid-fetch.
; 4. Disposable build: we do NOT cache the in-memory db across opens.
;    A fresh build of <100 MB of data.sql still completes in well under
;    a second on a modern SSD; cache invalidation would buy nothing
;    that's worth the bookkeeping.
; ==============================================================================

#Requires Autohotkey v2.0+

#Include ../../../core/logger/engine/tick_count.ahk
#Include prefetch_seed.ahk
#Include maintenance.ahk
#Include purge_receipts.ahk
#Include ../../adapters/left_files.ahk





; ==================================
; ==================================
; ======= 1/ Path resolution =======
; ==================================
; ==================================

; Resolve the dashboard assets folder for a given page key (« typing »
; or « apps »). The dashboards live under
; ``<repo>/apps/ergoptia/src/common/ui/metrics_<key>/``.
KLPF_AssetsDir(which) {
		global _SharedDir
		base := _SharedDir . "\ui\metrics_" . which . "\"
		loop files, base, "D"
				return A_LoopFileFullPath . "\"
		return base
}

; The prefetch file is written to the system temp folder to avoid
; polluting the repository with generated runtime data. The page reads
; it via a file:// URL extracted from the #prefetch= hash fragment
; injected into the --app= URL by KLUI_ResolveAssetUrl.
; Unqualified legacy sidecars have no store identity and must never be reused.
KLPF_PrefetchPath(which, metrics_dir, HashFn := CryptoSha256) {
		Store := ConfigTransitionNormalizeConfigDir(metrics_dir)
		if !(Store is String)
				throw ValueError("Metrics prefetch requires an absolute store directory.")
		; Keep case: case-sensitive Windows directories must never share a snapshot.
		Digest := HashFn.Call(Store)
		if !(Digest is String) || !RegExMatch(Digest, "^[0-9a-fA-F]{64}$")
				throw Error("Metrics prefetch store hashing failed.")
		return A_Temp . "\ergopti_metrics_prefetch_v3_" . Digest . "_" . which . ".json"
}

; Background projection protocol.  A projection is CPU/SQLite heavy enough to
; exceed the keyboard hook timeout, so the foreground driver only starts a
; disposable AHK worker and atomically publishes its finished staging file.
; The monotonic generation is the ownership fence: a cancelled/late worker can
; finish, but can never replace a newer dashboard result.
KLPF_NewOwnerId() {
	Guid := Buffer(16, 0)
	Result := DllCall("Ole32\CoCreateGuid", "Ptr", Guid.Ptr, "HRESULT")
	if Result != 0
		throw OSError(Result, "CoCreateGuid failed")
	TextBuffer := Buffer(78, 0)
	if DllCall("Ole32\StringFromGUID2", "Ptr", Guid.Ptr,
		"Ptr", TextBuffer.Ptr, "Int", 39, "Int") <= 0
		throw Error("StringFromGUID2 failed")
	return StrReplace(StrReplace(StrGet(TextBuffer, "UTF-16"), "{"), "}")
}

class KLPFWorker {
		static MAX_SEED_HEADER_CHARS := 65536
		static FULL_REQUIRED_EXIT_CODE := 3
		; The stage holds a partial read: delivered to its window, never published.
		static INCOMPLETE_EXIT_CODE := 4
		; Read kinds ("typing:full", "range:typing"...) whose last read was
		; incomplete, so the warning and its recovery are each logged once.
		static incomplete_reads := Map()
		static generation := 0
		static owner_id := KLPF_NewOwnerId()
		static process_id := DllCall("Kernel32\GetCurrentProcessId", "UInt")
		static jobs := Map()
		; Workers whose private read was delivered while they still save the reader
		; image: generation -> process handle, kept until the worker exits.
		static settling := Map()
		; The store each of them read, for what it found there: generation -> folder.
		static settling_stores := Map()
		; Test seam: production watches the Studio stage through SetTimer.
		static stage_watch_fn := 0
		; Why the last KLPF_RequestBuild returned false, "" after one that started:
		; the caller only sees false, and the reason names the refusing step.
		static last_build_refusal := ""
		; Why the last terminal delivered "canceled": a background owner such as
		; the warm-up retries later and only needs to say why it stood down.
		static last_cancel_reason := ""
		; Why the last KLPF_BuildAndWriteToPath returned false: the detached
		; worker's failure line carries it, since the worker owns no logger.
		static last_projection_refusal := ""
		; Test seam: production leaves this at 0 and always uses ShellRunner.
		static spawn_fn := 0
		; Test seam for atomic-publication failure; production uses KLPF_MoveAtomic.
		static publish_fn := 0
		; Range-only deterministic seams. Production uses FSDelete/KL_JsonEncode.
		static range_delete_fn := 0
		static range_encode_fn := 0
		; Test seam: production schedules retry ownership through SetTimer.
		static cleanup_schedule_fn := 0
}

global KLPF_CLEANUP_RETRY_MS := 1000
global _KLPF_CLEANUP_DEBTS := Map()
global _KLPF_CLEANUP_TIMER := 0

KLPF_IsWorkerInvocation() {
		return KLPF_WorkerFlagIndex() != 0
}

; Position of the worker flag in A_Args, or 0 when this is not a worker
; invocation. The payload that follows it is addressed relative to this index,
; so an extra host switch cannot silently shift the argument vector.
; @returns {Integer} 1-based index of --keystats-prefetch-worker, else 0.
KLPF_WorkerFlagIndex() {
		for Index, Arg in A_Args {
				if (Arg = "--keystats-prefetch-worker")
						return Index
		}
		return 0
}

_KLPF_DeleteRangeStage(Path) {
	return FSDelete(Path)
}

_KLPF_ArmCleanupRetry() {
	global _KLPF_CLEANUP_TIMER, KLPF_CLEANUP_RETRY_MS
	PreviousCritical := Critical("On")
	try {
		if IsObject(_KLPF_CLEANUP_TIMER)
			return true
		Token := Map()
		RetryFn := KLPF_RetryPrivateStageCleanup.Bind(Token)
		Token["callback"] := RetryFn
		_KLPF_CLEANUP_TIMER := Token
	} finally {
		Critical(PreviousCritical)
	}

	try {
		if IsObject(KLPFWorker.cleanup_schedule_fn) {
			if !KLPFWorker.cleanup_schedule_fn.Call(RetryFn, -KLPF_CLEANUP_RETRY_MS)
				throw Error("cleanup retry scheduler refused the timer")
		} else {
			SetTimer(RetryFn, -KLPF_CLEANUP_RETRY_MS)
		}
		return true
	} catch as Err {
		; The callback binds Token. Retiring its publication must also break
		; Token's reverse reference, including an admission refusal.
		if Token.Has("callback")
			Token.Delete("callback")
		PreviousCritical := Critical("On")
		try {
			if IsObject(_KLPF_CLEANUP_TIMER)
					&& ObjPtr(_KLPF_CLEANUP_TIMER) = ObjPtr(Token)
				_KLPF_CLEANUP_TIMER := 0
		} finally {
			Critical(PreviousCritical)
		}
		try LoggerError("KLReader",
			"Could not schedule private metrics stage cleanup: {1}.", Err.Message)
		return false
	}
}

; Mount directories contain one owned file. Never recursively delete unexpected
; contents; refusal remains in the same retry-debt protocol as a locked stage.
_KLPF_DeleteRangeMount(Directory, Path) {
	if !FSDelete(Path)
		return false
	if DirExist(Directory)
		DirDelete(Directory)
	return true
}

KLPF_DeletePrivateStage(Path, DeleteFn := 0) {
	global _KLPF_CLEANUP_DEBTS
	if (Path = "")
		return true
	if !IsObject(DeleteFn)
		DeleteFn := FSDelete
	Deleted := false
	try Deleted := DeleteFn.Call(Path)
	catch as Err
		try LoggerError("KLReader",
			"Private metrics stage deletion failed for '{1}': {2}.", Path, Err.Message)
	if (Deleted is Integer) && Deleted = true {
		PreviousCritical := Critical("On")
		try {
			if _KLPF_CLEANUP_DEBTS.Has(Path)
				_KLPF_CLEANUP_DEBTS.Delete(Path)
		} finally {
			Critical(PreviousCritical)
		}
		return true
	}

	Record := Map("path", Path, "delete", DeleteFn)
	PreviousCritical := Critical("On")
	try _KLPF_CLEANUP_DEBTS[Path] := Record
	finally Critical(PreviousCritical)
	_KLPF_ArmCleanupRetry()
	return false
}

KLPF_RetryPrivateStageCleanup(ExpectedToken := 0, *) {
	global _KLPF_CLEANUP_DEBTS, _KLPF_CLEANUP_TIMER
	PreviousCritical := Critical("On")
	try {
		if IsObject(ExpectedToken) {
			if !IsObject(_KLPF_CLEANUP_TIMER)
					|| ObjPtr(_KLPF_CLEANUP_TIMER) != ObjPtr(ExpectedToken)
				return false
		}
		; AHK reference counting cannot collect Token -> callback -> Token.
		; The current timer stack keeps its callback alive through this call.
		if IsObject(_KLPF_CLEANUP_TIMER)
			_KLPF_CLEANUP_TIMER.Delete("callback")
		_KLPF_CLEANUP_TIMER := 0
		Snapshot := _KLPF_CLEANUP_DEBTS.Clone()
		Jobs := KLPFWorker.jobs.Clone()
	} finally {
		Critical(PreviousCritical)
	}

	; terminate() suppresses process completion callbacks even when it cannot
	; confirm quiescence. Keep retrying those producers before retiring stages,
	; or coalesced dashboard refreshes can wait forever behind a canceled job.
	for JobKey, Job in Jobs {
		if Job.Get("cancel_retry_pending", false) && KLPFWorker.jobs.Has(JobKey)
				&& KLPFWorker.jobs[JobKey] == Job
			KLPF_CancelBuild(JobKey)
	}
	for Path, Record in Snapshot {
		Deleted := false
		try Deleted := Record["delete"].Call(Path)
		if !((Deleted is Integer) && Deleted = true)
			continue
		PreviousCritical := Critical("On")
		try {
			if _KLPF_CLEANUP_DEBTS.Has(Path)
					&& ObjPtr(_KLPF_CLEANUP_DEBTS[Path]) = ObjPtr(Record)
				_KLPF_CLEANUP_DEBTS.Delete(Path)
		} finally {
			Critical(PreviousCritical)
		}
	}

	PreviousCritical := Critical("On")
	try {
		Pending := _KLPF_CLEANUP_DEBTS.Count > 0
		for JobKey, Job in KLPFWorker.jobs
			Pending := Pending || Job.Get("cancel_retry_pending", false)
	} finally Critical(PreviousCritical)
	if Pending
		_KLPF_ArmCleanupRetry()
	return !Pending
}

KLPF_ReapOrphanRangeStages(Directory := A_Temp) {
	Loop Files Directory . "\ergopti_metrics_range_*.stage.*.json", "F" {
		Name := A_LoopFileName
		if RegExMatch(Name,
				"^ergopti_metrics_range_(?:typing|apps|usage)\.stage\.([1-9]\d{0,9})\.([0-9A-Fa-f-]+)\.\d+\.json$",
				&Match) {
			OwnerPid := Integer(Match[1])
			; Only a representable Windows PID can establish process ownership.
			if OwnerPid > 0xFFFFFFFF
				continue
			if !_KLPF_StageIsLeft(A_LoopFileFullPath, OwnerPid, Match[2])
				continue
		} else if !RegExMatch(Name,
				"^ergopti_metrics_range_(?:typing|apps)\.stage\.[0-9A-Fa-f-]+\.\d+\.json$") {
			continue
		}
		KLPF_DeletePrivateStage(A_LoopFileFullPath)
	}
	return true
}

; Whether nobody owns a private file any more: this driver knows its own by the
; identity it drew at its start, whatever the clock says.
_KLPF_StageIsLeft(Path, OwnerPid, OwnerId) {
	if OwnerPid = KLPFWorker.process_id && OwnerId = KLPFWorker.owner_id
		return false
	return KL_LeftFiles_OwnerIsGone(Path, OwnerPid)
}

; Removes what dead drivers left. It runs at the start, and as soon as the user purges
; the history or turns the metrics off: these files hold typed words.
KLPF_InitializeCleanup() {
	return KLPF_ReapOrphanRangeStages() && KLPF_ReapOrphanRangeMounts() && KLPF_ReapOrphanPrefetchStages()
		&& KLPF_ReapOrphanPrivateReads() && KL_Transfer_ReapLeft()
}

; Removes what an unfinished write left beside the copies of one store, when nobody can
; finish it: the next write of the same copy may never come.
; @param metrics_dir {String} Absolute metrics store directory.
KLPF_ReapLeftCopies(metrics_dir) {
	for Path in [KLR_CachePath(metrics_dir), KLPF_RebuildProgressPath(metrics_dir),
			KLPF_PrefetchPath("typing", metrics_dir), KLPF_PrefetchPath("apps", metrics_dir),
			KLPF_PartialSnapshotPath("typing", metrics_dir), KLPF_PartialSnapshotPath("apps", metrics_dir)]
		_KLPF_DropLeftWrites(Path)
	; Last: its name is in a file that a damaged installation may lack.
	_KLPF_DropLeftWrites(KLR_StudioSnapshotPath(metrics_dir))
}

; @returns {Boolean} False while another process may still be writing one, or one is held.
_KLPF_DropLeftWrites(Path) {
	Gone := true
	SplitPath(Path, &Name)
	loop files Path . ".*", "F" {
		if !RegExMatch(SubStr(A_LoopFileName, StrLen(Name) + 1),
				"^\.(?:([1-9]\d{0,9})-\d+\.tmp|stage\.([1-9]\d{0,9})\.\d+(?:-journal|-wal|-shm)?)$", &Owner)
			continue
		Window := Integer(Owner[1] . Owner[2])
		; This driver finishes or removes its own.
		if Window = A_ScriptHwnd
			continue
		Gone := KL_LeftFiles_WriterIsGone(Window) && FSDelete(A_LoopFileFullPath) && Gone
	}
	return Gone
}

KLPF_ReapOrphanRangeMounts(Directory := A_Temp) {
	Loop Files Directory . "\ergopti_metrics_range_*.stage.*.json.mount", "D" {
		if InStr(A_LoopFileAttrib, "L")
			continue
		if !RegExMatch(A_LoopFileName,
				"^ergopti_metrics_range_(?:typing|apps|usage)\.stage\.([1-9]\d{0,9})\."
				. "([0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12})\.\d+\.json\.mount$", &Match)
			continue
		OwnerPid := Integer(Match[1])
		if OwnerPid > 0xFFFFFFFF
			continue
		try {
			if !_KLPF_StageIsLeft(A_LoopFileFullPath, OwnerPid, Match[2])
				continue
		} catch {
			continue
		}
		Mount := A_LoopFileFullPath
		KLPF_DeletePrivateStage(Mount . "\range.json", _KLPF_DeleteRangeMount.Bind(Mount))
	}
	return true
}

; Only the new PID-bearing names prove liveness ownership. Keep canonical
; snapshots, legacy GUID-only stages, and every live process's private files.
KLPF_ReapOrphanPrefetchStages(Directory := A_Temp) {
	Pattern := "^ergopti_metrics_prefetch_(?:v3_)?[0-9A-Fa-f]{64}_(?:typing|apps)\.json\.stage\."
		. "([1-9]\d{0,9})\.([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-"
		. "[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})\.[1-9]\d*(?:\.request)?"
		. "(?:\.[1-9]\d*-[1-9]\d*\.tmp)?$"
	Loop Files Directory . "\ergopti_metrics_prefetch_*.stage.*", "F" {
		if !RegExMatch(A_LoopFileName, Pattern, &Match)
			continue
		OwnerPid := Integer(Match[1])
		if OwnerPid > 0xFFFFFFFF
			continue
		if !_KLPF_StageIsLeft(A_LoopFileFullPath, OwnerPid, Match[2])
			continue
		KLPF_DeletePrivateStage(A_LoopFileFullPath)
	}
	return true
}

; The stages of the private reads and the scratch copies of an unfinished write:
; they hold typed words, so none outlives the driver that asked for them.
KLPF_ReapOrphanPrivateReads(Directory := A_Temp) {
	Pattern := "^ergopti_(?:studio_ngrams|metrics_range_(?:typing|apps|usage|widgets))\.stage\.([1-9]\d{0,9})\."
		. "([0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12})\.[1-9]\d*\.json(?:\.[1-9]\d*-[1-9]\d*\.tmp)?$"
	Loop Files Directory . "\ergopti_*.stage.*.json*", "F" {
		if !RegExMatch(A_LoopFileName, Pattern, &Match)
			continue
		OwnerPid := Integer(Match[1])
		; A number no process can have proves nothing.
		if OwnerPid > 0xFFFFFFFF || !_KLPF_StageIsLeft(A_LoopFileFullPath, OwnerPid, Match[2])
			continue
		KLPF_DeletePrivateStage(A_LoopFileFullPath)
	}
	return true
}

_KLPF_EncodeRangeApps(Apps) {
	return KL_JsonEncode(Apps)
}

; The ONE owner of the worker's timing argument vector. KLWConst holds Integers
; (TimingsGet returns Integer(...)), but a spawn argument vector is a command
; line: ShellRunner_SpawnTreeOwned refuses any non-String element outright, so a
; bare KLWConst.* here kills the worker before it launches and the dashboard
; never paints (keystats-worker-timings-must-be-strings). KLPF_WorkerMain reads
; them back with Integer(A_Args[n]), so the wire format is decimal text.
; Both request paths must call this — the defect was four duplicated literals.
; @returns {Array} Six decimal strings, in the order KLPF_WorkerMain expects.
KLPF_WorkerTimingArgs() {
	Args := []
	for Value in KLW_TimingValues()
		Args.Push(String(Value))
	return Args
}

; The worker re-runs the driver entry (or its executable), so from the creation
; of its main window to its first statement (22 to 34 ms measured on AutoHotkey
; v2.0.26) it owns the driver's exact window title. A reload successor closes
; the newest window with that title: one that finished loading inside that span
; closed the worker instead of the driver, then waited on the driver mutex and
; left, and the reload was refused (reload-worker-identity). The warm-up chain
; made it likely, starting its next worker in the millisecond the successor
; launched. No worker starts while a reload hand-off exists; the reload ends
; this process, and a refused one leaves the next request free to start.
; @returns {Boolean} True while a reload hand-off forbids a new worker.
KLPF_ReloadKeepsWorkersOut() {
		return ReloadTerminalHandoffActive()
}

; Capture only the resident store's admitted open interval. Durable file receipts
; are observed outside Critical; a partially acknowledged context cannot lend its
; old origin to a ledger which may already contain that interval's closing row.
KLPF_CaptureForegroundProjection(MetricsDir) {
	; The standalone scheduler also owns valid jobs without resident telemetry.
	if !IsSet(Keystats) || !Keystats.initialized
		return 0
	Store := ConfigTransitionNormalizeConfigDir(MetricsDir)
	ResidentStore := ConfigTransitionNormalizeConfigDir(Keystats.metrics_dir)
	if !(Store is String) || !(ResidentStore is String) || !(Store == ResidentStore)
		return 0
	PreviousCritical := Critical("On")
	try {
		if KL_CaptureHeld() || KLHook.capture_stopping
				|| IsObject(KLHook.context_transition) || IsObject(KLHook.context_stop)
				|| KLHook.context_observation_head <= KLHook.context_observations.Length
				|| KLHook.prev_app == "" || KLHook.app_entered_at == 0
			return 0
		Journal := _KL_JournalOwnerFor()
		if IsObject(Journal._Token) || Journal.HasDebt()
			return 0
		Activity := KLHook.last_tick
		if Activity == 0 && KLWatch.is_session_active
			Activity := KLWatch.last_authorized_tick
		Wire := Map("app", KLHook.prev_app, "origin", KLHook.app_entered_at,
			"activity", Activity, "day", FormatTime(A_Now, "yyyy-MM-dd"),
			"now", A_TickCount, "timeout", KLWatchConst.SESSION_TIMEOUT_MS)
		Receipt := {Wire: Wire, Store: Store, ResidentRoute: Keystats.metrics_dir,
			Path: Keystats.data_sql_path, Generation: KLHook.capture_generation,
			Title: KLHook.prev_title, Privacy: _KL_ContextPrivacyStamp(),
			Journal: Journal,
			Offset: Keystats.today_log_offset}
	} finally Critical(PreviousCritical)
	if !KLR_ForegroundSnapshotValid(Wire)
		return 0
	; Classification may refresh native privacy caches. It must not mutate any
	; journal clock; its resulting epoch is checked against the captured owner.
	Filtered := true
	try Filtered := MF_ShouldFilter()
	if Filtered || !KLPF_ForegroundProjectionCurrent(Receipt)
		return 0
	try Source := KLR_LedgerSnapshot(Receipt.Path)
	catch
		return 0
	if !Source.Get("ok", false) || !KLPF_ForegroundProjectionCurrent(Receipt)
		return 0
	Receipt.Source := Source
	return Receipt
}

; Memory-only validation: no focus refresh, repair, logger or filesystem call.
KLPF_ForegroundProjectionCurrent(Receipt) {
	if !IsObject(Receipt)
		return false
	PreviousCritical := Critical("On")
	try {
		return Keystats.initialized && !KL_CaptureHeld()
			&& !KLHook.capture_stopping && KLHook.capture_generation == Receipt.Generation
			&& !IsObject(KLHook.context_transition) && !IsObject(KLHook.context_stop)
			&& KLHook.context_observation_head > KLHook.context_observations.Length
			&& KLHook.prev_app == Receipt.Wire["app"] && KLHook.app_entered_at == Receipt.Wire["origin"]
			&& KLHook.prev_title == Receipt.Title && _KL_ContextPrivacyCurrent(Receipt.Privacy)
			&& MetricsFocusCache.state.valid && MetricsFocusCache.state.process_name == Receipt.Wire["app"]
			&& MetricsFocusCache.state.title == Receipt.Title
			&& Keystats.metrics_dir == Receipt.ResidentRoute && Keystats.data_sql_path == Receipt.Path
			&& Keystats.today_log_offset >= Receipt.Offset
			&& FormatTime(A_Now, "yyyy-MM-dd") == Receipt.Wire["day"]
	} finally Critical(PreviousCritical)
}

; This is a cooperative before-publication source check, not cross-process CAS.
; A switch or ingest after the worker finished cannot enter that finished DB;
; a switch/ingest during its build must reject the captured overlay entirely.
KLPF_ForegroundProjectionSourceCurrent(Receipt) {
	if !KLPF_ForegroundProjectionCurrent(Receipt)
		return false
	try Current := KLR_LedgerSnapshot(Receipt.Path)
	catch
		return false
	; The append-only ledger may advance for typing while this same foreground
	; interval remains open. Existing reader provenance permits such growth;
	; replacements, truncation and detectable same-size rewrites still refuse.
	try Compatible := KLR_LedgerFileIsSame(Receipt.Source, Current)
		&& (Current["size"] > Receipt.Source["size"] ? KLR_LedgerContinues(Receipt.Path, Receipt.Source)
			: KLR_LedgerSnapshotIsSame(Receipt.Source, Current))
	catch Error
		return false
	return Compatible && KLPF_ForegroundProjectionCurrent(Receipt)
}

; Records why KLPF_RequestBuild refuses, so its false names the refusing step.
; @param Reason {String} The closed reason, or an exception's message and origin.
; @returns {Boolean} false, the request's result.
_KLPF_RefuseBuild(Reason) {
		KLPFWorker.last_build_refusal := Reason
		return false
}

; @returns {String} Why the last KLPF_RequestBuild refused, "" when it started.
KLPF_LastBuildRefusal() {
		return KLPFWorker.last_build_refusal
}

; @returns {String} Why the last terminal delivered "canceled".
KLPF_LastCancelReason() {
		return KLPFWorker.last_cancel_reason
}

KLPF_RequestBuild(which, metrics_dir, mode := "full", epoch := 0, on_terminal := unset, replace_active := true,
		HistorySeed := unset) {
		global _ConfigDir
		KLPFWorker.last_build_refusal := ""
		terminal := IsSet(on_terminal) ? on_terminal : 0
		if A_IsSuspended || (which != "typing" && which != "apps") || (metrics_dir = "")
				|| (mode != "full" && mode != "live" && mode != "manifest") {
				KLPFWorker.last_cancel_reason := "the driver was paused"
				KLPF_InvokeTerminal(terminal, A_IsSuspended ? "canceled" : "failed")
				return _KLPF_RefuseBuild(A_IsSuspended ? "the driver is paused" : "an unknown dashboard, an empty store or an unknown mode")
		}
		if KLPF_ReloadKeepsWorkersOut() {
				KLPFWorker.last_cancel_reason := "a reload keeps workers out"
				KLPF_InvokeTerminal(terminal, "canceled")
				return _KLPF_RefuseBuild("reload handoff keeps workers out")
		}

		Destination := KLPF_PrefetchPath(which, metrics_dir)
		; Live ingest uses replace_active=false: an in-flight full/history or live
		; projection owns its generation until terminal publication. The caller keeps
		; one dirty bit and coalesces every intervening ingest behind that owner.
		if KLPFWorker.jobs.Has(which) {
				if !replace_active
						return _KLPF_RefuseBuild("an active projection owns the dashboard (no replacement)")
				KLPF_CancelBuild(which)
				; A terminal callback is allowed to install a newer owner. Never let the
				; older request which triggered cancellation overwrite that re-entrant job.
				if KLPFWorker.jobs.Has(which) {
						KLPFWorker.last_cancel_reason := "a re-entrant owner replaced the projection"
						KLPF_InvokeTerminal(terminal, "canceled")
						return _KLPF_RefuseBuild("a re-entrant owner replaced the canceled projection")
				}
		}

		generation := ++KLPFWorker.generation
		stage := Destination . ".stage."
				. KLPFWorker.process_id . "." . KLPFWorker.owner_id . "." . generation
		; Reserve the scheduler slot before any filesystem/process work. A timer may
		; interrupt FileDelete or ShellRunner construction; it must observe this job
		; and coalesce rather than start a sibling worker in that window.
		job := Map(
				"generation", generation,
				"purge", KL_MetricsPurgeGeneration(),
				"store", metrics_dir,
				"foreground", 0,
				"epoch", epoch,
				"stage", stage,
				"request", "",
				"destination", Destination,
				"handle", 0,
				"kind", (which = "typing" && mode != "full") ? "delta" : "prefetch",
				"mode", mode,
				"on_terminal", terminal,
				; Rebuild files older than this job belong to a previous worker.
				"started_at", A_Now
		)
		KLPFWorker.jobs[which] := job
		try Foreground := KLPF_CaptureForegroundProjection(metrics_dir)
		catch as Err {
				; A refused build says why: an exception here refuses the dashboard
				; build, and the caller only sees false.
				try LoggerError("KLReader", "Could not capture the foreground projection for '{1}': {2} ({3}:{4})",
						which, Err.Message, Err.File, Err.Line)
				KLPF_CompleteJob(which, generation, "failed")
				return _KLPF_RefuseBuild("foreground capture threw: " . Err.Message . " (" . Err.File . ":" . Err.Line . ")")
		}
		if !KLPFWorker.jobs.Has(which) || KLPFWorker.jobs[which] != job
				return _KLPF_RefuseBuild("the reservation changed during the foreground capture")
		job["foreground"] := Foreground
		try FileDelete(stage)
		if IsSet(HistorySeed) {
				job["request"] := stage . ".request"
				try {
						RequestJson := KL_JsonEncode(HistorySeed)
						if StrLen(RequestJson) > KLPFWorker.MAX_SEED_HEADER_CHARS
								throw Error("Metrics history request exceeds the size limit.")
						if !KLPF_WriteAtomic(job["request"], RequestJson)
								throw Error("Metrics history request could not be written.")
				} catch as Err {
						try LoggerError("KLReader", "Could not prepare metrics history request: {1}", Err.Message)
						KLPF_CompleteJob(which, generation, "failed")
						return _KLPF_RefuseBuild("the history request could not be prepared")
				}
				if !KLPFWorker.jobs.Has(which) || KLPFWorker.jobs[which] != job {
						KLPF_DeletePrivateStage(job["request"])
						return _KLPF_RefuseBuild("the reservation changed while the history request was written")
				}
		}
		executable := A_IsCompiled ? A_ScriptFullPath : A_AhkPath
		args := A_IsCompiled
				? ["/force", "/ErrorStdOut", "--keystats-prefetch-worker", which, metrics_dir, mode, stage, _ConfigDir]
				: ["/force", "/ErrorStdOut", A_ScriptFullPath, "--keystats-prefetch-worker", which, metrics_dir, mode, stage, _ConfigDir]
		for TimingArg in KLPF_WorkerTimingArgs()
				args.Push(TimingArg)
		if job["request"] != "" || IsObject(Foreground)
				args.Push(job["request"])
		if IsObject(Foreground) {
				try args.Push(KL_JsonEncode(Foreground.Wire))
				catch {
						KLPF_CompleteJob(which, generation, "failed")
						return _KLPF_RefuseBuild("the foreground receipt could not be encoded")
				}
		}
		done := KLPF_OnWorkerDone.Bind(which, generation)
		spawn := IsObject(KLPFWorker.spawn_fn)
				? KLPFWorker.spawn_fn : ShellRunner_SpawnTreeOwned
		try handle := spawn.Call(executable, args, done)
		catch as err {
				try LoggerError("KLReader", "Could not spawn background metrics projection for '{1}': {2}", which, err.Message)
				KLPF_CompleteJob(which, generation, "failed")
				return _KLPF_RefuseBuild("the worker could not be spawned")
		}
		; Cancellation may have won while ShellRunner_Spawn yielded. Validate the
		; reservation and publish its process handle without an interruptible gap:
		; cancellation must observe either no owner or the exact terminable handle.
		PreviousCritical := Critical("On")
		try {
			if !KLPFWorker.jobs.Has(which)
					|| KLPFWorker.jobs[which]["generation"] != generation {
				try handle.terminate()
				return _KLPF_RefuseBuild("cancellation won before the worker handle was published")
			}
			job["handle"] := handle
		} finally {
			Critical(PreviousCritical)
		}
		try started := handle.start()
		catch as err {
				try LoggerError("KLReader", "Could not start background metrics projection for '{1}': {2}", which, err.Message)
				KLPF_CompleteJob(which, generation, "failed")
				return _KLPF_RefuseBuild("the worker could not be started")
		}
		if !KLPFWorker.jobs.Has(which)
				return true
		if !started {
				KLPF_CompleteJob(which, generation, "failed")
				return _KLPF_RefuseBuild("the worker refused to start")
		}
		return true
}

KLPF_RequestRange(which, metrics_dir, query, epoch := 0, on_terminal := unset) {
		global _ConfigDir
		terminal := IsSet(on_terminal) ? on_terminal : 0
		if A_IsSuspended || (which != "typing") || (metrics_dir = "") || !(query is Map)
				|| !query.Has("apps") || !(query["apps"] is Array)
				|| !query.Has("start_date") || !query.Has("end_date")
				|| !(query["start_date"] is String) || !(query["end_date"] is String) {
				KLPFWorker.last_cancel_reason := "the driver was paused"
				KLPF_InvokeTerminal(terminal, A_IsSuspended ? "canceled" : "failed")
				return false
		}
		if KLPF_ReloadKeepsWorkersOut() {
				KLPFWorker.last_cancel_reason := "a reload keeps workers out"
				KLPF_InvokeTerminal(terminal, "canceled")
				return false
		}
		job_key := "range:" . which
		if KLPFWorker.jobs.Has(job_key) {
				KLPF_CancelBuild(job_key)
				if KLPFWorker.jobs.Has(job_key) {
						KLPF_InvokeTerminal(terminal, "canceled")
						return false
				}
		}
		generation := ++KLPFWorker.generation
		stage := A_Temp . "\ergopti_metrics_range_" . which . ".stage."
				. KLPFWorker.process_id . "." . KLPFWorker.owner_id . "."
				. generation . ".json"
		job := Map(
				"generation", generation,
				"purge", KL_MetricsPurgeGeneration(),
				"store", metrics_dir,
				"epoch", epoch,
				"stage", stage,
				"handle", 0,
				"kind", "range",
				"on_terminal", terminal
		)
		KLPFWorker.jobs[job_key] := job

		DeleteFn := IsObject(KLPFWorker.range_delete_fn)
				? KLPFWorker.range_delete_fn : _KLPF_DeleteRangeStage
		try Cleared := DeleteFn.Call(stage)
		catch as err {
				try LoggerError("KLReader", "Could not clear selected-range stage: {1}", err.Message)
				KLPF_CompleteJob(job_key, generation, "failed")
				return false
		}
		if !((Cleared is Integer) && Cleared = true) {
				try LoggerError("KLReader", "Could not clear selected-range stage before dispatch.")
				KLPF_CompleteJob(job_key, generation, "failed")
				return false
		}
		if !KLPFWorker.jobs.Has(job_key)
				|| KLPFWorker.jobs[job_key]["generation"] != generation
				return false

		EncodeFn := IsObject(KLPFWorker.range_encode_fn)
				? KLPFWorker.range_encode_fn : _KLPF_EncodeRangeApps
		try apps_json := EncodeFn.Call(query["apps"])
		catch as err {
				try LoggerError("KLReader", "Could not encode selected-range projection request: {1}", err.Message)
				KLPF_CompleteJob(job_key, generation, "failed")
				return false
		}
		if !KLPFWorker.jobs.Has(job_key)
				|| KLPFWorker.jobs[job_key]["generation"] != generation
				return false
		executable := A_IsCompiled ? A_ScriptFullPath : A_AhkPath
		args := A_IsCompiled
				? ["/force", "/ErrorStdOut", "--keystats-prefetch-worker", which, metrics_dir, "range", stage, _ConfigDir]
				: ["/force", "/ErrorStdOut", A_ScriptFullPath, "--keystats-prefetch-worker", which, metrics_dir, "range", stage, _ConfigDir]
		for TimingArg in KLPF_WorkerTimingArgs()
				args.Push(TimingArg)
		args.Push(query["start_date"], query["end_date"], apps_json)
		done := KLPF_OnWorkerDone.Bind(job_key, generation)
		spawn := IsObject(KLPFWorker.spawn_fn)
				? KLPFWorker.spawn_fn : ShellRunner_SpawnTreeOwned
		try handle := spawn.Call(executable, args, done)
		catch as err {
				try LoggerError("KLReader", "Could not spawn selected-range projection worker: {1}", err.Message)
				KLPF_CompleteJob(job_key, generation, "failed")
				return false
		}
		PreviousCritical := Critical("On")
		try {
				if !KLPFWorker.jobs.Has(job_key)
						|| KLPFWorker.jobs[job_key]["generation"] != generation {
						try handle.terminate()
						return false
				}
				job["handle"] := handle
		} finally {
				Critical(PreviousCritical)
		}
		try started := handle.start()
		catch as err {
				try LoggerError("KLReader", "Could not start selected-range projection worker: {1}", err.Message)
				KLPF_CompleteJob(job_key, generation, "failed")
				return false
		}
		; start() may synchronously drive the completion seam. The missing job is
		; proof that its terminal already won; never reinterpret the handle's return
		; value and emit a contradictory second terminal afterward.
		if !KLPFWorker.jobs.Has(job_key)
				return true
		if !started {
				KLPF_CompleteJob(job_key, generation, "failed")
				return false
		}
		return true
}

/**
 * Asks a worker for Ergopti Studio's « My typing » counts (mode "studio") and
 * calls on_terminal(status, stage) once: "ok" with the staged JSON, which is
 * deleted right after the call, or "failed" / "canceled" without one.
 * @param metrics_dir {String} The keystats folder (KL_MetricsDirFor).
 * @param on_terminal {Func} Called with (status, stage).
 * @returns {Boolean} Whether the worker was started.
 */
KLPF_RequestStudio(metrics_dir, on_terminal) {
		return _KLPF_RequestPrivateRead("studio", "Ergopti Studio", "ergopti_studio_ngrams", metrics_dir, [], on_terminal)
}

/**
 * Asks a worker for the hotstrings used in a range (mode "usage"), delivered as
 * KLPF_RequestStudio's read is. Its triggers are sealed when a vault is open.
 * @param metrics_dir {String} The keystats folder.
 * @param query {Map} { start_date, end_date, apps } (KLWV_NormalizeRangeRequest).
 * @param on_terminal {Func} Called with (status, stage).
 * @returns {Boolean} Whether the worker was started.
 */
KLPF_RequestHotstringUsage(metrics_dir, query, on_terminal) {
		return _KLPF_RequestPrivateRead("usage", "hotstring usage", "ergopti_metrics_range_usage", metrics_dir,
				[query["start_date"], query["end_date"], KL_JsonEncode(query["apps"])], on_terminal)
}

/**
 * Asks a worker for what the desktop widgets show (mode "widgets"), delivered as
 * KLPF_RequestStudio's read is. Its names are sealed when a vault is open.
 * @param metrics_dir {String} The keystats folder.
 * @param asked {String} WidgetReading_Ask.
 * @param today {String} YYYY-MM-DD.
 * @param on_terminal {Func} Called with (status, stage).
 * @returns {Boolean} Whether the worker was started.
 */
KLPF_RequestWidgets(metrics_dir, asked, today, on_terminal) {
		return _KLPF_RequestPrivateRead("widgets", "desktop widgets", "ergopti_metrics_range_widgets", metrics_dir, [asked, today], on_terminal)
}

; Whether a mode of the worker is a read handed to one caller, never published.
_KLPF_IsPrivateRead(Mode) {
		return Mode = "studio" || Mode = "usage" || Mode = "widgets"
}

; Starts a worker whose staged read is handed to one caller, then deleted.
; @param mode {String} The worker's mode, also the job's kind.
; @param label {String} What a log line calls this read.
; @param stage_name {String} The stage's file name prefix.
; @param extra_args {Array} Arguments after the timings.
_KLPF_RequestPrivateRead(mode, label, stage_name, metrics_dir, extra_args, on_terminal) {
		global _ConfigDir
		if A_IsSuspended || (metrics_dir = "") || !HasMethod(on_terminal, "Call") {
				KLPFWorker.last_cancel_reason := "the driver was paused"
				KLPF_InvokeTerminal(on_terminal, A_IsSuspended ? "canceled" : "failed")
				return false
		}
		if KLPF_ReloadKeepsWorkersOut() {
				KLPFWorker.last_cancel_reason := "a reload keeps workers out"
				KLPF_InvokeTerminal(on_terminal, "canceled")
				return false
		}
		job_key := mode . ":typing"
		if KLPFWorker.jobs.Has(job_key) {
				KLPF_CancelBuild(job_key)
				if KLPFWorker.jobs.Has(job_key) {
						KLPF_InvokeTerminal(on_terminal, "canceled")
						return false
				}
		}
		generation := ++KLPFWorker.generation
		stage := A_Temp . "\" . stage_name . ".stage." . KLPFWorker.process_id . "."
				. KLPFWorker.owner_id . "." . generation . ".json"
		job := Map("generation", generation, "purge", KL_MetricsPurgeGeneration(), "store", metrics_dir, "epoch", 0, "stage", stage, "handle", 0,
				"kind", mode, "mode", mode, "label", label, "on_terminal", on_terminal)
		KLPFWorker.jobs[job_key] := job
		if !KLPF_DeletePrivateStage(stage) {
				try LoggerError("KLReader", "Could not clear the {1} stage before dispatch.", label)
				KLPF_CompleteJob(job_key, generation, "failed")
				return false
		}
		executable := A_IsCompiled ? A_ScriptFullPath : A_AhkPath
		args := A_IsCompiled
				? ["/force", "/ErrorStdOut", "--keystats-prefetch-worker", "typing", metrics_dir, mode, stage, _ConfigDir]
				: ["/force", "/ErrorStdOut", A_ScriptFullPath, "--keystats-prefetch-worker", "typing", metrics_dir, mode, stage, _ConfigDir]
		for TimingArg in KLPF_WorkerTimingArgs()
				args.Push(TimingArg)
		args.Push(extra_args*)
		done := KLPF_OnWorkerDone.Bind(job_key, generation)
		spawn := IsObject(KLPFWorker.spawn_fn) ? KLPFWorker.spawn_fn : ShellRunner_SpawnTreeOwned
		try handle := spawn.Call(executable, args, done)
		catch as err {
				try LoggerError("KLReader", "Could not spawn the {1} projection worker: {2}", label, err.Message)
				KLPF_CompleteJob(job_key, generation, "failed")
				return false
		}
		PreviousCritical := Critical("On")
		try {
				if !KLPFWorker.jobs.Has(job_key) || KLPFWorker.jobs[job_key]["generation"] != generation {
						try handle.terminate()
						return false
				}
				job["handle"] := handle
		} finally {
				Critical(PreviousCritical)
		}
		try started := handle.start()
		catch as err {
				try LoggerError("KLReader", "Could not start the {1} projection worker: {2}", label, err.Message)
				KLPF_CompleteJob(job_key, generation, "failed")
				return false
		}
		; start() may drive the completion seam synchronously: a missing job already settled.
		if !KLPFWorker.jobs.Has(job_key)
				return true
		if !started {
				KLPF_CompleteJob(job_key, generation, "failed")
				return false
		}
		_KLPF_WatchStudioStage(job_key, generation)
		return true
}

; Arm the watcher that hands a private read over as soon as its stage exists.
; The worker writes the stage atomically, then saves the reader image (a whole
; copy of it, 6 to 26 s on a 1.1 GB store); the read does not wait for that save.
; The worker's exit stays the terminal when the watcher cannot be armed.
_KLPF_WatchStudioStage(job_key, generation) {
		Token := Map()
		Watch := KLPF_PollStudioStage.Bind(Token, job_key, generation)
		Token["callback"] := Watch
		try {
				Period := TimingsGet("keystats", "studio_stage_poll_ms")
				if IsObject(KLPFWorker.stage_watch_fn) {
						if !KLPFWorker.stage_watch_fn.Call(Watch, Period)
								throw Error("the stage watch scheduler refused the timer")
				} else {
						SetTimer(Watch, Period)
				}
				return true
		} catch as Err {
				Token.Delete("callback")
				try LoggerError("KLReader", "Could not watch the stage of '{1}'; the read is delivered when its worker exits: {2}.", job_key, Err.Message)
				return false
		}
}

; Stop a stage watcher. The token breaks the token -> callback -> token cycle.
_KLPF_StopStudioStageWatch(Token) {
		if !Token.Has("callback")
				return false
		Watch := Token["callback"]
		Token.Delete("callback")
		if IsObject(KLPFWorker.stage_watch_fn)
				KLPFWorker.stage_watch_fn.Call(Watch, 0)
		else
				try SetTimer(Watch, 0)
		return true
}

/**
 * One tick of a private stage watcher: delivers the read once its stage exists,
 * and keeps the worker's process handle in KLPFWorker.settling until it exits,
 * so the image save it is running completes instead of being killed with it.
 * @param Token {Map} The watcher's own token.
 * @param job_key {String} "studio:typing", "usage:typing" or "widgets:typing".
 * @param generation {Integer} The job this watcher belongs to.
 * @returns {Boolean} True when the read was delivered by this tick.
 */
KLPF_PollStudioStage(Token, job_key, generation, *) {
		; The worker's exit callback is another timer: deciding that this job is
		; still unclaimed and registering its settling owner is one transaction,
		; so whichever of the two runs second sees what the first one did.
		PreviousCritical := Critical("On")
		try {
				Live := KLPFWorker.jobs.Has(job_key)
						&& KLPFWorker.jobs[job_key]["generation"] = generation
						&& !KLPFWorker.jobs[job_key].Get("terminal_claimed", false)
				Ready := Live && IsObject(KLPFWorker.jobs[job_key]["handle"])
						&& FSExists(KLPFWorker.jobs[job_key]["stage"])
				if Ready {
						Stage := KLPFWorker.jobs[job_key]["stage"]
						KLPFWorker.settling[generation] := KLPFWorker.jobs[job_key]["handle"]
						KLPFWorker.settling_stores[generation] := KLPFWorker.jobs[job_key]["store"]
				}
		} finally {
				Critical(PreviousCritical)
		}
		if Live && !Ready
				return false
		_KLPF_StopStudioStageWatch(Token)
		if !Ready
				return false
		KLPF_CompleteJob(job_key, generation, "ok", Stage)
		return true
}

; Retire a worker whose private read was delivered before it exited. Its only
; remaining work was the reader image save, so a failure costs the next worker
; the same catch-up, never the read already shown.
; @returns {Boolean} True when the worker ended cleanly.
KLPF_SettleStudioWorker(generation, exit_code, stdout := "", stderr := "") {
		KLPFWorker.settling.Delete(generation)
		if exit_code = 0
				return true
		try LoggerWarn("KLReader", "A metrics worker failed after its read was delivered; the reader image was not saved (exit={1}): {2}", KLPF_WorkerExitText(exit_code), KLPF_WorkerDiagnostic(stdout, stderr))
		return false
}

KLPF_CancelBuild(which) {
		if !KLPFWorker.jobs.Has(which)
				return true
		job := KLPFWorker.jobs[which]
		if job.Get("terminal_claimed", false) && !job.Get("cancel_retry_pending", false) {
				; Completion keeps the registry entry through atomic publish and callback.
				; Record a suspend/replacement that interrupts that yielded region; the
				; completing owner will downgrade its terminal before delivery. Process
				; termination cannot acknowledge callback quiescence: the worker may be
				; gone while this exact job is still publishing on its terminal stack.
				job["cancel_requested"] := true
				return false
		}
		; Claim terminal ownership before terminate(): a process handle is allowed
		; to invoke done synchronously while being killed. Tree-owned terminate()
		; confirms ActiveProcesses=0; an unconfirmed result retains this exact job
		; so OnExit can refuse and retry instead of orphaning a detached worker.
		job["terminal_claimed"] := true
		job["cancel_requested"] := true
		; A previous terminate() may have returned without proving quiescence.
		; Retry that debt, but fence synchronous callbacks and nested cancellation
		; while this attempt owns the process handle.
		job["cancel_retry_pending"] := false
		HasProcessOwner := IsObject(job["handle"])
				&& HasMethod(job["handle"], "terminate")
		Terminated := !HasProcessOwner
		if HasProcessOwner
				try Terminated := job["handle"].terminate()
		if !((Terminated is Integer) && Terminated == true) {
				job["cancel_retry_pending"] := true
				_KLPF_ArmCleanupRetry()
				return false
		}
		KLPF_DeletePrivateStage(job["stage"])
		if job.Get("request", "") != ""
				KLPF_DeletePrivateStage(job["request"])
		KLPFWorker.last_cancel_reason := "the build was canceled"
		KLPF_InvokeTerminal(job["on_terminal"], "canceled")
		if KLPFWorker.jobs.Has(which)
				&& KLPFWorker.jobs[which]["generation"] = job["generation"]
				KLPFWorker.jobs.Delete(which)
		return true
}

KLPF_CancelAll() {
		Keys := []
		for JobKey in KLPFWorker.jobs
				Keys.Push(JobKey)
		AllTerminated := true
		for JobKey in Keys {
				if !KLPF_CancelBuild(JobKey)
						AllTerminated := false
		}
		; A delivered Studio read leaves its worker saving the reader image. The
		; save is atomic, so stopping it keeps the last good image on disk.
		for Generation, Handle in KLPFWorker.settling.Clone() {
				Terminated := false
				try Terminated := Handle.terminate()
				if (Terminated is Integer) && Terminated == true
						KLPFWorker.settling.Delete(Generation)
				else
						AllTerminated := false
		}
		return AllTerminated && KLPFWorker.jobs.Count = 0 && KLPFWorker.settling.Count = 0
}

KLPF_InvokeTerminal(on_terminal, status, stage := "") {
		if !IsObject(on_terminal)
				return false
		try {
				on_terminal.Call(status, stage)
				return true
		} catch Any as err {
				; AHK permits arbitrary thrown values. Contain them so the owner can
				; retire its job and stage; never serialize an arbitrary private value.
				Detail := err is Error ? err.Message : "non-Error exception"
				try LoggerError("KLReader", "Background metrics terminal callback failed (status={1}): {2}", status, Detail)
				return false
		}
}

; Whether the history was deleted since a job was asked for: its worker may have read
; what is gone.
_KLPF_PurgedSince(job) {
		return job.Get("purge", 0) != KL_MetricsPurgeGeneration()
}

; Retire any projection job exactly once. The registry entry remains published
; through atomic publication and the terminal callback so re-entrant ingest sees
; the active owner and coalesces behind it. A range callback owns its successful
; private stage only if it returns.
KLPF_CompleteJob(job_key, generation, status, stage := "") {
		global KLPF_LAST_JSON
		if !KLPFWorker.jobs.Has(job_key)
				return false
		job := KLPFWorker.jobs[job_key]
		if (job["generation"] != generation)
				return false
		if job.Get("terminal_claimed", false)
				return false
		job["terminal_claimed"] := true

		owned_stage := job["stage"]
		if (status = "ok" || status = "incomplete")
						&& ((stage = "") || (stage != owned_stage) || !FSExists(owned_stage))
				status := "failed"

		CancelReason := ""
		if (status = "ok" || status = "incomplete") && IsObject(job.Get("foreground", 0))
				&& !KLPF_ForegroundProjectionSourceCurrent(job["foreground"]) {
				status := "canceled"
				CancelReason := "the foreground window, its title or the ledger changed during the build"
		}
		if (status = "ok" || status = "incomplete") && _KLPF_PurgedSince(job) {
				status := "canceled"
				CancelReason := "the history was deleted during the build"
		}

		delivery_stage := ""
		if (status = "incomplete") {
				; A partial read is shown by the window that asked for it, never
				; published as the reusable snapshot nor kept in RAM, so the next
				; dashboard open reads the history again.
				delivery_stage := owned_stage
		} else if (status = "ok") {
				if (job["kind"] = "range" || job["kind"] = "delta" || _KLPF_IsPrivateRead(job["kind"])) {
						delivery_stage := owned_stage
				} else {
						publish := IsObject(KLPFWorker.publish_fn) ? KLPFWorker.publish_fn : KLPF_MoveAtomic
						published := false
						try published := publish.Call(owned_stage, job["destination"])
						catch as err
								try LoggerError("KLReader", "Background metrics publish threw for '{1}': {2}", job_key, err.Message)
						if !published {
								status := "failed"
								try LoggerError("KLReader", "Background metrics projection could not publish '{1}'.", job_key)
						} else if IsSet(KLPF_LAST_JSON) && KLPF_LAST_JSON.Has(job["destination"]) {
								; The worker replaced disk outside this process. Retire only that
								; store's older RAM image before terminal delivery prefers it.
								KLPF_LAST_JSON.Delete(job["destination"])
						}
						; A purge can come in while the file is moved: what it removes is not put back
						if published && _KLPF_PurgedSince(job) {
								KLPF_DeletePrivateStage(job["destination"])
								status := "canceled"
								CancelReason := "the history was deleted during the publication"
						}
				}
		}
		; File publication can yield to Suspend or a newer explicit request. Keep
		; the old owner discoverable for that whole region, then honor cancellation
		; before any UI callback is allowed to publish stale work.
		; Suspension defers delivery, but must retain a worker's invalidation
		; result so resume can rebuild the history instead of forgetting it.
		if job.Get("cancel_requested", false) || (A_IsSuspended && status != "full_required") {
				if CancelReason == ""
						CancelReason := job.Get("cancel_requested", false)
								? "a cancellation arrived during publication" : "the driver was paused"
				status := "canceled"
		}
		; Only a paused driver makes the worker report "canceled" on its own.
		if status = "canceled"
				KLPFWorker.last_cancel_reason := CancelReason != "" ? CancelReason : "the driver was paused"
		if (status != "ok" && status != "incomplete")
				KLPF_DeletePrivateStage(owned_stage)
		if job.Get("request", "") != ""
				KLPF_DeletePrivateStage(job["request"])
		delivered := KLPF_InvokeTerminal(job["on_terminal"], status, delivery_stage)
		; Delta delivery is synchronous: the recipient reads its captured stage
		; before returning. Unlike range fetches, it never transfers file ownership;
		; neither does an incomplete snapshot, which is read the same way.
		if ((job["kind"] = "delta") || _KLPF_IsPrivateRead(job["kind"]) || (job["kind"] = "range" && !delivered)
						|| (job["kind"] = "prefetch" && status = "incomplete")) && (delivery_stage != "")
				KLPF_DeletePrivateStage(delivery_stage)
		if KLPFWorker.jobs.Has(job_key)
				&& KLPFWorker.jobs[job_key]["generation"] = generation
				KLPFWorker.jobs.Delete(job_key)
		return delivered
}

KLPF_OnWorkerDone(which, generation, exit_code, stdout, stderr) {
		if KLPFWorker.settling.Has(generation) {
				settled := KLPF_SettleStudioWorker(generation, exit_code, stdout, stderr)
				if KLPFWorker.settling_stores.Has(generation)
						_KLPF_LookForPurges(KLPFWorker.settling_stores.Delete(generation))
				return settled
		}
		if !KLPFWorker.jobs.Has(which)
				return
		job := KLPFWorker.jobs[which]
		if (job["generation"] != generation)
				return
		; It may have read a purge that this job and the others began before
		if job.Has("store")
				_KLPF_LookForPurges(job["store"])
		if !KLPFWorker.jobs.Has(which) || KLPFWorker.jobs[which] != job
				return
		stage := job["stage"]
		status := A_IsSuspended ? "canceled" : ((exit_code != 0) || !FSExists(stage) ? "failed" : "ok")
		if exit_code = KLPFWorker.FULL_REQUIRED_EXIT_CODE
				&& job["kind"] = "delta" && job.Get("request", "") != ""
				status := "full_required"
		if exit_code = KLPFWorker.INCOMPLETE_EXIT_CODE && !A_IsSuspended && FSExists(stage)
				status := "incomplete"
		if (status = "failed")
				try LoggerWarn("KLReader", "Background metrics projection failed for '{1}' (exit={2}): {3}", which, KLPF_WorkerExitText(exit_code), KLPF_WorkerDiagnostic(stdout, stderr))
		if (status = "ok" || status = "incomplete")
				KLPF_NoteReadCompleteness(which . ":" . job.Get("mode", "range"), status = "ok",
						KLPF_WorkerDiagnostic(stdout, stderr))
		KLPF_CompleteJob(which, generation, status, stage)
}

; A list that cannot be read leaves the read that ended as it is, and is read again.
_KLPF_LookForPurges(store) {
		try KL_FinishForeignPurges(store)
		catch as err
				LoggerError("KLReader", "The purges of the other devices could not be looked for: {1}.", err.Message)
}

; Pair the warning of an incomplete history read with the info of the first
; complete read of the same kind after it. The worker owns no logger, so the
; resident logs both; repeats of either are not logged again.
; @param ReadKind {String} Job key and mode, such as "typing:full".
; @param Complete {Boolean} Whether the worker read every query.
; @param Diagnostic {String} The worker's one-line account of refused queries.
; @returns {Boolean} True when a line was logged.
KLPF_NoteReadCompleteness(ReadKind, Complete, Diagnostic := "") {
		if Complete {
				if !KLPFWorker.incomplete_reads.Has(ReadKind)
						return false
				KLPFWorker.incomplete_reads.Delete(ReadKind)
				try LoggerInfo("KLReader", "Metrics history read '{1}' is complete again; the dashboard shows the whole history.", ReadKind)
				return true
		}
		if KLPFWorker.incomplete_reads.Has(ReadKind)
				return false
		KLPFWorker.incomplete_reads[ReadKind] := true
		try LoggerWarn("KLReader", "Metrics history read '{1}' was incomplete; the dashboard shows the partial counts, not cached: {2}", ReadKind, Diagnostic)
		return true
}

; Condense the worker's captured output into one log-safe line. The worker is
; detached and owns no log file, so this transcript — its refusal message, or
; the AutoHotkey load error /ErrorStdOut redirects here — is the only account of
; why a projection died. Without it exit={2} names a number and nothing else.
; @param stdout {String} Captured standard output (stderr is folded into it).
; @param stderr {String} Captured standard error, when the transport splits it.
; @returns {String} A single-line diagnostic, never empty.
KLPF_WorkerDiagnostic(stdout := "", stderr := "") {
		static MAX_CHARS := 400
		captured := Trim(stdout . ((stdout != "" && stderr != "") ? " " : "") . stderr,
				" `t`r`n")
		if (captured = "")
				return "no output captured"
		captured := Trim(RegExReplace(captured, "[\r\n]+", " "))
		return StrLen(captured) > MAX_CHARS
				? SubStr(captured, -MAX_CHARS) : captured
}

; Name a worker exit code. A Windows crash ends the process with an NTSTATUS
; and no output: exit=3221226525 (0xC000041D) said nothing on 2026-12-14 21:12,
; when the same night's next failure was the worker's MemoryError.
; @param exit_code {Integer} The worker's exit code.
; @returns {String} The decimal code, with its hex NTSTATUS and name for a crash.
KLPF_WorkerExitText(exit_code) {
		static CRASHES := Map(
				0xC0000005, "access violation",
				0xC0000017, "out of memory",
				0xC00000FD, "stack overflow",
				0xC000012D, "commit limit reached: out of memory and page file",
				0xC0000409, "fail-fast exception",
				0xC000041D, "unhandled exception inside a Windows callback, such as a failed allocation")
		if !(exit_code is Integer) || exit_code < 0xC0000000 || exit_code > 0xFFFFFFFF
				return String(exit_code)
		return Format("{1} = 0x{2:08X}, a crash: {3}", exit_code, exit_code,
				CRASHES.Get(exit_code, "unnamed NTSTATUS"))
}

; Refuse a malformed worker invocation with exit code 2, after writing the
; reason to standard output. The detached worker owns no log file, so the
; parent's captured transcript is the only place this can be read; the spawn
; passes /ErrorStdOut for the same reason.
; @param reason {String} Why the argument vector was rejected.
KLPF_WorkerRefuse(reason) {
		try FileAppend("keystats-prefetch-worker: " . reason . "`n", "*")
		ExitApp(2)
}

; Refuses a mode that was given too few arguments.
KLPF_WorkerNeeds(mode, count, received) {
		KLPF_WorkerRefuse(mode . " mode expects at least " . count . " arguments after the flag, received " . received)
}

; Render a caught worker failure without disclosing Exception.Message, Extra,
; arguments, SQL, paths, app names or typed text. The detached process has no
; logger ownership; its one-line stdout transcript is intentionally structural.
KLPF_WorkerFailureDiagnostic(phase, failure := 0) {
		; A closed refusal reason (a String this module authored) names itself.
		failure_type := IsObject(failure) ? Type(failure)
				: (failure is String && failure != "") ? failure : "failure"
		location := ""
		if failure is Error {
				file_name := ""
				try SplitPath(failure.File, &file_name)
				line := 0
				try line := Integer(failure.Line)
				if (file_name != "" && line > 0)
						location := " at " . file_name . ":" . line
		}
		return "keystats-prefetch-worker: " . phase . " failed ("
				. failure_type . location . ").`n"
}

; The optional writer is a narrow test seam. Production writes only to the
; captured worker stream, never to the central logger the resident owns.
KLPF_WorkerReportFailure(phase, failure := 0, WriteFn := 0) {
		line := KLPF_WorkerFailureDiagnostic(phase, failure)
		if HasMethod(WriteFn, "Call") {
				WriteFn.Call(line)
				return
		}
		try FileAppend(line, "*")
}

KLPF_WorkerFail(stage, phase, failure := 0) {
		KLPF_WorkerReportFailure(phase, failure)
		try FileDelete(stage)
		ExitApp(1)
}

; End a worker whose staged read is partial. The one-line transcript names the
; refused queries structurally; the resident logs it and never publishes the
; stage, so the next dashboard open reads the history again.
; @param Refused {Array} Result of KLR_EndPartialRead, never empty here.
KLPF_WorkerExitIncomplete(Refused) {
		try FileAppend("keystats-prefetch-worker: incomplete read ("
				. KLR_DescribePartialRead(Refused) . ").`n", "*")
		ExitApp(KLPFWorker.INCOMPLETE_EXIT_CODE)
}

; Add the incomplete flag the shared page reads to a JSON object.
; @param Json {String} An encoder-owned JSON object.
; @returns {String} The same object with "incomplete":true as its last member.
KLPF_MarkJsonIncomplete(Json) {
		if SubStr(Json, -1) != "}"
				throw ValueError("An incomplete read can only be flagged on a JSON object.")
		return SubStr(Json, 1, StrLen(Json) - 1) . (Json = "{}" ? "" : ",") . '"incomplete":true}'
}

; Persist the reader image a deferring worker built only when its read was
; complete; an incomplete read leaves the last good cache for the next worker.
; @param Complete {Boolean} Whether every projection query was answered.
; @returns {Boolean} True when an image was saved.
KLPF_SettleReaderCache(Complete) {
		if Complete
				return KLR_CacheCommitDeferredSave()
		KLR_CacheDropDeferredSave()
		return false
}

; Runs in the detached /force instance.  It exits before the normal boot block,
; so it never registers a hook, hotkey, timer, tray menu, or WebView callback.
KLPF_WorkerMain() {
		flag := KLPF_WorkerFlagIndex()
		if !flag
				return false
		; The payload is read relative to the flag, never from a fixed A_Args[1].
		; Which command-line switches an AutoHotkey host consumes differs between
		; the .ahk and compiled entry points, and a single unconsumed switch would
		; otherwise shift every field and refuse a perfectly valid request.
		if (A_Args.Length < flag + 11)
				KLPF_WorkerRefuse("expected at least 11 arguments after "
						. "--keystats-prefetch-worker (index " . flag . "), received "
						. (A_Args.Length - flag) . " of " . A_Args.Length)
		; The reader image is mapped whole: on a PC short of memory, its pages
		; leave before those of the driver, which a key would wait for.
		if !PLC_LowerMemoryPriority()
				KLPF_WorkerReportFailure("memory priority", "Win32 " . A_LastError)
		which := A_Args[flag + 1]
		metrics_dir := A_Args[flag + 2]
		mode := A_Args[flag + 3]
		stage := A_Args[flag + 4]
		global _ConfigDir, _AhkSubDir
		_ConfigDir := A_Args[flag + 5]
		_AhkSubDir := "autohotkey\"
		; Declare the ownership the reader's durable cache depends on: this
		; process publishes one staged file and exits, so its projection handle
		; has no other observer and its finished image is safe to persist for the
		; next worker. The resident driver must never claim this — its handle
		; carries live-walker deltas that data.sql alone cannot reproduce.
		KLRCache.disposable := true
		; The image is persisted only after a complete read (see KLPF_SettleReaderCache).
		KLRCache.defer_saves := true
		phase := "timing decode"
		try {
				KLWConst.MAX_KEYSTROKE_DELAY_MS := Integer(A_Args[flag + 6])
				KLWConst.THINK_PAUSE_MS := Integer(A_Args[flag + 7])
				KLWConst.BURST_GAP_MS := Integer(A_Args[flag + 8])
				KLWConst.SESSION_GAP_MS := Integer(A_Args[flag + 9])
				KLWConst.AUTO_REPEAT_MAX_DELAY_MS := Integer(A_Args[flag + 10])
				KLWConst.HOLD_THRESHOLD_MS := Integer(A_Args[flag + 11])
				phase := "projection"
				if (which != "typing" && which != "apps") || (mode != "full" && mode != "live" && mode != "manifest" && mode != "range" && !_KLPF_IsPrivateRead(mode))
						KLPF_WorkerRefuse("unsupported dashboard/mode pair")
				; This process reads the rows the driver sealed
				phase := "vault"
				KL_Vault_Init(metrics_dir, AppFoldersRoot())
				KL_Vault_Load(true)
				phase := "projection"
				if mode != "range" && !_KLPF_IsPrivateRead(mode) && A_Args.Length >= flag + 13 {
						Snapshot := JsonParse(A_Args[flag + 13])
						if !KLR_ForegroundSnapshotValid(Snapshot)
								throw ValueError("Detached foreground snapshot is invalid.")
						CapturedForeground := Snapshot
				}
				if (mode = "studio") {
						; Ergopti Studio's « My typing » counts: read only, nothing published
						; but this private stage, which the resident hands to the page.
						phase := "projection"
						db := KLR_BuildDatabase(metrics_dir)
						if !db
								KLPF_WorkerFail(stage, phase)
						if !KLPF_WriteAtomic(stage, KLR_BuildStudioNgramsJson(db, KLR_StudioContract()))
								KLPF_WorkerFail(stage, phase)
						; The resident hands the stage over as soon as it exists
						; (KLPF_PollStudioStage); the image save below runs after.
						; A failed save never deletes that stage: the resident may be
						; reading it, and it owns its cleanup either way.
						phase := "snapshot"
						try KLPF_SettleReaderCache(true)
						catch as Err {
								KLPF_WorkerReportFailure(phase, Err)
								ExitApp(1)
						}
				} else if (mode = "usage") {
						phase := "projection"
						if (A_Args.Length < flag + 14)
								KLPF_WorkerNeeds(mode, 14, A_Args.Length - flag)
						apps := KL_JsonDecode(A_Args[flag + 14])
						if !(apps is Array)
								KLPF_WorkerRefuse("usage mode received a non-array app filter")
						db := KLR_BuildDatabase(metrics_dir)
						if !db
								KLPF_WorkerFail(stage, phase)
						if !KLPF_WriteAtomic(stage, KLR_BuildHotstringUsageJson(db, A_Args[flag + 12], A_Args[flag + 13], apps))
								KLPF_WorkerFail(stage, phase)
						phase := "snapshot"
						try KLPF_SettleReaderCache(true)
						catch as Err {
								KLPF_WorkerReportFailure(phase, Err)
								ExitApp(1)
						}
				} else if (mode = "widgets") {
						phase := "projection"
						if (A_Args.Length < flag + 13)
								KLPF_WorkerNeeds(mode, 13, A_Args.Length - flag)
						db := KLR_BuildDatabase(metrics_dir)
						if !db
								KLPF_WorkerFail(stage, phase)
						if !KLPF_WriteAtomic(stage, WidgetReading_BuildJson(db, A_Args[flag + 12], A_Args[flag + 13]))
								KLPF_WorkerFail(stage, phase)
						phase := "snapshot"
						try KLPF_SettleReaderCache(true)
						catch as Err {
								KLPF_WorkerReportFailure(phase, Err)
								ExitApp(1)
						}
				} else if (mode = "range") {
						phase := "range projection"
						if (A_Args.Length < flag + 14)
								KLPF_WorkerNeeds(mode, 14, A_Args.Length - flag)
						apps := KL_JsonDecode(A_Args[flag + 14])
						if !(apps is Array)
								KLPF_WorkerRefuse("range mode received a non-array app filter")
						db := KLR_BuildDatabase(metrics_dir)
						if !db
								KLPF_WorkerFail(stage, phase)
						Refused := []
						KLR_BeginPartialRead()
						SnapshotDay := FormatTime(A_Now, "yyyy-MM-dd")
						try {
								RangeJson := KLR_BuildRangeSplitTodayJson(db, A_Args[flag + 12], A_Args[flag + 13], apps, SnapshotDay)
								RangeJson := KLPF_RangeJsonWithDay(RangeJson, SnapshotDay)
						}
						finally Refused := KLR_EndPartialRead()
						if Refused.Length
								RangeJson := KLPF_MarkJsonIncomplete(RangeJson)
						if !KLPF_WriteAtomic(stage, RangeJson)
								KLPF_WorkerFail(stage, phase)
						KLPF_SettleReaderCache(Refused.Length = 0)
						if Refused.Length
								KLPF_WorkerExitIncomplete(Refused)
				} else {
						phase := "projection"
						; A cold rebuild of a large store publishes what it rebuilt so far.
						Publisher := KLPFRebuildPublisher(metrics_dir)
						KLRRebuild.observer := Publisher
						KLRRebuild.index_observer := Publisher
						if A_Args.Length >= flag + 12 && A_Args[flag + 12] != "" {
								RequestFile := FileOpen(A_Args[flag + 12], "r", "UTF-8")
								try RequestJson := RequestFile.Read(KLPFWorker.MAX_SEED_HEADER_CHARS + 1)
								finally RequestFile.Close()
								if StrLen(RequestJson) > KLPFWorker.MAX_SEED_HEADER_CHARS
										throw Error("Metrics history request exceeds the size limit.")
								Outcome := KLPF_BuildAndWriteToPath(which, metrics_dir, stage, "", mode,
										JsonParse(RequestJson), &Refused, CapturedForeground?)
						} else {
								Outcome := KLPF_BuildAndWriteToPath(which, metrics_dir, stage, "", mode, , &Refused, CapturedForeground?)
						}
						if (Outcome is String) && Outcome = "full_required"
								ExitApp(KLPFWorker.FULL_REQUIRED_EXIT_CODE)
						if !Outcome
								KLPF_WorkerFail(stage, phase, KLPFWorker.last_projection_refusal)
						; The finished snapshot supersedes every rebuild preview, even a
						; partial read of it: the rebuild itself is over.
						Publisher.Retire()
						if (Outcome is String) && Outcome = "incomplete"
								KLPF_WorkerExitIncomplete(Refused)
				}
		} catch as Err {
				KLPF_WorkerFail(stage, phase, Err)
		}
		ExitApp(0)
}





; ===============================
; ===============================
; ======= 2/ Public entry =======
; ===============================
; ===============================

; Build and write the prefetch blob for the named dashboard. Returns true
; on success, false on a rejected build/write. A refused SQLite query makes the
; read incomplete; such a read is refused here, leaving the previous file intact
; instead of replacing it with a partial payload. Other projection errors
; propagate to the worker's failure boundary before publication.
; mode: "full" (default) — manifest + n-grams + range data.
;       "manifest" — skip n-grams. Used by the fast 500 ms flush tick
;       so the dashboard’s KPI counters update near-instantly without
;       paying the ~2-3 s n-gram projection + ~1 s JSON encode cost.
KLPF_BuildAndWrite(which, metrics_dir, dbg := "", mode := "full") {
		if which = "typing" && mode != "full"
				throw ValueError("Reusable typing snapshots require full mode")
		return KLPF_BuildAndWriteToPath(which, metrics_dir, KLPF_PrefetchPath(which, metrics_dir), dbg, mode)
}

; Returns true after publication, false on build/write failure, "incomplete"
; after writing a partial read that its window shows but nobody publishes, or
; the explicit "full_required" outcome when a supplied checkpoint cannot admit
; this delta.
; @param Refused {VarRef} Receives the refused queries of the read, empty when complete.
; Records the closed reason a projection refused with.
; @returns {Boolean} false, the projection's result.
_KLPF_RefuseProjection(Reason) {
		KLPFWorker.last_projection_refusal := Reason
		return false
}

KLPF_BuildAndWriteToPath(which, metrics_dir, path, dbg := "", mode := "full", HistorySeed := unset,
		&Refused := unset, CapturedForeground := unset) {
		Refused := []
		KLPFWorker.last_projection_refusal := ""
		if (dbg = "") {
				try DirCreate(LoggerLogsDir())
				dbg := LoggerLogsDir() . "prefetch_debug.log"
		}
		KLPF_DbgWrite(dbg, "=== " . A_Now . " — which=" . which . " mode=" . mode)
		t0 := A_TickCount

		db := KLR_BuildDatabase(metrics_dir)
		if !db {
				KLPF_DbgWrite(dbg, "FAIL: KLR_BuildDatabase returned 0")
				try LoggerError("KLReader", "Metrics DB build failed (winsqlite3.dll/schema.sql/data.sql) — dashboard '{1}' shows no data.", which)
				KLPF_SettleReaderCache(false)
				return _KLPF_RefuseProjection("the metrics database could not be built"
						. (KLRCache.schema_refusal != "" ? ": " . KLRCache.schema_refusal : ""))
		}
		t_db := A_TickCount
		KLPF_DbgWrite(dbg, "PERF db=" . (t_db - t0) . "ms")

		blob := Map()
		seed := 0
		FullRequired := false
		; A refused query leaves its rows out and marks its dashboard part; every
		; other query keeps its exact counts (see ../reader/partial.ahk).
		PreviousProjection := KLRForegroundProjection.worker_snapshot
		KLR_BeginPartialRead()
		try {
				; Rebuild previews precede this scope and never receive an unfenced live interval.
				if IsSet(CapturedForeground)
						KLRForegroundProjection.worker_snapshot := CapturedForeground
				; Cheap sanity probe — count agg_app_day rows so we know the data
				; actually landed. SQLite_Query returns Array<Map>.
				rows := KLR_ProjectionQuery(db, "SELECT COUNT(*) AS n FROM agg_app_day", "manifest", "probe")
				n := (rows.Length > 0 && rows[1].Has("n")) ? rows[1]["n"] : "?"
				KLPF_DbgWrite(dbg, "agg_app_day row count = " . n)
				if (which = "typing") {
						SnapshotDay := FormatTime(A_Now, "yyyy-MM-dd")
						seed := KLPF_CaptureHistorySeed(metrics_dir, SnapshotDay)
						FullRequired := mode != "full" && IsSet(HistorySeed)
								&& !KLPF_HistorySeedAllowsDelta(HistorySeed, seed)
						if !FullRequired
								blob := KLPF_BuildTyping(db, mode, mode = "full", SnapshotDay, true)
				} else if (which = "apps") {
						blob := KLPF_BuildApps(db, true, KL_AppCat_StoreDir())
				}
		} finally {
				try Refused := KLR_EndPartialRead()
				finally KLRForegroundProjection.worker_snapshot := PreviousProjection
		}
		if FullRequired {
				; Nothing was read: the image itself is sound and serves the full build.
				KLPF_SettleReaderCache(true)
				return "full_required"
		}
		Incomplete := Refused.Length > 0
		if Incomplete {
				KLPF_DbgWrite(dbg, "INCOMPLETE read: " . KLR_DescribePartialRead(Refused))
				if KLR_PartialReadMissed(Refused, "manifest")
						blob["metrics_manifest_incomplete"] := true
				if KLR_PartialReadMissed(Refused, "range")
						blob["__klpf_range_incomplete"] := true
		}
		t_proj := A_TickCount
		KLPF_DbgWrite(dbg, "PERF projection=" . (t_proj - t_db) . "ms")

		json := KLPF_SerializeBlob(blob)
		if seed is Map {
				; The receipt and payload share one atomic publication. A bounded
				; first-line read avoids decoding the entire historical dictionary.
				Header := '{"_history_seed":' . KL_JsonEncode(seed) . ","
				if StrLen(Header) > KLPFWorker.MAX_SEED_HEADER_CHARS
						throw Error("Metrics history seed exceeds the header size limit.")
				json := Header . "`n" . SubStr(json, 2)
		}
		t_json := A_TickCount
		KLPF_DbgWrite(dbg, "PERF json_encode=" . (t_json - t_proj) . "ms len=" . StrLen(json))

		; Resolve identity before publication can commit. RAM must follow successful
		; disk publication, never expose bytes from a refused atomic replacement.
		global KLPF_LAST_JSON
		cache_key := KLPF_PrefetchPath(which, metrics_dir)
		if Incomplete && (path = cache_key) {
				; The reusable snapshot is every later open's first paint: a partial
				; read must never become it, or the next open would not read again.
				KLPF_DbgWrite(dbg, "REFUSED: an incomplete read cannot replace the published snapshot")
				KLPF_SettleReaderCache(false)
				return _KLPF_RefuseProjection("an incomplete read cannot replace the published snapshot")
		}
		written := KLPF_WriteAtomic(path, json)
		if written && !Incomplete && !(which = "typing" && mode != "full") {
				if !IsSet(KLPF_LAST_JSON)
						KLPF_LAST_JSON := Map()
				KLPF_LAST_JSON[cache_key] := json
		}
		KLPF_SettleReaderCache(!Incomplete)
		t_write := A_TickCount
		KLPF_DbgWrite(dbg, "PERF write=" . (t_write - t_json) . "ms total=" . (t_write - t0) . "ms")
		if !written
				return _KLPF_RefuseProjection("the snapshot could not be written atomically")
		return Incomplete ? "incomplete" : true
}

; Encode a dashboard blob, splicing the SQL-built JSON members it carries.
; @param blob {Map} Output of KLPF_BuildTyping or KLPF_BuildApps; consumed.
; @returns {String} The dashboard JSON document.
KLPF_SerializeBlob(blob) {
		; Extract trusted SQL JSON before encoding metadata. Attach it only at
		; the encoder-owned object boundary, never by searching user-controlled keys.
		today_json_raw := ""
		today_partial_types_json := ""
		today_date_json := ""
		prefetch_json_raw := ""
		manifest_json_raw := ""
		if blob.Has("__klpf_manifest_json") {
				manifest_json_raw := blob["__klpf_manifest_json"]
				blob.Delete("__klpf_manifest_json")
		}
		if blob.Has("__klpf_prefetch_json") {
				prefetch_json_raw := blob["__klpf_prefetch_json"]
				blob.Delete("__klpf_prefetch_json")
		}
		if blob.Has("__klpf_today_json") {
				today_json_raw := blob["__klpf_today_json"]
				if blob.Has("_prefetch_data") && blob["_prefetch_data"] is Map {
						TodayMeta := blob["_prefetch_data"]
						if TodayMeta.Has("today_partial_types")
								today_partial_types_json := KL_JsonEncode(TodayMeta["today_partial_types"])
						if TodayMeta.Has("today_date")
								today_date_json := KL_JsonEncode(TodayMeta["today_date"])
				}
				blob.Delete("__klpf_today_json")
				blob.Delete("_prefetch_data")
		}
		; The n-gram range data of an incomplete read says so inside _prefetch_data,
		; where the shared page reads it for each part it receives.
		range_incomplete := blob.Has("__klpf_range_incomplete")
		if range_incomplete {
				blob.Delete("__klpf_range_incomplete")
				if prefetch_json_raw != ""
						prefetch_json_raw := KLPF_MarkJsonIncomplete(prefetch_json_raw)
				else if today_json_raw = "" && blob.Has("_prefetch_data") && blob["_prefetch_data"] is Map
						blob["_prefetch_data"]["incomplete"] := true
				else if today_json_raw = ""
						throw Error("An incomplete n-gram read produced no range data to flag.")
		}
		json := KL_JsonEncode(blob)
		if (manifest_json_raw != "")
				json := SubStr(json, 1, StrLen(json) - 1)
						. ',"metrics_manifest":' . manifest_json_raw . "}"
		if (prefetch_json_raw != "") {
				; Append the owned property at our encoder's object boundary. Searching
				; for a sentinel would also replace matching application names or keys.
				json := SubStr(json, 1, StrLen(json) - 1)
						. ',"_prefetch_data":' . prefetch_json_raw . "}"
		}
		if (today_json_raw != "") {
				json := SubStr(json, 1, StrLen(json) - 1)
						. ',"_prefetch_data":{"today":' . today_json_raw
						. (today_partial_types_json != "" ? ',"today_partial_types":' . today_partial_types_json : "")
						. (today_date_json != "" ? ',"today_date":' . today_date_json : "")
						. (range_incomplete ? ',"incomplete":true' : "") . "}}"
		}
		return json
}

; Attach owned calendar provenance without decoding the encoded token dictionaries.
KLPF_RangeJsonWithDay(Json, SnapshotDay) {
		return SubStr(Json, 1, StrLen(Json) - 1) . ',"today_date":' . KL_JsonEncode(SnapshotDay) . "}"
}

; Read only the small provenance header; legacy snapshots have no trusted seed.
KLPF_ReadHistorySeed(Path) {
		SeedFile := FileOpen(Path, "r", "UTF-8")
		try Prefix := SeedFile.Read(KLPFWorker.MAX_SEED_HEADER_CHARS + 1)
		finally SeedFile.Close()
		return KLPF_ParseHistorySeedPrefix(Prefix)
}

KLPF_ParseHistorySeedPrefix(Prefix) {
		if SubStr(Prefix, 1, 17) != '{"_history_seed":'
				return 0
		Boundary := InStr(Prefix, "`n")
		if !Boundary || Boundary > KLPFWorker.MAX_SEED_HEADER_CHARS + 1
				|| SubStr(Prefix, Boundary - 1, 1) != ","
				throw Error("Metrics snapshot provenance header is truncated or oversized.")
		Header := JsonParse(SubStr(Prefix, 1, Boundary - 2) . "}")
		if Header.Count != 1 || !(Header["_history_seed"] is Map)
				throw Error("Metrics snapshot provenance header is malformed.")
		return Header["_history_seed"]
}

; Diagnostic sink for the prefetch worker. Fixed-name logs cannot join the
; dated logger purge, so the central logger retains one capped archive instead.
; @param path {String} Destination log file.
; @param line {String} Line to append, without a trailing newline.
KLPF_DbgWrite(path, line, MaxBytes := 0) {
		return LoggerAppendBoundedDebug(path, line, MaxBytes)
}

; Reap scratch files stranded next to ``path`` by a run that was killed between
; the staged write and the rename. Deliberately a local twin of ../keystats.ahk's
; _KL_ReapStaleTemps rather than a shared call: tests/run_all.ahk loads this
; module WITHOUT ../keystats.ahk, so a cross-file dependency would be a load-time
; failure in the suite. The file already keeps its own MOVEFILE_* statics and
; its own KLPF_MoveAtomic for the same reason.
; @param path {String} Final destination path whose siblings are scanned.
; @param MaxAgeMs {Integer} Minimum age, in ms, before a scratch file is reaped.
_KLPF_ReapStaleTemps(path, MaxAgeMs) {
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

KLPF_WriteAtomic(path, content) {
		; Publish the tmp file onto ``path`` with the same atomic-rename primitive
		; KL_WriteAtomic (../keystats.ahk) uses: MoveFileExW(MOVEFILE_REPLACE_EXISTING
		; | MOVEFILE_WRITE_THROUGH) is a kernel-level directory-entry swap with NO
		; absent-file window. The previous delete-then-move sequence left
		; a gap where the destination did not exist — a dashboard fetch('./prefetch.json')
		; landing between the two saw a 404, and an AV/indexer transiently holding
		; the freshly-deleted name made the move fail with no retry, stranding the
		; page on stale data. We retry the rename once to ride out a transient AV /
		; indexer lock before giving up.
		;
		; The tmp write stays UTF-8-RAW (no BOM): the JSON is fetched and parsed by
		; the dashboard, and we never want a BOM in the served blob. The function
		; keeps its boolean contract — false leaves the previous prefetch file
		; intact so the page degrades to old data rather than to an empty state.
		; Same per-invocation scratch name as KL_WriteAtomic, and for the same
		; reason: a fixed ``path . ".tmp"`` is a shared resource, and RETRY_DELAY_MS
		; below is a yield point that lets another thread enter, publish its own
		; staged file and consume the name out from under the sleeping caller. That
		; writer then renames a file that no longer exists, or two writers interleave
		; their FileAppend and publish spliced JSON to the dashboard.
		static MOVEFILE_REPLACE_EXISTING := 0x1
		static MOVEFILE_WRITE_THROUGH    := 0x8
		static FLAGS := MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH
		static RETRY_DELAY_MS            := 50
		; Age delays orphan cleanup; the producer-window check protects slow writes.
		static WriteSeq := 0

		WriteSeq += 1
		; A_ScriptHwnd rather than a GetCurrentProcessId DllCall: unique per process
		; all the same, and it keeps the OS-call purity ratchet at its baseline.
		tmp := path . "." . A_ScriptHwnd . "-" . WriteSeq . ".tmp"
		_KLPF_ReapStaleTemps(path, StaleTempAgeMs())
		; MoveFileExW protects the directory entry, not the staged bytes. A
		; short write would otherwise publish syntactically valid but truncated
		; dashboard JSON after its atomic rename. Keep the prior blob when the
		; durable, byte-exact stage cannot be proven.
		if !FSWriteDurable(tmp, content)
				return false
		if !FSUtf8ExactMatches(tmp, content) {
				try FileDelete(tmp)
				return false
		}

		if !KLPF_MoveAtomic(tmp, path, FLAGS) {
				Sleep RETRY_DELAY_MS
				if !KLPF_MoveAtomic(tmp, path, FLAGS) {
						try FileDelete(tmp)
						return false
				}
		}
		return true
}

KLPF_MoveAtomic(source, destination, flags := unset) {
		static MOVEFILE_REPLACE_EXISTING := 0x1
		static MOVEFILE_WRITE_THROUGH := 0x8
		if !IsSet(flags)
				flags := MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH
		return DllCall("Kernel32\MoveFileExW", "Str", source, "Str", destination,
				"UInt", flags, "Int") != 0
}





; ========================================
; ========================================
; ======= 3/ Typing dashboard blob =======
; ========================================
; ========================================

; Manifest cache: historical days never change once persisted, so we keep
; the full projection and only re-query today's row on live ticks. Drops
; the per-tick manifest cost from ~150 ms to ~20 ms.
global KLPF_MANIFEST_CACHE := unset

; Collapse a manifest's date x app grid into the SET of app names the SQL filter
; needs. The manifest lists every app once PER DAY, but the consumers splice the
; result into an ``app IN (...)`` clause that KLR_BuildTodayIdxJson re-parses in
; eleven SELECTs on every ingest tick, so a duplicate member costs SQL text and
; SQLite parse time while selecting exactly the same rows — and the count grows
; with days-of-history x apps, forever, because nothing prunes agg_app_day. This
; is one helper rather than two inline loops because the "live" and "full"
; branches below each carried a copy and only the "full" one de-duplicated.
; @param manifest {Map} manifest[date][app] grid as returned by KLR_ReadManifest.
; @return {Array} Sorted, de-duplicated app names, excluding Unknown and system pseudo-apps.
KLPF_UniqueAppsFromManifest(manifest) {
		apps_set  := Map()
		apps_list := []
		for _, day_data in manifest {
				for app_key, _ in day_data {
						if (app_key == "_sys" || app_key == "_system")
								continue
						app_name := KLR_ManifestAppLabel(app_key)
						if (app_name = "Unknown")
								continue
						if !apps_set.Has(app_name) {
								apps_set[app_name] := true
								apps_list.Push(app_name)
						}
				}
		}
		KLPF_SortInPlace(apps_list)
		return apps_list
}

KLPF_BuildTyping(db, mode := "full", CompleteSnapshot := false, SnapshotDay := "", EncodeManifest := false) {
		global KLPF_MANIFEST_CACHE, KLR_NGRAM_TYPE_TABLE, KLR_NGRAM_LIVE_TABLE
		today := SnapshotDay != "" ? SnapshotDay : FormatTime(A_Now, "yyyy-MM-dd")
		use_cache := !EncodeManifest && !CompleteSnapshot && (mode = "live" || mode = "manifest") && IsSet(KLPF_MANIFEST_CACHE) && KLPF_MANIFEST_CACHE
		if EncodeManifest {
				; Only membership is needed below for application filters and date bounds.
				; Never publish this index into the complete Map-returning cache.
				manifest_json := KLR_BuildManifestJson(db, , , &manifest)
		} else if use_cache {
				manifest := KLPF_MANIFEST_CACHE
				; Re-project ONLY today's entry and overwrite that date in the cache.
				today_only := KLR_ReadManifest(db, today, today)
				if today_only.Has(today) {
						manifest[today] := today_only[today]
				} else if manifest.Has(today) {
						manifest.Delete(today)
				}
		} else {
				manifest := KLR_ReadManifest(db)
				KLPF_MANIFEST_CACHE := manifest
		}
		; OS hint — the UI uses this to pick between the macOS keycode
		; layout (kc) and the Windows scancode layout (sc_kb) when rendering
		; the heatmap.
		driver_os := Map("os", "win", "heatmap_id", "sc_kb")

		blob := Map(
				"metrics_manifest", manifest,
				"app_icons", Map(),                      ; icon extraction is HS-only for now.
				"keycode_layout", KLPF_KeycodeLayout(),
				"driver_meta", driver_os
		)
		if EncodeManifest {
				blob.Delete("metrics_manifest")
				blob["__klpf_manifest_json"] := manifest_json
		}
		if CompleteSnapshot {
				; Reusable disk snapshots cannot depend on an old page's closure.
				; Serialize current aggregates in SQLite instead of decoding stale
				; history or allocating one AHK Map per historical token.
				first_date := ""
				for date_str, _ in manifest {
						if first_date = "" || StrCompare(date_str, first_date) < 0
								first_date := date_str
				}
				blob["__klpf_prefetch_json"] := KLR_BuildRangeSplitTodayJson(db,
						first_date, today, KLPF_UniqueAppsFromManifest(manifest), today)
				blob["__klpf_prefetch_json"] := KLPF_RangeJsonWithDay(blob["__klpf_prefetch_json"], today)
				return blob
		}

		; The full n-gram projection is the dominant cost (~2-3 s).
		; Mode dispatch:
		;   manifest — KPIs only, ~50 ms. Omits _prefetch_data so the JS
		;              bootstrap keeps the existing n-gram tables.
		;   live     — KPIs + today's top-500 n-grams across the most-
		;              viewed tables (chars/bigrams/.../words). Historical
		;              stays cached client-side from the first paint.
		;              ~150-300 ms.
		;   full     — full projection (default), used at first paint to
		;              seed the historical block.
		if (mode = "manifest") {
				return blob
		}
		if (mode = "live") {
				; Keep SQL-built today JSON outside the metadata encoder. The writer
				; replaces this owned property structurally, avoiding per-row maps
				; without interpreting application names as serialization markers.
				today_json := KLR_BuildTodayIdxJson(db, KLPF_UniqueAppsFromManifest(manifest), false, today)
				; Omit historical data: an explicit empty map means a full replacement.
				PartialTypes := []
				for Code in KLR_NGRAM_TYPE_TABLE
						if !KLR_NGRAM_LIVE_TABLE.Has(Code)
								PartialTypes.Push(Code)
				; Omission is not an empty table. The page retains these slots and
				; requests a complete selected range only when one becomes visible.
				blob["_prefetch_data"] := Map(
						"today", "__KLPF_TODAY_PLACEHOLDER__",
						"today_partial_types", PartialTypes, "today_date", today
				)
				blob["__klpf_today_json"] := today_json
				return blob
		}

		first_date := ""
		for date_str, _ in manifest {
				if (first_date = "" || StrCompare(date_str, first_date) < 0)
						first_date := date_str
		}
		apps_list := KLPF_UniqueAppsFromManifest(manifest)

		range_data := Map("historical", Map(), "today", Map())
		if (first_date != "")
				range_data := KLR_ReadRangeSplitToday(db, first_date, today, apps_list, today)
		range_data["today_date"] := today
		blob["_prefetch_data"] := range_data
		return blob
}





; ======================================
; ======================================
; ======= 4/ Apps dashboard blob =======
; ======================================
; ======================================

KLPF_BuildApps(db, EncodeManifest := false, CategoryStoreRoot := "") {
		Categories := Map()
		if CategoryStoreRoot != "" {
				Apps := []
				for Row in KLR_ProjectionQuery(db, "SELECT DISTINCT app FROM agg_app_day;", "manifest", "categories")
						Apps.Push(Row["app"])
				Categories := KL_AppCat_ProjectAt(CategoryStoreRoot, Apps)
		}
		; metrics_apps reads (date, app) totals only — no n-grams. The same
		; manifest projection covers it.
		if EncodeManifest
				return Map("__klpf_manifest_json", KLR_BuildManifestJson(db),
						"app_icons", Map(), "user_categories", Categories)
		manifest := KLR_ReadManifest(db)
		return Map(
				"metrics_manifest", manifest,
				"app_icons", Map(),
				"user_categories", Categories
		)
}





; ===========================================
; ===========================================
; ======= 5/ Keycode layout (heatmap) =======
; ===========================================
; ===========================================

; Build the « scancode → printable label » map for the heatmap. When
; the Ergopti base-layer emulation is enabled (Features["layout"]
; ["ergopti_base"]), we read the canonical mapping from
; layouts/engine/registry/ergopti.ahk — the SAME data layout.ahk uses to install
; the actual remaps. Otherwise we resolve each scancode through the
; active Windows keyboard layout using MapVirtualKeyEx(MAPVK_VK_TO_CHAR).
; The latter sidesteps the dead-key state ToUnicodeEx leaves behind —
; passing through a dead key (¨, ^, …) on AZERTY-fr would otherwise
; return the precomposed character of the next call (« Ä » instead
; of « a »).
KLPF_KeycodeLayout() {
		global Features
		out := Map()

		ergopti_active := IsSet(Features)
		&& Features.Has("layout")
		&& Features["layout"].Has(ConfigLeaf.ERGOPTI_BASE)
		&& Features["layout"][ConfigLeaf.ERGOPTI_BASE] = true
		if ergopti_active {
				for sc, ch in ErgoptiBaseLabels()
						out[String(sc)] := ch
				return out
		}
		return KLPF_SystemKeycodeLayout()
}

; What the Windows layout in use types unshifted, scancode → character, whatever
; the emulation does: the part of KLPF_KeycodeLayout() without it.
; @returns {Map} Scan code, as text -> character.
KLPF_SystemKeycodeLayout() {
		out := Map()
		; The layout the user types with in the foreground window, through the
		; driver's one resolver (the focused control's thread, then the script
		; thread's layout, then the system default).
		hkl := KS_ResolveKeyboardLayout()

		loop 87 {
				sc := A_Index
				; Skip scancodes the JS side overlays (modifiers, whitespace,
				; F-row) so the AHK map stays out of its way.
				if (sc = 1 || sc = 14 || sc = 15 || sc = 28 || sc = 29
						|| sc = 42 || sc = 54 || sc = 56 || sc = 57 || sc = 58
						|| (sc >= 59 && sc <= 68) || sc = 87 || sc = 88)
						continue
				vk := DllCall("MapVirtualKeyExW", "uint", sc, "uint", 3, "ptr", hkl, "uint")
				if !vk
						continue
				; MAPVK_VK_TO_CHAR (uMapType=2) — returns the unshifted Unicode
				; codepoint in the low 16 bits. The top bit signals a dead key
				; (¨, ^, …). The next-higher bits encode the dead-key class on
				; some layouts; mask them all to keep the literal codepoint.
				raw := DllCall("MapVirtualKeyExW", "uint", vk, "uint", 2, "ptr", hkl, "uint")
				if !raw
						continue
				cp := raw & 0xFFFF
				; Strip any pending dead-key flag — the heatmap label is the
				; resting form (¨, ^), not the composed accent.
				if (raw & 0x80000000)
						cp := cp & 0x7FFF
				if (cp <= 0)
						continue
				ch := Chr(cp)
				if (ch = "")
						continue
				out[String(sc)] := ch
		}
		return out
}





; ===============================
; ===============================
; ======= 6/ Tiny helpers =======
; ===============================
; ===============================

; Insertion sort over an Array of Strings (case-insensitive). Plenty fast
; for the typical "few dozen apps" range; AHK has no built-in Array.Sort.
KLPF_SortInPlace(arr) {
		n := arr.Length
		loop n {
				i := A_Index
				j := i
				while (j > 1 && StrCompare(arr[j], arr[j - 1], false) < 0) {
						tmp := arr[j]
						arr[j] := arr[j - 1]
						arr[j - 1] := tmp
						j -= 1
				}
		}
}





; ============================================
; ============================================
; ======= 7/ Partial rebuild snapshots =======
; ============================================
; ============================================

; Snapshot of what a newest-first rebuild has rolled up so far, per dashboard.
; It lives next to the complete snapshot and carries the same kind of data.
; @param which {String} "typing" or "apps".
; @param metrics_dir {String} Absolute metrics store directory.
; @returns {String} Path the resident watches while a projection runs.
KLPF_PartialSnapshotPath(which, metrics_dir) {
		return KLPF_PrefetchPath(which, metrics_dir) . ".partial"
}

; Build one dashboard blob over the partial rebuild, marked with the day range
; it covers so the page can say its numbers are not complete yet.
; @param which {String} "typing" or "apps".
; @param db {Integer} The rebuild's private candidate, borrowed for this call.
; @param Partial {Map} oldest / newest rolled-up day.
; @returns {String} Dashboard JSON.
KLPF_BuildPartialJson(which, db, Partial, CategoryStoreRoot := "") {
		Blob := (which = "typing")
				? KLPF_BuildTyping(db, "full", true, FormatTime(A_Now, "yyyy-MM-dd"), true)
				: KLPF_BuildApps(db, true, CategoryStoreRoot)
		Blob["_partial"] := Partial
		return KLPF_SerializeBlob(Blob)
}

; Progress of the store's running rebuild, shared by every dashboard of it.
; @param metrics_dir {String} Absolute metrics store directory.
; @returns {String} Path of the small progress document.
KLPF_RebuildProgressPath(metrics_dir) {
		return RegExReplace(KLPF_PrefetchPath("typing", metrics_dir), "_typing\.json$", "_rebuild.json")
}

; Removes every copy a purge must not leave: what dead drivers left, the layout editor's
; saved read, the reader image, and what the dashboards of the store saved between two
; openings. The workers that read before the purge are stopped first, or they would
; write their copy again.
; @param metrics_dir {String} Absolute metrics store directory.
; @param KeepImage {Boolean} True when the reader image has applied the purge.
; @returns {Boolean} True when none is left; one that is held is tried again until it goes.
KLPF_ForgetPurged(metrics_dir, KeepImage := false) {
		global KLPF_LAST_JSON, KLPF_MANIFEST_CACHE
		Jobs := KLPFWorker.jobs.Clone(), Saves := KLPFWorker.settling.Clone()
		KLPF_CancelAll()
		KLPF_InitializeCleanup()
		Forget(Path, DeleteFn := FSDelete) => KLPF_DeletePrivateStage(Path, _KLPF_DeleteOnceIdle.Bind(Jobs, Saves, DeleteFn))
		Forget(KLR_StudioSnapshotPath(metrics_dir), (*) => KLR_StudioSnapshotRetire(metrics_dir))
		Forget(KLR_CachePath(metrics_dir), (*) => KeepImage || KLR_CacheRetire(metrics_dir))
		KLPF_MANIFEST_CACHE := unset
		Forget(Keystats.state_json_path, KL_ForgetTypedState)
		Forget(KLPF_RebuildProgressPath(metrics_dir))
		for which in ["typing", "apps"] {
				Path := KLPF_PrefetchPath(which, metrics_dir)
				if IsSet(KLPF_LAST_JSON) && KLPF_LAST_JSON.Has(Path)
						KLPF_LAST_JSON.Delete(Path)
				Forget(Path)
				Forget(KLPF_PartialSnapshotPath(which, metrics_dir))
		}
		return !KLPF_CopiesHeld()
}

; Whether a copy that was to be removed is still in use.
KLPF_CopiesHeld() {
		return _KLPF_CLEANUP_DEBTS.Count > 0
}

; Deletes a copy once none of these workers can write it again.
; @param Jobs {Map} The jobs that ran before the purge, by key.
; @param Saves {Map} The workers that were still saving the reader image, by generation.
_KLPF_DeleteOnceIdle(Jobs, Saves, DeleteFn, Path) {
		for JobKey, Job in Jobs
				if KLPFWorker.jobs.Get(JobKey, 0) == Job
						return false
		for Generation in Saves
				if KLPFWorker.settling.Has(Generation)
						return false
		Deleted := DeleteFn.Call(Path)
		return _KLPF_DropLeftWrites(Path) && Deleted
}

; Turn one rebuild report into the progress document the page displays. The
; remaining time comes from the throughput this worker measured itself, so
; bytes a killed predecessor already rebuilt never inflate the estimate.
; @param Info {Map} Report from _KLR_RebuildNotify.
; @returns {Map} state, percent, eta_s (-1 while unknown), oldest_complete.
KLPF_RebuildProgress(Info) {
		Total := Info["total_bytes"]
		Done := Info["done_bytes"]
		Percent := Total > 0 ? Min(100, Floor(Done * 100 / Total)) : 100
		Eta := -1
		if !Info["final"] && Info["run_bytes"] >= KLPFRebuildPublisher.MIN_ETA_BYTES && Info["elapsed_ms"] > 0
				Eta := Round((Total - Done) * Info["elapsed_ms"] / Info["run_bytes"] / 1000)
		return Map("state", Info["final"] ? "finalizing" : "running", "percent", Percent, "eta_s", Eta,
				"oldest_complete", Info.Get("oldest_complete", ""))
}

; Rebuild observer owned by the projection worker (see KLRRebuild.observer).
class KLPFRebuildPublisher {
		; The bar moves at most this often; each write is a tiny atomic file.
		static MIN_PROGRESS_INTERVAL_MS := 1000
		; Below this much measured work the throughput is noise, not an estimate.
		static MIN_ETA_BYTES := 1048576

		; A partial snapshot re-reads the whole rebuilt range; keep its cost
		; below a fifth of the rebuild's time and never more often than this.
		static MIN_PARTIAL_INTERVAL_MS := 10000
		static PARTIAL_COST_FACTOR := 4

		__New(metrics_dir, ClockFn := unset) {
				this.clock := IsSet(ClockFn) ? ClockFn : () => A_TickCount
				this.metrics_dir := metrics_dir
				this.last_partial := 0
				this.partial_cost := 0
				this.published_oldest := ""
				this.last_progress := 0
				this.progress_written := false
		}

		Call(Info) {
				this.PublishProgress(Info)
				if Info.Has("db") && !Info["final"]
						this.PublishPartial(Info)
		}

		PublishProgress(Info) {
				Final := Info.Get("final", false)
				if !Final && this.last_progress
								&& TickElapsed64(this.last_progress, this.clock.Call()) < KLPFRebuildPublisher.MIN_PROGRESS_INTERVAL_MS
						return false
				Progress := KLPF_RebuildProgress(Info)
				Progress["pid"] := KLPFWorker.process_id
				; A missed update only delays the bar; the next report rewrites it.
				if !KLPF_WriteAtomic(KLPF_RebuildProgressPath(this.metrics_dir), KL_JsonEncode(Progress))
						return false
				this.last_progress := this.clock.Call()
				this.progress_written := true
				return true
		}

		PublishPartial(Info) {
				Oldest := Info["oldest_complete"]
				if (Oldest = "") || (Oldest = this.published_oldest)
						return false
				if this.last_partial && TickElapsed64(this.last_partial, this.clock.Call())
								< Max(KLPFRebuildPublisher.MIN_PARTIAL_INTERVAL_MS,
										KLPFRebuildPublisher.PARTIAL_COST_FACTOR * this.partial_cost)
						return false
				Tick := this.clock.Call()
				Partial := Map("oldest", Oldest, "newest", Info["newest_complete"])
				for which in ["typing", "apps"] {
						; A missed partial only delays the preview; the rebuild goes on.
						if !KLPF_WriteAtomic(KLPF_PartialSnapshotPath(which, this.metrics_dir),
										KLPF_BuildPartialJson(which, Info["db"], Partial, KL_AppCat_StoreDir()))
								return false
				}
				this.partial_cost := TickElapsed64(Tick, this.clock.Call())
				this.last_partial := this.clock.Call()
				this.published_oldest := Oldest
				return true
		}

		; Remove the progress and partial snapshots once a complete one is published.
		Retire() {
				Retired := true
				if this.progress_written
						Retired := FSDelete(KLPF_RebuildProgressPath(this.metrics_dir))
				if this.published_oldest = ""
						return Retired
				for which in ["typing", "apps"]
						Retired := FSDelete(KLPF_PartialSnapshotPath(which, this.metrics_dir)) && Retired
				return Retired
		}
}