; tests/unit/core/text/toml/steps/test_config_loading_steps.ahk

; ==============================================================================
; MODULE: Configuration Loading
; DESCRIPTION:
; Configuration texts applied to settings of every kind over a stand-in of the
; manifest (config_loading_body.ahk). A line is how many values were taken, refused
; or moved, the settings that changed, then what the log says.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class ConfigLoadingPiece {
	static Fine := "rejected 0 migrated 0 outdated {} now"
	static Summary := " unknown key(s) ignored, "
	static Owned := " owned by another module, "
	static Skipped := " key(s) in skipped sections, "
	static Obsolete := " obsolete section(s), "
	static Out := " outdated value(s) ignored.> |"
	static Unread := ": this build no longer accepts them, so their settings keep the manifest value; they remain untouched.>"
	static Outdated := " W<Ignored 1 outdated configuration value(s) in 'C:\c' ("
	static Unknown := " W<Ignored 1 unused configuration key(s) in 'C:\c' ("
	static Fit := " setting no longer accepts this value'"
	static TextsOut := '"on" outdated, "ON" outdated, "1" outdated, "true" outdated'
	static ListsOut := '[] outdated, ["A", " b ", ""] outdated, [1] outdated, {} outdated, {x = 2} outdated, {y = 2} outdated |'
	static Receipt := "invalid publication receipt |"
}

