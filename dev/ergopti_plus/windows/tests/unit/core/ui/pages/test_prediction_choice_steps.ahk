; tests/unit/core/ui/pages/test_prediction_choice_steps.ahk

; ==============================================================================
; MODULE: Prediction Choice
; DESCRIPTION:
; The predictions on the screen moved, accepted, withdrawn and hidden over stand-
; ins (prediction_choice_body.ahk), and the texts and sizes of their bubble. A
; line is the answer, what the screen then holds and what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class PredictionChoiceStepPiece {
	static Shown := " gen 11 queue 0 prediction 1/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} |"
	static Told := " gen 11 queue 1 prediction 1/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,"
	static On := " gen 11 queue 0 prediction 1/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,"
	static Nothing := " gen 10 queue 0 nothing |"
	static Hidden := " gen 11 queue 1 nothing | hide(LLM,1,"
	static Drain := " timer(_LLM_TooltipDrainMetricQueue,-1)"
	static Hide := " D<HIDE prediction via LLM_TooltipHide (accepted=false, was visible=true loading="
	static Synced := " sync(prediction) sync(prediction) sync(prediction) sync(prediction)"
	static Moved := ",0,0,12,1,22,0) presented barrier remaining(since) attach("
	static Text := " s10,Font) text(Text|BackgroundTrans x"
	static Dismissed := " dismissed(App,2)"
}

; What the screen is asked.
_PredictionChoiceStep_Asked() {
	P := PredictionChoiceStepPiece
	return ["ask as it is", "one,one12{control=2,hwnd=1,request_id=3}App11,2,1,11011" . P.Shown . P.Synced . " routes",
		"ask claimed", "one,0,2,1,11010" . P.On . "claimed,5000} |" . P.Synced,
		"ask withdrawn", ",one12{control=2,hwnd=1,request_id=3}App11,2,1,11011" . P.Shown . " sync(prediction) sync(prediction) sync(prediction) routes",
		"ask loading", ",0,2,1,10100 gen 11 queue 0 loading 1/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} | sync(loading) sync(loading)",
		"ask painted elsewhere", ",0,2,1,11011" . P.Shown . P.Synced . " routes",
		"ask never painted", ",0,2,1,11011" . P.Shown . P.Synced . " routes",
		"ask painted as a text", ",0,2,1,11011" . P.Shown . P.Synced . " routes",
		"ask before the first", ",0,2,0,11011 gen 11 queue 0 prediction 0/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} |" . P.Synced . " routes",
		"ask after the last", ",0,2,3,11011 gen 11 queue 0 prediction 3/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} |" . P.Synced . " routes",
		"ask of another generation", ",0,0,1,00000 gen 11 queue 0 nothing |",
		"ask of one slot", "one,one11{control=2,hwnd=1,request_id=3}App11,1,1,11010 gen 11 queue 0 prediction 1/1 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} |" . P.Synced,
		"ask of an empty slot", ",0,2,1,11011" . P.Shown . P.Synced . " routes",
		"ask never shown", "one,one12{control=2,hwnd=1,request_id=3}App11,2,1,11001" . P.Shown . P.Synced . " routes",
		"ask shown long ago", "one,one12{control=2,hwnd=1,request_id=3}App11,2,1,11001" . P.Shown . P.Synced . " routes",
		"ask nothing", "001000000" . P.Nothing,
		"ask out of step", ",0,2,1,11011" . P.Shown . P.Synced . " routes",
		"ask of no route", "one,one12{control=2,hwnd=1,request_id=3}App11,2,1,11010" . P.Shown . P.Synced . " routes"]
}

