; tests/support/metrics/widget_home.ahk

; ==============================================================================
; MODULE: Widget Home Fixture
; DESCRIPTION:
; Runs a test body over a configuration file of its own and recorded ports: what
; is written to it, stored and notified. The widget's fields, the metrics
; preferences and the position's authority are put back afterwards. No window opens.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../filesystem_write_lock.ahk
#Include journal_home.ahk

; @param Body {Func} Called with a Home: Root and Path {String}; Accept {Integer},
;   what the writer answers; Writes {Array} of "key=value ..."; Notices and Lines
;   {Array}; Store {Map}, the stored values; StoreAccept {Boolean}; Rebuilds
;   {Integer}; and the ports Writer, Notify, Keep, Get and Rebuild.
WidgetHome_Run(Body) {
	global ConfigurationFile, _SaveFullConfigReady, _LOGGER_DEDUP_KEY
	Owners := [WPMWidget, WPMWidgetConst, WPMTrayReadout, MetricsFilters, MetricsShortcuts, _METWpmRetiredSurfaces]
	Saved := []
	for Owner in Owners
		Saved.Push(_WidgetHome_Fields(Owner))
	Path := IsSet(ConfigurationFile) ? ConfigurationFile : ""
	HadReady := IsSet(_SaveFullConfigReady), Ready := HadReady ? _SaveFullConfigReady : false
	Authority := _WPMWidget_PositionAuthority()
	Home := {Root: _FSWL_Path() . "-widget", Lines: [], Writes: [], Notices: [], Store: Map(), Accept: 1, StoreAccept: true,
		Rebuilds: 0, Criticals: []}
	_WidgetHome_Ports(Home)
	DirCreate(Home.Root)
	try {
		Home.Path := Home.Root . "\config.toml"
		FileAppend("_meta.schema_version = " . ConfigMigrateCurrentVersion() . "`n[metrics]`n", Home.Path, "UTF-8-RAW")
		AssertEqual("current", ConfigMigrateBoot(Home.Path)["status"])
		ConfigurationFile := Home.Path, _SaveFullConfigReady := true
		_WPMWidget_PositionAuthority({active: 0, published: 0})
		WPMWidgetConst.STORE_PAIR := "pair", WPMWidgetConst.STORE_SCALE := "scale"
		WPMWidget.visible := false, WPMWidget.use_colors := false, WPMWidget.show_graph := false, WPMWidget.editing := false
		WPMWidget.pos_x := 10, WPMWidget.pos_y := 20, WPMWidget.user_scale := 0
		WPMWidget._gui := false, WPMWidget._graph_gui := false
		_METWpmRetiredSurfaces.pending := []
		_LOGGER_DEDUP_KEY := ""
		LoggerSetTestSink((Line) => Home.Lines.Push(Line))
		Body.Call(Home)
	} finally {
		LoggerClearTestSink()
		_WPMWidget_PositionAuthority(Authority)
		ConfigurationFile := Path, _SaveFullConfigReady := HadReady ? Ready : unset
		for Owner in Owners
			_WidgetHome_PutBack(Owner, Saved[A_Index])
		_TOML_InvalidateParseCache(Home.Path)
		DirDelete(Home.Root, true)
	}
}

; The class's own values by name.
_WidgetHome_Fields(Owner) {
	Fields := Map()
	for Name in Owner.OwnProps()
		if Owner.GetOwnPropDesc(Name).HasOwnProp("Value") && Name != "Prototype" && Name != "__Init"
			Fields[Name] := Owner.%Name%
	return Fields
}

_WidgetHome_PutBack(Owner, Fields) {
	for Name in _WidgetHome_Fields(Owner)
		if !Fields.Has(Name)
			Owner.DeleteProp(Name)
	for Name, Value in Fields
		Owner.%Name% := Value
}

_WidgetHome_Ports(Home) {
	Writer(Path, Updates, *) {
		Text := ""
		for Update in Updates {
			Value := Update.Value is TOML_Bool ? Update.Value.Value : Update.Value
			Text .= (A_Index > 1 ? " " : "") . Update.Key . "=" . (IsObject(Value) ? KL_JsonEncode(Value) : Value)
		}
		Home.Writes.Push(Text)
		return Home.Accept
	}
	Keep(Key, Value) {
		Home.Criticals.Push(A_IsCritical)
		if !Home.StoreAccept
			return false
		Home.Store[Key] := Value
		return true
	}
	Home.Writer := Writer, Home.Keep := Keep
	Home.Get := (Key) => Home.Store.Get(Key, "_")
	Home.Notify := (Message, Options) => Home.Notices.Push(Message)
	Home.Rebuild := () => (Home.Criticals.Push(A_IsCritical), Home.Rebuilds += 1, 1)
}

; The stored position as "x,y", "none" without one.
WidgetHome_Stored(Home) {
	Pair := Home.Store.Get("pair", 0)
	return IsObject(Pair) ? Pair[1] . "," . Pair[2] : "none"
}

; Runs Body with Critical on, then off: it must come back as it was each time.
WidgetHome_KeepsCritical(Body) {
	Previous := Critical("Off")
	try {
		for Mode in ["On", "Off"] {
			Critical(Mode)
			Before := A_IsCritical
			Body.Call()
			After := A_IsCritical
			Critical("Off")
			AssertEqual(Before, After, "Critical " . Mode)
		}
	} finally Critical(Previous)
}
