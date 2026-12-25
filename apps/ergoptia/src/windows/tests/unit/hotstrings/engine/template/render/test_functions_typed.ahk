; tests/unit/hotstrings/engine/template/render/test_functions_typed.ahk

; ==============================================================================
; MODULE: Template Functions, Conditions and Limits
; DESCRIPTION:
; What functions, conditions and limits make of a template: an empty value stops
; it, a default replaces it, and no template types or waits without end.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================================
; ===========================================
; ======= 1/ Functions and conditions =======
; ===========================================
; ===========================================

_TRF_Functions() {
	_TRD_TypedAll([["{clipboard|upper}", "text=AÉ", "clipboard:", "aé"], ["{clipboard}", "empty_value <clipboard>", "clipboard:", ""],
		["a{clipboard}", "empty_value <clipboard>", "clipboard:", ""], ["{clipboard|upper}", "empty_value <clipboard>", "clipboard:", ""],
		["{clipboard|default:x}", "text=x", "clipboard:", ""], ["{clipboard|default:x}", "text=y", "clipboard:", "y"], ["{clipboard|default:}", "", "clipboard:", ""],
		["{clipboard|upper|default:x}", "text=x", "clipboard:", ""], ["{clipboard|between:a,b|default:x}", "text=x", "clipboard:", "zz"],
		["{clipboard|between:a,b}", "empty_value <clipboard>", "clipboard:", "zz"], ["{clipboard|between:a,b|or_raw}", "text=zz", "clipboard:", "zz"],
		["{clipboard|between:z,b|or_raw}", "text=y", "clipboard:", "zyb"], ["{clipboard|or_raw}", "empty_value <clipboard>", "clipboard:", ""],
		["{clipboard|default:x|upper}", "text=X", "clipboard:", ""], ["{clipboard|hide}", "", "clipboard:", "a"],
		["{clipboard|hide}", "empty_value <clipboard>", "clipboard:", ""], ["a{clipboard|store:x|hide}b{get:x}", "text=abq", "clipboard:", "q"],
		["{clipboard|upper|store:x|lower}{get:x}", "text=aaAA", "clipboard:", "Aa"], ["{clipboard|hide|default:x}", "text=x", "clipboard:", "a"],
		["{clipboard|hide|or_raw}", "text=a", "clipboard:", "a"], ["{clipboard|paste}", "paste=a", "clipboard:", "a"],
		["b{clipboard|upper|paste}c", "text=b | paste=A | text=c", "clipboard:", "a"], ["{clipboard|paste}", "empty_value <clipboard>", "clipboard:", ""],
		["{clipboard|default:|paste}", "", "clipboard:", ""], ["x{clipboard|hide|paste}", "text=x", "clipboard:", "a"],
		["{clipboard|store:x|open}{get:x}", "open=https://a | text=https://a", "clipboard:", "https://a"],
		["{clipboard|regex:(a+)}", "text=aa", "clipboard:", "baab"],
		["{clipboard|regex:(a*)*b}", "regex_too_complex <clipboard>", "clipboard:", HsTplRepeat("a", 60)],
		["{clipboard|number:en}", "ambiguous_number <clipboard>", "clipboard:", "1,234"], ["{clipboard|number:en}", "bad_number <clipboard>", "clipboard:", "zz"],
		["{clipboard|base64_decode}", "bad_base64 <clipboard>", "clipboard:", "*"], ["{uuid|upper|truncate:3}", "text=123"], ["{date|between:zz,}", ""],
		["a{date|between:zz,}b", "text=ab"], ["{lang|upper}{os|upper}", "text=FRWINDOWS"]])
}
Test("template render: a value through its functions, or the reason it is refused (template-render)", _TRF_Functions)