; The moves.
_PredictionChoiceStep_Moves() {
	P := PredictionChoiceStepPiece
	return ["move by 1", "2 gen 12 queue 0 prediction 2/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} | present(here,308x70" . P.Moved . "2) slow(Tooltip.LlmPresent,3,parts none) D<SHOW prediction: 2 slot(s), is_final=true, auto-hide in 5000ms (gen 12).>",
		"move by -1", "2 gen 12 queue 0 prediction 2/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} | present(here,308x70" . P.Moved . "2) slow(Tooltip.LlmPresent,3,parts none) D<SHOW prediction: 2 slot(s), is_final=true, auto-hide in 5000ms (gen 12).>",
		"move by 0", "raised ValueError A prediction cycle moves by exactly one slot. |",
		"move by 2", "raised ValueError A prediction cycle moves by exactly one slot. |",
		"move by a half", "raised ValueError A prediction cycle moves by exactly one slot. |",
		"move by a text", "raised ValueError A prediction cycle moves by exactly one slot. |",
		"move by one's own way", "2" . P.Shown . " routes",
		"move by one's own way, refused", "0" . P.Shown . " routes",
		"move one claimed", "0" . P.On . "claimed,5000} |",
		"move one loading", "0 gen 11 queue 0 loading 1/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} |",
		"move one of one slot", "0 gen 11 queue 0 prediction 1/1 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} |",
		"move one without slots", "0 gen 11 a broken record |",
		"move one without a life", "0 gen 11 a broken record |",
		"choose 0", "12 gen 12 queue 0 prediction 1/2 final 0 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,0,,5000} | present(here,308x70" . P.Moved . "1) slow(Tooltip.LlmPresent,3,parts none) D<SHOW prediction: 2 slot(s), is_final=false, auto-hide in 5000ms (gen 12).>",
		"choose 2", "12 gen 12 queue 0 prediction 2/2 final 0 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,0,,5000} | present(here,308x70" . P.Moved . "2) slow(Tooltip.LlmPresent,3,parts none) D<SHOW prediction: 2 slot(s), is_final=false, auto-hide in 5000ms (gen 12).>",
		"choose 9", "12 gen 12 queue 0 prediction 2/2 final 0 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,0,,5000} | present(here,308x70" . P.Moved . "2) slow(Tooltip.LlmPresent,3,parts none) D<SHOW prediction: 2 slot(s), is_final=false, auto-hide in 5000ms (gen 12).>",
		"choose nothing", "0" . P.Nothing,
		"choose while loading", "0 gen 11 queue 0 loading 1/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} |",
		"wrap", "41314" . P.Shown,
		"draw again as it is", "12 gen 12 queue 0 prediction 1/2 final 1 exact 1 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} | remaining(since)! timer(bound,-5000)! timer(TooltipTimer,0)! measure(> ) measure(~) measure(one) measure(one) measure(two) measure(two) window(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound) back(BG) font(norm cCUR" . P.Text . "6 y4 w22 h20|> ) font(norm cNEXT" . P.Text . "26 y4 w32 h20|one) font(norm cNEXT" . P.Text . "56 y4 w42 h20| TAB) font(norm cCMD s8,Font) text(Text|BackgroundTrans x246 y8 w58 h16|[alt]+1) font(norm cGRAY" . P.Text . "16 y24 w32 h20|two) font(norm cCMD s8,Font) text(Text|BackgroundTrans x246 y28 w58 h16|[alt]+2) font(s1,Font) text(Text|BackgroundSEP x0 y47 w308 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y50 w298 h16|llm.tooltip.hint_accept_single(<tab>)) prepare(308x70,0) slow(Tooltip.LlmBuild,3,slots=2) surface(308x70,12) place slow(Tooltip.ResolvePos,3,) present(here,308x70" . P.Moved . "1) slow(Tooltip.LlmPresent,3,parts none) D<SHOW prediction: 2 slot(s), is_final=true, auto-hide in 5000ms (gen 12).>",
		"draw again before the first", "0 gen 11 queue 0 prediction 0/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} |",
		"draw again after the last", "0 gen 11 queue 0 prediction 3/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} |",
		"draw again without slots", "0 gen 11 a broken record |",
		"draw again another record", "0" . P.Shown,
		"draw again another surface", "0" . P.Shown,
		"draw again no record", "0" . P.Shown,
		"draw again no surface", "0" . P.Shown,
		"draw again nothing", "0" . P.Nothing]
}

