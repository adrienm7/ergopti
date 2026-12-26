; tests/unit/hotstrings/engine/template/tags/test_plain_tags.ahk

; ==============================================================================
; MODULE: Template Tags As Read
; DESCRIPTION:
; What each tag of a template becomes when a hotstring is loaded: its place, its
; argument, its functions; and, when it is refused, why, where and by what name.
; The answers are those of the engine the other systems share.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Reading =======
; ==========================
; ==========================

; Fields as « name=value », those left empty unsaid.
_TTG_Fields(Node, Names) {
	Text := ""
	for Name in Names
		if (Node.%Name% !== "")
			Text .= " " . Name . "=" . Node.%Name%
	return Text
}

_TTG_Date(Date) {
	Text := ""
	for Offset in Date.offsets
		Text .= Offset.amount . (Offset.weekday !== "" ? "wd" . Offset.weekday : Offset.unit) . " "
	if IsObject(Date.tokens)
		for Piece in Date.tokens
			Text .= Piece.kind == "literal" ? "<" . Piece.text . ">" : Piece.text . "/"
	return Text . (Date.style !== "" ? "style " . Date.style : "")
}

_TTG_Variable(Node) {
	Text := Node.name . "@" . Node.pos . _TTG_Fields(Node, ["n", "field", "path", "min", "max", "name_arg", "text", "ms", "workflow", "url", "category"])
	if (IsObject(Node.date) && _TTG_Date(Node.date) != "")
		Text .= " date=(" . _TTG_Date(Node.date) . ")"
	Text .= Node.expression == "" ? "" : IsObject(Node.expression) ? " tree" : " " . Node.expression
	if (Node.options != "") {
		Text .= " options="
		for Index, Option in Node.options
			Text .= (Index > 1 ? "/" : "") . Option
	}
	if (Node.chord != "") {
		Names := ""
		for Name in Node.chord.modifiers
			Names .= (Names == "" ? "" : "+") . Name
		Text .= " chord=" . Names . ":" . Node.chord.key . "*" . Node.chord.count
	}
	for Filter in Node.filters
		Text .= " |" . Filter.name . (Filter.sink ? "!" : "") . _TTG_Fields(Filter, ["n", "first", "second", "text", "name_arg", "language", "mark", "decimals"])
			. (Filter.program == "" ? "" : IsObject(Filter.program) ? " program" : " " . Filter.program)
	return Text
}

_TTG_List(Nodes) {
	Text := ""
	for Index, Node in Nodes {
		Text .= Index > 1 ? ", " : ""
		if (Node.t == "text")
			Text .= "<" . Node.s . ">"
		else if (Node.t == "repeat")
			Text .= "repeat@" . Node.pos . " " . Node.n . "[" . _TTG_List(Node.body) . "]"
		else if (Node.t == "if")
			Text .= "if@" . Node.pos . " " . _TTG_Variable(Node.condition.subject) . (Node.condition.operator == "" ? Node.condition.value : " " . Node.condition.operator . " <" . Node.condition.value . ">")
				. "[" . _TTG_List(Node.yes) . "][" . _TTG_List(Node.no) . "]"
		else
			Text .= Node.t == "var" ? _TTG_Variable(Node) : "?" . Node.t
	}
	return Text
}

; A template as one line: its parts, or « reason at place <name> ».
_TTG_Read(Template, Os := "windows") {
	Result := HsTplCompile(HsTplSharedRegistry(), Template, Os)
	if !Result["ok"]
		return Result["reason"] . " at " . Result["pos"] . (Result.Has("name") ? " <" . Result["name"] . ">" : "")
	Draw := Result["draw"]
	return (Result["secret"] ? "secret " : "") . (Draw == "" ? "" : IsObject(Draw) ? "draw " . Draw.from . " " . Draw.category . " " : Draw) . _TTG_List(Result["nodes"])
}

_TTG_ReadAll(Rows) {
	for Row in Rows
		AssertExact(Row[2], _TTG_Read(Row[1], Row.Length > 2 ? Row[3] : "windows"), "« " . Row[1] . " »")
}





; ======================================
; ======================================
; ======= 2/ Texts and arguments =======
; ======================================
; ======================================

