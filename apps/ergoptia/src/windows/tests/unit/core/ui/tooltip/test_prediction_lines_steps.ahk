; tests/unit/core/ui/tooltip/test_prediction_lines_steps.ahk

; ==============================================================================
; MODULE: Lines Of The Prediction Bubble
; DESCRIPTION:
; The lines and the footer of the predictions cut, coloured, measured, placed and drawn
; one step at a time (prediction_lines_body.ahk). A line is what is given and what is
; on the screen, then the calls in their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class predictionLinesPiece {
	static Either := "llm.tooltip.hint_or (( llm.tooltip.hint_accept_center(<tab>) )) llm.tooltip.hint_or"
	static Single := "llm.tooltip.hint_accept_single(<tab>)"
	static Badge := "Badge={H=0,W=0,Zone=0},"
	static Lifetime := "raised ValueError A prediction lifetime must be a non-negative number of seconds."
	static Owner := "owner{7,{control=2,hwnd=1,request_id=3},App,1,,"
	static Made := "window(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound) back(BG) MarginX(0) MarginY(0)"
	static Placed := "place slow(Tooltip.ResolvePos,3,) present(here,"
	static Told := "slow(Tooltip.LlmPresent,3,parts none) suggested(App,"
	static Trans := "text(Text|BackgroundTrans "
	static Rule := "font(s1,Font) text(Text|BackgroundSEP x0 "
	static Gray := "font(norm cGRAY s10,Font)"
	static Next := "font(norm cNEXT s10,Font)"
	static Chord := "font(norm cCMD s8,Font)"
}

; The mark of the chosen line.
_predictionLines_Marks() {
	P := predictionLinesPiece
	return ["footer before any setting", "{Hint=" . P.Single . ",Info=,InfoSizing=} |",
		"shortest display", "600 |",
		"prefixes -5 for 1", "{Selected=>,Unselected=>  } |",
		"prefixes -5 for 2", "{Selected=>,Unselected=>  } |",
		"prefixes -5 for 3", "{Selected=>,Unselected=>  } |",
		"prefixes -4 for 1", "{Selected=>,Unselected=> } |",
		"prefixes -4 for 2", "{Selected=>,Unselected=> } |",
		"prefixes -4 for 3", "{Selected=>,Unselected=> } |",
		"prefixes -3 for 1", "{Selected=>,Unselected=>} |",
		"prefixes -3 for 2", "{Selected=>,Unselected=>} |",
		"prefixes -3 for 3", "{Selected=>,Unselected=>} |",
		"prefixes -2 for 1", "{Selected=>,Unselected=  ~} |",
		"prefixes -2 for 2", "{Selected=>,Unselected=  ~} |",
		"prefixes -2 for 3", "{Selected=>,Unselected=  ~} |",
		"prefixes -1 for 1", "{Selected=>,Unselected= ~} |",
		"prefixes -1 for 2", "{Selected=>,Unselected= ~} |",
		"prefixes -1 for 3", "{Selected=>,Unselected= ~} |",
		"prefixes 0 for 1", "{Selected=>,Unselected=~} |",
		"prefixes 0 for 2", "{Selected=>,Unselected=~} |",
		"prefixes 0 for 3", "{Selected=>,Unselected=~} |",
		"prefixes 1 for 1", "{Selected=>,Unselected=~} |",
		"prefixes 1 for 2", "{Selected= >,Unselected=~} |",
		"prefixes 1 for 3", "{Selected= >,Unselected=~} |",
		"prefixes 2 for 1", "{Selected=>,Unselected=~} |",
		"prefixes 2 for 2", "{Selected=  >,Unselected=~} |",
		"prefixes 2 for 3", "{Selected=  >,Unselected=~} |",
		"prefixes set to 2", "<  > ><~> |",
		"prefixes set to 2 alone", "<> ><~> |",
		"prefixes set to 0", "<> ><~> |",
		"prefixes set to 0 alone", "<> ><~> |",
		"prefixes set to -2", "<> ><  ~> |",
		"prefixes set to -2 alone", "<> ><  ~> |",
		"repeat -1", " |",
		"repeat 0", " |",
		"repeat 1", "ab |",
		"repeat 3", "ababab |"]
}

