; tests/unit/core/text/test_json_reading_steps.ahk

; ==============================================================================
; MODULE: JSON Reading
; DESCRIPTION:
; Every line of json_documents.txt read by every reader of JSON
; (json_reading_body.ahk): the value, the exact value, then where the members or
; the elements stand. A reader named alone answers as the first one does. Then the
; texts written, and what selects a member.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class JsonReadingPiece {
	static Scalar := "; exact; tree refused Selected JSON member is not an object.; members refused Selected JSON member is not an object.; members of a refused Selected JSON member is not an object."
	static Everybody := "; exact; tree; members; members of a; with a; elements; a and b of each; a of it; none of it; a and \E of it"
	static Unlisted := "; elements refused Selected JSON source is not an array.; a and b of each refused Selected JSON source is not an array."
	static Unkeyed := "; a of it refused Selected JSON source is not an object.; none of it refused Selected JSON source is not an object.; a and \E of it refused Selected JSON source is not an object."
	static Missing := "; members of a refused JSON object has no selected member. <a>"
	static Plain := "; a and b of each refused JSON array element 1 is not an object."
	static Inner := "; members of a refused Selected JSON member is not an object."
}

; The texts written, and what selects a member.
_JsonReading_Written() {
	return ["write a delete", '"" ""  ',
		"write and read a delete", "1",
		"write a half", '"▲x" "▲x" ▲x ▲x',
		"write and read a half", "1",
		"write a letter", '"é😀" "é😀" é😀 é😀',
		"write and read a letter", "1",
		"write a quote", '"a\"b\\c/d" "a\"b\\c/d" a\"b\\c/d a\"b\\c/d',
		"write and read a quote", "1",
		"write a tag", '"' . "</a>&<b'" . '"' . " " . '"' . "\u003c/a\u003e\u0026\u003cb'" . '"' . " </a>&<b' \u003c/a\u003e\u0026\u003cb'",
		"write and read a tag", "1",
		"write a word", '"word" "word" word word',
		"write and read a word", "1",
		"write controls", '"\u0001\b\t\n\f\r\u001f" "\u0001\b\t\n\f\r\u001f" \u0001\b\t\n\f\r\u001f \u0001\b\t\n\f\r\u001f',
		"write and read controls", "1",
		"write nothing", '"" ""  ',
		"write and read nothing", "1",
		"write separators", '"\u2028x\u2029" "\u2028x\u2029" \u2028x\u2029 \u2028x\u2029',
		"write and read separators", "1",
		"read contents with a quote", "refused unexpected trailing data at position 4.",
		"read contents cut", "refused unterminated string starting near position 5.",
		"read contents and more", "refused unexpected trailing data at position 4.",
		"members of a number", "refused JSON member paths require decoded string keys.",
		"with of a number", "refused JSON member paths require decoded string keys.",
		"chosen by a number", "refused JSON member selections require decoded string keys.",
		"members of a scalar", "refused Selected JSON member is not an object.",
		"with of a scalar", "0",
		"chosen by a scalar", "{b=2}",
		"members of a text", "refused JSON member paths require an array of decoded string keys.",
		"with of a text", "refused JSON member paths require an array of decoded string keys.",
		"chosen by a text", "refused JSON member selections require an array of decoded string keys.",
		"members of a zero", "refused JSON member paths cannot contain NUL code units.",
		"with of a zero", "refused JSON member paths cannot contain NUL code units.",
		"members of deeper", "(d@16+1nu/12+5<1>)",
		"with of deeper", "(d@16+1nu<1>)",
		"chosen by deeper", "{a={c={d=1}}}",
		"members of deeper nobody", "refused JSON object has no selected member. <z>",
		"with of deeper nobody", "0",
		"chosen by deeper nobody", "{a={c={d=1}}}",
		"members of itself", '(a@6+13ob/2+17<{"c":{"d":1}}>,b@24+1nu/20+5<2>)',
		"with of itself", "(a@6+13ob(c@11+7ob(d@16+1nu<1>)),b@24+1nu<2>)",
		"chosen by itself", "{}",
		"members of nobody", "refused JSON object has no selected member. <z>",
		"with of nobody", "0",
		"chosen by nobody", "{}",
		"inside a", "(c@11+1nu<1>)",
		"inside b", "refused Selected JSON member is not an object.",
		"members of a list", "refused Selected JSON member is not an object.",
		"members of a document", "(a@6+1nu<1>)",
		"shared", "10[2]0",
		"known", "0{x=1}{x=1}00",
		"counted", " containers+5 document_passes+3 document_units+51 string_units+13"]
}

