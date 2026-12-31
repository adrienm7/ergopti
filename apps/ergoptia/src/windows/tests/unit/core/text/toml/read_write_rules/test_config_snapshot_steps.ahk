; tests/unit/core/text/toml/read_write_rules/test_config_snapshot_steps.ahk

; ==============================================================================
; MODULE: Configuration Snapshot
; DESCRIPTION:
; What the driver holds of a configuration text, when it reads the file again and
; what it does of a file it may not or cannot read (config_snapshot_body.ahk). A
; line is what it holds, the marks it leaves, then what it asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class ConfigSnapshotPiece {
	static NoWitness := "The genuine configuration constructor did not admit this source"
	static NoBytes := "Configuration source could not be read"

	; @param Reason {String} Why the file was refused, as the log says it.
	static Refused(Reason) => " could not be admitted at boot (" . Reason . "); defaults cannot be persisted in this session.>"
	static Whole := "config.snapshot_read admit exists read toml.document_parse still(20,1) toml.document_parse"
	static Kept := "{ui={theme='dark'}}"
	static NoArrays := " arrays skipped 0 |"
	static Unadmitted := "config.snapshot_read admit consume_read_failure"
	static Replaced := "refused The native configuration snapshot callable was replaced | | config.snapshot_read"
	static Constructor := "refused The genuine configuration constructor did not admit this source |"
}

