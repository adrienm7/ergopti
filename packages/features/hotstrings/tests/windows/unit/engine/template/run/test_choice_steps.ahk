; tests/unit/hotstrings/engine/template/run/test_choice_steps.ahk

; ==============================================================================
; MODULE: Template Choice Step By Step
; DESCRIPTION:
; A fired entry whose text the user picks, or that draws from a category: what
; the window is given, what waits meanwhile, and what is typed afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Bench =======
; ========================
; ========================

; A choice over the bench of test_run_steps, with a palette that notes what it shows.
_TCT_Bench(Compiled, Overrides := 0, Fields := 0, Opens := true) {
	Shown := []
	Window := (Name) => (What, Chosen, Cancelled) => (Shown.Push({ Name: Name, What: What, Chosen: Chosen, Cancelled: Cancelled }), Box.Calls.Push("open:" . Name), Opens)
	Ports := Map("palette", Map("catalogue", _TCH_Catalogue, "open", Window("palette"), "choose", Window("list")), "back", (Capture) => (Box.Calls.Push("back:" . Capture), Box.Same))
	if Overrides is Map
		for Name, Port in Overrides
			Ports[Name] := Port
	Box := _TRN_Bench(Compiled, Ports, Fields, HsTplChoiceRun)
	Box.Shown := Shown
	Box.Choose := (Choice) => Box.Do.Call(() => Shown[1].Chosen.Call(Choice))
	Box.Close := () => Box.Do.Call(() => Shown[1].Cancelled.Call())
	return Box
}

_TCT_Several(Others*) => HsTplAdmitEntry("one", 1, false, , Map("alternatives", Others))





; ====================================
; ====================================
; ======= 2/ A list of results =======
; ====================================
; ====================================

_TCT_List() {
	Sources := Map("clipboard", (Argument, Request, Answer) => Answer.Call(Map("value", Request.HasOwnProp("Empty") ? "" : "v")))
	Box := _TCT_Bench(_TCT_Several("two {clipboard}", "three {url}", "{clipboard|between:zz,}"), Map("sources", Sources))
	Box.Start.Call()
	AssertExact("capture / same:field / secure / again:1500 / open:list / reset:", Box.Text.Call(), "nothing is typed before the choice")
	AssertExact("one¦two v¦three ‹url›¦{clipboard|between:zz,}", SubStr(_TXP_Joined(Box.Shown[1].What), 3), "one no preview can show is shown as written")
	AssertExact("waiting", Box.Run.Outcome)
	AssertFalse(Box.Run.Done, "the run is not over")
	Box.Calls := [], Box.Clock := 900
	Box.Choose.Call(1)
	AssertExact("back:field / capture / inline:4 / same:field / reset: / debug:HsTemplate|Running a template of {1} operation(s).|1 / sink:field / type:{Backspace 4}one. / commit:0 / debug:HsTemplate|The template ran {1} operation(s).|1",
		StrReplace(Box.Text.Call(), "same:field / inline", "inline"), "the field is held again from the choice on")
	AssertExact(900, Box.Run.Started, "and so is the time")
	AssertExact("done", Box.Run.Outcome)
	Box := _TCT_Bench(_TCT_Several("two {clipboard}"), Map("sources", Sources))
	Box.Start.Call()
	Box.Choose.Call(2)
	AssertContains(Box.Text.Call(), "sink:private field / type:{Backspace 4}two v.", "a value read for good")
}
Test("template choice: the list shows each result, then types one (template-choice-steps)", _TCT_List)

_TCT_NoList() {
	Compiled := _TCT_Several("two")
	Box := _TCT_Bench(Compiled, , Map("held", "`n"))
	Box.Start.Call()
	Box.Calls := []
	Box.Close.Call()
	AssertExact("back:field / capture / retype:`n", Box.Text.Call(), "the key alone")
	AssertExact("declined", Box.Run.Outcome)
	AssertTrue(Box.Run.Done == true)
	Box := _TCT_Bench(Compiled)
	Box.Start.Call()
	Box.Calls := []
	Box.Close.Call()
	AssertExact("", Box.Text.Call(), "no key was held")
	Box := _TCT_Bench(Compiled, , Map("held", " "))
	Box.Start.Call()
	Box.Calls := [], Box.Same := false
	Box.Close.Call()
	AssertExact("back:field", Box.Text.Call(), "the user went elsewhere")
	Box := _TCT_Bench(Compiled)
	Box.Start.Call()
	Box.Calls := [], Box.Same := false
	Box.Choose.Call(1)
	AssertExact("back:field / warn:HsTemplate|A template hotstring was cancelled: the input or the focus changed before its output.", Box.Text.Call())
	Box := _TCT_Bench(Compiled, , Map("held", " "), false)
	Box.Start.Call()
	AssertExact("capture / same:field / secure / open:list / warn:HsTemplate|A template hotstring was not expanded: its list could not open. / back:field / capture / retype: ", Box.Text.Call())
	AssertExact("declined", Box.Run.Outcome)
}
Test("template choice: no choice, no window, or another field (template-choice-steps)", _TCT_NoList)





; =============================
; =============================
; ======= 3/ A category =======
; =============================
; =============================

_TCT_Category() {
	Compiled := HsTplAdmitEntry("{palette:#Yours}", 1, false)
	Box := _TCT_Bench(Compiled)
	Box.Start.Call()
	AssertExact("capture / same:field / secure / open:palette / reset:", Box.Text.Call())
	Ids := ""
	for Entry in Box.Shown[1].What["entries"]
		Ids .= Entry["id"]
	AssertExact("h1h2 3", Ids . " " . Box.Shown[1].What["records"].Count, "the category alone")
	Box.Calls := []
	Box.Choose.Call(Box.Shown[1].What["records"]["h2"])
	AssertContains(Box.Text.Call(), "sink:private field / type:{Backspace 4}a{Left 2} / commit:0", "a private hotstring, by its keys")
	Drawn := HsTplAdmitEntry("{random:#Yours}", 1, false)
	Box := _TCT_Bench(Drawn, Map("random", (Low, High) => Low))
	Box.Start.Call()
	AssertContains(Box.Text.Call(), "sink:field / type:{Backspace 4}Bonjour. / commit:0")
	AssertExact("bjr", Drawn["last"], "remembered once typed")
	AssertExact(0, Box.Shown.Length, "no window opens")
	Drawn := HsTplAdmitEntry("{random:#Yours}", 1, false)
	Box := _TCT_Bench(Drawn, Map("random", (Low, High) => Low, "same", (Capture) => Box.Calls.Length < 3))
	Box.Start.Call()
	AssertExact("cancelled", Box.Run.Outcome)
	AssertFalse(Drawn.Has("last"), "nothing was typed")
	for Template in ["{random:#Nobody}", "{palette:#Nobody}"] {
		Box := _TCT_Bench(HsTplAdmitEntry(Template, 1, false), , Map("held", " "))
		Box.Start.Call()
		AssertContains(Box.Text.Call(), "|empty_category|Nobody|6 / notice:[hotstring_template.refusal.empty_category] Nobody / retype: ")
	}
}
Test("template choice: a category opens its own hotstrings, or draws one (template-choice-steps)", _TCT_Category)
