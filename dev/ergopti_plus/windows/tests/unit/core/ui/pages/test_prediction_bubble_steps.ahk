; tests/unit/core/ui/pages/test_prediction_bubble_steps.ahk

; ==============================================================================
; MODULE: Prediction Bubble
; DESCRIPTION:
; The bubble of the predictions shown over stand-ins of the windows and of the
; shared bubble (prediction_bubble_body.ahk). A line is the answer, what the
; screen then holds, then what was measured, drawn and asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class PredictionBubbleStepPiece {
	static Reserved := " resolve(llm_prediction,) barrier! timer(TooltipTimer,0)! timer(TooltipTimer,0)! timer(TooltipTimer,0)!"
	static Window := " window(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound) back(BG) font(norm "
	static Text := " s10,Font) text(Text|BackgroundTrans x"
	static Label := " font(norm cCMD s8,Font) text(Text|BackgroundTrans x"
	static Rule := " font(s1,Font) text(Text|BackgroundSEP x0 y"
	static Hint := "llm.tooltip.hint_accept_single(<tab>))"
	static Tab := "h20| TAB)"
	static Placed := " place slow(Tooltip.ResolvePos,3,)"
	static Shown := " presented barrier remaining(since) attach("
	static Final := " slow(Tooltip.LlmPresent,3,parts none) D<SHOW prediction: "
	static Last := "slot(s), is_final=true, auto-hide in 11500ms (gen 11).> suggested("
	static Ended := " left 11500 owner{0,{control=0,hwnd=0,request_id=0},,1,,11500} |"
	static Offer := " owner{7,{control=2,hwnd=1,request_id=3},App,1,,500} |"
	static Loading := " show(llm.generating,accent of ai_loading,0,0,LT,0,0)! shown! barrier! D<SHOW loading (no auto-hide).>"
	static Hidden := ",21) timer(_LLM_TooltipDrainMetricQueue,-1)"
}