; What a slot reads, and in which role.
_predictionLines_Pieces1() {
	return ["pieces of a kind unknown", "[{Bold=0,Role=typed,Text=a}] |",
		"pieces unchosen of a kind unknown", "[{Bold=0,Role=typed,Text=a}] |",
		"body of a kind unknown", "a |",
		"measured a kind unknown", "{H=20,Selected={H=20,Pieces=[{H=20,W=10}],W=10},Unselected={H=20,Pieces=[{H=20,W=10}],W=10},W=10} | measure(a) measure(a)",
		"row of a kind unknown", "{H=60,Selected={H=20,Pieces=[{H=20,W=10}],W=10},Unselected={H=20,Pieces=[{H=20,W=10}],W=10},W=20} | measure(a) measure(a)",
		"pieces of a number", "[] |",
		"pieces unchosen of a number", "[] |",
		"body of a number", " |",
		"measured a number", "{H=0,Selected={H=0,Pieces=[],W=0},Unselected={H=0,Pieces=[],W=0},W=0} |",
		"row of a number", "{H=60,Selected={H=0,Pieces=[],W=0},Unselected={H=0,Pieces=[],W=0},W=10} |",
		"pieces of a text", "[{Bold=0,Role=next,Text=a text}] |",
		"pieces unchosen of a text", "[{Bold=0,Role=next,Text=a text}] |",
		"body of a text", "a text |",
		"measured a text", "{H=20,Selected={H=20,Pieces=[{H=20,W=60}],W=60},Unselected={H=20,Pieces=[{H=20,W=60}],W=60},W=60} | measure(a text) measure(a text)",
		"row of a text", "{H=60,Selected={H=20,Pieces=[{H=20,W=60}],W=60},Unselected={H=20,Pieces=[{H=20,W=60}],W=60},W=70} | measure(a text) measure(a text)",
		"pieces of an object of a text", "[{Bold=0,Role=next,Text=t}] |",
		"pieces unchosen of an object of a text", "[{Bold=0,Role=next,Text=t}] |",
		"body of an object of a text", "t |",
		"measured an object of a text", "{H=20,Selected={H=20,Pieces=[{H=20,W=10}],W=10},Unselected={H=20,Pieces=[{H=20,W=10}],W=10},W=10} | measure(t) measure(t)",
		"row of an object of a text", "{H=60,Selected={H=20,Pieces=[{H=20,W=10}],W=10},Unselected={H=20,Pieces=[{H=20,W=10}],W=10},W=20} | measure(t) measure(t)",
		"pieces of an object of nothing", "[] |",
		"pieces unchosen of an object of nothing", "[] |",
		"body of an object of nothing", " |",
		"measured an object of nothing", "{H=0,Selected={H=0,Pieces=[],W=0},Unselected={H=0,Pieces=[],W=0},W=0} |",
		"row of an object of nothing", "{H=60,Selected={H=0,Pieces=[],W=0},Unselected={H=0,Pieces=[],W=0},W=10} |",
		"pieces of chunks of nothing", "[{Bold=0,Role=next,Text=whole}] |",
		"pieces unchosen of chunks of nothing", "[{Bold=0,Role=next,Text=whole}] |",
		"body of chunks of nothing", "whole |",
		"measured chunks of nothing", "{H=20,Selected={H=20,Pieces=[{H=20,W=50}],W=50},Unselected={H=20,Pieces=[{H=20,W=50}],W=50},W=50} | measure(whole) measure(whole)",
		"row of chunks of nothing", "{H=60,Selected={H=20,Pieces=[{H=20,W=50}],W=50},Unselected={H=20,Pieces=[{H=20,W=50}],W=50},W=60} | measure(whole) measure(whole)",
		"pieces of corrected", "[{Bold=0,Role=typed,Text=He},{Bold=0,Role=corrected,Text=llo},{Bold=0,Role=next,Text= world}] |",
		"pieces unchosen of corrected", "[{Bold=0,Role=typed,Text=He},{Bold=1,Role=corrected,Text=llo},{Bold=1,Role=next,Text= world}] |",
		"body of corrected", "Hello world |",
		"measured corrected", "{H=20,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=30},{H=20,W=60}],W=110},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=36},{H=20,W=72}],W=128},W=128} | measure(He) measure(llo) measure( world) measure(He) measure(llo,bold) measure( world,bold)",
		"row of corrected", "{H=60,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=30},{H=20,W=60}],W=110},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=36},{H=20,W=72}],W=128},W=137} | measure(He) measure(llo) measure( world) measure(He) measure(llo,bold) measure( world,bold)",
		"pieces of corrected and nothing typed", "[{Bold=0,Role=corrected,Text=llo}] |",
		"pieces unchosen of corrected and nothing typed", "[{Bold=0,Role=corrected,Text=llo}] |",
		"body of corrected and nothing typed", "llo |",
		"measured corrected and nothing typed", "{H=20,Selected={H=20,Pieces=[{H=20,W=30}],W=30},Unselected={H=20,Pieces=[{H=20,W=30}],W=30},W=30} | measure(llo) measure(llo)",
		"row of corrected and nothing typed", "{H=60,Selected={H=20,Pieces=[{H=20,W=30}],W=30},Unselected={H=20,Pieces=[{H=20,W=30}],W=30},W=40} | measure(llo) measure(llo)",
		"pieces of corrected with it kept", "[{Bold=0,Role=typed,Text=He},{Bold=0,Role=corrected,Text=llo},{Bold=0,Role=next,Text= world}] |",
		"pieces unchosen of corrected with it kept", "[{Bold=0,Role=typed,Text=He},{Bold=1,Role=corrected,Text=llo},{Bold=1,Role=next,Text= world}] |",
		"body of corrected with it kept", "Hello world |",
		"measured corrected with it kept", "{H=20,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=30},{H=20,W=60}],W=110},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=36},{H=20,W=72}],W=128},W=128} | measure(He) measure(llo) measure( world) measure(He) measure(llo,bold) measure( world,bold)",
		"row of corrected with it kept", "{H=60,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=30},{H=20,W=60}],W=110},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=36},{H=20,W=72}],W=128},W=137} | measure(He) measure(llo) measure( world) measure(He) measure(llo,bold) measure( world,bold)",
		"pieces of corrected without emphasis", "[{Bold=0,Role=typed,Text=He},{Bold=0,Role=corrected,Text=llo},{Bold=0,Role=next,Text= world}] |",
		"pieces unchosen of corrected without emphasis", "[{Bold=0,Role=typed,Text=He},{Bold=0,Role=corrected,Text=llo},{Bold=0,Role=next,Text= world}] |",
		"body of corrected without emphasis", "Hello world |",
		"measured corrected without emphasis", "{H=20,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=30},{H=20,W=60}],W=110},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=30},{H=20,W=60}],W=110},W=110} | measure(He) measure(llo) measure( world) measure(He) measure(llo) measure( world)",
		"row of corrected without emphasis", "{H=60,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=30},{H=20,W=60}],W=110},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=30},{H=20,W=60}],W=110},W=120} | measure(He) measure(llo) measure( world) measure(He) measure(llo) measure( world)",
		"pieces of corrected, unsaid", "[{Bold=0,Role=typed,Text=He},{Bold=0,Role=corrected,Text=llo}] |",
		"pieces unchosen of corrected, unsaid", "[{Bold=0,Role=typed,Text=He},{Bold=0,Role=corrected,Text=llo}] |",
		"body of corrected, unsaid", "Hello |",
		"measured corrected, unsaid", "{H=20,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=30}],W=50},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=30}],W=50},W=50} | measure(He) measure(llo) measure(He) measure(llo)",
		"row of corrected, unsaid", "{H=60,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=30}],W=50},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=30}],W=50},W=60} | measure(He) measure(llo) measure(He) measure(llo)",
		"pieces of nothing", "[] |",
		"pieces unchosen of nothing", "[] |",
		"body of nothing", " |",
		"measured nothing", "{H=0,Selected={H=0,Pieces=[],W=0},Unselected={H=0,Pieces=[],W=0},W=0} |",
		"row of nothing", "{H=60,Selected={H=0,Pieces=[],W=0},Unselected={H=0,Pieces=[],W=0},W=10} |",
		"pieces of spaces", "[] |",
		"pieces unchosen of spaces", "[] |",
		"body of spaces", " |",
		"measured spaces", "{H=0,Selected={H=0,Pieces=[],W=0},Unselected={H=0,Pieces=[],W=0},W=0} |",
		"row of spaces", "{H=60,Selected={H=0,Pieces=[],W=0},Unselected={H=0,Pieces=[],W=0},W=10} |",
		"pieces of spaces first", "[{Bold=0,Role=typed,Text=a},{Bold=0,Role=typed,Text= b}] |",
		"pieces unchosen of spaces first", "[{Bold=0,Role=typed,Text=a},{Bold=0,Role=typed,Text= b}] |",
		"body of spaces first", "a b |",
		"measured spaces first", "{H=20,Selected={H=20,Pieces=[{H=20,W=10},{H=20,W=20}],W=30},Unselected={H=20,Pieces=[{H=20,W=10},{H=20,W=20}],W=30},W=30} | measure(a) measure( b) measure(a) measure( b)",
		"row of spaces first", "{H=60,Selected={H=20,Pieces=[{H=20,W=10},{H=20,W=20}],W=30},Unselected={H=20,Pieces=[{H=20,W=10},{H=20,W=20}],W=30},W=40} | measure(a) measure( b) measure(a) measure( b)"]
}

