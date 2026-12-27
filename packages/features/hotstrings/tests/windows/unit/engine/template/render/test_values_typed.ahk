; tests/unit/hotstrings/engine/template/render/test_values_typed.ahk

; ==============================================================================
; MODULE: Template Values As Typed
; DESCRIPTION:
; What a template types from the desktop's values, the clock, the draws and the
; counters, or why it types nothing. The answers are those of the engine the
; other systems share.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Typing =======
; =========================
; =========================

; An environment from « key, value » pairs: "clipboard:" is a value read, "clipboard:!"
; the reason it is missing, "#name" a counter, anything else a field of the environment.
_TRD_Env(Pairs) {
	Overrides := Map("os", "windows"), Values := Map(), Counters := Map()
	loop Pairs.Length // 2 {
		Key := Pairs[A_Index * 2 - 1], Value := Pairs[A_Index * 2]
		if (SubStr(Key, 1, 1) == "#")
			Counters[SubStr(Key, 2)] := Value
		else if (SubStr(Key, -1) == "!")
			Values[SubStr(Key, 1, -1)] := Map("reason", Value)
		else if InStr(Key, ":")
			Values[Key] := Map("value", Value)
		else
			Overrides[Key] := Key == "now" ? _TCA_Time(Value) : Value
	}
	Overrides["values"] := Values
	if Counters.Count
		Overrides["counters"] := Counters
	return _TTV_Env(Overrides)
}

; What was rendered as one line: « text=a | key=enter (counter value) », or « reason <name> ».
_TRD_Line(Result) {
	if !Result["ok"]
		return Result["reason"] . (Result.Has("name") ? " <" . Result["name"] . ">" : "")
	Text := ""
	for Index, Operation in Result["ops"] {
		Text .= Index > 1 ? " | " : ""
		Fields := ""
		for Name, Value in Operation
			Fields .= (Fields == "" ? "" : " ") . Name . "=" . ((Name == "beep" || Name == "line_break" || Name == "cursor") && Value == true ? "yes" : Value)
		Text .= Fields
	}
	for Commit in Result["commits"]
		Text .= " (" . Commit["counter"] . " " . Commit["value"] . ")"
	return Text
}

_TRD_Typed(Template, Pairs*) {
	Compiled := HsTplCompile(HsTplSharedRegistry(), Template, "windows")
	return Compiled["ok"] ? _TRD_Line(HsTplRender(HsTplSharedRegistry(), Compiled, _TRD_Env(Pairs))) : "malformed " . Compiled["reason"]
}

_TRD_TypedAll(Rows) {
	for Row in Rows {
		Template := Row.RemoveAt(1), Expected := Row.RemoveAt(1)
		AssertExact(Expected, _TRD_Typed(Template, Row*), "« " . Template . " »")
	}
}





; =========================
; =========================
; ======= 2/ Values =======
; =========================
; =========================