; What is asked and refused.
_PredictionBubbleStep_Refused() {
	P := PredictionBubbleStepPiece
	return ["show one without resolve1", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended . " barrier! timer(TooltipTimer,0)! timer(TooltipTimer,0)! timer(TooltipTimer,0)! measure(> ) measure(~) measure(text) measure(text)" . P.Window . "cCUR" . P.Text . "6 y4 w22 h20|> ) font(norm cNEXT" . P.Text . "26 y4 w42 h20|text) font(norm cNEXT" . P.Text . "66 y4 w42 " . P.Tab . P.Label . "246 y8 w58 h16|[alt]+1)" . P.Rule . "27 w308 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y30 w298 h16|" . P.Hint . " prepare(308x50,0) slow(Tooltip.LlmBuild,3,slots=1) surface(308x50,11)" . P.Placed . " present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 " . P.Last . ",1)",
		"show one without barrier1", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended . " timer(TooltipTimer,0)! timer(TooltipTimer,0)! timer(TooltipTimer,0)! measure(> ) measure(~) measure(text) measure(text)" . P.Window . "cCUR" . P.Text . "6 y4 w22 h20|> ) font(norm cNEXT" . P.Text . "26 y4 w42 h20|text) font(norm cNEXT" . P.Text . "66 y4 w42 " . P.Tab . P.Label . "246 y8 w58 h16|[alt]+1)" . P.Rule . "27 w308 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y30 w298 h16|" . P.Hint . " prepare(308x50,0) slow(Tooltip.LlmBuild,3,slots=1) surface(308x50,11)" . P.Placed . " present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 " . P.Last . ",1)",
		"show one without prepare1", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended . " slow(Tooltip.LlmBuild,3,slots=1) surface(308x50,11)" . P.Placed . " present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 " . P.Last . ",1)",
		"show one without surface1", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended . P.Placed . " present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 " . P.Last . ",1)",
		"show one without place1", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended . " slow(Tooltip.ResolvePos,3,) present(0,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 " . P.Last . ",1)",
		"show one without presented1", "0 gen 11 queue 0 nothing | slow(Tooltip.LlmPresent,3,parts none) hide(LLM,1,11,any" . P.Hidden,
		"show one without barrier2", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended . " remaining(since) attach(1)" . P.Final . "1 " . P.Last . ",1)",
		"show one without remaining1", "0 gen 11 queue 0 nothing | E<Prediction render failed — hiding cleanly: LLM presentation expired before pixel publication. | file=F line=L.> hide(LLM,1,11,any" . P.Hidden,
		"show one without attach1", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended . P.Final . "1 " . P.Last . ",1)",
		"show one without suggested1", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended,
		"show one without resolve1 raising", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended . " barrier! timer(TooltipTimer,0)! timer(TooltipTimer,0)! timer(TooltipTimer,0)! measure(> ) measure(~) measure(text) measure(text)" . P.Window . "cCUR" . P.Text . "6 y4 w22 h20|> ) font(norm cNEXT" . P.Text . "26 y4 w42 h20|text) font(norm cNEXT" . P.Text . "66 y4 w42 " . P.Tab . P.Label . "246 y8 w58 h16|[alt]+1)" . P.Rule . "27 w308 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y30 w298 h16|" . P.Hint . " prepare(308x50,0) slow(Tooltip.LlmBuild,3,slots=1) surface(308x50,11)" . P.Placed . " present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 " . P.Last . ",1)",
		"show one without barrier1 raising", "raised Error no barrier1 |",
		"show one without prepare1 raising", "0 gen 11 queue 0 nothing | surface(308x50,11) dispose(308) E<Prediction render failed — hiding cleanly: no prepare1 | file=F line=L.> hide(LLM,1,11,any" . P.Hidden,
		"show one without surface1 raising", "0 gen 11 queue 0 nothing | surface(308x50,11) dispose(308) E<Prediction render failed — hiding cleanly: no surface1 | file=F line=L.> hide(LLM,1,11,any" . P.Hidden,
		"show one without place1 raising", "0 gen 11 queue 0 nothing | surface(308x50,11) dispose(308) E<Prediction render failed — hiding cleanly: no place1 | file=F line=L.> hide(LLM,1,11,any" . P.Hidden,
		"show one without presented1 raising", "0 gen 11 queue 0 nothing | E<Prediction render failed — hiding cleanly: no presented1 | file=F line=L.> hide(LLM,1,11,any" . P.Hidden,
		"show one without barrier2 raising", "0 gen 11 queue 0 nothing | E<Prediction render failed — hiding cleanly: no barrier2 | file=F line=L.> hide(LLM,1,11,any" . P.Hidden,
		"show one without remaining1 raising", "0 gen 11 queue 0 nothing | E<Prediction render failed — hiding cleanly: no remaining1 | file=F line=L.> hide(LLM,1,11,any" . P.Hidden,
		"show one without attach1 raising", "0 gen 11 queue 0 nothing | E<Prediction render failed — hiding cleanly: no attach1 | file=F line=L.> hide(LLM,1,11,any" . P.Hidden,
		"show one without suggested1 raising", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended . " E<LLM lifecycle metric 'suggested' failed: no suggested1.>"]
}

