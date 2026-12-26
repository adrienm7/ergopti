; tests/unit/hotstrings/engine/template/tags/test_tag_functions.ahk

; ==============================================================================
; MODULE: Template Tags: Functions and Blocks
; DESCRIPTION:
; How the functions after a variable are read, each with its argument, and the
; blocks: what repeats, what depends on a condition, and where the caret ends.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Functions =======
; ============================
; ============================

_TTF_Functions() {
	_TTG_ReadAll([["{clipboard|upper}", "clipboard@1 |upper"], ["{clipboard|upper|lower|trim}", "clipboard@1 |upper |lower |trim"],
		["{clipboard|}", "unknown_filter at 1 <>"], ["{clipboard|nope}", "unknown_filter at 1 <nope>"], ["{clipboard|Upper}", "unknown_filter at 1 <Upper>"],
		["{clipboard|upper:}", "unexpected_argument at 1 <upper>"], ["{clipboard|upper:x}", "unexpected_argument at 1 <upper>"],
		["{clipboard||upper}", "unknown_filter at 1 <>"], ["{clipboard|line}", "missing_argument at 1 <line>"], ["{clipboard|line:1}", "clipboard@1 |line n=1"],
		["{clipboard|line:999}", "clipboard@1 |line n=999"], ["{clipboard|line:1000}", "bad_argument at 1"], ["{clipboard|line:0}", "bad_argument at 1"],
		["{clipboard|line:}", "bad_argument at 1"], ["{clipboard|truncate:9999}", "clipboard@1 |truncate n=9999"],
		["{clipboard|number_lines}", "clipboard@1 |number_lines n=1"], ["{clipboard|number_lines:0}", "clipboard@1 |number_lines n=0"],
		["{clipboard|join_lines}", "clipboard@1 |join_lines text= "], ["{clipboard|join_lines:}", "clipboard@1 |join_lines"],
		["{clipboard|join_lines:\n\|}", "clipboard@1 |join_lines text=`n|"], ["{clipboard|replace:a,b}", "clipboard@1 |replace first=a second=b"],
		["{clipboard|replace:a,}", "clipboard@1 |replace first=a"], ["{clipboard|replace:,b}", "bad_argument at 1 <replace>"],
		["{clipboard|replace:a}", "bad_argument at 1 <replace>"], ["{clipboard|replace:a,b,c}", "bad_argument at 1 <replace>"],
		["{clipboard|replace:\,,\n}", "clipboard@1 |replace first=, second=`n"], ["{clipboard|replace}", "missing_argument at 1 <replace>"],
		["{clipboard|between:a,b}", "clipboard@1 |between first=a second=b"], ["{clipboard|between:,}", "clipboard@1 |between"],
		["{clipboard|between:,b}", "clipboard@1 |between second=b"], ["{clipboard|between:a}", "bad_argument at 1 <between>"],
		["{clipboard|between:a,b,c}", "bad_argument at 1 <between>"], ["{clipboard|regex:a+}", "clipboard@1 |regex program"],
		["{clipboard|regex:}", "bad_regex at 1 <regex>"], ["{clipboard|regex:(}", "bad_regex at 1 <regex>"],
		["{clipboard|regex:a\{2\}}", "clipboard@1 |regex program"], ["{clipboard|regex:a\{1001\}}", "bad_regex at 1 <regex>"],
		["{clipboard|regex:a\{1000\}}", "clipboard@1 |regex program"], ["{clipboard|regex:a\|b}", "clipboard@1 |regex program"],
		["{clipboard|regex:\d}", "clipboard@1 |regex program"], ["{clipboard|default:x}", "clipboard@1 |default text=x"],
		["{clipboard|default:}", "clipboard@1 |default"], ["{clipboard|default}", "missing_argument at 1 <default>"],
		["{clipboard|sort_lines}", "clipboard@1 |sort_lines text=asc"], ["{clipboard|sort_lines:desc}", "clipboard@1 |sort_lines text=desc"],
		["{clipboard|sort_lines:Desc}", "bad_argument at 1 <sort_lines>"], ["{clipboard|sort_lines:}", "bad_argument at 1 <sort_lines>"],
		["{clipboard|quote}", "clipboard@1 |quote text=double"], ["{clipboard|quote:french}", "clipboard@1 |quote text=french"],
		["{clipboard|pad:5}", "clipboard@1 |pad n=5 text=0"], ["{clipboard|pad:1}", "clipboard@1 |pad n=1 text=0"], ["{clipboard|pad:0}", "bad_argument at 1"],
		["{clipboard|pad:999}", "clipboard@1 |pad n=999 text=0"], ["{clipboard|pad:1000}", "bad_argument at 1"],
		["{clipboard|pad:5,x}", "clipboard@1 |pad n=5 text=x"], ["{clipboard|pad:5,}", "bad_argument at 1 <pad>"],
		["{clipboard|pad:5,xy}", "bad_argument at 1 <pad>"], ["{clipboard|pad:5,\,}", "clipboard@1 |pad n=5 text=,"],
		["{clipboard|pad:5,x,y}", "bad_argument at 1 <pad>"], ["{clipboard|pad:5,😀}", "clipboard@1 |pad n=5 text=😀"],
		["{clipboard|pad}", "missing_argument at 1 <pad>"], ["{clipboard|pad:x}", "bad_argument at 1"], ["{clipboard|pad:5,\n}", "clipboard@1 |pad n=5 text=`n"],
		["{clipboard|store:a}", "clipboard@1 |store name_arg=a"], ["{clipboard|store:a b}", "bad_argument at 1"],
		["{clipboard|store}", "missing_argument at 1 <store>"], ["{clipboard|paste}", "clipboard@1 |paste!"], ["{clipboard|upper|open}", "clipboard@1 |upper |open!"],
		["{clipboard|paste|upper}", "bad_argument at 1 <paste>"], ["{clipboard|open|paste}", "bad_argument at 1 <open>"],
		["{clipboard|open:x}", "unexpected_argument at 1 <open>"], ["{clipboard|hide}", "clipboard@1 |hide"], ["{clipboard|or_raw}", "clipboard@1 |or_raw"],
		["{enter|upper}", "unexpected_argument at 1 <enter>"], ["{type|upper}", "missing_argument at 1 <type>"], ["{beep|upper}", "unexpected_argument at 1 <beep>"],
		["{key:a|upper}", "unexpected_argument at 1 <key>"], ["{uuid|upper}", "uuid@1 |upper"], ["{get:a|paste}", "get@1 name_arg=a |paste!"],
		["{clipboard|default:a\|b|upper}", "clipboard@1 |default text=a|b |upper"]])
}
Test("template tags: the argument of each function (template-tag-functions)", _TTF_Functions)