; Objects.
_JsonReading_Objects1() {
	P := JsonReadingPiece
	return ["{}", "{}; exact; tree (); members ()" . P.Missing . "; with a {}0" . P.Unlisted . "; a of it; none of it; a and \E of it",
		"{ }", "{}; exact; tree (); members ()" . P.Missing . "; with a {}0" . P.Unlisted . "; a of it; none of it; a and \E of it",
		"{¶}", "{}; exact; tree (); members ()" . P.Missing . "; with a {}0" . P.Unlisted . "; a of it; none of it; a and \E of it",
		'{"a":1}', "{a=1}; exact; tree (a@6+1nu<1>); members (a@6+1nu/2+5<1>)" . P.Inner . "; with a {a=1}0" . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"a":1,"b":2}', "{a=1,b=2}; exact; tree (a@6+1nu<1>,b@12+1nu<2>); members (a@6+1nu/2+5<1>,b@12+1nu/8+5<2>)" . P.Inner . "; with a {a=1,b=2}0" . P.Unlisted . "; a of it {a=1}; none of it {}; a and \E of it {a=1}",
		'{ "a" :1 , "b" :2 }', "{a=1,b=2}; exact; tree (a@9+1nu<1>,b@19+1nu<2>); members (a@9+1nu/3+7<1>,b@19+1nu/13+7<2>)" . P.Inner . "; with a {a=1,b=2}0" . P.Unlisted . "; a of it {a=1}; none of it {}; a and \E of it {a=1}",
		'{"a":1,}', "refused expected string key at position 8." . P.Everybody,
		"{,}", "refused expected string key at position 2." . P.Everybody,
		'{"a"}', "refused expected ':' at position 5." . P.Everybody,
		'{"a":}', "refused invalid number at position 6." . P.Everybody,
		'{"a":1', "refused expected ',' or '}' at position 7." . P.Everybody,
		'{"a":1,', "refused expected string key at position 8." . P.Everybody,
		'{"a"', "refused expected ':' at position 5." . P.Everybody,
		'{"a', "refused unterminated string starting near position 4." . P.Everybody,
		'{"a":', "refused unexpected end of input." . P.Everybody,
		"{a:1}", "refused expected string key at position 2." . P.Everybody,
		"{1:1}", "refused expected string key at position 2." . P.Everybody,
		'{"a" 1}', "refused expected ':' at position 6." . P.Everybody,
		'{"a"=1}', "refused expected ':' at position 5." . P.Everybody,
		'{"a":1 "b":2}', "refused expected ',' or '}' at position 8." . P.Everybody,
		'{"a":1]', "refused expected ',' or '}' at position 7." . P.Everybody,
		'{"a":1}}', "refused unexpected trailing data at position 8." . P.Everybody,
		'{"a":1} x', "refused unexpected trailing data at position 9." . P.Everybody,
		' {"a":1} ', "{a=1}; exact; tree (a@7+1nu<1>); members (a@7+1nu/3+5<1>)" . P.Inner . "; with a {a=1}0" . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"a":1,"a":2}', "{a=2}; exact; tree (a@12+1nu<2>); members (a@12+1nu/8+5<2>)" . P.Inner . "; with a {a=2}0" . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"A":1,"a":2}', "{A=1,a=2}; exact; tree (A@6+1nu<1>,a@12+1nu<2>); members (A@6+1nu/2+5<1>,a@12+1nu/8+5<2>)" . P.Inner . "; with a {A=1,a=2}0" . P.Unlisted . "; a of it {a=2}; none of it {}; a and \E of it {a=2}",
		'{"":1}', "{=1}; exact; tree (@5+1nu<1>); members (@5+1nu/2+4<1>)" . P.Missing . "; with a {=1}0" . P.Unlisted . "; a of it {}; none of it {}; a and \E of it {}",
		'{"a":{"b":1}}', '{a={b=1}}; exact; tree (a@6+7ob(b@11+1nu<1>)); members (a@6+7ob/2+11<{"b":1}>); members of a (b@11+1nu/7+5<1>); with a {a={b=1}}(b@11+1nu<1>)' . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"a":{"b":{"c":1}},"d":2}', '{a={b={c=1}},d=2}; exact; tree (a@6+13ob(b@11+7ob(c@16+1nu<1>)),d@24+1nu<2>); members (a@6+13ob/2+17<{"b":{"c":1}}>,d@24+1nu/20+5<2>); members of a (b@11+7ob/7+11<{"c":1}>); with a {a={b={c=1}},d=2}(b@11+7ob(c@16+1nu<1>))' . P.Unlisted . "; a of it {a={b={c=1}}}; none of it {}; a and \E of it {a={b={c=1}}}",
		'{"a":{}}', "{a={}}; exact; tree (a@6+2ob()); members (a@6+2ob/2+6<{}>); members of a (); with a {a={}}()" . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"a":[]}', "{a=[]}; exact; tree (a@6+2ar<[]>); members (a@6+2ar/2+6<[]>)" . P.Inner . "; with a {a=[]}0" . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"a":[1,2],"b":{"c":[{}]}}', '{a=[1,2],b={c=[{}]}}; exact; tree (a@6+5ar<[1,2]>,b@16+10ob(c@21+4ar<[{}]>)); members (a@6+5ar/2+9<[1,2]>,b@16+10ob/12+14<{"c":[{}]}>)' . P.Inner . "; with a {a=[1,2],b={c=[{}]}}0" . P.Unlisted . "; a of it {a=[1,2]}; none of it {}; a and \E of it {a=[1,2]}",
		'{"b":1,"a":"x"}', "{a='x',b=1}; exact; tree (a@12+3st<" . '"' . "x" . '"' . ">,b@6+1nu<1>); members (a@12+3st/8+7<" . '"' . "x" . '"' . ">,b@6+1nu/2+5<1>)" . P.Inner . "; with a {a='x',b=1}0" . P.Unlisted . "; a of it {a='x'}; none of it {}; a and \E of it {a='x'}",
		'{"c":{"a":1},"a":{"b":2}}', '{a={b=2},c={a=1}}; exact; tree (a@18+7ob(b@23+1nu<2>),c@6+7ob(a@11+1nu<1>)); members (a@18+7ob/14+11<{"b":2}>,c@6+7ob/2+11<{"a":1}>); members of a (b@23+1nu/19+5<2>); with a {a={b=2},c={a=1}}(b@23+1nu<2>)' . P.Unlisted . "; a of it {a={b=2}}; none of it {}; a and \E of it {a={b=2}}",
		'{"a":1.5}', "{a=~1.5}; exact; tree (a@6+3nu<1.5>); members (a@6+3nu/2+7<1.5>)" . P.Inner . "; with a {a=~1.5}0" . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"a":-0.5e1,"b":true}', "{a=~-5.0,b=1}; exact {a=~-5.0,b=true}; tree (a@6+6nu<-0.5e1>,b@17+4bo<true>); members (a@6+6nu/2+10<-0.5e1>,b@17+4bo/13+8<true>)" . P.Inner . "; with a {a=~-5.0,b=1}0" . P.Unlisted . "; a of it {a=~-5.0}; none of it {}; a and \E of it {a=~-5.0}",
		'{"a":null,"b":false}', "{a=null,b=0}; exact {a=null,b=false}; tree (a@6+4nu<null>,b@15+5bo<false>); members (a@6+4nu/2+8<null>,b@15+5bo/11+9<false>)" . P.Inner . "; with a {a=null,b=0}0" . P.Unlisted . "; a of it {a=null}; none of it {}; a and \E of it {a=null}",
		'{"a":"x\ny"}', "{a='x¶y'}; exact; tree (a@6+6st<" . '"' . "x\ny" . '"' . ">); members (a@6+6st/2+10<" . '"' . "x\ny" . '"' . ">)" . P.Inner . "; with a {a='x¶y'}0" . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"a\n":1}', "{a¶=1}; exact; tree (a¶@8+1nu<1>); members (a¶@8+1nu/2+7<1>)" . P.Missing . "; with a {a¶=1}0" . P.Unlisted . "; a of it {}; none of it {}; a and \E of it {}",
		'{"\u0061":1}', "{a=1}; exact; tree (a@11+1nu<1>); members (a@11+1nu/2+10<1>)" . P.Inner . "; with a {a=1}0" . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"\u0000":1}', "refused NUL object key cannot be represented at position 5." . P.Everybody,
		'{"a":"\u0000"}', "{a='<0>'}; exact; tree (a@6+8st<" . '"' . "\u0000" . '"' . ">); members (a@6+8st/2+12<" . '"' . "\u0000" . '"' . ">)" . P.Inner . "; with a {a='<0>'}0" . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"a":"▲"}', "{a='▲'}; exact; tree (a@6+3st<" . '"' . "▲" . '"' . ">); members (a@6+3st/2+7<" . '"' . "▲" . '"' . ">)" . P.Inner . "; with a {a='▲'}0" . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"▲":1}', "{▲=1}; exact; tree (▲@6+1nu<1>); members (▲@6+1nu/2+5<1>)" . P.Missing . "; with a {▲=1}0" . P.Unlisted . "; a of it {}; none of it {}; a and \E of it {}",
		'{"b":"▲","a":1}', "{a=1,b='▲'}; exact; tree (a@14+1nu<1>,b@6+3st<" . '"' . "▲" . '"' . ">); members (a@14+1nu/10+5<1>,b@6+3st/2+7<" . '"' . "▲" . '"' . ">)" . P.Inner . "; with a {a=1,b='▲'}0" . P.Unlisted . "; a of it {a=1}; none of it {}; a and \E of it {a=1}",
		'{"a``b":1}', "{a``b=1}; exact; tree (a``b@8+1nu<1>); members (a``b@8+1nu/2+7<1>)" . P.Missing . "; with a {a``b=1}0" . P.Unlisted . "; a of it {}; none of it {}; a and \E of it {}",
		'{"a":tru}', "refused expected boolean literal at position 6." . P.Everybody,
		'{"a":1x}', "refused expected ',' or '}' at position 7." . P.Everybody,
		'{"a":"b}', "refused unterminated string starting near position 9." . P.Everybody,
		'{"a":"b"c}', "refused expected ',' or '}' at position 9." . P.Everybody,
		'{"a":{"b":1}', "refused expected ',' or '}' at position 13." . P.Everybody,
		'{"a":{"b":1}]', "refused expected ',' or '}' at position 13." . P.Everybody,
		'{"a":[1}', "refused expected ',' or ']' at position 8." . P.Everybody,
		'{"a":1,"b"}', "refused expected ':' at position 11." . P.Everybody,
		'{"a":1,b:2}', "refused expected string key at position 8." . P.Everybody,
		'{"a":1¶,"b":2}', "{a=1,b=2}; exact; tree (a@6+1nu<1>,b@13+1nu<2>); members (a@6+1nu/2+5<1>,b@13+1nu/9+5<2>)" . P.Inner . "; with a {a=1,b=2}0" . P.Unlisted . "; a of it {a=1}; none of it {}; a and \E of it {a=1}",
		'{"a→":1}', "refused unescaped control character at position 4." . P.Everybody,
		'{"a¶":1}', "refused unescaped control character at position 4." . P.Everybody,
		'{"a":{"a":{"a":7}},"b":[{"a":8}]}', '{a={a={a=7}},b=[{a=8}]}; exact; tree (a@6+13ob(a@11+7ob(a@16+1nu<7>)),b@24+9ar<[{"a":8}]>); members (a@6+13ob/2+17<{"a":{"a":7}}>,b@24+9ar/20+13<[{"a":8}]>); members of a (a@11+7ob/7+11<{"a":7}>); with a {a={a={a=7}},b=[{a=8}]}(a@11+7ob(a@16+1nu<7>))' . P.Unlisted . "; a of it {a={a={a=7}}}; none of it {}; a and \E of it {a={a={a=7}}}",
		'{"c":[1,2,{"d":3}],"a":4,"e":5.5}', '{a=4,c=[1,2,{d=3}],e=~5.5}; exact; tree (a@24+1nu<4>,c@6+13ar<[1,2,{"d":3}]>,e@30+3nu<5.5>); members (a@24+1nu/20+5<4>,c@6+13ar/2+17<[1,2,{"d":3}]>,e@30+3nu/26+7<5.5>)' . P.Inner . "; with a {a=4,c=[1,2,{d=3}],e=~5.5}0" . P.Unlisted . "; a of it {a=4}; none of it {}; a and \E of it {a=4}",
		'{"c":\"x"}', "refused invalid number at position 6." . P.Everybody,
		'{"a":1,"c":{"x":1},"b":{"y":[1,2]},"d":"z"}', "{a=1,b={y=[1,2]},c={x=1},d='z'}; exact; tree (a@6+1nu<1>,b@24+11ob(y@29+5ar<[1,2]>),c@12+7ob(x@17+1nu<1>),d@40+3st<" . '"' . "z" . '"' . ">); members (a@6+1nu/2+5<1>,b@24+11ob/20+15<{" . '"' . "y" . '"' . ":[1,2]}>,c@12+7ob/8+11<{" . '"' . "x" . '"' . ":1}>,d@40+3st/36+7<" . '"' . "z" . '"' . ">)" . P.Inner . "; with a {a=1,b={y=[1,2]},c={x=1},d='z'}0" . P.Unlisted . "; a of it {a=1}; none of it {}; a and \E of it {a=1}",
		'{"a":{"b":1},"a":3}', "{a=3}; exact; tree (a@18+1nu<3>); members (a@18+1nu/14+5<3>)" . P.Inner . "; with a {a=3}0" . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"a":3,"a":{"b":1}}', '{a={b=1}}; exact; tree (a@12+7ob(b@17+1nu<1>)); members (a@12+7ob/8+11<{"b":1}>); members of a (b@17+1nu/13+5<1>); with a {a={b=1}}(b@17+1nu<1>)' . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'{"b":«128:[»1«128:]»}', "refused maximum nesting depth exceeded at position 133." . P.Everybody,
		'{"b":«127:[»1«127:]»}', "{b=[[[[…]]]]}; exact; tree (b@6+255ar<[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[…255>); members (b@6+255ar/2+259<[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[…255>)" . P.Missing . "; with a {b=[[[[…]]]]}0" . P.Unlisted . "; a of it {}; none of it {}; a and \E of it {}",
		'{"c":"«300:x»","a":1}', "{a=1,c='xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx…300'}; exact; tree (a@313+1nu<1>,c@6+302st<" . '"' . "xxxxxxxxxxxxxxxxxxxxxxxxxxxxx…302>); members (a@313+1nu/309+5<1>,c@6+302st/2+306<" . '"' . "xxxxxxxxxxxxxxxxxxxxxxxxxxxxx…302>)" . P.Inner . "; with a {a=1,c='xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx…300'}0" . P.Unlisted . "; a of it {a=1}; none of it {}; a and \E of it {a=1}",
		'{"c":{ "x\t" :[ 1 , 2 ] , "y" :{ } } , "a" :{ "b\n" :1 } }', '{a={b¶=1},c={x→=[1,2],y={}}}; exact; tree (a@48+13ob(b¶@58+1nu<1>),c@6+33ob(x→@16+9ar<[ 1 , 2 ]>,y@34+3ob())); members (a@48+13ob/42+19<{ "b\n" : 1 }>,c@6+33ob/2+37<{ "x\t" : [ 1 , 2 ] , "y" : { } }>); members of a (b¶@58+1nu/50+9<1>); with a {a={b¶=1},c={x→=[1,2],y={}}}(b¶@58+1nu<1>)' . P.Unlisted . "; a of it {a={b¶=1}}; none of it {}; a and \E of it {a={b¶=1}}",
		'{"c":{→"x\t"→:→[→1→,→2→]→,→"y"→:→{→}→}→,→"a"→:→{→"b\n"→:→1→}→}', '{a={b¶=1},c={x→=[1,2],y={}}}; exact; tree (a@48+13ob(b¶@58+1nu<1>),c@6+33ob(x→@16+9ar<[→1→,→2→]>,y@34+3ob())); members (a@48+13ob/42+19<{→"b\n"→:→1→}>,c@6+33ob/2+37<{→"x\t"→:→[→1→,→2→]→,→"y"→:→{→}→}>); members of a (b¶@58+1nu/50+9<1>); with a {a={b¶=1},c={x→=[1,2],y={}}}(b¶@58+1nu<1>)' . P.Unlisted . "; a of it {a={b¶=1}}; none of it {}; a and \E of it {a={b¶=1}}",
		'{"c":{¶"x\t"¶:¶[¶1¶,¶2¶]¶,¶"y"¶:¶{¶}¶}¶,¶"a"¶:¶{¶"b\n"¶:¶1¶}¶}', '{a={b¶=1},c={x→=[1,2],y={}}}; exact; tree (a@48+13ob(b¶@58+1nu<1>),c@6+33ob(x→@16+9ar<[¶1¶,¶2¶]>,y@34+3ob())); members (a@48+13ob/42+19<{¶"b\n"¶:¶1¶}>,c@6+33ob/2+37<{¶"x\t"¶:¶[¶1¶,¶2¶]¶,¶"y"¶:¶{¶}¶}>); members of a (b¶@58+1nu/50+9<1>); with a {a={b¶=1},c={x→=[1,2],y={}}}(b¶@58+1nu<1>)' . P.Unlisted . "; a of it {a={b¶=1}}; none of it {}; a and \E of it {a={b¶=1}}"]
}

