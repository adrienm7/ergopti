; _generated/app_dirs.ahk
; AUTO-GENERATED from _shared/core/fs/data/paths/app_dirs.toml.
; DO NOT EDIT BY HAND — run `npm run codegen:app-dirs` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Application Folders and Log File Names (Windows)
; DESCRIPTION:
; The application folder name, the default logs folder and the log file-name
; prefixes. core/logger/engine/logger.ahk owns the one logs-folder resolver built on them;
; nothing else spells a prefix or a folder formula.
;
; Functions rather than global initialisers so include ORDER cannot matter:
; boot reads them before the logger include has run its own top level.
; ==============================================================================

; Folder named after the application on Windows (and macOS).
AppDirsFolderName() {
	return "Ergoptia"
}

; Protected managed Windows runtime folder inside the application root.
AppDirsWindowsManagedOllamaFolderName() {
	return "ollama"
}

; paths.toml key of the optional logs-folder override.
AppDirsLogsOverrideKey() {
	return "LogsDirPath"
}

; Subfolder of the logs folder receiving crash reports.
AppDirsCrashReportsDir() {
	return "crash_reports"
}

; Daily unified log: <prefix>yyyy-MM-dd<extension>.
AppDirsLogUnifiedPrefix() {
	return "Ergoptia_"
}

; Daily WARNING and ERROR mirror: <prefix>yyyy-MM-dd<extension>.
AppDirsLogErrorsPrefix() {
	return "Ergoptia_errors_"
}

; Extension of every log file.
AppDirsLogExtension() {
	return ".log"
}

; Pre-configuration log, always in the default logs folder.
AppDirsLogBootstrapName() {
	return "bootstrap.log"
}

; Exact names the retention sweep deletes: the retired topical sub-files.
AppDirsRetiredTopicalLogs() {
	return ["ErgoptiPlus_gestures.log", "ErgoptiPlus_ollama.log", "ErgoptiPlus_llm.log", "ErgoptiPlus_hotstrings.log", "ErgoptiPlus_keystats.log", "ErgoptiPlus_menu.log", "ErgoptiPlus_notify.log", "ErgoptiPlus_boot.log", "ErgoptiPlus_layout.log", "ErgoptiPlus_dispatch.log", "ErgoptiPlus_tray.log", "ErgoptiPlus_mlx.log", "ErgoptiPlus_karabiner.log"]
}

; Prefixes of an earlier app name: their dated logs go whatever their date.
AppDirsRetiredLogPrefixes() {
	return ["ErgoptiPlus_errors_", "ErgoptiPlus_"]
}

; Environment variable holding the default logs root.
AppDirsWindowsLogsBaseEnv() {
	return "LOCALAPPDATA"
}

; Default logs folder, relative to that root.
AppDirsWindowsLogsRelative() {
	return "Ergoptia\logs"
}

; Environment variable holding the application root.
AppDirsWindowsSupportBaseEnv() {
	return "LOCALAPPDATA"
}

; The application root, relative to that variable.
AppDirsWindowsSupportRelative() {
	return "Ergoptia"
}

; Environment variable holding the default configuration folder.
AppDirsWindowsConfigBaseEnv() {
	return "LOCALAPPDATA"
}

; Default configuration folder, relative to that variable.
AppDirsWindowsConfigRelative() {
	return "Ergoptia\config"
}

; The installed paths.toml, relative to the configuration variable.
AppDirsWindowsPathsFileRelative() {
	return "Ergoptia\paths.toml"
}

; Environment variable holding the cache folder.
AppDirsWindowsCacheBaseEnv() {
	return "LOCALAPPDATA"
}

; Cache folder, relative to that variable.
AppDirsWindowsCacheRelative() {
	return "Ergoptia\cache"
}

; Suffix of the copy the legacy folder migration keeps of a rewritten paths.toml.
AppDirsMigrationBackupSuffix() {
	return ".before-folder-migration"
}

; Folder of the root that receives an old entry whose destination is taken.
AppDirsMigrationBackupFolder() {
	return "before-folder-migration"
}

; Environment variable holding the Roaming <old name>\paths.toml of the first builds.
AppDirsMigrationWindowsLegacyPathsFileBaseEnv() {
	return "APPDATA"
}

; Environment variable holding the <parent>\<old folder> configuration of the first builds.
AppDirsMigrationWindowsLegacyConfigBaseEnv() {
	return "USERPROFILE"
}

; Folder of that variable holding the old configuration folders.
AppDirsMigrationWindowsLegacyConfigParent() {
	return ".config"
}

; Every former folder name, newest first (products.json app.former): each
; LocalApplicationData folder of that name merges into the root.
AppDirsMigrationFormerFolderNames() {
	return ["Ergopti", "ergopti", "ErgoptiPlus", "ergopti_plus"]
}

; Legacy managed Ollama folders, LocalApplicationData children moved in order
; into the managed runtime folder.
AppDirsMigrationWindowsLegacyOllamaFolders() {
	return ["ergopti_ollama", "Ergopti-ollama", "ergopti_plus_ollama", "ErgoptiPlus-ollama"]
}
