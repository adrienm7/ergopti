--- common/settings/engine/features/manifest_data.lua
--- AUTO-GENERATED from common/settings/data/features/manifest.toml.
--- DO NOT EDIT BY HAND — run `npm run build:manifest` to refresh.
---
--- The features manifest both Lua drivers load, written once. A driver does
--- not read this table: its _generated/features_manifest.lua asks
--- features.manifest for the projection that names it. The two drivers
--- shared two thirds of their former copies line for line, so only what
--- differs (a feature one driver lacks, a default or recommendation that
--- differs) is marked per driver, in `default_by` and `recommended_by`.
---
--- `features` lists every manifest feature in manifest order: the full row for
--- one a Lua driver has, the short row (no `id`) for one only Windows has.
--- `reason_key` is the reason a driver without the feature gives.

local M = {}

M.version = "2.0.0"

M.section_order = { "script", "hotstrings", "llm", "metrics", "shortcuts", "clipboard", "gestures", "layout", "category_enabled", "ui" }
M.scopes = { tap_holds = { action_parameters = { domains = { "tap_hold" }, restore = "remove" }, prefixes = { "tap_holds", "category_enabled.tap_holds" }, preset = "tap_hold", restore_exclude = {  }, clear_exclude = { "tap_holds.enabled", "category_enabled.tap_holds" } }, shortcuts = { includes = { "key_combinations" }, action_parameters = { domains = { "keyboard", "script", "tap_key" }, restore = "remove" }, prefixes = { "shortcuts", "clipboard", "mod_combos", "category_enabled.shortcuts", "category_enabled.key_combinations" }, restore_exclude = {  }, clear_exclude = { "clipboard" }, dynamic_defaults = { { prefix = "shortcuts.personal", depth = 1, default = false, recommended = false, type = "boolean" }, { prefix = "shortcuts.keyboard", depth = 1, default = "none", recommended = "none", type = "string" } } }, key_combinations = { action_parameters = { domains = { "combination" }, restore = "remove" }, prefixes = { "shortcuts.key_combination_taps", "shortcuts.key_combination_holds", "mod_combos", "category_enabled.key_combinations" }, restore_exclude = {  }, clear_exclude = { "mod_combos.enabled", "category_enabled.key_combinations" }, dynamic_defaults = { { prefix = "shortcuts.key_combination_taps", depth = 1, default = "none", recommended = "none", type = "string" }, { prefix = "shortcuts.key_combination_holds", depth = 1, default = "none", recommended = "none", type = "string" }, { prefix = "mod_combos.config", depth = 2, suffix = "combo", default = "none", recommended = "none", type = "string" } } }, gestures = { action_parameters = { domains = { "gesture" }, restore = "remove" }, prefixes = { "gestures" }, restore_exclude = {  }, clear_exclude = { "gestures.enabled" } }, keyboard_layout = { prefixes = { "layout", "category_enabled.layout", "script.alt_gr_is_kana_remap", "ui" }, restore_exclude = {  } }, hotstrings = { prefixes = { "hotstrings", "category_enabled.hotstrings", "category_enabled.autocorrection", "category_enabled.distances_reduction", "category_enabled.sfbs_reduction", "category_enabled.rolls", "category_enabled.magic_key" }, restore_exclude = { "hotstrings.preview_ai_enabled", "hotstrings.personal", "hotstrings.groups.personal", "hotstrings.modules.personal", "hotstrings.groups.custom", "hotstrings.modules.custom" }, dynamic_defaults = { { prefix = "category_enabled", depth = 1, default = false, recommended = true, type = "boolean" }, { prefix = "hotstrings.groups", depth = 1, default = false, recommended = true, type = "boolean" }, { prefix = "hotstrings.modules", depth = 2, default = false, recommended = true, recommended_from = "hotstrings", type = "boolean" }, { prefix = "hotstrings.personal", depth = 2, suffix = "enabled", default = false, recommended = false, type = "boolean" }, { prefix = "hotstrings.personal", depth = 2, suffix = "time_activation_seconds", default = 0, recommended = 0, type = "integer" } } }, llm = { prefixes = { "llm" }, restore_exclude = { "llm.enabled" }, dynamic_defaults = { { prefix = "llm.profiles.shortcuts", depth = 2, suffix = "mods", default = {  }, recommended = {  }, type = "array" }, { prefix = "llm.profiles.shortcuts", depth = 2, suffix = "key", default = "", recommended = "", type = "string" } } }, metrics = { prefixes = { "metrics" }, restore_exclude = { "metrics.enabled" } }, global = { includes = { "tap_holds", "shortcuts", "gestures", "keyboard_layout", "hotstrings", "llm", "metrics" }, prefixes = { "script" }, restore_exclude = {  } } }