; The texts applied.
_ConfigLoading_Applied1() {
	P := ConfigLoadingPiece
	return ["apply [t]¶yes = true", "1 " . P.Fine . " | read OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [t]¶count = true", "0 rejected 0 migrated 0 outdated {t.count='its 'number'" . P.Fit . "} now | read" . P.Outdated . "[t].count)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶wait = true", "0 rejected 0 migrated 0 outdated {t.wait='its 'non-negative number'" . P.Fit . "} now | read" . P.Outdated . "[t].wait)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶time_activation_seconds = true", "0 rejected 0 migrated 0 outdated {t.time_activation_seconds='its 'non-negative number'" . P.Fit . "} now | read" . P.Outdated . "[t].time_activation_seconds)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶word = true", "0 rejected 0 migrated 0 outdated {t.word='its 'string'" . P.Fit . "} now | read" . P.Outdated . "[t].word)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶act = true", "0 rejected 0 migrated 0 outdated {t.act='its 'action'" . P.Fit . "} now | read" . P.Outdated . "[t].act)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶list = true", "0 rejected 0 migrated 0 outdated {t.list='its 'array'" . P.Fit . "} now | read" . P.Outdated . "[t].list)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶free = true", "1 " . P.Fine . " t.free=1 | read OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [t]¶nothing = true", "1 " . P.Fine . " t.nothing=1 | read OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [t]¶odd = true", "1 " . P.Fine . " t.odd=1 | read OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [t]¶table = true", "0 rejected 0 migrated 0 outdated {t.table='it would change the shape of a table setting'} now | read" . P.Outdated . "[t].table)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶switch = true", "1 " . P.Fine . " t.switch=1 | read OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [t]¶words = true", "0 rejected 0 migrated 0 outdated {t.words='its 'enum'" . P.Fit . "} now | read" . P.Outdated . "[t].words)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶numbers = true", "0 rejected 0 migrated 0 outdated {t.numbers='its 'enum'" . P.Fit . "} now | read" . P.Outdated . "[t].numbers)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶halves = true", "0 rejected 0 migrated 0 outdated {t.halves='its 'enum'" . P.Fit . "} now | read" . P.Outdated . "[t].halves)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶zero = true", "0 rejected 0 migrated 0 outdated {t.zero='its 'enum'" . P.Fit . "} now | read" . P.Outdated . "[t].zero)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶one = true", "0 rejected 0 migrated 0 outdated {t.one='its 'enum'" . P.Fit . "} now | read" . P.Outdated . "[t].one)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶none = true", "0 rejected 0 migrated 0 outdated {t.none='its 'enum'" . P.Fit . "} now | read" . P.Outdated . "[t].none)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply nothing", "0 " . P.Fine . " | read D<v2 config.toml not found at 'C:\c' — skipping.> |",
		"apply [t]¶yes = 0 # c", "1 rejected 0 migrated 1 outdated {} now t.yes=0 | read I<migrated legacy boolean [t].yes = 0; the next save persists it as canonical true/false.> OK<v2 config applied (1 value(s)).> I<applied 1 legacy 0/1 boolean(s) with user intent; the next save persists them as canonical true/false.>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [t]¶unknown = 1", "0 " . P.Fine . " | read" . P.Unknown . "[t].unknown); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [t]¶unknown = 1¶other = 2", "0 " . P.Fine . " | read W<Ignored 2 unused configuration key(s) in 'C:\c' ([t].unknown, [t].other); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 2" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [nowhere]¶a = 1", "0 " . P.Fine . " | read" . P.Unknown . "[nowhere].a); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply a = 1", "0 " . P.Fine . " | read" . P.Unknown . "[].a); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply leaf = 6", "1 " . P.Fine . " leaf=6 | read OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [leaf]¶a = 1", "0 rejected 0 migrated 0 outdated {leaf.a='its section is a setting, not a table'} now | read" . P.Outdated . "[leaf].a)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t.word]¶a = 1", "0 rejected 0 migrated 0 outdated {t.word.a='its section is a setting, not a table'} now | read" . P.Outdated . "[t.word].a)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [knobs]¶knob = 2", "1 " . P.Fine . " knobs.knob=2 | read OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [knobs]¶other = 2", "0 " . P.Fine . " | read" . P.Unknown . "[knobs].other); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [knobs]¶knob = {a = 1}", "1 " . P.Fine . " knobs.knob={a=1} | read.> OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [t]¶table = 1", "0 rejected 0 migrated 0 outdated {t.table='it would change the shape of a table setting'} now | read" . P.Outdated . "[t].table)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t]¶yes = {a = 1}", "0 rejected 0 migrated 0 outdated {t.yes='its 'boolean'" . P.Fit . "} now | read" . P.Outdated . "[t].yes)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [t.table]¶x = 2", "1 " . P.Fine . " t.table.x=2 | read OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [t.table]¶y = 2", "0 " . P.Fine . " | read" . P.Unknown . "[t.table].y); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [_meta]¶schema = 1", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply _x = 1", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [updater]¶a = 1", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply updater = 1", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [ahk]¶a = 1¶b = 2", "0 " . P.Fine . " | read W<Ignored 1 obsolete [ahk.*] section(s); they remain until explicit cleanup.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "2" . P.Skipped . "1" . P.Obsolete . "0" . P.Out,
		"apply [ahk.x]¶a = 1¶[ahk.y]¶a = 1", "0 " . P.Fine . " | read W<Ignored 2 obsolete [ahk.*] section(s); they remain until explicit cleanup.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "2" . P.Skipped . "2" . P.Obsolete . "0" . P.Out,
		"apply ahk = 1", "0 " . P.Fine . " | read W<Ignored 1 obsolete [ahk.*] section(s); they remain until explicit cleanup.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "1" . P.Obsolete . "0" . P.Out,
		"apply [ahkx]¶a = 1", "0 " . P.Fine . " | read" . P.Unknown . "[ahkx].a); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [hotstrings]¶terminators = {a = 1}", "0 " . P.Fine . " | read D<[hotstrings].terminators is owned by TerminatorRecords; Features apply skipped (<Map:1>).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [hotstrings.terminator_states]¶a = 1", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [hotstrings.terminator_consume.b]¶a = 1", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [hotstrings]¶other = 1", "0 " . P.Fine . " | read" . P.Unknown . "[hotstrings].other); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [gestures]¶auto_configure_on_next_start = true", "0 " . P.Fine . " | read D<[gestures].auto_configure_on_next_start is owned by Gestures; Features apply skipped (1).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [personal_editor]¶compact_view = [1, 2]", "0 " . P.Fine . " | read D<[personal_editor].compact_view is owned by PersonalEditor; Features apply skipped (<Array:2>).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [personal_editor]¶close_on_add = {a = 1}", "0 " . P.Fine . " | read D<[personal_editor].close_on_add is owned by PersonalEditor; Features apply skipped (<Map:1>).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [category_enabled]¶french = true¶latin = false¶russian = true", "0 " . P.Fine . " | read D<[category_enabled].french is owned by FeatureState; Features apply skipped (1).> D<[category_enabled].latin is owned by FeatureState; Features apply skipped (0).>" . P.Unknown . "[category_enabled].russian); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "2" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [hotstrings.personal.known]¶enabled = false", "1 " . P.Fine . " hotstrings.personal.known.enabled=0 | read OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [hotstrings.personal.known]¶enabled = 2", "0 rejected 0 migrated 0 outdated {hotstrings.personal.known.enabled='its 'boolean'" . P.Fit . "} now | read" . P.Outdated . "[hotstrings.personal.known].enabled)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [hotstrings.personal.fresh]¶enabled = false¶time_activation_seconds = 0.2¶note = 5", "3 " . P.Fine . " hotstrings.personal.fresh={enabled=0,note=5,time_activation_seconds=~0.2000} | read OK<v2 config applied (3 value(s)).>3 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [hotstrings.personal.fresh.deep]¶enabled = 1", "1 rejected 0 migrated 1 outdated {} now hotstrings.personal.fresh={deep={enabled=1}} | read I<migrated legacy boolean [hotstrings.personal.fresh.deep].enabled = 1; the next save persists it as canonical true/false.> OK<v2 config applied (1 value(s)).> I<applied 1 legacy 0/1 boolean(s) with user intent; the next save persists them as canonical true/false.>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [hotstrings.personal.known]¶time_activation_seconds = -1", "0 rejected 0 migrated 0 outdated {hotstrings.personal.known.time_activation_seconds='its 'non-negative number'" . P.Fit . "} now | read" . P.Outdated . "[hotstrings.personal.known].time_activation_seconds)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [hotstrings.personal]¶loose = 1", "1 " . P.Fine . " hotstrings.personal.loose=1 | read OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [hotstrings.personal.known.enabled]¶x = 1", "0 rejected 0 migrated 0 outdated {hotstrings.personal.known.enabled.x='its section is a setting, not a table'} now | read" . P.Outdated . "[hotstrings.personal.known.enabled].x)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		'apply [hotstrings.personal."a.b"]¶enabled = false', "1 " . P.Fine . " hotstrings.personal.a.b={enabled=0} | read OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [shortcuts.personal]¶mine = false¶gone = true¶new = 1¶odd = 3", "2 rejected 0 migrated 1 outdated {shortcuts.personal.odd='its 'boolean'" . P.Fit . "} now shortcuts.personal.mine=0 shortcuts.personal.new=1 | read I<migrated legacy boolean [shortcuts.personal].new = 1; the next save persists it as canonical true/false.>" . P.Unknown . "[shortcuts.personal].gone); they remain untouched.>" . P.Outdated . "[shortcuts.personal].odd)" . P.Unread . " OK<v2 config applied (2 value(s)).> I<applied 1 legacy 0/1 boolean(s) with user intent; the next save persists them as canonical true/false.>2 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [shortcuts.keyboard]¶ctrl_a = 1¶ctrl_b = 1", "0 " . P.Fine . " | read D<[shortcuts.keyboard].ctrl_a is owned by ConfigIO; Features apply skipped (1).>" . P.Unknown . "[shortcuts.keyboard].ctrl_b); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [shortcuts.sequences]¶a = 1", "0 rejected 0 migrated 0 outdated {shortcuts.sequences.a='its section crosses a setting that is not a table'} now | read" . P.Outdated . "[shortcuts.sequences].a)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [shortcuts.key_combination_taps]¶tab_then_space = 1¶tab_then_x = 1", "0 " . P.Fine . " | read D<[shortcuts.key_combination_taps].tab_then_space is owned by KeyCombinations; Features apply skipped (1).>" . P.Unknown . "[shortcuts.key_combination_taps].tab_then_x); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [shortcuts.key_combination_holds]¶tab_then_space = 1", "0 " . P.Fine . " | read D<[shortcuts.key_combination_holds].tab_then_space is owned by KeyCombinations; Features apply skipped (1).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [mod_combos.config.tab_then_space]¶combo = 1¶other = 1", "0 " . P.Fine . " | read D<[mod_combos.config.tab_then_space].combo is owned by KeyCombinations; Features apply skipped (1).>" . P.Unknown . "[mod_combos.config.tab_then_space].other); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [mod_combos.config.x_then_space]¶combo = 1", "0 " . P.Fine . " | read" . P.Unknown . "[mod_combos.config.x_then_space].combo); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [feats]¶f = {enabled = false, note = 'm'}", "1 " . P.Fine . " feats.f.enabled=0 feats.f.note='m' | read.> OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [feats]¶f = {enabled = 0, unknown = 1}", "1 rejected 0 migrated 1 outdated {} now feats.f.enabled=0 | read I<migrated legacy boolean [feats.f].enabled = 0; the next save persists it as canonical true/false.>.>" . P.Unknown . "[feats.f].unknown); they remain untouched.> OK<v2 config applied (1 value(s)).> I<applied 1 legacy 0/1 boolean(s) with user intent; the next save persists them as canonical true/false.>1 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [feats]¶f = {enabled = 'x', time_activation_seconds = -1}", "0 rejected 0 migrated 0 outdated {feats.f.enabled='its 'boolean'" . P.Fit . ",feats.f.time_activation_seconds='its 'non-negative number'" . P.Fit . "} now | read W<Ignored 2 outdated configuration value(s) in 'C:\c' ([feats.f].enabled, [feats.f].time_activation_seconds)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "2" . P.Out,
		"apply [feats]¶f = {deep = {enabled = 1, more = 2}}", "1 rejected 0 migrated 1 outdated {} now feats.f.deep.enabled=1 | read I<migrated legacy boolean [feats.f.deep].enabled = 1; the next save persists it as canonical true/false.>.>" . P.Unknown . "[feats.f.deep].more); they remain untouched.> OK<v2 config applied (1 value(s)).> I<applied 1 legacy 0/1 boolean(s) with user intent; the next save persists them as canonical true/false.>1 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [feats]¶f = {deep = {enabled = 5}}", "0 rejected 0 migrated 0 outdated {feats.f.deep.enabled='its 'boolean'" . P.Fit . "} now | read" . P.Outdated . "[feats.f.deep].enabled)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out]
}

; The texts applied.
_ConfigLoading_Applied2() {
	P := ConfigLoadingPiece
	return ["apply [feats]¶f = {deep = 1}", "0 rejected 0 migrated 0 outdated {feats.f.deep='its 'feature'" . P.Fit . "} now | read" . P.Outdated . "[feats.f].deep)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [feats]¶f = 1", "0 rejected 0 migrated 0 outdated {feats.f='its 'feature'" . P.Fit . "} now | read" . P.Outdated . "[feats].f)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [feats.f]¶enabled = 1", "1 rejected 0 migrated 1 outdated {} now | read I<migrated legacy boolean [feats.f].enabled = 1; the next save persists it as canonical true/false.> OK<v2 config applied (1 value(s)).> I<applied 1 legacy 0/1 boolean(s) with user intent; the next save persists them as canonical true/false.>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [feats.f]¶deep = {enabled = true}", "1 " . P.Fine . " feats.f.deep.enabled=1 | read.> OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [feats.f.deep]¶enabled = 0", "1 rejected 0 migrated 1 outdated {} now | read I<migrated legacy boolean [feats.f.deep].enabled = 0; the next save persists it as canonical true/false.> OK<v2 config applied (1 value(s)).> I<applied 1 legacy 0/1 boolean(s) with user intent; the next save persists them as canonical true/false.>1 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [feats]¶f = {}", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [metrics]¶disabled_apps = ['A']", "0 rejected 0 migrated 0 outdated {metrics.disabled_apps='it would change the shape of a table setting'} now | read" . P.Outdated . "[metrics].disabled_apps)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [metrics]¶disabled_apps = [1]", "0 rejected 0 migrated 0 outdated {metrics.disabled_apps='its 'array'" . P.Fit . "} now | read" . P.Outdated . "[metrics].disabled_apps)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [metrics]¶disabled_apps = 1", "0 rejected 0 migrated 0 outdated {metrics.disabled_apps='its 'array'" . P.Fit . "} now | read" . P.Outdated . "[metrics].disabled_apps)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [[t]]¶yes = 1", "0 rejected 0 migrated 0 outdated {.t='this build reads no table array at this path'} now | read" . P.Outdated . "[].t)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [[t.list]]¶a = 1¶[[t.list]]¶a = 2", "0 rejected 0 migrated 0 outdated {t.list='this build reads no table array at this path'} now | read" . P.Outdated . "[t].list)" . P.Unread . " OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "2" . P.Skipped . "0" . P.Obsolete . "1" . P.Out,
		"apply [[t.unknown]]¶a = 1", "0 " . P.Fine . " | read" . P.Unknown . "[t].unknown); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [[nowhere]]¶a = 1", "0 " . P.Fine . " | read" . P.Unknown . "[].nowhere); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [[nowhere.x]]¶a = 1¶[[nowhere.y]]¶a = 1", "0 " . P.Fine . " | read W<Ignored 2 unused configuration key(s) in 'C:\c' ([nowhere].x, [nowhere].y); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 2" . P.Summary . "0" . P.Owned . "2" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [[_x]]¶a = 1", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [[hotstrings.terminators]]¶a = 1", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [[hotstrings.personal.l]]¶a = 1", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [[gestures.auto_configure_on_next_start]]¶a = 1", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [[ahk.x]]¶a = 1", "0 " . P.Fine . " | read OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "1" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		'apply ["a.b"]¶c = 1', "0 " . P.Fine . " | read" . P.Unknown . '["a.b"].c); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1' . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		'apply ["a.b"]¶c = 1¶[t]¶count = 9', "1 " . P.Fine . " t.count=9 | read" . P.Unknown . '["a.b"].c); they remain untouched.> OK<v2 config applied (1 value(s)).>1 applied, 0 rejected, 1' . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"apply [t]¶count = 2", "-1 rejected 1 migrated 0 outdated {} now | read E<Semantic configuration at 'C:\c' could not be admitted (disk); applying NOTHING.> |",
		"a file that cannot be read", "-1 " . P.Fine . " | read E<v2 config at 'C:\c' exists but could not be read — applying NOTHING and blocking config persistence so the defaults now in memory cannot overwrite it.>1 |",
		"a file that cannot be read, raising", "-1 " . P.Fine . " | read E<v2 config at 'C:\c' exists but could not be read — applying NOTHING and blocking config persistence so the defaults now in memory cannot overwrite it.>1 |",
		"at boot", "1 2{before='x',t.count='its 'number'" . P.Fit . "}1 |",
		"at boot, refused", "-1 3{before='x'} none |",
		"a setting that takes nothing", "0 2 | read W<v2 override failed for [t].count: no room.> W<v2 override failed for [t].wait: no room.> E<v2 config only partially applied (0 value(s), 2 rejected override(s)); this tree must not replace the original configuration.> I<Config summary for 'C:\c': 0 applied, 2 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0 outdated value(s) ignored.>"]
}