_TRD_Values() {
	_TRD_TypedAll([
		["{clipboard}/{selection}/{url}/{title}/{app}/{user}/{host}/{locale}/{lang}/{battery}/{os}", "text=c/Selected text/https://www.example.com:8080/path/page?q=1#top/Notes - Document/TextEdit/ada/ada-laptop/fr-FR/fr/87/windows", "clipboard:", "c"],
		["{clipboard_history:2} {pi:first_name} {file:signature.txt}", "text=older clip Ada Kind regards,`nAda"],
		["{timestamp} {uuid}", "text=1796115907 123e4567-e89b-42d3-a456-426614174000"], ["{pi:iban}", "provider_unavailable <pi>"],
		["{file:nope.txt}", "provider_unavailable <file>"], ["{clipboard_history:3}", "provider_unavailable <clipboard_history>"],
		["{clipboard}", "permission_missing <clipboard>", "clipboard:!", "permission_missing"],
		["{clipboard}", "no_browser_url <clipboard>", "clipboard:!", "no_browser_url"], ["{clipboard}", "secure_field <clipboard>", "clipboard:!", "secure_field"],
		["{clipboard}", "cancelled <clipboard>", "clipboard:!", "cancelled"], ["{clipboard}", "provider_unavailable <clipboard>", "clipboard:!", "not_supported"],
		["{clipboard}", "provider_unavailable <clipboard>", "clipboard:!", "not_found"],
		["{clipboard}", "provider_unavailable <clipboard>", "clipboard:!", "unavailable"], ["{domain}", "permission_missing <url>", "url:!", "permission_missing"],
		["{file:signature.txt}", "cancelled <file>", "file:signature.txt!", "cancelled"], ["", ""], ["abc", "text=abc"], ["{{a}}", "text={a}"],
		["a{space}b{type:c}{type:}d", "text=a bcd"], ["{enter}{tab}", "key=enter line_break=yes | key=tab"],
		["a{enter}b", "text=a | key=enter line_break=yes | text=b"], ["{enter}a{tab}", "key=enter line_break=yes | text=a | key=tab"],
		["{paste:x}{notify:y}{beep}{open:https://a.b}{workflow:w}", "paste=x | notify=y | beep=yes | open=https://a.b | workflow=w"],
		["a{paste:x}b", "text=a | paste=x | text=b"], ["{paste:}{notify:}", "paste= | notify="], ["{wait:5}a{sleep:2}", "wait=5 | text=a | wait=2000"],
		["{sleep:10}", "wait=10000"], ["{sleep:10}{wait:1}", "wait_too_long"], ["{sleep:6}{sleep:5}", "wait_too_long"], ["{repeat:3}a{/repeat}b", "text=aaab"],
		["{repeat:2}{enter}a{/repeat}", "key=enter line_break=yes | text=a | key=enter line_break=yes | text=a"],
		["{repeat:2}{repeat:2}a{/repeat}b{/repeat}", "text=aabaab"], ["a{cursor}b", "text=ab | after=b cursor=yes"], ["{cursor}", "after= cursor=yes"],
		["a{cursor}", "text=a | after= cursor=yes"], ["a{cursor}b{type:cd}{space}", "text=abcd  | after=bcd  cursor=yes"],
		["{cursor}é😀", "text=é😀 | after=é😀 cursor=yes"], ["{enter}a{cursor}b", "key=enter line_break=yes | text=ab | after=b cursor=yes"],
		["{if:clipboard}a{cursor}{/if}b", "text=ab | after=b cursor=yes"], ["{key:mod+v}", "key=ctrl+v"], ["{key:cmd+a}", "key=super+a"],
		["{key:super+shift+alt+ctrl+f2}", "key=ctrl+alt+shift+super+f2"], ["{key:ctrl+mod+a}", "key=ctrl+a"], ["{key:left*3}", "key=left | key=left | key=left"],
		["a{key:enter}", "text=a | key=enter"], ["{key:cmd+mod+option+a}", "key=alt+cmd+a", "os", "macos"],
		["{os}{key:mod+super+a}", "text=linux | key=ctrl+super+a", "os", "linux"]])
}
Test("template values: what each tag types or presses (template-values-typed)", _TRD_Values)

_TRD_Addresses() {
	_TRD_TypedAll([["{domain}", "text=www.example.com", "url:", "https://www.example.com:8080/path?q=1#top"], ["{domain}", "text=example.com", "url:", "example.com"],
		["{domain}", "text=example.com", "url:", "example.com/a"], ["{domain}", "text=example.com", "url:", "http://example.com?x"],
		["{domain}", "text=example.com", "url:", "http://example.com#x"], ["{domain}", "text=example.com", "url:", "ftp://me:pw@example.com:21/"],
		["{domain}", "text=example.com", "url:", "https://a@b@example.com"], ["{domain}", "text=abc", "url:", "chrome-extension://abc/def"],
		["{domain}", "text=about:blank", "url:", "about:blank"], ["{domain}", "text=[::1]", "url:", "http://[::1]:80/"],
		["{domain}", "text=example.com", "url:", "example.com:80"], ["{domain}", "text=e.f", "url:", "h2+x.y-z://e.f"], ["{domain}", "text=a:b", "url:", "x://a:b"],
		["{domain}", "text=1http:", "url:", "1http://a.b"], ["{domain}", "empty_value <domain>", "url:", "https://"],
		["{clipboard|open}", "open=https://a.b", "clipboard:", "https://a.b"], ["{clipboard|open}", "open=http://a", "clipboard:", "http://a"],
		["{clipboard|open}", "bad_url <clipboard>", "clipboard:", "ftp://a"], ["{clipboard|open}", "bad_url <clipboard>", "clipboard:", "a.b"],
		["{clipboard|open}", "bad_url <clipboard>", "clipboard:", "https://a b"], ["{clipboard|open}", "empty_value <clipboard>", "clipboard:", ""]])
}
Test("template values: the site of an address, and what is an address (template-values-typed)", _TRD_Addresses)