; The acceptance, the withdrawal and the ways to hide.
_PredictionChoiceStep_Claims() {
	P := PredictionChoiceStepPiece
	return ["claim one as it is", "claimed1" . P.On . "claimed,5000} | claim(1)!",
		"claim one claimed", "0" . P.On . "claimed,5000} |",
		"claim one loading", "0 gen 11 queue 0 loading 1/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} |",
		"claim one painted elsewhere", "0" . P.Shown,
		"claim one never painted", "0" . P.Shown,
		"claim one painted as a text", "0" . P.Shown,
		"claim one without slots", "0 gen 11 a broken record |",
		"claim place 1", "0" . P.Shown,
		"claim place 2", "1" . P.On . "claimed,5000} | claim(2)!",
		"claim place 3", "0" . P.Shown,
		"claim place 4", "0" . P.Shown,
		"claim refused", "0" . P.Shown . " claim(1)!",
		"claim another record", "0" . P.Shown,
		"claim another surface", "0" . P.Shown,
		"claim nothing", "000" . P.Shown,
		"claim on no screen", "0" . P.Nothing,
		"end 1", "10" . P.On . "accepted,5000} | claim(1)!" . P.Drain,
		"end unsaid 1", "10 gen 11 queue 0 prediction 1/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,0,accepted,5000} | claim(1)!" . P.Drain,
		"end 0", "10" . P.Told . "dismissed,5000} | claim(1)!" . P.Drain . P.Dismissed,
		"end unsaid 0", "10 gen 11 queue 0 prediction 1/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,0,dismissed,5000} | claim(1)!" . P.Drain,
		"end nothing", "0" . P.Nothing,
		"withdraw one as it is", "11" . P.Told . "dismissed,5000} | swap(0)! swapped(1)!" . P.Drain . P.Dismissed,
		"withdraw one claimed", "11" . P.On . "accepted,5000} |" . P.Drain . "! swap(0)! swapped(1)!" . P.Drain,
		"withdraw one withdrawn", "11" . P.Shown,
		"withdraw one loading", "11 gen 11 queue 1 loading 1/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,dismissed,5000} |" . P.Drain . P.Dismissed,
		"withdraw one of another generation", "0 gen 11 queue 0 nothing |",
		"withdraw one twice", "prediction" . P.Told . "dismissed,5000} | swap(0)! swapped(1)!" . P.Drain . P.Dismissed,
		"withdraw, a swap to try again", "11" . P.Told . "dismissed,5000} | swap(0)!" . P.Drain . P.Dismissed,
		"withdraw, no swap", "11" . P.Told . "dismissed,5000} | swap(0)!" . P.Drain . P.Dismissed,
		"withdraw another", "0" . P.Shown,
		"withdraw nothing", "0" . P.Shown,
		"withdraw on no screen", "0" . P.Nothing,
		"hide", "1" . P.Hidden . "any,any,any)" . P.Drain . P.Hide . "false).>" . P.Dismissed,
		"hide refused", "0" . P.Shown . " hide(LLM,1,any,any,any)",
		"hide accepted", "1 gen 11 queue 0 nothing | claim(1)!" . P.Drain . " hide(LLM,1,any,any,any)" . P.Drain . " D<HIDE prediction via LLM_TooltipHide (accepted=true, was visible=true loading=false).>",
		"hide of a generation", "1" . P.Hidden . "11,any,any)" . P.Drain . P.Hide . "false).>" . P.Dismissed,
		"hide of a request", "1" . P.Hidden . "11,any,21)" . P.Drain . P.Hide . "false).>" . P.Dismissed,
		"hide a loading", "1" . P.Hidden . "any,any,any)" . P.Drain . P.Hide . "true).>" . P.Dismissed,
		"hide nothing", "1" . P.Nothing . " hide(LLM,1,any,any,any)" . P.Drain,
		"hide nothing accepted", "1" . P.Nothing . " hide(LLM,1,any,any,any)" . P.Drain,
		"hide this record", "1" . P.Hidden . "11,surface,any)" . P.Drain . P.Hide . "false).>" . P.Dismissed,
		"hide this life", "1" . P.Hidden . "11,surface,any)" . P.Drain . P.Hide . "false).>" . P.Dismissed,
		"hide another record", "0" . P.Shown,
		"hide another life", "0" . P.Shown,
		"hide a life that is none", "0" . P.Shown,
		"hide a record from no screen", "0" . P.Nothing]
}