; The values each kind of setting takes.
_ConfigLoading_Values() {
	P := ConfigLoadingPiece
	return ["values of yes", "true as 1, false as 0, 0 as 0 migrated, 1 as 1 migrated, 2 outdated, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . P.TextsOut . ", " . P.ListsOut,
		"values of count", "true outdated, false outdated, 0 as 0, 1 as 1, 2 as 2, -1 as -1, 1.5 as ~1.5000, -0.5 as ~-0.5000, 100000000 as 100000000, " . P.TextsOut . ", " . P.ListsOut,
		"values of wait", "true outdated, false outdated, 0 as 0, 1 as 1, 2 as 2, -1 outdated, 1.5 as ~1.5000, -0.5 outdated, 100000000 as 100000000, " . P.TextsOut . ", " . P.ListsOut,
		"values of time_activation_seconds", "true outdated, false outdated, 0 as 0, 1 as 1, 2 as 2, -1 outdated, 1.5 as ~1.5000, -0.5 outdated, 100000000 outdated, " . P.TextsOut . ", " . P.ListsOut,
		"values of word", "true outdated, false outdated, 0 outdated, 1 outdated, 2 outdated, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . '"' . "on" . '"' . " as 'on', " . '"' . "ON" . '"' . " as 'ON', " . '"' . "1" . '"' . " as '1', " . '"' . "true" . '"' . " as 'true', " . P.ListsOut,
		"values of act", "true outdated, false outdated, 0 outdated, 1 outdated, 2 outdated, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . '"' . "on" . '"' . " as 'on', " . '"' . "ON" . '"' . " as 'ON', " . '"' . "1" . '"' . " as '1', " . '"' . "true" . '"' . " as 'true', " . P.ListsOut,
		"values of list", "true outdated, false outdated, 0 outdated, 1 outdated, 2 outdated, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . P.TextsOut . ", [] as [], [" . '"' . "A" . '"' . ", " . '"' . " b " . '"' . ", " . '""' . "] as ['A',' b ',''], [1] as [1], {} outdated, {x = 2} outdated, {y = 2} outdated |",
		"values of free", "true as 1, false as 0, 0 as 0, 1 as 1, 2 as 2, -1 as -1, 1.5 as ~1.5000, -0.5 as ~-0.5000, 100000000 as 100000000, " . '"' . "on" . '"' . " as 'on', " . '"' . "ON" . '"' . " as 'ON', " . '"' . "1" . '"' . " as '1', " . '"' . "true" . '"' . " as 'true', [] as [], [" . '"' . "A" . '"' . ", " . '"' . " b " . '"' . ", " . '""' . "] as ['A',' b ',''], [1] as [1], {} outdated, {x = 2} outdated, {y = 2} outdated |",
		"values of nothing", "true as 1, false as 0, 0 as 0, 1 as 1, 2 as 2, -1 as -1, 1.5 as ~1.5000, -0.5 as ~-0.5000, 100000000 as 100000000, " . '"' . "on" . '"' . " as 'on', " . '"' . "ON" . '"' . " as 'ON', " . '"' . "1" . '"' . " as '1', " . '"' . "true" . '"' . " as 'true', [] as [], [" . '"' . "A" . '"' . ", " . '"' . " b " . '"' . ", " . '""' . "] as ['A',' b ',''], [1] as [1], {} outdated, {x = 2} outdated, {y = 2} outdated |",
		"values of odd", "true as 1, false as 0, 0 as 0, 1 as 1, 2 as 2, -1 as -1, 1.5 as ~1.5000, -0.5 as ~-0.5000, 100000000 as 100000000, " . '"' . "on" . '"' . " as 'on', " . '"' . "ON" . '"' . " as 'ON', " . '"' . "1" . '"' . " as '1', " . '"' . "true" . '"' . " as 'true', [] as [], [" . '"' . "A" . '"' . ", " . '"' . " b " . '"' . ", " . '""' . "] as ['A',' b ',''], [1] as [1], {} outdated, {x = 2} outdated, {y = 2} outdated |",
		"values of table", "true outdated, false outdated, 0 outdated, 1 outdated, 2 outdated, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . P.TextsOut . ', [] outdated, ["A", " b ", ""] outdated, [1] outdated, {} as {}, {x = 2} as {x=2}, {y = 2} as {y=2} |',
		"values of switch", "true as 1, false as 0, 0 outdated, 1 outdated, 2 outdated, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . P.TextsOut . ", " . P.ListsOut,
		"values of words", "true outdated, false outdated, 0 outdated, 1 outdated, 2 outdated, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . '"' . "on" . '"' . " as 'on', " . '"' . "ON" . '"' . " as 'ON', " . '"' . "1" . '"' . " outdated, " . '"' . "true" . '"' . " outdated, " . P.ListsOut,
		"values of numbers", "true outdated, false outdated, 0 outdated, 1 as 1, 2 as 2, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . P.TextsOut . ", " . P.ListsOut,
		"values of halves", "true outdated, false outdated, 0 outdated, 1 outdated, 2 as 2, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . P.TextsOut . ", " . P.ListsOut,
		"values of zero", "true outdated, false outdated, 0 as 0, 1 outdated, 2 outdated, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . P.TextsOut . ", " . P.ListsOut,
		"values of one", "true outdated, false outdated, 0 outdated, 1 as 1, 2 outdated, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . P.TextsOut . ", " . P.ListsOut,
		"values of none", "true outdated, false outdated, 0 outdated, 1 outdated, 2 outdated, -1 outdated, 1.5 outdated, -0.5 outdated, 100000000 outdated, " . P.TextsOut . ", " . P.ListsOut]
}

