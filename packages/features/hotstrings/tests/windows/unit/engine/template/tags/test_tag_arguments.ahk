; tests/unit/hotstrings/engine/template/tags/test_tag_arguments.ahk

; ==============================================================================
; MODULE: Template Tags: Keys, Dates, Waits and Files
; DESCRIPTION:
; How the longer arguments of a tag are read: a key and its modifiers, a date and
; its offsets, a length of time, a file of the personal folder, a category.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Arguments =======
; ============================
; ============================

_TTA_WaitsAndFiles() {
	_TTG_ReadAll([["{wait:500}", "wait@1 ms=500"], ["{wait:500ms}", "wait@1 ms=500"], ["{wait:2s}", "wait@1 ms=2000"], ["{wait:1.5s}", "wait@1 ms=1500"],
		["{wait:1}", "wait@1 ms=1"], ["{wait:0}", "bad_duration at 1"], ["{wait:0s}", "bad_duration at 1"], ["{wait:0.001s}", "wait@1 ms=1"],
		["{wait:0.0005s}", "wait@1 ms=1"], ["{wait:0.0004s}", "bad_duration at 1"], ["{wait:0.0015s}", "wait@1 ms=2"], ["{wait:1.}", "bad_duration at 1"],
		["{wait:1.s}", "bad_duration at 1"], ["{wait:1.5}", "bad_duration at 1"], ["{wait:1.5ms}", "bad_duration at 1"], ["{wait:2S}", "bad_duration at 1"],
		["{wait:2m}", "bad_duration at 1"], ["{wait:s}", "bad_duration at 1"], ["{wait:}", "missing_argument at 1 <wait>"],
		["{wait}", "missing_argument at 1 <wait>"], ["{wait:-1}", "bad_duration at 1"], ["{wait:.5s}", "bad_duration at 1"], ["{wait: 5}", "bad_duration at 1"],
		["{wait:1.5.2s}", "bad_duration at 1"], ["{wait:5 s}", "bad_duration at 1"], ["{wait:1.0004s}", "wait@1 ms=1000"], ["{wait:1.0006s}", "wait@1 ms=1001"],
		["{file:a.txt}", "file@1 path=a.txt"], ["{file:a/b.txt}", "file@1 path=a/b.txt"], ["{file:}", "missing_argument at 1 <file>"],
		["{file:/a}", "bad_argument at 1"], ["{file:~a}", "bad_argument at 1"], ["{file:a~}", "file@1 path=a~"], ["{file:a//b}", "bad_argument at 1"],
		["{file:a/}", "bad_argument at 1"], ["{file:./a}", "bad_argument at 1"], ["{file:a/..}", "bad_argument at 1"], ["{file:../a}", "bad_argument at 1"],
		["{file:..a}", "file@1 path=..a"], ["{file:.a}", "file@1 path=.a"], ["{file:a/.b}", "file@1 path=a/.b"], ["{file:a\\b}", "bad_argument at 1"],
		["{file:c\:a}", "bad_argument at 1"], ["{file:a\,b}", "file@1 path=a,b"], ["{file:a`tb}", "bad_argument at 1"],
		["{file:a" . Chr(127) . "b}", "bad_argument at 1"], ["{file:a b}", "file@1 path=a b"], ["{file:a" . Chr(31) . "b}", "bad_argument at 1"],
		["{file:" . HsTplRepeat("a", 120) . "}", "file@1 path=" . HsTplRepeat("a", 120)], ["{file:" . HsTplRepeat("a", 121) . "}", "bad_argument at 1"],
		["{file:" . HsTplRepeat("é", 120) . "}", "file@1 path=" . HsTplRepeat("é", 120)], ["{file:a.txt|upper}", "file@1 path=a.txt |upper"]])
}
Test("template tags: how long to wait, and which file to read (template-tag-arguments)", _TTA_WaitsAndFiles)

