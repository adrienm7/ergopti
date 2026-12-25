; tests/unit/core/text/toml/steps/test_toml_reading_steps.ahk

; ==============================================================================
; MODULE: TOML Reading
; DESCRIPTION:
; TOML texts read one after another, right and wrong, by the document reader
; (toml_reading_body.ahk, whose texts are toml_documents.txt: ¶ is a line break). A
; line is what the document holds, then the records of its keys, then its lines.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class TomlReadingPiece {
	static Closed := "refused, TOML assignment extends a closed namespace"
	static Again := "refused, Duplicate or closed TOML table namespace"
	static Unended := "refused, Unterminated TOML document record"
	static Member := "refused, Empty TOML inline table member"
}

; Values alone, what is no text, and what is counted.
_TomlReading_Alone() {
	return ["a number as a document", "refused, TypeError, TOML document source must be a String",
		"a number as a shared document", "refused, TypeError, TOML document source must be a String",
		"value 1 between breaks", "1",
		'value "x" between breaks', "'x'",
		"value [1, 2] between breaks", "[1, 2]",
		"value {a = 1} between breaks", "{a=1}",
		"value true between breaks", "yes",
		"value +5 between breaks", "5",
		"value 1 between returns", "1",
		'value "x" between returns', "'x'",
		"value [1, 2] between returns", "[1, 2]",
		"value {a = 1} between returns", "{a=1}",
		"value true between returns", "yes",
		"value +5 between returns", "5",
		"value 1 between spaces", "1",
		'value "x" between spaces', "'x'",
		"value [1, 2] between spaces", "[1, 2]",
		"value {a = 1} between spaces", "{a=1}",
		"value true between spaces", "yes",
		"value +5 between spaces", "5",
		"value 1 between tabs", "1",
		'value "x" between tabs', "'x'",
		"value [1, 2] between tabs", "[1, 2]",
		"value {a = 1} between tabs", "{a=1}",
		"value true between tabs", "yes",
		"value +5 between tabs", "5",
		"counted <>", "toml.document_parse+1 toml.document_chars+0 toml.document_slow_steps+0",
		"counted <a = 1>", "toml.document_parse+1 toml.document_chars+5 toml.document_slow_steps+0",
		'counted <a = "x\\"y" # c>', "toml.document_parse+1 toml.document_chars+14 toml.document_slow_steps+5",
		"counted <a = [1, {b = 'c'}]\n[t]>", "toml.document_parse+1 toml.document_chars+22 toml.document_slow_steps+20",
		"counted twice", "toml.document_shared_miss+1 toml.document_parse+1 toml.document_chars+5 toml.document_slow_steps+0 toml.document_shared_hit+1"]
}