M.sections = {
	["script"] = { description_key = "menu.script", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings"] = { description_key = "menu.hotstrings", platforms = { "ahk", "hs", "linux" }, subsections = { "autocorrection", "distances_reduction", "sfbs_reduction", "rolls", "magic_key", "french_distancesreduction", "french_autocorrection", "french_magickey", "english_autocorrection", "english_magickey", "dynamic", "personal" } },
	["hotstrings.autocorrection"] = { description_key = "menu.hotstrings.autocorrection", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings.distances_reduction"] = { description_key = "menu.hotstrings.distances_reduction", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings.sfbs_reduction"] = { description_key = "menu.hotstrings.sfbs_reduction", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings.rolls"] = { description_key = "menu.hotstrings.rolls", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings.magic_key"] = { description_key = "menu.hotstrings.magic_key", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings.french_distancesreduction"] = { description_key = "menu.hotstrings.distances_reduction", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings.french_autocorrection"] = { description_key = "menu.hotstrings.autocorrection", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings.french_magickey"] = { description_key = "menu.hotstrings.magic_key", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings.dynamic"] = { description_key = "menu.hotstrings.dynamic", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings.personal"] = { description_key = "menu.hotstrings.personal", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings.dictionary"] = { description_key = "menu.hotstrings.dictionary", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["hotstrings.typography"] = { description_key = "menu.hotstrings.typography", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["llm"] = { description_key = "menu.llm", platforms = { "ahk", "hs", "linux" }, subsections = { "display", "generation", "models", "profiles", "trigger", "navigation" } },
	["llm.display"] = { description_key = "menu.llm.display", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["llm.generation"] = { description_key = "menu.llm.generation", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["llm.models"] = { description_key = "menu.llm.models", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["llm.profiles"] = { description_key = "menu.llm.profiles", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["llm.trigger"] = { description_key = "menu.llm.trigger", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["llm.navigation"] = { description_key = "menu.llm.navigation", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["metrics"] = { description_key = "menu.metrics", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["shortcuts"] = { description_key = "menu.shortcuts", platforms = { "ahk", "hs", "linux" }, subsections = { "caps_word", "key_combination_taps", "keyboard", "personal", "script_control", "tap_keys", "wrap_symbols" } },
	["shortcuts.key_combination_taps"] = { description_key = "menu.shortcuts.key_combinations", platforms = { "ahk", "linux" }, subsections = {  } },
	["shortcuts.keyboard"] = { description_key = "menu.shortcuts.keyboard", platforms = { "ahk" }, subsections = {  } },
	["shortcuts.personal"] = { description_key = "menu.shortcuts.personal", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["shortcuts.script_control"] = { description_key = "menu.shortcuts.script_control", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["shortcuts.wrap_symbols"] = { description_key = "menu.shortcuts.wrap_symbols", platforms = { "hs", "linux" }, subsections = {  } },
	["shortcuts.tap_keys"] = { description_key = "menu.shortcuts.header_tap_keys", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["shortcuts.caps_word"] = { description_key = "menu.caps_word.auto_off", platforms = { "ahk", "hs", "linux" }, subsections = { "keys", "pointer" } },
	["shortcuts.caps_word.keys"] = { description_key = "menu.caps_word.keys_header", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["shortcuts.caps_word.pointer"] = { description_key = "menu.caps_word.pointer_header", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["shortcuts.sequences"] = { description_key = "menu.shortcuts.sequences", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["shortcuts.sequence_settings"] = { description_key = "menu.shortcuts.sequences", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["clipboard"] = { description_key = "clipboard_history.title", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["category_enabled"] = { description_key = "menu.category_enabled", platforms = { "ahk" }, subsections = {  } },
	["layout"] = { description_key = "menu.layout", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["network"] = { description_key = "menu.debug.proxy_override", platforms = { "ahk" }, subsections = {  } },
	["ui"] = { description_key = "menu.ui", platforms = { "hs" }, subsections = {  } },
	["mod_combos"] = { description_key = "menu.shortcuts.key_combinations", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["gestures"] = { description_key = "menu.gestures", platforms = { "ahk", "hs", "linux" }, subsections = { "modes", "sensitivities" } },
	["gestures.modes"] = { description_key = "menu.gestures.modes", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
	["gestures.sensitivities"] = { description_key = "menu.gestures.sensitivities", platforms = { "ahk", "hs", "linux" }, subsections = {  } },
}

M.features = {
	{
		path = "script.locale", id = "locale", section = "script", default = "", type = "string", description_key = "menu.script.locale", platforms = { "ahk", "hs", "linux" }, recommended = "", family = "setting",
	},
	{
		path = "script.log_level", id = "log_level", section = "script", default = "INFO", type = "enum", description_key = "menu.script.log_level", platforms = { "ahk", "hs", "linux" }, recommended = "INFO", family = "setting", enum_values = { "DEBUG", "TRACE", "DONE", "INFO", "START", "SUCCESS", "WARNING", "ERROR" },
	},
	{
		path = "script.show_error_dialog", id = "show_error_dialog", section = "script", default = true, type = "boolean", description_key = "menu.debug.show_error_dialog", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "script.reading_font", id = "reading_font", section = "script", default = "default", type = "enum", description_key = "menu.configuration.reading_font", platforms = { "ahk", "hs", "linux" }, recommended = "default", family = "setting", enum_values = { "default", "hyperlegible", "dyslexic" },
	},
	{
		path = "script.reading_spacing", id = "reading_spacing", section = "script", default = "default", type = "enum", description_key = "menu.configuration.reading_spacing", platforms = { "ahk", "hs", "linux" }, recommended = "default", family = "setting", enum_values = { "default", "wide" },
	},
	{
		path = "script.confirm_quit", id = "confirm_quit", section = "script", default = false, type = "boolean", description_key = "menu.configuration.confirm_quit", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "script.dock_icon_with_windows", id = "dock_icon_with_windows", section = "script", default = false, type = "boolean", description_key = "menu.configuration.dock_icon_with_windows", platforms = { "hs" }, recommended = false, family = "setting", reason_key = "platform_reason.dock_icon_is_macos",
	},
	{
		path = "script.alt_gr_is_kana_remap", section = "script", reason_key = "platform_reason.alt_gr_is_kana_remap", platforms = { "ahk" },
	},
	{
		path = "script.prepared_reload", section = "script", reason_key = "platform_reason.prepared_reload_is_windows", platforms = { "ahk" },
	},
	{
		path = "hotstrings.enabled", id = "enabled", section = "hotstrings", default = false, type = "boolean", description_key = "menu.hotstrings", platforms = { "hs" }, recommended = true, family = "feature", reason_key = "platform_reason.hotstrings_master_is_macos_engine",
	},
	{
		path = "hotstrings.dynamic.enabled", id = "enabled", section = "hotstrings.dynamic", default = false, type = "boolean", description_key = "menu.hotstrings", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "feature",
	},
	{
		path = "hotstrings.trigger_char", id = "trigger_char", section = "hotstrings", default = "★", type = "string", description_key = "menu.hotstrings.trigger_char", platforms = { "ahk", "hs", "linux" }, recommended = "★", family = "setting",
	},
	{
		path = "hotstrings.repeat_key_enabled", id = "repeat_key_enabled", section = "hotstrings", default = false, type = "boolean", description_key = "menu.hotstrings.repeat_key_enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "feature",
	},
	{
		path = "hotstrings.magic_key_space_enabled", id = "magic_key_space_enabled", section = "hotstrings", default = false, type = "boolean", description_key = "menu.hotstrings.magic_key_space_enabled", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "hotstrings.typed_sums", id = "typed_sums", section = "hotstrings", default = "offer", type = "enum", description_key = "menu.hotstrings.typed_sums", platforms = { "ahk", "hs", "linux" }, recommended = "offer", family = "setting", enum_values = { "offer", "write", "off" },
	},
	{
		path = "hotstrings.quick_units", id = "quick_units", section = "hotstrings", default = "offer", type = "enum", description_key = "menu.hotstrings.quick_units", platforms = { "ahk", "hs", "linux" }, recommended = "offer", family = "setting", enum_values = { "offer", "write", "off" },
	},
	{
		path = "hotstrings.quick_currencies", id = "quick_currencies", section = "hotstrings", default = "offer", type = "enum", description_key = "menu.hotstrings.quick_currencies", platforms = { "ahk", "hs", "linux" }, recommended = "offer", family = "setting", enum_values = { "offer", "write", "off" },
	},
	{
		path = "hotstrings.quick_rates_daily", id = "quick_rates_daily", section = "hotstrings", default = false, type = "boolean", description_key = "menu.hotstrings.quick_rates_daily", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "hotstrings.quick_times", id = "quick_times", section = "hotstrings", default = "offer", type = "enum", description_key = "menu.hotstrings.quick_times", platforms = { "ahk", "hs", "linux" }, recommended = "offer", family = "setting", enum_values = { "offer", "write", "off" },
	},
	{
		path = "hotstrings.quick_dates", id = "quick_dates", section = "hotstrings", default = "offer", type = "enum", description_key = "menu.hotstrings.quick_dates", platforms = { "ahk", "hs", "linux" }, recommended = "offer", family = "setting", enum_values = { "offer", "write", "off" },
	},
	{
		path = "hotstrings.quick_numbers", id = "quick_numbers", section = "hotstrings", default = "offer", type = "enum", description_key = "menu.hotstrings.quick_numbers", platforms = { "ahk", "hs", "linux" }, recommended = "offer", family = "setting", enum_values = { "offer", "write", "off" },
	},
	{
		path = "hotstrings.backspace_restore_enabled", id = "backspace_restore_enabled", section = "hotstrings", default = true, type = "boolean", description_key = "menu.hotstrings.backspace_restore_enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.backspace_restore_window_ms", id = "backspace_restore_window_ms", section = "hotstrings", default = 500, type = "number", description_key = "menu.hotstrings.backspace_restore_window", platforms = { "ahk", "hs", "linux" }, recommended = 500, family = "setting", preset_values = { 250, 500, 1000, 2000 },
	},
	{
		path = "hotstrings.idle_reset_seconds", id = "idle_reset_seconds", section = "hotstrings", default = 3, type = "number", description_key = "menu.hotstrings.idle_reset", platforms = { "ahk", "hs", "linux" }, recommended = 3, family = "setting", preset_values = { 0, 1, 2, 3, 5, 10 },
	},
	{
		path = "hotstrings.click_resets_word", id = "click_resets_word", section = "hotstrings", default = true, type = "boolean", description_key = "menu.hotstrings.click_resets_word", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.arrow_resets_word", id = "arrow_resets_word", section = "hotstrings", default = true, type = "boolean", description_key = "menu.hotstrings.arrow_resets_word", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.shortcut_resets_word", id = "shortcut_resets_word", section = "hotstrings", default = true, type = "boolean", description_key = "menu.hotstrings.shortcut_resets_word", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.tap_hold_resets_word", id = "tap_hold_resets_word", section = "hotstrings", default = true, type = "boolean", description_key = "menu.hotstrings.tap_hold_resets_word", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.cascade_max_arrows", id = "cascade_max_arrows", section = "hotstrings", default = 3, type = "number", description_key = "menu.hotstrings.cascade_max_arrows", platforms = { "ahk", "hs", "linux" }, recommended = 3, family = "setting", preset_values = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 10 },
	},
	{
		path = "hotstrings.reminder_mode", id = "reminder_mode", section = "hotstrings", default = "off", type = "enum", description_key = "menu.hotstrings.reminder_mode", platforms = { "ahk", "hs", "linux" }, recommended = "off", family = "setting", enum_values = { "off", "reminder", "strict" },
	},
	{
		path = "hotstrings.typed_languages", id = "typed_languages", section = "hotstrings", default = {  }, type = "array", description_key = "menu.hotstrings.typed_languages", platforms = { "ahk", "hs", "linux" }, recommended = { "en" }, family = "setting", enum_values = { "de", "en", "es", "fr", "it" },
	},
	{
		path = "hotstrings.typed_languages_apps", id = "typed_languages_apps", section = "hotstrings", default = {  }, type = "map", description_key = "menu.hotstrings.typed_languages_apps", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "hotstrings.disabled_entries", id = "disabled_entries", section = "hotstrings", default = {  }, type = "array", description_key = "menu.hotstrings.disabled_entries", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "hotstrings.disabled_apps", id = "disabled_apps", section = "hotstrings", default = {  }, type = "array", description_key = "menu.hotstrings.disabled_apps", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "hotstrings.personal_only_apps", id = "personal_only_apps", section = "hotstrings", default = {  }, type = "array", description_key = "menu.hotstrings.personal_only_apps", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "hotstrings.expansion_delay", id = "expansion_delay", section = "hotstrings", default = 0.75, type = "number", description_key = "menu.hotstrings.expansion_delay", platforms = { "ahk", "hs", "linux" }, recommended = 0.75, family = "setting",
	},
	{
		path = "hotstrings.preview_ai_enabled", id = "preview_ai_enabled", section = "hotstrings", default = true, type = "boolean", description_key = "menu.hotstrings.preview_ai_enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting", cleared = false,
	},
	{
		path = "hotstrings.preview_autocorrect_enabled", id = "preview_autocorrect_enabled", section = "hotstrings", default = true, type = "boolean", description_key = "menu.hotstrings.preview_autocorrect_enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting", cleared = false,
	},
	{
		path = "hotstrings.preview_colored_tooltips", id = "preview_colored_tooltips", section = "hotstrings", default = true, type = "boolean", description_key = "menu.hotstrings.preview_colored_tooltips", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting", cleared = false,
	},
	{
		path = "hotstrings.preview_category_glyphs", id = "preview_category_glyphs", section = "hotstrings", default = true, type = "boolean", description_key = "menu.hotstrings.preview_category_glyphs", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting", cleared = false,
	},
	{
		path = "hotstrings.preview_announcements", id = "preview_announcements", section = "hotstrings", default = true, type = "boolean", description_key = "menu.hotstrings.preview_announcements", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting", cleared = false,
	},
	{
		path = "hotstrings.preview_star_enabled", id = "preview_star_enabled", section = "hotstrings", default = true, type = "boolean", description_key = "menu.hotstrings.preview_star_enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting", cleared = false,
	},
	{
		path = "hotstrings.autocorrection.brands_consumer", id = "brands_consumer", section = "hotstrings.autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.brands_consumer", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.autocorrection.brands_dev", id = "brands_dev", section = "hotstrings.autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.brands_dev", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.autocorrection.brands_risky", id = "brands_risky", section = "hotstrings.autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.brands_risky", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.autocorrection.acronyms_tech", id = "acronyms_tech", section = "hotstrings.autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.acronyms_tech", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.autocorrection.acronyms_general", id = "acronyms_general", section = "hotstrings.autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.acronyms_general", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.autocorrection.media", id = "media", section = "hotstrings.autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.media", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.autocorrection.data_science", id = "data_science", section = "hotstrings.autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.data_science", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.autocorrection.typesetting", id = "typesetting", section = "hotstrings.autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.typesetting", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.distances_reduction.qu", id = "qu", section = "hotstrings.distances_reduction", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.distances_reduction.qu", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.distances_reduction.comma_j", id = "comma_j", section = "hotstrings.distances_reduction", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.distances_reduction.comma_j", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.distances_reduction.comma_far_letters", id = "comma_far_letters", section = "hotstrings.distances_reduction", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.distances_reduction.comma_far_letters", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.distances_reduction.dead_key_e_circumflex", id = "dead_key_e_circumflex", section = "hotstrings.distances_reduction", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.distances_reduction.dead_key_e_circumflex", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.distances_reduction.e_circumflex_e", id = "e_circumflex_e", section = "hotstrings.distances_reduction", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.distances_reduction.e_circumflex_e", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.distances_reduction.space_around_symbols", id = "space_around_symbols", section = "hotstrings.distances_reduction", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.distances_reduction.space_around_symbols", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.sfbs_reduction.comma", id = "comma", section = "hotstrings.sfbs_reduction", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.sfbs_reduction.comma", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.sfbs_reduction.e_circ", id = "e_circ", section = "hotstrings.sfbs_reduction", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.sfbs_reduction.e_circ", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.sfbs_reduction.e_grave", id = "e_grave", section = "hotstrings.sfbs_reduction", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.sfbs_reduction.e_grave", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.sfbs_reduction.bu", id = "bu", section = "hotstrings.sfbs_reduction", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.sfbs_reduction.bu", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.sfbs_reduction.i_e_acute", id = "i_e_acute", section = "hotstrings.sfbs_reduction", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.sfbs_reduction.i_e_acute", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.hc", id = "hc", section = "hotstrings.rolls", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.rolls.hc", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.rolls.sx", id = "sx", section = "hotstrings.rolls", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.rolls.sx", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.rolls.cx", id = "cx", section = "hotstrings.rolls", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.rolls.cx", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.rolls.ct", id = "ct", section = "hotstrings.rolls", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.rolls.ct", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.rolls.ez", id = "ez", section = "hotstrings.rolls", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.rolls.ez", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.rolls.assign", id = "assign", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.assign", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.assign_arrow_equal_left", id = "assign_arrow_equal_left", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.assign_arrow_equal_left", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.assign_arrow_equal_right", id = "assign_arrow_equal_right", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.assign_arrow_equal_right", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.assign_arrow_minus_left", id = "assign_arrow_minus_left", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.assign_arrow_minus_left", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.assign_arrow_minus_right", id = "assign_arrow_minus_right", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.assign_arrow_minus_right", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.bracket_quote", id = "bracket_quote", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.bracket_quote", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.chevron_equal", id = "chevron_equal", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.chevron_equal", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.close_chevron_tag", id = "close_chevron_tag", section = "hotstrings.rolls", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.rolls.close_chevron_tag", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.rolls.comment_close", id = "comment_close", section = "hotstrings.rolls", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.rolls.comment_close", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.rolls.comment_open", id = "comment_open", section = "hotstrings.rolls", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.rolls.comment_open", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.rolls.english_negation", id = "english_negation", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.english_negation", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.english_words", id = "english_words", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.english_words", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.equal_string", id = "equal_string", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.equal_string", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.hashtag_close_bracket", id = "hashtag_close_bracket", section = "hotstrings.rolls", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.rolls.hashtag_close_bracket", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.rolls.hashtag_open_bracket", id = "hashtag_open_bracket", section = "hotstrings.rolls", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.rolls.hashtag_open_bracket", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.rolls.hashtag_parenthesis", id = "hashtag_parenthesis", section = "hotstrings.rolls", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.rolls.hashtag_parenthesis", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.rolls.hashtag_quote", id = "hashtag_quote", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.hashtag_quote", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.left_arrow", id = "left_arrow", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.left_arrow", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.not_equal", id = "not_equal", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.not_equal", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.rolls.paren_quote", id = "paren_quote", section = "hotstrings.rolls", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.rolls.paren_quote", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.magic_key.repeat_corrections", id = "repeat_corrections", section = "hotstrings.magic_key", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.magic_key.repeat_corrections", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.magic_key.text_expansion_brands", id = "text_expansion_brands", section = "hotstrings.magic_key", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.magic_key.text_expansion_brands", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.magic_key.text_expansion_git", id = "text_expansion_git", section = "hotstrings.magic_key", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.magic_key.text_expansion_git", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.magic_key.text_expansion_symbols", id = "text_expansion_symbols", section = "hotstrings.magic_key", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.magic_key.text_expansion_symbols", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.magic_key.text_expansion_symbols_typst", id = "text_expansion_symbols_typst", section = "hotstrings.magic_key", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.magic_key.text_expansion_symbols_typst", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.magic_key.text_expansion_emoji_shortcodes", id = "text_expansion_emoji_shortcodes", section = "hotstrings.magic_key", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.magic_key.text_expansion_emoji_shortcodes", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.magic_key.text_expansion_superscripts", id = "text_expansion_superscripts", section = "hotstrings.magic_key", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.magic_key.text_expansion_superscripts", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.french_distancesreduction.suffixes_a", id = "suffixes_a", section = "hotstrings.french_distancesreduction", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.distances_reduction.suffixes_a", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.circumflex", id = "circumflex", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.circumflex", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.forgotten_accents", id = "forgotten_accents", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.forgotten_accents", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.forgotten_accents_shared", id = "forgotten_accents_shared", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.forgotten_accents_shared", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.diaeresis", id = "diaeresis", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.diaeresis", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.ligature_oe", id = "ligature_oe", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.ligature_oe", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.proper_names", id = "proper_names", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.proper_names", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.acronyms", id = "acronyms", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.acronyms", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.circumflex_ambiguous", id = "circumflex_ambiguous", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.circumflex_ambiguous", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.foreign_words", id = "foreign_words", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.foreign_words", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.elision", id = "elision", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.elision", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.typos", id = "typos", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.typos", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.symbol_spacing", id = "symbol_spacing", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.symbol_spacing", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.ou", id = "ou", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.ou", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.multiple_punctuation_marks", id = "multiple_punctuation_marks", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.multiple_punctuation_marks", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.suffixes_a_chaining", id = "suffixes_a_chaining", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.suffixes_a_chaining", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.inversion_hyphen", id = "inversion_hyphen", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.inversion_hyphen", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.imperative_hyphen", id = "imperative_hyphen", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.french_autocorrection.imperative_hyphen", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_autocorrection.minus_apostrophe", id = "minus_apostrophe", section = "hotstrings.french_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.autocorrection.minus_apostrophe", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.french_magickey.abbreviations_everyday", id = "abbreviations_everyday", section = "hotstrings.french_magickey", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.french_magickey.abbreviations_everyday", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.french_magickey.abbreviations_work", id = "abbreviations_work", section = "hotstrings.french_magickey", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.french_magickey.abbreviations_work", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.french_magickey.abbreviations_tech", id = "abbreviations_tech", section = "hotstrings.french_magickey", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.french_magickey.abbreviations_tech", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.french_magickey.polite_formulas", id = "polite_formulas", section = "hotstrings.french_magickey", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.french_magickey.polite_formulas", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.french_magickey.ordinals", id = "ordinals", section = "hotstrings.french_magickey", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.french_magickey.ordinals", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.french_magickey.places", id = "places", section = "hotstrings.french_magickey", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.french_magickey.places", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.french_magickey.text_expansion_emojis", id = "text_expansion_emojis", section = "hotstrings.french_magickey", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.magic_key.text_expansion_emojis", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.english_autocorrection.contractions", id = "contractions", section = "hotstrings.english_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.english_autocorrection.contractions", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.english_autocorrection.misspellings", id = "misspellings", section = "hotstrings.english_autocorrection", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.english_autocorrection.misspellings", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.english_magickey.abbreviations", id = "abbreviations", section = "hotstrings.english_magickey", default = { enabled = false, time_activation_seconds = 2 }, type = "feature", description_key = "menu.hotstrings.english_magickey.abbreviations", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 2 }, family = "feature",
	},
	{
		path = "hotstrings.dynamic.date", id = "date", section = "hotstrings.dynamic", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.dynamic.date", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.dynamic.date_fr", id = "date_fr", section = "hotstrings.dynamic", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.dynamic.date_fr", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.dynamic.date_long_fr", id = "date_long_fr", section = "hotstrings.dynamic", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.dynamic.date_long_fr", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true }, family = "feature",
	},
	{
		path = "hotstrings.dynamic.iban_prefixes", id = "iban_prefixes", section = "hotstrings.dynamic", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.dynamic.iban_prefixes", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false }, family = "feature",
	},
	{
		path = "hotstrings.dynamic.phone_prefixes", id = "phone_prefixes", section = "hotstrings.dynamic", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.dynamic.phone_prefixes", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false }, family = "feature",
	},
	{
		path = "hotstrings.dynamic.ssn_prefixes", id = "ssn_prefixes", section = "hotstrings.dynamic", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.dynamic.ssn_prefixes", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false }, family = "feature",
	},
	{
		path = "hotstrings.dynamic.user_code", id = "user_code", section = "hotstrings.dynamic", default = { enabled = false, time_activation_seconds = 0.5 }, type = "feature", description_key = "menu.hotstrings.user_code.title", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false, time_activation_seconds = 0.5 }, family = "feature",
	},
	{
		path = "hotstrings.dynamic.text_expansion_personal_information", id = "text_expansion_personal_information", section = "hotstrings.dynamic", default = { enabled = false }, type = "feature", description_key = "menu.hotstrings.dynamic.text_expansion_personal_information", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = false }, family = "feature",
	},
	{
		path = "hotstrings.personal.autocorrection", id = "autocorrection", section = "hotstrings.personal", default = { enabled = false, time_activation_seconds = 0.75 }, type = "feature", description_key = "menu.hotstrings.personal.autocorrection", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.75 }, family = "feature",
	},
	{
		path = "hotstrings.personal.code", id = "code", section = "hotstrings.personal", default = { enabled = false, time_activation_seconds = 0.75 }, type = "feature", description_key = "menu.hotstrings.personal.code", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.75 }, family = "feature",
	},
	{
		path = "hotstrings.personal.email_shortcuts", id = "email_shortcuts", section = "hotstrings.personal", default = { enabled = false, time_activation_seconds = 0.75 }, type = "feature", description_key = "menu.hotstrings.personal.email_shortcuts", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.75 }, family = "feature",
	},
	{
		path = "hotstrings.personal.professional_vocabulary", id = "professional_vocabulary", section = "hotstrings.personal", default = { enabled = false, time_activation_seconds = 0.75 }, type = "feature", description_key = "menu.hotstrings.personal.professional_vocabulary", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.75 }, family = "feature",
	},
	{
		path = "hotstrings.personal.test", id = "test", section = "hotstrings.personal", default = { enabled = false, time_activation_seconds = 0.75 }, type = "feature", description_key = "menu.hotstrings.personal.test", platforms = { "ahk", "hs", "linux" }, recommended = { enabled = true, time_activation_seconds = 0.75 }, family = "feature",
	},
	{
		path = "hotstrings.dictionary.correct", id = "correct", section = "hotstrings.dictionary", default = "auto", type = "enum", description_key = "menu.hotstrings.dictionary.correct", platforms = { "ahk", "hs", "linux" }, recommended = "auto", family = "setting", enum_values = { "auto", "offer", "off" },
	},
	{
		path = "hotstrings.dictionary.grammar", id = "grammar", section = "hotstrings.dictionary", default = true, type = "boolean", description_key = "menu.hotstrings.dictionary.grammar", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.dictionary.correct_send", id = "correct_send", section = "hotstrings.dictionary", default = true, type = "boolean", description_key = "menu.hotstrings.dictionary.correct_send", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.dictionary.words_bold", id = "words_bold", section = "hotstrings.dictionary", default = "normal", type = "enum", description_key = "menu.hotstrings.dictionary.words_bold", platforms = { "ahk", "hs", "linux" }, recommended = "normal", family = "setting", enum_values = { "quiet", "normal", "eager" },
	},
	{
		path = "hotstrings.dictionary.words_mild", id = "words_mild", section = "hotstrings.dictionary", default = false, type = "boolean", description_key = "menu.hotstrings.dictionary.words_mild", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "hotstrings.dictionary.completion", id = "completion", section = "hotstrings.dictionary", default = false, type = "boolean", description_key = "menu.hotstrings.dictionary.completion", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "feature",
	},
	{
		path = "hotstrings.dictionary.learn", id = "learn", section = "hotstrings.dictionary", default = true, type = "boolean", description_key = "menu.hotstrings.dictionary.learn", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.dictionary.learn_times", id = "learn_times", section = "hotstrings.dictionary", default = 2, type = "number", description_key = "menu.hotstrings.dictionary.learn_times", platforms = { "ahk", "hs", "linux" }, recommended = 2, family = "setting", preset_values = { 1, 2, 3, 5 },
	},
	{
		path = "hotstrings.dictionary.learn_next", id = "learn_next", section = "hotstrings.dictionary", default = true, type = "boolean", description_key = "menu.hotstrings.dictionary.learn_next", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.dictionary.languages", id = "languages", section = "hotstrings.dictionary", default = { "system" }, type = "array", description_key = "menu.hotstrings.dictionary.languages", platforms = { "ahk", "hs", "linux" }, recommended = { "system" }, family = "setting", enum_values = { "de", "en", "es", "fr", "it", "nl", "pt", "system" },
	},
	{
		path = "hotstrings.dictionary.disabled_apps", id = "disabled_apps", section = "hotstrings.dictionary", default = {  }, type = "array", description_key = "menu.hotstrings.dictionary.disabled_apps", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "hotstrings.typography.active", id = "active", section = "hotstrings.typography", default = false, type = "boolean", description_key = "menu.hotstrings.typography.active", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "feature",
	},
	{
		path = "hotstrings.typography.apostrophe", id = "apostrophe", section = "hotstrings.typography", default = true, type = "boolean", description_key = "menu.hotstrings.typography.apostrophe", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.typography.quotes", id = "quotes", section = "hotstrings.typography", default = true, type = "boolean", description_key = "menu.hotstrings.typography.quotes", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.typography.spaces", id = "spaces", section = "hotstrings.typography", default = true, type = "boolean", description_key = "menu.hotstrings.typography.spaces", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.typography.ellipsis", id = "ellipsis", section = "hotstrings.typography", default = true, type = "boolean", description_key = "menu.hotstrings.typography.ellipsis", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.typography.dashes", id = "dashes", section = "hotstrings.typography", default = true, type = "boolean", description_key = "menu.hotstrings.typography.dashes", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "hotstrings.typography.language", id = "language", section = "hotstrings.typography", default = "fr", type = "string", description_key = "menu.hotstrings.typography.language", platforms = { "ahk", "hs", "linux" }, recommended = "fr", family = "setting", enum_values = { "da", "de", "en", "es", "fr", "fr-CA", "it", "nl", "no", "pl", "pt", "sv", "tr", "cs", "ru", "uk", "he", "ar", "hi", "zh", "ja", "ko" },
	},
	{
		path = "llm.enabled", id = "enabled", section = "llm", default = false, type = "boolean", description_key = "menu.llm.enabled", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "feature",
	},
	{
		path = "llm.onboarding_seen", section = "llm", reason_key = "platform_reason.ai_menu_bookkeeping_is_windows", platforms = { "ahk" },
	},
	{
		path = "llm.app_profile_overrides", id = "app_profile_overrides", section = "llm", default = "", type = "string", description_key = "menu.llm.app_profile_overrides", platforms = { "ahk", "hs", "linux" }, recommended = "", family = "setting",
	},
	{
		path = "llm.user_profiles", id = "user_profiles", section = "llm", default = "", type = "string", description_key = "menu.llm.profiles", platforms = { "ahk", "hs", "linux" }, recommended = "", family = "setting",
	},
	{
		path = "llm.agent_system1", id = "agent_system1", section = "llm", default = "", type = "string", description_key = "menu.agent.system1_desc", platforms = { "ahk", "hs", "linux" }, recommended = "", family = "setting",
	},
	{
		path = "llm.agent_system2", id = "agent_system2", section = "llm", default = "", type = "string", description_key = "menu.agent.system2_desc", platforms = { "ahk", "hs", "linux" }, recommended = "", family = "setting",
	},
	{
		path = "llm.agent_mode", id = "agent_mode", section = "llm", default = "off", type = "enum", description_key = "menu.agent.mode_title", platforms = { "ahk", "hs", "linux" }, recommended = "off", family = "setting", enum_values = { "off", "action", "auto" },
	},
	{
		path = "llm.agent_disabled_apps", id = "agent_disabled_apps", section = "llm", default = {  }, type = "array", description_key = "menu.agent.disabled_apps", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "llm.display.pred_indent", id = "pred_indent", section = "llm.display", default = -3, type = "number", description_key = "menu.llm.display.pred_indent", platforms = { "ahk", "hs", "linux" }, recommended = -3, family = "setting", choice_values = { -7, -6, -5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5, 6, 7 },
	},
	{
		path = "llm.display.show_info_bar", id = "show_info_bar", section = "llm.display", default = true, type = "boolean", description_key = "menu.llm.display.show_info_bar", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "llm.display.streaming", id = "streaming", section = "llm.display", default = true, type = "boolean", description_key = "menu.llm.display.streaming", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "llm.display.streaming_multi", id = "streaming_multi", section = "llm.display", default = true, type = "boolean", description_key = "menu.llm.display.streaming_multi", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "llm.generation.context_length", id = "context_length", section = "llm.generation", default = 500, type = "number", description_key = "menu.llm.generation.context_length", platforms = { "ahk", "hs", "linux" }, recommended = 500, family = "setting",
	},
	{
		path = "llm.generation.min_words", id = "min_words", section = "llm.generation", default = 3, type = "number", description_key = "menu.llm.generation.min_words", platforms = { "ahk", "hs", "linux" }, recommended = 3, family = "setting",
	},
	{
		path = "llm.generation.max_words", id = "max_words", section = "llm.generation", default = 15, type = "number", description_key = "menu.llm.generation.max_words", platforms = { "ahk", "hs", "linux" }, recommended = 15, family = "setting",
	},
	{
		path = "llm.generation.temperature", id = "temperature", section = "llm.generation", default = 0.1, type = "number", description_key = "menu.llm.generation.temperature", platforms = { "ahk", "hs", "linux" }, recommended = 0.1, family = "setting",
	},
	{
		path = "llm.generation.auto_raise_temp", id = "auto_raise_temp", section = "llm.generation", default = true, type = "boolean", description_key = "menu.llm.generation.auto_raise_temp", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "llm.generation.reset_on_nav", id = "reset_on_nav", section = "llm.generation", default = true, type = "boolean", description_key = "menu.llm.generation.reset_on_nav", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "llm.generation.sequential_mode", id = "sequential_mode", section = "llm.generation", default = false, type = "boolean", description_key = "menu.llm.generation.sequential_mode", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "llm.models.user_models", id = "user_models", section = "llm.models", default = {  }, type = "array", description_key = "menu.llm.title", platforms = { "hs" }, recommended = {  }, family = "setting", reason_key = "platform_reason.llm_saved_user_models_are_macos",
	},
	{
		path = "llm.models.selected", id = "selected", section = "llm.models", default_by = { hs = "mlx", linux = "ollama" }, type = "string", description_key = "menu.llm.models.selected", platforms = { "ahk", "hs", "linux" }, recommended_by = { hs = "mlx", linux = "ollama" }, family = "setting",
	},
	{
		path = "llm.models.ollama", id = "ollama", section = "llm.models", default_by = { hs = "gemma-4-E2B-it", linux = "Qwen3.5-0.8B" }, type = "string", description_key = "menu.llm.models.ollama", platforms = { "ahk", "hs", "linux" }, recommended_by = { hs = "gemma-4-E2B-it", linux = "Qwen3.5-0.8B" }, family = "setting",
	},
	{
		path = "llm.models.mlx", id = "mlx", section = "llm.models", default = "Qwen3.5-2B", type = "string", description_key = "menu.llm.models.mlx", platforms = { "hs" }, recommended = "Qwen3.5-2B", family = "setting", reason_key = "platform_reason.llm_mlx_is_apple_silicon",
	},
	{
		path = "llm.profiles.active", id = "active", section = "llm.profiles", default = "basic", type = "string", description_key = "menu.llm.profiles.active", platforms = { "ahk", "hs", "linux" }, recommended = "basic", family = "setting",
	},
	{
		path = "llm.profiles.num_predictions", id = "num_predictions", section = "llm.profiles", default = 3, type = "number", description_key = "menu.llm.profiles.num_predictions", platforms = { "ahk", "hs", "linux" }, recommended = 3, family = "setting",
	},
	{
		path = "llm.profiles.auto_profile_for_model", id = "auto_profile_for_model", section = "llm.profiles", default = true, type = "boolean", description_key = "menu.llm.profiles.auto_profile_for_model", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "llm.trigger.disabled_apps", id = "disabled_apps", section = "llm.trigger", default = {  }, type = "array", description_key = "menu.llm.title", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "llm.trigger.debounce_ms", id = "debounce_ms", section = "llm.trigger", default = 500, type = "number", description_key = "menu.llm.trigger.debounce_ms", platforms = { "ahk", "hs", "linux" }, recommended = 500, family = "setting",
	},
	{
		path = "llm.trigger.min_request_interval_ms", id = "min_request_interval_ms", section = "llm.trigger", default = 300, type = "number", description_key = "menu.llm.trigger.min_request_interval_ms", platforms = { "ahk", "hs", "linux" }, recommended = 300, family = "setting",
	},
	{
		path = "llm.trigger.instant_on_word_end", id = "instant_on_word_end", section = "llm.trigger", default = true, type = "boolean", description_key = "menu.llm.trigger.instant_on_word_end", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "llm.trigger.after_hotstring", id = "after_hotstring", section = "llm.trigger", default = true, type = "boolean", description_key = "menu.llm.trigger.after_hotstring", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "llm.trigger.while_hotstring_tooltip", id = "while_hotstring_tooltip", section = "llm.trigger", default = "wait", type = "enum", description_key = "menu.llm.while_hotstring_tooltip", platforms = { "ahk", "hs", "linux" }, recommended = "wait", family = "setting", enum_values = { "wait", "both" },
	},
	{
		path = "llm.trigger.inline_autotype", id = "inline_autotype", section = "llm.trigger", default = false, type = "boolean", description_key = "menu.llm.trigger.inline_autotype", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "llm.trigger.secure_filter_enabled", id = "secure_filter_enabled", section = "llm.trigger", default = true, type = "boolean", description_key = "menu.llm.trigger.secure_filter_enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "llm.trigger.url_bar_filter_enabled", id = "url_bar_filter_enabled", section = "llm.trigger", default = false, type = "boolean", description_key = "menu.llm.trigger.url_bar_filter_enabled", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "llm.navigation.nav_modifiers", id = "nav_modifiers", section = "llm.navigation", default = {  }, type = "array", description_key = "menu.llm.nav_modifiers_prompt", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "llm.navigation.val_modifiers", id = "val_modifiers", section = "llm.navigation", default = {  }, type = "array", description_key = "menu.llm.navigation.val_modifiers", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "llm.navigation.arrow_nav_enabled", id = "arrow_nav_enabled", section = "llm.navigation", default = false, type = "boolean", description_key = "menu.llm.navigation.arrow_nav_enabled", platforms = { "hs" }, recommended = false, family = "setting", reason_key = "platform_reason.arrow_navigation_is_macos",
	},
	{
		path = "metrics.enabled", id = "enabled", section = "metrics", default = false, type = "boolean", description_key = "menu.metrics.enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "feature",
	},
	{
		path = "metrics.private_filter_enabled", id = "private_filter_enabled", section = "metrics", default = true, type = "boolean", description_key = "menu.metrics.private_filter_enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "metrics.secure_filter_enabled", id = "secure_filter_enabled", section = "metrics", default = true, type = "boolean", description_key = "menu.metrics.secure_filter_enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "metrics.system_auth_filter_enabled", id = "system_auth_filter_enabled", section = "metrics", default = true, type = "boolean", description_key = "menu.metrics.system_auth_filter_enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "metrics.never_clear", id = "never_clear", section = "metrics", default = false, type = "boolean", description_key = "menu.metrics.never_clear", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "metrics.disabled_apps", id = "disabled_apps", section = "metrics", default = {  }, type = "array", description_key = "menu.metrics.metrics_disabled_apps", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "metrics.wpm_widget_visible", id = "wpm_widget_visible", section = "metrics", default = false, type = "boolean", description_key = "menu.metrics.wpm_widget_visible", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "metrics.wpm_widget_colors", id = "wpm_widget_colors", section = "metrics", default = true, type = "boolean", description_key = "menu.metrics.wpm_widget_colors", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "metrics.wpm_widget_graph", id = "wpm_widget_graph", section = "metrics", default = true, type = "boolean", description_key = "menu.metrics.wpm_widget_graph", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "metrics.wpm_menubar_visible", id = "wpm_menubar_visible", section = "metrics", default = false, type = "boolean", description_key = "menu.metrics.show_wpm_menubar", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "metrics.wpm_menubar_colors", id = "wpm_menubar_colors", section = "metrics", default = true, type = "boolean", description_key = "menu.metrics.colors_by_source", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.enabled", id = "enabled", section = "shortcuts", default = false, type = "boolean", description_key = "menu.shortcuts.enabled", platforms = { "hs", "linux" }, recommended = true, family = "feature", reason_key = "platform_reason.category_master_is_a_gate_on_windows",
	},
	{
		path = "shortcuts.chatgpt_url", id = "chatgpt_url", section = "shortcuts", default = "https://chat.openai.com", type = "string", description_key = "menu.shortcuts.chatgpt_url", platforms = { "ahk", "hs", "linux" }, recommended = "https://chat.openai.com", family = "setting",
	},
	{
		path = "shortcuts.wrap_text_if_selected", id = "wrap_text_if_selected", section = "shortcuts", default = false, type = "boolean", description_key = "shortcuts.label_wrap_text", platforms = { "ahk", "linux" }, recommended = true, family = "feature", reason_key = "platform_reason.wrap_selection_is_a_shortcut_key_on_macos",
	},
	{
		path = "shortcuts.search.search_engine", section = "shortcuts.search", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver", platforms = { "ahk" },
	},
	{
		path = "shortcuts.search.search_engine_url_query", section = "shortcuts.search", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver", platforms = { "ahk" },
	},
	{
		path = "shortcuts.take_note.dated_notes", section = "shortcuts.take_note", reason_key = "platform_reason.take_note_settings_are_windows", platforms = { "ahk" },
	},
	{
		path = "shortcuts.take_note.destination_folder", section = "shortcuts.take_note", reason_key = "platform_reason.take_note_settings_are_windows", platforms = { "ahk" },
	},
	{
		path = "shortcuts.a_grave.letter", id = "letter", section = "shortcuts.a_grave", default = "", type = "string", description_key = "menu.shortcuts.a_grave", platforms = { "ahk", "linux" }, recommended = "", family = "feature", reason_key = "platform_reason.accented_shortcuts_need_a_layout_file_on_macos",
	},
	{
		path = "shortcuts.star.letter", id = "letter", section = "shortcuts.star", default = "", type = "string", description_key = "menu.shortcuts.star", platforms = { "ahk", "linux" }, recommended = "", family = "feature", reason_key = "platform_reason.accented_shortcuts_need_a_layout_file_on_macos",
	},
	{
		path = "shortcuts.e_acute.letter", id = "letter", section = "shortcuts.e_acute", default = "", type = "string", description_key = "menu.shortcuts.e_acute", platforms = { "ahk", "linux" }, recommended = "", family = "feature", reason_key = "platform_reason.accented_shortcuts_need_a_layout_file_on_macos",
	},
	{
		path = "shortcuts.e_circ.letter", id = "letter", section = "shortcuts.e_circ", default = "", type = "string", description_key = "menu.shortcuts.e_circ", platforms = { "ahk", "linux" }, recommended = "", family = "feature", reason_key = "platform_reason.accented_shortcuts_need_a_layout_file_on_macos",
	},
	{
		path = "shortcuts.e_grave.letter", id = "letter", section = "shortcuts.e_grave", default = "", type = "string", description_key = "menu.shortcuts.e_grave", platforms = { "ahk", "linux" }, recommended = "", family = "feature", reason_key = "platform_reason.accented_shortcuts_need_a_layout_file_on_macos",
	},
	{
		path = "shortcuts.key_combination_taps.alt_gr_then_left_alt", id = "alt_gr_then_left_alt", section = "shortcuts.key_combination_taps", default = "none", type = "action", description_key = "menu.shortcuts.key_combinations", platforms = { "ahk", "linux" }, recommended = "ctrl_backspace", family = "feature",
	},
	{
		path = "shortcuts.key_combination_taps.alt_gr_then_caps_lock", id = "alt_gr_then_caps_lock", section = "shortcuts.key_combination_taps", default = "none", type = "action", description_key = "menu.shortcuts.key_combinations", platforms = { "ahk", "linux" }, recommended = "ctrl_delete", family = "feature",
	},
	{
		path = "shortcuts.key_combination_taps.left_alt_then_caps_lock", id = "left_alt_then_caps_lock", section = "shortcuts.key_combination_taps", default = "none", type = "action", description_key = "menu.shortcuts.key_combinations", platforms = { "ahk", "linux" }, recommended = "caps_word", family = "feature",
	},
	{
		path = "mod_combos.simultaneous_threshold_ms", id = "simultaneous_threshold_ms", section = "mod_combos", default = 100, type = "number", description_key = "menu.tapholds.simultaneous_dialog_title", platforms = { "ahk", "hs", "linux" }, recommended = 100, family = "setting",
	},
	{
		path = "mod_combos.symmetric", id = "symmetric", section = "mod_combos", default = false, type = "boolean", description_key = "menu.tapholds.symmetric", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "shortcuts.script_control.chords_enabled", id = "chords_enabled", section = "shortcuts.script_control", default = true, type = "boolean", description_key = "menu.shortcuts.script_shortcuts_enable", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.script_control.script_altgr_backspace", id = "script_altgr_backspace", section = "shortcuts.script_control", default = "script_reload", type = "action", description_key = "menu.shortcuts.script_control.script_altgr_backspace", platforms = { "ahk", "hs", "linux" }, recommended = "script_reload", family = "feature", cleared = "none",
	},
	{
		path = "shortcuts.script_control.script_altgr_delete", id = "script_altgr_delete", section = "shortcuts.script_control", default = "open_personal_shortcuts", type = "action", description_key = "menu.shortcuts.script_control.script_altgr_delete", platforms = { "ahk", "hs", "linux" }, recommended = "open_personal_shortcuts", family = "feature", cleared = "none",
	},
	{
		path = "shortcuts.script_control.script_altgr_enter", id = "script_altgr_enter", section = "shortcuts.script_control", default = "script_pause_toggle", type = "action", description_key = "menu.shortcuts.script_control.script_altgr_enter", platforms = { "ahk", "hs", "linux" }, recommended = "script_pause_toggle", family = "feature", cleared = "none",
	},
	{
		path = "shortcuts.script_control.script_altgr_escape", id = "script_altgr_escape", section = "shortcuts.script_control", default = "script_quit", type = "action", description_key = "menu.shortcuts.script_control.script_altgr_escape", platforms = { "ahk", "hs", "linux" }, recommended = "script_quit", family = "feature", cleared = "none",
	},
	{
		path = "shortcuts.keyboard.meta_star", id = "meta_star", section = "shortcuts.keyboard", default = "open_hotstrings_editor", type = "action", description_key = "menu.shortcuts.keyboard.meta_star", platforms = { "ahk", "linux" }, recommended = "open_hotstrings_editor", family = "feature", cleared = "none", reason_key = "platform_reason.star_slot_is_ctrl_on_macos",
	},
	{
		path = "shortcuts.keyboard.secondary_star", id = "secondary_star", section = "shortcuts.keyboard", default = "open_hotstrings_editor", type = "action", description_key = "menu.shortcuts.keyboard.secondary_star", platforms = { "hs" }, recommended = "open_hotstrings_editor", family = "feature", cleared = "none", reason_key = "platform_reason.star_slot_is_ctrl_on_macos",
	},
	{
		path = "shortcuts.keyboard.primary_b", id = "primary_b", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_b", platforms = { "ahk", "linux" }, recommended = "surround_parens", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.primary_o", id = "primary_o", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_o", platforms = { "ahk", "linux" }, recommended = "ocr_screenshot", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.meta_a", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_d", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_g", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_h", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_m", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_n", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_o", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_s", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_sc029", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_t", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_u", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_w", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_x", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_capslock", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.meta_quote", section = "shortcuts.keyboard", platforms = { "ahk" },
	},
	{
		path = "shortcuts.keyboard.secondary_space", id = "secondary_space", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "menu.shortcuts.keyboard.hs_ctrl_space", platforms = { "hs" }, recommended = "none", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_a", id = "secondary_a", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_a", platforms = { "hs" }, recommended = "select_line", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_d", id = "secondary_d", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_d", platforms = { "hs" }, recommended = "open_downloads", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_e", id = "secondary_e", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_e", platforms = { "hs" }, recommended = "open_file_manager", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_g", id = "secondary_g", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_g", platforms = { "hs" }, recommended = "open_chatgpt", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_h", id = "secondary_h", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_h", platforms = { "hs" }, recommended = "screenshot_region_clipboard", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_i", id = "secondary_i", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_i", platforms = { "hs" }, recommended = "open_system_settings", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_m", id = "secondary_m", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_m", platforms = { "hs" }, recommended = "activity_simulation", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_b", id = "secondary_b", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_b", platforms = { "hs" }, recommended = "surround_parens", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_o", id = "secondary_o", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_o", platforms = { "hs" }, recommended = "ocr_screenshot", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_p", id = "secondary_p", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_p", platforms = { "hs" }, recommended = "display_mirror_toggle", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_s", id = "secondary_s", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_s", platforms = { "hs" }, recommended = "copy_selected_path", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_t", id = "secondary_t", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_t", platforms = { "hs" }, recommended = "teleport_mouse", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_u", id = "secondary_u", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_u", platforms = { "hs" }, recommended = "uppercase_selection", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_w", id = "secondary_w", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_w", platforms = { "hs" }, recommended = "titlecase_selection", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_x", id = "secondary_x", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_x", platforms = { "hs" }, recommended = "pick_color", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_capslock", id = "secondary_capslock", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_capslock", platforms = { "hs" }, recommended = "toggle_capslock", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_l", id = "secondary_l", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_l", platforms = { "hs" }, recommended = "lock_screen", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_period", id = "secondary_period", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_period", platforms = { "hs" }, recommended = "open_emoji_picker", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.secondary_quote", id = "secondary_quote", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_quote", platforms = { "hs" }, recommended = "spotlight_mouse", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.primary_shift_v", id = "primary_shift_v", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_cmd_shift_v", platforms = { "ahk", "hs" }, recommended = "paste_plain", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.primary_g", id = "primary_g", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "shortcuts.label_ctrl_g", platforms = { "linux" }, recommended = "open_chatgpt", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.meta_space", id = "meta_space", section = "shortcuts.keyboard", default = "none", type = "action", description_key = "menu.shortcuts.keyboard.super_space", platforms = { "ahk", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.meta_period", id = "meta_period", section = "shortcuts.keyboard", default = "emoji_picker", type = "action", description_key = "shortcuts.label_ctrl_period", platforms = { "ahk", "linux" }, recommended = "emoji_picker", family = "feature", cleared = "none", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.keyboard.primary_secondary_space", id = "primary_secondary_space", section = "shortcuts.keyboard", default = "emoji_picker", type = "action", description_key = "shortcuts.label_ctrl_period", platforms = { "hs" }, recommended = "emoji_picker", family = "feature", cleared = "none", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "shortcuts.sequences.release-left_ctrl-left_shift", id = "release-left_ctrl-left_shift", section = "shortcuts.sequences", default = "hotstring_palette", type = "action", description_key = "menu.shortcuts.sequences.release_ctrl_shift", platforms = { "ahk", "hs", "linux" }, recommended = "hotstring_palette", family = "feature", cleared = "none",
	},
	{
		path = "shortcuts.sequence_settings.double_tap_window_ms", id = "double_tap_window_ms", section = "shortcuts.sequence_settings", default = 300, type = "number", description_key = "menu.shortcuts.sequences.double_tap_window", platforms = { "ahk", "hs", "linux" }, recommended = 300, family = "setting", preset_values = { 200, 300, 400, 500 },
	},
	{
		path = "shortcuts.sequence_settings.next_key_timeout_ms", id = "next_key_timeout_ms", section = "shortcuts.sequence_settings", default = 1500, type = "number", description_key = "menu.shortcuts.sequences.step_timeout", platforms = { "ahk", "hs", "linux" }, recommended = 1500, family = "setting", preset_values = { 1000, 1500, 2000, 3000, 5000 },
	},
	{
		path = "shortcuts.sequence_settings.leader", id = "leader", section = "shortcuts.sequence_settings", default = "", type = "string", description_key = "menu.shortcuts.sequences.leader", platforms = { "ahk", "hs", "linux" }, recommended = "", family = "setting",
	},
	{
		path = "shortcuts.sequence_settings.unknown_continuation", id = "unknown_continuation", section = "shortcuts.sequence_settings", default = "pass", type = "enum", description_key = "menu.shortcuts.sequences.unknown_continuation", platforms = { "ahk", "hs", "linux" }, recommended = "pass", family = "setting", enum_values = { "pass", "report" },
	},
	{
		path = "shortcuts.sequence_settings.show_hints", id = "show_hints", section = "shortcuts.sequence_settings", default = true, type = "boolean", description_key = "menu.shortcuts.sequences.show_hints", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.sequence_settings.hint_delay_ms", id = "hint_delay_ms", section = "shortcuts.sequence_settings", default = 400, type = "number", description_key = "menu.shortcuts.sequences.hint_delay", platforms = { "ahk", "hs", "linux" }, recommended = 400, family = "setting", preset_values = { 0, 200, 400, 800 },
	},
	{
		path = "shortcuts.tap_keys.number_row_left", id = "number_row_left", section = "shortcuts.tap_keys", default = "none", type = "action", description_key = "menu.shortcuts.tap_keys.number_row_left", platforms = { "ahk", "hs", "linux" }, recommended = "screenshot_fullscreen_save", family = "feature",
	},
	{
		path = "shortcuts.tap_keys.number_row_right_1", id = "number_row_right_1", section = "shortcuts.tap_keys", default = "none", type = "action", description_key = "menu.shortcuts.tap_keys.number_row_right_1", platforms = { "ahk", "hs", "linux" }, recommended = "none", family = "feature",
	},
	{
		path = "shortcuts.tap_keys.number_row_right_2", id = "number_row_right_2", section = "shortcuts.tap_keys", default = "none", type = "action", description_key = "menu.shortcuts.tap_keys.number_row_right_2", platforms = { "ahk", "hs", "linux" }, recommended = "none", family = "feature",
	},
	{
		path = "shortcuts.caps_word.idle_timeout_seconds", id = "idle_timeout_seconds", section = "shortcuts.caps_word", default = 10, type = "number", description_key = "menu.caps_word.idle_timeout", platforms = { "ahk", "hs", "linux" }, recommended = 10, family = "setting", preset_values = { 0, 1, 3, 5, 10, 30, 60 },
	},
	{
		path = "shortcuts.caps_word.terminators", id = "terminators", section = "shortcuts.caps_word", default = { "space", "nbsp", "nnbsp", "tab", "enter", "comma", "semicolon", "period" }, type = "array", description_key = "menu.caps_word.terminators_header", platforms = { "ahk", "hs", "linux" }, recommended = { "space", "nbsp", "nnbsp", "tab", "enter", "comma", "semicolon", "period" }, family = "setting",
	},
	{
		path = "shortcuts.caps_word.keys.navigation", id = "navigation", section = "shortcuts.caps_word.keys", default = true, type = "boolean", description_key = "menu.caps_word.keys.navigation", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.caps_word.keys.shortcut", id = "shortcut", section = "shortcuts.caps_word.keys", default = true, type = "boolean", description_key = "menu.caps_word.keys.shortcut", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.caps_word.keys.tap_action", id = "tap_action", section = "shortcuts.caps_word.keys", default = true, type = "boolean", description_key = "menu.caps_word.keys.tap_action", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.caps_word.keys.other_key", id = "other_key", section = "shortcuts.caps_word.keys", default = true, type = "boolean", description_key = "menu.caps_word.keys.other_key", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.caps_word.keys.deletion", id = "deletion", section = "shortcuts.caps_word.keys", default = false, type = "boolean", description_key = "menu.caps_word.keys.deletion", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "shortcuts.caps_word.pointer.gesture", id = "gesture", section = "shortcuts.caps_word.pointer", default = true, type = "boolean", description_key = "menu.caps_word.pointer.gesture", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.caps_word.pointer.pointer_motion", id = "pointer_motion", section = "shortcuts.caps_word.pointer", default = true, type = "boolean", description_key = "menu.caps_word.pointer.pointer_motion", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.caps_word.pointer.left_click", id = "left_click", section = "shortcuts.caps_word.pointer", default = true, type = "boolean", description_key = "menu.caps_word.pointer.left_click", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.caps_word.pointer.right_click", id = "right_click", section = "shortcuts.caps_word.pointer", default = true, type = "boolean", description_key = "menu.caps_word.pointer.right_click", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.caps_word.pointer.middle_click", id = "middle_click", section = "shortcuts.caps_word.pointer", default = true, type = "boolean", description_key = "menu.caps_word.pointer.middle_click", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "shortcuts.caps_word.pointer.other_buttons", id = "other_buttons", section = "shortcuts.caps_word.pointer", default = true, type = "boolean", description_key = "menu.caps_word.pointer.other_buttons", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "gestures.enabled", id = "enabled", section = "gestures", default = false, type = "boolean", description_key = "menu.gestures.enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "feature",
	},
	{
		path = "gestures.swipe_3_down", id = "swipe_3_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_3_down", platforms = { "ahk", "hs", "linux" }, recommended_by = { hs = "tab_close", linux = "none" }, family = "feature",
	},
	{
		path = "gestures.swipe_3_left", id = "swipe_3_left", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_3_left", platforms = { "ahk", "hs", "linux" }, recommended_by = { hs = "tab_next", linux = "none" }, family = "feature",
	},
	{
		path = "gestures.swipe_3_right", id = "swipe_3_right", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_3_right", platforms = { "ahk", "hs", "linux" }, recommended_by = { hs = "tab_prev", linux = "none" }, family = "feature",
	},
	{
		path = "gestures.swipe_3_up", id = "swipe_3_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_3_up", platforms = { "ahk", "hs", "linux" }, recommended_by = { hs = "tab_new", linux = "none" }, family = "feature",
	},
	{
		path = "gestures.swipe_4_down", id = "swipe_4_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_4_down", platforms = { "ahk", "hs", "linux" }, recommended_by = { hs = "win_app_prev", linux = "none" }, family = "feature",
	},
	{
		path = "gestures.swipe_4_left", id = "swipe_4_left", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_4_left", platforms = { "ahk", "hs", "linux" }, recommended_by = { hs = "space_next", linux = "none" }, family = "feature",
	},
	{
		path = "gestures.swipe_4_right", id = "swipe_4_right", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_4_right", platforms = { "ahk", "hs", "linux" }, recommended_by = { hs = "space_prev", linux = "none" }, family = "feature",
	},
	{
		path = "gestures.swipe_4_up", id = "swipe_4_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_4_up", platforms = { "ahk", "hs", "linux" }, recommended_by = { hs = "win_app_next", linux = "none" }, family = "feature",
	},
	{
		path = "gestures.tap_3", id = "tap_3", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.tap_3", platforms = { "ahk", "hs", "linux" }, recommended = "left_click_toggle", family = "feature",
	},
	{
		path = "gestures.tap_4", id = "tap_4", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.tap_4", platforms = { "ahk", "hs", "linux" }, recommended = "alt_tab_monitor", family = "feature",
	},
	{
		path = "gestures.swipe_2_left", id = "swipe_2_left", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_2_left", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_5_up", id = "swipe_5_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_5_up", platforms = { "hs", "linux" }, recommended_by = { hs = "mission_control", linux = "none" }, family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_5_down", id = "swipe_5_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_5_down", platforms = { "hs", "linux" }, recommended_by = { hs = "app_expose", linux = "none" }, family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_5_left", id = "swipe_5_left", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_5_left", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_5_right", id = "swipe_5_right", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_5_right", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_2_right", id = "swipe_2_right", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_2_right", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_2_up", id = "swipe_2_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_2_up", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_2_down", id = "swipe_2_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_2_down", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_2_left_down", id = "swipe_2_left_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_2_left_down", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_2_left_up", id = "swipe_2_left_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_2_left_up", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_2_right_down", id = "swipe_2_right_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_2_right_down", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_2_right_up", id = "swipe_2_right_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_2_right_up", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_3_left_down", id = "swipe_3_left_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_3_left_down", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_3_left_up", id = "swipe_3_left_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_3_left_up", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_3_right_down", id = "swipe_3_right_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_3_right_down", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_3_right_up", id = "swipe_3_right_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_3_right_up", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_3_horiz", id = "swipe_3_horiz", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_3_horiz", platforms = { "hs", "linux" }, recommended_by = { hs = "words", linux = "none" }, family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_4_left_down", id = "swipe_4_left_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_4_left_down", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_4_left_up", id = "swipe_4_left_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_4_left_up", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_4_right_down", id = "swipe_4_right_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_4_right_down", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_4_right_up", id = "swipe_4_right_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_4_right_up", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_4_horiz", id = "swipe_4_horiz", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_4_horiz", platforms = { "hs", "linux" }, recommended_by = { hs = "spaces", linux = "none" }, family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_5_left_down", id = "swipe_5_left_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_5_left_down", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_5_left_up", id = "swipe_5_left_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_5_left_up", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_5_right_down", id = "swipe_5_right_down", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_5_right_down", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_5_right_up", id = "swipe_5_right_up", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_5_right_up", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.swipe_5_horiz", id = "swipe_5_horiz", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.swipe_5_horiz", platforms = { "hs", "linux" }, recommended_by = { hs = "windows", linux = "none" }, family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.tap_2", id = "tap_2", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.tap_2", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.tap_5", id = "tap_5", section = "gestures", default = "none", type = "action", description_key = "menu.gestures.tap_5", platforms = { "hs", "linux" }, recommended = "none", family = "feature", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_2_left", id = "swipe_2_left", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_2_left", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_2_right", id = "swipe_2_right", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_2_right", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_2_up", id = "swipe_2_up", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_2_up", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_2_down", id = "swipe_2_down", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_2_down", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_2_left_down", id = "swipe_2_left_down", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_2_left_down", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_2_left_up", id = "swipe_2_left_up", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_2_left_up", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_2_right_down", id = "swipe_2_right_down", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_2_right_down", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_2_right_up", id = "swipe_2_right_up", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_2_right_up", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_3_left", id = "swipe_3_left", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_3_left", platforms = { "ahk", "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" },
	},
	{
		path = "gestures.modes.swipe_3_right", id = "swipe_3_right", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_3_right", platforms = { "ahk", "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" },
	},
	{
		path = "gestures.modes.swipe_3_up", id = "swipe_3_up", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_3_up", platforms = { "ahk", "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" },
	},
	{
		path = "gestures.modes.swipe_3_down", id = "swipe_3_down", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_3_down", platforms = { "ahk", "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" },
	},
	{
		path = "gestures.modes.swipe_3_left_down", id = "swipe_3_left_down", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_3_left_down", platforms = { "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_3_left_up", id = "swipe_3_left_up", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_3_left_up", platforms = { "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_3_right_down", id = "swipe_3_right_down", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_3_right_down", platforms = { "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_3_right_up", id = "swipe_3_right_up", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_3_right_up", platforms = { "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_4_left", id = "swipe_4_left", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_4_left", platforms = { "ahk", "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" },
	},
	{
		path = "gestures.modes.swipe_4_right", id = "swipe_4_right", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_4_right", platforms = { "ahk", "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" },
	},
	{
		path = "gestures.modes.swipe_4_up", id = "swipe_4_up", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_4_up", platforms = { "ahk", "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" },
	},
	{
		path = "gestures.modes.swipe_4_down", id = "swipe_4_down", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_4_down", platforms = { "ahk", "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" },
	},
	{
		path = "gestures.modes.swipe_4_left_down", id = "swipe_4_left_down", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_4_left_down", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_4_left_up", id = "swipe_4_left_up", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_4_left_up", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_4_right_down", id = "swipe_4_right_down", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_4_right_down", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_4_right_up", id = "swipe_4_right_up", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_4_right_up", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_5_left", id = "swipe_5_left", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_5_left", platforms = { "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_5_right", id = "swipe_5_right", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_5_right", platforms = { "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_5_up", id = "swipe_5_up", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_5_up", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_5_down", id = "swipe_5_down", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes.swipe_5_down", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_5_left_down", id = "swipe_5_left_down", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_5_left_down", platforms = { "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_5_left_up", id = "swipe_5_left_up", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_5_left_up", platforms = { "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_5_right_down", id = "swipe_5_right_down", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_5_right_down", platforms = { "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_5_right_up", id = "swipe_5_right_up", section = "gestures.modes", default = "incremental", type = "enum", description_key = "menu.gestures.modes.swipe_5_right_up", platforms = { "hs", "linux" }, recommended = "incremental", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_2_left", id = "swipe_2_left", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_2_left", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_2_right", id = "swipe_2_right", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_2_right", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_2_up", id = "swipe_2_up", section = "gestures.sensitivities", default = 20, type = "number", description_key = "menu.gestures.sensitivities.swipe_2_up", platforms = { "hs", "linux" }, recommended = 20, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_2_down", id = "swipe_2_down", section = "gestures.sensitivities", default = 20, type = "number", description_key = "menu.gestures.sensitivities.swipe_2_down", platforms = { "hs", "linux" }, recommended = 20, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_2_left_down", id = "swipe_2_left_down", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_2_left_down", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_2_left_up", id = "swipe_2_left_up", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_2_left_up", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_2_right_down", id = "swipe_2_right_down", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_2_right_down", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_2_right_up", id = "swipe_2_right_up", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_2_right_up", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_3_left", id = "swipe_3_left", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_3_left", platforms = { "ahk", "hs", "linux" }, recommended = 25, family = "setting",
	},
	{
		path = "gestures.sensitivities.swipe_3_right", id = "swipe_3_right", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_3_right", platforms = { "ahk", "hs", "linux" }, recommended = 25, family = "setting",
	},
	{
		path = "gestures.sensitivities.swipe_3_up", id = "swipe_3_up", section = "gestures.sensitivities", default = 20, type = "number", description_key = "menu.gestures.sensitivities.swipe_3_up", platforms = { "ahk", "hs", "linux" }, recommended = 20, family = "setting",
	},
	{
		path = "gestures.sensitivities.swipe_3_down", id = "swipe_3_down", section = "gestures.sensitivities", default = 20, type = "number", description_key = "menu.gestures.sensitivities.swipe_3_down", platforms = { "ahk", "hs", "linux" }, recommended = 20, family = "setting",
	},
	{
		path = "gestures.sensitivities.swipe_3_left_down", id = "swipe_3_left_down", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_3_left_down", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_3_left_up", id = "swipe_3_left_up", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_3_left_up", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_3_right_down", id = "swipe_3_right_down", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_3_right_down", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_3_right_up", id = "swipe_3_right_up", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_3_right_up", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_4_left", id = "swipe_4_left", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_4_left", platforms = { "ahk", "hs", "linux" }, recommended = 25, family = "setting",
	},
	{
		path = "gestures.sensitivities.swipe_4_right", id = "swipe_4_right", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_4_right", platforms = { "ahk", "hs", "linux" }, recommended = 25, family = "setting",
	},
	{
		path = "gestures.sensitivities.swipe_4_up", id = "swipe_4_up", section = "gestures.sensitivities", default = 20, type = "number", description_key = "menu.gestures.sensitivities.swipe_4_up", platforms = { "ahk", "hs", "linux" }, recommended = 20, family = "setting",
	},
	{
		path = "gestures.sensitivities.swipe_4_down", id = "swipe_4_down", section = "gestures.sensitivities", default = 20, type = "number", description_key = "menu.gestures.sensitivities.swipe_4_down", platforms = { "ahk", "hs", "linux" }, recommended = 20, family = "setting",
	},
	{
		path = "gestures.sensitivities.swipe_4_left_down", id = "swipe_4_left_down", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_4_left_down", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_4_left_up", id = "swipe_4_left_up", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_4_left_up", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_4_right_down", id = "swipe_4_right_down", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_4_right_down", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_4_right_up", id = "swipe_4_right_up", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_4_right_up", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_5_left", id = "swipe_5_left", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_5_left", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_5_right", id = "swipe_5_right", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_5_right", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_5_up", id = "swipe_5_up", section = "gestures.sensitivities", default = 20, type = "number", description_key = "menu.gestures.sensitivities.swipe_5_up", platforms = { "hs", "linux" }, recommended = 20, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_5_down", id = "swipe_5_down", section = "gestures.sensitivities", default = 20, type = "number", description_key = "menu.gestures.sensitivities.swipe_5_down", platforms = { "hs", "linux" }, recommended = 20, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_5_left_down", id = "swipe_5_left_down", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_5_left_down", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_5_left_up", id = "swipe_5_left_up", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_5_left_up", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_5_right_down", id = "swipe_5_right_down", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_5_right_down", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_5_right_up", id = "swipe_5_right_up", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities.swipe_5_right_up", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_3_horiz", id = "swipe_3_horiz", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_4_horiz", id = "swipe_4_horiz", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.modes.swipe_5_horiz", id = "swipe_5_horiz", section = "gestures.modes", default = "x1", type = "enum", description_key = "menu.gestures.modes", platforms = { "hs", "linux" }, recommended = "x1", family = "setting", enum_values = { "x1", "incremental" }, reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_3_horiz", id = "swipe_3_horiz", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_4_horiz", id = "swipe_4_horiz", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "gestures.sensitivities.swipe_5_horiz", id = "swipe_5_horiz", section = "gestures.sensitivities", default = 25, type = "number", description_key = "menu.gestures.sensitivities", platforms = { "hs", "linux" }, recommended = 25, family = "setting", reason_key = "platform_reason.windows_touchpad_slots_are_three_and_four_fingers",
	},
	{
		path = "layout.ergopti_base", id = "ergopti_base", section = "layout", default = true, type = "boolean", description_key = "menu.layout.ergopti_base", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "feature",
	},
	{
		path = "layout.direct_access_digits", id = "direct_access_digits", section = "layout", default = "native", type = "enum", description_key = "menu.layout.number_row", platforms = { "ahk", "hs", "linux" }, recommended = "native", family = "feature", enum_values = { "native", "digits", "symbols" },
	},
	{
		path = "layout.virtual_keyboard", id = "virtual_keyboard", section = "layout", default = "auto", type = "enum", description_key = "menu.layout.virtual_keyboard", platforms = { "hs" }, recommended = "auto", family = "setting", enum_values = { "auto", "iso", "ansi" }, reason_key = "platform_reason.virtual_keyboard_is_karabiner",
	},
	{
		path = "layout.number_row_reorder_edges", id = "number_row_reorder_edges", section = "layout", default = false, type = "boolean", description_key = "menu.layout.number_row_edges", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "feature",
	},
	{
		path = "layout.ergopti_alt_gr", id = "ergopti_alt_gr", section = "layout", default = true, type = "boolean", description_key = "menu.layout.ergopti_alt_gr", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "feature",
	},
	{
		path = "layout.shortcut_layout", id = "shortcut_layout", section = "layout", default = "own", type = "enum", description_key = "menu.layout.shortcut_layout", platforms = { "ahk", "hs", "linux" }, recommended = "own", family = "setting", enum_values = { "own", "azerty", "qwerty" },
	},
	{
		path = "layout.ergopti_variant", id = "ergopti_variant", section = "layout", default = "none", type = "enum", description_key = "menu.layout.ergopti_plus", platforms = { "ahk", "hs", "linux" }, recommended = "ergopti_plus", family = "feature", enum_values = { "none", "ergopti", "ergopti_plus" },
	},
	{
		path = "layout.emulate_number_row", id = "emulate_number_row", section = "layout", default = true, type = "boolean", description_key = "menu.layout.emulate_number_row", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "layout.emulate_top_row", id = "emulate_top_row", section = "layout", default = true, type = "boolean", description_key = "menu.layout.emulate_top_row", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "layout.emulate_home_row", id = "emulate_home_row", section = "layout", default = true, type = "boolean", description_key = "menu.layout.emulate_home_row", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "layout.emulate_bottom_row", id = "emulate_bottom_row", section = "layout", default = true, type = "boolean", description_key = "menu.layout.emulate_bottom_row", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "layout.emulated_layout", id = "emulated_layout", section = "layout", default = "", type = "string", description_key = "menu.layout.emulated_layout", platforms = { "ahk", "hs", "linux" }, recommended = "", family = "feature",
	},
	{
		path = "layout.emulated_layout_recents", id = "emulated_layout_recents", section = "layout", default = {  }, type = "array", description_key = "menu.layout.emulation_recents", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "layout.game_keys", id = "game_keys", section = "layout", default = "physical", type = "enum", description_key = "menu.layout.game_keys", platforms = { "ahk", "hs", "linux" }, recommended = "physical", family = "setting", enum_values = { "physical", "letters" },
	},
	{
		path = "layout.game_keys_apps", id = "game_keys_apps", section = "layout", default = {  }, type = "map", description_key = "menu.layout.game_keys_apps", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "layout.game_chat_default_keys", id = "game_chat_default_keys", section = "layout", default = { "Enter" }, type = "array", description_key = "menu.layout.game_chat_default_keys", platforms = { "ahk", "hs", "linux" }, recommended = { "Enter" }, family = "setting",
	},
	{
		path = "layout.game_chat_keys", id = "game_chat_keys", section = "layout", default = {  }, type = "map", description_key = "menu.layout.game_chat_keys", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "layout.game_chat_resync_key", id = "game_chat_resync_key", section = "layout", default = "Backquote", type = "string", description_key = "menu.layout.game_chat_resync_key", platforms = { "ahk", "hs", "linux" }, recommended = "Backquote", family = "setting",
	},
	{
		path = "layout.game_chat_vision", id = "game_chat_vision", section = "layout", default = {  }, type = "map", description_key = "menu.layout.game_chat_vision", platforms = { "ahk", "hs", "linux" }, recommended = {  }, family = "setting",
	},
	{
		path = "layout.game_chat_vision_interval_ms", id = "game_chat_vision_interval_ms", section = "layout", default = 200, type = "number", description_key = "menu.layout.game_chat_vision_interval_ms", platforms = { "ahk", "hs", "linux" }, recommended = 200, family = "setting", preset_values = { 100, 200, 300, 500, 1000 },
	},
	{
		path = "category_enabled.hotstrings", section = "category_enabled", platforms = { "ahk" },
	},
	{
		path = "category_enabled.layout", section = "category_enabled", platforms = { "ahk" },
	},
	{
		path = "category_enabled.shortcuts", section = "category_enabled", platforms = { "ahk" },
	},
	{
		path = "category_enabled.tap_holds", section = "category_enabled", platforms = { "ahk" },
	},
	{
		path = "category_enabled.key_combinations", id = "key_combinations", section = "category_enabled", default = true, type = "boolean", description_key = "menu.shortcuts.key_combinations", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "network.proxy_override", section = "network", platforms = { "ahk" },
	},
	{
		path = "ui.menubar_icon", id = "menubar_icon", section = "ui", default = "v1", type = "enum", description_key = "menu.layout.menubar_icon", platforms = { "hs" }, recommended = "v1", family = "setting", enum_values = { "v1", "v2" },
	},
	{
		path = "clipboard.history_enabled", id = "history_enabled", section = "clipboard", default = true, type = "boolean", description_key = "menu.clipboard_history.enable", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "feature", cleared = false,
	},
	{
		path = "clipboard.days", id = "days", section = "clipboard", default = 30, type = "number", description_key = "menu.clipboard_history.days", platforms = { "ahk", "hs", "linux" }, recommended = 30, family = "setting", preset_values = { 0, 1, 7, 30, 365 },
	},
	{
		path = "clipboard.most", id = "most", section = "clipboard", default = 1000, type = "number", description_key = "menu.clipboard_history.most", platforms = { "ahk", "hs", "linux" }, recommended = 1000, family = "setting", preset_values = { 0, 200, 1000, 5000, 10000 },
	},
	{
		path = "clipboard.longest", id = "longest", section = "clipboard", default = 100000, type = "number", description_key = "menu.clipboard_history.longest", platforms = { "ahk", "hs", "linux" }, recommended = 100000, family = "setting", preset_values = { 10000, 100000, 500000 },
	},
	{
		path = "clipboard.heaviest", id = "heaviest", section = "clipboard", default = 4000000, type = "number", description_key = "menu.clipboard_history.heaviest", platforms = { "ahk", "hs", "linux" }, recommended = 4000000, family = "setting", preset_values = { 1000000, 4000000, 10000000 },
	},
	{
		path = "clipboard.code_minutes", id = "code_minutes", section = "clipboard", default = 60, type = "number", description_key = "menu.clipboard_history.code_minutes", platforms = { "ahk", "hs", "linux" }, recommended = 60, family = "setting", preset_values = { -1, 1, 10, 60, 1440, 10080 },
	},
	{
		path = "clipboard.sensitive_minutes", id = "sensitive_minutes", section = "clipboard", default = 60, type = "number", description_key = "menu.clipboard_history.sensitive_minutes", platforms = { "ahk", "hs", "linux" }, recommended = 60, family = "setting", preset_values = { -1, 0, 1, 10, 60, 1440, 10080 },
	},
	{
		path = "clipboard.private_windows", id = "private_windows", section = "clipboard", default = true, type = "boolean", description_key = "menu.clipboard_history.private_windows", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "clipboard.pictures_enabled", id = "pictures_enabled", section = "clipboard", default = true, type = "boolean", description_key = "menu.clipboard_history.pictures_enabled", platforms = { "ahk", "hs", "linux" }, recommended = true, family = "setting",
	},
	{
		path = "clipboard.pictures_most", id = "pictures_most", section = "clipboard", default = 50, type = "number", description_key = "menu.clipboard_history.pictures_most", platforms = { "ahk", "hs", "linux" }, recommended = 50, family = "setting", preset_values = { 0, 10, 50, 200, 500 },
	},
	{
		path = "clipboard.pictures_days", id = "pictures_days", section = "clipboard", default = 7, type = "number", description_key = "menu.clipboard_history.pictures_days", platforms = { "ahk", "hs", "linux" }, recommended = 7, family = "setting", preset_values = { 0, 1, 7, 30, 365 },
	},
	{
		path = "clipboard.picture_megabytes", id = "picture_megabytes", section = "clipboard", default = 16, type = "number", description_key = "menu.clipboard_history.picture_megabytes", platforms = { "ahk", "hs", "linux" }, recommended = 16, family = "setting", preset_values = { 0, 4, 16, 64 },
	},
	{
		path = "clipboard.pictures_megabytes", id = "pictures_megabytes", section = "clipboard", default = 256, type = "number", description_key = "menu.clipboard_history.pictures_megabytes", platforms = { "ahk", "hs", "linux" }, recommended = 256, family = "setting", preset_values = { 0, 64, 256, 1024 },
	},
	{
		path = "clipboard.clean_links", id = "clean_links", section = "clipboard", default = false, type = "boolean", description_key = "menu.clipboard_history.clean_links", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "setting",
	},
	{
		path = "tap_holds.enabled", id = "enabled", section = "tap_holds", default = false, type = "boolean", description_key = "menu.tap_holds", platforms = { "hs", "linux" }, recommended = true, family = "feature", reason_key = "platform_reason.category_master_is_a_gate_on_windows",
	},
	{
		path = "tap_holds.lone_modifier_tap_max_ms", id = "lone_modifier_tap_max_ms", section = "tap_holds", default = 500, type = "number", description_key = "menu.tapholds.lone_tap_title", platforms = { "ahk", "hs", "linux" }, recommended = 500, family = "setting", preset_values = { 0, 500, 750, 1000, 1500 },
	},
	{
		path = "tap_holds.sticky_timeout_ms", id = "sticky_timeout_ms", section = "tap_holds", default = 2000, type = "number", description_key = "menu.tapholds.sticky_title", platforms = { "ahk", "hs", "linux" }, recommended = 2000, family = "setting",
	},
	{
		path = "shortcuts.keys.wrap_text_if_selected", id = "wrap_text_if_selected", section = "shortcuts.keys", default = false, type = "boolean", description_key = "shortcuts.label_wrap_text", platforms = { "hs" }, recommended = true, family = "feature", reason_key = "platform_reason.shortcut_settings_are_stored_per_driver",
	},
	{
		path = "category_enabled.autocorrection", section = "category_enabled", platforms = { "ahk" },
	},
	{
		path = "category_enabled.distances_reduction", section = "category_enabled", platforms = { "ahk" },
	},
	{
		path = "category_enabled.sfbs_reduction", section = "category_enabled", platforms = { "ahk" },
	},
	{
		path = "category_enabled.rolls", section = "category_enabled", platforms = { "ahk" },
	},
	{
		path = "category_enabled.magic_key", section = "category_enabled", platforms = { "ahk" },
	},
	{
		path = "layout.pause_switch_enabled", id = "pause_switch_enabled", section = "layout", default = false, type = "boolean", description_key = "menu.layout.pause_layout_enabled", platforms = { "ahk", "hs", "linux" }, recommended = false, family = "feature",
	},
	{
		path = "layout.on_pause", id = "on_pause", section = "layout", default = "", type = "string", description_key = "menu.layout.layout_on_pause", platforms = { "ahk", "hs", "linux" }, recommended = "", family = "feature",
	},
	{
		path = "layout.on_resume", id = "on_resume", section = "layout", default = "", type = "string", description_key = "menu.layout.layout_on_resume", platforms = { "ahk", "hs", "linux" }, recommended = "", family = "feature",
	},
}

return M
