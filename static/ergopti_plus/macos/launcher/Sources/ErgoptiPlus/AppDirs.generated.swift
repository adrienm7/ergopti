// Sources/ErgoptiPlus/AppDirs.generated.swift
// AUTO-GENERATED from _shared/core/fs/data/paths/app_dirs.toml.
// DO NOT EDIT BY HAND -- run `npm run codegen:app-dirs` to refresh.

// ==============================================================================
// MODULE: Application Folders and Log File Names
// DESCRIPTION:
// The launcher writes launcher.log and the fatal report in the default logs
// folder, names the dated files the Lua runtime reads back, and restricts
// only a folder named after the application to its owner. Generating these
// keeps the native side from becoming a second source for any of them.
// ==============================================================================

/// Folder named after the application on macOS (and Windows).
let kAppFolderName = "Ergoptia"

/// Daily unified log: <prefix>yyyy-MM-dd<extension>.
let kLogUnifiedPrefix = "Ergoptia_"

/// Daily WARNING and ERROR mirror: <prefix>yyyy-MM-dd<extension>.
let kLogErrorsPrefix = "Ergoptia_errors_"

/// Extension of every log file.
let kLogFileExtension = ".log"

/// Exact names the retention sweep deletes: the retired topical sub-files.
let kRetiredTopicalLogNames: Set<String> = [
	"ErgoptiPlus_gestures.log",
	"ErgoptiPlus_ollama.log",
	"ErgoptiPlus_llm.log",
	"ErgoptiPlus_hotstrings.log",
	"ErgoptiPlus_keystats.log",
	"ErgoptiPlus_menu.log",
	"ErgoptiPlus_notify.log",
	"ErgoptiPlus_boot.log",
	"ErgoptiPlus_layout.log",
	"ErgoptiPlus_dispatch.log",
	"ErgoptiPlus_tray.log",
	"ErgoptiPlus_mlx.log",
	"ErgoptiPlus_karabiner.log",
]

/// Prefixes of an earlier app name: their dated logs go whatever their date.
let kRetiredLogPrefixes: [String] = [
	"ErgoptiPlus_errors_",
	"ErgoptiPlus_",
]

/// Default logs folder, relative to the home folder.
let kMacOSLogsHomeRelativePath = "Library/Logs/Ergoptia"

/// Launcher diagnostic log, always in the default logs folder.
let kLauncherLogFileName = "launcher.log"

/// Per-launch fatal report, beside launcher.log.
let kFatalReportFileName = "hammerspoon-fatal.txt"

/// The paths.toml that may move the configuration folder, relative to the home folder.
let kMacOSPathsFileHomeRelativePath = "Library/Application Support/Ergoptia/paths.toml"

/// The default configuration folder, relative to the home folder (the cask zap removes it).
let kMacOSConfigHomeRelativePath = ".config/ergoptia"

/// The application root (managed runtimes, locks, control), relative to the home folder.
let kMacOSSupportHomeRelativePath = "Library/Application Support/Ergoptia"

/// The cache folder, relative to the home folder.
let kMacOSCacheHomeRelativePath = "Library/Caches/Ergoptia"

/// Folder of the owned Karabiner runtime's per-user configuration home, the application's own name.
let kMacOSOwnedRuntimeFolderName = "Ergoptia"

/// Root-owned system folder of the owned Karabiner runtime (/Library/Application Support/<name>), the application's own name.
let kMacOSOwnedRuntimeSystemFolderName = "Ergoptia"

/// Folder name the runtimes before 16.3.0-ergopti.8 were compiled with, retired by the first install.
let kMacOSFormerOwnedRuntimeFolderName = "ErgoptiPlus"

/// Folder names the application used before (products.json app.former), newest first.
let kMacOSFormerAppFolderNames: [String] = ["Ergopti", "ergopti", "ErgoptiPlus", "ergopti_plus"]

/// System folders of the runtimes before the application-named one, retired by the first install.
let kMacOSFormerOwnedRuntimeSystemFolderNames = ["ErgoptiPlus", "Ergopti"]