; Objects.
_JsonReading_Objects2() {
	P := JsonReadingPiece
	return ['{"c":{←"x\t"←:←[←1←,←2←]←,←"y"←:←{←}←}←,←"a"←:←{←"b\n"←:←1←}←}', '{a={b¶=1},c={x→=[1,2],y={}}}; exact; tree (a@48+13ob(b¶@58+1nu<1>),c@6+33ob(x→@16+9ar<[←1←,←2←]>,y@34+3ob())); members (a@48+13ob/42+19<{←"b\n"←:←1←}>,c@6+33ob/2+37<{←"x\t"←:←[←1←,←2←]←,←"y"←:←{←}←}>); members of a (b¶@58+1nu/50+9<1>); with a {a={b¶=1},c={x→=[1,2],y={}}}(b¶@58+1nu<1>)' . P.Unlisted . "; a of it {a={b¶=1}}; none of it {}; a and \E of it {a={b¶=1}}",
		'{"a":1, "b\n" :2 , "a":3}', "{a=3,b¶=2}; exact; tree (a@25+1nu<3>,b¶@17+1nu<2>); members (a@25+1nu/21+5<3>,b¶@17+1nu/9+9<2>)" . P.Inner . "; with a {a=3,b¶=2}0" . P.Unlisted . "; a of it {a=3}; none of it {}; a and \E of it {a=3}",
		'{"b\n":1,"b":2}', "{b=2,b¶=1}; exact; tree (b@14+1nu<2>,b¶@8+1nu<1>); members (b@14+1nu/10+5<2>,b¶@8+1nu/2+7<1>)" . P.Missing . "; with a {b=2,b¶=1}0" . P.Unlisted . "; a of it {}; none of it {}; a and \E of it {}",
		'{"b\n":{"a":1},"a":{"b\n":2,"b":3}}', '{a={b=3,b¶=2},b¶={a=1}}; exact; tree (a@20+15ob(b@33+1nu<3>,b¶@27+1nu<2>),b¶@8+7ob(a@13+1nu<1>)); members (a@20+15ob/16+19<{"b\n":2,"b":3}>,b¶@8+7ob/2+13<{"a":1}>); members of a (b@33+1nu/29+5<3>,b¶@27+1nu/21+7<2>); with a {a={b=3,b¶=2},b¶={a=1}}(b@33+1nu<3>,b¶@27+1nu<2>)' . P.Unlisted . "; a of it {a={b=3,b¶=2}}; none of it {}; a and \E of it {a={b=3,b¶=2}}",
		'{"', "refused unterminated string starting near position 3." . P.Everybody,
		'{"b":«127:{"x":»1«127:}»}', '{b={x={x={x={x=…}}}}}; exact; tree (b@6+763ob(x@11+757ob(x@16+751ob(x@21+745ob(x@26+739ob(x@31+733ob(x@36+727ob(x@41+721ob(x@46+715ob(x@51+709ob(x@56+703ob(x@61+697ob(x@66+691ob(x@71+685ob(x@76+679ob(x@81+673ob(x@86+667ob(x@91+661ob(x@96+655ob(x@101+649ob(x@106+643ob(x@111+637ob(x@116+631ob(x@121+625ob(x@126+619ob(x@131+613ob(x@136+607ob(x@141+601ob(x@146+595ob(x@151+589ob(x@156+583ob(x@161+577ob(x@166+571ob(x@171+565ob(x@176+559ob(x@181+553ob(x@186+547ob(x@191+541ob(x@196+535ob(x@201+529ob(x@206+523ob(x@211+517ob(x@216+511ob(x@221+505ob(x@226+499ob(x@231+493ob(x@236+487ob(x@241+481ob(x@246+475ob(x@251+469ob(x@256+463ob(x@261+457ob(x@266+451ob(x@271+445ob(x@276+439ob(x@281+433ob(x@286+427ob(x@291+421ob(x@296+415ob(x@301+409ob(x@306+403ob(x@311+397ob(x@316+391ob(x@321+385ob(x@326+379ob(x@331+373ob(x@336+367ob(x@341+361ob(x@346+355ob(x@351+349ob(x@356+343ob(x@361+337ob(x@366+331ob(x@371+325ob(x@376+319ob(x@381+313ob(x@386+307ob(x@391+301ob(x@396+295ob(x@401+289ob(x@406+283ob(x@411+277ob(x@416+271ob(x@421+265ob(x@426+259ob(x@431+253ob(x@436+247ob(x@441+241ob(x@446+235ob(x@451+229ob(x@456+223ob(x@461+217ob(x@466+211ob(x@471+205ob(x@476+199ob(x@481+193ob(x@486+187ob(x@491+181ob(x@496+175ob(x@501+169ob(x@506+163ob(x@511+157ob(x@516+151ob(x@521+145ob(x@526+139ob(x@531+133ob(x@536+127ob(x@541+121ob(x@546+115ob(x@551+109ob(x@556+103ob(x@561+97ob(x@566+91ob(x@571+85ob(x@576+79ob(x@581+73ob(x@586+67ob(x@591+61ob(x@596+55ob(x@601+49ob(x@606+43ob(x@611+37ob(x@616+31ob(x@621+25ob(x@626+19ob(x@631+13ob(x@636+7ob(x@641+1nu<1>)))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))); members (b@6+763ob/2+767<{"x":{"x":{"x":{"x":{"x":{"x":…763>)' . P.Missing . "; with a {b={x={x={x={x=…}}}}}0" . P.Unlisted . "; a of it {}; none of it {}; a and \E of it {}",
		'{"a":true,"b":false,"c":null}', "{a=1,b=0,c=null}; exact {a=true,b=false,c=null}; tree (a@6+4bo<true>,b@15+5bo<false>,c@25+4nu<null>); members (a@6+4bo/2+8<true>,b@15+5bo/11+9<false>,c@25+4nu/21+8<null>)" . P.Inner . "; with a {a=1,b=0,c=null}0" . P.Unlisted . "; a of it {a=1}; none of it {}; a and \E of it {a=1}",
		'{"c":[true,"\n",{"d":false}],"a":[1,"\n",null]}', "{a=[1,'¶',null],c=[1,'¶',{d=0}]}; exact {a=[1,'¶',null],c=[true,'¶',{d=false}]}; tree (a@34+13ar<[1," . '"' . "\n" . '"' . ",null]>,c@6+23ar<[true," . '"' . "\n" . '"' . ",{" . '"' . "d" . '"' . ":false}]>); members (a@34+13ar/30+17<[1," . '"' . "\n" . '"' . ",null]>,c@6+23ar/2+27<[true," . '"' . "\n" . '"' . ",{" . '"' . "d" . '"' . ":false}]>)" . P.Inner . "; with a {a=[1,'¶',null],c=[1,'¶',{d=0}]}0" . P.Unlisted . "; a of it {a=[1,'¶',null]}; none of it {}; a and \E of it {a=[1,'¶',null]}",
		'{"c":{"x":[1,2],"y":{"z":"\u0041"}},"a":2}', "{a=2,c={x=[1,2],y={z='A'}}}; exact; tree (a@41+1nu<2>,c@6+30ob(x@11+5ar<[1,2]>,y@21+14ob(z@26+8st<" . '"' . "\u0041" . '"' . ">))); members (a@41+1nu/37+5<2>,c@6+30ob/2+34<{" . '"' . "x" . '"' . ":[1,2]," . '"' . "y" . '"' . ":{" . '"' . "z" . '"' . ":" . '"' . "\u0041" . '"' . "}}>)" . P.Inner . "; with a {a=2,c={x=[1,2],y={z='A'}}}0" . P.Unlisted . "; a of it {a=2}; none of it {}; a and \E of it {a=2}"]
}