_TRD_Clock() {
	_TRD_TypedAll([["{date}|{time}|{datetime}", "text=2026-12-01|09:05|2026-12-01 09:05"],
		["{weekday} {day} {month} {year} {hour} {minute} {second} {week} {quarter} {day_of_year}", "text=Tuesday 01 12 2026 09 05 07 49 4 335"],
		["{date:short}|{date:medium}|{date:long}|{date:full}|{time:short}|{time:medium}|{datetime:short}|{datetime:full}", "text=2/5/26|Feb 5, 2026|February 5, 2026|Thursday, February 5, 2026|2:09 PM|2:09:07 PM|2/5/26 2:09 PM|Thursday, February 5, 2026 2:09 PM", "now", "20260205140907", "lang", "en"],
		["{date:short}|{date:long}|{time:short}|{time:medium}|{datetime:medium}", "text=05/02/2026|5 février 2026|14:09|14:09:07|5 févr. 2026 14:09", "now", "20260205140907", "lang", "fr"],
		["{weekday}", "text=jeudi", "now", "20260205140907", "lang", "fr"],
		["{date:+1d,}", "text=2026-02-06", "now", "20260205140907", "lang", "en"], ["{date:+1d}|{time:+1h}|{datetime:-1min}|{date:+1d,long}|{time:+1h,short}|{date:+1d,DD}", "text=2026-02-06|15:09|2026-02-05 14:08|February 6, 2026|3:09 PM|06", "now", "20260205140907", "lang", "en"]])
}
Test("template values: the clock, in the language of the driver (template-values-typed)", _TRD_Clock)

_TRD_Drawn() {
	_TRD_TypedAll([["{random:3-9}", "text=3"], ["{random}", "text=1"], ["{random:3-9}", "text=5", "random_offset", 2], ["{choose:a|b|c}", "text=a"],
		["{choose:a|b|c}", "text=c", "random_offset", 2], ["{random_choice:a,b}", "text=b", "random_offset", 1],
		["{random_choice:a,b}", "text=a", "random_offset", 2], ["{choose:|a}", ""], ["{short_id:4}", "text=9gpw"], ["{hex_id:6}", "text=7e5c3a"],
		["{password:8}", "text=2Q7&LTh9"], ["{password:9}", "text=27L+&QhT9"], ["{password}", "text=2iL&MThb+ExqQc-3U!79"],
		["{password}", "provider_unavailable <password>", "secure_step", 0], ["{hex_id}", "provider_unavailable <hex_id>", "secure_step", 0],
		["{counter:invoice}", "text=7 (invoice 7)"], ["{counter:invoice}-{counter:invoice}", "text=7-7 (invoice 7)"],
		["{counter:invoice|pad:4}", "text=0007 (invoice 7)"], ["{counter:a}{counter:b}{counter:a}", "text=151 (a 1) (b 5)", "#a", 1, "#b", 5],
		["{counter:nope}", "counter_unavailable <nope>"], ["a{counter:invoice}{clipboard|between:zz,}", "empty_value <clipboard>"], ["{lorem:1}", "text=Lorem."],
		["{lorem:2}", "text=Lorem ipsum."],
		["{lorem:34}", "text=Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua enim ad minim veniam quis nostrud exercitation ullamco laboris nisi aliquip ex ea commodo consequat."],
		["{lorem:35}", "text=Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua enim ad minim veniam quis nostrud exercitation ullamco laboris nisi aliquip ex ea commodo consequat lorem."],
		["{lorem:36}", "text=Lorem ipsum dolor sit amet consectetur adipiscing elit sed do eiusmod tempor incididunt ut labore et dolore magna aliqua enim ad minim veniam quis nostrud exercitation ullamco laboris nisi aliquip ex ea commodo consequat lorem ipsum."],
		["{calc:1+2}", "text=3"], ["{calc:1/0}", "calc_error <calc>"], ["{calc:1.5}", "text=1.5"], ["{calc:1.234|number:en}", "text=1.234"],
		["{calc:1.234|trim|number:en}", "ambiguous_number <calc>"], ["{calc:1234.5|number}", "text=1" . Chr(0x202F) . "234,5", "lang", "fr"],
		["{clipboard|number:en}", "ambiguous_number <clipboard>", "clipboard:", "1.234"], ["{set:a=b}{get:a}", "text=b"], ["{get:a}", "unset_variable <a>"],
		["{set:a=}x{get:a}y", "text=xy"], ["{set:a=1}{set:a=2}{get:a}", "text=2"], ["{if:clipboard}{set:a=1}{/if}{get:a}", "text=1"]])
}
Test("template values: draws, counters, calculations and kept texts (template-values-typed)", _TRD_Drawn)