; What a slot reads, and in which role.
_predictionLines_Pieces2() {
	return ["pieces of typed and to come", "[{Bold=0,Role=typed,Text=He},{Bold=0,Role=next,Text= world}] |",
		"pieces unchosen of typed and to come", "[{Bold=0,Role=typed,Text=He},{Bold=0,Role=next,Text= world}] |",
		"body of typed and to come", "He world |",
		"measured typed and to come", "{H=20,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=60}],W=80},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=60}],W=80},W=80} | measure(He) measure( world) measure(He) measure( world)",
		"row of typed and to come", "{H=60,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=60}],W=80},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=60}],W=80},W=90} | measure(He) measure( world) measure(He) measure( world)",
		"pieces of typed, a space, to come", "[{Bold=0,Role=typed,Text=He },{Bold=0,Role=next,Text=world}] |",
		"pieces unchosen of typed, a space, to come", "[{Bold=0,Role=typed,Text=He },{Bold=0,Role=next,Text=world}] |",
		"body of typed, a space, to come", "He world |",
		"measured typed, a space, to come", "{H=20,Selected={H=20,Pieces=[{H=20,W=30},{H=20,W=50}],W=80},Unselected={H=20,Pieces=[{H=20,W=30},{H=20,W=50}],W=80},W=80} | measure(He ) measure(world) measure(He ) measure(world)",
		"row of typed, a space, to come", "{H=60,Selected={H=20,Pieces=[{H=20,W=30},{H=20,W=50}],W=80},Unselected={H=20,Pieces=[{H=20,W=30},{H=20,W=50}],W=80},W=90} | measure(He ) measure(world) measure(He ) measure(world)",
		"pieces of typed, to come after a space", "[{Bold=0,Role=typed,Text=He},{Bold=0,Role=next,Text= world}] |",
		"pieces unchosen of typed, to come after a space", "[{Bold=0,Role=typed,Text=He},{Bold=0,Role=next,Text= world}] |",
		"body of typed, to come after a space", "He world |",
		"measured typed, to come after a space", "{H=20,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=60}],W=80},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=60}],W=80},W=80} | measure(He) measure( world) measure(He) measure( world)",
		"row of typed, to come after a space", "{H=60,Selected={H=20,Pieces=[{H=20,W=20},{H=20,W=60}],W=80},Unselected={H=20,Pieces=[{H=20,W=20},{H=20,W=60}],W=80},W=90} | measure(He) measure( world) measure(He) measure( world)",
		"pieces of words to come only", "[{Bold=0,Role=next,Text=next}] |",
		"pieces unchosen of words to come only", "[{Bold=0,Role=next,Text=next}] |",
		"body of words to come only", "next |",
		"measured words to come only", "{H=20,Selected={H=20,Pieces=[{H=20,W=40}],W=40},Unselected={H=20,Pieces=[{H=20,W=40}],W=40},W=40} | measure(next) measure(next)",
		"row of words to come only", "{H=60,Selected={H=20,Pieces=[{H=20,W=40}],W=40},Unselected={H=20,Pieces=[{H=20,W=40}],W=40},W=50} | measure(next) measure(next)",
		"awaited, a number", "1 |",
		"awaited, a word", "0 |",
		"awaited, an ellipsis", "1 |",
		"awaited, an object", "1 |",
		"awaited, dots", "1 |",
		"awaited, nothing", "1 |",
		"awaited, spaces", "1 |",
		"awaited, the mark", "0 |",
		"awaited by its mark", "1 |",
		"awaited by another mark", "0 |",
		"awaited by the usual mark", "1 |",
		"awaited slots, all", "1 |",
		"awaited slots, all but one", "0 |",
		"awaited slots, none", "0 |",
		"colour typed", "GRAY GRAY |",
		"colour corrected", "CORR GRAY |",
		"colour next", "NEXT GRAY |"]
}

