--- common/core/fs/_generated/app_dirs.lua
--- AUTO-GENERATED from common/core/fs/data/paths/app_dirs.toml.
--- DO NOT EDIT BY HAND — run `npm run codegen:app-dirs` to refresh.

--- ==============================================================================
--- DATA: Application Folders and Log File Names
--- DESCRIPTION:
--- The application folder name of each Lua driver, its root and purpose
--- folders, the log file-name prefixes and the old folder names the one-time
--- boot migration moves away from. Each driver has ONE logs-folder resolver
--- built on this table (macOS infra/logger.lua, Linux infra/logger_sink.lua);
--- nothing else spells a prefix or a folder formula. The folder name lives
--- under the OS table (`macos.folder_name`, `linux.folder_name`) because it
--- differs in case between the two Lua drivers.
--- ==============================================================================

return {
	override_key = "LogsDirPath",
	linux_storage_key = "paths.logs_dir",
	crash_reports_dir = "crash_reports",
	files = {
		unified_prefix = "Ergoptia_",
		errors_prefix = "Ergoptia_errors_",
		extension = ".log",
		bootstrap_log = "bootstrap.log",
		-- Exact names the retention sweep deletes: the retired topical sub-files.
		retired_topical_logs = { "ErgoptiPlus_gestures.log", "ErgoptiPlus_ollama.log", "ErgoptiPlus_llm.log", "ErgoptiPlus_hotstrings.log", "ErgoptiPlus_keystats.log", "ErgoptiPlus_menu.log", "ErgoptiPlus_notify.log", "ErgoptiPlus_boot.log", "ErgoptiPlus_layout.log", "ErgoptiPlus_dispatch.log", "ErgoptiPlus_tray.log", "ErgoptiPlus_mlx.log", "ErgoptiPlus_karabiner.log" },
		-- Prefixes of an earlier app name: their dated logs go whatever their date.
		retired_prefixes = { "ErgoptiPlus_errors_", "ErgoptiPlus_" },
	},
	macos = {
		folder_name = "Ergoptia",
		base_env = "HOME",
		relative = "Library/Logs/Ergoptia",
		support_relative = "Library/Application Support/Ergoptia",
		cache_relative = "Library/Caches/Ergoptia",
		launcher_log = "launcher.log",
		boot_journal = "boot_journal.log",
		fatal_report = "hammerspoon-fatal.txt",
		reload_breadcrumb = "reload_breadcrumb.txt",
	},
	linux = {
		folder_name = "ergoptia",
		base_env = "XDG_STATE_HOME",
		base_fallback = ".local/state",
		relative = "ergoptia/logs",
		config_env = "XDG_CONFIG_HOME",
		config_fallback = ".config",
		data_env = "XDG_DATA_HOME",
		data_fallback = ".local/share",
		cache_env = "XDG_CACHE_HOME",
		cache_fallback = ".cache",
		runtime_env = "XDG_RUNTIME_DIR",
	},
	config = {
		override_key = "ConfigDirPath",
		hotstrings_dir = "hotstrings",
		personal_hotstrings_file = "personal_hotstrings.toml",
		macos_base_env = "HOME",
		macos_relative = ".config/ergoptia",
		macos_paths_file = "Library/Application Support/Ergoptia/paths.toml",
	},
	owned_runtime = {
		macos_folder_name = "Ergoptia",
		macos_user_config_folder = "karabiner",
		macos_system_folder_name = "Ergoptia",
		macos_former_system_folder_names = { "Ergopti", "ErgoptiPlus" },
	},
	migration = {
		backup_suffix = ".before-folder-migration",
		backup_folder = "before-folder-migration",
		-- Every former folder name of each OS, newest first (products.json app.former).
		former_macos = { "Ergopti", "ergopti", "ErgoptiPlus", "ergopti_plus" },
		former_linux = { "ergopti", "ergopti_plus" },
		macos_config_moved_marker = "config-moved-to-dot-config.txt",
		macos_previous_config_entry = "config",
	},
}