; The names of sections and of parameters.
_ConfigLoading_Names() {
	P := ConfigLoadingPiece
	return ["section String a", "['a'] a|0| |",
		"section String a.b", "['a','b'] a.b|0| |",
		"section String  a . b ", "['a','b'] a.b|0| |",
		'section String "a b".c', "['a b','c'] a b.c|0| |",
		"section String 'a.b'.c", "['a.b','c'] |0| |",
		'section String "a\"b"', "['a" . '"' . "b'] a" . '"' . "b|0| |",
		'section String ""', "[''] |0| |",
		"section String ", "0 |0| |",
		"section String   ", "0 |0| |",
		"section String a.", "0 |0| |",
		"section String .a", "0 |0| |",
		"section String a..b", "0 |0| |",
		"section String a b", "0 |0| |",
		'section String "a', "0 |0| |",
		"section String a.'b", "0 |0| |",
		"section String é", "0 |0| |",
		"section Integer 5", "0 |0| |",
		"section String a-b_c.1", "['a-b_c','1'] a-b_c.1|0| |",
		"parameter gesture__left__open_url", "current 1 Gestures |",
		'apply [action_parameters]¶gesture__left__open_url = "x"', "0 " . P.Fine . " | read D<[action_parameters].gesture__left__open_url is owned by Gestures; Features apply skipped (x).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter gesture__up__open_url", "retired 0  |",
		'apply [action_parameters]¶gesture__up__open_url = "x"', "0 " . P.Fine . " | read W<Outdated configuration entry '[action_parameters].gesture__up__open_url' in 'C:\c' ignored (no gesture slot of this build has this name); it is offered for explicit cleanup.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter gesture__left__left_click", "unjudged 0  |",
		'apply [action_parameters]¶gesture__left__left_click = "x"', "0 " . P.Fine . " | read" . P.Unknown . "[action_parameters].gesture__left__left_click); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter gesture__left__nothing", "unjudged 0  |",
		'apply [action_parameters]¶gesture__left__nothing = "x"', "0 " . P.Fine . " | read" . P.Unknown . "[action_parameters].gesture__left__nothing); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter keyboard__ctrl_a__open_url", "current 1 Gestures |",
		'apply [action_parameters]¶keyboard__ctrl_a__open_url = "x"', "0 " . P.Fine . " | read D<[action_parameters].keyboard__ctrl_a__open_url is owned by Gestures; Features apply skipped (x).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter keyboard__ctrl_b__open_url", "retired 0  |",
		'apply [action_parameters]¶keyboard__ctrl_b__open_url = "x"', "0 " . P.Fine . " | read W<Outdated configuration entry '[action_parameters].keyboard__ctrl_b__open_url' in 'C:\c' ignored (no keyboard shortcut slot of this build has this name); it is offered for explicit cleanup.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter script__one__open_url", "current 1 Gestures |",
		'apply [action_parameters]¶script__one__open_url = "x"', "0 " . P.Fine . " | read D<[action_parameters].script__one__open_url is owned by Gestures; Features apply skipped (x).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter script__three__open_url", "retired 0  |",
		'apply [action_parameters]¶script__three__open_url = "x"', "0 " . P.Fine . " | read W<Outdated configuration entry '[action_parameters].script__three__open_url' in 'C:\c' ignored (no script chord slot of this build has this name); it is offered for explicit cleanup.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter tap_key__k1__open_url", "current 1 Gestures |",
		'apply [action_parameters]¶tap_key__k1__open_url = "x"', "0 " . P.Fine . " | read D<[action_parameters].tap_key__k1__open_url is owned by Gestures; Features apply skipped (x).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter tap_key__k9__open_url", "retired 0  |",
		'apply [action_parameters]¶tap_key__k9__open_url = "x"', "0 " . P.Fine . " | read W<Outdated configuration entry '[action_parameters].tap_key__k9__open_url' in 'C:\c' ignored (no number-row tap key of this build has this name); it is offered for explicit cleanup.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter combination__a__open_url", "unjudged 1 Gestures |",
		'apply [action_parameters]¶combination__a__open_url = "x"', "0 " . P.Fine . " | read D<[action_parameters].combination__a__open_url is owned by Gestures; Features apply skipped (x).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter tap_hold__a_b__open_url", "unjudged 1 Gestures |",
		'apply [action_parameters]¶tap_hold__a_b__open_url = "x"', "0 " . P.Fine . " | read D<[action_parameters].tap_hold__a_b__open_url is owned by Gestures; Features apply skipped (x).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter Gesture__left__open_url", "unjudged 0  |",
		'apply [action_parameters]¶Gesture__left__open_url = "x"', "0 " . P.Fine . " | read" . P.Unknown . "[action_parameters].Gesture__left__open_url); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter gesture__left__open_url ", "unjudged 0  |",
		'apply [action_parameters]¶gesture__left__open_url  = "x"', "0 " . P.Fine . " | read D<[action_parameters].gesture__left__open_url is owned by Gestures; Features apply skipped (x).> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "1" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter gesture____open_url", "retired 0  |",
		'apply [action_parameters]¶gesture____open_url = "x"', "0 " . P.Fine . " | read W<Outdated configuration entry '[action_parameters].gesture____open_url' in 'C:\c' ignored (no gesture slot of this build has this name); it is offered for explicit cleanup.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 0" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter open_url", "unjudged 0  |",
		'apply [action_parameters]¶open_url = "x"', "0 " . P.Fine . " | read" . P.Unknown . "[action_parameters].open_url); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter other__left__open_url", "unjudged 0  |",
		'apply [action_parameters]¶other__left__open_url = "x"', "0 " . P.Fine . " | read" . P.Unknown . "[action_parameters].other__left__open_url); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"parameter 5", "unjudged 0  |",
		'apply [action_parameters]¶5 = "x"', "0 " . P.Fine . " | read" . P.Unknown . "[action_parameters].5); they remain untouched.> OK<v2 config applied (0 value(s)).>0 applied, 0 rejected, 1" . P.Summary . "0" . P.Owned . "0" . P.Skipped . "0" . P.Obsolete . "0" . P.Out,
		"reported C:\1 gesture__up__open_url", "10 | W<Outdated configuration entry '[action_parameters].gesture__up__open_url' in 'C:\1' ignored (no gesture slot of this build has this name); it is offered for explicit cleanup.>",
		"reported C:\1 script__three__open_url", "10 | W<Outdated configuration entry '[action_parameters].script__three__open_url' in 'C:\1' ignored (no script chord slot of this build has this name); it is offered for explicit cleanup.>",
		"reported C:\2 script__three__open_url", "10 | W<Outdated configuration entry '[action_parameters].script__three__open_url' in 'C:\2' ignored (no script chord slot of this build has this name); it is offered for explicit cleanup.>",
		"reported C:\1 tap_key__k9__open_url", "10 | W<Outdated configuration entry '[action_parameters].tap_key__k9__open_url' in 'C:\1' ignored (no number-row tap key of this build has this name); it is offered for explicit cleanup.>",
		"reported C:\1 keyboard__ctrl_b__open_url", "10 | W<Outdated configuration entry '[action_parameters].keyboard__ctrl_b__open_url' in 'C:\1' ignored (no keyboard shortcut slot of this build has this name); it is offered for explicit cleanup.>",
		"reported  a", "raised ValueError A retired gesture parameter requires its configuration file and key. |",
		"reported C:\1 ", "raised ValueError A retired gesture parameter requires its configuration file and key. |",
		"reported 5 a", "raised ValueError A retired gesture parameter requires its configuration file and key. |",
		"reported C:\1 5", "raised ValueError A retired gesture parameter requires its configuration file and key. |"]
}