; The chords, in words.
_predictionLines_Words() {
	P := predictionLinesPiece
	return ["words of <>", " |",
		"shortcut of <>", "2 |",
		"hint of <>", P.Either . " |",
		"words of <none>", " |",
		"shortcut of <none>", "2 |",
		"hint of <none>", "<shift+tab> (( llm.tooltip.hint_accept_center(<tab>) )) <ctrl+tab> |",
		"words of <alt>", "[alt] |",
		"shortcut of <alt>", "[alt]+2 |",
		"hint of <alt>", P.Either . " |",
		"words of <ctrl+alt>", "[ctrl]+[alt] |",
		"shortcut of <ctrl+alt>", "[ctrl]+[alt]+2 |",
		"hint of <ctrl+alt>", P.Either . " |",
		"words of < shift + CTRL >", "[shift]+[CTRL] |",
		"shortcut of < shift + CTRL >", "[ctrl]+[shift]+2 |",
		"hint of < shift + CTRL >", P.Either . " |",
		"words of <alt++ctrl>", "[alt]+[ctrl] |",
		"shortcut of <alt++ctrl>", "[ctrl]+[alt]+2 |",
		"hint of <alt++ctrl>", P.Either . " |",
		"words of <+>", " |",
		"shortcut of <+>", "2 |",
		"hint of <+>", P.Either . " |",
		"words of <win>", "[win] |",
		"shortcut of <win>", "2 |",
		"hint of <win>", P.Either . " |",
		"shortcut 0 Integer", " |",
		"shortcut 1 Integer", "[alt]+1 |",
		"shortcut 9 Integer", "[alt]+9 |",
		"shortcut 10 Integer", "[alt]+0 |",
		"shortcut 11 Integer", " |",
		"shortcut 1 String", " |",
		"shortcut 1.0 Float", " |",
		"hint for 0", P.Single . " |",
		"hint for 1", P.Single . " |",
		"hint for 2", P.Either . " |",
		"either in its language", "a or b |",
		"either untranslated", "llm.tooltip.hint_or |"]
}

; The settings, the times and the bar.
_predictionLines_Settings1() {
	P := predictionLinesPiece
	return ["set a bar", "1,,1,,9,win |",
		"set a model", "0,m,1,,9,win |",
		"set an indent", "0,,1,,-2,win |",
		"set keys", "0,,1,alt,9,win |",
		"set no bar", "0,,1,,9,win |",
		"set no keys", "0,,1,,9,win |",
		"set no map", "1,old,4,win,9,win |",
		"set no model", "0,,1,,9,win |",
		"set no slot", "0,,1,,9,win |",
		"set nothing", "0,,1,,9,win |",
		"set one slot", "0,,1,,9,win |",
		"set other keys", "0,,1,,9, |",
		"set slots", "0,,1,,9,win |",
		"chain not started", "0 same 0 0 |",
		"chain refreshed not started", "0 same 0 0 |",
		"chain reset not started", "0 same 0 0 |",
		"chain shown", "same same 200 700 |",
		"chain refreshed shown", "same now 200 0 |",
		"chain reset shown", "0 same 0 0 |",
		"chain shown at once", "same same 700 700 |",
		"chain refreshed shown at once", "same now 0 0 |",
		"chain reset shown at once", "0 same 0 0 |",
		"chain started", "1000 same 700 700 | budget(LLM,prediction.display,1,900)",
		"chain refreshed started", "now now long 0 | budget(LLM,prediction.display,1,900)",
		"chain reset started", "0 same 0 0 |",
		"chain updated", "same same 200 500 |",
		"chain refreshed updated", "same now 200 0 |",
		"chain reset updated", "0 now 0 0 |",
		"chain updated, never shown", "now same 500 500 | budget(LLM,prediction.display,1,900)",
		"chain refreshed updated, never shown", "now now long 0 | budget(LLM,prediction.display,1,900)",
		"chain reset updated, never shown", "0 now 0 0 |",
		"chain started again", "10000 |",
		"bar of <> /", " |",
		"widest bar of <> /", "⏱ 10.00 s — 10.00 s |",
		"bar of <m> /", "m |",
		"widest bar of <m> /", "m — ⏱ 10.00 s — 10.00 s |",
		"bar of <m> 0/0", "m |",
		"widest bar of <m> 0/0", "m — ⏱ 10.00 s — 10.00 s |",
		"bar of <m> 1500/0", "m — ⏱ 1.50 s |",
		"widest bar of <m> 1500/0", "m — ⏱ 1.50 s — 10.00 s |",
		"bar of <m> 1500/2500", "m — ⏱ 1.50 s — 2.50 s |",
		"widest bar of <m> 1500/2500", "m — ⏱ 1.50 s — 2.50 s |",
		"bar of <m> 0/2500", "m — ⏱ 2.50 s |",
		"widest bar of <m> 0/2500", "m — ⏱ 10.00 s — 2.50 s |",
		"bar of <> 1500/2500", "⏱ 1.50 s — 2.50 s |",
		"widest bar of <> 1500/2500", "⏱ 1.50 s — 2.50 s |",
		"bar of <> 0/2500", "⏱ 2.50 s |",
		"widest bar of <> 0/2500", "⏱ 10.00 s — 2.50 s |",
		"bar of <> 1500/0", "⏱ 1.50 s |",
		"widest bar of <> 1500/0", "⏱ 1.50 s — 10.00 s |",
		"bar of <m> x/1", "m — ⏱ 0.00 s |",
		"widest bar of <m> x/1", "m — ⏱ 10.00 s — 0.00 s |",
		"bar of <m> 1/-1", "m — ⏱ 0.00 s |",
		"widest bar of <m> 1/-1", "m — ⏱ 0.00 s — 10.00 s |",
		"footer without a bar", "{Hint=" . P.Single . ",Info=,InfoSizing=} |",
		"footer with a bar", "{Hint=" . P.Either . ",Info=m — ⏱ 4.00 s — 5.00 s,InfoSizing=m — ⏱ 10.00 s — 10.00 s} |",
		"lifetime of <0.0> Integer 1", "0 |",
		"lifetime of <0.0> String 2", "0 |",
		"lifetime of <0.5> Float 3", "1000 |",
		"lifetime of <1.0> Integer 4", "1000 |",
		"lifetime of <1.5> Float 5", "1000 |",
		"lifetime of <1.6> Float 6", "1100 |",
		"lifetime of <3.0> Integer 7", "2500 |",
		"lifetime of <3.0> String 8", "2500 |",
		"lifetime of <-1.0> Integer 9", P.Lifetime . " at _LLM_TooltipLifetimeMs [-1] |",
		"lifetime of <-0.1> Float 10", P.Lifetime . " at _LLM_TooltipLifetimeMs [-0.10000000000000001] |",
		"lifetime of <9.0> String 11", P.Lifetime . " at _LLM_TooltipLifetimeMs [x] |",
		"lifetime of <9.0> String 12", P.Lifetime . " |",
		"next end of none", "0 |",
		"next end of one for ever", "0 |"]
}

