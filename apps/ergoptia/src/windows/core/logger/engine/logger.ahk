; core/logger/engine/logger.ahk

; ==============================================================================
; MODULE: Logger
; DESCRIPTION:
; Lightweight central logger for ErgoptiPlus, matching the 8-variant taxonomy
; in common/core/logger/data/SPEC.md (debug / trace / done / info / start / success /
; warn / error). Writes structured lines to the daily log in the logs folder
; (LoggerLogsDir: LogsDirPath, or %LOCALAPPDATA%\<app folder>\logs\) and keeps
; a small in-memory ring buffer that the tray menu can dump for live debugging
; without re-reading the file.
;
; FEATURES & RATIONALE:
; 1. Eight variants on two axes (importance × lifecycle role) so every call
;    site is unambiguous: lifecycle pairs (start/success, trace/done) make
;    silent failures jump out — a START with no SUCCESS is a smoking gun.
; 2. All log lines are best-effort; a failed complete append retains its queue
;    so a locked log file can never break the keyboard driver or acknowledge a
;    partial record.
; 3. Format strings follow the shared logger contract's punctuation conventions
;    (in-progress ``…``, completed ``.``).
; 4. Minimum level is configurable via the ini under [Script] LogLevel so users
;    can crank it to DEBUG when troubleshooting and back to INFO afterwards.
; 5. The optional in-memory ring buffer (200 last lines) supports a future
;    "Dump recent logs" menu entry without needing a file read.
; 6. Dedicated errors-only sink: every WARNING/ERROR line is also appended to
;    Ergoptia_errors_YYYY-MM-DD.log (same daily rotation/purge policy). This
;    gives a small, focused file for quick triage of problems.
; 7. Two suppression layers, mirroring the shared Lua core (spec section 4): a
;    consecutive-line dedup and, once LoggerInit arms it, a bounded repeat
;    collapser that folds a line recurring with other lines in between, or with
;    changing arguments, into its first occurrence plus one timed summary.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\..\..\events\boot_clock.ahk





; =============================================
; =============================================
; ======= 1/ Constants and shared state =======
; =============================================
; =============================================

; Maximum number of log lines kept in the in-memory ring buffer. 200 lines is
; enough to cover ~30 s of typical activity at INFO level while staying small
; in memory (~30 KB at 150 chars/line).
global LOGGER_RING_BUFFER_SIZE := 200

; Numeric severity used to filter messages against the user-configured minimum
; level. Lifecycle helpers map back onto these via _LevelSeverity().
global LOGGER_SEVERITY := Map(
		"DEBUG", 10,
		"TRACE", 10,
		"DONE", 10,
		"INFO", 20,
		"START", 20,
		"SUCCESS", 20,
		"WARNING", 30,
		"ERROR", 40,
)

; Default log level when nothing is configured in the ini. INFO keeps the file
; quiet during normal use while still surfacing lifecycle pairs and warnings.
global LOGGER_DEFAULT_LEVEL := "INFO"

; Resolved at boot from the ini (Script.LogLevel) or LOGGER_DEFAULT_LEVEL.
global LOGGER_MIN_LEVEL := LOGGER_DEFAULT_LEVEL

; The level the Debug menu's « Detailed log » switch stores when ticked
; (maintainer, 2026-11-24); unticked stores LOGGER_DEFAULT_LEVEL. The macOS and
; Linux twin is DETAILED_LEVEL of common/core/logger/engine/level_setting.lua.
global LOGGER_DETAILED_LEVEL := "DEBUG"

; Cached severity threshold (integer) and per-level fast-path flags, refreshed
; by LoggerInit whenever LOGGER_MIN_LEVEL changes. Hot-path callers (notably
; LoggerDebug / LoggerTrace / LoggerDone invoked from per-keystroke dispatch)
; check the flag before doing any work, so a disabled level collapses to a
; single boolean test instead of a Map lookup + Format + FileAppend.
;
; The pre-init defaults are deliberately PERMISSIVE. These flags decide what
; survives during the whole boot window that precedes LoggerInit — the entire
; #Include graph's top-level code, the onboarding wizard, the config parse and
; I18nInit — because the public wrappers short-circuit on them before
; _LoggerEmit's unconditional "queue it, the path is not resolved yet" push is
; ever reached. With DEBUG defaulting to off, every boot-phase DEBUG/TRACE/DONE
; line was DISCARDED rather than queued, so a user running at log_level = DEBUG
; never saw them at all (logger-preinit-level-drop). A queued line can still be
; dropped once the configured level is known — LoggerInit narrows the queue via
; _LoggerDropPreInitBelowLevel — but a line that was never emitted cannot be
; recovered.
global _LOGGER_MIN_SEVERITY := 10   ; DEBUG until the configured level is read
global _LOGGER_DEBUG_ENABLED := True    ; DEBUG / TRACE / DONE
global _LOGGER_INFO_ENABLED := True     ; INFO / START / SUCCESS
global _LOGGER_WARN_ENABLED := True     ; WARNING
global _LOGGER_ERROR_ENABLED := True    ; ERROR

; Absolute path to the log file. Resolved lazily so the script directory is
; always correct even when running from a temporary copy.
global LOGGER_LOG_PATH := ""

; Absolute path to the errors-only log (WARNING + ERROR levels only).
; Separate daily file so the user can quickly triage issues without wading
; through thousands of normal lines in the unified log.
global LOGGER_ERRORS_LOG_PATH := ""

; Calendar date (yyyy-MM-dd) the two paths above were built for. The driver
; commonly runs for days at a time, so resolving the dated filename once at
; init would pin every later entry to the start date: entries would land in a
; file named for the wrong day, and _LoggerPurgeOldLogs — which ages files by
; the date in their NAME — would delete recent data early. _LoggerFlush
; compares this against today and re-resolves on a change.
global _LOGGER_PATH_DATE := ""

; Retention window for dated log files, in days. Both LoggerInit and the
; midnight rollover in _LoggerFlush purge with this value, which LoggerLoadTimings
; reassigns at boot from the shared registry ([logger] retention_days), the
; number macOS and Linux read too. The sentinel 0 means "not loaded yet": a purge
; is skipped rather than run with a guessed window, because _LoggerPurgeOldLogs
; with 0 days treats every dated file as expired. Only the fatal-path LoggerInit
; of diagnostics/engine/reports/error_net.ahk can run that early.
global LOGGER_RETENTION_DAYS := 0

; Fixed-name diagnostic files used by detached helpers cannot participate in
; the dated-log retention sweep. Keep one current file plus one rotated archive,
; each capped here, so every auxiliary logger has the same bounded owner.
global LOGGER_AUXILIARY_LOG_MAX_BYTES := 1048576

; In-memory ring buffer (Array) and write cursor (1-based index). RemoveAt is
; avoided to keep the hot path O(1) — we overwrite the oldest slot directly.
global LOGGER_RING_BUFFER := []
global LOGGER_RING_CURSOR := 0

; Pending-lines queue — each ``_LoggerEmit`` call pushes a line here; the
; background ``_LoggerFlush`` (ticked by a SetTimer started in LoggerInit)
; drains the queue with one verified append every LOGGER_FLUSH_INTERVAL_MS.
; This collapses N individual FileOpen/Write/Close round-trips per tick into
; one. Errors and warnings force a synchronous flush so a crash that follows
; cannot swallow the diagnostic line.
global LOGGER_FLUSH_INTERVAL_MS := 500
global _LOGGER_PENDING := []
global _LOGGER_PENDING_ERRORS := []
global _LOGGER_FLUSH_TIMER_STARTED := False
global _LOGGER_FLUSH_ACTIVE := False
global _LOGGER_FORCE_FLUSH_PENDING := False

; A failed rollback leaves unknown bytes after a known pre-write boundary. The
; next append must repair that exact boundary before it can publish anything
; else to the same destination.
global _LOGGER_APPEND_DEBTS := Map()
global _LOGGER_APPEND_DEBT_REPAIRS := Map()
global _LOGGER_APPEND_OWNERS := Map()
; The stage of the latest refused append, from a closed set (never log text),
; so a shutdown refusal can say why queued lines stayed unwritten.
global _LOGGER_LAST_APPEND_FAILURE := "none"
; Successor flushes LoggerPrepareShutdown runs while lines keep arriving.
global LOGGER_SHUTDOWN_SUCCESSOR_FLUSHES := 8

; Hard ceiling on a pending queue, enforced only on the requeue path. A failed
; A failed append re-injects its whole snapshot ahead of lines emitted meanwhile,
; so a CHRONIC sink failure — a full disk, precisely when the driver is logging
; the errors that matter — made every 500 ms tick re-stack everything plus the
; new lines, with no bound over a 10 h session. 5000 lines is far more history
; than a triage ever reads back (~1.5 MB per queue) and turns an unbounded leak
; into a fixed cost. The nominal path is deliberately NOT capped: it drains on
; every tick, and testing a length per emitted line would put a check on the
; DEBUG hot path to guard a state that cannot occur while the timer runs.
global LOGGER_PENDING_CAP := 5000

; Lines sacrificed to the cap since the last successful write. Emitted as one
; summary line once the sink recovers, so a truncation is never silent — the
; counter exists to keep the loss fail-fast without logging while the sink is
; dead (which would be the very recursion the cap is defending against).
global _LOGGER_DROPPED_LINES := 0

; Log-volume counters (spec section 5.3): the lines written per level and the
; lines that never were, in the one order every driver prints them. dropped is
; removed by the severity threshold, suppressed swallowed by the consecutive dedup
; and collapsed withheld by the repeat collapser. A summary line counts as a written
; line of its level: the figures describe the log a user can open. _MARK holds the
; totals at the last interval report.
global LOGGER_VOLUME_FIELDS := ["debug", "info", "warn", "error", "dropped", "suppressed", "collapsed"]
global LOGGER_VOLUME_BUCKET := Map(
		"DEBUG", "debug", "TRACE", "debug", "DONE", "debug",
		"INFO", "info", "START", "info", "SUCCESS", "info",
		"WARNING", "warn", "ERROR", "error",
)
global _LOGGER_VOLUME := Map("debug", 0, "info", 0, "warn", 0, "error", 0,
		"dropped", 0, "suppressed", 0, "collapsed", 0)
global _LOGGER_VOLUME_MARK := _LOGGER_VOLUME.Clone()

; Optional test sink — when set to a Callable, every emitted line is forwarded
; to it in addition to the ring buffer and pending-queue paths. Lets unit tests
; capture log output without filesystem I/O. Set via LoggerSetTestSink() and
; cleared via LoggerClearTestSink().
global _LOGGER_TEST_SINK := 0

; Window during which a repeated identical line is suppressed. Named rather than
; inlined because the macOS driver holds the same duration in SECONDS, and two
; bare literals in two units, each with a comment claiming to match the other,
; are indistinguishable from two literals that have drifted apart.
; Single source: common/core/timing/data/constants.toml [logger] dedup_window_ms.
global LOGGER_DEDUP_WINDOW_MS := 5000

; Deduplication state (module-level so tests can reset it via _ResetLogger).
; Suppresses consecutive identical lines within LOGGER_DEDUP_WINDOW_MS; a streak
; that outlives the window re-surfaces. _LastErrTime keeps its historical name for
; the logger-dedup-tick regression guard. Mirrors the macOS driver's _dedup table.
global _LOGGER_DEDUP_KEY := ""
global _LOGGER_DEDUP_LEVEL := ""
global _LOGGER_DEDUP_COUNT := 0
global _LastErrTime := 0

; How long a repeat streak stays open, and how many streaks are tracked at once
; (spec section 4.2). The shared Lua core holds the same values, the window in
; seconds; test-logger-scalars-single-source.cjs pins both to the registry.
; Single source: common/core/timing/data/constants.toml [logger]
; repeat_window_ms and repeat_streak_capacity.
global LOGGER_REPEAT_WINDOW_MS := 600000
global LOGGER_REPEAT_CAPACITY := 64

; What a collapsible level is keyed on, beside its level and tag. DEBUG and INFO
; use the UNFORMATTED template so a changing counter cannot defeat the key;
; WARNING and ERROR use the formatted body so every distinct failure is still
; recorded once. TRACE, DONE, START and SUCCESS are absent on purpose: a
; collapsed half of a lifecycle pair would read as the silent failure the
; pairing rule exists to expose.
global LOGGER_REPEAT_KEY_BY := Map("DEBUG", "template", "INFO", "template",
		"WARNING", "body", "ERROR", "body")

; Repeat-collapsing state, disarmed until LoggerInit's one-time block arms it:
; the whole AHK suite shares this process, and a ten-minute window armed by
; default would make one test's line withhold another test's. _DATE is the day
; every live streak belongs to, _OLDEST the earliest streak start (tick ms, ""
; when none) so the per-line due check is one comparison, _SEQ orders streaks
; by creation and _USE by recency.
global _LOGGER_REPEAT_ENABLED := False
global _LOGGER_REPEAT_STREAKS := Map()
global _LOGGER_REPEAT_DATE := ""
global _LOGGER_REPEAT_OLDEST := ""
global _LOGGER_REPEAT_SEQ := 0
global _LOGGER_REPEAT_USE := 0

