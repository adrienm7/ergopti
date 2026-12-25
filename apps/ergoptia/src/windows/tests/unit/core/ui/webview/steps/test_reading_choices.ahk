; tests/unit/core/ui/webview/steps/test_reading_choices.ahk

; ==============================================================================
; MODULE: Reading Choices
; DESCRIPTION:
; The reader's font and spacing read, saved and handed to every open page, over
; stand-ins of the settings and of the pages (reading_choices_body.ahk), and what
; a page's script answers. A line is the answer, then what was asked.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class ReadingChoicePiece {
	static Read := " S<Reading the windows' reading preferences…>"
	static Push := "window.ErgoptiA11yPrefs&&window.ErgoptiA11yPrefs.receiveHost("
	static Undeclared := "raised ValueError The features manifest declares no enum with its default first for script.other. |"
	static Done := " D<label: native script call completed (script_length=5).>"
	static Lost := " E<label: script operation failed (phase=native, script_length=5, error_type="
}

; The choices, from the file and from the menu.
_ReadingChoice_Choices() {
	P := ReadingChoicePiece
	return ["before the boot", "unread window.__ergopti_reading={}; plain",
		"defaults", "1 plain,normal window.__ergopti_reading={}; |" . P.Read . " OK<Reading preferences ready (font plain, spacing normal).>",
		"twice", "0 plain,normal window.__ergopti_reading={}; | E<The reading preferences were initialised twice; the second call is refused.>",
		"from the file", '1 dyslexic,wide window.__ergopti_reading={"font":"dyslexic","spacing":"wide"}; |' . P.Read . " OK<Reading preferences ready (font dyslexic, spacing wide).>",
		"unknown", "1 plain,normal window.__ergopti_reading={}; |" . P.Read . " E<config.toml script.reading_font is not one of its values; the windows keep the default (plain).> E<config.toml script.reading_spacing is not one of its values; the windows keep the default (normal).> OK<Reading preferences ready (font plain, spacing normal).>",
		"set", '1 dyslexic,normal window.__ergopti_reading={"font":"dyslexic"}; |' . P.Read . " OK<Reading preferences ready (font plain, spacing normal).> save(config.toml,1,script.reading_font=dyslexic,the windows' reading choice,0,0) I<script.reading_font set to dyslexic.> script(one," . P.Push . '{"font":"dyslexic"});) script(two,' . P.Push . '{"font":"dyslexic"});) I<The reading choices reached 2 open window(s).> menu',
		"set without save1", "0 plain,normal window.__ergopti_reading={}; | E<script.reading_font could not be saved; it is unchanged.>",
		"set without script1", '1 dyslexic,normal window.__ergopti_reading={"font":"dyslexic"}; | script(two,' . P.Push . '{"font":"dyslexic"});) I<The reading choices reached 2 open window(s).> menu',
		"set without script2", '1 dyslexic,normal window.__ergopti_reading={"font":"dyslexic"}; | I<The reading choices reached 2 open window(s).> menu',
		"set both", "1 dyslexic,wide window.__ergopti_reading={" . '"' . "font" . '"' . ":" . '"' . "dyslexic" . '"' . "," . '"' . "spacing" . '"' . ":" . '"' . "wide" . '"' . "}; | save(config.toml,1,script.reading_spacing=wide,the windows' reading choice,0,0) I<script.reading_spacing set to wide.> script(one," . P.Push . '{"font":"dyslexic","spacing":"wide"});) script(two,' . P.Push . '{"font":"dyslexic","spacing":"wide"});) I<The reading choices reached 2 open window(s).> own menu',
		"set unknown", "0 dyslexic,wide window.__ergopti_reading={" . '"' . "font" . '"' . ":" . '"' . "dyslexic" . '"' . "," . '"' . "spacing" . '"' . ":" . '"' . "wide" . '"' . "}; | E<script.reading_font has no value 'bold'; it is unchanged.>",
		"set a number", "0 dyslexic,wide window.__ergopti_reading={" . '"' . "font" . '"' . ":" . '"' . "dyslexic" . '"' . "," . '"' . "spacing" . '"' . ":" . '"' . "wide" . '"' . "}; | E<script.reading_font has no value '5'; it is unchanged.>",
		"a script refused", "1 plain,wide window.__ergopti_reading={" . '"' . "spacing" . '"' . ":" . '"' . "wide" . '"' . "}; | save(config.toml,1,script.reading_font=plain,the windows' reading choice,0,0) I<script.reading_font set to plain.> script(one," . P.Push . '{"spacing":"wide"});) E<ReadingPrefs push: script operation failed (phase=native, script_length=81, error_type=Error, code=0).> script(two,' . P.Push . '{"spacing":"wide"});) I<The reading choices reached 1 open window(s).> menu',
		"pages", "2 1 | script(one," . P.Push . '{"spacing":"wide"});) I<The reading choices reached 1 open window(s).>',
		"the same page twice", "1 |",
		"no page", "0 0 | I<The reading choices reached 0 open window(s).>",
		"a page closed since", "0 | I<The reading choices reached 0 open window(s).>",
		"set before the boot", "1 dyslexic,normal window.__ergopti_reading={" . '"' . "font" . '"' . ":" . '"' . "dyslexic" . '"' . "}; | save(config.toml,1,script.reading_font=dyslexic,the windows' reading choice,0,0) I<script.reading_font set to dyslexic.> I<The reading choices reached 0 open window(s).> menu",
		"declared absent", P.Undeclared,
		"declared default later", P.Undeclared,
		"declared empty", P.Undeclared,
		"declared without default", P.Undeclared,
		"declared without values", P.Undeclared]
}

; The script of a page.
_ReadingChoice_Scripts() {
	P := ReadingChoicePiece
	return ["script done", " | script(p,12345)" . P.Done,
		"script lost", " | script(p,12345)" . P.Lost . "OSError, code=5).>",
		"script heard", " | script(p,12345)" . P.Done . " heard<1> script(p,12345)" . P.Lost . "String, code=0).> heard<0>",
		"script with its result", " | script(p,12345)" . P.Done . " heard<1><4> script(p,12345)" . P.Done . " heard<1><> script(p,12345)" . P.Lost . "String, code=0).> heard<0><>",
		"a listener that raises", " | script(p,12345)" . P.Done . " E<label: script operation failed (phase=callback, script_length=5, error_type=IndexError, code=0).>",
		"script refused", "0 | script(p,12345)" . P.Lost . "Error, code=0).> heard<0><>",
		"no listener for a result", "raised TypeError A WebView script result needs a callback |",
		"a listener that is none", "raised TypeError WebView script outcome callback must be callable or integer zero |",
		"a listener that is 1", "raised TypeError WebView script outcome callback must be callable or integer zero |"]
}

_ReadingChoice_All() {
	Expected := _ReadingChoice_Choices()
	Expected.Push(_ReadingChoice_Scripts()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\reading_choices_body.ahk"))
}
Test("reading choices: one is saved, then shown in every page still open (reading-choices-steps)", _ReadingChoice_All)