_TRF_Conditions() {
	_TRD_TypedAll([["{if:clipboard}yes{else}no{/if}", "text=yes", "clipboard:", "a"], ["{if:clipboard}yes{else}no{/if}", "text=no", "clipboard:", ""],
		["{if:clipboard=a}yes{else}no{/if}", "text=yes", "clipboard:", "a"], ["{if:clipboard=a}yes{else}no{/if}", "text=no", "clipboard:", "A"],
		["{if:clipboard=a}yes{else}no{/if}", "text=no", "clipboard:", "ab"], ["{if:clipboard=}yes{else}no{/if}", "text=no", "clipboard:", "a"],
		["{if:clipboard=}yes{else}no{/if}", "text=yes", "clipboard:", ""], ["{if:clipboard!=a}yes{else}no{/if}", "text=no", "clipboard:", "a"],
		["{if:clipboard!=a}yes{else}no{/if}", "text=yes", "clipboard:", "A"], ["{if:clipboard!=}yes{else}no{/if}", "text=yes", "clipboard:", "a"],
		["{if:clipboard!=}yes{else}no{/if}", "text=no", "clipboard:", ""], ["{if:clipboard~b}yes{else}no{/if}", "text=yes", "clipboard:", "abc"],
		["{if:clipboard~a}yes{else}no{/if}", "text=yes", "clipboard:", "abc"], ["{if:clipboard~B}yes{else}no{/if}", "text=no", "clipboard:", "abc"],
		["{if:clipboard~z}yes{else}no{/if}", "text=no", "clipboard:", "abc"], ["{if:clipboard~}yes{else}no{/if}", "text=yes", "clipboard:", "abc"],
		["{if:clipboard~}yes{else}no{/if}", "text=yes", "clipboard:", ""], ["{if:clipboard~a}yes{else}no{/if}", "text=no", "clipboard:", ""],
		["{if:clipboard|upper=A}yes{else}no{/if}", "text=yes", "clipboard:", "a"], ["{if:clipboard|length~3}yes{else}no{/if}", "text=yes", "clipboard:", "abc"],
		["{if:clipboard=1}yes{else}no{/if}", "text=no", "clipboard:", "1.0"], ["{if:clipboard!=1}yes{else}no{/if}", "text=yes", "clipboard:", "01"],
		["{if:os=windows}yes{else}no{/if}", "text=yes", "clipboard:", ""], ["{if:url}yes{else}no{/if}", "text=yes", "clipboard:", "a"],
		["{if:clipboard=a}b{/if}c", "text=c", "clipboard:", "z"], ["{if:clipboard}{enter}{else}{tab}{/if}", "key=tab", "clipboard:", ""],
		["{if:clipboard}a{/if}", "cancelled <clipboard>", "clipboard:!", "cancelled"], ["{if:get:a}b{/if}", "unset_variable <a>"],
		["{set:a=1}{if:get:a=1}b{/if}", "text=b"], ["{if:clipboard}{if:os=linux}a{else}b{/if}{else}c{/if}", "text=b", "clipboard:", "x"]])
}
Test("template render: what depends on a condition (template-render)", _TRF_Conditions)





; =========================
; =========================
; ======= 2/ Limits =======
; =========================
; =========================

