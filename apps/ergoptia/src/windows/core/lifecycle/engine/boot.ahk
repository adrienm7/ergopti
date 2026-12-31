; core/lifecycle/engine/boot.ahk

; ==============================================================================
; MODULE: Boot Initialization
; DESCRIPTION:
; The script-management boot block extracted verbatim from Ergoptia.ahk: the
; top-level global initialisation plus the early config/timings/hotstrings
; loading, the tray-icon setup and the config-directory bootstrap. It is pulled
; in by a single #Include at the exact point it used to occupy, so the
; auto-execute order is byte-identical to before the move.
;
; FEATURES & RATIONALE:
; 1. In-place include: AHK runs top-level statements in #Include order, so
;    relocating this block to its own file and #Include-ing it at the original
;    line preserves boot order exactly (same technique as settings/engine/preferences/feature_state.ahk).
; 2. Thin entry: keeps Ergoptia.ahk focused on the #Include manifest and the
;    high-level boot orchestration rather than the line-by-line init detail.
; 3. No directives/hotkeys: this block is pure top-level initialisation, so it
;    carries no #HotIf / #InputLevel scope that a move could perturb.
; ==============================================================================

; NOT TO MODIFY
global RemappedList := Map()
global LastSentCharacterKeyTime := Map() ; Tracks the time since a key was pressed
; Any entry older than this many milliseconds is definitionally useless to the
; time-activation check (no hotstring in the codebase uses a window close to
; this). Kept as a constant so pruning is deterministic and easy to tune.
global LAST_SENT_KEY_TIME_MAX_AGE_MS := 60000
; Pruning triggers when the map exceeds this size. ~150 covers ASCII + French
; accents + control-key sentinels ("LAlt", "BackSpace"…) with room to spare.
global LAST_SENT_KEY_TIME_PRUNE_AT := 150
; LastSentCharacters ring buffer lives in infra/hotstring_engine.ahk (_LSC_*).
; Accessed only via UpdateLastSentCharacter / GetLastSentCharacterAt.
; ``CapsWordEnabled`` and ``LayerEnabled`` are initialised at the very top of
; the script (before Bundle_Init) so #HotIf evaluation during early message
; pumping never sees them unset — do not re-declare them here.
global NumberOfRepetitions := 1 ; Same as Vim where 3w does the w action 3 times, we can do the same in the navigation layer
global ActivitySimulation := False
global OneShotShiftEnabled := False

; Read path overrides from paths.toml — same file format as Hammerspoon.
; Auto-generated with defaults if absent.
; In compiled mode the file lives in %LOCALAPPDATA%\<app folder>\ — a stable location
; that persists across updates. The bundle dir (LocalAppData\<app folder>\bundle\) is wiped
; and re-extracted on every version change, so storing paths.toml there caused
; ConfigDirPath overrides to be lost on every update, which triggered the
; onboarding wizard again even for existing users. A developer run
; (core/lifecycle/engine/dev_source.ahk) reads the same file, so it sees the user's configuration
; folder; a plain source run keeps using A_ScriptDir\_generated\paths.toml.
global _PathsFile := (_DriverStartupSmokeDir != "")
		? (_DriverStartupSmokeDir . "\paths.toml")
		: (DevSource_UsesInstalledPaths()
				? AppFoldersPathsFile()
				: (A_ScriptDir . "\_generated\paths.toml"))