; Arrays.
_JsonReading_Arrays() {
	P := JsonReadingPiece
	return ["[]", "[]" . P.Scalar . "; with a []0; elements; a and b of each" . P.Unkeyed,
		"[ ]", "[]" . P.Scalar . "; with a []0; elements; a and b of each" . P.Unkeyed,
		"[¶→←]", "[]" . P.Scalar . "; with a []0; elements; a and b of each" . P.Unkeyed,
		"[1]", "[1]" . P.Scalar . "; with a [1]0; elements [2+11]" . P.Plain . P.Unkeyed,
		"[1,2]", "[1,2]" . P.Scalar . "; with a [1,2]0; elements [2+11,4+12]" . P.Plain . P.Unkeyed,
		"[1, 2 , 3]", "[1,2,3]" . P.Scalar . "; with a [1,2,3]0; elements [2+11,5+12,9+13]" . P.Plain . P.Unkeyed,
		"[1,]", "refused invalid number at position 4.; exact; tree; members; members of a; with a; elements" . P.Plain . "; a of it; none of it; a and \E of it",
		"[,1]", "refused invalid number at position 2." . P.Everybody,
		"[1,,2]", "refused invalid number at position 4.; exact; tree; members; members of a; with a; elements" . P.Plain . "; a of it; none of it; a and \E of it",
		"[1 2]", "refused expected ',' or ']' at position 4.; exact; tree; members; members of a; with a; elements" . P.Plain . "; a of it; none of it; a and \E of it",
		"[1", "refused expected ',' or ']' at position 3.; exact; tree; members; members of a; with a; elements" . P.Plain . "; a of it; none of it; a and \E of it",
		"[", "refused unexpected end of input." . P.Everybody,
		"[1,", "refused unexpected end of input.; exact; tree; members; members of a; with a; elements" . P.Plain . "; a of it; none of it; a and \E of it",
		"[1}", "refused expected ',' or ']' at position 3.; exact; tree; members; members of a; with a; elements" . P.Plain . "; a of it; none of it; a and \E of it",
		"[1]]", "refused unexpected trailing data at position 4.; exact; tree; members; members of a; with a; elements" . P.Plain . "; a of it; none of it; a and \E of it",
		"[1] x", "refused unexpected trailing data at position 5.; exact; tree; members; members of a; with a; elements" . P.Plain . "; a of it; none of it; a and \E of it",
		" [1] ", "[1]" . P.Scalar . "; with a [1]0; elements [3+11]" . P.Plain . P.Unkeyed,
		"[[]]", "[[]]" . P.Scalar . "; with a [[]]0; elements [2+2[]]" . P.Plain . P.Unkeyed,
		"[[],[]]", "[[],[]]" . P.Scalar . "; with a [[],[]]0; elements [2+2[],5+2[]]" . P.Plain . P.Unkeyed,
		"[[1],[2,[3]]]", "[[1],[2,[3]]]" . P.Scalar . "; with a [[1],[2,[3]]]0; elements [2+3[1],6+7[2,[3]]]" . P.Plain . P.Unkeyed,
		"[[1] 2]", "refused expected ',' or ']' at position 6.; exact; tree; members; members of a; with a; elements" . P.Plain . "; a of it; none of it; a and \E of it",
		'["a","b"]', "['a','b']" . P.Scalar . "; with a ['a','b']0; elements [2+3'a',6+3'b']" . P.Plain . P.Unkeyed,
		'["a" ,"b" ]', "['a','b']" . P.Scalar . "; with a ['a','b']0; elements [2+3'a',7+3'b']" . P.Plain . P.Unkeyed,
		'["a"b"]', "refused expected ',' or ']' at position 5.; exact; tree; members; members of a; with a; elements" . P.Plain . "; a of it; none of it; a and \E of it",
		"[true,false,null]", "[1,0,null]; exact [true,false,null]; tree refused Selected JSON member is not an object.; members refused Selected JSON member is not an object." . P.Inner . "; with a [1,0,null]0; elements [2+41,7+50,13+4null]" . P.Plain . P.Unkeyed,
		"[1.5,2]", "[~1.5,2]" . P.Scalar . "; with a [~1.5,2]0; elements [2+3~1.5,6+12]" . P.Plain . P.Unkeyed,
		'[1e2,"x"]', "[~100.0,'x']" . P.Scalar . "; with a [~100.0,'x']0; elements [2+3~100.0,6+3'x']" . P.Plain . P.Unkeyed,
		'[1,"\n"]', "[1,'¶']" . P.Scalar . "; with a [1,'¶']0; elements [2+11,4+4'¶']" . P.Plain . P.Unkeyed,
		'["▲",1]', "['▲',1]" . P.Scalar . "; with a ['▲',1]0; elements [2+3'▲',6+11]" . P.Plain . P.Unkeyed,
		'[{"a":1},{"a":2,"b":3}]', "[{a=1},{a=2,b=3}]" . P.Scalar . "; with a [{a=1},{a=2,b=3}]0; elements [2+7{a=1},10+13{a=2,b=3}]; a and b of each [2+7{a=1},10+13{a=2,b=3}]" . P.Unkeyed,
		'[{"a":1} ,2]', "[{a=1},2]" . P.Scalar . "; with a [{a=1},2]0; elements [2+7{a=1},11+12]; a and b of each refused JSON array element 2 is not an object." . P.Unkeyed,
		'[{"a":1},{"c":2,"a":3}]', "[{a=1},{a=3,c=2}]" . P.Scalar . "; with a [{a=1},{a=3,c=2}]0; elements [2+7{a=1},10+13{a=3,c=2}]; a and b of each [2+7{a=1},10+13{a=3}]" . P.Unkeyed,
		'[ {"b":[1,{"a":5}],"a":"x"} ]', "[{a='x',b=[1,{a=5}]}]" . P.Scalar . "; with a [{a='x',b=[1,{a=5}]}]0; elements [3+25{a='x',b=[1,{a=5}]}]; a and b of each [3+25{a='x',b=[1,{a=5}]}]" . P.Unkeyed,
		'[{"a":1}', "refused expected ',' or ']' at position 9." . P.Everybody,
		'[{"a":1},', "refused unexpected end of input." . P.Everybody,
		'[{"a":1} {"a":2}]', "refused expected ',' or ']' at position 10." . P.Everybody,
		'[{"a":1}]x', "refused unexpected trailing data at position 10." . P.Everybody,
		'[{"a":1},{"a":2', "refused expected ',' or '}' at position 16." . P.Everybody,
		'[{"b":«126:[»1«126:]»}]', "[{b=[[[…]]]}]" . P.Scalar . "; with a [{b=[[[…]]]}]0; elements [2+259{b=[[[…]]]}]; a and b of each [2+259{b=[[[…]]]}]" . P.Unkeyed,
		'[{"b":«127:[»1«127:]»}]', "refused maximum nesting depth exceeded at position 133." . P.Everybody,
		'[ { "c\n" :[ ] , "a" :"x\n" } , { } ] ', "[{a='x¶',c¶=[]},{}]" . P.Scalar . "; with a [{a='x¶',c¶=[]},{}]0; elements [3+29{a='x¶',c¶=[]},35+3{}]; a and b of each [3+29{a='x¶'},35+3{}]" . P.Unkeyed,
		'[→{→"c\n"→:→[→]→,→"a"→:→"x\n"→}→,→{→}→]→', "[{a='x¶',c¶=[]},{}]" . P.Scalar . "; with a [{a='x¶',c¶=[]},{}]0; elements [3+29{a='x¶',c¶=[]},35+3{}]; a and b of each [3+29{a='x¶'},35+3{}]" . P.Unkeyed,
		'[¶{¶"c\n"¶:¶[¶]¶,¶"a"¶:¶"x\n"¶}¶,¶{¶}¶]¶', "[{a='x¶',c¶=[]},{}]" . P.Scalar . "; with a [{a='x¶',c¶=[]},{}]0; elements [3+29{a='x¶',c¶=[]},35+3{}]; a and b of each [3+29{a='x¶'},35+3{}]" . P.Unkeyed,
		'[←{←"c\n"←:←[←]←,←"a"←:←"x\n"←}←,←{←}←]←', "[{a='x¶',c¶=[]},{}]" . P.Scalar . "; with a [{a='x¶',c¶=[]},{}]0; elements [3+29{a='x¶',c¶=[]},35+3{}]; a and b of each [3+29{a='x¶'},35+3{}]" . P.Unkeyed,
		'[{"', "refused unterminated string starting near position 4." . P.Everybody,
		'["', "refused unterminated string starting near position 3." . P.Everybody]
}