; Test seams for the suppression clock and the line timestamp, mirroring the
; shared core's clock_fn / timestamp_fn: a ten-minute window and a midnight
; rollover cannot be exercised by a suite that runs in seconds. 0 means the
; production A_TickCount / WallClockTimestamp().
global _LOGGER_CLOCK_FN := 0
global _LOGGER_STAMP_FN := 0





; =============================
; =============================
; ======= 2/ Public API =======
; =============================
; =============================

; The OS-default logs folder, %LOCALAPPDATA%\<app folder>\logs\ (from
; _generated/app_dirs.ahk). Local, not Roaming: logs are machine state.
; @returns {String} Absolute folder with a trailing backslash.
LoggerDefaultLogsDir() {
		Root := EnvGet(AppDirsWindowsLogsBaseEnv())
		if (Root == "")
				throw Error("%" . AppDirsWindowsLogsBaseEnv() . "% is empty: the default logs folder cannot be resolved.")
		return RTrim(Root, "\/") . "\" . AppDirsWindowsLogsRelative() . "\"
}

; The one rule for an acceptable logs folder: an absolute path on a drive or a
; UNC share. Shared by the boot resolver and the paths editor, which refuses
; what this rejects instead of saving a folder the resolver would discard.
; @param Dir {String} Candidate folder, slashes in either direction.
; @returns {Boolean}
LoggerIsAbsoluteFolder(Dir) {
		Dir := StrReplace(Trim(Dir), "/", "\")
		return RegExMatch(Dir, "^[A-Za-z]:\\") || SubStr(Dir, 1, 2) == "\\"
}

; Resolves the LogsDirPath override read from paths.toml. Empty means the OS
; default. The default folder, or one whose last component is the application
; folder name or a former one, is used as is; anything else gets that subfolder appended, so
; retention never deletes in a folder the user merely picked. An override that
; is not an absolute path is refused visibly and the default is used, exactly
; like an unreadable paths.toml.
; @param Override {String} Raw LogsDirPath value, "" when absent.
; @param DefaultDir {String} Folder used when the override is empty or invalid.
; @returns {String} Absolute folder with a trailing backslash.
LoggerResolveLogsDir(Override, DefaultDir) {
		if !(Override is String) || !(DefaultDir is String) || DefaultDir == ""
				throw TypeError("LoggerResolveLogsDir needs a String override and a default folder.")
		Dir := StrReplace(Trim(Override), "/", "\")
		if (Dir == "")
				return DefaultDir
		if !LoggerIsAbsoluteFolder(Dir) {
				try LoggerError("Logger", "{1} '{2}' is not an absolute folder; logs stay in '{3}'.",
						AppDirsLogsOverrideKey(), Override, DefaultDir)
				return DefaultDir
		}
		Dir := RTrim(Dir, "\")
		if (Dir . "\" = DefaultDir)
				return DefaultDir
		SplitPath(Dir, &Leaf)
		; A folder named after the application, or after one of its former names,
		; is used as it is: a LogsDirPath saved as <chosen>\<former name> stays the
		; user's folder and never gains a nested one (decided by the agent,
		; 2026-12-16). Windows names ignore case.
		Named := (Leaf = AppDirsFolderName())
		for Former in AppDirsMigrationFormerFolderNames()
				Named := Named || (Leaf = Former)
		if !Named
				Dir .= "\" . AppDirsFolderName()
		return Dir . "\"
}

; THE logs-folder resolver: the folder boot resolved from paths.toml, or the OS
; default before boot has run (the logger may emit from the first #Include).
; @returns {String} Absolute folder with a trailing backslash.
LoggerLogsDir() {
		global _LogsDir
		; Exactly one trailing backslash, whatever the folder was stored with:
		; every consumer appends a bare name to it.
		if IsSet(_LogsDir) && (_LogsDir is String) && _LogsDir != ""
				return RTrim(_LogsDir, "\/") . "\"
		return LoggerDefaultLogsDir()
}

; Today's unified log, named at call time so a driver up past midnight never
; opens yesterday's file.
; @returns {String}
LoggerTodayLogPath() {
		return LoggerLogsDir() . AppDirsLogUnifiedPrefix() . FormatTime(, "yyyy-MM-dd") . AppDirsLogExtension()
}

; Today's errors-only log (WARNING and ERROR lines). It exists only once
; something warned that day.
; @returns {String}
LoggerTodayErrorsPath() {
		return LoggerLogsDir() . AppDirsLogErrorsPrefix() . FormatTime(, "yyyy-MM-dd") . AppDirsLogExtension()
}

; The folder crash reports are written to, inside the logs folder.
; @returns {String} Absolute folder with a trailing backslash.
LoggerCrashReportsDir() {
		return LoggerLogsDir() . AppDirsCrashReportsDir() . "\"
}


/** Owns the admitted policy and immutable platform identity before sink effects. */
_LoggerPrivacyState() {
	static State := Map("config", 0, "root", "")
	return State
}

/**
 * The admitted policy with the live configuration directory. Boot reads paths.toml
 * after the first possible admission (a bootstrap line) and a transition can move
 * the directory, so a copy taken at admission would mask the wrong one or none.
 */
_LoggerPrivacyConfig() {
	global _ConfigDir
	Config := _LoggerPrivacyAdmitted()
	if Config is Map
		Config["context"]["config_dir"] := (IsSet(_ConfigDir) && _ConfigDir is String) ? _ConfigDir : ""
	return Config
}

/** The name a line prints in place of a bare name the user chose, which is no path to mask. */
LoggerUserNamePlaceholder() {
	Config := _LoggerPrivacyConfig()
	if !(Config is Map)
		throw Error("Logger privacy policy is not initialized.")
	return Config["rules"]["config_name_placeholder"]
}

/**
 * Masks a name the user chose for a log line, the twin of the Lua drivers'
 * diagnostics/engine/private_label.lua. The redactor masks such a name only as a path
 * component under the configuration directory: a bare name, or a file elsewhere,
 * needs the placeholder at the point of emission.
 * @param Name {String} The name or path; only its type is checked, never its content.
 * @returns {String} Always the policy's placeholder.
 */
LoggerMaskUserName(Name) {
	if !(Name is String)
		throw TypeError("The user-chosen name to mask must be a string.")
	return LoggerUserNamePlaceholder()
}

/** Returns zero only before the shared source exists; invalid admission throws. */
_LoggerPrivacyAdmitted() {
	global _SharedDir
	State := _LoggerPrivacyState()
	if !IsSet(_SharedDir) || (_SharedDir is String && _SharedDir == "") {
		if State["config"] is Map
			throw Error("Logger privacy source disappeared after admission.")
		return 0
	}
	if !(_SharedDir is String)
		throw TypeError("Logger privacy source is invalid.")
	if State["config"] is Map {
		if !(State["root"] == _SharedDir)
			throw Error("Logger privacy source changed after admission.")
		return State["config"]
	}
	Rules := JsonParse(FSReadStrict(_SharedDir . "\diagnostics\data\redaction.json"))
	Context := Map("home", EnvGet("USERPROFILE"), "user", A_UserName, "case_insensitive", true)
	if Context["home"] == "" || Context["user"] == ""
		throw Error("Logger privacy identity is unavailable.")
	Redact_Apply("", Rules, Context) ; Validate the real canonical rule owner before publication.
	Config := Map("rules", Rules, "context", Context)
	State["root"] := _SharedDir
	State["config"] := Config
	return Config
}

/** Preserves core metadata while applying canonical redaction to every body. */
_LoggerPrivacyBlob(Blob, Config, Records := 0) {
	; One preparation serves the whole batch: preparing per record cost about a
	; millisecond a line, about 300 ms of the boot's first flush on the main thread.
	Passes := Redact_Prepare(Config["rules"], Config["context"])
	if !(Records is Array)
		return Redact_ApplyPrepared(Blob, Passes)
	Original := "", Result := ""
	for Record in Records {
		if !(Record is String)
			throw TypeError("Logger source record is invalid.")
		Original .= Record . "`r`n"
		; Only the first prefix belongs to this detached queue entry. A body may
		; contain newlines and prefix-like text, which remain untrusted together.
		if RegExMatch(Record, "s)^([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}(?::[0-9]{3})? \[(?:DEBUG|TRACE|DONE|INFO|START|SUCCESS|WARNING|ERROR)\] \[[^\]\r\n]+\] )(.*)$", &Parts)
			Result .= Parts[1] . Redact_ApplyPrepared(Parts[2], Passes) . "`r`n"
		else if RegExMatch(Record, "^===== [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}:[0-9]{3} " . Chr(0x2014) . " ErgoptiPlus session opened =====$")
			Result .= Record . "`r`n"
		else
			Result .= Redact_ApplyPrepared(Record, Passes) . "`r`n"
	}
	if !(Original == Blob)
		throw Error("Logger batch differs from its source-owned entries.")
	return Result
}

/** Early mutex outcomes are closed technical data; untrusted detail is withheld. */
_LoggerBootstrapMessage(Severity, Source, Message) {
	if !(Severity == "INFO" || Severity == "WARNING" || Severity == "ERROR")
			|| !(Source == "ErgoptiPlus" || Source == "SecondLaunch" || Source == "ConfigTransition" || Source == "Bundle")
		throw ValueError("Bootstrap metadata is outside its closed owner set.")
	Config := _LoggerPrivacyConfig()
	if Config is Map
		return Redact_Apply(Message, Config["rules"], Config["context"])
	if Source != "ConfigTransition" {
		; The texts of the entry script's single-owner gate, of core/lifecycle/engine/bundle.ahk and of core/lifecycle/engine/reload/second_launch.ahk:
		; numbers and fixed reasons, never a path.
		for Pattern in [
			"(?:Another instance owns the (?:former )?single-owner mutex after [0-9]+ ms|Single-owner mutex acquisition failed \(wait=0x[0-9A-F]{8}, error=[0-9]+\)); terminating without registering any hook\.",
			"Another copy runs \(pid [0-9]+\); asked it to quit so this launch restarts the application\.",
			"The running copy \(pid [0-9]+\) (?:refused the close request|could not receive the close request)\.",
			"The running copy was not identified \([a-z_]+\)\.",
			"The running copy released the single-owner mutex; this launch takes over\.",
			"The files of this build could not be installed \(stage=[a-z]+, error=-?[0-9]+\); terminating without registering any hook\."
		]
			if RegExMatch(Message, "\A" . Pattern . "\z")
				return Message
	}
	return "Bootstrap detail withheld: log privacy policy is not initialized."
}

; Appends one line to bootstrap.log, the sink for what happens before
; paths.toml is read and before LoggerInit may run: a second instance yielding
; to the live owner, a refused configuration transition. LogsDirPath is not
; known yet, so the file is in the default logs folder, the one boot names in
; _DefaultLogsDir or, before boot, the OS default. It never touches the dated
; files a live owner is writing.
; @param Severity {String} "INFO", "WARNING" or "ERROR".
; @param Source {String} Module name shown between brackets.
; @param Message {String} The line, without timestamp.
; @returns {String} The file written.
LoggerAppendBootstrapLine(Severity, Source, Message) {
		Message := _LoggerBootstrapMessage(Severity, Source, Message)
		global _DefaultLogsDir
		Dir := (IsSet(_DefaultLogsDir) && (_DefaultLogsDir is String) && _DefaultLogsDir != "")
				? _DefaultLogsDir : LoggerDefaultLogsDir()
		if !DirExist(Dir)
				DirCreate(Dir)
		BootstrapLog := Dir . AppDirsLogBootstrapName()
		FileAppend(FormatTime(A_Now, "yyyy-MM-dd HH:mm:ss") . " [" . Severity . "] ["
				. Source . "] " . Message . "`r`n", BootstrapLog, "UTF-8")
		return BootstrapLog
}

; Resolve the dated log-file paths for TODAY in the logs folder, creating the
; directory if needed, and record the date they were built for. Shared by
; LoggerInit and the midnight rollover in _LoggerFlush so the filename format
; lives in exactly one place.
; @returns {String} The resolved log directory, with a trailing backslash.
_LoggerResolveDatedPaths() {
		global LOGGER_LOG_PATH, LOGGER_ERRORS_LOG_PATH, _LOGGER_PATH_DATE

		LogDir := LoggerLogsDir()
		if !DirExist(LogDir) {
				try DirCreate(LogDir)
		}
		Today := FormatTime(, "yyyy-MM-dd")
		LOGGER_LOG_PATH := LogDir . AppDirsLogUnifiedPrefix() . Today . AppDirsLogExtension()
		LOGGER_ERRORS_LOG_PATH := LogDir . AppDirsLogErrorsPrefix() . Today . AppDirsLogExtension()
		_LOGGER_PATH_DATE := Today
		return LogDir
}

; Reassign the retention window from the shared registry ([logger] retention_days).
; AHK v2 runs global initializers before the auto-execute body, so the sentinel
; above cannot call TimingsGet itself; core/lifecycle/engine/boot.ahk calls this right after
; TimingsLoadShared(), before LoggerInit purges. Fail-fast: TimingsGet throws on
; a missing key, and a window under one day would purge today's own files.
LoggerLoadTimings() {
		global LOGGER_RETENTION_DAYS
		Days := TimingsGet("logger", "retention_days")
		if (Days < 1)
				throw ValueError(Format("[logger] retention_days must be at least 1 day, got {1}.", Days))
		LOGGER_RETENTION_DAYS := Days
}

; Resolves a stored script.log_level value to the level the logger applies: its
; own name, matched without case, or LOGGER_DEFAULT_LEVEL (the manifest default,
; pinned by test-logger-scalars-single-source.cjs). The macOS and Linux twin is
; common/core/logger/engine/level_setting.lua; the level_setting cases of
; common/tests/corpus/logger/parity_vectors.json hold the three to one answer.
; @param Value {Any} The stored value; a non-string is never a level.
; @returns {Map} "level" (an exact LOGGER_SEVERITY key) and "refused" (true when
;   Value is no level name and the default was used).
LoggerResolveLevel(Value) {
		global LOGGER_SEVERITY, LOGGER_DEFAULT_LEVEL
		; Enum admission accepts case variants; native severity keys are exact.
		; Resolve with the same comparison and publish the owning native name.
		if Value is String {
				for Level in LOGGER_SEVERITY {
						if Level = Value
								return Map("level", Level, "refused", false)
				}
		}
		return Map("level", LOGGER_DEFAULT_LEVEL, "refused", true)
}

; Whether a stored level reads as « Detailed log » ticked: its threshold lets
; through more than the default's, so TRACE and DONE tick it too, and WARNING,
; ERROR or a refused value do not (the detailed_log parity vectors).
LoggerIsDetailed(Value) {
		global LOGGER_SEVERITY, LOGGER_DEFAULT_LEVEL
		return LOGGER_SEVERITY[LoggerResolveLevel(Value)["level"]] < LOGGER_SEVERITY[LOGGER_DEFAULT_LEVEL]
}

; The level a click on « Detailed log » stores: the default when it reads
; ticked, else the detailed level.
LoggerDetailedToggleTarget(Value) {
		global LOGGER_DEFAULT_LEVEL, LOGGER_DETAILED_LEVEL
		return LoggerIsDetailed(Value) ? LOGGER_DEFAULT_LEVEL : LOGGER_DETAILED_LEVEL
}

; Initialise the logger. Reads the minimum level from the ini and resolves the
; log file path. Safe to call multiple times — later calls just refresh the
; minimum level (e.g. after the user changes it via the menu).
LoggerInit() {
		global LOGGER_LOG_PATH, LOGGER_ERRORS_LOG_PATH, LOGGER_MIN_LEVEL, LOGGER_DEFAULT_LEVEL, ConfigurationFile
		global _LOGGER_FLUSH_TIMER_STARTED, LOGGER_FLUSH_INTERVAL_MS, _ConfigDir, _AhkSubDir, _LOGGER_PENDING
		global LOGGER_RETENTION_DAYS

		if !(_LoggerPrivacyConfig() is Map)
				throw Error("Logger privacy policy is not initialized.")
		LogDir := _LoggerResolveDatedPaths()
		if (LOGGER_RETENTION_DAYS > 0)
				_LoggerPurgeOldLogs(LogDir, LOGGER_RETENTION_DAYS)
		else
				LoggerDebug("Logger", "Log retention is not loaded yet; the purge waits for the next rollover.")
		LOGGER_MIN_LEVEL := LOGGER_DEFAULT_LEVEL
		Value := LOGGER_DEFAULT_LEVEL
		if IsSet(ConfigurationFile) {
				if ConfigMigrateBoot(ConfigurationFile, "known") {
						; Normal boot and menu updates retain the canonical source
						; generation, including its original native presence. The boot
						; read stretch serves the generation it already admitted.
						Cache := ConfigTomlReadBootServedSnapshot(ConfigurationFile).Cache
						Value := IniCacheGet(Cache, ConfigKey.SCRIPT, ConfigLeaf.LOG_LEVEL, LOGGER_DEFAULT_LEVEL)
				} else if FileExist(ConfigurationFile) {
						; Fatal startup recovery can initialize logging before the
						; configuration constructor admits a source; no cache exists yet.
						try {
								Content := FSReadStrict(ConfigurationFile)
								Cache := ConfigTomlDecodeSnapshot(Content).Cache
								Value := IniCacheGet(Cache, "script", ConfigLeaf.LOG_LEVEL, LOGGER_DEFAULT_LEVEL)
						}
				}
		}
		Resolved := LoggerResolveLevel(Value)
		LOGGER_MIN_LEVEL := Resolved["level"]
		LevelKnown := !Resolved["refused"]
		_LoggerRefreshFastFlags()
		; Now that the user's level is finally known, apply it retroactively to
		; everything the permissive pre-init defaults let through. This is the half
		; of logger-preinit-level-drop that keeps the fail-open default honest.
		_LoggerDropPreInitBelowLevel()
		; An outdated or mistyped stored level is reported, never dropped silently.
		if !LevelKnown
				try LoggerWarn("Logger", "script.log_level '{1}' is not a log level — using {2}.",
						IsObject(Value) ? Type(Value) : String(Value), LOGGER_DEFAULT_LEVEL)

		; Start the background flusher once. LoggerInit may be called again when
		; the user toggles the log level via the menu — we do not restart the
		; timer in that case. OnExit ensures any pending lines are flushed before
		; the driver terminates so crash diagnostics are not lost.
		if !_LOGGER_FLUSH_TIMER_STARTED {
				_LoggerArmTimer(_LoggerFlush, LOGGER_FLUSH_INTERVAL_MS)
				OnExit(_LoggerOnExitFlush)
				; Armed with the timer that summarises due streaks and the exit hook
				; that closes the rest (spec section 4.2), and exactly once: a second
				; arming is refused rather than dropping the live counts.
				_LoggerRepeatEnable()
				_LOGGER_FLUSH_TIMER_STARTED := True
				; Session boundary marker (matches the macOS driver) so tailing the log
				; reveals where the driver (re)started. Written once per session to the
				; main unified log only — not the ring or the errors file. The blank
				; line precedes the banner; Chr(0x2014) is the em-dash, kept out of the
				; source so a UTF-8/BOM regression cannot corrupt it.
				SessionStamp := WallClockTimestamp()
				_LOGGER_PENDING.Push("")
				_LOGGER_PENDING.Push("===== " . SessionStamp . " " . Chr(0x2014) . " ErgoptiPlus session opened =====")
		}
		; Drain any lines that were emitted before LoggerInit resolved the log path.
		; Without this flush, every _LoggerEmit call that fired during early boot
		; (before LOGGER_LOG_PATH was set) would silently stay in the pending queue
		; until the next periodic tick (~500 ms), or be lost entirely on a crash.
		_LoggerFlush(false)
}

; Truncates an incomplete append back to its exact pre-write byte boundary.
; The caller retains the logical queue unless the complete append (and, for a
; forced flush, its stable-storage fence) succeeds.
_LoggerTruncateAppend(FileObject, Boundary, FlushFn) {
	try {
		FileObject.Pos := Boundary
		if !DllCall("SetEndOfFile", "Ptr", FileObject.Handle, "Int")
			return false
		return FlushFn.Call(FileObject) == true
	} catch {
		return false
	}
}

_LoggerRememberAppendDebt(Path, Boundary, &FileObject) {
	global _LOGGER_APPEND_DEBTS
	PreviousCritical := Critical("On")
	try {
		Key := StrLower(Path)
		if !_LOGGER_APPEND_DEBTS.Has(Key) {
			; Transfer the exact open file, not a path that can name a successor
			_LOGGER_APPEND_DEBTS[Key] := {File: FileObject, Boundary: Boundary}
			FileObject := 0
		}
	} finally {
		Critical(PreviousCritical)
	}
}

_LoggerClaimAppendDebt(Path, &Debt) {
	global _LOGGER_APPEND_DEBTS, _LOGGER_APPEND_DEBT_REPAIRS
	PreviousCritical := Critical("On")
	try {
		Key := StrLower(Path)
		if !_LOGGER_APPEND_DEBTS.Has(Key)
			return 0
		if _LOGGER_APPEND_DEBT_REPAIRS.Has(Key)
			return -1
		Debt := _LOGGER_APPEND_DEBTS[Key]
		_LOGGER_APPEND_DEBT_REPAIRS[Key] := true
		return 1
	} finally {
		Critical(PreviousCritical)
	}
}

_LoggerFinishAppendDebt(Path, Debt, Repaired) {
	global _LOGGER_APPEND_DEBTS, _LOGGER_APPEND_DEBT_REPAIRS
	PreviousCritical := Critical("On")
	try {
		Key := StrLower(Path)
		if _LOGGER_APPEND_DEBT_REPAIRS.Has(Key)
			_LOGGER_APPEND_DEBT_REPAIRS.Delete(Key)
		if Repaired && _LOGGER_APPEND_DEBTS.Has(Key)
			&& (_LOGGER_APPEND_DEBTS[Key] = Debt)
			_LOGGER_APPEND_DEBTS.Delete(Key)
	} finally {
		Critical(PreviousCritical)
	}
}

_LoggerRepairAppendDebt(Path, FlushFn, TruncateFn) {
	Claim := _LoggerClaimAppendDebt(Path, &Debt)
	if (Claim = 0)
		return true
	if (Claim < 0)
		return false

	Repaired := false
	try {
		if TruncateFn.Call(Debt.File, Debt.Boundary, FlushFn) != true
			return false
		Debt.File.Close()
		Repaired := true
		return true
	} catch {
		return false
	} finally {
		_LoggerFinishAppendDebt(Path, Debt, Repaired)
	}
}

; Appends one complete UTF-8 batch or restores the original byte boundary.
; Injectable seams make short writes and failed stable flushes deterministic in
; regression tests without weakening the production filesystem boundary.
_LoggerAppendComplete(Path, Blob, ForceFlush := false, OpenFn := 0,
		FlushFn := 0, TruncateFn := 0, WriteFn := 0, SourceRecords := 0, MaxBytes := 0) {
	global _LOGGER_APPEND_OWNERS
	if !(Path is String) or Path = "" or !(Blob is String)
		return false
	ResolvedOpen := HasMethod(OpenFn, "Call") ? OpenFn : FileOpen
	ResolvedFlush := HasMethod(FlushFn, "Call") ? FlushFn : FSFlushFileBuffers
	ResolvedTruncate := HasMethod(TruncateFn, "Call")
		? TruncateFn : _LoggerTruncateAppend
	FileObject := 0
	RollbackSucceeded := false
	Stage := "owner"
	; Native sharing protects file identity, but a replacement can reuse its path.
	; Reserve the debt key until the exact writer has closed or transferred debt.
	Key := StrLower(Path)
	PreviousCritical := Critical("On")
	try {
		if _LOGGER_APPEND_OWNERS.Has(Key)
			return _LoggerRefuseAppend(Stage)
		_LOGGER_APPEND_OWNERS[Key] := true
	} finally Critical(PreviousCritical)
	try {
		Stage := "privacy_config"
		Config := _LoggerPrivacyConfig()
		if !(Config is Map)
			return _LoggerRefuseAppend(Stage)
		Stage := "redaction"
		Blob := _LoggerPrivacyBlob(Blob, Config, SourceRecords)
		Stage := "debt_repair"
		if MaxBytes {
			if !_LoggerPrepareBoundedAppend(Path, Blob, MaxBytes, ResolvedFlush, ResolvedTruncate)
				return _LoggerRefuseAppend(Stage)
		} else if !_LoggerRepairAppendDebt(Path, ResolvedFlush, ResolvedTruncate)
			return _LoggerRefuseAppend(Stage)
		; Another writer must not commit bytes that this owner's rollback can erase
		Stage := "open"
		FileObject := ResolvedOpen.Call(Path, "a-w", "UTF-8-RAW")
		if !IsObject(FileObject)
			return _LoggerRefuseAppend(Stage)
		Stage := "write"
		Boundary := FileObject.Pos
		; Include the new-file BOM in the same checked native receipt and rollback
		; boundary as the payload; FileOpen must not buffer it independently.
		Payload := (Boundary = 0 ? Chr(0xFEFF) : "") . Blob
		if !_FSWriteUtf8Bytes(FileObject, Payload, WriteFn)
			throw Error("logger native append was incomplete")
		Stage := "flush"
		if ForceFlush && ResolvedFlush.Call(FileObject) != true
			throw Error("logger stable flush failed")
		FileObject.Close()
		FileObject := 0
		return !MaxBytes || FileGetSize(Path) <= MaxBytes
	} catch {
		_LoggerRefuseAppend(Stage)
		; Without a known end nothing was written: there is nothing to take back, and
		; a guessed boundary would erase the lines the file already holds.
		if IsObject(FileObject) && IsSet(Boundary) {
			try RollbackSucceeded := ResolvedTruncate.Call(FileObject, Boundary,
				ResolvedFlush) == true
			if !RollbackSucceeded
				_LoggerRememberAppendDebt(Path, Boundary, &FileObject)
		}
		return false
	} finally {
		if IsObject(FileObject)
			try FileObject.Close()
		PreviousCritical := Critical("On")
		try _LOGGER_APPEND_OWNERS.Delete(Key)
		finally Critical(PreviousCritical)
	}
}

; Files written since an exit began, whose content only the system holds yet.
global _LOGGER_STABLE_DEFERRED := false
global _LOGGER_UNSTABLE_PATHS := Map()

/**
 * Leaves the forced writes of an exit to its last flush. An exit flushes about five times,
 * two files each, and each forced write waits for the disk; the lines reach the system at
 * once, so only a power cut in between could lose them.
 * @param Defer {Boolean} False when the exit was refused: the driver goes on as before.
 */
LoggerDeferStableFlush(Defer) {
	global _LOGGER_STABLE_DEFERRED
	_LOGGER_STABLE_DEFERRED := Defer ? true : false
	if !Defer
		_LoggerStabilize()
}

; Forces to the disk each file an exit wrote without waiting for it. A failure leaves no
; line: the log is what fails.
; @param FlushFn {Func} Test seam: forces one path.
_LoggerStabilize(FlushFn := FSFlushPath) {
	global _LOGGER_UNSTABLE_PATHS
	Paths := _LOGGER_UNSTABLE_PATHS
	_LOGGER_UNSTABLE_PATHS := Map()
	for Path in Paths
		FlushFn.Call(Path)
}

_LoggerFlush(ForceFlush := false) {
	global _LOGGER_FLUSH_ACTIVE, _LOGGER_FORCE_FLUSH_PENDING
	PreviousCritical := Critical("On")
	try {
		if _LOGGER_FLUSH_ACTIVE {
			if ForceFlush
				_LOGGER_FORCE_FLUSH_PENDING := true
			return false
		}
		_LOGGER_FLUSH_ACTIVE := true
	} finally {
		Critical(PreviousCritical)
	}

	try {
		_LoggerFlushOwned(ForceFlush)
		return true
	} finally {
		PreviousCritical := Critical("On")
		try {
			_LOGGER_FLUSH_ACTIVE := false
			ReplayForced := _LOGGER_FORCE_FLUSH_PENDING
			_LOGGER_FORCE_FLUSH_PENDING := false
		} finally {
			Critical(PreviousCritical)
		}
		; An ERROR emitted while an append was in flight must cross its durable
		; boundary before the owning flush returns. Replay only after relinquishing
		; ownership so rollback boundaries can never overlap.
		if ReplayForced
			_LoggerFlush(true)
	}
}

; Return true only when no queue remains solely owned by this process. The
; inspection is atomic with emitters and flush snapshot publication, so the
; lifecycle can use it as a refusal-capable terminal preflight.
_LoggerHasPendingDebt() {
	global _LOGGER_APPEND_OWNERS
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS
	global _LOGGER_APPEND_DEBTS, _LOGGER_APPEND_DEBT_REPAIRS
	PreviousCritical := Critical("On")
	try {
		if _LOGGER_APPEND_OWNERS.Count > 0
			|| _LOGGER_APPEND_DEBTS.Count || _LOGGER_APPEND_DEBT_REPAIRS.Count
			return true
		return _LOGGER_PENDING.Length > 0 || _LOGGER_PENDING_ERRORS.Length > 0
	} finally {
		Critical(PreviousCritical)
	}
}

; Auxiliary writes have no retained message queue to trigger their next repair
; Take a finite snapshot, then perform native I/O outside the registry lock
_LoggerRepairShutdownDebts() {
	global _LOGGER_APPEND_OWNERS
	global _LOGGER_APPEND_DEBTS, _LOGGER_APPEND_DEBT_REPAIRS, _LOGGER_FLUSH_ACTIVE
	global _LOGGER_FORCE_FLUSH_PENDING
	PreviousCritical := Critical("On")
	try {
		if _LOGGER_FLUSH_ACTIVE {
			_LOGGER_FORCE_FLUSH_PENDING := true
			return false
		}
		if _LOGGER_APPEND_OWNERS.Count > 0 || _LOGGER_APPEND_DEBT_REPAIRS.Count
			return false
		Debts := _LOGGER_APPEND_DEBTS.Clone()
	} finally {
		Critical(PreviousCritical)
	}
	for Path, _ in Debts {
		if !_LoggerRepairAppendDebt(Path,
				FSFlushFileBuffers, _LoggerTruncateAppend)
			return false
	}
	return true
}

; Establish the logger's durable shutdown boundary while OnExit may still
; refuse. A successful recovery can enqueue one dropped-lines summary, so one
; bounded successor flush is required before the queues can be declared empty.
; An in-flight owner returns false: after OnExit refusal that owner resumes and
; completes its append instead of being abandoned with its snapshot detached.
; Optional refusal evidence contains only a detached snapshot of native owner
; counters; inspecting it never flushes, repairs, or releases logger ownership.
; @param Refusal {Map|Integer} Receives primitive refusal evidence, or zero on success.
; @param FlushFn {Func|Integer} Test seam replacing _LoggerFlush; zero uses it.
; @returns {Boolean} True only after the existing durable shutdown boundary.
LoggerPrepareShutdown(&Refusal := 0, FlushFn := 0) {
	Refusal := 0
	Flush := HasMethod(FlushFn, "Call") ? FlushFn : _LoggerFlush
	if !_LoggerRepairShutdownDebts() {
		Refusal := _LoggerShutdownRefusalSnapshot("repair")
		return false
	}
	if !Flush.Call(true) {
		Refusal := _LoggerShutdownRefusalSnapshot("flush")
		return false
	}
	; Timers still running at shutdown can log while a flush writes outside
	; Critical, so one successor flush could leave a burst queued. Drain again
	; within a fixed bound; a sink that refuses every append still ends in the
	; pending-debt refusal below.
	loop LOGGER_SHUTDOWN_SUCCESSOR_FLUSHES {
		if !_LoggerHasPendingDebt()
			break
		if !Flush.Call(true) {
			Refusal := _LoggerShutdownRefusalSnapshot("successor_flush")
			return false
		}
	}
	if _LoggerHasPendingDebt() {
		Refusal := _LoggerShutdownRefusalSnapshot("pending_debt")
		return false
	}
	return true
}

; True once no thread holds a flush, an append or a repair: the only state a
; shutdown refusal can be waiting for without a sink having refused anything.
; @returns {Boolean} False while an interrupted owner still has to resume.
LoggerFlushSettled() {
	global _LOGGER_FLUSH_ACTIVE, _LOGGER_APPEND_OWNERS, _LOGGER_APPEND_DEBT_REPAIRS
	PreviousCritical := Critical("On")
	try return !_LOGGER_FLUSH_ACTIVE && _LOGGER_APPEND_OWNERS.Count == 0
		&& _LOGGER_APPEND_DEBT_REPAIRS.Count == 0
	finally Critical(PreviousCritical)
}

; Opening a log is a read of the buffered sink. A completed flush can still
; have requeued refused writes, so neither an active owner nor retained debt
; may be presented as a current file (or as proof that nothing warned).
; A flush writes outside Critical, so a timer can queue lines while it writes:
; after a native menu that blocked every timer for half a minute, the lines
; they queued in the flush that followed made « Export the logs » refuse
; (maintainer's report, 2026-12-12). Those lines are drained within the same
; bound as at shutdown; an owner still writing, or a sink that refuses, still
; refuses the read.
; @param FlushFn {Func|Integer} Test seam replacing _LoggerFlush; zero uses it.
; @returns {Boolean} True once the files hold every line queued so far.
LoggerFlushForRead(FlushFn := 0) {
	global LOGGER_SHUTDOWN_SUCCESSOR_FLUSHES
	Flush := HasMethod(FlushFn, "Call") ? FlushFn : _LoggerFlush
	if !Flush.Call(true)
		return false
	loop LOGGER_SHUTDOWN_SUCCESSOR_FLUSHES {
		if !LoggerFlushSettled() || !_LoggerHasPendingDebt()
			break
		if !Flush.Call(true)
			return false
	}
	return LoggerFlushSettled() && !_LoggerHasPendingDebt()
}

; Runs a read of the log files once they hold every queued line. A flush still
; owned by another thread belongs to a thread this one interrupted: AutoHotkey
; threads stack, so that owner resumes only once this thread returns, and no
; wait here can see it finish. « Export the logs » clicked as the menu closed
; interrupted the watchdog's ERROR flush and refused (maintainer's log,
; 2026-12-21 15:32:42). The read therefore runs again from a new timer thread,
; after the owner, within [logger] flush_for_read_attempts; a sink that
; refused, or an owner that never finishes, still refuses it.
; @param Read {Func} Runs once the files are current; its result is returned.
; @param Refuse {Func} Runs when the files cannot be made current.
; @param Ports {Map|Integer} Tests only: "flush" (LoggerFlushForRead's FlushFn),
;   "settled" (→ Boolean, LoggerFlushSettled's answer), "schedule" (Fn,
;   DelayMs: runs Fn once, later), and "attempts" and "retry_ms" for a child
;   process that loads no timing registry.
; @param Attempt {Integer} This attempt's number, 1 for the caller's.
; @returns {Any} Read's or Refuse's result, or true when the read was scheduled again.
LoggerReadAfterFlush(Read, Refuse, Ports := 0, Attempt := 1) {
	if !HasMethod(Read, "Call") || !HasMethod(Refuse, "Call")
		throw TypeError("A log read needs its read and refusal callbacks.", -1)
	Ports := (Ports is Map) ? Ports : Map()
	if LoggerFlushForRead(Ports.Get("flush", 0))
		return Read.Call()
	Settled := Ports.Has("settled") ? Ports["settled"].Call() : LoggerFlushSettled()
	Attempts := Settled ? Attempt
		: Ports.Has("attempts") ? Ports["attempts"] : TimingsGet("logger", "flush_for_read_attempts")
	; No line here: one queued now would be the next read's debt, and the
	; caller's refusal says why it gave up.
	if Settled || (Attempt >= Attempts)
		return Refuse.Call()
	DelayMs := Ports.Has("retry_ms") ? Ports["retry_ms"] : TimingsGet("logger", "flush_for_read_retry_ms")
	LoggerDebug("Logger", "A log read waits for the flush an interrupted thread owns: attempt {1} of {2} in {3} ms.",
		Attempt + 1, Attempts, DelayMs)
	Next := LoggerReadAfterFlush.Bind(Read, Refuse, Ports, Attempt + 1)
	if Ports.Has("schedule")
		Ports["schedule"].Call(Next, DelayMs)
	else
		_LoggerArmTimer(Next, -DelayMs)
	return true
}

; The logger's one native timer call: the flusher's period and a read's retry
; (a negative period runs Fn once). The logger loads before the timer
; scheduler, whose failures it reports, so it cannot schedule through it. The
; timer inventory (test_fast_timer_inventory.ahk) reads every call of this
; function as an arming site, so a poller armed here is listed by its own name.
_LoggerArmTimer(LoggerTimerFn, PeriodMs) {
	SetTimer(LoggerTimerFn, PeriodMs)
}

; An owner under OnExit can only resume once OnExit returns, so such a refusal
; ends by itself. A sink that refused holds no owner and is a real refusal.
; @param Refusal {Map|Integer} The evidence LoggerPrepareShutdown returned.
; @returns {Boolean} True when the refusal names an interrupted owner.
LoggerShutdownRefusalSettles(Refusal) {
	return (Refusal is Map) && (Refusal["flush_active"] || Refusal["append_owners"] > 0
		|| Refusal["append_repairs"] > 0)
}

; Sample existing ownership and queue counts at the refusing caller's boundary.
; Paths, queue names, message bodies, file objects, and handles never leave here.
; Records the closed stage of a refused append and returns false.
_LoggerRefuseAppend(Stage) {
	global _LOGGER_LAST_APPEND_FAILURE
	_LOGGER_LAST_APPEND_FAILURE := Stage
	return false
}

_LoggerShutdownRefusalSnapshot(Phase) {
	global _LOGGER_FLUSH_ACTIVE, _LOGGER_FORCE_FLUSH_PENDING, _LOGGER_LAST_APPEND_FAILURE
	global _LOGGER_APPEND_OWNERS, _LOGGER_APPEND_DEBTS, _LOGGER_APPEND_DEBT_REPAIRS
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS
	PreviousCritical := Critical("On")
	try {
		return Map(
			"phase", Phase,
			"flush_active", _LOGGER_FLUSH_ACTIVE,
			"force_flush_pending", _LOGGER_FORCE_FLUSH_PENDING,
			"append_owners", _LOGGER_APPEND_OWNERS.Count,
			"append_debts", _LOGGER_APPEND_DEBTS.Count,
			"append_repairs", _LOGGER_APPEND_DEBT_REPAIRS.Count,
			"main_lines", _LOGGER_PENDING.Length,
			"error_lines", _LOGGER_PENDING_ERRORS.Length,
			"last_append_failure", _LOGGER_LAST_APPEND_FAILURE)
	} finally {
		Critical(PreviousCritical)
	}
}

; Drain the pending-lines queue into the log file in one complete append.
; Called only by the serialized owner above. When ``ForceFlush`` is true, both
; the exact byte count and the FlushFileBuffers receipt must succeed before the
; batch is acknowledged. Failure restores the pre-append boundary.
_LoggerFlushOwned(ForceFlush) {
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, LOGGER_LOG_PATH, LOGGER_ERRORS_LOG_PATH
	global _LOGGER_PATH_DATE, LOGGER_RETENTION_DAYS

	; This is the periodic tick: close the repeat streaks that are due, so a
	; source that fell silent is summarised without waiting for another line.
	; First, so the summaries join the queue this very flush writes.
	_LoggerFlushRepeats(false)

	; Midnight rollover. The driver routinely stays up across several days, so
	; without this the dated filename resolved at init would capture every later
	; entry — misdating the log and making _LoggerPurgeOldLogs, which ages files
	; by the date in their NAME, discard still-recent data. Cheap enough for the
	; flush tick: one FormatTime and a string compare.
	if (_LOGGER_PATH_DATE != "" and _LOGGER_PATH_DATE != FormatTime(, "yyyy-MM-dd")) {
		RolledDir := _LoggerResolveDatedPaths()
		; Same sentinel guard as LoggerInit: a window not loaded yet purges nothing.
		if (LOGGER_RETENTION_DAYS > 0)
			_LoggerPurgeOldLogs(RolledDir, LOGGER_RETENTION_DAYS)
	}

	; Prevent the timer from re-entering while we swap-and-drain the pending queues.
	; Without Critical, a hotkey or OnMessage callback fired mid-swap could push a
	; line into the OLD array reference that we have already captured — losing it.
	local _crit := Critical("On")
	try {
		Pending := _LOGGER_PENDING
		_LOGGER_PENDING := []
		PendingErr := _LOGGER_PENDING_ERRORS
		_LOGGER_PENDING_ERRORS := []
	} finally {
		Critical(_crit)
	}

	; A timer can detach this snapshot before midnight and resume after the path
	; rollover above. Route by each line's sampled date, not by the wall clock at
	; flush time, so valid diagnostics never move into the wrong daily archive.
	MainResult := _LoggerAppendDatedQueue(Pending, false,
		_LOGGER_PATH_DATE, ForceFlush)
	if MainResult["failed"].Length > 0
		_LoggerRequeue(MainResult["failed"], [])
	ErrorsResult := _LoggerAppendDatedQueue(PendingErr, true,
		_LOGGER_PATH_DATE, ForceFlush)
	if ErrorsResult["failed"].Length > 0
		_LoggerRequeue([], ErrorsResult["failed"])
	WriteSucceeded := MainResult["wrote"]

	; Report the truncation only once the sink is proven writable again. Emitting
	; while it is dead would push the report onto the very queue that is
	; overflowing; queuing it here means it goes out on the next tick.
	if (WriteSucceeded and _LOGGER_DROPPED_LINES > 0)
		_LoggerEmitDroppedSummary()
}

; Partition a detached queue using the immutable date prefix emitted with each
; formatted line. Undated separators are attached to the next dated record (the
; session banner shape); trailing legacy/test lines use the active path date.
_LoggerGroupLinesByDate(Lines, FallbackDate) {
	Groups := Map()
	Undated := []
	for _, Line in Lines {
		LineDate := ""
		if RegExMatch(Line, "^(\d{4}-\d{2}-\d{2})(?:\s|$)", &DateMatch)
			LineDate := DateMatch[1]
		if (LineDate == "") {
			Undated.Push(Line)
			continue
		}
		if !Groups.Has(LineDate)
			Groups[LineDate] := []
		for _, PrefixLine in Undated
			Groups[LineDate].Push(PrefixLine)
		Undated := []
		Groups[LineDate].Push(Line)
	}
	if Undated.Length > 0 {
		if !Groups.Has(FallbackDate)
			Groups[FallbackDate] := []
		for _, Line in Undated
			Groups[FallbackDate].Push(Line)
	}
	return Groups
}

_LoggerDatedPathForDate(Date, ErrorsOnly := false) {
	global LOGGER_LOG_PATH, LOGGER_ERRORS_LOG_PATH, _LOGGER_PATH_DATE
	BasePath := ErrorsOnly ? LOGGER_ERRORS_LOG_PATH : LOGGER_LOG_PATH
	; An empty path date is the supported pre-init/test seam: callers may provide
	; an exact sink path without enabling daily rotation ownership.
	if (_LOGGER_PATH_DATE == "" || Date == _LOGGER_PATH_DATE)
		return BasePath
	SlashAt := InStr(BasePath, "\", false, -1)
	if (BasePath == "" || SlashAt == 0)
		return ""
	Prefix := ErrorsOnly ? AppDirsLogErrorsPrefix() : AppDirsLogUnifiedPrefix()
	return SubStr(BasePath, 1, SlashAt) . Prefix . Date . AppDirsLogExtension()
}

_LoggerAppendDatedQueue(Lines, ErrorsOnly, FallbackDate, ForceFlush) {
	global _LOGGER_STABLE_DEFERRED, _LOGGER_UNSTABLE_PATHS
	Result := Map("failed", [], "wrote", false)
	IsDeferred := ForceFlush && _LOGGER_STABLE_DEFERRED
	for Date, DatedLines in _LoggerGroupLinesByDate(Lines, FallbackDate) {
		Blob := ""
		for _, Line in DatedLines
			Blob .= Line . "`r`n"
		Path := _LoggerDatedPathForDate(Date, ErrorsOnly)
		if (Path != "" && _LoggerAppendComplete(Path, Blob, ForceFlush && !IsDeferred, 0, 0, 0, 0, DatedLines)) {
			Result["wrote"] := true
			if IsDeferred
				_LOGGER_UNSTABLE_PATHS[Path] := true
			continue
		}
		for _, Line in DatedLines
			Result["failed"].Push(Line)
	}
	return Result
}

; One-line report of the lines the cap sacrificed, modelled on
; _LoggerEmitDedupSummary: it bypasses _LoggerEmit, rebuilds the timestamp
; itself, and pushes straight onto the ring and the queues. It must
; NOT call _LoggerFlush — this runs FROM _LoggerFlush, so a forced re-entry
; there would recurse.
_LoggerEmitDroppedSummary() {
	global LOGGER_SEVERITY, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_TEST_SINK
	global _LOGGER_DROPPED_LINES, LOGGER_PENDING_CAP
	Count := _LOGGER_DROPPED_LINES
	_LOGGER_DROPPED_LINES := 0
	Word := (Count == 1) ? "line" : "lines"
	MsgLine := Format("[WARNING] [logger] {1} pending {2} dropped: a queue hit the {3}-line cap while the sink was failing.", Count, Word, LOGGER_PENDING_CAP)
	Line := WallClockTimestamp() . " " . MsgLine
	_LoggerCountWritten("WARNING")
	_LoggerPushRing(Line)
	if _LOGGER_TEST_SINK != 0 {
		try _LOGGER_TEST_SINK(Line)
	}
	_LOGGER_PENDING.Push(Line)
	_LOGGER_PENDING_ERRORS.Push(Line)
}

; Drops the OLDEST entries of Queue until it fits LOGGER_PENDING_CAP, counting
; the casualties in _LOGGER_DROPPED_LINES. Truncating from the front is the
; whole point: the requeue re-inserts its snapshot at index 1, so index 1 is the
; oldest record and the newest diagnostics — the ones describing whatever is
; breaking right now — live at the end. Popping from the back would keep the
; stale history and throw away the evidence.
_LoggerTrimQueueToCap(Queue) {
	global LOGGER_PENDING_CAP, _LOGGER_DROPPED_LINES
	Excess := Queue.Length - LOGGER_PENDING_CAP
	if (Excess <= 0)
		return
	Queue.RemoveAt(1, Excess)
	_LOGGER_DROPPED_LINES += Excess
}

; Restore a failed flush snapshot ahead of records logged while the sink write
; was in flight. This preserves original order and makes the next periodic
; flush retry the exact records rather than silently discarding diagnostics.
_LoggerRequeue(Pending, PendingErr) {
	global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS
	local _crit := Critical("On")
	try {
		loop Pending.Length
			_LOGGER_PENDING.InsertAt(1, Pending[Pending.Length - A_Index + 1])
		loop PendingErr.Length
			_LOGGER_PENDING_ERRORS.InsertAt(1, PendingErr[PendingErr.Length - A_Index + 1])
		; Both queues are capped here rather than at each call site: the four
		; callers pass [] for the queue they do not own, so this is the single
		; place every requeued line has to pass through.
		_LoggerTrimQueueToCap(_LOGGER_PENDING)
		_LoggerTrimQueueToCap(_LOGGER_PENDING_ERRORS)
	} finally {
		Critical(_crit)
	}
}

_LoggerOnExitFlush(ExitReason, ExitCode) {
		if IsSet(HotPath_StopStatistics)
			HotPath_StopStatistics()
		; If the very last log call before shutdown was itself a suppressed
		; duplicate, its streak's "N more identical lines" summary is still
		; pending — the streak only ever gets flushed when a DIFFERENT line
		; arrives (see _LoggerEmit). The same holds for every open repeat
		; streak. The terminal flush emits both now so a repeating warning/error
		; storm immediately preceding this exit/reload is not silently lost
		; (logger-dedup-streak-lost-on-exit).
		_LoggerFlushRepeats(true)
		; Use the forced-flush path on exit too — a subsequent OS kill cannot
		; replay the buffered append.
		_LoggerFlush(true)
		LoggerDeferStableFlush(false)
		return 0
}

; Recompute the cached integer severity and per-level fast-path flags from
; ``LOGGER_MIN_LEVEL``. Called once from LoggerInit and anywhere the minimum
; level is mutated at runtime.
_LoggerRefreshFastFlags() {
		global LOGGER_MIN_LEVEL, LOGGER_SEVERITY
		global _LOGGER_MIN_SEVERITY, _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED
		global _LOGGER_WARN_ENABLED, _LOGGER_ERROR_ENABLED
		_LOGGER_MIN_SEVERITY := LOGGER_SEVERITY.Has(LOGGER_MIN_LEVEL)
				? LOGGER_SEVERITY[LOGGER_MIN_LEVEL]
				: 20
		_LOGGER_DEBUG_ENABLED := (_LOGGER_MIN_SEVERITY <= 10)
		_LOGGER_INFO_ENABLED := (_LOGGER_MIN_SEVERITY <= 20)
		_LOGGER_WARN_ENABLED := (_LOGGER_MIN_SEVERITY <= 30)
		_LOGGER_ERROR_ENABLED := (_LOGGER_MIN_SEVERITY <= 40)
}

; Retro-applies the configured level to everything that was logged BEFORE
; LoggerInit resolved it.
;
; The pre-init fast-path flags fail OPEN (see their declaration) so no boot-phase
; line is lost before the user's log_level can be read — but that would otherwise
; hand a user running at log_level = ERROR a full boot's worth of DEBUG and INFO
; noise, since _LoggerEmit queues unconditionally while the log path is unknown
; and LoggerInit later drains the whole queue to disk. Filtering the queue here,
; immediately after _LoggerRefreshFastFlags and before the drain, makes the
; pre-init window behave exactly like the post-init one for every level, in both
; directions (logger-preinit-level-drop).
;
; The ring buffer is intentionally NOT level-filtered so live debugging retains
; boot context. Crash reports consume only its redacted line-count summary.
_LoggerDropPreInitBelowLevel() {
		global _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, LOGGER_MIN_LEVEL
		Before := _LOGGER_PENDING.Length
		_LOGGER_PENDING := _LoggerFilterQueueByLevel(_LOGGER_PENDING, true)
		_LOGGER_PENDING_ERRORS := _LoggerFilterQueueByLevel(_LOGGER_PENDING_ERRORS)
		Dropped := Before - _LOGGER_PENDING.Length
		if (Dropped > 0) {
				LoggerDebug("logger", "Dropped {1} pre-init line(s) below the configured level '{2}'.",
						Dropped, LOGGER_MIN_LEVEL)
		}
}

; Returns a copy of ``Queue`` holding only the lines at or above the cached
; minimum severity. A formatted line looks like
; "yyyy-MM-dd HH:mm:ss:fff [LEVEL] [Tag] body", so the first "[WORD] [" pair is
; always the level; anything without one is structural (the blank separator, the
; session banner) and is always kept.
; @param Queue {Array} Formatted lines.
; @param CountDropped {Boolean} True for the unified queue: a removed line was
;   counted as written when it was emitted and now moves to the dropped figure.
; @returns {Array} The lines kept.
_LoggerFilterQueueByLevel(Queue, CountDropped := false) {
		global LOGGER_SEVERITY, _LOGGER_MIN_SEVERITY, _LOGGER_VOLUME, LOGGER_VOLUME_BUCKET
		Kept := []
		for _, Line in Queue {
				if !RegExMatch(Line, "\[([A-Z]+)\] \[", &M) {
						Kept.Push(Line)
						continue
				}
				if !LOGGER_SEVERITY.Has(M[1]) {
						Kept.Push(Line)
						continue
				}
				if (LOGGER_SEVERITY[M[1]] >= _LOGGER_MIN_SEVERITY) {
						Kept.Push(Line)
				} else if CountDropped {
						_LOGGER_VOLUME[LOGGER_VOLUME_BUCKET[M[1]]] -= 1
						_LOGGER_VOLUME["dropped"] += 1
				}
		}
		return Kept
}

; Verbose detail — setter calls, state snapshots, per-keystroke events.
; Short-circuits on the cached flag so disabled DEBUG collapses to a
; single boolean test, no Format / FileAppend cost on the hot path.
LoggerDebug(Tag, Msg, Args*) {
		global _LOGGER_DEBUG_ENABLED, _LOGGER_VOLUME
		if !_LOGGER_DEBUG_ENABLED {
				_LOGGER_VOLUME["dropped"] += 1
				return
		}
		_LoggerEmit("DEBUG", Tag, Msg, Args*)
}

; Cheap predicate for hot-path call sites (per-keystroke dispatch) that want to
; skip building a debug line entirely — its variadic argument array and string
; interpolation — when DEBUG is off. LoggerDebug already short-circuits inside,
; but the call + arg-array build still costs something per keystroke; gating at
; the call site removes even that. Mirrors the macOS Logger.is_enabled(DEBUG).
LoggerIsDebugEnabled() {
		global _LOGGER_DEBUG_ENABLED
		return _LOGGER_DEBUG_ENABLED
}

; Appends one DEBUG diagnostic to a fixed-name auxiliary log while retaining at
; most one bounded archive. The optional cap exists for deterministic regression
; tests; production callers share LOGGER_AUXILIARY_LOG_MAX_BYTES.
LoggerAppendBoundedDebug(Path, Line, MaxBytes := 0) {
	global LOGGER_AUXILIARY_LOG_MAX_BYTES
	if !LoggerIsDebugEnabled()
		return false
	if !(Path is String) || Path == "" || !(Line is String)
		return false
	if !MaxBytes
		MaxBytes := LOGGER_AUXILIARY_LOG_MAX_BYTES
	if Type(MaxBytes) != "Integer" || MaxBytes < 4
		return false
	; Admission and rotation consume the exact redacted bytes inside the append
	; owner. Measuring the raw line can undercount expansions or reject a secret
	; whose redacted replacement would fit; redacting here would run it twice.
	return _LoggerAppendComplete(Path, Line . "`r`n", false,
		0, 0, 0, 0, 0, MaxBytes)
}

; Called only after the sink has admitted its privacy policy and reserved Path.
; Repair precedes every size decision so rotation never moves an unpaid native
; rollback boundary to a different owner. The byte cap includes a new-file BOM.
_LoggerPrepareBoundedAppend(Path, Blob, MaxBytes, FlushFn, TruncateFn) {
	PayloadBytes := StrPut(Blob, "UTF-8") - 1
	BomBytes := StrPut(Chr(0xFEFF), "UTF-8") - 1
	if PayloadBytes + BomBytes > MaxBytes
		return false
	ArchivePath := Path . ".1"
	for RepairPath in [Path, ArchivePath] {
		if !_LoggerRepairAppendDebt(RepairPath, FlushFn, TruncateFn)
			return false
	}
	if FileExist(ArchivePath) && FileGetSize(ArchivePath) > MaxBytes
		FileDelete(ArchivePath)
	CurrentBytes := FileExist(Path) ? FileGetSize(Path) : 0
	NextBytes := CurrentBytes + PayloadBytes + (CurrentBytes == 0 ? BomBytes : 0)
	if NextBytes > MaxBytes {
		if FileExist(ArchivePath)
			FileDelete(ArchivePath)
		; A legacy file above the cap cannot become a bounded archive.
		if CurrentBytes > MaxBytes
			FileDelete(Path)
		else if FileExist(Path)
			FileMove(Path, ArchivePath, false)
	}
	return true
}

; Start of a routine internal operation (debug granularity). Pair with Done.
LoggerTrace(Tag, Msg, Args*) {
		global _LOGGER_DEBUG_ENABLED, _LOGGER_VOLUME
		if !_LOGGER_DEBUG_ENABLED {
				_LOGGER_VOLUME["dropped"] += 1
				return
		}
		_LoggerEmit("TRACE", Tag, Msg, Args*)
}

; Successful end of a routine internal operation. Pair with Trace.
LoggerDone(Tag, Msg, Args*) {
		global _LOGGER_DEBUG_ENABLED, _LOGGER_VOLUME
		if !_LOGGER_DEBUG_ENABLED {
				_LOGGER_VOLUME["dropped"] += 1
				return
		}
		_LoggerEmit("DONE", Tag, Msg, Args*)
}

; General status worth knowing — config loaded, feature toggled, model changed.
LoggerInfo(Tag, Msg, Args*) {
		global _LOGGER_INFO_ENABLED, _LOGGER_VOLUME
		if !_LOGGER_INFO_ENABLED {
				_LOGGER_VOLUME["dropped"] += 1
				return
		}
		_LoggerEmit("INFO", Tag, Msg, Args*)
}

; Evidence record (spec section 4.3): an INFO line, rendered [INFO], that neither
; the consecutive dedup nor the repeat collapser ever withholds. For the result
; lines of a field check or a diagnostics probe that a person is asked to send
; back, where records share one template and differ by arguments and the same
; check may run again minutes later. Not a lifecycle half and not a substitute
; for LoggerInfo: use it only for data meant to be read back.
LoggerEvidence(Tag, Msg, Args*) {
		global _LOGGER_INFO_ENABLED, _LOGGER_VOLUME
		if !_LOGGER_INFO_ENABLED {
				_LOGGER_VOLUME["dropped"] += 1
				return
		}
		_LoggerEmitBody("INFO", Tag, Msg, _LoggerFormatBody(Msg, Args), true)
}

; The lifecycles timed for the keyboard hook guard's stall culprit: "open" maps
; a tag to its running START { Msg, Start } (one per tag: a nested START of the
; same tag replaces it), "closed" those closed since the last take, the
; longest "kept" of them.
; Static ownership: a START can run before this file's initializers.
_LoggerLifecycles() {
	static Owner := _LoggerLifecyclesNew()
	return Owner
}

_LoggerLifecyclesNew() {
	; Kept: the closed lifecycles held between two takes; the shortest is dropped
	; past it. A property, not a global: a START can run before the globals.
	return { Open: Map(), Closed: [], Kept: 32, MsPerTick: 1000.0 / PerfClockFrequency() }
}

; The performance counter in milliseconds, the timebase of the keyboard hook
; guard, read through the measurement clock adapter the logger includes.
_LoggerLifecycleNowMs(Owner) {
	return PerfClockTicks() * Owner.MsPerTick
}

; Times a START, at any log level: the guard needs it when INFO is off too.
_LoggerLifecycleOpen(Tag, Msg) {
	Owner := _LoggerLifecycles()
	Owner.Open[Tag] := { Msg: Msg, Start: _LoggerLifecycleNowMs(Owner) }
}

; Closes the tag's lifecycle (its SUCCESS or ERROR) and keeps it, dropping the
; shortest kept one once Owner.Kept are held.
_LoggerLifecycleClose(Tag) {
	Owner := _LoggerLifecycles()
	if !Owner.Open.Has(Tag)
		return
	Open := Owner.Open[Tag]
	Owner.Open.Delete(Tag)
	Ms := _LoggerLifecycleNowMs(Owner) - Open.Start
	Owner.Closed.Push({ Tag: Tag, Msg: Open.Msg, Ms: Ms, Running: false })
	if (Owner.Closed.Length > Owner.Kept) {
		Shortest := 1
		for Index, Kept in Owner.Closed
			if (Kept.Ms < Owner.Closed[Shortest].Ms)
				Shortest := Index
		Owner.Closed.RemoveAt(Shortest)
	}
}

/**
 * Hands over the longest lifecycle that overlapped the last WindowMs: closed
 * since the last call, or still open and started within the window (an older
 * open one is a START never closed, not this window's work), and forgets the
 * closed ones. The keyboard hook guard names it when no segment was slow.
 * @param {Number} NowMs The performance counter in milliseconds.
 * @param {Number} WindowMs The interval the caller measured.
 * @param {Number} MaxMs The longest lifecycle that may be named, 0 for any: one
 *   much longer than a hold kept the message pump running most of its time
 *   (the tray menu's navigation, 20303 ms, named for a 653 ms hold).
 * @returns {Object|Integer} { Tag, Msg (the template), Ms, Running }, or 0.
 */
LoggerTakeLongestLifecycle(NowMs, WindowMs, MaxMs := 0) {
	Owner := _LoggerLifecycles()
	Best := 0
	for Closed in Owner.Closed
		if (!MaxMs || (Closed.Ms <= MaxMs)) && (!IsObject(Best) || (Closed.Ms > Best.Ms))
			Best := Closed
	Owner.Closed := []
	for Tag, Open in Owner.Open {
		Ms := NowMs - Open.Start
		if (Ms <= WindowMs) && (!MaxMs || (Ms <= MaxMs)) && (!IsObject(Best) || (Ms > Best.Ms))
			Best := { Tag: Tag, Msg: Open.Msg, Ms: Ms, Running: true }
	}
	return Best
}

; Start of a significant action (init, HTTP request, user-triggered op).
; Pair with Success — a missing Success in the logs flags a silent failure.
LoggerStart(Tag, Msg, Args*) {
		global _LOGGER_INFO_ENABLED, _LOGGER_VOLUME
		_LoggerLifecycleOpen(Tag, Msg)
		if !_LOGGER_INFO_ENABLED {
				_LOGGER_VOLUME["dropped"] += 1
				return
		}
		_LoggerEmit("START", Tag, Msg, Args*)
}

; Successful completion of a significant action. Pair with Start.
LoggerSuccess(Tag, Msg, Args*) {
		global _LOGGER_INFO_ENABLED, _LOGGER_VOLUME
		_LoggerLifecycleClose(Tag)
		if !_LOGGER_INFO_ENABLED {
				_LOGGER_VOLUME["dropped"] += 1
				return
		}
		_LoggerEmit("SUCCESS", Tag, Msg, Args*)
}

; Unexpected condition the code can recover from; must be investigated.
LoggerWarn(Tag, Msg, Args*) {
		global _LOGGER_WARN_ENABLED, _LOGGER_VOLUME
		if !_LOGGER_WARN_ENABLED {
				_LOGGER_VOLUME["dropped"] += 1
				return
		}
		_LoggerEmit("WARNING", Tag, Msg, Args*)
}

; Unrecoverable failure; execution should stop or degrade gracefully.
LoggerError(Tag, Msg, Args*) {
		global _LOGGER_ERROR_ENABLED, _LOGGER_VOLUME
		_LoggerLifecycleClose(Tag)
		if !_LOGGER_ERROR_ENABLED {
				_LOGGER_VOLUME["dropped"] += 1
				return
		}
		_LoggerEmit("ERROR", Tag, Msg, Args*)
}

; The log-volume totals since the process started (spec section 5.3).
; @returns {Map} A fresh copy, one entry per LOGGER_VOLUME_FIELDS name.
LoggerVolume() {
	global _LOGGER_VOLUME
	return _LOGGER_VOLUME.Clone()
}

; What was counted since the previous call, starting the next interval. The totals
; are untouched, so a periodic reporter and a diagnostic never disturb each other.
; @returns {Map} Same names as LoggerVolume.
LoggerVolumeInterval() {
	global _LOGGER_VOLUME, _LOGGER_VOLUME_MARK, LOGGER_VOLUME_FIELDS
	PreviousCritical := Critical("On")
	try {
		Delta := Map()
		for Field in LOGGER_VOLUME_FIELDS {
			Delta[Field] := _LOGGER_VOLUME[Field] - _LOGGER_VOLUME_MARK[Field]
			_LOGGER_VOLUME_MARK[Field] := _LOGGER_VOLUME[Field]
		}
		return Delta
	} finally Critical(PreviousCritical)
}

; Renders counters as the text of an evidence record, byte for byte what the Lua
; core's volume_text prints.
; @param Counters {Map} From LoggerVolume or LoggerVolumeInterval; a missing name is 0.
; @returns {String} "debug=N info=N warn=N error=N dropped=N suppressed=N collapsed=N".
LoggerVolumeText(Counters) {
	global LOGGER_VOLUME_FIELDS
	Text := ""
	for Field in LOGGER_VOLUME_FIELDS
		Text .= (Text == "" ? "" : " ") . Field . "=" . Counters.Get(Field, 0)
	return Text
}

; Zeroes the counters. For tests; the running driver never calls it.
LoggerResetVolume() {
	global _LOGGER_VOLUME, _LOGGER_VOLUME_MARK, LOGGER_VOLUME_FIELDS
	for Field in LOGGER_VOLUME_FIELDS {
		_LOGGER_VOLUME[Field] := 0
		_LOGGER_VOLUME_MARK[Field] := 0
	}
}

; Registers a callable that receives every formatted log line (as a string).
; Used exclusively by tests — never call from production code.
; @param Fn {Callable} One-arity function receiving the formatted line string.
LoggerSetTestSink(Fn) {
	global _LOGGER_TEST_SINK
	_LOGGER_TEST_SINK := Fn
}

; Removes the registered test sink. Call in test cleanup to avoid bleed.
LoggerClearTestSink() {
	global _LOGGER_TEST_SINK
	_LOGGER_TEST_SINK := 0
}

; Return a snapshot of the in-memory ring buffer in chronological order, so
; the most recent line is last. Useful for a "Dump recent logs" menu entry.
LoggerRingBufferSnapshot() {
		global LOGGER_RING_BUFFER, LOGGER_RING_BUFFER_SIZE, LOGGER_RING_CURSOR
		if LOGGER_RING_BUFFER.Length == 0 {
				return []
		}
		if LOGGER_RING_BUFFER.Length < LOGGER_RING_BUFFER_SIZE {
				; Buffer not yet full — entries are already in order.
				Snapshot := []
				for _, Line in LOGGER_RING_BUFFER {
						Snapshot.Push(Line)
				}
				return Snapshot
		}
		; Buffer is full and wrapped — read from cursor (oldest) to wrap-around.
		Snapshot := []
		Idx := LOGGER_RING_CURSOR
		loop LOGGER_RING_BUFFER_SIZE {
				Idx := Mod(Idx, LOGGER_RING_BUFFER_SIZE) + 1
				Snapshot.Push(LOGGER_RING_BUFFER[Idx])
		}
		return Snapshot
}





; ===================================
; ===================================
; ======= 3/ Internal helpers =======
; ===================================
; ===================================

; Counts one line that reaches the log under the volume figure of its level.
; @param Level {String} Key of LOGGER_VOLUME_BUCKET.
_LoggerCountWritten(Level) {
	global _LOGGER_VOLUME, LOGGER_VOLUME_BUCKET
	_LOGGER_VOLUME[LOGGER_VOLUME_BUCKET[Level]] += 1
}

; Format and emit a log line if the current level allows it. Best-effort —
; never raises so a logging failure cannot break the driver. Hot-path-safe.
_LoggerEmit(Level, Tag, Msg, Args*) {
		global LOGGER_SEVERITY
		; Safety net for unknown levels — the public wrappers already short-circuit
		; on the per-level fast-path flags, so a severity comparison here would be
		; a redundant second filter. Only guard against a completely unrecognised Level.
		if !LOGGER_SEVERITY.Has(Level) {
				return
		}
		_LoggerEmitBody(Level, Tag, Msg, _LoggerFormatBody(Msg, Args), false)
}

; Substitutes Args into the {N} template Msg. A bad format string must not
; break the driver, and the failure is recorded on the returned text itself.
; @param Msg {String} Template.
; @param Args {Array} Values; an empty array returns Msg unchanged.
; @returns {String} The formatted body.
_LoggerFormatBody(Msg, Args) {
		Body := Msg
		if Args.Length > 0 {
				try {
						Body := Format(Msg, Args*)
				} catch as FormatErr {
						; A bad format string must not break the driver, but falling back to
						; the raw template SILENTLY is the worst of both worlds: the line
						; still looks like a log entry while carrying none of its
						; information — every placeholder intact, every value gone — and
						; nothing anywhere records that the substitution failed (fail-fast contract).
						; Recursing into the logger to report it risks a loop on the hot
						; path, so the evidence rides on the emitted line itself.
						Body := Msg . "  [!! log format failed: " . FormatErr.Message
								. " — " . Args.Length . " arg(s) not substituted]"
				}
		}
		return Body
}

; Writes one already formatted line through both suppression layers, the ring,
; and the sinks. Best-effort — never raises. Hot-path-safe.
; @param Level {String} Key of LOGGER_SEVERITY.
; @param Tag {String} Module tag.
; @param Msg {String} The unformatted template (the INFO/DEBUG repeat key).
; @param Body {String} The formatted body.
; @param Exempt {Boolean} True for an evidence record (spec section 4.3): neither
;   the consecutive dedup nor the repeat collapser may withhold it.
_LoggerEmitBody(Level, Tag, Msg, Body, Exempt) {
		global LOGGER_LOG_PATH, LOGGER_MIN_LEVEL, LOGGER_SEVERITY, _LOGGER_PENDING
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT, _LastErrTime
		global _LOGGER_REPEAT_ENABLED, _LOGGER_STAMP_FN, _LOGGER_VOLUME
		; The shared wall-clock helper caches the second-resolution text while
		; sampling seconds and milliseconds from one non-interruptible SYSTEMTIME.
		; The test clock face, when installed, replaces that one sample.
		Stamp := _LOGGER_STAMP_FN ? _LOGGER_STAMP_FN.Call() : WallClockTimestamp()
		; Timestamp-independent message identity — the dedup key. Matches the macOS
		; logger, which dedups on its "[LEVEL] [module] body" line.
		MsgLine := Format("[{1}] [{2}] {3}", Level, Tag, Body)
		Line := Stamp . " " . MsgLine
		Now := _LoggerNowMs()

		; Due repeat streaks are closed on every emission, not only on the flush
		; tick, exactly like the shared core: each summary lands before the line
		; that found it due, and a slow tick cannot change what is written.
		if _LOGGER_REPEAT_ENABLED
				_LoggerExpireRepeatStreaks(Now, Stamp)

		; ── Deduplication ──
		; Suppress consecutive identical lines (any level) within a 5000 ms window so a
		; recurring line is de-bounced, not permanently silenced (logger-dedup-tick): a
		; streak that outlives the window re-surfaces. When the streak ends a single
		; "N identical lines suppressed" summary is emitted. Mirrors the macOS driver.
		; An evidence record is accepted like any line (it ends an open dedup streak
		; below) but is never itself withheld: it is the data a person was asked to
		; send back, so a shared template or an immediate rerun must not fold it.
		if (!Exempt and MsgLine == _LOGGER_DEDUP_KEY and (Now - _LastErrTime) < LOGGER_DEDUP_WINDOW_MS) {
				_LOGGER_DEDUP_COUNT += 1
				_LOGGER_VOLUME["suppressed"] += 1
				return
		}
		; ── Repeat collapsing ──
		; Only what the dedup let through reaches this layer, so a burst is reported
		; once, promptly, by the dedup summary and never counted twice.
		if (!Exempt and _LOGGER_REPEAT_ENABLED and _LoggerWithholdRepeat(Level, Tag, Msg, Body, Stamp, Now)) {
				_LOGGER_VOLUME["collapsed"] += 1
				return
		}
		if (_LOGGER_DEDUP_COUNT > 0) {
				_LoggerEmitDedupSummary(_LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT)
		}
		_LOGGER_DEDUP_KEY := MsgLine
		_LOGGER_DEDUP_LEVEL := Level
		_LOGGER_DEDUP_COUNT := 0
		_LastErrTime := Now

		_LoggerCountWritten(Level)
		_LoggerPushRing(Line)
		if _LOGGER_TEST_SINK != 0 {
				try _LOGGER_TEST_SINK(Line)
		}
	if (Level == "WARNING") {
		if IsSet(HealthCheck_RecordWarn)
			HealthCheck_RecordWarn()
	} else if (Level == "ERROR") {
		; The whole line, as the macOS and Linux logger cores record it: the body
		; alone said neither when the error happened nor which module raised it
		if IsSet(HealthCheck_RecordError)
			HealthCheck_RecordError(Line)
		; The UNFORMATTED template: the error window's signature must not change
		; with the arguments. It only decides and arms a timer (no logging here)
		if IsSet(ErrorDialog_OnError)
			ErrorDialog_OnError(Tag, Msg, Body, Stamp)
	}
	; Always enqueue the line unconditionally so pre-init messages (emitted
	; before LoggerInit has resolved LOGGER_LOG_PATH) survive until the first
	; flush. _LoggerFlush() skips the append when the path is still empty,
	; and LoggerInit() calls _LoggerFlush(false) to drain them once the path
	; is known.
	_LOGGER_PENDING.Push(Line)
	if LOGGER_SEVERITY[Level] >= LOGGER_SEVERITY["WARNING"] {
		global _LOGGER_PENDING_ERRORS
		_LOGGER_PENDING_ERRORS.Push(Line)
	}

	; Force a synchronous, file-handle-closed flush for ERROR and above only.
	; WARNING lines are safely batched; flushing on every WARNING would cause
	; double-writes when the buffered path also flushes during the same tick.
	if LOGGER_SEVERITY[Level] >= LOGGER_SEVERITY["ERROR"] {
		_LoggerFlush(true)
	}
}

; Emits the "[LEVEL] [logger] (up-arrow) N identical lines suppressed" summary that
; closes a dedup streak, matching the macOS logger byte-for-byte. Chr(0x2191) keeps
; the up-arrow out of the source so a UTF-8/BOM encoding regression cannot corrupt it.
; Takes the same ring / pending / errors path as a normal line, but never
; fires the healthcheck hooks (a suppressed warning/error storm is counted once, on
; its first occurrence, exactly like the deduped output).
_LoggerEmitDedupSummary(Level, Count) {
	global LOGGER_SEVERITY, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_TEST_SINK
	Word := (Count == 1) ? "line" : "lines"
	MsgLine := Format("[{1}] [logger] {2} {3} identical {4} suppressed", Level, Chr(0x2191), Count, Word)
	Line := WallClockTimestamp() . " " . MsgLine
	_LoggerCountWritten(Level)
	_LoggerPushRing(Line)
	if _LOGGER_TEST_SINK != 0 {
		try _LOGGER_TEST_SINK(Line)
	}
	_LOGGER_PENDING.Push(Line)
	if LOGGER_SEVERITY[Level] >= LOGGER_SEVERITY["WARNING"] {
		_LOGGER_PENDING_ERRORS.Push(Line)
	}
	if LOGGER_SEVERITY[Level] >= LOGGER_SEVERITY["ERROR"] {
		_LoggerFlush(true)
	}
}




; ==================================
; ===== 3.1) Repeat collapsing =====
; ==================================

; Milliseconds on the clock both suppression windows are measured with:
; A_TickCount, or the test clock when one is installed.
_LoggerNowMs() {
	global _LOGGER_CLOCK_FN
	return _LOGGER_CLOCK_FN ? _LOGGER_CLOCK_FN.Call() : A_TickCount
}

; Elapsed milliseconds between two readings of that clock, safe across the
; 32-bit tick rollover. 0 when Since is the later one: a hotkey may log, and open
; a streak, after its interrupted thread read the clock. No streak lives half the
; 32-bit range (24 days), since each one closes with its day.
_LoggerElapsedMs(Now, Since) {
	Age := (Now - Since) & 0xFFFFFFFF
	return Age < 0x80000000 ? Age : 0
}

; Arms repeat collapsing (spec section 4.2). LoggerInit's one-time block is the
; only production caller; a second arming raises instead of silently discarding
; every live streak and the counts it carries.
_LoggerRepeatEnable() {
	global _LOGGER_REPEAT_ENABLED
	if _LOGGER_REPEAT_ENABLED
		throw Error("logger: repeat collapsing is already enabled")
	_LoggerRepeatForget()
	_LOGGER_REPEAT_ENABLED := True
}

; Disarms repeat collapsing and forgets every streak without a summary. For test
; teardown; a live driver closes its streaks with _LoggerFlushRepeats(true).
_LoggerRepeatDisable() {
	global _LOGGER_REPEAT_ENABLED
	_LOGGER_REPEAT_ENABLED := False
	_LoggerRepeatForget()
}

_LoggerRepeatForget() {
	global _LOGGER_REPEAT_STREAKS, _LOGGER_REPEAT_DATE, _LOGGER_REPEAT_OLDEST
	PreviousCritical := Critical("On")
	try {
		_LOGGER_REPEAT_STREAKS := Map()
		_LOGGER_REPEAT_DATE := ""
		_LOGGER_REPEAT_OLDEST := ""
	} finally Critical(PreviousCritical)
}

; Emits the summaries that are due. The periodic form (Force false) closes the
; streaks whose window has elapsed, or all of them when the calendar date
; changed; the flush tick runs it so a source that fell silent is still
; summarised. The terminal form (Force true) is for exit and reload, after which
; nothing would ever close a streak again: it closes the open dedup streak first,
; then every repeat streak.
_LoggerFlushRepeats(Force) {
	global _LOGGER_REPEAT_ENABLED, _LOGGER_REPEAT_STREAKS, _LOGGER_DEDUP_COUNT, _LOGGER_DEDUP_LEVEL
	global _LOGGER_STAMP_FN
	if Force {
		if (_LOGGER_DEDUP_COUNT > 0) {
			_LoggerEmitDedupSummary(_LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT)
			_LOGGER_DEDUP_COUNT := 0
		}
		if _LOGGER_REPEAT_ENABLED
			_LoggerCloseRepeatStreaks(_LoggerNowMs(), true,
				_LOGGER_STAMP_FN ? _LOGGER_STAMP_FN.Call() : WallClockTimestamp())
		return
	}
	if (_LOGGER_REPEAT_ENABLED and _LOGGER_REPEAT_STREAKS.Count > 0)
		_LoggerExpireRepeatStreaks(_LoggerNowMs(),
			_LOGGER_STAMP_FN ? _LOGGER_STAMP_FN.Call() : WallClockTimestamp())
}

; Closes what is due: every streak when the calendar date changed (a streak
; never spans two days), otherwise the streaks whose window has elapsed. The
; common case, nothing due, costs one comparison.
_LoggerExpireRepeatStreaks(Now, Stamp) {
	global _LOGGER_REPEAT_STREAKS, _LOGGER_REPEAT_DATE, _LOGGER_REPEAT_OLDEST, LOGGER_REPEAT_WINDOW_MS
	Date := SubStr(Stamp, 1, 10)
	Closing := []
	PreviousCritical := Critical("On")
	try {
		if (_LOGGER_REPEAT_STREAKS.Count == 0) {
			_LOGGER_REPEAT_DATE := Date
		} else if (Date !== _LOGGER_REPEAT_DATE) {
			Closing := _LoggerTakeRepeatStreaks(Now, true)
			_LOGGER_REPEAT_DATE := Date
		} else if (_LOGGER_REPEAT_OLDEST != ""
				and _LoggerElapsedMs(Now, _LOGGER_REPEAT_OLDEST) >= LOGGER_REPEAT_WINDOW_MS) {
			Closing := _LoggerTakeRepeatStreaks(Now, false)
		}
	} finally Critical(PreviousCritical)
	_LoggerSummariseRepeatStreaks(Closing, Stamp)
}

; Closes every streak whose window has elapsed at Now, or all of them, and emits
; their summaries in the order the streaks were opened. Streaks are unpublished
; BEFORE any summary is emitted, so nothing re-entering the logger can observe a
; half-closed table.
_LoggerCloseRepeatStreaks(Now, Everything, Stamp) {
	Closing := _LoggerTakeRepeatStreaks(Now, Everything)
	_LoggerSummariseRepeatStreaks(Closing, Stamp)
}

; Claim and detach the complete snapshot before a timer or sink can re-enter.
; No callbacks or file I/O belong inside this short registry transaction.
_LoggerTakeRepeatStreaks(Now, Everything) {
	global _LOGGER_REPEAT_STREAKS, LOGGER_REPEAT_WINDOW_MS
	Closing := []
	PreviousCritical := Critical("On")
	try {
		for _, Streak in _LOGGER_REPEAT_STREAKS {
			if (Everything or _LoggerElapsedMs(Now, Streak.Start) >= LOGGER_REPEAT_WINDOW_MS)
				Closing.Push(Streak)
		}
		if (Closing.Length == 0)
			return Closing
		; Preserve creation order within the bounded table.
		loop Closing.Length - 1 {
			Current := Closing[A_Index + 1]
			Slot := A_Index
			while (Slot >= 1 and Closing[Slot].Seq > Current.Seq) {
				Closing[Slot + 1] := Closing[Slot]
				Slot -= 1
			}
			Closing[Slot + 1] := Current
		}
		for _, Streak in Closing
			_LOGGER_REPEAT_STREAKS.Delete(Streak.Key)
		_LoggerRecomputeOldestStreak(Now)
		return Closing
	} finally Critical(PreviousCritical)
}

; Detached streaks own their summaries; emission never holds the registry lock.
_LoggerSummariseRepeatStreaks(Closing, Stamp) {
	for _, Streak in Closing {
		if (Streak.Count > 0)
			_LoggerEmitRepeatSummary(Streak, Stamp)
	}
}

; Recomputes the earliest live streak start after streaks were removed. Ages
; are compared rather than raw ticks so the rollover cannot reorder them.
_LoggerRecomputeOldestStreak(Now) {
	global _LOGGER_REPEAT_STREAKS, _LOGGER_REPEAT_OLDEST
	Oldest := ""
	OldestAge := -1
	for _, Streak in _LOGGER_REPEAT_STREAKS {
		Age := _LoggerElapsedMs(Now, Streak.Start)
		if (Age > OldestAge) {
			OldestAge := Age
			Oldest := Streak.Start
		}
	}
	_LOGGER_REPEAT_OLDEST := Oldest
}

; Detaches the least recently used streak inside the caller's critical transaction.
; The caller publishes its replacement before emitting this victim's summary.
_LoggerEvictLeastRecentStreak(Now) {
	global _LOGGER_REPEAT_STREAKS, _LOGGER_REPEAT_OLDEST
	Victim := 0
	for _, Streak in _LOGGER_REPEAT_STREAKS {
		if (!IsObject(Victim) or Streak.Used < Victim.Used)
			Victim := Streak
	}
	_LOGGER_REPEAT_STREAKS.Delete(Victim.Key)
	if (Victim.Start == _LOGGER_REPEAT_OLDEST)
		_LoggerRecomputeOldestStreak(Now)
	return Victim
}

; Decides whether one line is a repeat to withhold, recording it when it is and
; opening a new streak when it is the first occurrence. Returns true when the
; line must not be emitted.
_LoggerWithholdRepeat(Level, Tag, Msg, Body, Stamp, Now) {
	global LOGGER_REPEAT_KEY_BY, LOGGER_REPEAT_CAPACITY, _LOGGER_REPEAT_STREAKS
	global _LOGGER_REPEAT_OLDEST, _LOGGER_REPEAT_SEQ, _LOGGER_REPEAT_USE
	if !LOGGER_REPEAT_KEY_BY.Has(Level)
		return false
	Text := (LOGGER_REPEAT_KEY_BY[Level] == "template") ? String(Msg) : Body
	Key := Level . Chr(31) . Tag . Chr(31) . Text
	Evicted := 0
	PreviousCritical := Critical("On")
	try {
		_LOGGER_REPEAT_USE += 1
		if _LOGGER_REPEAT_STREAKS.Has(Key) {
			Streak := _LOGGER_REPEAT_STREAKS[Key]
			Streak.Count += 1
			if (Streak.Count == 1)
				Streak.FirstStamp := Stamp
			Streak.LastStamp := Stamp
			Streak.LastBody := Body
			Streak.Used := _LOGGER_REPEAT_USE
			return true
		}
		if (_LOGGER_REPEAT_STREAKS.Count >= LOGGER_REPEAT_CAPACITY)
			Evicted := _LoggerEvictLeastRecentStreak(Now)
		_LOGGER_REPEAT_SEQ += 1
		_LOGGER_REPEAT_STREAKS[Key] := {Key: Key, Level: Level, Tag: Tag, Text: Text, Start: Now,
			Seq: _LOGGER_REPEAT_SEQ, Used: _LOGGER_REPEAT_USE, Count: 0,
			FirstStamp: "", LastStamp: "", LastBody: ""}
		if (_LOGGER_REPEAT_OLDEST == "")
			_LOGGER_REPEAT_OLDEST := Now
	} finally Critical(PreviousCritical)
	if IsObject(Evicted) and Evicted.Count > 0
		_LoggerEmitRepeatSummary(Evicted, Stamp)
	return false
}

; Emits the summary that closes one repeat streak, at the streak's own level and
; under its own tag, so a collapsed warning still reaches the errors-only file.
; Matches the shared
; core byte for byte; Chr(0x2191) keeps the up-arrow out of the source. An open
; dedup streak is closed first: its suppressed lines are the most recent ones.
_LoggerEmitRepeatSummary(Streak, Stamp) {
	global LOGGER_SEVERITY, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS, _LOGGER_TEST_SINK
	global _LOGGER_DEDUP_COUNT, _LOGGER_DEDUP_LEVEL
	if (_LOGGER_DEDUP_COUNT > 0) {
		_LoggerEmitDedupSummary(_LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT)
		_LOGGER_DEDUP_COUNT := 0
	}
	Times := (Streak.Count == 1) ? "time" : "times"
	Last := (Streak.LastBody !== Streak.Text) ? " (last: " . Streak.LastBody . ")" : ""
	Line := Stamp . " [" . Streak.Level . "] [" . Streak.Tag . "] " . Chr(0x2191) . ' "' . Streak.Text
		. '" repeated ' . Streak.Count . " more " . Times . " between " . Streak.FirstStamp
		. " and " . Streak.LastStamp . Last . "."
	_LoggerCountWritten(Streak.Level)
	_LoggerPushRing(Line)
	if _LOGGER_TEST_SINK != 0 {
		try _LOGGER_TEST_SINK(Line)
	}
	_LOGGER_PENDING.Push(Line)
	if LOGGER_SEVERITY[Streak.Level] >= LOGGER_SEVERITY["WARNING"] {
		_LOGGER_PENDING_ERRORS.Push(Line)
	}
	if LOGGER_SEVERITY[Streak.Level] >= LOGGER_SEVERITY["ERROR"] {
		_LoggerFlush(true)
	}
}




; ===================================
; ===== 3.2) Retention and ring =====
; ===================================

; Whether a dated archive is past retention: its date is older than Now minus
; MaxAgeDays, compared as calendar days whatever the time of day. The rule of
; the dated_retention cases of common/tests/corpus/logger/parity_vectors.json.
; @param FileDate {String} YYYYMMDD from the file name.
; @param Now {String} YYYYMMDDHH24MISS.
; @param MaxAgeDays {Integer} Retention window in whole days.
; @returns {Boolean}
_LoggerDatedLogExpired(FileDate, Now, MaxAgeDays) {
		return FileDate < SubStr(DateAdd(Now, -MaxAgeDays, "Days"), 1, 8)
}

; Removes the daily logs (unified and errors) in LogDir whose date is older
; than MaxAgeDays, the retired topical files and, whatever their date, the daily
; logs of an earlier app name (AppDirsRetiredLogPrefixes). Best-effort:
; a dated file that refuses deletion is left for the next sweep so a permission
; issue cannot break logger init.
_LoggerPurgeOldLogs(LogDir, MaxAgeDays) {
		if !DirExist(LogDir) {
				return
		}
		_LoggerDeleteRetiredTopicalLogs(LogDir)
		Now := A_Now
		; Supports both the unified daily log (<prefix>YYYY-MM-DD.log) and the
		; dedicated errors file (<errors prefix>YYYY-MM-DD.log); \Q..\E keeps the
		; generated names literal inside the pattern.
		Dated := "^(?:\Q" . AppDirsLogErrorsPrefix() . "\E|\Q" . AppDirsLogUnifiedPrefix()
				. "\E)(\d{4})-(\d{2})-(\d{2})\Q" . AppDirsLogExtension() . "\E$"
		; The daily logs of the application's former name (decision D9) go
		; whatever their date: nothing writes them any more, so the first sweep
		; after the rename removes them. A reparse point is never followed.
		Globs := [AppDirsLogUnifiedPrefix()]
		Retired := ""
		for Prefix in AppDirsRetiredLogPrefixes() {
				Globs.Push(Prefix)
				Retired .= (Retired == "" ? "" : "|") . "\Q" . Prefix . "\E"
		}
		RetiredDated := "^(?:" . Retired . ")\d{4}-\d{2}-\d{2}\Q" . AppDirsLogExtension() . "\E$"
		try {
				for Glob in Globs {
						loop files, LogDir . Glob . "*" . AppDirsLogExtension() {
								Doomed := RegExMatch(A_LoopFileName, RetiredDated) && !InStr(A_LoopFileAttrib, "L")
								if (!Doomed && RegExMatch(A_LoopFileName, Dated, &Match))
										Doomed := _LoggerDatedLogExpired(Match[1] . Match[2] . Match[3], Now, MaxAgeDays)
								if Doomed
										try FileDelete(A_LoopFileFullPath)
						}
				}
		}
}

; Deletes the topical sub-files the logger used to fan lines out to beside the
; daily log. Every line they held is also in the daily log (the fan-out only
; ever copied a line after queueing it for the daily file), and one daily log
; is now the only log (maintainer decision, 2026-11-25), so the first sweep
; after an update removes them and nothing writes them again. Only the exact
; generated names, and only a regular file directly in LogDir: a folder or a
; reparse point that happens to carry one of the names is left alone.
; @param LogDir {String} Logs folder with its trailing backslash.
; @param ExistsFn {Func} FileExist seam: the attribute string, "" when absent.
; @param DeleteFn {Func} FileDelete seam.
; @returns {Integer} How many retired files were deleted.
_LoggerDeleteRetiredTopicalLogs(LogDir, ExistsFn := FileExist, DeleteFn := FileDelete) {
		Deleted := 0
		for Name in AppDirsRetiredTopicalLogs() {
				Path := LogDir . Name
				Attributes := ExistsFn.Call(Path)
				if (Attributes == "")
						continue
				if (InStr(Attributes, "D") || InStr(Attributes, "L")) {
						LoggerWarn("Logger", "Retired topical log {1} is not a regular file — it is kept.", Name)
						continue
				}
				try {
						DeleteFn.Call(Path)
						Deleted += 1
				} catch as Err {
						LoggerWarn("Logger", "Retired topical log {1} could not be deleted ({2}) — the next sweep retries.",
								Name, Err.Message)
				}
		}
		if (Deleted > 0)
				LoggerInfo("Logger", "Deleted {1} retired topical log file(s): every line is in the daily log.", Deleted)
		return Deleted
}

; Append to the in-memory ring buffer with O(1) overwrite once full.
_LoggerPushRing(Line) {
		global LOGGER_RING_BUFFER, LOGGER_RING_BUFFER_SIZE, LOGGER_RING_CURSOR
		if LOGGER_RING_BUFFER.Length < LOGGER_RING_BUFFER_SIZE {
				LOGGER_RING_BUFFER.Push(Line)
				LOGGER_RING_CURSOR := LOGGER_RING_BUFFER.Length
				return
		}
		LOGGER_RING_CURSOR := Mod(LOGGER_RING_CURSOR, LOGGER_RING_BUFFER_SIZE) + 1
		LOGGER_RING_BUFFER[LOGGER_RING_CURSOR] := Line
}