; The texts decoded.
_ConfigSnapshot_Decoded() {
	P := ConfigSnapshotPiece
	return ["decode ", "{} rows" . P.NoArrays,
		"a new process", "0 0 |",
		"decode a = 1", "{={a=1}} rows |a=1/1/1" . P.NoArrays,
		"decode extra = {x = 1}", "{extra={x=1}} rows extra|x=1/1/1" . P.NoArrays,
		'decode [ui]¶theme = "dark" # c¶size = 4', "{ui={size=4,theme='dark'}} rows ui|theme='dark'/'dark'/" . '"' . "dark" . '"' . " ui|size=4/4/4" . P.NoArrays,
		"decode ui.size = 4", "{ui={size=4}} rows ui|size=4/4/4" . P.NoArrays,
		"decode ui = {size = 4, more = {x = 1}}", "{ui={more={x=1},size=4}} rows ui|more={x=1}/{x=1}/{x = 1}/{x='1'} ui|size=4/4/4" . P.NoArrays,
		"decode ui = {size = {x = 1}}", "{ui={size={x=1}}} rows ui|size={x=1}/{x=1}/{x = 1}/{x='1'}" . P.NoArrays,
		"decode [ui]¶size = {x = 1}", "{ui={size={x=1}}} rows ui|size={x=1}/{x=1}/{x = 1}/{x='1'}" . P.NoArrays,
		"decode [llm]¶navigation = {on = false}", "{llm.navigation={on=0}} rows llm.navigation|on=0/no/false" . P.NoArrays,
		"decode llm = {navigation = {on = false, n = 1}}", "{llm.navigation={n=1,on=0}} rows llm.navigation|n=1/1/1 llm.navigation|on=0/no/false" . P.NoArrays,
		"decode [llm.navigation]¶on = false", "{llm.navigation={on=0}} rows llm.navigation|on=0/no/false" . P.NoArrays,
		"decode [llm]¶other = {a = {b = true}}", "{llm={other={a={b=1}}}} rows llm|other={a={b=1}}/{a={b=yes}}/{a = {b = true}}/{a={b='true'}}" . P.NoArrays,
		"decode [hotstrings]¶terminators = {a = 1}", "{hotstrings={terminators={a=1}}} rows hotstrings|terminators={a=1}/{a=1}/{a = 1}/{a='1'}" . P.NoArrays,
		"decode hotstrings = {terminators = {a = 1}}", "{hotstrings={terminators={a=1}}} rows hotstrings|terminators={a=1}/{a=1}/{a = 1}/{a='1'}" . P.NoArrays,
		"decode [hotstrings]¶personal = {mine = {a = true}}", "{hotstrings={personal={mine={a=1}}}} rows hotstrings|personal={mine={a=1}}/{mine={a=yes}}/{mine = {a = true}}/{mine={a='true'}}" . P.NoArrays,
		"decode [hotstrings.personal]¶mine = {a = true}", "{hotstrings.personal.mine={a=1}} rows hotstrings.personal.mine|a=1/yes/true" . P.NoArrays,
		"decode [hotstrings.personal.mine]¶a = {b = 1}", "{hotstrings.personal.mine.a={b=1}} rows hotstrings.personal.mine.a|b=1/1/1" . P.NoArrays,
		"decode [hotstrings.other]¶mine = {a = true}", "{hotstrings.other={mine={a=1}}} rows hotstrings.other|mine={a=1}/{a=yes}/{a = true}/{a='true'}" . P.NoArrays,
		"decode [[ui]]¶size = 1¶[[ui]]¶size = 2", "{} rows arrays |ui=[{size=1},{size=2}]/[{size=1},{size=2}]/[{size = 1}, {size = 2}] skipped 2 |",
		"decode [[ui.l]]¶a = 1¶[ui.l.b]¶c = 1¶[[ui.l]]¶a = 2", "{} rows arrays ui|l=[{a=1,b={c=1}},{a=2}]/[{a=1,b={c=1}},{a=2}]/[{a = 1, b = {c = 1}}, {a = 2}] skipped 3 |",
		"decode [[l]]¶[[l.m]]¶a = 1", "{} rows arrays |l=[{m=[{a=1}]}]/[{m=[{a=1}]}]/[{m = [{a = 1}]}] skipped 1 |",
		"decode  [[l]]¶a = [1, {b = true}]", "{} rows arrays |l=[{a=[1,{b=1}]}]/[{a=[1,{b=yes}]}]/[{a = [1, {b = true}]}] skipped 1 |",
		"decode [[l]]", "{} rows arrays |l=[{}]/[{}]/[{}] skipped 0 |",
		'decode ["a.b"]¶c = 1', '{"a.b"={c=1}} rows "a.b"|c=1/1/1' . P.NoArrays,
		'decode ["a.b"]¶c = {d = 1}', "{" . '"' . "a.b" . '"' . "={c={d=1}}} rows " . '"' . "a.b" . '"' . "|c={d=1}/{d=1}/{d = 1}/{d='1'}" . P.NoArrays,
		'decode [ui]¶"" = {x = 1}', "{ui={={x=1}}} rows ui|={x=1}/{x=1}/{x = 1}/{x='1'}" . P.NoArrays,
		"decode [ui]¶list = [1, true, {a = 1}]", "{ui={list=[1,1,{a=1}]}} rows ui|list=[1,1,{a=1}]/[1,yes,{a=1}]/[1, true, {a = 1}]" . P.NoArrays,
		"decode ui.a = 1¶[ui.b]¶c = 1", "{ui={a=1},ui.b={c=1}} rows ui|a=1/1/1 ui.b|c=1/1/1" . P.NoArrays,
		'decode ["ui"]¶"size" = 4', "{ui={size=4}} rows ui|size=4/4/4" . P.NoArrays,
		"decode [UI]¶size = 1¶[ui]¶size = 2", "{UI={size=1},ui={size=2}} rows UI|size=1/1/1 ui|size=2/2/2" . P.NoArrays,
		'decode [ui]¶"a b" = 1', "{ui={a b=1}} rows ui|a b=1/1/1" . P.NoArrays,
		"decode ui = {}", "{} rows" . P.NoArrays,
		"decode [ui]", "{} rows" . P.NoArrays,
		"decode [ui]¶theme = {}", "{ui={theme={}}} rows ui|theme={}/{}/{}/{}" . P.NoArrays,
		"decode deep = {er = {x = 1}}", "{deep.er={x=1}} rows deep.er|x=1/1/1" . P.NoArrays,
		'decode "llm.navigation" = {n = 1}', "{={llm.navigation={n=1}}} rows |llm.navigation={n=1}/{n=1}/{n = 1}/{n='1'}" . P.NoArrays,
		"decode 'ui' = {n = 1}", "{ui={n=1}} rows ui|n=1/1/1" . P.NoArrays,
		"decode a = 1¶a = 2", "raised ValueError Duplicate TOML semantic assignment |",
		"decode a", "{} rows" . P.NoArrays,
		'decode llm = {navigation = {on = "x"}, "a.b" = 2}', "{llm={a.b=2},llm.navigation={on='x'}} rows llm|a.b=2/2/2 llm.navigation|on='x'/'x'/" . '"' . "x" . '"' . P.NoArrays]
}