; Texts.
_JsonReading_Texts() {
	P := JsonReadingPiece
	return ['""', "''" . P.Scalar . "; with a ''0" . P.Unlisted . P.Unkeyed,
		'"a"', "'a'" . P.Scalar . "; with a 'a'0" . P.Unlisted . P.Unkeyed,
		'"a', "refused unterminated string starting near position 3." . P.Everybody,
		'"a"b', "refused unexpected trailing data at position 4." . P.Everybody,
		'"é😀"', "'é😀'" . P.Scalar . "; with a 'é😀'0" . P.Unlisted . P.Unkeyed,
		'"a``b"', "'a``b'" . P.Scalar . "; with a 'a``b'0" . P.Unlisted . P.Unkeyed,
		'"a→b"', "refused unescaped control character at position 3." . P.Everybody,
		'"a¶b"', "refused unescaped control character at position 3." . P.Everybody,
		'"a←b"', "refused unescaped control character at position 3." . P.Everybody,
		'"\""', "'" . '"' . "'" . P.Scalar . "; with a '" . '"' . "'0" . P.Unlisted . P.Unkeyed,
		'"\\"', "'\'" . P.Scalar . "; with a '\'0" . P.Unlisted . P.Unkeyed,
		'"\/\b\f\n\r\t"', "'/<8><12>¶←→'" . P.Scalar . "; with a '/<8><12>¶←→'0" . P.Unlisted . P.Unkeyed,
		'"\u00e9"', "'é'" . P.Scalar . "; with a 'é'0" . P.Unlisted . P.Unkeyed,
		'"\u00E9x"', "'éx'" . P.Scalar . "; with a 'éx'0" . P.Unlisted . P.Unkeyed,
		'"\ud83d\ude00"', "'😀'" . P.Scalar . "; with a '😀'0" . P.Unlisted . P.Unkeyed,
		'"\ud83d"', "refused high surrogate without low surrogate at position 8." . P.Everybody,
		'"\ud83dx"', "refused high surrogate without low surrogate at position 8." . P.Everybody,
		'"\ud83d\n"', "refused high surrogate without low surrogate at position 8." . P.Everybody,
		'"\ud83d\u0041"', "refused high surrogate without low surrogate at position 8." . P.Everybody,
		'"\ude00"', "refused isolated low surrogate at position 4." . P.Everybody,
		'"\u00g0"', "refused invalid \u escape at position 4." . P.Everybody,
		'"\u00"', "refused invalid \u escape at position 4." . P.Everybody,
		'"\u"', "refused invalid \u escape at position 4." . P.Everybody,
		'"\q"', "refused invalid escape sequence at position 4." . P.Everybody,
		'"\"', "refused unterminated string starting near position 4." . P.Everybody,
		'"\', "refused invalid escape sequence at position 4." . P.Everybody,
		'"\u0000"', "'<0>'" . P.Scalar . "; with a '<0>'0" . P.Unlisted . P.Unkeyed,
		'"\u001f"', "'<31>'" . P.Scalar . "; with a '<31>'0" . P.Unlisted . P.Unkeyed,
		'"▲"', "'▲'" . P.Scalar . "; with a '▲'0" . P.Unlisted . P.Unkeyed,
		'"▼"', "'▼'" . P.Scalar . "; with a '▼'0" . P.Unlisted . P.Unkeyed,
		'"▲▼"', "'𐀀'" . P.Scalar . "; with a '𐀀'0" . P.Unlisted . P.Unkeyed,
		'"x▲"', "'x▲'" . P.Scalar . "; with a 'x▲'0" . P.Unlisted . P.Unkeyed]
}