_TTA_Keys() {
	_TTG_ReadAll([["{key:a}", "key@1 chord=:a*1"], ["{key:A}", "key@1 chord=:a*1"], ["{key:ctrl+a}", "key@1 chord=ctrl:a*1"],
		["{key:Control+A}", "key@1 chord=ctrl:a*1"], ["{key:ctrl+shift+alt+win+f5}", "key@1 chord=alt+ctrl+shift+super:f5*1"],
		["{key:cmd+mod+a}", "key@1 chord=cmd+mod:a*1"], ["{key:option+command+a}", "key@1 chord=alt+cmd:a*1"], ["{key:ctrl+ctrl+a}", "key@1 chord=ctrl:a*1"],
		["{key:return}", "key@1 chord=:enter*1"], ["{key:ESC}", "key@1 chord=:escape*1"], ["{key:pgup}", "key@1 chord=:page_up*1"],
		["{key:arrow_left}", "key@1 chord=:left*1"], ["{key:left*3}", "key@1 chord=:left*3"], ["{key:left*1}", "key@1 chord=:left*1"],
		["{key:left*50}", "key@1 chord=:left*50"], ["{key:left*51}", "bad_key at 1"], ["{key:left*0}", "bad_key at 1"], ["{key:left*}", "bad_key at 1 <left*>"],
		["{key:*3}", "bad_key at 1 <>"], ["{key:left*2*3}", "bad_key at 1 <left*2>"], ["{key:left*x}", "bad_key at 1 <left*x>"],
		["{key:hyper+a}", "bad_key at 1 <hyper>"], ["{key:ctrl+}", "bad_key at 1 <>"], ["{key:+a}", "bad_key at 1 <>"], ["{key:+}", "bad_key at 1 <>"],
		["{key:nope}", "bad_key at 1 <nope>"], ["{key:ctrl+nope*2}", "bad_key at 1 <nope>"], ["{key:a+ctrl}", "bad_key at 1 <ctrl>"],
		["{key:a b}", "bad_key at 1 <a b>"], ["{key:shift+Nope}", "bad_key at 1 <Nope>"], ["{key:é}", "bad_key at 1 <é>"]])
}
Test("template tags: a key, its modifiers and its count (template-tag-arguments)", _TTA_Keys)

_TTA_Dates() {
	_TTG_ReadAll([["{date}", "date@1"], ["{date:YYYY}", "date@1 date=(YYYY/)"], ["{date:D [de] MMMM}", "date@1 date=(D/< de >MMMM/)"],
		["{date:short}", "date@1 date=(style short)"], ["{date:medium}", "date@1 date=(style medium)"], ["{date:long}", "date@1 date=(style long)"],
		["{date:full}", "date@1 date=(style full)"], ["{date:SHORT}", "date@1 date=(<S>H/<ORT>)"], ["{time:short}", "time@1 date=(style short)"],
		["{time:medium}", "time@1 date=(style medium)"], ["{time:long}", "bad_argument at 1 <time>"], ["{time:full}", "bad_argument at 1 <time>"],
		["{time:HH:mm}", "time@1 date=(HH/<:>mm/)"], ["{datetime:full}", "datetime@1 date=(style full)"], ["{datetime:short}", "datetime@1 date=(style short)"],
		["{datetime:YYYY HH}", "datetime@1 date=(YYYY/< >HH/)"], ["{date:+7d}", "date@1 date=(7d )"], ["{date:-1m}", "date@1 date=(-1m )"],
		["{date:+7d,DD}", "date@1 date=(7d DD/)"], ["{date:+7d,short}", "date@1 date=(7d style short)"], ["{date:+7d,}", "date@1 date=(7d )"],
		["{time:+1h,full}", "bad_argument at 1 <time>"], ["{date:+1w+2d-3h}", "date@1 date=(1w 2d -3h )"], ["{date:+1y-2min+3s,D}", "date@1 date=(1y -2min 3s D/)"],
		["{date:+mon}", "date@1 date=(1wd1 )"], ["{date:-sun}", "date@1 date=(-1wd0 )"], ["{date:+sat+1d}", "date@1 date=(1wd6 1d )"],
		["{date:-fri,full}", "date@1 date=(-1wd5 style full)"], ["{date:+mon+tue}", "date@1 date=(1wd1 1wd2 )"], ["{date:+3x}", "bad_argument at 1"],
		["{date:+3}", "bad_argument at 1"], ["{date:+d}", "date@1 date=(<+d>)"], ["{date:+}", "date@1 date=(<+>)"], ["{date:-}", "date@1 date=(<->)"],
		["{date:+7dx}", "bad_argument at 1"], ["{date:+7d ,D}", "bad_argument at 1"], ["{date:+7dmon}", "bad_argument at 1"],
		["{date:+100000d}", "date@1 date=(100000d )"], ["{date:+100001d}", "bad_argument at 1"], ["{date:+099999d}", "date@1 date=(99999d )"],
		["{date:+0000001d}", "bad_argument at 1"], ["{date:+0d}", "date@1 date=(0d )"], ["{date:+mond}", "bad_argument at 1"],
		["{date:+Mon}", "date@1 date=(<+>M/<on>)"], ["{date:mon}", "date@1 date=(<mon>)"], ["{date:Dmon}", "date@1 date=(D/<mon>)"], ["{date:7d}", "date@1 date=(<7d>)"],
		["{date:D\,M}", "date@1 date=(D/<,>M/)"], ["{date:D,M}", "date@1 date=(D/<,>M/)"], ["{date:+7d,D,M}", "date@1 date=(7d D/<,>M/)"],
		["{date:+7d\,D}", "bad_argument at 1"], ["{time:HH\:mm}", "time@1 date=(HH/<:>mm/)"], ["{date:\{D\}}", "date@1 date=(<{>D/<}>)"],
		["{date:+1min}", "date@1 date=(1min )"], ["{date:+1m}", "date@1 date=(1m )"], ["{date:+1mi}", "bad_argument at 1"],
		["{date:+wed,ddd|upper}", "date@1 date=(1wd3 ddd/) |upper"], ["{date|upper}", "date@1 |upper"], ["{date:+7d|upper}", "date@1 date=(7d ) |upper"],
		["{date:+12d+13d}", "date@1 date=(12d 13d )"]])
}
Test("template tags: a date, its offsets and its style (template-tag-arguments)", _TTA_Dates)