_TTG_Texts() {
	_TTG_ReadAll([["", ""], ["a", "<a>"], ["a{{b}}c", "<a{b}c>"], ["{{", "<{>"], ["}}", "<}>"], ["{{}}", "<{}>"], ["{{{{", "<{{>"],
		["{{{clipboard}}}", "<{>, clipboard@3, <}>"], ["é😀{enter}", "<é😀>, enter@3"], ["é😀{nope}", "unknown_variable at 3 <nope>"], ["a}", "unbalanced_brace at 2"],
		["😀a}b", "unbalanced_brace at 3"], ["{", "unbalanced_brace at 1"], ["a{", "unbalanced_brace at 2"], ["a{clipboard", "unbalanced_brace at 2"],
		["{a{b}", "unbalanced_brace at 1"], ["{type:a\}b}", "type@1 text=a}b"], ["{type:a\{b}", "type@1 text=a{b"], ["{type:a\", "unbalanced_brace at 1"],
		["{}", "empty_tag at 1"], ["ab{}", "empty_tag at 3"], ["{:}", "empty_tag at 1"], ["{|upper}", "empty_tag at 1"], ["{:x}", "empty_tag at 1"],
		["{Clipboard}", "unknown_variable at 1 <Clipboard>"], ["{CLIPBOARD}", "unknown_variable at 1 <CLIPBOARD>"],
		["{clipboard2}", "unknown_variable at 1 <clipboard2>"], ["{ clipboard}", "unknown_variable at 1 < clipboard>"],
		["{clipboard }", "unknown_variable at 1 <clipboard >"], ["{nope}", "unknown_variable at 1 <nope>"], ["a{nope:x}", "unknown_variable at 2 <nope>"],
		["{ask:x}", "unavailable_on_os at 1 <ask>"], ["{click}", "unavailable_on_os at 1 <click>"], ["{}{", "empty_tag at 1"],
		["{enter}a{tab}b{space}", "enter@1, <a>, tab@9, <b>, space@15"], ["{else}", "unexpected_block_end at 1 <else>"], ["{/if}", "unexpected_block_end at 1 </if>"],
		["{/repeat}", "unexpected_block_end at 1 </repeat>"], ["{/else}", "unknown_variable at 1 </else>"], ["{/}", "unknown_variable at 1 </>"],
		["a{enter}{", "unbalanced_brace at 9"]])
}
Test("template tags: plain text, braces and unknown names (template-tags)", _TTG_Texts)

_TTG_Systems() {
	_TTG_ReadAll([["{ask:x}", "ask@1 text=x", ""], ["{click}", "click@1", ""], ["{cursor}{ask:x}", "cursor_not_last at 9 <ask>", ""],
		["{cursor}{click}", "cursor_not_last at 9 <click>", ""], ["{clipboard_history:2}", "unavailable_on_os at 1 <clipboard_history>", "linux"],
		["{clipboard_history:2}", "unavailable_on_os at 1 <clipboard_history>", "macos"], ["{clipboard_history:25}", "clipboard_history@1 n=25"],
		["{clipboard_history:2}", "clipboard_history@1 n=2", ""], ["{if:ask:x}a{/if}", "bad_condition at 1 <ask>", ""],
		["{if:clipboard}a{/if}", "if@1 clipboard@1[<a>][]", ""]])
}
Test("template tags: what a system cannot do is refused there (template-tags)", _TTG_Systems)

_TTG_Arguments() {
	_TTG_ReadAll([["{clipboard:}", "unexpected_argument at 1 <clipboard>"], ["{clipboard:x}", "unexpected_argument at 1 <clipboard>"],
		["{enter:}", "unexpected_argument at 1 <enter>"], ["{key}", "missing_argument at 1 <key>"], ["{key:}", "missing_argument at 1 <key>"],
		["{type}", "missing_argument at 1 <type>"], ["{type:}", "type@1"], ["{paste:}", "paste@1"], ["{notify:}", "notify@1"], ["{pi}", "missing_argument at 1 <pi>"],
		["{pi:}", "missing_argument at 1 <pi>"], ["{pi:iban}", "pi@1 field=iban"], ["{pi:IBAN}", "bad_argument at 1 <pi>"],
		["{pi:first_name}", "pi@1 field=first_name"], ["{pi:first\_name}", "bad_argument at 1 <pi>"], ["{date:}", "bad_argument at 1 <date>"],
		["{random:}", "bad_argument at 1 <random>"], ["{random}", "random@1 min=1 max=100"], ["{short_id}", "short_id@1 n=8"], ["{short_id:4}", "short_id@1 n=4"],
		["{short_id:3}", "bad_argument at 1"], ["{short_id:64}", "short_id@1 n=64"], ["{short_id:65}", "bad_argument at 1"], ["{hex_id:1}", "hex_id@1 n=1"],
		["{hex_id:0}", "bad_argument at 1"], ["{password}", "secret password@1 n=20"], ["{password:8}", "secret password@1 n=8"],
		["{password:7}", "bad_argument at 1"], ["{password:128}", "secret password@1 n=128"], ["{lorem}", "missing_argument at 1 <lorem>"],
		["{lorem:1}", "lorem@1 n=1"], ["{lorem:200}", "lorem@1 n=200"], ["{lorem:201}", "bad_argument at 1"], ["{lorem:x}", "bad_argument at 1"],
		["{lorem:-1}", "bad_argument at 1"], ["{lorem:1.5}", "bad_argument at 1"], ["{lorem:0001}", "lorem@1 n=1"], ["{lorem:000000001}", "lorem@1 n=1"],
		["{lorem:0000000001}", "bad_argument at 1"], ["{random:1-6}", "random@1 min=1 max=6"], ["{random:0-0}", "random@1 min=0 max=0"],
		["{random:6-5}", "bad_argument at 1"], ["{random:5}", "bad_argument at 1 <random>"], ["{random:1-6-7}", "bad_argument at 1 <random>"],
		["{random:a-b}", "bad_argument at 1 <random>"], ["{random:0-999999999}", "random@1 min=0 max=999999999"], ["{random:0-1234567890}", "bad_argument at 1"],
		["{random:0123456789-9}", "bad_argument at 1"], ["{random:1-6x}", "bad_argument at 1 <random>"], ["{counter:a_B9}", "counter@1 name_arg=a_B9"],
		["{counter:}", "missing_argument at 1 <counter>"], ["{counter:a-b}", "bad_argument at 1"], ["{counter:é}", "bad_argument at 1"],
		["{counter:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa}", "counter@1 name_arg=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"],
		["{counter:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa}", "bad_argument at 1"], ["{counter:a|upper}", "counter@1 name_arg=a |upper"], ["{calc:1+2}", "calc@1 tree"],
		["{calc:1+}", "bad_expression at 1 <calc>"], ["{calc:}", "missing_argument at 1 <calc>"], ["{calc:" . HsTplRepeat("1", 200) . "}", "calc@1 tree"],
		["{calc:" . HsTplRepeat("1", 201) . "}", "bad_expression at 1 <calc>"], ["{calc:max(1\,2)}", "calc@1 tree"], ["{calc:1\:2}", "bad_expression at 1 <calc>"],
		["{calc:2|pad:3}", "calc@1 tree |pad n=3 text=0"], ["{choose:a|b}", "choose@1 options=a/b"], ["{choose:a}", "choose@1 options=a"],
		["{choose:}", "missing_argument at 1 <choose>"], ["{choose:a\|b|c\n}", "choose@1 options=a|b/c`n"], ["{choose:|}", "choose@1 options=/"],
		["{random_choice:a,b}", "random_choice@1 options=a/b"], ["{random_choice:a\,b,c}", "random_choice@1 options=a,b/c"],
		["{random_choice:a,b|upper}", "random_choice@1 options=a/b |upper"], ["{random_choice:}", "missing_argument at 1 <random_choice>"],
		["{sleep:1}", "sleep@1 n=1 ms=1000"], ["{sleep:60}", "sleep@1 n=60 ms=60000"], ["{sleep:61}", "bad_argument at 1"], ["{sleep:0}", "bad_argument at 1"],
		["{sleep}", "missing_argument at 1 <sleep>"], ["{workflow:a-B_9}", "workflow@1 workflow=a-B_9"], ["{workflow:a b}", "bad_argument at 1 <workflow>"],
		["{workflow:}", "missing_argument at 1 <workflow>"], ["{workflow:" . HsTplRepeat("a", 64) . "}", "workflow@1 workflow=" . HsTplRepeat("a", 64)],
		["{workflow:" . HsTplRepeat("a", 65) . "}", "bad_argument at 1 <workflow>"], ["{workflow:é}", "bad_argument at 1 <workflow>"],
		["{open:https://a.b}", "open@1 url=https://a.b"], ["{open:http://a|b}", "open@1 url=http://a|b"], ["{open:HTTPS://a}", "bad_argument at 1"],
		["{open:https://}", "bad_argument at 1"], ["{open:https://a b}", "bad_argument at 1"], ["{open:https://a\tb}", "bad_argument at 1"],
		["{open:https://a\nb}", "bad_argument at 1"], ["{open:ftp://a}", "bad_argument at 1"], ["{open:xhttps://a}", "bad_argument at 1"],
		["{open:https:/a}", "bad_argument at 1"], ["{open:https://a\,b}", "open@1 url=https://a,b"], ["{open:}", "missing_argument at 1 <open>"],
		["{set:a=b}", "set@1 name_arg=a text=b"], ["{set:a=b=c}", "set@1 name_arg=a text=b=c"], ["{set:a=}", "set@1 name_arg=a"],
		["{set:a}", "bad_argument at 1 <set>"], ["{set:=b}", "bad_argument at 1"], ["{set:a b=c}", "bad_argument at 1"], ["{set:a\=b=c}", "bad_argument at 1"],
		["{set:a=b|c}", "set@1 name_arg=a text=b|c"], ["{set:a=x\ny}", "set@1 name_arg=a text=x`ny"], ["{get:a}", "get@1 name_arg=a"],
		["{get:a|upper}", "get@1 name_arg=a |upper"], ["{get}", "missing_argument at 1 <get>"], ["{get:}", "missing_argument at 1 <get>"],
		["{get:a b}", "bad_argument at 1"], ["{type:a|b}", "type@1 text=a|b"], ["{type:a\|b\n}", "type@1 text=a|b`n"], ["{type:a:b,c}", "type@1 text=a:b,c"],
		["{paste:x\ty}", "paste@1 text=x`ty"], ["{notify:a|b}", "notify@1 text=a|b"]])
}
Test("template tags: the argument of each variable (template-tags)", _TTG_Arguments)