; Numbers, truths and texts.
_TomlReading_Scalars1() {
	P := TomlReadingPiece
	return ["a = 1", "{a=1} | a:1 | a<a = 1>",
		"a = -1", "{a=-1} | a:-1 | a<a = -1>",
		"a = +1", "{a=1} | a:+1 | a<a = +1>",
		"a = 1_000", "{a=1000} | a:1_000 | a<a = 1_000>",
		"a = 1__0", "{a='1__0'} | a:1__0 | a<a = 1__0>",
		"a = _1", "{a='_1'} | a:_1 | a<a = _1>",
		"a = 1_", "{a='1_'} | a:1_ | a<a = 1_>",
		"a = 0xff", "{a=255} | a:0xff | a<a = 0xff>",
		"a = 0xFF_FF", "{a=65535} | a:0xFF_FF | a<a = 0xFF_FF>",
		"a = 0o17", "{a=15} | a:0o17 | a<a = 0o17>",
		"a = 0o18", "{a='0o18'} | a:0o18 | a<a = 0o18>",
		"a = 0b101", "{a=5} | a:0b101 | a<a = 0b101>",
		"a = 0b102", "{a='0b102'} | a:0b102 | a<a = 0b102>",
		"a = 0x", "{a='0x'} | a:0x | a<a = 0x>",
		"a = 0xG", "{a='0xG'} | a:0xG | a<a = 0xG>",
		"a = 0x7fffffffffffffff", "{a='0x7fffffffffffffff'} | a:0x7fffffffffffffff | a<a = 0x7fffffffffffffff>",
		"a = 0x3fffffffffffffff", "{a='0x3fffffffffffffff'} | a:0x3fffffffffffffff | a<a = 0x3fffffffffffffff>",
		"a = 9223372036854775807", "{a=9223372036854775807} | a:9223372036854775807 | a<a = 9223372036854775807>",
		"a = 1234567890123456789_0", "{a='1234567890123456789_0'} | a:1234567890123456789_0 | a<a = 1234567890123456789_0>",
		"a = 123456789012345678", "{a=123456789012345678} | a:123456789012345678 | a<a = 123456789012345678>",
		"a = +123456789012345678", "{a=123456789012345678} | a:+123456789012345678 | a<a = +123456789012345678>",
		"a = +1234567890123456789", "{a='+1234567890123456789'} | a:+1234567890123456789 | a<a = +1234567890123456789>",
		"a = 01", "{a=1} | a:01 | a<a = 01>",
		"a = 1.5", "{a=~1.5} | a:1.5 | a<a = 1.5>",
		"a = -0.0", "{a=~-0.0} | a:-0.0 | a<a = -0.0>",
		"a = 1e3", "{a=~1000.0} | a:1e3 | a<a = 1e3>",
		"a = 1.", "{a='1.'} | a:1. | a<a = 1.>",
		"a = .5", "{a='.5'} | a:.5 | a<a = .5>",
		"a = 1_0.2_5", "{a='1_0.2_5'} | a:1_0.2_5 | a<a = 1_0.2_5>",
		"a = 6.02e+23", "{a=~6.02e+23} | a:6.02e+23 | a<a = 6.02e+23>",
		"a = inf", "{a='inf'} | a:inf | a<a = inf>",
		"a = nan", "{a='nan'} | a:nan | a<a = nan>",
		"a = true", "{a=yes} | a:true | a<a = true>",
		"a = false", "{a=no} | a:false | a<a = false>",
		"a = True", "{a=yes} | a:True | a<a = True>",
		"a = truefalse", "{a='truefalse'} | a:truefalse | a<a = truefalse>",
		'a = "x"', "{a='x'} | a:" . '"' . "x" . '"' . " | a<a = " . '"' . "x" . '"' . ">",
		'a = ""', "{a=''} | a:" . '""' . " | a<a = " . '""' . ">",
		'a = "x"y', "{a='" . '"' . "x" . '"' . "y'} | a:" . '"' . "x" . '"' . "y | a<a = " . '"' . "x" . '"' . "y>",
		'a = "x\\ny"', "{a='x\ny'} | a:" . '"' . "x\\ny" . '"' . " | a<a = " . '"' . "x\\ny" . '"' . ">",
		'a = "x\\"y"', "{a='x" . '"' . "y'} | a:" . '"' . "x\\" . '"' . "y" . '"' . " | a<a = " . '"' . "x\\" . '"' . "y" . '"' . ">",
		'a = "x\\\\"', "{a='x\\'} | a:" . '"' . "x\\\\" . '"' . " | a<a = " . '"' . "x\\\\" . '"' . ">",
		'a = "\\u00e9"', "{a='é'} | a:" . '"' . "\\u00e9" . '"' . " | a<a = " . '"' . "\\u00e9" . '"' . ">",
		'a = "\\U0001F600"', "{a='😀'} | a:" . '"' . "\\U0001F600" . '"' . " | a<a = " . '"' . "\\U0001F600" . '"' . ">",
		'a = "\\q"', "{a='q'} | a:" . '"' . "\\q" . '"' . " | a<a = " . '"' . "\\q" . '"' . ">",
		'a = "x', P.Unended,
		'a = x"', P.Unended,
		'a = "a # b" # c', "{a='a # b'} | a:" . '"' . "a # b" . '"' . " | a<a = " . '"' . "a # b" . '"' . " # c>",
		"a = 'x\\ny'", "{a='x\\ny'} | a:'x\\ny' | a<a = 'x\\ny'>",
		"a = ''", "{a=''} | a:'' | a<a = ''>",
		"a = 'it''s'", "{a='it''s'} | a:'it''s' | a<a = 'it''s'>",
		"a = 'x", P.Unended,
		"a = " . '"' . "a'b" . '"', "{a='a'b'} | a:" . '"' . "a'b" . '"' . " | a<a = " . '"' . "a'b" . '"' . ">",
		"a = 'a" . '"' . "b'", "{a='a" . '"' . "b'} | a:'a" . '"' . "b' | a<a = 'a" . '"' . "b'>",
		'a = "tab→in"', "{a='tab\tin'} | a:" . '"' . "tab\tin" . '"' . " | a<a = " . '"' . "tab\tin" . '"' . ">",
		'a = ""' . '"x""' . '"', "{a='x'} | a:" . '""' . '"' . "x" . '""' . '"' . " | a<a = " . '""' . '"' . "x" . '""' . '"' . ">",
		'a = ""' . '""' . '"' . '"', "{a=''} | a:" . '""' . '""' . '"' . '"' . " | a<a = " . '""' . '""' . '"' . '"' . ">",
		'a = ""' . '"¶x""' . '"', "{a='x'} | a:" . '""' . '"' . "\nx" . '""' . '"' . " | a<a = " . '""' . '"' . "\nx" . '""' . '"' . ">",
		'a = ""' . '"¶¶x¶""' . '"', "{a='\nx\n'} | a:" . '""' . '"' . "\n\nx\n" . '""' . '"' . " | a<a = " . '""' . '"' . "\n\nx\n" . '""' . '"' . ">",
		'a = ""' . '"x¶y""' . '"', "{a='x\ny'} | a:" . '""' . '"' . "x\ny" . '""' . '"' . " | a<a = " . '""' . '"' . "x\ny" . '""' . '"' . ">",
		'a = ""' . '"x←¶y""' . '"', "{a='x\ny'} | a:" . '""' . '"' . "x\r\ny" . '""' . '"' . " | a<a = " . '""' . '"' . "x\r\ny" . '""' . '"' . ">",
		'a = ""' . '"x\\¶   y""' . '"', "{a='xy'} | a:" . '""' . '"' . "x\\\n   y" . '""' . '"' . " | a<a = " . '""' . '"' . "x\\\n   y" . '""' . '"' . ">",
		'a = ""' . '"x\\  ¶→¶  y""' . '"', "{a='xy'} | a:" . '""' . '"' . "x\\  \n\t\n  y" . '""' . '"' . " | a<a = " . '""' . '"' . "x\\  \n\t\n  y" . '""' . '"' . ">",
		'a = ""' . '"x\\ y""' . '"', "{a='x y'} | a:" . '""' . '"' . "x\\ y" . '""' . '"' . " | a<a = " . '""' . '"' . "x\\ y" . '""' . '"' . ">",
		'a = ""' . '"x\\ny""' . '"', "{a='x\ny'} | a:" . '""' . '"' . "x\\ny" . '""' . '"' . " | a<a = " . '""' . '"' . "x\\ny" . '""' . '"' . ">",
		'a = ""' . '"x\\\\""' . '"', "{a='x\\'} | a:" . '""' . '"' . "x\\\\" . '""' . '"' . " | a<a = " . '""' . '"' . "x\\\\" . '""' . '"' . ">",
		'a = ""' . '"x\\""' . '"', P.Unended,
		'a = ""' . '"a"b""' . '"', "{a='a" . '"' . "b'} | a:" . '""' . '"' . "a" . '"' . "b" . '""' . '"' . " | a<a = " . '""' . '"' . "a" . '"' . "b" . '""' . '"' . ">",
		'a = ""' . '"a""b""' . '"', "{a='a" . '""' . "b'} | a:" . '""' . '"' . "a" . '""' . "b" . '""' . '"' . " | a<a = " . '""' . '"' . "a" . '""' . "b" . '""' . '"' . ">",
		'a = ""' . '"a""' . '""', "{a='a" . '"' . "'} | a:" . '""' . '"' . "a" . '""' . '""' . " | a<a = " . '""' . '"' . "a" . '""' . '""' . ">"]
}