; What is drawn.
_PredictionBubbleStep_Shows() {
	P := PredictionBubbleStepPiece
	return ["show one", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended . P.Reserved . " measure(> ) measure(~) measure(text) measure(text)" . P.Window . "cCUR" . P.Text . "6 y4 w22 h20|> ) font(norm cNEXT" . P.Text . "26 y4 w42 h20|text) font(norm cNEXT" . P.Text . "66 y4 w42 " . P.Tab . P.Label . "246 y8 w58 h16|[alt]+1)" . P.Rule . "27 w308 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y30 w298 h16|" . P.Hint . " prepare(308x50,0) slow(Tooltip.LlmBuild,3,slots=1) surface(308x50,11)" . P.Placed . " present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 " . P.Last . ",1)",
		"show two", "11 gen 11 queue 1 prediction 2/2 final 1 exact 0" . P.Ended . P.Reserved . " measure(> ) measure(~) measure(first) measure(first) measure(He) measure(llo) measure( world) measure(He) measure(llo,bold) measure( world,bold)" . P.Window . "cGRAY" . P.Text . "16 y4 w52 h20|first)" . P.Label . "246 y8 w58 h16|[alt]+1) font(norm cCUR" . P.Text . "6 y24 w22 h20|> ) font(norm cGRAY" . P.Text . "26 y24 w22 h20|He) font(norm cCORR" . P.Text . "46 y24 w32 h20|llo) font(norm cNEXT" . P.Text . "76 y24 w62 h20| world) font(norm cNEXT" . P.Text . "136 y24 w42 " . P.Tab . P.Label . "246 y28 w58 h16|[alt]+2)" . P.Rule . "47 w308 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y50 w298 h16|" . P.Hint . " prepare(308x70,0) slow(Tooltip.LlmBuild,3,slots=2) surface(308x70,11)" . P.Placed . " present(here,308x70,0,0,11,1,21,0)" . P.Shown . "2)" . P.Final . "2 " . P.Last . ",2)",
		"show the first of two", "11 gen 11 queue 1 prediction 1/2 final 1 exact 0" . P.Ended . P.Reserved . " measure(> ) measure(~) measure(first) measure(first) measure(He) measure(llo) measure( world) measure(He) measure(llo,bold) measure( world,bold)" . P.Window . "cCUR" . P.Text . "6 y4 w22 h20|> ) font(norm cNEXT" . P.Text . "26 y4 w52 h20|first) font(norm cNEXT" . P.Text . "76 y4 w42 " . P.Tab . P.Label . "246 y8 w58 h16|[alt]+1) font(norm cGRAY" . P.Text . "16 y24 w22 h20|He) font(bold cGRAY" . P.Text . "36 y24 w38 h20|llo) font(bold cGRAY" . P.Text . "72 y24 w74 h20| world)" . P.Label . "246 y28 w58 h16|[alt]+2)" . P.Rule . "47 w308 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y50 w298 h16|" . P.Hint . " prepare(308x70,0) slow(Tooltip.LlmBuild,3,slots=2) surface(308x70,11)" . P.Placed . " present(here,308x70,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "2 " . P.Last . ",2)",
		"show some still awaited", "11 gen 11 queue 0 prediction 1/3 final 0 exact 0 left 11500 owner{0,{control=0,hwnd=0,request_id=0},,0,,11500} |" . P.Reserved . " measure(> ) measure(~) measure(first) measure(first) measure(> …wait) measure(~…wait) measure(> …wait) measure(~…wait)" . P.Window . "cCUR" . P.Text . "6 y4 w22 h20|> ) font(norm cNEXT" . P.Text . "26 y4 w52 h20|first) font(norm cNEXT" . P.Text . "76 y4 w42 " . P.Tab . P.Label . "246 y8 w58 h16|[alt]+1) font(norm italic cLOAD" . P.Text . "16 y24 w52 h20|…wait) font(norm italic cLOAD" . P.Text . "16 y44 w52 h20|…wait)" . P.Rule . "67 w308 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y70 w298 h16|" . P.Hint . " prepare(308x90,0) slow(Tooltip.LlmBuild,3,slots=3) surface(308x90,11)" . P.Placed . " present(here,308x90,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "3 slot(s), is_final=false, auto-hide in 11500ms (gen 11).>",
		"show none yet", "0 gen 10 queue 0 loading 0/0 final 0 exact  left 0 owner{0,{control=0,hwnd=0,request_id=0},,0,,0} | barrier!" . P.Loading,
		"show the final ones only", "11 gen 11 queue 1 prediction 2/2 final 1 exact 0" . P.Ended . " slow(Tooltip.ResolvePos,3,) present(here,308x70,0,0,11,1,21,0)" . P.Shown . "2)" . P.Final . "2 " . P.Last . ",2)",
		"show the final ones, none", "0 gen 10 queue 0 nothing | hide(LLM,1,any,any,any) timer(_LLM_TooltipDrainMetricQueue,-1)",
		"show a number", "0 gen 10 queue 0 nothing |",
		"show at last a number", "0 gen 10 queue 0 nothing |",
		"show no slot", "0 gen 10 queue 0 nothing | hide(LLM,1,any,any,any) timer(_LLM_TooltipDrainMetricQueue,-1)",
		"show at last no slot", "0 gen 10 queue 0 nothing | hide(LLM,1,any,any,any) timer(_LLM_TooltipDrainMetricQueue,-1)",
		"show nothing", "0 gen 10 queue 0 nothing |",
		"show at last nothing", "0 gen 10 queue 0 nothing |",
		"show before the first", "11 gen 11 queue 0 prediction 1/2 final 0 exact 0 left 11500 owner{0,{control=0,hwnd=0,request_id=0},,0,,11500} | slow(Tooltip.ResolvePos,3,) present(here,308x70,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "2 slot(s), is_final=false, auto-hide in 11500ms (gen 11).>",
		"show while paused", "0 gen 10 queue 0 nothing |",
		"show beside a barrier", "0 gen 10 queue 0 nothing | resolve(llm_prediction,) barrier!",
		"show, a barrier at the end", "0 gen 11 queue 0 nothing | slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0) presented barrier drain",
		"show with the bar", "11 gen 11 queue 1 prediction 2/3 final 1 exact 0" . P.Ended . P.Reserved . " measure(  > ) measure(~) measure(aa) measure(aa) measure(b) measure(b) measure(He) measure(llo) measure( world) measure(He) measure(llo,bold) measure( world,bold)" . P.Window . "cGRAY" . P.Text . "16 y4 w22 h20|aa)" . P.Label . "550 y8 w122 h16|[alt]+[shift]+1) font(norm cCUR" . P.Text . "6 y24 w42 h20|  > ) font(norm cNEXT" . P.Text . "46 y24 w12 h20|b) font(norm cNEXT" . P.Text . "56 y24 w42 " . P.Tab . P.Label . "550 y28 w122 h16|[alt]+[shift]+2) font(norm cGRAY" . P.Text . "16 y44 w22 h20|He) font(bold cGRAY" . P.Text . "36 y44 w38 h20|llo) font(bold cGRAY" . P.Text . "72 y44 w74 h20| world)" . P.Label . "550 y48 w122 h16|[alt]+[shift]+3)" . P.Rule . "67 w676 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y70 w666 h16|llm.tooltip.hint_or (( llm.tooltip.hint_accept_center(<tab>) )) llm.tooltip.hint_or) font(norm cINFO s7,Font) text(Text|BackgroundTrans x334 y88 w9 h14|m) prepare(676x106,0) slow(Tooltip.LlmBuild,3,slots=3) surface(676x106,11)" . P.Placed . " present(here,676x106,0,0,11,1,21,0)" . P.Shown . "2)" . P.Final . "3 " . P.Last . ",3)",
		"show with a long bar", "11 gen 11 queue 1 prediction 2/3 final 1 exact 0" . P.Ended . P.Reserved . " measure(  > ) measure(~) measure(aa) measure(aa) measure(b) measure(b) measure(He) measure(llo) measure( world) measure(He) measure(llo,bold) measure( world,bold)" . P.Window . "cGRAY" . P.Text . "16 y4 w22 h20|aa)" . P.Label . "550 y8 w122 h16|[alt]+[shift]+1) font(norm cCUR" . P.Text . "6 y24 w42 h20|  > ) font(norm cNEXT" . P.Text . "46 y24 w12 h20|b) font(norm cNEXT" . P.Text . "56 y24 w42 " . P.Tab . P.Label . "550 y28 w122 h16|[alt]+[shift]+2) font(norm cGRAY" . P.Text . "16 y44 w22 h20|He) font(bold cGRAY" . P.Text . "36 y44 w38 h20|llo) font(bold cGRAY" . P.Text . "72 y44 w74 h20| world)" . P.Label . "550 y48 w122 h16|[alt]+[shift]+3)" . P.Rule . "67 w676 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y70 w666 h16|llm.tooltip.hint_or (( llm.tooltip.hint_accept_center(<tab>) )) llm.tooltip.hint_or) font(norm cINFO s7,Font) text(Text|BackgroundTrans x166 y88 w345 h14|a model whose name is longer than its predictions) prepare(676x106,0) slow(Tooltip.LlmBuild,3,slots=3) surface(676x106,11)" . P.Placed . " present(here,676x106,0,0,11,1,21,0)" . P.Shown . "2)" . P.Final . "3 " . P.Last . ",3)",
		"show timed", "11 11 gen 11 queue 1 prediction 2/3 final 1 exact 0" . P.Ended . " budget(LLM,prediction.display,1,900) measure(  > ) measure(~) measure(aa) measure(aa) measure(b) measure(b) measure(He) measure(llo) measure( world) measure(He) measure(llo,bold) measure( world,bold)" . P.Window . "cGRAY" . P.Text . "16 y4 w22 h20|aa)" . P.Label . "550 y8 w122 h16|[alt]+[shift]+1) font(norm cCUR" . P.Text . "6 y24 w42 h20|  > ) font(norm cNEXT" . P.Text . "46 y24 w12 h20|b) font(norm cNEXT" . P.Text . "56 y24 w42 " . P.Tab . P.Label . "550 y28 w122 h16|[alt]+[shift]+2) font(norm cGRAY" . P.Text . "16 y44 w22 h20|He) font(bold cGRAY" . P.Text . "36 y44 w38 h20|llo) font(bold cGRAY" . P.Text . "72 y44 w74 h20| world)" . P.Label . "550 y48 w122 h16|[alt]+[shift]+3)" . P.Rule . "67 w676 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y70 w666 h16|llm.tooltip.hint_or (( llm.tooltip.hint_accept_center(<tab>) )) llm.tooltip.hint_or) font(norm cINFO s7,Font) text(Text|BackgroundTrans x334 y88 w9 h14|m) prepare(676x106,0) slow(Tooltip.LlmBuild,3,slots=3) surface(676x106,11)" . P.Placed . " present(here,676x106,0,0,11,1,21,0)" . P.Shown . "2)" . P.Final . "3 " . P.Last . ",3)",
		"show timed, no budget", "11 11 gen 11 queue 1 prediction 2/3 final 1 exact 0" . P.Ended . " budget(LLM,prediction.display,1,900) E<The first display could not be judged against its budget: none.> measure(  > ) measure(~) measure(aa) measure(aa) measure(b) measure(b) measure(He) measure(llo) measure( world) measure(He) measure(llo,bold) measure( world,bold)" . P.Window . "cGRAY" . P.Text . "16 y4 w22 h20|aa)" . P.Label . "550 y8 w122 h16|[alt]+[shift]+1) font(norm cCUR" . P.Text . "6 y24 w42 h20|  > ) font(norm cNEXT" . P.Text . "46 y24 w12 h20|b) font(norm cNEXT" . P.Text . "56 y24 w42 " . P.Tab . P.Label . "550 y28 w122 h16|[alt]+[shift]+2) font(norm cGRAY" . P.Text . "16 y44 w22 h20|He) font(bold cGRAY" . P.Text . "36 y44 w38 h20|llo) font(bold cGRAY" . P.Text . "72 y44 w74 h20| world)" . P.Label . "550 y48 w122 h16|[alt]+[shift]+3)" . P.Rule . "67 w676 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y70 w666 h16|llm.tooltip.hint_or (( llm.tooltip.hint_accept_center(<tab>) )) llm.tooltip.hint_or) font(norm cINFO s7,Font) text(Text|BackgroundTrans x334 y88 w9 h14|m) prepare(676x106,0) slow(Tooltip.LlmBuild,3,slots=3) surface(676x106,11)" . P.Placed . " present(here,676x106,0,0,11,1,21,0)" . P.Shown . "2)" . P.Final . "3 " . P.Last . ",3)",
		"show too long", "11 gen 11 queue 1 prediction 2/2 final 1 exact 0" . P.Ended . P.Reserved . " measure(> ) measure(~) measure(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) measure(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) measure(b) measure(b)" . P.Window . "cGRAY s10,Font) text(Text|BackgroundTrans 0x4000 x16 y4 w329 h20|aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)" . P.Label . "350 y8 w58 h16|[alt]+1) font(norm cCUR" . P.Text . "6 y24 w22 h20|> ) font(norm cNEXT" . P.Text . "26 y24 w12 h20|b) font(norm cNEXT" . P.Text . "36 y24 w42 " . P.Tab . P.Label . "350 y28 w58 h16|[alt]+2)" . P.Rule . "47 w412 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x58 y50 w298 h16|" . P.Hint . " prepare(412x70,0) slow(Tooltip.LlmBuild,3,slots=2) surface(412x70,11)" . P.Placed . " present(here,412x70,0,0,11,1,21,0)" . P.Shown . "2)" . P.Final . "2 " . P.Last . ",2)",
		"show too long, chosen", "11 gen 11 queue 1 prediction 1/2 final 1 exact 0" . P.Ended . P.Reserved . " measure(> ) measure(~) measure(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) measure(aaaaaaaaaaaaaaaaaaaa) measure(z) measure(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) measure(aaaaaaaaaaaaaaaaaaaa) measure(z) measure(b) measure(b)" . P.Window . "cCUR" . P.Text . "6 y4 w22 h20|> ) font(norm cGRAY" . P.Text . "26 y4 w302 h20|aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) font(norm cCORR s10,Font) text(Text|BackgroundTrans 0x4000 x326 y4 w19 h20|aaaaaaaaaaaaaaaaaaaa) font(norm cNEXT" . P.Text . "345 y4 w42 " . P.Tab . P.Label . "350 y8 w58 h16|[alt]+1) font(norm cGRAY" . P.Text . "16 y24 w12 h20|b)" . P.Label . "350 y28 w58 h16|[alt]+2)" . P.Rule . "47 w412 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x58 y50 w298 h16|" . P.Hint . " prepare(412x70,0) slow(Tooltip.LlmBuild,3,slots=2) surface(412x70,11)" . P.Placed . " present(here,412x70,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "2 " . P.Last . ",2)",
		"show an offer", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 500" . P.Offer . " slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 500ms (gen 11).> suggested(App,1)",
		"show an offer for ever", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 0 owner{7,{control=2,hwnd=1,request_id=3},App,1,,0} | slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0) presented barrier attach(1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 0ms (gen 11).> suggested(App,1)",
		"show an offer of an odd time", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 0 owner{7,{control=2,hwnd=1,request_id=3},App,1,,0} | slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0) presented barrier attach(1)" . P.Final . "1 slot(s), is_final=true, auto-hide in xms (gen 11).> suggested(App,1)",
		"show an offer too late", "0 gen 11 queue 0 nothing | slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0) presented barrier remaining(since) E<Prediction render failed — hiding cleanly: LLM presentation expired before pixel publication. | file=F line=L.> hide(LLM,1,11,any" . P.Hidden,
		"show an offer of a delay", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 1000 owner{0,{control=0,hwnd=0,request_id=0},,1,,1000} | slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 1000ms (gen 11).> suggested(,1)",
		"show guarded by 2", "0 gen 10 queue 0 nothing |",
		"show guarded by a raise", "0 gen 10 queue 0 nothing |",
		"show guarded by a text", "0 gen 10 queue 0 nothing |",
		"show guarded by no", "0 gen 10 queue 0 nothing |",
		"show guarded by none", "0 gen 10 queue 0 nothing |",
		"show guarded by yes", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0" . P.Ended . " slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 " . P.Last . ",1)"]
}

