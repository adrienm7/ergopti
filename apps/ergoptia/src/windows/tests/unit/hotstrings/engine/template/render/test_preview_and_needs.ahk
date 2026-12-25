; tests/unit/hotstrings/engine/template/render/test_preview_and_needs.ahk

; ==============================================================================
; MODULE: Template Previews and Needs
; DESCRIPTION:
; What a template asks the desktop before it types, whether it acts on it, and
; the one line its preview shows, where a secret or a draw is only named.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Needs =======
; ========================
; ========================

; What a template reads as « name:argument », then whether it acts.
_TPN_Needs(Template, Preview := false) {
	Registry := HsTplSharedRegistry(), Compiled := HsTplCompile(Registry, Template)
	Text := ""
	Acts := "unsaid"
	for Need in Preview ? HsTplPreviewRequirements(Registry, Compiled) : HsTplRequirements(Compiled, &Acts)
		Text .= Need["name"] . ":" . Need["argument"] . " "
	return Text . (Preview ? "" : Acts ? "acts" : "")
}

_TPN_Everything() {
	_TXP_AssertAll("the needs", _TPN_Needs, [["a", ""], ["{clipboard}{selection}{url}{title}{app}{user}{host}{locale}{lang}{battery}", "clipboard: selection: url: title: app: user: host: locale: lang: battery: "], ["{domain}", "url: "], ["{url}{domain}", "url: "],
		["{clipboard_history:2}{clipboard_history:3}{clipboard_history:2}", "clipboard_history:2 clipboard_history:3 "], ["{pi:iban}{pi:bic}", "pi:iban pi:bic "], ["{file:a.txt}", "file:a.txt "], ["{date}{uuid}{counter:a}{os}{calc:1}{password}", ""], ["{clipboard}{clipboard|upper}", "clipboard: "],
		["{repeat:2}{user}{/repeat}", "user: "], ["{if:clipboard=a}{user}{else}{host}{/if}", "clipboard: user: host: "], ["{if:os=a}{repeat:2}{app}{/repeat}{/if}", "app: "], ["{if:date}{else}{enter}{/if}", "acts"], ["{if:date}{tab}{/if}", "acts"], ["{repeat:2}{beep}{/repeat}", "acts"],
		["{key:a}", "acts"], ["{enter}", "acts"], ["{tab}", "acts"], ["{paste:a}", "acts"], ["{open:https://a}", "acts"], ["{workflow:a}", "acts"], ["{notify:a}", "acts"], ["{beep}", "acts"], ["{space}{type:a}{wait:1}{cursor}{set:a=b}", ""],
		["{clipboard|paste}", "clipboard: acts"], ["{uuid|upper|open}", "acts"], ["{clipboard|upper}", "clipboard: "]])
	_TXP_AssertAll("the needs of the preview", _TPN_Needs, [["{clipboard}{selection}{url}{title}{pi:iban}{file:a}{domain}{clipboard_history:2}{user}", true, "clipboard: title: user: "], ["{if:selection}{app}{/if}", true, "app: "], ["{repeat:2}{url}{title}{/repeat}", true, "title: "]])
	Compiled := HsTplCompile(HsTplSharedRegistry(), "{user}{enter}")
	AssertExact(1, HsTplRequirements(Compiled).Length, "whether it acts may be left unasked")
	AssertExact(1, HsTplRequirementsOf("", Compiled["nodes"]).Length)
}
Test("template needs: what is read before typing, once each, and what acts (template-preview-needs)", _TPN_Everything)





; ==========================
; ==========================
; ======= 2/ Preview =======
; ==========================
; ==========================

_TPN_Preview(Template, Pairs*) {
	Env := _TRD_Env(Pairs)
	Result := HsTplPreview(HsTplSharedRegistry(), HsTplCompile(HsTplSharedRegistry(), Template), Env)
	AssertFalse(Env.HasOwnProp("Preview"), "the environment is left as it was")
	return Result["ok"] ? Result["text"] : Result["reason"] . " <" . Result["name"] . ">"
}

_TPN_Previews() {
	_TXP_AssertAll("the preview", _TPN_Preview, [["a", "a"], ["{clipboard}", "clipboard:", "b", "b"], ["{clipboard}", "clipboard:", "a`nb`r`nc`td", "a↵b↵c⇥d"], ["{clipboard}", "clipboard:", "", "empty_value <clipboard>"],
		["{selection}{url}{domain}{pi:iban}{file:a}{clipboard_history:1}", "‹selection›‹url›‹domain›‹pi›‹file›‹clipboard_history›"], ["{password}{short_id}{hex_id}{uuid}{random}{counter:a}{choose:a|b}{random_choice:a,b}", "‹password›‹short_id›‹hex_id›‹uuid›‹random›‹counter›‹choose›‹random_choice›"],
		["{url|upper}", "‹url›"], ["{url|open}", "‹url›"], ["{date:YYYY}{lorem:1}{calc:1+1}", "2026Lorem.2"], ["a{enter}b{tab}c", "a↵b⇥c"], ["{key:enter}{key:tab}", "↵⇥"], ["{key:ctrl+a}{key:left*2}", "[ctrl+a][left][left]"], ["{open:https://a}{workflow:w}", "[https://a][w]"], ["{clipboard|open}", "clipboard:", "https://b", "[https://b]"],
		["{paste:x}{clipboard|paste}", "clipboard:", "y", "xy"], ["a{wait:5}{beep}{notify:n}b", "ab"], ["a{cursor}b", "ab"], ["{if:selection}yes{else}no{/if}", "yes"], ["{selection|store:x}{get:x}", "unset_variable <x>"]])
	AssertExact("", HsTplDescribeOps([]))
	Result := HsTplRender(HsTplSharedRegistry(), HsTplCompile(HsTplSharedRegistry(), "{selection}"), _TRD_Env(["selection:", "s", "Preview", 0]))
	AssertExact("text=s", _TRD_Line(Result), "typed for good, the value itself")
}
Test("template preview: one line, secrets and draws by their name (template-preview-needs)", _TPN_Previews)