_TRF_Limits() {
	Keys := (Count) => "{key:a*50}{key:a*50}{key:a*50}{key:a*" . Count . "}"
	Count := (Text) => InStr(Text, "too_many") ? Text : StrSplit(Text, "|").Length
	AssertExact(200, Count(_TRD_Typed(Keys(50))), "two hundred operations")
	AssertExact("too_many_operations", Count(_TRD_Typed(Keys(50) . "{enter}")), "one key more")
	AssertExact("too_many_operations", Count(_TRD_Typed(Keys(50) . "x")), "one text more")
	AssertExact(200, Count(_TRD_Typed("x" . Keys(49))), "a text is one operation")
	AssertExact("too_many_operations", Count(_TRD_Typed("x" . Keys(49) . "y")))
	AssertExact(200, Count(_TRD_Typed(Keys(49) . "{cursor}")), "placing the caret is one")
	AssertExact("too_many_operations", Count(_TRD_Typed(Keys(50) . "{cursor}")))
	Long := HsTplRepeat("a", 20000)
	AssertExact("text=" . Long, _TRD_Typed("{clipboard}", "clipboard:", Long), "the longest text")
	AssertExact("output_too_long", _TRD_Typed("{clipboard}b", "clipboard:", Long), "one character more")
	AssertExact("output_too_long", _TRD_Typed("{clipboard}{enter}b", "clipboard:", Long), "the whole template counts")
	Emoji := HsTplRepeat("😀", 20000)
	AssertExact("text=" . Emoji, _TRD_Typed("{clipboard}", "clipboard:", Emoji), "an emoji is one character")
	Longest := HsTplRepeat("a", 100000)
	AssertExact("text=100000", _TRD_Typed("{clipboard|length}", "clipboard:", Longest), "the longest value read")
	AssertExact("value_too_long <clipboard>", _TRD_Typed("{clipboard|length}", "clipboard:", Longest . "a"))
}
Test("template render: how much a template may type and press (template-render)", _TRF_Limits)





; ========================================
; ========================================
; ======= 3/ Faults of the program =======
; ========================================
; ========================================

; The message an action raises, « Type: message ».
_TRF_Raised(Action) {
	try Action.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "nothing raised"
}

_TRF_Env() => _TRD_Env([])

_TRF_Rendered(Template, Change) {
	Env := _TRF_Env()
	Change.Call(Env)
	return _TRF_Raised(() => HsTplRender(HsTplSharedRegistry(), HsTplCompile(HsTplSharedRegistry(), Template), Env))
}

_TRF_Faults() {
	Needs := "ValueError: template env needs Os and Provider"
	for Row in [[Needs, "a", (Env) => Env.DeleteProp("Os")], [Needs, "a", (Env) => Env.Os := 3], [Needs, "a", (Env) => Env.DeleteProp("Provider")], [Needs, "a", (Env) => Env.Provider := "x"],
		["ValueError: template env.Now is required for date and time variables", "{date}", (Env) => Env.Now := ""],
		["ValueError: template env.Lang names no driver language: xx", "{date}", (Env) => Env.Lang := "xx"],
		["ValueError: template env os has no chord modifiers: beos", "{key:a}", (Env) => Env.Os := "beos"],
		["TypeError: template provider clipboard returned a String, not a Map", "{clipboard}", (Env) => Env.Provider := (*) => "x"],
		["TypeError: template provider clipboard returned a Integer", "{clipboard}", (Env) => Env.Provider := (*) => Map("value", 3)],
		["ValueError: a draw is resolved by the driver, never rendered", "{palette:#x}", (Env) => 0],
		["nothing raised", "{date}", (Env) => Env.Lang := "fr"]]
		AssertExact(Row[1], _TRF_Rendered(Row[2], Row[3]), Row[2])
	AssertExact(Needs, _TRF_Raised(() => HsTplRenderNodes(HsTplSharedRegistry(), [], "x")), "no environment at all")
	Env := _TRF_Env()
	Env.Provider := (*) => Map()
	AssertExact("provider_unavailable <clipboard>", _TRD_Line(HsTplRender(HsTplSharedRegistry(), HsTplCompile(HsTplSharedRegistry(), "{clipboard}"), Env)), "no value and no reason")
}
Test("template render: an incomplete environment is a fault, not a refusal (template-render)", _TRF_Faults)

_TRF_UsualLanguage() {
	for Change in [(Env) => Env.Lang := "", (Env) => Env.DeleteProp("Lang")] {
		Env := _TRF_Env()
		Change.Call(Env)
		AssertExact("text=December", _TRD_Line(HsTplRender(HsTplSharedRegistry(), HsTplCompile(HsTplSharedRegistry(), "{date:MMMM}"), Env)), "English when no language is given")
	}
}
Test("template render: English when the driver names no language (template-render)", _TRF_UsualLanguage)