; The file read, then read again after something changed.
_ConfigSnapshot_Read() {
	P := ConfigSnapshotPiece
	return ["parse", P.Kept . " | kept cached text | " . P.Whole . " forget!",
		"parse during another read", "0 | kept cached text | " . P.Whole . " forget!",
		"parse without a cache of texts", P.Kept . " | kept cached | " . P.Whole,
		"parse a missing file", "{} | kept cached text | config.snapshot_read admit exists toml.document_parse still(0,0) toml.document_parse forget!",
		"parse a missing file nobody admits", "{} | boot failed | config.snapshot_read admit exists toml.document_parse still(0,0) E<Configuration at 'C:\3.toml'" . P.Refused("The configuration absence lost its native source admission"),
		"parse without admission, Integer 0", "{} | boot failed | " . P.Unadmitted . " E<Configuration at 'C:\4.toml'" . P.Refused(P.NoWitness),
		"parse without admission, Integer 1", "{} | failed boot failed | " . P.Unadmitted . " E<Configuration at 'C:\5.toml'" . P.Refused(P.NoWitness),
		"parse without admission, Integer 2", "{} | failed unreadable boot failed | " . P.Unadmitted . " E<Configuration at 'C:\6.toml'" . P.Refused(P.NoWitness),
		"parse without admission, String 1", "{} | boot failed | " . P.Unadmitted . " E<Configuration at 'C:\7.toml'" . P.Refused(P.NoWitness),
		"parse without admission, Integer 3", "{} | boot failed | " . P.Unadmitted . " E<Configuration at 'C:\8.toml'" . P.Refused(P.NoWitness),
		"parse raising", "{} | failed unreadable boot failed | config.snapshot_read admit exists read exists E<Configuration at 'C:\9.toml'" . P.Refused(P.NoBytes),
		"parse raising as it goes", "{} | failed boot failed | config.snapshot_read admit exists read exists E<Configuration at 'C:\10.toml'" . P.Refused(P.NoBytes),
		"parse a file changed", "{} | boot failed | config.snapshot_read admit exists read toml.document_parse still(20,1) E<Configuration at 'C:\11.toml'" . P.Refused("The configuration read lost its native source admission"),
		"parse what cannot be read", "{} | boot failed | config.snapshot_read admit exists read toml.document_parse E<Configuration at 'C:\12.toml'" . P.Refused("Duplicate TOML semantic assignment"),
		"parse after a failure", P.Kept . " | kept cached text | " . P.Whole . " forget!",
		"read", P.Kept . " | | " . P.Whole,
		"read a missing file", "{} absent | | config.snapshot_read admit exists toml.document_parse still(0,0) toml.document_parse",
		"read a missing file nobody admits", "refused The configuration absence lost its native source admission | | config.snapshot_read admit exists toml.document_parse still(0,0)",
		"read without admission, Integer 0", P.Constructor . " | " . P.Unadmitted,
		"read without admission, Integer 1", P.Constructor . " failed | " . P.Unadmitted,
		"read without admission, Integer 2", P.Constructor . " failed unreadable | " . P.Unadmitted,
		"read without admission, String 1", P.Constructor . " | " . P.Unadmitted,
		"read without admission, Integer 3", P.Constructor . " | " . P.Unadmitted,
		"read raising", "refused Configuration source could not be read | failed unreadable | config.snapshot_read admit exists read exists",
		"read raising as it goes", "refused Configuration source could not be read | failed | config.snapshot_read admit exists read exists",
		"read a file changed", "refused The configuration read lost its native source admission | | config.snapshot_read admit exists read toml.document_parse still(20,1)",
		"read what cannot be read", "refused Duplicate TOML semantic assignment | | config.snapshot_read admit exists read toml.document_parse",
		"read after a failure", P.Kept . " | | " . P.Whole,
		"parse, writes refused already", "before | boot failed | " . P.Unadmitted . " E<Configuration at 'C:\27.toml'" . P.Refused(P.NoWitness),
		"parse, writes refused", "the boot semantic source could not be admitted | boot failed | " . P.Unadmitted . " E<Configuration at 'C:\28.toml'" . P.Refused(P.NoWitness),
		"parse, unreadable", " | failed unreadable boot failed | config.snapshot_read admit exists read exists E<Configuration at 'C:\29.toml'" . P.Refused(P.NoBytes),
		"read again after nothing", "1kept | kept cached text | config.snapshot_read still(20,1)",
		"read again after the shadow", "0 | cached text | " . P.Whole,
		"read again after the document", "0 | cached text | " . P.Whole,
		"read again after no snapshot", "0 | cached text | " . P.Whole,
		"read again after another snapshot", "0 | cached text | " . P.Whole,
		"read again after no cache", "0 | text | " . P.Whole,
		"read again after another cache", "0 | cached text | " . P.Whole,
		"read again after no text", "0 | cached | " . P.Whole,
		"read again after another text", "0 | cached text | " . P.Whole,
		"read again after another case of text", "0 | cached text | " . P.Whole,
		"read again after a text cut by a NUL", "0 | cached text | " . P.Whole,
		"read again, the file changed", "0 | cached text | config.snapshot_read still(20,1) admit exists read toml.document_parse still(20,1) toml.document_parse",
		"read again, the journal raising", "0 | cached text | config.snapshot_read still(20,1) admit exists read toml.document_parse still(20,1) toml.document_parse",
		"read with ConfigTomlDecodeSnapshot replaced", P.Replaced,
		"read with ConfigMigrateBoot replaced", P.Replaced,
		"read with _ConfigTomlSnapshotEqual replaced", P.Replaced,
		"read a missing file twice", "{} | kept cached text | config.snapshot_read admit exists toml.document_parse still(0,0) toml.document_parse forget! config.snapshot_read still(0,0) forget!"]
}