; The time left, and the counters told later.
_PredictionChoiceStep_Times() {
	P := PredictionChoiceStepPiece
	return ["time over", "1[] gen 11 queue 1 nothing | hide(TimerFn,1,any,surface,any)" . P.Dismissed,
		"time over, not hidden", "1[-15]" . P.Shown . " hide(TimerFn,1,any,surface,any)",
		"time over while paused", "1[-15]" . P.Shown,
		"time over for another", "0" . P.Shown,
		"time over for nothing", "0" . P.Shown,
		"time over, tried again", "1" . P.Shown . " hide(TimerFn,1,any,surface,any) timer(bound,-15)",
		"time kept, as it is", "1" . P.Shown . " remaining(since) timer(bound,-5000)",
		"time kept, loading", "0 gen 11 queue 0 loading 1/2 final 1 exact 0 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} |",
		"time kept, without a life", "0 gen 11 a broken record |",
		"time kept, none left", "1" . P.Shown . " remaining(since) timer(bound,-1)",
		"time kept, for ever", "0" . P.On . ",0} |",
		"time kept, as a text", "0" . P.On . ",9} |",
		"time kept, unknown", "0" . P.On . ",1} |",
		"time kept, since never", "0" . P.Shown,
		"time kept, nothing", "0" . P.Nothing,
		"header time", "3,0" . P.Shown,
		"header time armed", "1" . P.Shown . " timer(bound,-4)",
		"header time of none", "0" . P.Shown,
		"header time on no screen", "0" . P.Nothing,
		"header over", "12 gen 12 queue 0 prediction 1/2 final 1 exact 1 left 5000 owner{7,{control=2,hwnd=1,request_id=3},App,1,,5000} | remaining(since)! timer(bound,-5000)! timer(TooltipTimer,0)! measure(> ) measure(~) measure(one) measure(one) measure(two) measure(two) window(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound) back(BG) font(norm cCUR" . P.Text . "6 y4 w22 h20|> ) font(norm cNEXT" . P.Text . "26 y4 w32 h20|one) font(norm cNEXT" . P.Text . "56 y4 w42 h20| TAB) font(norm cCMD s8,Font) text(Text|BackgroundTrans x246 y8 w58 h16|[alt]+1) font(norm cGRAY" . P.Text . "16 y24 w32 h20|two) font(norm cCMD s8,Font) text(Text|BackgroundTrans x246 y28 w58 h16|[alt]+2) font(s1,Font) text(Text|BackgroundSEP x0 y47 w308 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y50 w298 h16|llm.tooltip.hint_accept_single(<tab>)) prepare(308x70,0) slow(Tooltip.LlmBuild,3,slots=2) surface(308x70,12) place slow(Tooltip.ResolvePos,3,) present(here,308x70" . P.Moved . "1) slow(Tooltip.LlmPresent,3,parts none) D<SHOW prediction: 2 slot(s), is_final=true, auto-hide in 5000ms (gen 12).>",
		"header over while paused", "0" . P.Shown,
		"header over for another", "0" . P.Shown,
		"header over on no screen", "0" . P.Nothing,
		"counters", P.Nothing . " suggested(a,2) dismissed(b,1)",
		"counters that raise", " | suggested(a,2) E<LLM lifecycle metric 'suggested' failed: no.> dismissed(b,1)",
		"counters of nothing", "0" . P.Nothing,
		"counters of no slots", "1 gen 10 queue 1 nothing | dismissed(z,0)",
		"source", "{control=0,hwnd=0,request_id=0}{control=0,hwnd=0,request_id=0}{control=0,hwnd=4,request_id=0}" . P.Nothing]
}