; The bubble of the wait.
_PredictionBubbleStep_Loading() {
	P := PredictionBubbleStepPiece
	return ["loading guarded by 2", "0 gen 10 queue 0 nothing |",
		"loading guarded by a raise", "0 gen 10 queue 0 nothing |",
		"loading guarded by a text", "0 gen 10 queue 0 nothing |",
		"loading guarded by no", "0 gen 10 queue 0 nothing |",
		"loading guarded by none", "0 gen 10 queue 0 nothing |",
		"loading guarded by yes", "1 gen 10 queue 0 loading 0/0 final 0 exact  left 0 owner{0,{control=0,hwnd=0,request_id=0},,0,,0} | barrier!" . P.Loading,
		"loading under a header", "0 gen 10 queue 0 nothing | live unexpired(1) still(1)",
		"loading", "1 gen 10 queue 0 loading 0/0 final 0 exact  left 0 owner{0,{control=0,hwnd=0,request_id=0},,0,,0} | barrier!" . P.Loading,
		"loading without barrier1", "1 gen 10 queue 0 loading 0/0 final 0 exact  left 0 owner{0,{control=0,hwnd=0,request_id=0},,0,,0} |" . P.Loading,
		"loading without shown1", "0 gen 10 queue 0 nothing |",
		"loading without barrier2", "1 gen 10 queue 0 loading 0/0 final 0 exact  left 0 owner{0,{control=0,hwnd=0,request_id=0},,0,,0} | D<SHOW loading (no auto-hide).>",
		"loading without barrier1 raising", "raised Error no barrier1 |",
		"loading without shown1 raising", "raised Error no shown1 |",
		"loading without barrier2 raising", "raised Error no barrier2 |",
		"loading an offer", "1110 gen 10 queue 0 loading 0/0 final 0 exact  left 0 owner{7,{control=2,hwnd=1,request_id=3},App,0,,0} | barrier!" . P.Loading,
		"loading while paused", "0 gen 10 queue 0 nothing |",
		"loading over predictions", "0 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 500" . P.Offer . " timer(TooltipTimer,0)! timer(TooltipTimer,0)! timer(TooltipTimer,0)! measure(> ) measure(~) measure(a) measure(a)" . P.Window . "cCUR" . P.Text . "6 y4 w22 h20|> ) font(norm cNEXT" . P.Text . "26 y4 w12 h20|a) font(norm cNEXT" . P.Text . "36 y4 w42 " . P.Tab . P.Label . "246 y8 w58 h16|[alt]+1)" . P.Rule . "27 w308 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y30 w298 h16|" . P.Hint . " prepare(308x50,0) slow(Tooltip.LlmBuild,3,slots=1) surface(308x50,11)" . P.Placed . " present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 500ms (gen 11).> barrier! suggested(App,1)",
		"loading beside a barrier", "0 gen 10 queue 0 nothing | barrier!",
		"loading, a barrier at the end", "raised TooltipNavOwnerRetryError LLM loading commit crossed the navigation lifecycle fence. | barrier! show(llm.generating,accent of ai_loading,0,0,LT,0,0)! shown! barrier!"]
}