; Numbers and words, and what nests deep.
_JsonReading_Scalars() {
	P := JsonReadingPiece
	return ["", "refused unexpected end of input." . P.Everybody,
		"  ", "refused unexpected end of input." . P.Everybody,
		"null", "null" . P.Scalar . "; with a null0" . P.Unlisted . P.Unkeyed,
		"true", "1; exact true; tree refused Selected JSON member is not an object.; members refused Selected JSON member is not an object." . P.Inner . "; with a 10" . P.Unlisted . P.Unkeyed,
		"false", "0; exact false; tree refused Selected JSON member is not an object.; members refused Selected JSON member is not an object." . P.Inner . "; with a" . P.Unlisted . P.Unkeyed,
		"0", "0" . P.Scalar . "; with a" . P.Unlisted . P.Unkeyed,
		"-0", "0" . P.Scalar . "; with a" . P.Unlisted . P.Unkeyed,
		"1", "1" . P.Scalar . "; with a 10" . P.Unlisted . P.Unkeyed,
		"-1", "-1" . P.Scalar . "; with a -10" . P.Unlisted . P.Unkeyed,
		"12", "12" . P.Scalar . "; with a 120" . P.Unlisted . P.Unkeyed,
		"01", "refused invalid number at position 1." . P.Everybody,
		"-", "refused invalid number at position 1." . P.Everybody,
		"--1", "refused invalid number at position 1." . P.Everybody,
		"+1", "refused invalid number at position 1." . P.Everybody,
		"1.5", "~1.5" . P.Scalar . "; with a ~1.50" . P.Unlisted . P.Unkeyed,
		"-1.5e3", "~-1500.0" . P.Scalar . "; with a ~-1500.00" . P.Unlisted . P.Unkeyed,
		"1E+2", "~100.0" . P.Scalar . "; with a ~100.00" . P.Unlisted . P.Unkeyed,
		"1e-2", "~0.01" . P.Scalar . "; with a ~0.010" . P.Unlisted . P.Unkeyed,
		"1.", "refused invalid number at position 1." . P.Everybody,
		".5", "refused invalid number at position 1." . P.Everybody,
		"1e", "refused invalid number at position 1." . P.Everybody,
		"1e+", "refused invalid number at position 1." . P.Everybody,
		"1.5.2", "refused invalid number at position 1." . P.Everybody,
		"123456789012345678", "123456789012345678" . P.Scalar . "; with a 1234567890123456780" . P.Unlisted . P.Unkeyed,
		"-123456789012345678", "-123456789012345678" . P.Scalar . "; with a -1234567890123456780" . P.Unlisted . P.Unkeyed,
		"1234567890123456789", "1234567890123456789" . P.Scalar . "; with a 12345678901234567890" . P.Unlisted . P.Unkeyed,
		"9223372036854775807", "9223372036854775807" . P.Scalar . "; with a 92233720368547758070" . P.Unlisted . P.Unkeyed,
		"9223372036854775808", "refused integer out of range at position 1." . P.Everybody,
		"-9223372036854775808", "-9223372036854775808" . P.Scalar . "; with a -92233720368547758080" . P.Unlisted . P.Unkeyed,
		"-9223372036854775809", "refused integer out of range at position 1." . P.Everybody,
		"12345678901234567890", "refused integer out of range at position 1." . P.Everybody,
		"1e400", "refused number must be finite at position 1." . P.Everybody,
		"1x", "refused unexpected trailing data at position 2." . P.Everybody,
		"tru", "refused expected boolean literal at position 1." . P.Everybody,
		"trues", "refused unexpected trailing data at position 5." . P.Everybody,
		"nul", "refused expected 'null' literal at position 1." . P.Everybody,
		"nulls", "refused unexpected trailing data at position 5." . P.Everybody,
		"fals", "refused expected boolean literal at position 1." . P.Everybody,
		"falsey", "refused unexpected trailing data at position 6." . P.Everybody,
		"True", "refused invalid number at position 1." . P.Everybody,
		"Null", "refused invalid number at position 1." . P.Everybody,
		'a"', "refused invalid number at position 1." . P.Everybody,
		"«128:[»1«128:]»", "[[[[[…]]]]]" . P.Scalar . "; with a [[[[[…]]]]]0; elements [2+255[[[[…]]]]]" . P.Plain . P.Unkeyed,
		"«129:[»1«129:]»", "refused maximum nesting depth exceeded at position 129." . P.Everybody,
		"«127:[»[]«127:]»", "[[[[[…]]]]]" . P.Scalar . "; with a [[[[[…]]]]]0; elements [2+254[[[[…]]]]]" . P.Plain . P.Unkeyed,
		"«128:[»[]«128:]»", "refused maximum nesting depth exceeded at position 129." . P.Everybody,
		'«128:{"a":»1«128:}»', '{a={a={a={a={a=…}}}}}; exact; tree (a@6+763ob(a@11+757ob(a@16+751ob(a@21+745ob(a@26+739ob(a@31+733ob(a@36+727ob(a@41+721ob(a@46+715ob(a@51+709ob(a@56+703ob(a@61+697ob(a@66+691ob(a@71+685ob(a@76+679ob(a@81+673ob(a@86+667ob(a@91+661ob(a@96+655ob(a@101+649ob(a@106+643ob(a@111+637ob(a@116+631ob(a@121+625ob(a@126+619ob(a@131+613ob(a@136+607ob(a@141+601ob(a@146+595ob(a@151+589ob(a@156+583ob(a@161+577ob(a@166+571ob(a@171+565ob(a@176+559ob(a@181+553ob(a@186+547ob(a@191+541ob(a@196+535ob(a@201+529ob(a@206+523ob(a@211+517ob(a@216+511ob(a@221+505ob(a@226+499ob(a@231+493ob(a@236+487ob(a@241+481ob(a@246+475ob(a@251+469ob(a@256+463ob(a@261+457ob(a@266+451ob(a@271+445ob(a@276+439ob(a@281+433ob(a@286+427ob(a@291+421ob(a@296+415ob(a@301+409ob(a@306+403ob(a@311+397ob(a@316+391ob(a@321+385ob(a@326+379ob(a@331+373ob(a@336+367ob(a@341+361ob(a@346+355ob(a@351+349ob(a@356+343ob(a@361+337ob(a@366+331ob(a@371+325ob(a@376+319ob(a@381+313ob(a@386+307ob(a@391+301ob(a@396+295ob(a@401+289ob(a@406+283ob(a@411+277ob(a@416+271ob(a@421+265ob(a@426+259ob(a@431+253ob(a@436+247ob(a@441+241ob(a@446+235ob(a@451+229ob(a@456+223ob(a@461+217ob(a@466+211ob(a@471+205ob(a@476+199ob(a@481+193ob(a@486+187ob(a@491+181ob(a@496+175ob(a@501+169ob(a@506+163ob(a@511+157ob(a@516+151ob(a@521+145ob(a@526+139ob(a@531+133ob(a@536+127ob(a@541+121ob(a@546+115ob(a@551+109ob(a@556+103ob(a@561+97ob(a@566+91ob(a@571+85ob(a@576+79ob(a@581+73ob(a@586+67ob(a@591+61ob(a@596+55ob(a@601+49ob(a@606+43ob(a@611+37ob(a@616+31ob(a@621+25ob(a@626+19ob(a@631+13ob(a@636+7ob(a@641+1nu<1>)))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))); members (a@6+763ob/2+767<{"a":{"a":{"a":{"a":{"a":{"a":…763>); members of a (a@11+757ob/7+761<{"a":{"a":{"a":{"a":{"a":{"a":…757>); with a {a={a={a={a={a=…}}}}}(a@11+757ob(a@16+751ob(a@21+745ob(a@26+739ob(a@31+733ob(a@36+727ob(a@41+721ob(a@46+715ob(a@51+709ob(a@56+703ob(a@61+697ob(a@66+691ob(a@71+685ob(a@76+679ob(a@81+673ob(a@86+667ob(a@91+661ob(a@96+655ob(a@101+649ob(a@106+643ob(a@111+637ob(a@116+631ob(a@121+625ob(a@126+619ob(a@131+613ob(a@136+607ob(a@141+601ob(a@146+595ob(a@151+589ob(a@156+583ob(a@161+577ob(a@166+571ob(a@171+565ob(a@176+559ob(a@181+553ob(a@186+547ob(a@191+541ob(a@196+535ob(a@201+529ob(a@206+523ob(a@211+517ob(a@216+511ob(a@221+505ob(a@226+499ob(a@231+493ob(a@236+487ob(a@241+481ob(a@246+475ob(a@251+469ob(a@256+463ob(a@261+457ob(a@266+451ob(a@271+445ob(a@276+439ob(a@281+433ob(a@286+427ob(a@291+421ob(a@296+415ob(a@301+409ob(a@306+403ob(a@311+397ob(a@316+391ob(a@321+385ob(a@326+379ob(a@331+373ob(a@336+367ob(a@341+361ob(a@346+355ob(a@351+349ob(a@356+343ob(a@361+337ob(a@366+331ob(a@371+325ob(a@376+319ob(a@381+313ob(a@386+307ob(a@391+301ob(a@396+295ob(a@401+289ob(a@406+283ob(a@411+277ob(a@416+271ob(a@421+265ob(a@426+259ob(a@431+253ob(a@436+247ob(a@441+241ob(a@446+235ob(a@451+229ob(a@456+223ob(a@461+217ob(a@466+211ob(a@471+205ob(a@476+199ob(a@481+193ob(a@486+187ob(a@491+181ob(a@496+175ob(a@501+169ob(a@506+163ob(a@511+157ob(a@516+151ob(a@521+145ob(a@526+139ob(a@531+133ob(a@536+127ob(a@541+121ob(a@546+115ob(a@551+109ob(a@556+103ob(a@561+97ob(a@566+91ob(a@571+85ob(a@576+79ob(a@581+73ob(a@586+67ob(a@591+61ob(a@596+55ob(a@601+49ob(a@606+43ob(a@611+37ob(a@616+31ob(a@621+25ob(a@626+19ob(a@631+13ob(a@636+7ob(a@641+1nu<1>)))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))))' . P.Unlisted . "; a of it; none of it {}; a and \E of it",
		'«129:{"a":»1«129:}»', "refused maximum nesting depth exceeded at position 641." . P.Everybody,
		'«126:[»{"a":[1]}«126:]»', "[[[[[…]]]]]" . P.Scalar . "; with a [[[[[…]]]]]0; elements [2+259[[[[…]]]]]" . P.Plain . P.Unkeyed,
		'«125:[»{"a":[1]}«125:]»', "[[[[[…]]]]]" . P.Scalar . "; with a [[[[[…]]]]]0; elements [2+257[[[[…]]]]]" . P.Plain . P.Unkeyed,
		'«127:[»{"a":[1]}«127:]»', "refused maximum nesting depth exceeded at position 133." . P.Everybody,
		"«40:[1,»2«40:]»", "[1,[1,[1,[1,[…,…]]]]]" . P.Scalar . "; with a [1,[1,[1,[1,[…,…]]]]]0; elements [2+11,4+157[1,[1,[1,[…,…]]]]]" . P.Plain . P.Unkeyed,
		'«40:["\n",»2«40:]»', "['¶',['¶',['¶',['¶',['¶',…]]]]]" . P.Scalar . "; with a ['¶',['¶',['¶',['¶',['¶',…]]]]]0; elements [2+4'¶',7+274['¶',['¶',['¶',['¶',…]]]]]" . P.Plain . P.Unkeyed]
}

_JsonReading_All() {
	Expected := _JsonReading_Written()
	Expected.Push(_JsonReading_Objects1()*)
	Expected.Push(_JsonReading_Objects2()*)
	Expected.Push(_JsonReading_Arrays()*)
	Expected.Push(_JsonReading_Texts()*)
	Expected.Push(_JsonReading_Scalars()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\text\json_reading_body.ahk"))
}
Test("json reading: every reader of a text agrees on what it holds and on where it is broken (json-reading)", _JsonReading_All)
