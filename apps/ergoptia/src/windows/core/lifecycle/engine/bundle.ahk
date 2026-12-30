; core/lifecycle/engine/bundle.ahk





; ===============================================
; ===============================================
; ======= 1/ Compiled Bundle Bootstrapper =======
; ===============================================
; ===============================================
;
; MODULE: Compiled Bundle Bootstrapper
; DESCRIPTION:
; In compiled mode (A_IsCompiled), the .exe ships an embedded zip that holds
; every runtime asset the driver reads from disk: hotstring TOMLs, locales,
; the menu manifest, tray icons, language flags, gestures shared TOML, the
; ``common`` driver tree (WebView HTML/CSS/JS, LLM defaults, DB schema) and
; the native DLLs that DllCall expects. The bootstrapper extracts this zip
; into %LOCALAPPDATA%\<app folder>\bundle-<version>\ on first launch, then exposes
; the resolved path via the global ``_BundleDir`` so the rest of the driver
; can read assets without caring whether it runs from source or from a
; compiled binary.
;
; FEATURES & RATIONALE:
; 1. Out-of-band install dir: extracting to LocalAppData (not next to the
;    .exe) means a downloaded Ergoptia.exe sitting in ~/Downloads or any
;    other folder does not pollute its host directory with ``static/`` and
;    ``vendor/`` siblings. Users keep their download folder clean.
; 2. Single ``bundle/`` directory: one extraction location regardless of
;    version. On version change a staged tree replaces it, and every
;    ``bundle.workspace-<pid>-<tick>`` sibling no running driver owns is swept,
;    so disk usage stays at about one bundle instead of growing with every
;    launch.
; 3. Build-aware skip: a marker under the bundle dir holds the version and
;    source commit; if both match the compiled build the extraction is skipped,
;    so the .exe boots without paying the ~250ms unzip cost on every launch.
; 4. No-op in dev mode: when A_IsCompiled is false, the module is a passive
;    no-op and ``_BundleDir`` is left empty — the dev workflow stays identical.
; ==============================================================================



; ===================================
; ===== 1.1) Constants & Globals ====
; ===================================

; Stamped at build time by {tools}/build_static_bundle.py (see CI workflow):
; the literal string "__BUNDLE_VERSION__" below is rewritten before Ahk2Exe
; runs so the compiled exe ships with a stable identifier. In dev mode the
; placeholder stays as-is and we treat it as ``dev`` to disable any skip.
; The three Ahk2Exe directives after it copy the same value into the exe's
; FileVersion and ProductVersion; an unstamped local build reads 0.0.0-dev. The
; needle spells the placeholder as _{2}...: the stamp step rewrites every
; literal copy of it in this file.
global BUNDLE_VERSION := "__BUNDLE_VERSION__"
;@Ahk2Exe-Let U_BundleVersion = %A_PriorLine~.*"(.*)".*~$1%
;@Ahk2Exe-Let U_BundleVersion = %U_BundleVersion~_{2}BUNDLE_VERSION_{2}~0.0.0-dev%
;@Ahk2Exe-SetVersion %U_BundleVersion%

; Commit the release was built from, stamped by the same CI step. The boot
; diagnostic snapshot reports it; a source checkout reads .git/HEAD instead.
global BUNDLE_COMMIT := "__BUNDLE_COMMIT__"

; Year, in Paris time, of that commit, stamped by the CI step « Stamp
; BUNDLE_BUILD_YEAR » ({tools.lib}/product/app-metadata.cjs build-year). The Ahk2Exe
; directive after it hands it to _generated/exe_version_info.ahk, where the
; exe's copyright notice ends at it; an unstamped build names the first year.
global BUNDLE_BUILD_YEAR := "__BUNDLE_BUILD_YEAR__"
;@Ahk2Exe-Let U_BundleBuildYear = %A_PriorLine~.*"(.*)".*~$1%