; Numbers, truths and texts.
_TomlReading_Scalars2() {
	P := TomlReadingPiece
	return ['a = ""' . '"a""' . '""' . '"', "{a='a" . '""' . "'} | a:" . '""' . '"' . "a" . '""' . '""' . '"' . " | a<a = " . '""' . '"' . "a" . '""' . '""' . '"' . ">",
		'a = ""' . '"a""' . '""' . '"' . '"', "refused, Invalid TOML multiline string closure",
		'a = ""' . '"x', P.Unended,
		'a = ""' . '"x\\""' . '"y""' . '"', "{a='x" . '""' . '"' . "y'} | a:" . '""' . '"' . "x\\" . '""' . '"' . "y" . '""' . '"' . " | a<a = " . '""' . '"' . "x\\" . '""' . '"' . "y" . '""' . '"' . ">",
		"a = '''x\\ny'''", "{a='x\\ny'} | a:'''x\\ny''' | a<a = '''x\\ny'''>",
		"a = '''¶x¶'''", "{a='x\n'} | a:'''\nx\n''' | a<a = '''\nx\n'''>",
		"a = '''x'y'''", "{a='x'y'} | a:'''x'y''' | a<a = '''x'y'''>",
		"a = '''x''''", "{a='x''} | a:'''x'''' | a<a = '''x''''>",
		"a = '''x''''''", "refused, Invalid TOML multiline string closure",
		"a = '''x", P.Unended,
		"a = 1 2", "{a='1 2'} | a:1 2 | a<a = 1 2>",
		"a = 1, 2", "{a='1, 2'} | a:1, 2 | a<a = 1, 2>",
		"a = 1¶b = 2", "{a=1, b=2} | a:1 b:2 | a<a = 1\n> a<b = 2>",
		"a = 1¶a = 2", "refused, Duplicate TOML semantic assignment",
		"a = 1¶A = 2", "{A=2, a=1} | a:1 A:2 | a<a = 1\n> a<A = 2>",
		"a = 1 # c", "{a=1} | a:1 | a<a = 1 # c>",
		"a = 1# c", "{a=1} | a:1 | a<a = 1# c>",
		"a = 1¶", "{a=1} | a:1 | a<a = 1\n>",
		"a = 1¶¶b = 2¶", "{a=1, b=2} | a:1 b:2 | a<a = 1\n> t<\n> a<b = 2\n>",
		"a = 1←¶b = 2←¶", "{a=1, b=2} | a:1 b:2 | a<a = 1\r\n> a<b = 2\r\n>",
		"a = 1¶a.b = 2", P.Closed,
		'a = "x"→# c', "{a='x'} | a:" . '"' . "x" . '"' . " | a<a = " . '"' . "x" . '"' . "\t# c>",
		'a = "x" # "c"', "{a='x'} | a:" . '"' . "x" . '"' . " | a<a = " . '"' . "x" . '"' . " # " . '"' . "c" . '"' . ">",
		'a = "x"¶"b" = 2', "{a='x', b=2} | a:" . '"' . "x" . '"' . " b:2 | a<a = " . '"' . "x" . '"' . "\n> a<" . '"' . "b" . '"' . " = 2>",
		"a = 1 = 2", "{a='1 = 2'} | a:1 = 2 | a<a = 1 = 2>",
		'a = "x" = 2', "{a='" . '"' . "x" . '"' . " = 2'} | a:" . '"' . "x" . '"' . " = 2 | a<a = " . '"' . "x" . '"' . " = 2>",
		'a = "\\ud800"', "refused, TOML string contains an unsupported Unicode scalar.",
		'a = "a¶b"', "refused, A single-line TOML string contains a newline",
		"a = 'a¶b'", "refused, A single-line TOML string contains a newline",
		'a = "a←b"', "refused, A single-line TOML string contains a newline",
		"a = 2020-01-01", "{a='2020-01-01'} | a:2020-01-01 | a<a = 2020-01-01>",
		"a = 10:30:00", "{a='10:30:00'} | a:10:30:00 | a<a = 10:30:00>",
		"a = 1¶]", "refused, Unbalanced TOML document container",
		"a = 1¶}", "refused, Unbalanced TOML document container",
		'a = a"b"', "{a='a" . '"' . "b" . '"' . "'} | a:a" . '"' . "b" . '"' . " | a<a = a" . '"' . "b" . '"' . ">",
		'a = "a"b', "{a='" . '"' . "a" . '"' . "b'} | a:" . '"' . "a" . '"' . "b | a<a = " . '"' . "a" . '"' . "b>",
		'a = "a"b"', P.Unended,
		'a = "', P.Unended]
}