; The OS-default logs folder, %LOCALAPPDATA%\<app folder>\logs\. Named before
; the transition recovery below: a refusal it writes to bootstrap.log lands
; here, which under the startup smoke keeps it inside the isolated tree.
global _DefaultLogsDir := (_DriverStartupSmokeDir != "")
		? (_DriverStartupSmokeDir . "\" . AppDirsWindowsLogsRelative() . "\")
		: LoggerDefaultLogsDir()
; The builds before the single folder name kept paths.toml in Roaming AppData
; and the configuration under %USERPROFILE%\.config, and every later build used
; a folder named after a former name; they move into the application
; root once, before anything reads paths.toml. Never under the startup smoke,
; which must not touch the real user folders.
; A refused move stops the boot with a localized message (fail fast, maintainer
; decision of 2026-12-16): starting would select the new, empty folders while
; the user's data sits in the old ones. The message is shown here, before
; i18n is initialised from the configuration, because the configuration may be
; one of the folders that did not move: it uses the Windows UI language.
; An App Cloner clone that could not follow its profile keeps working where it
; is; a warning names it and boot goes on.
global _LegacyFolderReport := ""
if (_DriverStartupSmokeDir == "") {
		_LegacyFolderReport := LegacyFolderMigrationRun(_PathsFile)
		LegacyFolderMigrationStopOnFailure(_LegacyFolderReport)
		LegacyFolderMigrationWarnClones(_LegacyFolderReport)
}
; A valid transition chooses one complete old/new image before the locator is
; read. Quarantine is visible and fatal: continuing would let a mixed image
; select the wrong config directory and later be persisted as coherent state.
ConfigTransitionRecoverAtBootOrThrow(_PathsFile)
ReloadHandover_KeepLocator(_PathsFile)
global _PathsOverrides := ReadPathsToml(_PathsFile)

; ConfigDirPath is the single relocatable folder that holds all personal files.
; Defaults to %LOCALAPPDATA%\<app folder>\config\ (core/fs/engine/app_folders.ahk); must end
; with a backslash.
global _DefaultConfigDir := (_DriverStartupSmokeDir != "")
		? (_DriverStartupSmokeDir . "\config\")
		: AppFoldersDefaultConfigDir()
global _ConfigDir := ConfigTransitionSelectBootConfigDir(
		_PathsOverrides, _DefaultConfigDir)
if !(_ConfigDir ~= "[/\\]$")
		_ConfigDir .= "\"
if !DirExist(_ConfigDir) {
		; Logged before LoggerInit on purpose: the logger queues pre-init lines and
		; flushes them once the log path is known, and a config directory that cannot
		; be created explains every later "cannot read/write" error.
		try FSEnsureDirectoryStrict(_ConfigDir)
		catch as _CfgDirErr
				LoggerError("Boot", "Configuration directory '{1}' could not be created: {2}.", _ConfigDir, _CfgDirErr.Message)
}

; LogsDirPath relocates the logs folder; empty means _DefaultLogsDir.
; LoggerLogsDir() reads _LogsDir, so every consumer (menu, gestures, health
; check, crash reports) follows it; lines logged before LoggerInit are queued
; and reach the resolved folder.
global _LogsDir := LoggerResolveLogsDir(
		_PathsOverrides.Get(AppDirsLogsOverrideKey(), ""), _DefaultLogsDir)

; A restore of the settings a power cut stopped is undone before any of them is read.
ConfigBackup_Recover(_ConfigDir)

; Before the first of these files is read.
ReloadHandover_KeepFiles(_ConfigDir, _LogsDir)

; Subfolder name for AHK-specific user files under _ConfigDir. Centralised so
; a future rename only requires changing this one constant.
global _AhkSubDir := "autohotkey\"

; All AHK driver configuration lives in a single unified TOML under the
; driver subfolder: features, script settings, shortcuts, gestures, and
; expert overrides ([script] / [features]) are sections of this one file.
global ConfigurationFile := _ConfigDir . _AhkSubDir . "config.toml"

; Load the cross-driver hotstring resolution defaults (global default delay /
; color / "personal" baseline) from common/hotstrings/data/catalogue/defaults.toml — the single
; source shared with Hammerspoon. Must precede HotstringsConfigInit and the tray
; menu build (initMenu reads GLOBAL_DEFAULT_DELAY). Fail-fast on a missing key.
HotstringsConfigLoadSharedDefaults()
; Load the shared timing registry, then reassign the logger retention, the
; keystats-walker and tap-hold timing constants from it
; (common/core/timing/data/constants.toml). AHK v2 runs
; static/global initializers before this auto-execute body, so these constants
; start at a sentinel and are sourced here — well before LoggerInit purges, the
; keystats hook or any tap-hold hotkey arms. Fail-fast on a missing key.
TimingsLoadShared()
ReloadTakeOver_Own(Bundle_ArmDeferredSweep)
ReloadTakeOver_Own(Bundle_ArmDeferredCheck)
LoggerLoadTimings()
HotPath_LoadTimings()
KeystatsWalkerLoadTimings()
TapHoldsLoadTimings()
; Native scalar EndChars takes a measured ~30 ms to build cold. Warm the pure
; static cache before configured tap-hold criteria become eligible.
_SIHO_ScalarEndKeys()
LLMApiLoadTimings()
if !LLM_Ollama_LoadDefaults()
	throw Error("Shared Ollama defaults are missing or invalid.")
; Initialise the hotstrings_config module so per-group delays and tooltip
; colors can be resolved from the TOML metadata + the shared user override
; file. The override file lives in the same shared config directory used by
; Hammerspoon, so edits made from either menu apply to both at next reload.
HotstringsConfigInit(_ConfigDir . "hotstrings_config.toml")
; Load the user's wrap-symbol state (disabled set + custom pairs).
; Must come before HotstringPrefixWatcherInit so _WS_ACTIVE_PAIRS is populated
; before the InputHook starts intercepting keystrokes.
WrapSymbols_Init(_ConfigDir)
; Apply the user's word-delimiter preference so HSE fires on the right chars.
; HotstringsGetWordDelimiters() returns the stored override or the canonical
; default — assigning it here replaces the compile-time constant in the engine.
HSE_WORD_TERMINATORS    := HotstringsGetWordDelimiters()
HSE_CONSUMED_DELIMITERS := HotstringsGetConsumedDelimiters()
; The prefix watcher's boundary set is DERIVED from HSE_WORD_TERMINATORS, so it
; must be recomputed after that assignment. Its own include-position initialiser
; only ever saw the compile-time constant; without this call the preview and the
; matcher anchor on different sets and previewed expansions silently never fire.
TooltipDequeueInit()

; _LogoDir: fully-normalized absolute path avoids any '..' traversal that
; TraySetIcon may refuse to resolve on some Windows configurations.
global _LogoDir := _ImgDir . "\logo"

; Tray icon paths are deliberately NOT part of ScriptInformation so that
; ReadScriptConfig() cannot override them from a user's [Script] section in
; ErgoptiPlus_Configuration.ini — historical configs still hold stale paths
; pointing at the old apps/ergoptia/src/windows/icons/ location and would
; otherwise silently break the tray icon after each project-level move
global IconPath := _LogoDir . "\logo_simple.ico"
global IconPathDisabled := _LogoDir . "\logo_simple_disabled.ico"

; Set the custom tray icon immediately so the default green AHK icon never
; appears — even briefly during the module loading phase that follows. A
; missing logo is logged and drawn as the warning sign, never left as the
; AutoHotkey icon (TRAY-05).
TrayApplyStateIcon(false, IconPath)

; The name and icon Windows shows for the application's notifications, before
; the first one (platform/system/app_identity.ahk). A failure is logged: the
; notification still shows, under the executable's name. An isolated profile
; leaves the user's registry alone, as it does the login shortcut.
if (_AppIdentityProcessError != "")
	LoggerError("Boot", "The application identity of this process was refused: {1}. Windows names its notifications after the executable.",
		_AppIdentityProcessError)
_DriverRegisterIdentity() {
	try {
		if AppIdentity_RegisterDriver(IconPath)
			LoggerInfo("Boot", "Application identity '{1}' registered with its name and icon.", AppIdentity_Id())
	} catch as _AppIdentityErr {
		LoggerError("Boot", "The application identity could not be registered: {1}. Windows names the notifications after the executable.",
			_AppIdentityErr.Message)
	}
}
if (_DriverStartupSmokeDir != "")
	LoggerInfo("Boot", "Isolated profile: the application identity is not registered.")
else
	ReloadTakeOver_Own(_DriverRegisterIdentity)

; Auto-create driver and shared subfolders under _ConfigDir on first launch.
; autohotkey/ holds driver-specific files; hotstrings/ holds the shared TOML
; files so a Mac+PC setup can keep both side by side without name collision.
try FSEnsureDirectoryStrict(_ConfigDir . _AhkSubDir)
catch as _SubDirErr
	LoggerError("Boot", "Configuration subfolder '{1}' could not be created: {2}.", _ConfigDir . _AhkSubDir, _SubDirErr.Message)
try FSEnsureDirectoryStrict(_ConfigDir . "hotstrings")
catch as _SubDirErr
	LoggerError("Boot", "Configuration subfolder '{1}' could not be created: {2}.", _ConfigDir . "hotstrings", _SubDirErr.Message)
; Bootstrap an empty personal_hotstrings.toml if it does not exist yet so the
; user always has a file to open rather than a confusing error.
_PersonalTomlBootstrap := _ConfigDir . "hotstrings\personal_hotstrings.toml"
if !FileExist(_PersonalTomlBootstrap) && !FSWrite(_PersonalTomlBootstrap, "")
		LoggerError("Boot", "Personal hotstrings file '{1}' could not be created.", _PersonalTomlBootstrap)