; GitHub release URL frozen at build time so the tray menu's first item can
; deep-link to *this exact release* without an extra API call. The release
; workflow rewrites the placeholder right after stamping BUNDLE_VERSION,
; mirroring the pattern above. Empty in dev — callers fall back to the
; channel's "latest" page resolved at runtime.
global BUNDLE_RELEASE_URL := "__BUNDLE_RELEASE_URL__"

; Asset name pattern for the self-updater download. Frozen at build time to
; keep the runtime decoupled from the release-workflow naming convention —
; if a future rename happens, only this placeholder needs to track it.
global BUNDLE_RELEASE_ASSET := Identifiers.App.EXE

; Update channel this exe was BUILT from: the release workflow rewrites the
; placeholder to the registry id of the channel it publishes
; (common/updater/data/channels.json). The updater follows it while
; config.toml [updater] channel names none, so a user who downloaded a
; pre-release build keeps receiving that channel; the About menu's channel
; rows switch it afterwards. A source run keeps the placeholder, which is no
; registry id, and follows the registry's unreleased-build channel instead.
global BUNDLE_CHANNEL := "__BUNDLE_CHANNEL__"

; Resolved at runtime by Bundle_Init() — empty string in dev mode (callers
; must fall back to A_ScriptDir-derived paths), versioned LocalAppData path
; in compiled mode. Exposed as a global so every module can read it.
global _BundleDir := ""

; Workspace roots of this process whose deletion was refused; the next sweep
; pass retries them. The boot pass result is kept for the deferred pass to log.
global _BundleRetryRoots := []
global _BundleBootSweep := ""

; CNG constants must be initialized before the first compiled asset check.
; Bootstrap errors use OutputDebug because the central logger is not ready yet.
#Include %A_LineFile%\..\..\..\..\_generated\identifiers.ahk
#Include ../../crypto/crypto.ahk
#Include ../../fs/adapters/file_system.ahk
#Include ../../process/adapters/lifecycle.ahk
#Include *i ../../../build/bundle_inventory.ahk
#Include bundle_receipt.ahk
#Include bundle_template.ahk



; ==========================================
; ===== 1.2) Internal helper functions =====
; ==========================================

; Resolves the current user's Local AppData directory. AutoHotkey v2 has no
; built-in variable for it (unlike the Roaming ``A_AppData``) — ``EnvGet``
; is the only OS-native accessor. A prior version of this file referenced a
; nonexistent ``A_LocalAppData`` built-in directly; AHK auto-declared it as an
; unassigned local and threw on every compiled launch, before Logger even
; existed to record why. Falls back to deriving the path from
; ``%USERPROFILE%`` for the rare case ``LOCALAPPDATA`` itself is stripped from
; the environment. Shared by every module that needs this path (bundle, updater
; staging, personal-shortcuts stub) so the fallback chain has one owner.
; @return {String} The Local AppData path, or "" if both lookups fail.
ResolveLocalAppDataDir() {
	Resolved := EnvGet("LOCALAPPDATA")
	if (Resolved != "")
		return Resolved
	UserProfile := EnvGet("USERPROFILE")
	if (UserProfile != "")
		return UserProfile . "\AppData\Local"
	return ""
}

; Returns the single extraction root inside the user's Local AppData directory.
; We use one fixed folder (no version suffix) so disk usage stays bounded — on
; version change the folder is wiped by Bundle_Init() before the new bundle is
; extracted.
; @return {String} The bundle root path, or "" if Local AppData cannot be resolved.
_Bundle_ResolveDir() {
	LocalAppData := ResolveLocalAppDataDir()
	if (LocalAppData == "")
		return ""
	return LocalAppData . "\" . AppDirsWindowsSupportRelative() . "\bundle"
}