; The values asked before the settings are loaded.
_ConfigSnapshot_Boot() {
	P := ConfigSnapshotPiece
	return ["boot value after nothing", '1 dark; 1 3; 010 | kept cached text | config.snapshot_read still(20,1) fits(ui.theme,"dark") config.snapshot_read still(20,1)',
		"boot value after no file name", "0 none; 0 none; 010 | kept cached text |",
		"boot value after another file", "0 none; 0 none; 010 | kept cached text |",
		"boot value after another cache", "0 none; 0 none; 010 | kept cached text |",
		"boot value after no snapshot", "0 none; 0 none; 010 | cached text |",
		"boot value after a snapshot of another cache", "0 none; 0 none; 010 | kept cached text |",
		"boot value after a stretch", '1 dark; 1 3; 110 | kept cached text | config.snapshot_read still(20,1) fits(ui.theme,"dark") config.snapshot_read still(20,1)',
		"boot value after a stretch and another snapshot", '1 dark; 1 3; 110 | kept cached text | config.snapshot_read still(20,1) fits(ui.theme,"dark") config.snapshot_read still(20,1)',
		"boot value of a file changed", "refused The early configuration reader lost its admitted cache | cached text | config.snapshot_read still(20,1) admit exists read toml.document_parse still(20,1) toml.document_parse",
		"boot value that does not fit", '1 light; 1 3; 010 | kept cached text | config.snapshot_read still(20,1) fits(ui.theme,"dark") config.snapshot_read still(20,1)',
		"boot value of theme", "1light | |",
		"boot value of bare", "refused Missing required feature manifest default: ui.bare | |",
		"boot value of nobody", "refused Missing required feature manifest default: ui.nobody | |",
		"served after nothing", "11 | kept cached text | config.snapshot_read still(20,1)",
		"served after the stretch ended", "11 | kept cached text | config.snapshot_read still(20,1) config.snapshot_read still(20,1)",
		"served after another file", "11 | kept cached text | config.snapshot_read still(20,1) config.snapshot_read still(20,1)",
		"served after another snapshot", "00 | cached text | " . P.Whole . " " . P.Whole,
		"served after no snapshot", "00 | cached text | " . P.Whole . " " . P.Whole,
		"served after another cache", "00 | cached text | " . P.Whole . " " . P.Whole,
		"served after no cache", "00 | text | " . P.Whole . " " . P.Whole,
		"served after no memory", "11 | kept cached text | config.snapshot_read still(20,1)",
		"release of a file nobody reads", "00 | kept cached text | config.snapshot_read still(20,1)",
		"release of a file lost", "1 | kept cached text | config.snapshot_read still(20,1)"]
}