; Arrays.
_TomlReading_Arrays() {
	P := TomlReadingPiece
	return ["a = []", "{a=[]} | a:[] | a<a = []>",
		"a = [1]", "{a=[1]} | a:[1] | a<a = [1]>",
		"a = [1, 2]", "{a=[1, 2]} | a:[1, 2] | a<a = [1, 2]>",
		"a = [1, 2,]", "{a=[1, 2]} | a:[1, 2,] | a<a = [1, 2,]>",
		"a = [1,, 2]", "refused, Empty TOML array member",
		"a = [,]", "refused, Empty TOML array member",
		"a = [, 1]", "refused, Empty TOML array member",
		"a = [1 2]", "{a=['1 2']} | a:[1 2] | a<a = [1 2]>",
		"a = [ ]", "{a=[]} | a:[ ] | a<a = [ ]>",
		"a = [1, " . '"' . "b" . '"' . ", 'c', true, 1.5]", "{a=[1, 'b', 'c', yes, ~1.5]} | a:[1, " . '"' . "b" . '"' . ", 'c', true, 1.5] | a<a = [1, " . '"' . "b" . '"' . ", 'c', true, 1.5]>",
		"a = [[1], [2, 3]]", "{a=[[1], [2, 3]]} | a:[[1], [2, 3]] | a<a = [[1], [2, 3]]>",
		"a = [[1], [2]", P.Unended,
		"a = [1]]", "refused, Unbalanced TOML document container",
		"a = [1}", "refused, Unbalanced TOML document container",
		"a = [¶ 1, # one¶ 2 # two¶]", "{a=[1, 2]} | a:[\n 1, \n 2 \n] | a<a = [\n 1, # one\n 2 # two\n]>",
		"a = [¶¶]", "{a=[]} | a:[\n\n] | a<a = [\n\n]>",
		"a = [ # none¶]", "{a=[]} | a:[ \n] | a<a = [ # none\n]>",
		"a = [1,¶]", "{a=[1]} | a:[1,\n] | a<a = [1,\n]>",
		'a = ["a,b", "c]d"]', "{a=['a,b', 'c]d']} | a:[" . '"' . "a,b" . '"' . ", " . '"' . "c]d" . '"' . "] | a<a = [" . '"' . "a,b" . '"' . ", " . '"' . "c]d" . '"' . "]>",
		"a = [{b = 1}, {b = 2}]", "{a=[{b=1}, {b=2}]} | a:[{b = 1}, {b = 2}] | a<a = [{b = 1}, {b = 2}]>",
		"a = [1, # one,¶ # two¶ 2]", "{a=[1, 2]} | a:[1, \n \n 2] | a<a = [1, # one,\n # two\n 2]>",
		'a = [¶ "x", #]¶ "y"¶]', "{a=['x', 'y']} | a:[\n " . '"' . "x" . '"' . ", \n " . '"' . "y" . '"' . "\n] | a<a = [\n " . '"' . "x" . '"' . ", #]\n " . '"' . "y" . '"' . "\n]>",
		"a = [1,→2→]→# c", "{a=[1, 2]} | a:[1,\t2\t] | a<a = [1,\t2\t]\t# c>"]
}