; The catalogues others publish.
_ConfigLoading_Slots() {
	P := ConfigLoadingPiece
	return ["script slots before any is published", "0 |",
		"tap slots before any is published", "0 |",
		"gesture slots, a number", "raised ValueError gestures: invalid published slot catalogue |",
		"keyboard slots, a number", "raised ValueError config_binding_identity: invalid native keyboard catalogue |",
		"gesture slots, a text", "raised ValueError gestures: invalid published slot catalogue |",
		"keyboard slots, a text", "0unjudged |",
		"gesture slots, an empty name", "raised ValueError gestures: invalid published slot catalogue |",
		"keyboard slots, an empty name", "raised ValueError config_binding_identity: invalid native keyboard catalogue |",
		"gesture slots, good", "{prefix='gesture__',slots={left=1}} |",
		"keyboard slots, good", "{prefix='keyboard__',slots={left=1}}current |",
		"gesture slots, none", "raised ValueError gestures: invalid published slot catalogue |",
		"keyboard slots, none", "raised ValueError config_binding_identity: invalid native keyboard catalogue |",
		"gesture slots, twice", "raised ValueError gestures: invalid published slot catalogue |",
		"keyboard slots, twice", "raised ValueError config_binding_identity: invalid native keyboard catalogue |",
		"gesture slots, two cases", "{prefix='gesture__',slots={A=1,a=1}} |",
		"keyboard slots, two cases", "{prefix='keyboard__',slots={A=1,a=1}}retired |",
		"gesture slots, two parts", "raised ValueError gestures: invalid published slot catalogue |",
		"keyboard slots, two parts", "raised ValueError config_binding_identity: invalid native keyboard catalogue |",
		"gesture slots, with a hole", "raised UnsetError This local variable has not been assigned a value. at  [Slot] |",
		"script slots, nothing", "{prefix='script__',slots={one=1,two=1}} current |",
		"tap slots, nothing", "{prefix='tap_key__',slots={k1=1,k2=1}} current |",
		"script slots, nobody", "raised ValueError script chords: " . P.Receipt,
		"tap slots, nobody", "raised ValueError tap keys: " . P.Receipt,
		"script slots, no source", "raised ValueError script chords: " . P.Receipt,
		"tap slots, no source", "raised ValueError tap keys: " . P.Receipt,
		"tap slots, no scan source", "raised ValueError tap keys: " . P.Receipt,
		"tap slots, no scans", "raised ValueError tap keys: " . P.Receipt,
		"tap slots, scans that are none", "raised ValueError tap keys: " . P.Receipt,
		"tap slots, scans of any case", "{prefix='tap_key__',slots={k1=1,k2=1}} current |",
		"tap slots, another scan", "0 unjudged |",
		"tap slots, a scan less", "0 unjudged |",
		"tap slots, another scan name", "0 unjudged |",
		"script slots, no catalogue", "raised ValueError script chords: " . P.Receipt,
		"tap slots, no catalogue", "raised ValueError tap keys: " . P.Receipt,
		"script slots, another source", "0 unjudged |",
		"tap slots, another source", "0 unjudged |",
		"tap slots, another scan source", "0 unjudged |",
		"script slots, a catalogue that is none", "raised ValueError script chords: " . P.Receipt,
		"tap slots, a catalogue that is none", "raised ValueError config_binding_identity: invalid published tap-key catalogue |",
		"script slots, no prefix", "raised ValueError script chords: " . P.Receipt,
		"tap slots, no prefix", "raised ValueError config_binding_identity: invalid published tap-key catalogue |",
		"script slots, another prefix", "raised ValueError script chords: " . P.Receipt,
		"tap slots, another prefix", "raised ValueError config_binding_identity: invalid published tap-key catalogue |",
		"script slots, no slots", "raised ValueError script chords: " . P.Receipt,
		"tap slots, no slots", "raised ValueError config_binding_identity: invalid published tap-key catalogue |",
		"script slots, slots that are none", "raised ValueError script chords: " . P.Receipt,
		"tap slots, slots that are none", "raised ValueError config_binding_identity: invalid published tap-key catalogue |",
		"script slots, slots of any case", "0 unjudged |",
		"tap slots, slots of any case", "0 unjudged |",
		"script slots, a slot less", "0 unjudged |",
		"tap slots, a slot less", "0 unjudged |",
		"script slots, another slot", "0 unjudged |",
		"tap slots, another slot", "0 unjudged |"]
}