; The same text decoded once, and the document of a source.
_ConfigSnapshot_Shared() {
	return ["shared", "{={a=1}}{={a=2}}{={a=1}}{={a=3}}{={a=4}}{={a=5}}{={a=1}}{={A=1}} | | config.snapshot_shared_miss toml.document_parse config.snapshot_shared_miss toml.document_parse config.snapshot_shared_hit config.snapshot_shared_miss toml.document_parse config.snapshot_shared_miss toml.document_parse config.snapshot_shared_miss toml.document_parse config.snapshot_shared_miss toml.document_parse config.snapshot_shared_miss toml.document_parse",
		"shared of a number", "refused Configuration source must be a String | |",
		"source of a number", "refused Configuration source must be a String | |",
		"source after nothing", "1 | kept cached text |",
		"source after another file", "0 | kept cached text |",
		"source after another cache", "0 | kept cached text |",
		"source after no cache", "0 | kept text |",
		"source after another text", "0 | kept cached text |",
		"source after a damaged text", "0 | kept cached text |"]
}

; Which values are the same, and who read.
_ConfigSnapshot_Same() {
	P := ConfigSnapshotPiece
	return ["who read", "{Asker<Askers=1}{} | | " . P.Whole,
		"same as 1", " 1 |",
		"same as 2", " 2 |",
		"same as 1.0", " 1.0 |",
		"same as '1'", " '1' |",
		"same as 'a'", " 'a' |",
		"same as 'A'", " 'A' |",
		"same as yes", " yes |",
		"same as no", " no |",
		"same as marked yes", " |",
		"same as {}", " {} |",
		"same as {a=1}", " {a=1} |",
		"same as {a=1} any case", " {a=1} any case |",
		"same as {A=1} any case", " {A=1} any case |",
		"same as {a=2}", " {a=2} |",
		"same as {a='1'}", " {a='1'} |",
		"same as {a='x'}", " {a='x'} |",
		"same as {a='X'}", " {a='X'} |",
		"same as {b=1}", " {b=1} |",
		"same as {a=1,b=1}", " {a=1,b=1} |",
		"same as {a=[1]}", " {a=[1]} |",
		"same as {a=[2]}", " {a=[2]} |",
		"same as marked {}", " |",
		"same as other {}", " |",
		"same as []", " [] |",
		"same as [1]", " [1] |",
		"same as [2]", " [2] |",
		"same as ['1']", " ['1'] |",
		"same as ['x']", " ['x'] |",
		"same as ['X']", " ['X'] |",
		"same as [1,1]", " [1,1] |",
		"same as [1,]", " |",
		"same as [[1]]", " [[1]] |",
		"same as [[2]]", " [[2]] |",
		"same as marked []", " |",
		"same as other []", " |",
		"same as (a:1)", " (a:1) |",
		"same as (a:2)", " (a:2) |",
		"same as (b:1)", " (b:1) |",
		"same as (a:1,b:1)", " (a:1,b:1) |",
		"same as (lazy)", " |",
		"same as (a:[1])", " (a:[1]) |",
		"same as (a:[2])", " (a:[2]) |",
		"made twice", "1000100 |",
		"readers counted", "{a=3,b=2}{} | |",
		"foreign settings", "{category_enabled={autocorrection='FeatureState',distances_reduction='FeatureState',magic_key='FeatureState',rolls='FeatureState',sfbs_reduction='FeatureState'},gestures={auto_configure_on_next_start='Gestures'},hotstrings={terminator_consume='TerminatorRecords',terminator_states='TerminatorRecords',terminators='TerminatorRecords'},llm={api_entry_id='LLMMenu',ollama_port='LLMMenu'},llm.navigation={nav_modifiers='LLMMenu'},llm.trigger={disabled_apps='LLMMenu'},personal_editor={close_on_add='PersonalEditor',default_section='PersonalEditor',side_form='PersonalEditor',view='PersonalEditor'}} | |",
		"read again after a refusal under another spelling", "0 | cached text | " . P.Unadmitted . " " . P.Whole,
		"two values for one place", "refused Configuration paths alias one native cache slot | |"]
}

_ConfigSnapshot_All() {
	Expected := _ConfigSnapshot_Decoded()
	Expected.Push(_ConfigSnapshot_Read()*)
	Expected.Push(_ConfigSnapshot_Boot()*)
	Expected.Push(_ConfigSnapshot_Shared()*)
	Expected.Push(_ConfigSnapshot_Same()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\text\config_snapshot_body.ahk"))
}
Test("configuration snapshot: a file read once is served until anything of it changes (config-snapshot-steps)", _ConfigSnapshot_All)