; Inline tables.
_TomlReading_Tables() {
	P := TomlReadingPiece
	return ["a = {}", "{a={}} | a:{} | a<a = {}>",
		"a = { }", "{a={}} | a:{ } | a<a = { }>",
		"a = {b = 1}", "{a={b=1}} | a:{b = 1} | a<a = {b = 1}>",
		'a = {b = 1, c = "d"}', "{a={b=1, c='d'}} | a:{b = 1, c = " . '"' . "d" . '"' . "} | a<a = {b = 1, c = " . '"' . "d" . '"' . "}>",
		"a = {b = 1,}", P.Member,
		"a = {b = 1,, c = 2}", P.Member,
		"a = {,}", P.Member,
		"a = {b}", "refused, TOML inline table members require a key and value",
		"a = {b = 1 c = 2}", "refused, TOML inline table members require a key and value",
		"a = {b = {c = 1}}", "{a={b={c=1}}} | a:{b = {c = 1}} | a<a = {b = {c = 1}}>",
		"a = {b.c = 1}", "{a={b={c=1}}} | a:{b.c = 1} | a<a = {b.c = 1}>",
		"a = {b.c = 1, b.d = 2}", "{a={b={c=1, d=2}}} | a:{b.c = 1, b.d = 2} | a<a = {b.c = 1, b.d = 2}>",
		"a = {b = 1, b = 2}", "refused, Duplicate TOML inline table key",
		"a = {b = 1, b.c = 2}", "refused, TOML inline table key extends a closed value",
		'a = {"b c" = 1}', '{a={b c=1}} | a:{"b c" = 1} | a<a = {"b c" = 1}>',
		"a = {b = [1, 2], c = 3}", "{a={b=[1, 2], c=3}} | a:{b = [1, 2], c = 3} | a<a = {b = [1, 2], c = 3}>",
		'a = {b = "x, y = z"}', "{a={b='x, y = z'}} | a:{b = " . '"' . "x, y = z" . '"' . "} | a<a = {b = " . '"' . "x, y = z" . '"' . "}>",
		'a = {b = "}"}', "{a={b='}'}} | a:{b = " . '"' . "}" . '"' . "} | a<a = {b = " . '"' . "}" . '"' . "}>",
		"a = {b = 1", P.Unended,
		"a = {b = 1}}", "refused, Unbalanced TOML document container",
		"a = {b = 1]", "refused, Unbalanced TOML document container",
		"a = {¶b = 1}", "{a={b=1}} | a:{\nb = 1} | a<a = {\nb = 1}>",
		"a = {b = 1} # c", "{a={b=1}} | a:{b = 1} | a<a = {b = 1} # c>",
		"a = {'b' = 1}", "{a={b=1}} | a:{'b' = 1} | a<a = {'b' = 1}>",
		"a = {b-c_1 = +1.5}", "{a={b-c_1=~1.5}} | a:{b-c_1 = +1.5} | a<a = {b-c_1 = +1.5}>",
		'a = {"b,c" = 1, d = "e,f"}', "{a={b,c=1, d='e,f'}} | a:{" . '"' . "b,c" . '"' . " = 1, d = " . '"' . "e,f" . '"' . "} | a<a = {" . '"' . "b,c" . '"' . " = 1, d = " . '"' . "e,f" . '"' . "}>"]
}

