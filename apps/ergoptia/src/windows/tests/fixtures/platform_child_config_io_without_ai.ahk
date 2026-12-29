; tests/fixtures/platform_child_config_io_without_ai.ahk

; ==============================================================================
; MODULE: Configuration Collection Without The AI Fixture
; DESCRIPTION:
; Loads settings/engine/io.ahk as the driver does with its AI off: the runtime
; that collects the AI settings is not in the script. The suite loads that
; runtime, and a declared function cannot be taken away, hence a child.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\settings\engine\io.ahk

global LOGGER_MIN_LEVEL := "INFO", LOGGER_DEFAULT_LEVEL := "INFO"
global ScriptInformation := Map("MagicKey", "*", "MagicKeyDefault", "*")

class MetricsFilters {
	static disabled_apps := Map(), private_browsing := 0, secure_field := 0, system_auth := 0
}
class MetricsShortcuts {
	static enabled := 0
}
class WPMWidget {
	static visible := 0, use_colors := 0, show_graph := 0
}
class WPMTrayReadout {
	static running := 0, use_colors := 0
}
class WPMWidgetConst {
	static CFG_VISIBLE := "a", CFG_COLORS := "b", CFG_GRAPH := "c"
}
class TOML_Bool {
	__New(Value) {
		this.Value := Value
	}
}
I18nConfiguredLocale() => ""

Collect() {
	try _ConfigCollectFullSaveUpdates(false, Map())
	catch as Err {
		Out(Type(Err) . ": " . Err.Message)
		return
	}
	Out("collected")
}
ChildMain(Map("collect", Collect))