_TTA_Categories() {
	_TTG_ReadAll([["{random:#a}", "draw random a random@1 category=a"], ["{palette:#a b}", "draw palette a b palette@1 category=a b"],
		["{palette:# a }", "draw palette a palette@1 category=a"], ["{palette:#}", "bad_argument at 1 <palette>"], ["{palette:# }", "bad_argument at 1 <palette>"],
		["{palette:a}", "bad_argument at 1 <palette>"], ["{palette:a#}", "bad_argument at 1 <palette>"],
		["{palette:#a\nb}", "draw palette a\nb palette@1 category=a\nb"], ["{palette:#a`nb}", "bad_argument at 1 <palette>"],
		["{palette:#a\,b}", "draw palette a,b palette@1 category=a,b"],
		["{palette:#" . HsTplRepeat("é", 80) . "}", "draw palette " . HsTplRepeat("é", 80) . " palette@1 category=éééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééé"],
		["{palette:#" . HsTplRepeat("é", 81) . "}", "bad_argument at 1 <palette>"], ["{random:#a|upper}", "not_whole_output at 1 <random>"],
		["{random:#a}{enter}", "not_whole_output at 1 <random>"], ["x{random:#a}", "not_whole_output at 2 <random>"],
		["{random:#a}{random:#b}", "not_whole_output at 1 <random>"], ["{random:#a}{palette:#b}x", "not_whole_output at 1 <random>"],
		["{if:random:#a}b{/if}", "not_whole_output at 1 <random>"], ["{if:clipboard}{random:#a}{/if}", "not_whole_output at 15 <random>"],
		["{repeat:2}{palette:#a}{/repeat}", "not_whole_output at 11 <palette>"]])
}
Test("template tags: a draw from a category is the whole text (template-tag-arguments)", _TTA_Categories)

; Past the largest whole number a duration stays a decimal number, never a wrong one.
_TTA_LongWaits() {
	for Row in [["4503599627370495ms", "Integer 4503599627370495"], ["9007199254740992ms", "Float 9007199254740992.0"], ["9007199254741s", "Float 9007199254741000.0"]]
		AssertExact(Row[2], Type(_HsTplDuration(Row[1], 1)) . " " . _HsTplDuration(Row[1], 1), Row[1])
}
Test("template tags: a wait no clock can hold is still a number (template-tag-arguments)", _TTA_LongWaits)