; Headers and table arrays.
_TomlReading_Headers() {
	P := TomlReadingPiece
	return ["[a]", "{a={}} | | h<[a]>a",
		"[a]¶b = 1", "{a={b=1}} | a/b:1 | h<[a]\n>a a<b = 1>a",
		"[a]¶b = 1¶[c]¶d = 2", "{a={b=1}, c={d=2}} | a/b:1 c/d:2 | h<[a]\n>a a<b = 1\n>a h<[c]\n>c a<d = 2>c",
		"[a]¶[a]", P.Again,
		"[a]¶b = 1¶[a.b]", P.Again,
		"[a]¶b.c = 1¶[a.b]", P.Again,
		"[a]¶b.c = 1¶[a.b.d]", "{a={b={c=1, d={}}}} | a/b/c:1 | h<[a]\n>a a<b.c = 1\n>a h<[a.b.d]>a.b.d",
		"[a.b]¶c = 1¶[a]¶d = 2", "{a={b={c=1}, d=2}} | a/b/c:1 a/d:2 | h<[a.b]\n>a.b a<c = 1\n>a.b h<[a]\n>a a<d = 2>a",
		"[a.b]¶c = 1¶[a]¶b.d = 2", P.Closed,
		"[a]¶[a.b]¶[a.c]", "{a={b={}, c={}}} | | h<[a]\n>a h<[a.b]\n>a.b h<[a.c]>a.c",
		"[ a ]", "{a={}} | | h<[ a ]>a",
		"[ a . b ]", "{a={b={}}} | | h<[ a . b ]>a . b",
		"[a] # c", "{a={}} | | h<[a] # c>a",
		"[a]b = 1", "refused, Malformed TOML table header",
		"[a", P.Unended,
		"[a]]", "refused, Unbalanced TOML document container",
		"[]", "refused, A TOML key path requires a segment",
		"[.a]", "refused, Invalid TOML key path",
		"[a.]", P.Member,
		'["a.b"]¶c = 1', '{a.b={c=1}} | a.b/c:1 as "a.b"|c | h<["a.b"]\n>"a.b" a<c = 1>"a.b"',
		'["a b".c]', '{a b={c={}}} | | h<["a b".c]>"a b".c',
		"['a']", "{a={}} | | h<['a']>'a'",
		'["a]"]¶b = 1', '{a]={b=1}} | a]/b:1 as "a]"|b | h<["a]"]\n>"a]" a<b = 1>"a]"',
		"a.b = 1¶[a]", P.Again,
		"a = {b = 1}¶[a]", P.Again,
		"a = {b = 1}¶[a.c]", "refused, TOML header extends a closed value",
		"a = [1]¶[a.b]", "refused, TOML header extends a closed value",
		"a = 1¶[a]", P.Again,
		"a = []¶[[a]]", "refused, TOML table array redefines a value",
		"[[a]]", "{a=[{}]} | | h<[[a]]>a",
		"[[a]]¶b = 1¶[[a]]¶b = 2", "{a=[{b=1}, {b=2}]} | a/b:1 a/b:2 | h<[[a]]\n>a a<b = 1\n>a h<[[a]]\n>a a<b = 2>a",
		"[[a]]¶b = 1¶[a.c]¶d = 1¶[[a]]¶[a.c]¶d = 2", "{a=[{b=1, c={d=1}}, {c={d=2}}]} | a/b:1 a/c/d:1 a/c/d:2 | h<[[a]]\n>a a<b = 1\n>a h<[a.c]\n>a.c a<d = 1\n>a.c h<[[a]]\n>a h<[a.c]\n>a.c a<d = 2>a.c",
		"[[a]]¶[a]", P.Again,
		"[a]¶[[a]]", "refused, TOML table array redefines a value",
		"[[a.b]]¶c = 1", "{a={b=[{c=1}]}} | a/b/c:1 | h<[[a.b]]\n>a.b a<c = 1>a.b",
		"[[a.b]]¶[[a.b]]¶[a.b.c]¶d = 1", "{a={b=[{}, {c={d=1}}]}} | a/b/c/d:1 | h<[[a.b]]\n>a.b h<[[a.b]]\n>a.b h<[a.b.c]\n>a.b.c a<d = 1>a.b.c",
		"[[a.b]]¶[[a.b.c]]¶d = 1¶[[a.b.c]]¶d = 2", "{a={b=[{c=[{d=1}, {d=2}]}]}} | a/b/c/d:1 a/b/c/d:2 | h<[[a.b]]\n>a.b h<[[a.b.c]]\n>a.b.c a<d = 1\n>a.b.c h<[[a.b.c]]\n>a.b.c a<d = 2>a.b.c",
		"[[a]", P.Unended,
		"[[a]]]", "refused, Unbalanced TOML document container",
		"[[ a ]]", "{a=[{}]} | | h<[[ a ]]>a",
		"[[a]]¶b.c = 1¶b.d = 2", "{a=[{b={c=1, d=2}}]} | a/b/c:1 a/b/d:2 | h<[[a]]\n>a a<b.c = 1\n>a a<b.d = 2>a",
		"[[a]]¶b = 1¶b = 2", "refused, Duplicate TOML semantic assignment",
		"a = [{b = 1}]¶[[a]]", "refused, TOML table array redefines a value",
		"[a.b]¶[[a]]", "refused, TOML table array redefines a value",
		"[[a]]¶[a.b]¶[a.b]", P.Again,
		"a.b.c = 1¶[a.b]", P.Again,
		"a.b.c = 1¶[a.d]", "{a={b={c=1}, d={}}} | a/b/c:1 | a<a.b.c = 1\n> h<[a.d]>a.d",
		"a = 1¶[b]¶# c¶c = 2", "{a=1, b={c=2}} | a:1 b/c:2 | a<a = 1\n> h<[b]\n>b t<# c\n>b a<c = 2>b",
		"a = {b = [¶ 1¶]}", "{a={b=[1]}} | a:{b = [\n 1\n]} | a<a = {b = [\n 1\n]}>",
		'x = "a"¶y = [1, 2]¶[t]¶z = {k = "v"}¶[[l]]¶m = 1.5', "{l=[{m=~1.5}], t={z={k='v'}}, x='a', y=[1, 2]} | x:" . '"' . "a" . '"' . " y:[1, 2] t/z:{k = " . '"' . "v" . '"' . "} l/m:1.5 | a<x = " . '"' . "a" . '"' . "\n> a<y = [1, 2]\n> h<[t]\n>t a<z = {k = " . '"' . "v" . '"' . "}\n>t h<[[l]]\n>l a<m = 1.5>l",
		"[→a→]¶b = 1", "{a={b=1}} | a/b:1 | h<[\ta\t]\n>a a<b = 1>a",
		"[ a . b ]¶c = 1", "{a={b={c=1}}} | a/b/c:1 as a . b|c | h<[ a . b ]\n>a . b a<c = 1>a . b",
		"[[→a→]]", "{a=[{}]} | | h<[[\ta\t]]>a"]
}