_TTF_Numbers() {
	_TTG_ReadAll([["{clipboard|number}", "clipboard@1 |number"], ["{clipboard|number:}", "clipboard@1 |number"],
		["{clipboard|number:fr}", "clipboard@1 |number language=fr"], ["{clipboard|number:2}", "clipboard@1 |number decimals=2"],
		["{clipboard|number:0}", "clipboard@1 |number decimals=0"], ["{clipboard|number:10}", "clipboard@1 |number decimals=10"],
		["{clipboard|number:11}", "bad_argument at 1"], ["{clipboard|number:dot}", "clipboard@1 |number mark=dot"],
		["{clipboard|number:comma,fr,2}", "clipboard@1 |number language=fr mark=comma decimals=2"],
		["{clipboard|number:2,fr,dot}", "clipboard@1 |number language=fr mark=dot decimals=2"], ["{clipboard|number:fr,en}", "bad_argument at 1 <number>"],
		["{clipboard|number:2,2}", "bad_argument at 1 <number>"], ["{clipboard|number:0,0}", "bad_argument at 1 <number>"],
		["{clipboard|number:dot,comma}", "bad_argument at 1 <number>"], ["{clipboard|number:fr,}", "bad_argument at 1 <number>"],
		["{clipboard|number:,fr}", "bad_argument at 1 <number>"], ["{clipboard|number:x}", "bad_argument at 1 <number>"],
		["{clipboard|number:DOT}", "bad_argument at 1 <number>"], ["{clipboard|number:fr-FR}", "clipboard@1 |number language=fr-FR"],
		["{clipboard|number:zz}", "bad_argument at 1 <number>"], ["{clipboard|number:2x}", "bad_argument at 1 <number>"],
		["{clipboard|number:french}", "bad_argument at 1 <number>"], ["{clipboard|number_words}", "clipboard@1 |number_words"],
		["{clipboard|number_words:fr}", "clipboard@1 |number_words language=fr"], ["{clipboard|number_words:fr-BE}", "clipboard@1 |number_words language=fr-BE"],
		["{clipboard|number_words:2}", "bad_argument at 1 <number_words>"], ["{clipboard|number_words:dot}", "clipboard@1 |number_words mark=dot"],
		["{clipboard|number_words:it}", "bad_argument at 1 <number_words>"], ["{clipboard|number_words:fr,fr}", "bad_argument at 1 <number_words>"],
		["{clipboard|amount_words:en,comma}", "clipboard@1 |amount_words language=en mark=comma"],
		["{clipboard|amount_words:zz}", "bad_argument at 1 <amount_words>"]])
}
Test("template tags: the options of a written number, each once (template-tag-functions)", _TTF_Numbers)