; The settings, the times and the bar.
_predictionLines_Settings2() {
	return ["next end of several", "10 |",
		"next end of one ended", "0 |",
		"next end in a moment", "1 |",
		"armed for a row", "1 | timer(bound,-31)",
		"armed for a row without a bubble", "0 |",
		"armed for no row", "0 |",
		"armed for the shortest", "1 | timer(bound,-2)"]
}

; The sizes and the places.
_predictionLines_Places() {
	P := predictionLinesPiece
	return ["footer measured 1", "{Combined=0,CombinedSizing=0,Hint=0,Info=0,InfoSizing=0,Sep={H=16,W=24}} |",
		"footer measured 2", "{Combined=0,CombinedSizing=0,Hint={H=16,W=32},Info=0,InfoSizing=0,Sep={H=16,W=24}} |",
		"footer measured 3", "{Combined=0,CombinedSizing=0,Hint=0,Info={H=14,W=28},InfoSizing={H=14,W=35},Sep={H=16,W=24}} |",
		"footer measured 4", "{Combined={H=16,W=84},CombinedSizing={H=16,W=91},Hint={H=16,W=32},Info={H=14,W=28},InfoSizing={H=14,W=35},Sep={H=16,W=24}} |",
		"footer measured 5", "{Combined=0,CombinedSizing={H=16,W=91},Hint={H=16,W=32},Info=0,InfoSizing={H=14,W=35},Sep={H=16,W=24}} |",
		"column 1", "{PredsW=50,ZoneW=0} |",
		"column 2", "{PredsW=65,ZoneW=15} |",
		"column 3", "{PredsW=56,ZoneW=6} |",
		"column 4", "{PredsW=100,ZoneW=15} |",
		"column 5", "{PredsW=0,ZoneW=0} |",
		"placement 1", "{LabelX=85,LineLimit=80,Truncated=0} |",
		"placement 2", "{LabelX=85,LineLimit=80,Truncated=1} |",
		"placement 3", "{LabelX=100,LineLimit=100,Truncated=0} |",
		"placement 4", "{LabelX=85,LineLimit=80,Truncated=0} |",
		"layout 1", "{CombinedY=0,ContentW=115,H=53,HintY=0,InfoY=0,Mode=none,RowY=[4,24],SepY=0,W=127,ZoneW=15} |",
		"layout 2", "{CombinedY=0,ContentW=115,H=75,HintY=55,InfoY=0,Mode=stacked,RowY=[4,24],SepY=52,W=127,ZoneW=15} |",
		"layout 3", "{CombinedY=0,ContentW=115,H=73,HintY=0,InfoY=55,Mode=stacked,RowY=[4,24],SepY=52,W=127,ZoneW=15} |",
		"layout 4", "{CombinedY=55,ContentW=115,H=75,HintY=0,InfoY=0,Mode=combined,RowY=[4,24],SepY=52,W=127,ZoneW=15} |",
		"layout 5", "{CombinedY=0,ContentW=115,H=91,HintY=55,InfoY=73,Mode=stacked,RowY=[4,24],SepY=52,W=127,ZoneW=15} |",
		"layout 6", "{CombinedY=0,ContentW=184,H=91,HintY=55,InfoY=73,Mode=stacked,RowY=[4,24],SepY=52,W=196,ZoneW=15} |",
		"layout 7", "{CombinedY=0,ContentW=115,H=91,HintY=55,InfoY=73,Mode=stacked,RowY=[4,24],SepY=52,W=127,ZoneW=15} |",
		"layout 8", "{CombinedY=0,ContentW=25,H=66,HintY=30,InfoY=48,Mode=stacked,RowY=[4],SepY=27,W=37,ZoneW=15} |",
		"layout 9", "{CombinedY=0,ContentW=15,H=8,HintY=0,InfoY=0,Mode=none,RowY=[],SepY=0,W=27,ZoneW=15} |",
		"layout 10", "{CombinedY=0,ContentW=168,H=75,HintY=55,InfoY=0,Mode=stacked,RowY=[4,24],SepY=52,W=180,ZoneW=15} |",
		"layout around 87", "{CombinedY=30,ContentW=87,H=50,HintY=0,InfoY=0,Mode=combined,RowY=[4],SepY=27,W=99,ZoneW=15} |",
		"layout around 88", "{CombinedY=30,ContentW=88,H=50,HintY=0,InfoY=0,Mode=combined,RowY=[4],SepY=27,W=100,ZoneW=15} |",
		"layout around 89", "{CombinedY=30,ContentW=89,H=50,HintY=0,InfoY=0,Mode=combined,RowY=[4],SepY=27,W=101,ZoneW=15} |",
		"header of none", "{" . P.Badge . "ContentH=[],H=0,LabelSizes=[],LabelW=0,RowH=[],RowY=[],Sizes=[],TextW=0,TextX=6,W=0} |",
		"header of two", "{" . P.Badge . "ContentH=[20,25],H=63,LabelSizes=[{H=0,W=0},{H=9,W=8}],LabelW=8,RowH=[28,33],RowY=[0,29],Sizes=[{H=20,W=10},{H=25,W=30}],TextW=30,TextX=6,W=55} |",
		"header without labels", "{" . P.Badge . "ContentH=[20],H=29,LabelSizes=[{H=0,W=0}],LabelW=0,RowH=[28],RowY=[0],Sizes=[{H=20,W=10}],TextW=10,TextX=6,W=22} |",
		"header of a narrow label", "{" . P.Badge . "ContentH=[20],H=29,LabelSizes=[{H=1,W=1}],LabelW=1,RowH=[28],RowY=[0],Sizes=[{H=20,W=10}],TextW=10,TextX=6,W=28} |",
		"header with signs", "{Badge={H=2,W=8,Zone=12},ContentH=[22,32],H=72,LabelSizes=[{H=0,W=0},{H=9,W=8}],LabelW=8,RowH=[30,40],RowY=[0,31],Sizes=[{H=20,W=10},{H=25,W=30}],TextW=30,TextX=18,W=67} |",
		"header measured", "{Badge={H=2,W=8,Zone=12},ContentH=[22,32],H=72,LabelSizes=[{H=16,W=8},{H=0,W=0}],LabelW=8,RowH=[30,40],RowY=[0,31],Sizes=[{H=20,W=30},{H=20,W=20}],TextW=30,TextX=18,W=67} | measure(abc) measure(de)",
		"layout shifted, at least 50", "{CombinedY=85,ContentW=115,H=105,HintY=30,InfoY=30,Mode=combined,RowY=[34,54],SepY=82,W=127,ZoneW=15} |",
		"layout shifted, at least 500", "{CombinedY=85,ContentW=115,H=105,HintY=30,InfoY=30,Mode=combined,RowY=[34,54],SepY=82,W=500,ZoneW=15} |"]
}