; The values as they are written.
_ConfigLoading_Raw() {
	return ["value 'a'", "'a' |",
		"value  'a' ", "'a' |",
		"value '", "''' |",
		"value ''", "'' |",
		"value {a = 'b'}", "{a='b'} |",
		"value [1, 'b', [true]]", "[1,'b',[1]] |",
		"value [1", "'[1' |",
		"value 1]", "'1]' |",
		"value [", "'[' |",
		"value []", "[] |",
		'value "x"', "'x' |",
		"value 1.5", "~1.5000 |",
		"value 'a", "''a' |",
		"value a'", "'a'' |",
		"in the log 1", "1 |",
		"in the log 2", "x |",
		"in the log 3", "<Array:2> |",
		"in the log 4", "<Map:1> |",
		"in the log 5", "<Knobs> |"]
}

_ConfigLoading_All() {
	Expected := _ConfigLoading_Applied1()
	Expected.Push(_ConfigLoading_Applied2()*)
	Expected.Push(_ConfigLoading_Values()*)
	Expected.Push(_ConfigLoading_Names()*)
	Expected.Push(_ConfigLoading_Slots()*)
	Expected.Push(_ConfigLoading_Raw()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\text\config_loading_body.ahk"))
}
Test("configuration loading: each value is taken, refused or left to its owner by its own rule (config-loading)", _ConfigLoading_All)