; =========================
; =========================
; ======= 2/ Blocks =======
; =========================
; =========================

_TTF_Blocks() {
	_TTG_ReadAll([["{repeat:2}a{/repeat}", "repeat@1 2[<a>]"], ["{repeat:1}{/repeat}", "repeat@1 1[]"], ["{repeat:50}a{/repeat}", "repeat@1 50[<a>]"],
		["{repeat:51}a{/repeat}", "bad_argument at 1"], ["{repeat:0}a{/repeat}", "bad_argument at 1"], ["{repeat}a{/repeat}", "missing_argument at 1 <repeat>"],
		["{repeat:}a{/repeat}", "bad_argument at 1"], ["{repeat:2", "unbalanced_brace at 1"], ["{repeat:x}", "bad_argument at 1"],
		["{repeat|2}", "missing_argument at 1 <repeat>"], ["{repeat2}", "missing_argument at 1 <repeat>"], ["{repeat:2}a", "unclosed_block at 1 <repeat>"],
		["x{repeat:2}a{if:clipboard}b", "unclosed_block at 13 <if>"],
		["{repeat:2}{if:clipboard}a{/if}b{/repeat}c", "repeat@1 2[if@11 clipboard@11[<a>][], <b>], <c>"], ["{repeat:2}a{/if}", "unexpected_block_end at 12 </if>"],
		["{if:clipboard}a{/repeat}", "unexpected_block_end at 16 </repeat>"], ["{/repeat:x}", "unexpected_argument at 1 </repeat>"],
		["{repeat:2}a{/repeat x}", "unexpected_argument at 12 </repeat>"], ["{if:clipboard}a{/if:x}", "unexpected_argument at 16 </if>"],
		["{repeat:2}a{else}b{/repeat}", "unexpected_block_end at 12 <else>"], ["{if:clipboard}a{else}b{/if}c", "if@1 clipboard@1[<a>][<b>], <c>"],
		["{if:clipboard}{else}{/if}", "if@1 clipboard@1[][]"], ["{if:clipboard}a{else}b{else}c{/if}", "unexpected_block_end at 23 <else>"],
		["{if:clipboard}a{else:x}b{/if}", "unexpected_argument at 16 <else>"], ["{else:x}", "unexpected_argument at 1 <else>"],
		["{if}a{/if}", "missing_argument at 1 <if>"], ["{if|x}a{/if}", "missing_argument at 1 <if>"], ["{if:}a{/if}", "empty_tag at 1"],
		["{if:nope}a{/if}", "unknown_variable at 1 <nope>"],
		["{repeat:2}{repeat:2}{repeat:2}{repeat:2}a{/repeat}{/repeat}{/repeat}{/repeat}", "repeat@1 2[repeat@11 2[repeat@21 2[repeat@31 2[<a>]]]]"],
		["{repeat:2}{repeat:2}{repeat:2}{repeat:2}{repeat:2}a", "nesting_too_deep at 41 <repeat>"],
		["{repeat:2}{repeat:2}{repeat:2}{repeat:2}{if:clipboard}a", "nesting_too_deep at 41 <if>"],
		["{repeat:2}{/repeat}{repeat:2}{/repeat}{repeat:2}{/repeat}{repeat:2}{/repeat}{repeat:2}{/repeat}", "repeat@1 2[], repeat@20 2[], repeat@39 2[], repeat@58 2[], repeat@77 2[]"],
		["{if:clipboard=a}b{/if}", "if@1 clipboard@1 = <a>[<b>][]"], ["{if:clipboard!=a}b{/if}", "if@1 clipboard@1 != <a>[<b>][]"],
		["{if:clipboard~a}b{/if}", "if@1 clipboard@1 ~ <a>[<b>][]"], ["{if:clipboard!~a}b{/if}", "unknown_variable at 1 <clipboard!>"],
		["{if:clipboard=}b{/if}", "if@1 clipboard@1 = <>[<b>][]"], ["{if:clipboard=a=b}c{/if}", "if@1 clipboard@1 = <a=b>[<c>][]"],
		["{if:clipboard\=a}c{/if}", "unknown_variable at 1 <clipboard\=a>"], ["{if:clipboard=\n\}}c{/if}", "if@1 clipboard@1 = <`n}>[<c>][]"],
		["{if:clipboard|upper=A}b{/if}", "if@1 clipboard@1 |upper = <A>[<b>][]"],
		["{if:clipboard|default:a\=b=c}d{/if}", "if@1 clipboard@1 |default text=a=b = <c>[<d>][]"], ["{if:=a}b{/if}", "empty_tag at 1"],
		["{if:!=a}b{/if}", "empty_tag at 1"], ["{if:date=a}b{/if}", "if@1 date@1 = <a>[<b>][]"], ["{if:uuid}a{/if}", "if@1 uuid@1[<a>][]"],
		["{if:get:a}b{/if}", "if@1 get@1 name_arg=a[<b>][]"], ["{if:get:a=b}c{/if}", "if@1 get@1 name_arg=a = <b>[<c>][]"],
		["{if:key:a}b{/if}", "bad_condition at 1 <key>"], ["{if:type:a}b{/if}", "bad_condition at 1 <type>"], ["{if:enter}b{/if}", "bad_condition at 1 <enter>"],
		["{if:else}b{/if}", "bad_condition at 1 <else>"], ["{if:if:a|nope}b{/if}", "bad_condition at 1 <if>"],
		["{if:repeat:50}b{/if}", "bad_condition at 1 <repeat>"], ["{if:repeat:51}b{/if}", "bad_argument at 1"],
		["{if:repeat:1}b{/if}", "bad_condition at 1 <repeat>"], ["{if:repeat:0}b{/if}", "bad_argument at 1"],
		["{if:clipboard|open}b{/if}", "bad_condition at 1 <open>"], ["{if:clipboard|upper|paste=a}b{/if}", "bad_condition at 1 <paste>"],
		["{if:pi:iban=a}b{/if}", "if@1 pi@1 field=iban = <a>[<b>][]"], ["{if:password}a{/if}", "secret if@1 password@1 n=20[<a>][]"]])
}
Test("template tags: blocks open, close and nest (template-tag-functions)", _TTF_Blocks)