; The texts.
_PredictionChoiceStep_Texts1() {
	P := PredictionChoiceStepPiece
	return ["awaited 1", "1111" . P.Nothing,
		"awaited 2", "1111" . P.Nothing,
		"awaited 3", "1111" . P.Nothing,
		"awaited 4", "1111" . P.Nothing,
		"awaited 5", "1111" . P.Nothing,
		"awaited 6", "1111" . P.Nothing,
		"awaited 7", "0000" . P.Nothing,
		"awaited 8", "0000" . P.Nothing,
		"awaited of its own", "10" . P.Nothing,
		"awaited of nothing", "011" . P.Nothing,
		"prefix -5 of 1", "'>' '>  '" . P.Nothing,
		"prefix -5 of 2", "'>' '>  '" . P.Nothing,
		"prefix -4 of 1", "'>' '> '" . P.Nothing,
		"prefix -4 of 2", "'>' '> '" . P.Nothing,
		"prefix -3 of 1", "'>' '>'" . P.Nothing,
		"prefix -3 of 2", "'>' '>'" . P.Nothing,
		"prefix -2 of 1", "'>' '  ~'" . P.Nothing,
		"prefix -2 of 2", "'>' '  ~'" . P.Nothing,
		"prefix -1 of 1", "'>' ' ~'" . P.Nothing,
		"prefix -1 of 2", "'>' ' ~'" . P.Nothing,
		"prefix 0 of 1", "'>' '~'" . P.Nothing,
		"prefix 0 of 2", "'>' '~'" . P.Nothing,
		"prefix 1 of 1", "'>' '~'" . P.Nothing,
		"prefix 1 of 2", "' >' '~'" . P.Nothing,
		"prefix 3 of 1", "'>' '~'" . P.Nothing,
		"prefix 3 of 2", "'   >' '~'" . P.Nothing,
		"pieces of a chunk without a kind", "[{Bold=0,Role=next,Text= t}][{Bold=0,Role=next,Text= t}]' t'" . P.Nothing,
		"pieces of a number", "[][]''" . P.Nothing,
		"pieces of a text", "[{Bold=0,Role=next,Text=text}][{Bold=0,Role=next,Text=text}]'text'" . P.Nothing,
		"pieces of corrections", "[{Bold=0,Role=typed,Text=a},{Bold=0,Role=corrected,Text=b},{Bold=0,Role=next,Text= c}][{Bold=0,Role=typed,Text=a},{Bold=1,Role=corrected,Text=b},{Bold=1,Role=next,Text= c}]'ab c'" . P.Nothing,
		"pieces of corrections as a text", "[{Bold=0,Role=typed,Text=a},{Bold=0,Role=corrected,Text=b}][{Bold=0,Role=typed,Text=a},{Bold=0,Role=corrected,Text=b}]'ab'" . P.Nothing,
		"pieces of corrections of nothing typed", "[{Bold=0,Role=corrected,Text=b}][{Bold=0,Role=corrected,Text=b}]'b'" . P.Nothing,
		"pieces of corrections with a bold", "[{Bold=0,Role=typed,Text=a},{Bold=0,Role=corrected,Text=b}][{Bold=0,Role=typed,Text=a},{Bold=1,Role=corrected,Text=b}]'ab'" . P.Nothing,
		"pieces of corrections without a bold", "[{Bold=0,Role=typed,Text=a},{Bold=0,Role=corrected,Text=b}][{Bold=0,Role=typed,Text=a},{Bold=0,Role=corrected,Text=b}]'ab'" . P.Nothing,
		"pieces of no chunk", "[{Bold=0,Role=next,Text=t}][{Bold=0,Role=next,Text=t}]'t'" . P.Nothing,
		"pieces of spaces", "[{Bold=0,Role=corrected,Text=a},{Bold=0,Role=typed,Text= b },{Bold=0,Role=next,Text= c}][{Bold=0,Role=corrected,Text=a},{Bold=0,Role=typed,Text= b },{Bold=0,Role=next,Text= c}]'a b  c'" . P.Nothing,
		"pieces of words after a space", "[{Bold=0,Role=typed,Text=a },{Bold=0,Role=next,Text=b}][{Bold=0,Role=typed,Text=a },{Bold=0,Role=next,Text=b}]'a b'" . P.Nothing,
		"pieces of words alone", "[{Bold=0,Role=next,Text=b}][{Bold=0,Role=next,Text=b}]'b'" . P.Nothing,
		"pieces of words apart", "[{Bold=0,Role=typed,Text=a},{Bold=0,Role=next,Text= b}][{Bold=0,Role=typed,Text=a},{Bold=0,Role=next,Text= b}]'a b'" . P.Nothing,
		"pieces of words before a space", "[{Bold=0,Role=typed,Text=a},{Bold=0,Role=next,Text= b}][{Bold=0,Role=typed,Text=a},{Bold=0,Role=next,Text= b}]'a b'" . P.Nothing,
		"color of corrected", "GRAYCORR" . P.Nothing,
		"color of next", "GRAYNEXT" . P.Nothing,
		"color of typed", "GRAYGRAY" . P.Nothing,
		"color of other", "raised ValueError Unknown prediction line role: other |",
		"keys ", " 1 0" . P.Nothing,
		"keys none", " 1 0" . P.Nothing,
		"keys alt", "[alt] [alt]+1 [alt]+0" . P.Nothing,
		"keys alt + shift", "[alt]+[shift] [alt]+[shift]+1 [alt]+[shift]+0" . P.Nothing,
		"keys +alt+", "[alt] [alt]+1 [alt]+0" . P.Nothing,
		"keys SHIFT+ctrl", "[SHIFT]+[ctrl] [ctrl]+[shift]+1 [ctrl]+[shift]+0" . P.Nothing,
		"keys of places", "9" . P.Nothing,
		"bar 1", " / ⏱ 10.00 s — 10.00 s" . P.Nothing,
		"bar 2", "m / m — ⏱ 10.00 s — 10.00 s" . P.Nothing,
		"bar 3", "⏱ 1.23 s / ⏱ 1.23 s — 10.00 s" . P.Nothing,
		"bar 4", "⏱ 2.35 s / ⏱ 10.00 s — 2.35 s" . P.Nothing,
		"bar 5", "m — ⏱ 1.23 s — 2.35 s / m — ⏱ 1.23 s — 2.35 s" . P.Nothing,
		"bar 6", "m / m — ⏱ 10.00 s — 10.00 s" . P.Nothing,
		"bar 7", "m / m — ⏱ 10.00 s — 10.00 s" . P.Nothing,
		"bar 8", "⏱ 0.00 s — 0.00 s / ⏱ 0.00 s — 0.00 s" . P.Nothing,
		"hint 1", "llm.tooltip.hint_accept_single(<tab>)" . P.Nothing,
		"hint 2", "llm.tooltip.hint_or (( llm.tooltip.hint_accept_center(<tab>) )) llm.tooltip.hint_or" . P.Nothing,
		"hint 3", "<shift+tab> (( llm.tooltip.hint_accept_center(<tab>) )) <ctrl+tab>" . P.Nothing,
		"hint 4", "llm.tooltip.hint_or (( llm.tooltip.hint_accept_center(<tab>) )) llm.tooltip.hint_or" . P.Nothing,
		"hint 5", "llm.tooltip.hint_accept_single(<tab>)" . P.Nothing,
		"either", "llm.tooltip.hint_or" . P.Nothing,
		"either translated", "a or b" . P.Nothing,
		"options", "1,m,4,ctrl,-2," . P.Nothing,
		"options of nothing", "0,,1,,0,alt" . P.Nothing,
		"options that are none", "0,,1,,0,alt" . P.Nothing,
		"options without a map", "0,,1,,0,alt" . P.Nothing]
}