; The same offer, another one, one that ended, and the shared header.
_PredictionBubbleStep_Offers() {
	P := PredictionBubbleStepPiece
	return ["same offer again", "12 gen 12 queue 1 prediction 2/3 final 1 exact 0 left 500" . P.Offer . " present(here,308x90,0,0,12,1,22,0)" . P.Shown . "2)" . P.Final . "3 slot(s), is_final=true, auto-hide in 500ms (gen 12).> suggested(App,3)",
		"same offer again, final before", "12 gen 12 queue 1 prediction 2/3 final 1 exact 0 left 500" . P.Offer . " present(here,308x90,0,0,12,1,22,0)" . P.Shown . "2)" . P.Final . "3 slot(s), is_final=true, auto-hide in 500ms (gen 12).> suggested(App,2)",
		"another offer", "12 gen 12 queue 3 prediction 2/3 final 1 exact 0 left 500 owner{8,{control=2,hwnd=1,request_id=3},App,1,,500} | present(here,308x90,0,0,12,1,22,0)" . P.Shown . "2)" . P.Final . "3 slot(s), is_final=true, auto-hide in 500ms (gen 12).> suggested(App,2) dismissed(App,2) suggested(App,3)",
		"an offer without a number", "12 gen 12 queue 3 prediction 2/3 final 1 exact 0 left 500 owner{0,{control=2,hwnd=1,request_id=3},App,1,,500} | present(here,308x90,0,0,12,1,22,0)" . P.Shown . "2)" . P.Final . "3 slot(s), is_final=true, auto-hide in 500ms (gen 12).> suggested(App,2) dismissed(App,2) suggested(App,3)",
		"after one ended", "0 gen 12 queue 1 prediction 1/2 final 1 exact 0 left 500 owner{7,{control=2,hwnd=1,request_id=3},App,1,accepted,500} | present(here,308x50,0,0,12,1,22,0) presented barrier suggested(App,2)",
		"after one dismissed", "0 gen 12 queue 1 prediction 1/2 final 1 exact 0 left 500 owner{7,{control=2,hwnd=1,request_id=3},App,1,dismissed,500} | present(here,308x50,0,0,12,1,22,0) presented barrier suggested(App,2)",
		"after one withdrawn", "12 gen 12 queue 2 prediction 1/1 final 1 exact 0 left 500 owner{9,{control=2,hwnd=1,request_id=3},App,1,,500} | present(here,308x50,0,0,12,1,22,0)" . P.Shown . "1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 500ms (gen 12).> suggested(App,2) suggested(App,1)",
		"after one without a life", "0 | present(here,308x50,0,0,12,1,22,0) presented barrier E<Prediction render failed — hiding cleanly: Visible LLM lifecycle is missing its terminal outcome. | file=F line=L.> hide(LLM,1,12,any,22) timer(_LLM_TooltipDrainMetricQueue,-1) D<HIDE prediction via LLM_TooltipHide (accepted=false, was visible=true loading=false).>",
		"after one without an outcome", 'raised PropertyError This value of type "Object" has no property named "Outcome". | present(here,308x50,0,0,12,1,22,0) presented barrier E<Prediction render failed — hiding cleanly: Visible LLM lifecycle is missing its terminal outcome. | file=F line=L.> hide(LLM,1,12,any,22)',
		"a newer one while placed", "0 gen 12 queue 0 nothing | slow(Tooltip.ResolvePos,3,) dispose(308) hide(LLM,1,11,any" . P.Hidden,
		"a newer one while made", "0 gen 12 queue 0 nothing | slow(Tooltip.LlmBuild,3,slots=1) surface(308x50,11) dispose(308) hide(LLM,1,11,any" . P.Hidden,
		"a newer one while presented", "0 gen 12 queue 2 nothing | slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1) slow(Tooltip.LlmPresent,3,parts none) hide(LLM,1,11,any" . P.Hidden . " D<HIDE prediction via LLM_TooltipHide (accepted=false, was visible=true loading=false).> suggested(App,1) dismissed(App,1)",
		"a picture that breaks", "0 gen 11 queue 0 nothing | surface(0x0,11) dispose(0) E<Prediction render failed — hiding cleanly: no room | file=F line=L.> hide(LLM,1,11,any" . P.Hidden,
		"shared header", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 500" . P.Offer . " barrier! timer(TooltipTimer,0)! timer(TooltipTimer,0)! timer(TooltipTimer,0)! measure(> ) measure(~) measure(a) measure(a) live unexpired(2) still(2) measure(one) measure(a longer one) window(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound) back(BG) header(2,{Badge={H=2,W=8,Zone=12},ContentH=[22,22],H=62,LabelSizes=[{H=16,W=24},{H=16,W=24}],LabelW=24,RowH=[30,30],RowY=[0,31],Sizes=[{H=20,W=30},{H=20,W=120}],TextW=120,TextX=18,W=173},308) font(norm cCUR" . P.Text . "6 y66 w22 h20|> ) font(norm cNEXT" . P.Text . "26 y66 w12 h20|a) font(norm cNEXT" . P.Text . "36 y66 w42 " . P.Tab . P.Label . "246 y70 w58 h16|[alt]+1)" . P.Rule . "89 w308 h1|) font(norm cHINT s8,Font) text(Text|BackgroundTrans x6 y92 w298 h16|" . P.Hint . " prepare(308x112,0) slow(Tooltip.LlmBuild,3,slots=1) surface(308x112,11)" . P.Placed . " present(here,308x112,0,2,11,1,21,0)" . P.Shown . "1) slow(Tooltip.LlmPresent,3,parts none) timer(bound,-71) D<SHOW prediction: 1 slot(s), is_final=true, auto-hide in 500ms (gen 11).> suggested(App,1)",
		"shared header without an end", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 500" . P.Offer . " slow(Tooltip.ResolvePos,3,) present(here,308x81,0,1,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 500ms (gen 11).> suggested(App,1)",
		"shared header ended", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 500" . P.Offer . " slow(Tooltip.ResolvePos,3,) present(here,308x81,0,1,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 500ms (gen 11).> suggested(App,1)",
		"shared header not current", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 500" . P.Offer . " slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 500ms (gen 11).> suggested(App,1)",
		"shared header that raises", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 500" . P.Offer . " slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 500ms (gen 11).> suggested(App,1)",
		"shared header all gone", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 500" . P.Offer . " slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 500ms (gen 11).> suggested(App,1)",
		"shared header during a live text", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 500" . P.Offer . " slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 500ms (gen 11).> suggested(App,1)",
		"shared header of nothing", "11 gen 11 queue 1 prediction 1/1 final 1 exact 0 left 500" . P.Offer . " slow(Tooltip.ResolvePos,3,) present(here,308x50,0,0,11,1,21,0)" . P.Shown . "1)" . P.Final . "1 slot(s), is_final=true, auto-hide in 500ms (gen 11).> suggested(App,1)"]
}

_PredictionBubbleStep_All() {
	Expected := _PredictionBubbleStep_Refused()
	Expected.Push(_PredictionBubbleStep_Shows()*)
	Expected.Push(_PredictionBubbleStep_Loading()*)
	Expected.Push(_PredictionBubbleStep_Offers()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\prediction_bubble_body.ahk"))
}
Test("prediction bubble: what is on the screen is what the record tells, or nothing (prediction-bubble-steps)", _PredictionBubbleStep_All)