_TTF_Cursor() {
	_TTG_ReadAll([["{cursor}", "cursor@1"], ["a{cursor}b", "<a>, cursor@2, <b>"], ["{cursor}{cursor}", "duplicate_cursor at 9"],
		["{cursor}{space}", "cursor@1, space@9"], ["{cursor}{type:a}", "cursor@1, type@9 text=a"], ["{cursor}{clipboard|upper}", "cursor@1, clipboard@9 |upper"],
		["{cursor}{clipboard|open}", "cursor_not_last at 9 <clipboard>"], ["{cursor}{clipboard|upper|paste}", "cursor_not_last at 9 <clipboard>"],
		["{cursor}{set:a=b}", "cursor@1, set@9 name_arg=a text=b"], ["{cursor}{key:a}", "cursor_not_last at 9 <key>"],
		["{cursor}{enter}", "cursor_not_last at 9 <enter>"], ["{cursor}{tab}", "cursor_not_last at 9 <tab>"], ["{cursor}{wait:1}", "cursor_not_last at 9 <wait>"],
		["{cursor}{sleep:1}", "cursor_not_last at 9 <sleep>"], ["{cursor}{paste:a}", "cursor_not_last at 9 <paste>"],
		["{cursor}{notify:a}", "cursor_not_last at 9 <notify>"], ["{cursor}{beep}", "cursor_not_last at 9 <beep>"],
		["{cursor}{open:https://a}", "cursor_not_last at 9 <open>"], ["{cursor}{workflow:a}", "cursor_not_last at 9 <workflow>"],
		["{enter}{cursor}a", "enter@1, cursor@8, <a>"], ["{repeat:2}{cursor}{/repeat}", "cursor_not_last at 11 <cursor>"],
		["{repeat:2}{if:clipboard}{cursor}{/if}{/repeat}", "cursor_not_last at 25 <cursor>"], ["{if:clipboard}{cursor}{/if}", "if@1 clipboard@1[cursor@15][]"],
		["{if:clipboard}{cursor}{/if}{enter}", "cursor_not_last at 28 <enter>"], ["{cursor}{repeat:2}a{/repeat}", "cursor@1, repeat@9 2[<a>]"],
		["{cursor}{if:clipboard}a{/if}", "cursor@1, if@9 clipboard@9[<a>][]"], ["{cursor}{if:clipboard}{enter}{/if}", "cursor_not_last at 23 <enter>"],
		["{cursor}a{password}", "secret cursor@1, <a>, password@10 n=20"]])
}
Test("template tags: nothing acts after the caret is placed (template-tag-functions)", _TTF_Cursor)

_TTF_Limits() {
	Sets := ""
	loop 16
		Sets .= "{set:v" . A_Index . "=1}"
	Verdict := (Template) => RegExReplace(_TTG_Read(Template), "s)^(set|secret|<).*", "read")
	AssertExact("read", Verdict(Sets), "sixteen names")
	AssertExact("read", Verdict(Sets . "{set:v1=2}{clipboard|store:v2}{get:other}"), "the same names again")
	AssertExact("too_many_locals at 1", Verdict(Sets . "{set:w=1}"), "one name more")
	AssertExact("too_many_locals at 1", Verdict(Sets . "{clipboard|store:w}"), "stored by a function")
	AssertExact("read", Verdict(HsTplRepeat("a", 2000)), "the longest text")
	AssertExact("read", Verdict(HsTplRepeat("😀", 2000)), "an emoji is one character")
	AssertExact("template_too_long at 1", Verdict(HsTplRepeat("a", 2001)), "one character more")
	AssertExact("secret password@1 n=20, clipboard@11", _TTG_Read("{password}{clipboard}"))
}
Test("template tags: how many names and how long a text (template-tag-functions)", _TTF_Limits)