; What is drawn.
_predictionLines_Drawn() {
	P := predictionLinesPiece
	return ["text drawn 1", "0 |",
		"text drawn 2", "30 | font(norm cCOL s10,Font) " . P.Trans . "x1 y12 w32 h20|abc)",
		"text drawn 3", "36 | font(bold cCOL s10,Font) " . P.Trans . "x1 y12 w38 h20|abc)",
		"text drawn 4", "30 | font(norm italic cCOL s10,Font) " . P.Trans . "x1 y12 w32 h20|abc)",
		"text drawn 5", "7 | font(norm cCOL s10,Font) " . P.Trans . "x1 y23 w9 h9|abc)",
		"text drawn 6", "7 | font(norm cCOL s10,Font) " . P.Trans . "x1 y2 w9 h90|abc)",
		"text drawn 7", "6 | font(norm cCOL s10,Font) " . P.Trans . "0x4000 x1 y23 w6 h9|abc)",
		"text drawn 8", "7 | font(norm cCOL s10,Font) " . P.Trans . "x1 y23 w9 h9|abc)",
		"text drawn 9", "1 | font(norm cCOL s10,Font) " . P.Trans . "0x4000 x1 y23 w1 h9|abc)",
		"text drawn 10", "7 | font(norm cCOL s10,Font) " . P.Trans . "x1 y23 w9 h9|abc)",
		"line drawn within 0", "128 | " . P.Gray . " " . P.Trans . "x5 y2 w22 h20|He) font(bold cCORR s10,Font) " . P.Trans . "x25 y2 w38 h20|llo) font(bold cNEXT s10,Font) " . P.Trans . "x61 y2 w74 h20| world)",
		"line drawn within 1", "1 | " . P.Gray . " " . P.Trans . "0x4000 x5 y2 w1 h20|He)",
		"line drawn within 24", "24 | " . P.Gray . " " . P.Trans . "x5 y2 w22 h20|He) font(bold cCORR s10,Font) " . P.Trans . "0x4000 x25 y2 w4 h20|llo)",
		"line drawn within 25", "25 | " . P.Gray . " " . P.Trans . "x5 y2 w22 h20|He) font(bold cCORR s10,Font) " . P.Trans . "0x4000 x25 y2 w5 h20|llo)",
		"line drawn within 60", "60 | " . P.Gray . " " . P.Trans . "x5 y2 w22 h20|He) font(bold cCORR s10,Font) " . P.Trans . "x25 y2 w38 h20|llo) font(bold cNEXT s10,Font) " . P.Trans . "0x4000 x61 y2 w4 h20| world)",
		"line drawn within 61", "61 | " . P.Gray . " " . P.Trans . "x5 y2 w22 h20|He) font(bold cCORR s10,Font) " . P.Trans . "x25 y2 w38 h20|llo) font(bold cNEXT s10,Font) " . P.Trans . "0x4000 x61 y2 w5 h20| world)",
		"line drawn within 500", "128 | " . P.Gray . " " . P.Trans . "x5 y2 w22 h20|He) font(bold cCORR s10,Font) " . P.Trans . "x25 y2 w38 h20|llo) font(bold cNEXT s10,Font) " . P.Trans . "x61 y2 w74 h20| world)",
		"line drawn without a limit", "128 | " . P.Gray . " " . P.Trans . "x5 y2 w22 h20|He) font(bold cGRAY s10,Font) " . P.Trans . "x25 y2 w38 h20|llo) font(bold cGRAY s10,Font) " . P.Trans . "x61 y2 w74 h20| world)",
		"line drawn as measured", "9 | " . P.Gray . " " . P.Trans . "x5 y20 w3 h2|He) font(bold cCORR s10,Font) " . P.Trans . "x6 y18 w5 h4|llo) font(bold cNEXT s10,Font) " . P.Trans . "x9 y16 w7 h6| world)",
		"footer drawn 1", " |",
		"footer drawn 2", " | " . P.Rule . "y52 w127 h1|) font(norm cHINT s8,Font) " . P.Trans . "x47 y55 w34 h16|hint)",
		"footer drawn 3", " | " . P.Rule . "y52 w127 h1|) font(norm cINFO s7,Font) " . P.Trans . "x49 y55 w30 h14|info)",
		"footer drawn 4", " | " . P.Rule . "y52 w127 h1|) font(norm cHINT s8,Font) " . P.Trans . "x44 y55 w10 h16|a) font(norm cSEP s8,Font) " . P.Trans . "x52 y55 w26 h16| | ) font(norm cINFO s7,Font) " . P.Trans . "x76 y57 w9 h14|b)",
		"footer drawn 5", " | " . P.Rule . "y52 w127 h1|) font(norm cHINT s8,Font) " . P.Trans . "x27 y55 w74 h16|hint hint) font(norm cINFO s7,Font) " . P.Trans . "x49 y73 w30 h14|info)",
		"built of a slot awaited between two", "1 gen 10 queue 1 prediction 3/3 final 1 exact 0 left 0 " . P.Owner . "0} | " . P.Made . " " . P.Gray . " " . P.Trans . "x16 y4 w52 h20|first) " . P.Chord . " " . P.Trans . "x246 y8 w58 h16|[alt]+1) font(norm italic cLOAD s10,Font) " . P.Trans . "x16 y24 w52 h20|…wait) font(norm cCUR s10,Font) " . P.Trans . "x6 y44 w22 h20|> ) " . P.Next . " " . P.Trans . "x26 y44 w52 h20|third) " . P.Next . " " . P.Trans . "x76 y44 w42 h20| TAB) " . P.Chord . " " . P.Trans . "x246 y48 w58 h16|[alt]+3) " . P.Rule . "y67 w308 h1|) font(norm cHINT s8,Font) " . P.Trans . "x6 y70 w298 h16|" . P.Single . ") prepare(308x90,0) slow(Tooltip.LlmBuild,3,slots=3) surface(308x90,10) " . P.Placed . "308x90,0,0,10,1,20,0) presented barrier attach(3) " . P.Told . "3)",
		"built of a slot wider than the footer", "1 gen 10 queue 1 prediction 1/2 final 1 exact 0 left 0 " . P.Owner . "0} | " . P.Made . " font(norm cCUR s10,Font) " . P.Trans . "x6 y4 w22 h20|> ) " . P.Next . " " . P.Trans . "x26 y4 w252 h20|twenty-five letters here.) " . P.Next . " " . P.Trans . "x276 y4 w42 h20| TAB) " . P.Chord . " " . P.Trans . "x321 y8 w58 h16|[alt]+1) " . P.Gray . " " . P.Trans . "x16 y24 w12 h20|b) " . P.Chord . " " . P.Trans . "x321 y28 w58 h16|[alt]+2) " . P.Rule . "y47 w383 h1|) font(norm cHINT s8,Font) " . P.Trans . "x43 y50 w298 h16|" . P.Single . ") prepare(383x70,0) slow(Tooltip.LlmBuild,3,slots=2) surface(383x70,10) " . P.Placed . "383x70,0,0,10,1,20,0) presented barrier attach(1) " . P.Told . "2)",
		"built of a slot wider than the footer, beside", "1 gen 10 queue 1 prediction 2/2 final 1 exact 0 left 0 " . P.Owner . "0} | " . P.Made . " " . P.Gray . " " . P.Trans . "x16 y4 w252 h20|twenty-five letters here.) " . P.Chord . " " . P.Trans . "x321 y8 w58 h16|[alt]+1) font(norm cCUR s10,Font) " . P.Trans . "x6 y24 w22 h20|> ) " . P.Next . " " . P.Trans . "x26 y24 w12 h20|b) " . P.Next . " " . P.Trans . "x36 y24 w42 h20| TAB) " . P.Chord . " " . P.Trans . "x321 y28 w58 h16|[alt]+2) " . P.Rule . "y47 w383 h1|) font(norm cHINT s8,Font) " . P.Trans . "x43 y50 w298 h16|" . P.Single . ") prepare(383x70,0) slow(Tooltip.LlmBuild,3,slots=2) surface(383x70,10) " . P.Placed . "383x70,0,0,10,1,20,0) presented barrier attach(2) " . P.Told . "2)",
		"built of a wide slot beside the chosen one", "1 gen 10 queue 1 prediction 2/2 final 1 exact 0 left 0 " . P.Owner . "0} | " . P.Made . " " . P.Gray . " " . P.Trans . "0x4000 x16 y4 w329 h20|a line much longer than any footer could ever be) " . P.Chord . " " . P.Trans . "x350 y8 w58 h16|[alt]+1) font(norm cCUR s10,Font) " . P.Trans . "x6 y24 w22 h20|> ) " . P.Next . " " . P.Trans . "x26 y24 w12 h20|b) " . P.Next . " " . P.Trans . "x36 y24 w42 h20| TAB) " . P.Chord . " " . P.Trans . "x350 y28 w58 h16|[alt]+2) " . P.Rule . "y47 w412 h1|) font(norm cHINT s8,Font) " . P.Trans . "x58 y50 w298 h16|" . P.Single . ") prepare(412x70,0) slow(Tooltip.LlmBuild,3,slots=2) surface(412x70,10) " . P.Placed . "412x70,0,0,10,1,20,0) presented barrier attach(2) " . P.Told . "2)",
		"built of a wide slot chosen", "1 gen 10 queue 1 prediction 1/2 final 1 exact 0 left 0 " . P.Owner . "0} | " . P.Made . " font(norm cCUR s10,Font) " . P.Trans . "x6 y4 w22 h20|> ) " . P.Next . " " . P.Trans . "0x4000 x26 y4 w319 h20|a line much longer than any footer could ever be) " . P.Next . " " . P.Trans . "x345 y4 w42 h20| TAB) " . P.Chord . " " . P.Trans . "x350 y8 w58 h16|[alt]+1) " . P.Gray . " " . P.Trans . "x16 y24 w12 h20|b) " . P.Chord . " " . P.Trans . "x350 y28 w58 h16|[alt]+2) " . P.Rule . "y47 w412 h1|) font(norm cHINT s8,Font) " . P.Trans . "x58 y50 w298 h16|" . P.Single . ") prepare(412x70,0) slow(Tooltip.LlmBuild,3,slots=2) surface(412x70,10) " . P.Placed . "412x70,0,0,10,1,20,0) presented barrier attach(1) " . P.Told . "2)",
		"built of awaited slots", "1 gen 10 queue 1 prediction 1/3 final 1 exact 0 left 0 " . P.Owner . "0} | window(+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound) back(tint of accent of ai_loading) MarginX(0) MarginY(0) font(norm italic cLT s10,Font) " . P.Trans . "x6 y4 w142 h20|llm.generating) prepare(172x28,0) slow(Tooltip.LlmBuild,3,slots=3) surface(172x28,10) " . P.Placed . "172x28,0,0,10,1,20,0) presented barrier attach(1) " . P.Told . "3)",
		"built of eleven slots", "1 gen 10 queue 1 prediction 11/11 final 1 exact 0 left 0 " . P.Owner . "0} | " . P.Made . " " . P.Gray . " " . P.Trans . "x16 y4 w12 h20|a) " . P.Chord . " " . P.Trans . "x246 y8 w58 h16|[alt]+1) " . P.Gray . " " . P.Trans . "x16 y24 w12 h20|b) " . P.Chord . " " . P.Trans . "x246 y28 w58 h16|[alt]+2) " . P.Gray . " " . P.Trans . "x16 y44 w12 h20|c) " . P.Chord . " " . P.Trans . "x246 y48 w58 h16|[alt]+3) " . P.Gray . " " . P.Trans . "x16 y64 w12 h20|d) " . P.Chord . " " . P.Trans . "x246 y68 w58 h16|[alt]+4) " . P.Gray . " " . P.Trans . "x16 y84 w12 h20|e) " . P.Chord . " " . P.Trans . "x246 y88 w58 h16|[alt]+5) " . P.Gray . " " . P.Trans . "x16 y104 w12 h20|f) " . P.Chord . " " . P.Trans . "x246 y108 w58 h16|[alt]+6) " . P.Gray . " " . P.Trans . "x16 y124 w12 h20|g) " . P.Chord . " " . P.Trans . "x246 y128 w58 h16|[alt]+7) " . P.Gray . " " . P.Trans . "x16 y144 w12 h20|h) " . P.Chord . " " . P.Trans . "x246 y148 w58 h16|[alt]+8) " . P.Gray . " " . P.Trans . "x16 y164 w12 h20|i) " . P.Chord . " " . P.Trans . "x246 y168 w58 h16|[alt]+9) " . P.Gray . " " . P.Trans . "x16 y184 w12 h20|j) " . P.Chord . " " . P.Trans . "x246 y188 w58 h16|[alt]+0) font(norm cCUR s10,Font) " . P.Trans . "x6 y204 w22 h20|> ) " . P.Next . " " . P.Trans . "x26 y204 w12 h20|k) " . P.Next . " " . P.Trans . "x36 y204 w42 h20| TAB) " . P.Rule . "y227 w308 h1|) font(norm cHINT s8,Font) " . P.Trans . "x6 y230 w298 h16|" . P.Single . ") prepare(308x250,0) slow(Tooltip.LlmBuild,3,slots=11) surface(308x250,10) " . P.Placed . "308x250,0,0,10,1,20,0) presented barrier attach(11) " . P.Told . "11)",
		"claimed without its bubble", "0 gen 11 queue 1 prediction 1/2 final 1 exact 0 left 500 " . P.Owner . "500} |",
		"claimed without its line", "0 gen 11 queue 1 prediction 1/2 final 1 exact 0 left 500 " . P.Owner . "500} |"]
}

_predictionLines_All() {
	Expected := _predictionLines_Marks()
	Expected.Push(_predictionLines_Pieces1()*)
	Expected.Push(_predictionLines_Pieces2()*)
	Expected.Push(_predictionLines_Words()*)
	Expected.Push(_predictionLines_Settings1()*)
	Expected.Push(_predictionLines_Settings2()*)
	Expected.Push(_predictionLines_Places()*)
	Expected.Push(_predictionLines_Drawn()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\prediction_lines_body.ahk"))
}
Test("prediction lines: each piece keeps its role, its place and its width (prediction-lines)", _predictionLines_All)