; Reads the complete build marker; returns "" if the file is missing or
; empty. Failure is silent because a missing marker simply means "extract".
_Bundle_ReadMarker(BundleDir) {
	MarkerPath := BundleDir . "\.bundle-version"
	if !FileExist(MarkerPath)
		return ""
	Content := ""
	try Content := FileRead(MarkerPath, "UTF-8")
	return Trim(Content, " `t`r`n")
}

; Serialize the version and commit together: development builds commonly share
; one version while carrying different runtime assets.
; @return {String} Identity persisted only after extraction has verified.
_Bundle_BuildMarker() {
	return BUNDLE_VERSION . "`n" . BUNDLE_COMMIT
}

; Writes the marker file with the current build identity. Failure is logged
; via OutputDebug because the logger has not been initialised yet at the
; point Bundle_Init() runs.
_Bundle_WriteMarker(BundleDir) {
	MarkerPath := BundleDir . "\.bundle-version"
	; A refused unlink must not turn replacement into an append. The marker is
	; still private to staging; publish only a checked, flushed complete image.
	if !FSWriteDurable(MarkerPath, _Bundle_BuildMarker()) {
		OutputDebug("[bundle] WriteMarker failed: the complete build identity was not written.")
		return false
	}
	return true
}

; Whether one extracted file holds the bytes its inventory row names.
; @param Dir {String} The tree it belongs to.
; @param Row {Array} Its path, size and digest.
; @return {Boolean} False as well when it cannot be read.
_Bundle_AssetIsShipped(Dir, Row) {
	try Bytes := FSReadBytesStrict(Dir . "\" . StrReplace(Row[1], "/", "\"))
	catch
		return false
	return Bytes.Size == Row[2] and _CryptoSha256Cng(Bytes) == Row[3]
}

; The compiled inventory comes from the same selected bytes as the embedded ZIP.
; Additional runtime caches are allowed; every shipped asset remains immutable.
_Bundle_VerifyStaging(StagingDir, Inventory := unset) {
	if !DirExist(StagingDir)
		return false
	try {
		if !IsSet(Inventory) {
			if !IsSet(_Bundle_CompiledAssetInventory)
				return false
			Inventory := _Bundle_CompiledAssetInventory()
		}
		if !(Inventory is Array) or Inventory.Length == 0
			return false
		Seen := Map()
		for Row in Inventory {
			if !(Row is Array) or Row.Length != 3
				return false
			if !(Row[1] is String) or Row[1] == ""
					or RegExMatch(Row[1], "[\\:`r`n]|^/|(^|/)\.{1,2}(/|$)|//")
					or !(Row[2] is Integer) or Row[2] < 0
					or !(Row[3] is String) or !RegExMatch(Row[3], "^[0-9a-f]{64}$")
				return false
			Key := StrLower(Row[1])
			if Seen.Has(Key)
				return false
			Seen[Key] := true
			if !_Bundle_AssetIsShipped(StagingDir, Row)
				return false
		}
		return true
	} catch as Err {
		OutputDebug("[bundle] Asset verification failed: " . Err.Message)
		return false
	}
}

; Whether a build-time placeholder was replaced by the release stamp. The CI
; stamp step rewrites every literal copy of a placeholder in this file, so the
; needle is assembled at runtime: a literal comparison here became
; ``BUNDLE_VERSION == "<version>"`` in every release, refused the fast path on
; every launch and re-extracted the whole bundle each time.
; @param Value {String} The stamped global's value.
; @param Name {String} The placeholder name without its underscores.
; @return {Boolean} True when the value is a real stamp.
_Bundle_IsStamped(Value, Name) {
	return Value != "" and Value != "__" . Name . "__"
}

_Bundle_LiveTreeCanSkip(BundleDir, ExistingMarker, Inventory := unset) {
	; A placeholder cannot distinguish two local compiles. Extraction still
	; works, but only a stamped identity can justify reusing existing assets.
	if (!_Bundle_IsStamped(BUNDLE_VERSION, "BUNDLE_VERSION")
		or !_Bundle_IsStamped(BUNDLE_COMMIT, "BUNDLE_COMMIT")
		or ExistingMarker != _Bundle_BuildMarker())
		return false
	if !IsSet(Inventory) {
		if !IsSet(_Bundle_CompiledAssetInventory)
			return false
		Inventory := _Bundle_CompiledAssetInventory()
	}
	return _Bundle_Admit(BundleDir, Inventory)
}

; Atomically reserve a sibling on the bundle volume. Naming identifies an
; attempt; only successful native creation grants its cleanup authority.
_Bundle_AcquireWorkspace(BundleDir, Tick := unset, Pid := unset) {
	Tick := IsSet(Tick) ? Tick : A_TickCount
	Pid := IsSet(Pid) ? Pid : PLC_CurrentProcessIdStrict()
	Root := BundleDir . ".workspace-" . Pid . "-" . Tick
	FSCreateDirectoryExclusiveStrict(Root)
	Workspace := Map("root", Root, "owned", true, "staging", Root . "\staging",
		"rollback", Root . "\rollback", "zip", Root . "\archive.zip")
	try DirCreate(Workspace["staging"])
	catch as Err {
		try _Bundle_CleanupWorkspace(Workspace)
		catch as CleanupErr {
			throw Error("Bundle workspace setup failed: " . Err.Message
				. "; cleanup failed with ownership retained: " . CleanupErr.Message)
		}
		throw Err
	}
	return Workspace
}

; A failed commit retains the known-good tree until its native restoration has
; succeeded. A cleanup failure keeps authority live instead of reporting success.
_Bundle_CleanupWorkspace(Workspace, Committed := false) {
	if !(Workspace is Map) or !Workspace.Get("owned", false)
		throw Error("Bundle cleanup requires an acquired workspace.")
	if !Committed && DirExist(Workspace["rollback"])
		throw Error("Bundle recovery bytes must be restored before cleanup: " . Workspace["rollback"])
	DirDelete(Workspace["root"], true)
	Workspace["owned"] := false
}

; Restoration failures preserve the exact recovery tree and expose its path.
; The caller must not retire its workspace after this owner refuses restoration.
_Bundle_RestoreRollback(Workspace, BundleDir) {
	if !(Workspace is Map) or !Workspace.Get("owned", false)
		throw Error("Bundle restoration requires an acquired workspace.")
	if !DirExist(Workspace["rollback"])
		return
	try DirMove(Workspace["rollback"], BundleDir, 0)
	catch as Err {
		throw Error("Bundle restoration failed; recovery bytes retained at "
			. Workspace["rollback"], , Err.Message)
	}
}

; Retires a workspace without ever failing the boot. Its rollback can hold an
; image another process still maps (the previous driver's DLLs, a detached
; worker's), which refuses deletion long after the rename succeeded; the
; leftover is recorded and reclaimed by the stale-workspace sweep instead of
; escaping as an exception that left the whole tree behind on every launch.
; @param Workspace {Map} The acquired workspace.
; @param Committed {Boolean} True once the staged tree is the live bundle.
; @return {Boolean} True when the workspace no longer exists.
_Bundle_RetireWorkspace(Workspace, Committed := false) {
	global _BundleRetryRoots
	try {
		_Bundle_CleanupWorkspace(Workspace, Committed)
		return true
	} catch as Err {
		OutputDebug("[bundle] Workspace retirement deferred for " . Workspace["root"] . ": " . Err.Message)
		_BundleRetryRoots.Push(Workspace["root"])
		return false
	}
}

; Whether a workspace owner is a running driver. Only a live process running
; this executable (or the shipped driver image, under its current name or the
; ErgoptiPlus.exe name of releases up to 1.1.x) keeps its workspace: a dead PID
; or a reused PID now naming another program cannot finish its transaction.
; An owner whose image cannot be read is kept, since keeping a dead workspace
; costs one more boot while deleting a live one breaks its extraction.
; @param Pid {Integer} The PID encoded in the workspace name.
; @return {Boolean} True when the workspace may still be in use.
_Bundle_WorkspaceOwnerAlive(Pid) {
	if ProcessExist(Pid) != Pid
		return false
	try OwnerImage := ProcessGetName(Pid)
	catch
		return true
	try SelfImage := ProcessGetName(PLC_CurrentProcessIdStrict())
	catch
		SelfImage := ""
	return OwnerImage = Identifiers.App.EXE or OwnerImage = LEGACY_EXE_NAME
		or (SelfImage != "" and OwnerImage = SelfImage)
}

; Removes the ``<BundleDir>.workspace-<pid>-<tick>`` siblings no running driver
; owns, so disk usage stays at one bundle. Each workspace holds a complete
; bundle; before this sweep one leaked on almost every launch and the folder
; grew to tens of gigabytes. Best effort: a refusal is reported and retried on
; the next pass, and nothing here throws into the boot.
; @param BundleDir {String} The live bundle directory, never touched itself.
; @param CurrentPid {Integer} This process; its own workspaces are kept unless
;     listed in ``OwnRoots`` (retired ones whose deletion was refused).
; @param OwnRoots {Array} This process's retired workspace roots to retry.
; @return {Map} "removed" count, "kept" count and "failed" (Array of "path: reason").
_Bundle_SweepStaleWorkspaces(BundleDir, CurrentPid, OwnRoots := []) {
	Result := Map("removed", 0, "kept", 0, "failed", [])
	; Retired roots are matched by their workspace name, which carries the pid
	; and tick: Loop Files answers long names, and a caller under an 8.3
	; folder (a runner's RUNNER~1 temp folder) passed the short spelling.
	Retired := Map()
	for Root in OwnRoots
		Retired[StrLower(_Bundle_BaseName(Root))] := true
	; A Windows file name cannot hold the backslash that would end \Q early.
	Pattern := "i)^\Q" . _Bundle_BaseName(BundleDir) . "\E\.workspace-([1-9]\d{0,9})-\d+$"
	try {
		Loop Files BundleDir . ".workspace-*", "D" {
			if !RegExMatch(A_LoopFileName, Pattern, &Match)
				continue
			Pid := Integer(Match[1])
			Own := Retired.Has(StrLower(A_LoopFileName))
			if !Own and (Pid == CurrentPid or _Bundle_WorkspaceOwnerAlive(Pid)) {
				Result["kept"] += 1
				continue
			}
			; A linked workspace points outside this transaction's ownership.
			if InStr(A_LoopFileAttrib, "L") {
				Result["failed"].Push(A_LoopFileFullPath . ": reparse point left untouched")
				continue
			}
			try {
				DirDelete(A_LoopFileFullPath, true)
				Result["removed"] += 1
			} catch as Err
				Result["failed"].Push(A_LoopFileFullPath . ": " . Err.Message)
		}
	} catch as Err
		Result["failed"].Push(BundleDir . ".workspace-*: " . Err.Message)
	for Failure in Result["failed"]
		OutputDebug("[bundle] Stale workspace kept for a later pass: " . Failure)
	return Result
}

; @param Path {String} An absolute path without a trailing backslash.
; @return {String} Its last component.
_Bundle_BaseName(Path) {
	return SubStr(Path, InStr(Path, "\", , -1) + 1)
}

; Second sweep pass, once the driver has booted and its logger is writable:
; a previous driver's mapped images and WebView2 children have released the
; rollback by then. It also reports the boot pass, which ran before logging.
_Bundle_DeferredSweep() {
	global _BundleDir, _BundleRetryRoots, _BundleBootSweep
	Boot := _BundleBootSweep
	Retry := _Bundle_SweepStaleWorkspaces(_BundleDir, PLC_CurrentProcessIdStrict(), _BundleRetryRoots)
	_BundleRetryRoots := []
	for Failure in Retry["failed"]
		try LoggerWarn("Bundle", "Stale bundle workspace could not be removed; retried next boot: {1}.", Failure)
	try LoggerInfo("Bundle", "Stale bundle workspaces removed: {1} at boot, {2} after boot; {3} kept for a running owner.",
		Boot is Map ? Boot["removed"] : 0, Retry["removed"], Retry["kept"])
}

; Runs the boot pass and arms the deferred one. Called only once the live
; bundle is verified, so no recovery tree is needed any more.
_Bundle_SweepAtBoot(BundleDir) {
	global _BundleBootSweep, _BundleRetryRoots
	_BundleBootSweep := _Bundle_SweepStaleWorkspaces(BundleDir, PLC_CurrentProcessIdStrict(), _BundleRetryRoots)
	_BundleRetryRoots := []
}

/**
 * Arms the second sweep pass once the timing registry is loaded (the boot
 * pass runs inside Bundle_Init, before it). Nothing to arm when no boot sweep
 * ran, as in a detached worker that reads its bundle only.
 */
Bundle_ArmDeferredSweep() {
	global _BundleBootSweep
	if !(_BundleBootSweep is Map)
		return
	if !TimerArmOneShotMs(_Bundle_DeferredSweep, TimingsGet("ui", "bundle_deferred_sweep_ms"))
		try LoggerWarn("Bundle", "The second sweep of stale bundle workspaces could not be armed; it runs next boot.")
}

; The archive extractor is the bsdtar that Windows ships as System32\tar.exe
; since Windows 10 version 1803; it reads the deflated ZIP natively. A hidden
; ``powershell -ExecutionPolicy Bypass`` child on the very first launch is
; what antivirus sandboxes score as a dropper stage, and Expand-Archive took
; 8-19 s on hosted runners where tar takes about half a second. The absolute
; path keeps a planted tar.exe on PATH or in the working directory out.
; @return {String} Absolute path of the system archive extractor.
_Bundle_TarPath() {
	return A_WinDir . "\System32\tar.exe"
}

; Builds the tar command line that extracts ``ZipPath`` into ``DestDir``.
; Windows paths cannot contain a double quote, and a trailing backslash would
; escape the closing quote under the C runtime's argument rules, so both are
; refused instead of being quoted into a different argument vector.
; @param {String} ZipPath Absolute path of the archive to extract.
; @param {String} DestDir Existing directory that receives the entries.
; @return {String} Command line for RunWait.
_Bundle_BuildUnzipCommand(ZipPath, DestDir) {
	for Path in [ZipPath, DestDir] {
		if (Path == "" or InStr(Path, '"') or SubStr(Path, -1) == "\")
			throw ValueError("Bundle extraction path cannot be quoted: " . Path)
	}
	return '"' . _Bundle_TarPath() . '" -x -f "' . ZipPath . '" -C "' . DestDir . '"'
}

; Extracts ``ZipPath`` into ``DestDir`` synchronously, without a console.
; @return {Boolean} True only when the extractor exists and exits 0.
_Bundle_Unzip(ZipPath, DestDir) {
	if !FileExist(_Bundle_TarPath()) {
		OutputDebug("[bundle] Unzip refused: " . _Bundle_TarPath() . " is missing")
		return false
	}
	ExitCode := 1
	try {
		ExitCode := RunWait(_Bundle_BuildUnzipCommand(ZipPath, DestDir), , "Hide")
	} catch as Err {
		OutputDebug("[bundle] Unzip refused: " . Err.Message)
		return false
	}
	return ExitCode == 0
}



; ===================================
; ===== 1.3) Public entry point =====
; ===================================

; Replaces the live bundle with the archive at ``Workspace["zip"]``: unzip into
; staging, put back the keys shipped once, verify, preserve the live tree, commit, then retire the workspace.
; The live bundle remains intact until the archive and marker have both been
; verified. The workspace is retired on every outcome except a refused
; restoration, whose recovery bytes must survive; a refused retirement is left
; to the stale-workspace sweep and never fails the install.
; @param BundleDir {String} The live bundle directory.
; @param Workspace {Map} A workspace acquired for this install.
; @param Inventory {Array} Optional inventory; the compiled one by default.
; @param Keyless {Object} Optional files shipped without their keys; the compiled ones by default.
; @return {String} "" on success, otherwise the user-facing failure stage.
_Bundle_InstallArchive(BundleDir, Workspace, Inventory := unset, Keyless := unset) {
	StagingDir := Workspace["staging"]
	RollbackDir := Workspace["rollback"]
	TmpZip := Workspace["zip"]
	if !_Bundle_Unzip(TmpZip, StagingDir) {
		_Bundle_RetireWorkspace(Workspace)
		return _Bundle_TarPath()
			. " is missing or returned non-zero (Windows 10 version 1803 or later is required)."
	}
	; Only for the disk space: a virus scanner can still hold an archive just written,
	; and the workspace takes it away with the rest.
	try FileDelete(TmpZip)
	catch as Err
		OutputDebug("[bundle] The archive stays until the workspace goes: " . Err.Message)
	if !_Bundle_RestoreKeys(StagingDir, Keyless?) or !_Bundle_VerifyStaging(StagingDir, Inventory?) or !_Bundle_WriteMarker(StagingDir) {
		_Bundle_RetireWorkspace(Workspace)
		return "staging verification."
	}
	; Preserve the known-good runtime until the new tree has been fully staged.
	if DirExist(BundleDir) {
		try DirMove(BundleDir, RollbackDir, 0)
		catch as Err {
			_Bundle_RetireWorkspace(Workspace)
			return "could not preserve current bundle: " . Err.Message
		}
	}
	try DirMove(StagingDir, BundleDir, 0)
	catch as Err {
		_Bundle_RestoreRollback(Workspace, BundleDir)
		_Bundle_RetireWorkspace(Workspace)
		return "commit: " . Err.Message
	}
	_Bundle_RetireWorkspace(Workspace, true)
	return ""
}

; Ends a boot whose files could not be installed, and says so twice: a line in
; bootstrap.log, which outlives the dialog, then the dialog. The driver's own log is
; not open yet, nor are its privacy rules, so the line holds the stage and Windows'
; error number only: a detail may name the user's folder.
; @param Stage {String} "folder", "workspace", "archive" or "installation".
; @param Detail {String} What the user reads.
; @param Err {Error} The failure, for its number; 0 without one.
; @param Ports {Map} Test seams: "log" (Severity, Source, Text), "show" (Text), "exit" (Code).
_Bundle_Fail(Stage, Detail, Err := 0, Ports := 0) {
	if !(Ports is Map)
		Ports := Map("log", LoggerAppendBootstrapLine,
			; Fatal pre-boot errors precede i18n: its locale assets require this bundle.
			"show", (Text) => Ui_MsgBox(Text, "", "Icon!"), "exit", ExitApp)
	ErrorNumber := Err is OSError ? Err.Number : 0
	try Ports["log"].Call("ERROR", "Bundle",
		"The files of this build could not be installed (stage=" . Stage . ", error=" . ErrorNumber
			. "); terminating without registering any hook.")
	catch as LogErr
		OutputDebug("[bundle] The failure could not be logged: " . LogErr.Message)
	Ports["show"].Call("Bundle extraction failed (" . Stage . "): " . Detail)
	Ports["exit"].Call(1)
}

; Ensures the runtime assets are present and resolves ``_BundleDir``. Must be
; called before any code reads from ``_StaticDir`` or ``_VendorDir``. In dev
; mode it is a no-op and ``_BundleDir`` stays empty (callers must fall back
; to A_ScriptDir-derived paths).
;
; The extraction strategy is "skip if marker matches, otherwise stage + swap".
; A detached worker (keystats prefetch, UIA selection, bundled app) only reads
; the bundle its driver installed: it never extracts, because replacing the
; tree under a running driver moved the driver's mapped DLLs into a workspace
; that could then never be deleted. Disk usage therefore stays at one bundle.
; The entry point resolves _DriverIsDetachedWorker before this call; a
; worker reads it here, so the boot keeps its one Bundle_Init() boundary.
; @param IsCompiled {Boolean} Whether this build ships its files; what AutoHotkey says of it.
Bundle_Init(IsCompiled := A_IsCompiled) {
	global _DriverIsDetachedWorker
	; Dev mode: nothing to extract — the source tree is already laid out.
	if !IsCompiled
		return
	ReadOnly := IsSet(_DriverIsDetachedWorker) && _DriverIsDetachedWorker

	BundleDir := _Bundle_ResolveDir()
	if (BundleDir == "") {
		; Neither %LOCALAPPDATA% nor %USERPROFILE% resolved — the exe has no
		; usable extraction root, so it cannot serve any runtime asset.
		_Bundle_Fail("folder", "could not resolve the Local AppData directory.")
	}
	global _BundleDir := BundleDir

	Existing := _Bundle_ReadMarker(BundleDir)
	if ReadOnly {
		; The driver that spawned this worker verified the tree at its boot; a
		; worker of another build exits instead of swapping assets under it.
		if (Existing == _Bundle_BuildMarker())
			return
		OutputDebug("[bundle] Detached worker found another build's bundle — exiting without extraction.")
		ExitApp(0)
	}

	; Ensure the parent dir exists. The bundle dir itself is (re)created
	; below by either the skip branch or the stage-and-swap branch.
	ParentDir := SubStr(BundleDir, 1, InStr(BundleDir, "\", , -1) - 1)
	if !DirExist(ParentDir) {
		try DirCreate(ParentDir)
	}
	; A matching marker is metadata, not proof that the prior extraction is
	; complete. The live tree must be the one a complete verification accepted
	; (bundle_receipt.ahk) or pass one now, so a partial or externally damaged
	; bundle repairs itself on the next compiled boot.
	if _Bundle_LiveTreeCanSkip(BundleDir, Existing) {
		OutputDebug("[bundle] Marker matches '" . BUNDLE_VERSION . "' — skipping extraction.")
		ReloadTakeOver_Own(_Bundle_SweepAtBoot.Bind(BundleDir))
		return
	}
	if (Existing != "" and Existing == _Bundle_BuildMarker())
		OutputDebug("[bundle] Marker matches but the live tree failed verification — rebuilding.")

	; Extract into a sibling staging directory.
	try Workspace := _Bundle_AcquireWorkspace(BundleDir)
	catch as Err {
		_Bundle_Fail("workspace", Err.Message, Err)
	}
	TmpZip := Workspace["zip"]
	try {
		; Literal source path — Ahk2Exe scans this token at compile time to
		; decide what to embed. Do not factor into a variable.
		FileInstall("build\static_bundle.zip", TmpZip, 0)
	} catch as Err {
		; The archive is private; a refused write must not adopt existing bytes.
		_Bundle_RetireWorkspace(Workspace)
		_Bundle_Fail("archive", Err.Message, Err)
	}
	Failure := _Bundle_InstallArchive(BundleDir, Workspace)
	if (Failure != "")
		_Bundle_Fail("installation", Failure)
	OutputDebug("[bundle] Extracted bundle version '" . BUNDLE_VERSION . "' to " . BundleDir)
	_Bundle_WriteReceipt(BundleDir, _Bundle_CompiledAssetInventory())
	ReloadTakeOver_Own(_Bundle_SweepAtBoot.Bind(BundleDir))
}