; The texts.
_PredictionChoiceStep_Texts2() {
	P := PredictionChoiceStepPiece
	return ["life of 0", "0" . P.Nothing,
		"life of 0 as a text", "0" . P.Nothing,
		"life of 0.20000000000000001", "1000" . P.Nothing,
		"life of 1.5", "1000" . P.Nothing,
		"life of 1.6000000000000001", "1100" . P.Nothing,
		"life of 10", "9500" . P.Nothing,
		"life of 3 as a text", "2500" . P.Nothing,
		"life of -1", "raised ValueError A prediction lifetime must be a non-negative number of seconds. at _LLM_TooltipLifetimeMs [-1] |",
		"life of x as a text", "raised ValueError A prediction lifetime must be a non-negative number of seconds. at _LLM_TooltipLifetimeMs [x] |",
		"generation", "1000 gen 0 queue 0 nothing |"]
}

; The sizes and the drawing.
_PredictionChoiceStep_Sizes() {
	P := PredictionChoiceStepPiece
	return ["layout of a hint", "{CombinedY=0,ContentW=42,H=59,HintY=45,InfoY=0,Mode=stacked,RowY=[4,24],SepY=42,W=54,ZoneW=12}" . P.Nothing,
		"layout of an information", "{CombinedY=0,ContentW=80,H=59,HintY=0,InfoY=45,Mode=stacked,RowY=[4,24],SepY=42,W=92,ZoneW=12}" . P.Nothing,
		"layout of both just on one line", "{CombinedY=45,ContentW=42,H=59,HintY=0,InfoY=0,Mode=combined,RowY=[4,24],SepY=42,W=54,ZoneW=12}" . P.Nothing,
		"layout of both on one line", "{CombinedY=45,ContentW=42,H=61,HintY=0,InfoY=0,Mode=combined,RowY=[4,24],SepY=42,W=54,ZoneW=12}" . P.Nothing,
		"layout of both too wide", "{CombinedY=0,ContentW=50,H=72,HintY=45,InfoY=57,Mode=stacked,RowY=[4,24],SepY=42,W=62,ZoneW=12}" . P.Nothing,
		"layout of nothing", "{CombinedY=0,ContentW=42,H=43,HintY=0,InfoY=0,Mode=none,RowY=[4,24],SepY=0,W=54,ZoneW=12}" . P.Nothing,
		"columns", "{PredsW=30,ZoneW=0}{PredsW=40,ZoneW=14}{LabelX=42,LineLimit=40,Truncated=0}{LabelX=42,LineLimit=40,Truncated=1}" . P.Nothing,
		"header sizes", "{Badge={H=0,W=0,Zone=0},ContentH=[10,10],H=38,LabelSizes=[{H=10,W=0},{H=10,W=9}],LabelW=9,RowH=[18,18],RowY=[0,19],Sizes=[{H=10,W=30},{H=10,W=20}],TextW=30,TextX=6,W=56}" . P.Nothing,
		"header sizes without a label", "{Badge={H=0,W=0,Zone=0},ContentH=[10],H=19,LabelSizes=[{H=10,W=0}],LabelW=0,RowH=[18],RowY=[0],Sizes=[{H=10,W=30}],TextW=30,TextX=6,W=42}" . P.Nothing,
		"header sizes of nothing", "{Badge={H=0,W=0,Zone=0},ContentH=[],H=0,LabelSizes=[],LabelW=0,RowH=[],RowY=[],Sizes=[],TextW=0,TextX=6,W=0}" . P.Nothing,
		"layout moved", "{CombinedY=100,ContentW=42,H=144,HintY=130,InfoY=100,Mode=stacked,RowY=[104],SepY=127,W=200,ZoneW=12}" . P.Nothing,
		"drawn", "0,33,40,40,27" . P.Nothing . " window() font(bold cC s9,Font) text(Text|BackgroundTrans x1 y14 w35 h18|abc) font(norm cC s9,Font) text(Text|BackgroundTrans x1 y2 w42 h9|abc) font(norm cC s9,Font) text(Text|BackgroundTrans 0x4000 x1 y2 w40 h9|abc) font(norm italic cC s9,Font) text(Text|BackgroundTrans x1 y14 w29 h18|abc)"]
}

_PredictionChoiceStep_All() {
	Expected := _PredictionChoiceStep_Asked()
	Expected.Push(_PredictionChoiceStep_Moves()*)
	Expected.Push(_PredictionChoiceStep_Claims()*)
	Expected.Push(_PredictionChoiceStep_Times()*)
	Expected.Push(_PredictionChoiceStep_Texts1()*)
	Expected.Push(_PredictionChoiceStep_Texts2()*)
	Expected.Push(_PredictionChoiceStep_Sizes()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\prediction_choice_body.ahk"))
}
Test("prediction choice: only the prediction painted on the screen can be accepted, once (prediction-choice-steps)", _PredictionChoiceStep_All)
