; tests/unit/hotstrings/engine/template/functions/test_html_text.ahk

; ==============================================================================
; MODULE: Template Function Reading HTML
; DESCRIPTION:
; What stays of a page: tags, comments and scripts gone, blocks turned into line
; breaks and entities into characters.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Tags and comments =======
; ====================================
; ====================================

_TFH_Tags() {
	_TFS_All("strip_html", 0, [["<!-- x --> y --> z", "y --> z"], ["<!---->b", "b"], ["<!---> b --> c", "c"], ["<!-- a > b -->c", "c"], ["a<!-- x", "a"],
		['"<b>x', '"x'], ["a<b>", "a"], ["<b>a</b>", "a"], ["<b c='>'>d", "d"], ['<b c=">">d', "d"], ["<b c=" . Chr(34) . "'" . Chr(34) . ">d", "d"],
		["<b c='" . Chr(34) . "'>d", "d"], ['<b c="x">d', "d"], ["a<b", "a<b"], ['a <b c=">', 'a <b c=">'], ["a < b > c", "a < b > c"], ["<1>a", "<1>a"],
		["a<!doctype html>b", "ab"], ["a<?x?>b", "ab"], ["a<B>b</B>c", "abc"], ["x<é>", "x<é>"], ["ab", "ab"]])
	for Row in [["<>", 1, 2], ["<b>", 1, 3], ["a<b>c>", 2, 4], ["<b", 1, 0], ["<a '>'>", 1, 7], ["<a '>", 1, 0]]
		AssertExact(Row[3], _HsTplTagEnd(Row[1], Row[2]), "the end of the tag in « " . Row[1] . " »")
}
Test("template functions: tags and comments leave the text (template-html-text)", _TFH_Tags)





; ==============================
; ==============================
; ======= 2/ Line breaks =======
; ==============================
; ==============================

_TFH_Breaks() {
	_TFS_All("strip_html", 0, [["a<br>b", "a`nb"], ["a<BR/>b", "a`nb"], ["a<br><br>b", "a`n`nb"], ["a<br><br><br>b", "a`n`nb"], ["a <br> <br> b", "a`n`nb"],
		["<div>a</div><div>b</div>", "a`nb"], ["<p>a</p><p>b</p>", "a`n`nb"], ["a<p>b", "a`n`nb"], ["a<div>b", "a`nb"], ["a<div><p>b", "a`n`nb"], ["a<br><p>b", "a`n`nb"],
		["<h1>a</h1>b", "a`n`nb"], ["<h7>a</h7>b", "ab"], ["<td>a</td><td>b</td>", "a`tb"], ["<th>a</th><TH>b</TH>", "a`tb"], ["a<td>b", "ab"],
		["<ul><li>a</li><li>b</li></ul>", "a`nb"], ["a  b`n`tc", "a b c"], [" a ", "a"], ["a" . Chr(0x1) . "b" . Chr(0x2) . "c" . Chr(0x3) . "d", "abcd"],
		["a" . Chr(0xA0) . "b", "a" . Chr(0xA0) . "b"], ["a <b> b", "a b"]])
}
Test("template functions: blocks make line breaks (template-html-text)", _TFH_Breaks)





; =====================================
; =====================================
; ======= 3/ Scripts and styles =======
; =====================================
; =====================================

_TFH_Hidden() {
	_TFS_All("strip_html", 0, [["<script>a</script>b", "b"], ["a<script>b", "a"], ["a<script src=x>b</script>c", "ac"], ["a<SCRIPT>b</Script >c", "ac"],
		["a<script/>b</script>c", "ac"], ["<script>a</scripty>b</script>c", "c"], ["<style>a</style>b", "b"], ["<head>a</head>b", "b"], ["<head`n>a</head`n>b", "b"],
		["<header>a</header>b", "a`nb"], ["<scripts>a", "a"], ["my script here", "my script here"], ["the head of it", "the head of it"], ["a <style> b", "a"],
		["a<script>b</script>c<script>d</script>e", "ace"], ["xx</script>y", "xxy"], ["<script>a</script>", ""], ["a script/b", "a script/b"]])
}
Test("template functions: scripts, styles and heads are dropped whole (template-html-text)", _TFH_Hidden)





; ===========================
; ===========================
; ======= 4/ Entities =======
; ===========================
; ===========================

_TFH_Entities() {
	_TFS_All("strip_html", 0, [["&amp;", "&"], ["a&amp;b&lt;c", "a&b<c"], ["&foo;b", "&foo;b"], ["&foo", "&foo"], ["&", "&"], ["&;", "&;"], ["&#;", "&#;"],
		["&#x;", "&#x;"], ["&#233;", "é"], ["&#xE9;", "é"], ["&#Xe9;", "é"], ["&#xg;", "&#xg;"], ["&#12a;", "&#12a;"], ["&#0;b", "&#0;b"], ["a&#x0;b", "a&#x0;b"],
		["&#1;", Chr(0x1)], ["&#2;", Chr(0x2)], ["&#9999999;", "&#9999999;"], ["&#160;a", "a"], ["a&#160;b", "a b"], ["a&#xA0;b", "a b"], ["a&#161;b", "a¡b"],
		["&nbsp;a", "a"], ["a&nbsp;b", "a b"], ["&#xD7FF;", Chr(0xD7FF)], ["&#xD800;", "&#xD800;"], ["&#xDBFF;", "&#xDBFF;"], ["&#xDFFF;", "&#xDFFF;"],
		["&#xE000;", Chr(0xE000)], ["&#x10FFFF;", Chr(0x10FFFF)], ["&#x110000;", "&#x110000;"], ["&#1114111;", Chr(0x10FFFF)], ["&#1114112;", "&#1114112;"],
		["&#x00E9;", "é"], ["&#0000233;", "é"], ["&#00000233;", "&#00000233;"], ["&#x0000E9;", "é"], ["&#x00000E9;", "&#x00000E9;"], ["&#128512;", "😀"],
		["&amp;lt;", "&lt;"], ["&AMP;", "&AMP;"], ["&eacute;&Eacute;", "éÉ"], ["&lt;b&gt;", "<b>"], ["&&amp;", "&&"], ["a &amp; b", "a & b"]])
}
Test("template functions: entities become characters (template-html-text)", _TFH_Entities)