; Keys, comments and blank lines.
_TomlReading_Keys() {
	P := TomlReadingPiece
	return ["a =", "{a=''} | a: | a<a =>",
		"a", "{} | | o<a>",
		"= 1", "refused, A TOML key path requires a segment",
		"a=1", "{a=1} | a:1 | a<a=1>",
		"  a  =  1  ", "{a=1} | a:1 | a<  a  =  1  >",
		"→a→=→1→", "{a=1} | a:1 | a<\ta\t=\t1\t>",
		"¶", "{} | | t<\n>",
		"¶¶a = 1", "{a=1} | a:1 | t<\n> t<\n> a<a = 1>",
		"# only", "{} | | t<# only>",
		"  # only", "{} | | t<  # only>",
		"#¶a = 1", "{a=1} | a:1 | t<#\n> a<a = 1>",
		" ¶a = 1", "{a=1} | a:1 | t< \n> a<a = 1>",
		"a.b = 1", "{a={b=1}} | a/b:1 | a<a.b = 1>",
		"a . b = 1", "{a={b=1}} | a/b:1 as |a . b | a<a . b = 1>",
		"a.b = 1¶a.c = 2", "{a={b=1, c=2}} | a/b:1 a/c:2 | a<a.b = 1\n> a<a.c = 2>",
		"a.b.c = 1¶a.b.d = 2", "{a={b={c=1, d=2}}} | a/b/c:1 a/b/d:2 | a<a.b.c = 1\n> a<a.b.d = 2>",
		"a.b = 1¶a = 2", "refused, Duplicate TOML semantic assignment",
		"a. = 1", P.Member,
		".a = 1", "refused, Invalid TOML key path",
		"a..b = 1", "refused, Invalid TOML key path",
		'"a b" = 1', '{a b=1} | a b:1 | a<"a b" = 1>',
		'"a.b" = 1', '{a.b=1} | a.b:1 | a<"a.b" = 1>',
		'"a".b = 1', '{a={b=1}} | a/b:1 as |"a".b | a<"a".b = 1>',
		"'a' = 1", "{a=1} | a:1 as |'a' | a<'a' = 1>",
		"'a b'.c = 1", "{a b={c=1}} | a b/c:1 as |'a b'.c | a<'a b'.c = 1>",
		'"" = 1', '{=1} | :1 | a<"" = 1>',
		'"a\\u0062" = 1', '{ab=1} | ab:1 as |a\u0062 | a<"a\\u0062" = 1>',
		'"a = 1', P.Unended,
		'"a" "b" = 1', "refused, Invalid TOML key path",
		"a b = 1", "refused, Invalid TOML key path",
		"a+b = 1", "refused, Invalid TOML key path",
		"é = 1", "refused, Invalid TOML key path",
		"1 = 2", "{1=2} | 1:2 | a<1 = 2>",
		"a-b_c = 1", "{a-b_c=1} | a-b_c:1 | a<a-b_c = 1>",
		'"a#b" = 1', '{a#b=1} | a#b:1 | a<"a#b" = 1>',
		'"a=b" = 1', '{a=b=1} | a=b:1 | a<"a=b" = 1>',
		"\uFEFFa = 1", "{a=1} | a:1 | a<a = 1>",
		"\uFEFF", "{} | |",
		"a =→1→", "{a=1} | a:1 | a<a =\t1\t>"]
}

_TomlReading_All() {
	Expected := _TomlReading_Alone()
	Expected.Push(_TomlReading_Scalars1()*)
	Expected.Push(_TomlReading_Scalars2()*)
	Expected.Push(_TomlReading_Arrays()*)
	Expected.Push(_TomlReading_Tables()*)
	Expected.Push(_TomlReading_Headers()*)
	Expected.Push(_TomlReading_Keys()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\text\toml_reading_body.ahk"))
}
Test("toml reading: each text gives its own document or its own refusal (toml-reading)", _TomlReading_All)
