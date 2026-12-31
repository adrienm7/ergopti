; tests/unit/core/lifecycle/engine/steps/test_gates_and_receipts_steps.ahk

; ==============================================================================
; MODULE: Gates, Receipts And Releases
; DESCRIPTION:
; The masters projected onto the features, the receipt of a build and the later reading
; of its files, the time of a reload, and the keys given back before an exit
; (gates_and_receipts_body.ahk). A line is what is given, then the calls in their
; order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk
#Include %A_LineFile%\..\..\..\..\..\..\unit\core\fs\scratch_folder.ahk

; Texts several lines share.
class gatesPiece {
	static Manifest := "exists(S:\menu\_generated\menu_manifest.json) read(S:\menu\_generated\menu_manifest.json,UTF-8)"
	static Skipped := "count(master_gates.manifest_decode_skipped)"
	static Decode := "count(master_gates.manifest_decode)"
	static Invalid := "raised Error Master gate manifest contains an invalid sub-category entry."
	static Altered := "of this build was altered; the next launch installs it again (receipt voided: "
	static Shipped := "I<The 3 files of this build are the shipped ones.>"
	static SliceTime := "timing(ui.bundle_check_slice_ms)"
	static PauseTime := "timing(ui.bundle_check_pause_ms)"
	static Rows := "\nsub/a.txt\t3\t20240102030405\nb.exe\t5\t20240102030406"
	static Marker := "HOME\Tree\.bundle-verified"
	static Tick := "ERGOPTI_RELOAD_REQUESTED_TICK"
	static Malformed := "E<The reload launch time is malformed; the reload goes unmeasured.>"
	static Gates := "gate(Shortcuts) gate(Hotstrings) gate(Hotstrings)"
	static Unmeasured := "ms in the future; the reload goes unmeasured.>"
}

; The masters projected onto the features.
_gates_Gates() {
	P := gatesPiece
	return ["gates, layout, none closed", "{layout={bare=1 count=3 ergopti_alt_gr=1 ergopti_base=1 ergopti_variant=other flag=1}} {delay=5 keys={a=1}} | " . P.Manifest . " known(keys=Text:text) " . P.Decode . " parse(keys=Text:text) gate(Layout) emulated(given) selected " . P.Gates . " gate(TapHolds)",
		"gates, shortcuts, none closed", "{shortcuts={enabled=1 group={delay=4 enabled=1 flag=1} nested={deep={enabled=1 flag=1} enabled=1} option_word=chosen personal={none=0 one=1 text=1 two=2} word=chosen}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(TapHolds)",
		"gates, hotstrings, none closed", "{hotstrings={flag=1 more={one={enabled=1}} text={one={enabled=1} three=1 two={other=1}} word=chosen}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(Text) gate(TapHolds)",
		"gates, layout, layout closed", "{layout={bare=1 count=3 ergopti_alt_gr=1 ergopti_base=1 ergopti_variant=ergopti flag=0}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) entry(layout.bare) entry(layout.count) entry(layout.ergopti_alt_gr) entry(layout.ergopti_base) entry(layout.ergopti_variant) entry(layout.flag) emulated(given) selected " . P.Gates . " gate(TapHolds)",
		"gates, shortcuts, layout closed", "{shortcuts={enabled=1 group={delay=4 enabled=1 flag=1} nested={deep={enabled=1 flag=1} enabled=1} option_word=chosen personal={none=0 one=1 text=1 two=2} word=chosen}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(TapHolds)",
		"gates, hotstrings, layout closed", "{hotstrings={flag=1 more={one={enabled=1}} text={one={enabled=1} three=1 two={other=1}} word=chosen}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(Text) gate(TapHolds)",
		"gates, layout, shortcuts closed", "{layout={bare=1 count=3 ergopti_alt_gr=1 ergopti_base=1 ergopti_variant=other flag=1}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) selected " . P.Gates . " gate(TapHolds)",
		"gates, shortcuts, shortcuts closed", "{shortcuts={enabled=1 group={delay=4 enabled=0 flag=1} nested={deep={enabled=0 flag=1} enabled=0} option_word=chosen personal={none=0 one=0 text=1 two=2} word=usual}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) gate(Shortcuts) entry(shortcuts.enabled) entry(shortcuts.nested.enabled) entry(shortcuts.option_word) entry(shortcuts.personal.none) entry(shortcuts.personal.one) entry(shortcuts.personal.text) entry(shortcuts.personal.two) entry(shortcuts.word) gate(Hotstrings) gate(Hotstrings) gate(TapHolds)",
		"gates, hotstrings, shortcuts closed", "{hotstrings={flag=1 more={one={enabled=1}} text={one={enabled=1} three=1 two={other=1}} word=chosen}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(Text) gate(TapHolds)",
		"gates, layout, hotstrings closed", "{layout={bare=1 count=3 ergopti_alt_gr=1 ergopti_base=1 ergopti_variant=other flag=1}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) selected " . P.Gates . " gate(TapHolds)",
		"gates, shortcuts, hotstrings closed", "{shortcuts={enabled=1 group={delay=4 enabled=1 flag=1} nested={deep={enabled=1 flag=1} enabled=1} option_word=chosen personal={none=0 one=1 text=1 two=2} word=chosen}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(TapHolds)",
		"gates, hotstrings, hotstrings closed", "{hotstrings={flag=0 more={one={enabled=0}} text={one={enabled=0} three=1 two={other=1}} word=chosen}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) gate(Shortcuts) gate(Hotstrings) entry(hotstrings.flag) entry(hotstrings.text.three) entry(hotstrings.text.two.other) entry(hotstrings.word) gate(Hotstrings) gate(TapHolds)",
		"gates, layout, text closed", "{layout={bare=1 count=3 ergopti_alt_gr=1 ergopti_base=1 ergopti_variant=other flag=1}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) selected " . P.Gates . " gate(TapHolds)",
		"gates, shortcuts, text closed", "{shortcuts={enabled=1 group={delay=4 enabled=1 flag=1} nested={deep={enabled=1 flag=1} enabled=1} option_word=chosen personal={none=0 one=1 text=1 two=2} word=chosen}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(TapHolds)",
		"gates, hotstrings, text closed", "{hotstrings={flag=1 more={one={enabled=1}} text={one={enabled=0} three=1 two={other=1}} word=chosen}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(Text) gate(TapHolds)",
		"gates, layout, tap-holds closed", "{layout={bare=1 count=3 ergopti_alt_gr=1 ergopti_base=1 ergopti_variant=other flag=1}} {delay=5 keys={}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) selected " . P.Gates . " gate(TapHolds)",
		"gates, shortcuts, tap-holds closed", "{shortcuts={enabled=1 group={delay=4 enabled=1 flag=1} nested={deep={enabled=1 flag=1} enabled=1} option_word=chosen personal={none=0 one=1 text=1 two=2} word=chosen}} {delay=5 keys={}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(TapHolds)",
		"gates, hotstrings, tap-holds closed", "{hotstrings={flag=1 more={one={enabled=1}} text={one={enabled=1} three=1 two={other=1}} word=chosen}} {delay=5 keys={}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(Text) gate(TapHolds)",
		"gates, dynamic 0", "{hotstrings={dynamic={date={enabled=0} enabled=0 other={delay=1} plain=3}}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(TapHolds)",
		"gates, dynamic 1", "{hotstrings={dynamic={date={enabled=1} enabled=1 other={delay=1} plain=3}}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(TapHolds)",
		"gates, dynamic without switch", "{hotstrings={dynamic={date={enabled=1}}}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(TapHolds)",
		"gates, nothing", "{} {} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(TapHolds)",
		"gates, told", "{hotstrings={flag=1 more={one={enabled=1}} text={one={enabled=0} three=1 two={other=1}} word=chosen}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) " . P.Gates . " gate(Text) gate(TapHolds) said([MasterGates ApplyMasterGatesToFeatures done.])",
		"gates, told without exists1", "raised Error Master gate manifest is missing: S:\menu\_generated\menu_manifest.json |",
		"gates, told without read1", "raised Error Master gate manifest lacks hotstring_category_keys. | known(0) " . P.Decode . " parse(0)",
		"gates, told without emulated1", "{hotstrings={flag=1 more={one={enabled=1}} text={one={enabled=0} three=1 two={other=1}} word=chosen}} {delay=5 keys={a=1}} | features " . P.Gates . " gate(Text) gate(TapHolds) said([MasterGates ApplyMasterGatesToFeatures done.])",
		"gates, told without said1", "{hotstrings={flag=1 more={one={enabled=1}} text={one={enabled=0} three=1 two={other=1}} word=chosen}} {delay=5 keys={a=1}} |",
		"gates, told without exists1 raising", "raised Error no exists1 |",
		"gates, told without read1 raising", "raised Error Master gate manifest cannot be read: no read1 |",
		"gates, told without emulated1 raising", "raised Error no emulated1 |",
		"gates, told without said1 raising", "{hotstrings={flag=1 more={one={enabled=1}} text={one={enabled=0} three=1 two={other=1}} word=chosen}} {delay=5 keys={a=1}} |",
		"gates of no features", "raised Error ApplyMasterGatesToFeatures requires a Features Map target. |",
		"gates of no tap-hold", "raised Error ApplyMasterGatesToFeatures requires a TapHold Map target. |",
		"gates of no question", "raised Error ApplyMasterGatesToFeatures requires a category-gate callback. |",
		"node at the root", "{enabled=1 other=1} | entry(root.enabled) entry(root.other)",
		"node below, alone", "{enabled=0 flag=1} |",
		"node below, with others", "{enabled=0 flag=0 sub={}} | entry(root.node.enabled) entry(root.node.flag)",
		"node of a word elsewhere", "{word=chosen} | entry(short.word)"]
}

; A registry layout, and the layers without one.
_gates_Layouts() {
	P := gatesPiece
	return ["superseded by none", "0 {layout={direct_access_digits=1 ergopti_variant=other flag=1} shortcuts={direct_access_digits=1 ergopti_variant=other group={delay=4} kept=1 off=0}} | emulated(given)",
		"superseded", "5 {layout={direct_access_digits=1 ergopti_variant=ergopti flag=0} shortcuts={direct_access_digits=0 ergopti_variant=0 group={delay=0} kept=1 off=0}} | emulated(given) features",
		"superseded, usual variant", "0 {layout={ergopti_variant=ergopti}} | emulated(given) features",
		"superseded, no variant", "0 {layout={other=1}} | emulated(given) features",
		"superseded, given", "1 {layout={direct_access_digits=1 ergopti_variant=other flag=0} shortcuts={direct_access_digits=1 ergopti_variant=other group={delay=4} kept=1 off=0}} | emulated(given)",
		"superseded in the gates", "{layout={direct_access_digits=1 ergopti_variant=ergopti flag=0} shortcuts={direct_access_digits=0 ergopti_variant=0 group={delay=0} kept=1 off=0}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) features selected " . P.Gates . " gate(TapHolds)",
		"superseded entries", "10 | features",
		"reason of layout ergopti_variant", "why why | emulated(live) emulated(given)",
		"reason of layout flag", "- - |",
		"reason of shortcuts ergopti_variant", "why why | emulated(live) emulated(given)",
		"reason of shortcuts x", "- - |",
		"reason without layout", "- |",
		"layers with a layout", "0 {layout={bare=1 count=3 ergopti_alt_gr=1 ergopti_base=1 ergopti_variant=other flag=1}} | selected",
		"layers without layout", "2 {layout={bare=1 count=3 ergopti_alt_gr=0 ergopti_base=0 ergopti_variant=other flag=1}} | selected",
		"layers without layout, one off", "1 {layout={ergopti_alt_gr=0 ergopti_base=0}} | selected",
		"layers without layout nor layer", "0 {layout={}} | selected",
		"layers of nothing", "0 {} |",
		"layers of a word", "0 {layout=x} |",
		"layers in the gates", "{layout={bare=1 count=3 ergopti_alt_gr=0 ergopti_base=0 ergopti_variant=other flag=1}} {delay=5 keys={a=1}} | " . P.Manifest . " " . P.Skipped . " gate(Layout) emulated(given) selected " . P.Gates . " gate(TapHolds)"]
}

; The categories of the hotstrings, and what the person chose.
_gates_Categories() {
	P := gatesPiece
	return ["categories", "{Text=text} | " . P.Manifest . " " . P.Skipped,
		"categories without exists1", "raised Error Master gate manifest is missing: S:\menu\_generated\menu_manifest.json |",
		"categories without read1", "raised Error Master gate manifest lacks hotstring_category_keys. | known(0) " . P.Decode . " parse(0)",
		"categories without exists1 raising", "raised Error no exists1 |",
		"categories without read1 raising", "raised Error Master gate manifest cannot be read: no read1 |",
		"categories again", "{Text=text} | " . P.Manifest . " known(keys=Text:text) " . P.Decode . " parse(keys=Text:text)",
		"categories elsewhere", "{More=more} | exists(P:\m.json) read(P:\m.json,UTF-8) known(keys=More:more) " . P.Decode . " parse(keys=More:more)",
		"categories known", "{Known=known}{Known=known} | " . P.Manifest . " known(x) " . P.Skipped . " " . P.Manifest . " " . P.Skipped,
		"categories after a mark", "{Marked=marked} | " . P.Manifest . " known(keys=Marked:marked) " . P.Decode . " parse(keys=Marked:marked)",
		"categories of <>", "raised Error Master gate manifest is empty: S:\menu\_generated\menu_manifest.json | " . P.Manifest,
		"categories of <mark>", "raised Error Master gate manifest is empty: S:\menu\_generated\menu_manifest.json | " . P.Manifest,
		"categories of <[]>", "raised Error Master gate manifest lacks hotstring_category_keys. | " . P.Manifest . " known([]) " . P.Decode . " parse([])",
		"categories of <none>", "raised Error Master gate manifest lacks hotstring_category_keys. | " . P.Manifest . " known(none) " . P.Decode . " parse(none)",
		"categories of <other=A/b>", "raised Error Master gate manifest lacks hotstring_category_keys. | " . P.Manifest . " known(other=A:b) " . P.Decode . " parse(other=A:b)",
		"categories of <keys=>", "raised Error Master gate manifest has no hotstring category keys. | " . P.Manifest . " known(keys=) " . P.Decode . " parse(keys=)",
		"categories of <keys=list/x>", "raised Error Master gate manifest has invalid hotstring_category_keys. | " . P.Manifest . " known(keys=list:x) " . P.Decode . " parse(keys=list:x)",
		"categories of <keys=A/>", P.Invalid . " | " . P.Manifest . " known(keys=A:) " . P.Decode . " parse(keys=A:)",
		"categories of <keys=/a>", P.Invalid . " | " . P.Manifest . " known(keys=:a) " . P.Decode . " parse(keys=:a)",
		"categories of <keys=A/7>", P.Invalid . " | " . P.Manifest . " known(keys=A:7) " . P.Decode . " parse(keys=A:7)",
		"categories of <keys=8/a>", P.Invalid . " | " . P.Manifest . " known(keys=8:a) " . P.Decode . " parse(keys=8:a)",
		"categories, twice a list", "[] | known([]) " . P.Decode . " parse([]) known([]) " . P.Decode . " parse([])",
		"desired before", "{layout=1 other=2} {mine=1} |",
		"desired, refused", "raised Error ApplyMasterGatesToFeatures requires a category-gate callback. |",
		"desired still before", "{layout=1 other=2} {mine=1} |",
		"desired kept", "1{extra=3 layout={flag=0} shortcuts={flag=0}}{keys={}} | " . P.Manifest . " known(keys=Text:text) " . P.Decode . " parse(keys=Text:text) entry(layout.flag) emulated(given) selected entry(shortcuts.flag) said",
		"desired after", "{layout={flag=1} other=2 shortcuts={flag=1}} {keys={a=1}} |",
		"desired twice", "raised Error Master gate desired state is already initialized. |"]
}

; The receipt of a build.
_gates_Receipt1() {
	P := gatesPiece
	return ["tree", "build" . P.Rows . " | marker age(20240102030406,Seconds)",
		"tree without marker1", "0" . P.Rows . " | age(20240102030406,Seconds)",
		"tree without age1", "- |",
		"tree without marker1 raising", "raised Error no marker1 |",
		"tree without age1 raising", "raised Error no age1 |",
		"tree, latest first", "build\nb.exe\t5\t20240102030406\nsub/a.txt\t3\t20240102030405 | marker age(20240102030406,Seconds)",
		"tree aged 1", "- | marker age(20240102030406,Seconds)",
		"tree aged 2", "build" . P.Rows . " | marker age(20240102030406,Seconds)",
		"tree aged 3", "build" . P.Rows . " | marker age(20240102030406,Seconds)",
		"tree of nothing", "- | marker",
		"tree of another size", "- | marker",
		"tree without a file", "- | marker",
		"tree without a file, sized as told", "raised UnsetItemError Item has no value. at Map.Prototype.__Item.Get [c.exe] | marker",
		"holds", "1 | receipt(" . P.Marker . ") marker age(20240102030406,Seconds)",
		"holds without receipt1", "0 | marker age(20240102030406,Seconds)",
		"holds without marker1", "0 | age(20240102030406,Seconds)",
		"holds without age1", "0 |",
		"holds without receipt1 raising", "0 |",
		"holds without marker1 raising", "raised Error no marker1 |",
		"holds without age1 raising", "raised Error no age1 |",
		"holds another", "0 | receipt(" . P.Marker . ") marker age(20240102030406,Seconds)",
		"holds nothing of nothing", "0 | receipt(" . P.Marker . ") marker age(20240102030406,Seconds)",
		"written", "- | marker age(20240102030406,Seconds) write(" . P.Marker . ",build" . P.Rows . ")",
		"written without marker1", "- | age(20240102030406,Seconds) write(" . P.Marker . ",0" . P.Rows . ")",
		"written without age1", "- | debug<[bundle] No receipt was kept: the next launch verifies the files again.>",
		"written without write1", "- | debug<[bundle] No receipt was kept: the next launch verifies the files again.>",
		"written without marker1 raising", "raised Error no marker1 |",
		"written without age1 raising", "raised Error no age1 |",
		"written without write1 raising", "raised Error no write1 |",
		"trusted a.js", "1 |",
		"trusted a.HTML", "1 |",
		"trusted a.json", "1 |",
		"trusted a.toml", "1 |",
		"trusted a.txt", "1 |",
		"trusted a.md", "1 |",
		"trusted a.css", "1 |",
		"trusted a.keylayout", "1 |",
		"trusted a.woff2", "1 |",
		"trusted a.otf", "1 |",
		"trusted a.ttf", "1 |",
		"trusted a.bmp", "1 |",
		"trusted a.ico", "1 |",
		"trusted a.png", "1 |",
		"trusted x/license", "1 |",
		"trusted x/notice", "1 |",
		"trusted license", "1 | shipped(T:,license)",
		"trusted a.dll", "1 | shipped(T:,a.dll)",
		"trusted a.js.exe", "1 | shipped(T:,a.js.exe)",
		"trusted xjs", "1 | shipped(T:,xjs)",
		"runnables", "1 | shipped(T:,a.exe) shipped(T:,b.dll)",
		"runnables without shipped1", "0 |",
		"runnables without shipped2", "0 |",
		"runnables without shipped1 raising", "raised Error no shipped1 |",
		"runnables without shipped2 raising", "raised Error no shipped2 |",
		"admit on its receipt", "1 HOME\Tree 2 next 1 1 timed | receipt(" . P.Marker . ") marker age(20240102030406,Seconds) shipped(HOME\Tree,b.exe)",
		"admit on its receipt without receipt1", "1 - 0 timed | marker age(20240102030406,Seconds) verify(HOME\Tree,2) marker age(20240102030406,Seconds) write(" . P.Marker . ",build" . P.Rows . ")",
		"admit on its receipt without marker1", "1 - 0 timed | age(20240102030406,Seconds) verify(HOME\Tree,2) marker age(20240102030406,Seconds) write(" . P.Marker . ",build" . P.Rows . ")",
		"admit on its receipt without age1", "1 - 0 timed | verify(HOME\Tree,2) marker age(20240102030406,Seconds) write(" . P.Marker . ",build" . P.Rows . ")",
		"admit on its receipt without shipped1", "0 - - |",
		"admit on its receipt without receipt1 raising", "1 - 0 timed | verify(HOME\Tree,2) marker age(20240102030406,Seconds) write(" . P.Marker . ",build" . P.Rows . ")",
		"admit on its receipt without marker1 raising", "raised Error no marker1 |",
		"admit on its receipt without age1 raising", "raised Error no age1 |",
		"admit on its receipt without shipped1 raising", "raised Error no shipped1 |",
		"admit read in full", "1 - 0 timed | receipt(" . P.Marker . ") marker age(20240102030406,Seconds) verify(HOME\Tree,2) marker age(20240102030406,Seconds) write(" . P.Marker . ",build" . P.Rows . ")",
		"admit read in full without receipt1", "1 - 0 timed | marker age(20240102030406,Seconds) verify(HOME\Tree,2) marker age(20240102030406,Seconds) write(" . P.Marker . ",build" . P.Rows . ")",
		"admit read in full without marker1", "1 - 0 timed | age(20240102030406,Seconds) verify(HOME\Tree,2) marker age(20240102030406,Seconds) write(" . P.Marker . ",build" . P.Rows . ")",
		"admit read in full without age1", "1 - 0 timed | verify(HOME\Tree,2) marker age(20240102030406,Seconds) write(" . P.Marker . ",build" . P.Rows . ")",
		"admit read in full without verify1", "0 - - |",
		"admit read in full without marker2", "1 - 0 timed | age(20240102030406,Seconds) write(" . P.Marker . ",0" . P.Rows . ")",
		"admit read in full without age2", "1 - 0 timed | debug<[bundle] No receipt was kept: the next launch verifies the files again.>"]
}

; The receipt of a build.
_gates_Receipt2() {
	P := gatesPiece
	return ["admit read in full without write1", "1 - 0 timed | debug<[bundle] No receipt was kept: the next launch verifies the files again.>",
		"admit read in full without receipt1 raising", "1 - 0 timed | verify(HOME\Tree,2) marker age(20240102030406,Seconds) write(" . P.Marker . ",build" . P.Rows . ")",
		"admit read in full without marker1 raising", "raised Error no marker1 |",
		"admit read in full without age1 raising", "raised Error no age1 |",
		"admit read in full without verify1 raising", "raised Error no verify1 |",
		"admit read in full without marker2 raising", "raised Error no marker2 |",
		"admit read in full without age2 raising", "raised Error no age2 |",
		"admit read in full without write1 raising", "raised Error no write1 |"]
}

; The files read once the keys are served.
_gates_Later() {
	P := gatesPiece
	return ["arm, trusted", "- | I<The files of this build were accepted in 9 ms (on their receipt; 3 ms for the folders).> timing(ui.bundle_deferred_check_ms) arm(_Bundle_CheckSlice,50)",
		"arm, trusted without timing1", "- | arm(_Bundle_CheckSlice,0)",
		"arm, trusted without arm1", "- | W<The files of this build could not be checked after the boot; the next launch does it.>",
		"arm, trusted without timing1 raising", "raised Error no timing1 |",
		"arm, trusted without arm1 raising", "raised Error no arm1 |",
		"arm, read", "- | I<The files of this build were accepted in 9 ms (each one read; 3 ms for the folders).>",
		"arm, nothing", "- |",
		"slice", "- - | shipped(T:,a) " . P.SliceTime . " expired(tick,50) shipped(T:,b) " . P.SliceTime . " expired(tick,50) shipped(T:,c) " . P.SliceTime . " expired(tick,50) " . P.Shipped,
		"slice without shipped1", "- - | marker there(T:) marker delete(T:\.bundle-verified) E<The file 'a' " . P.Altered . "yes).>",
		"slice without timing1", "- - | expired(tick,0) shipped(T:,b) " . P.SliceTime . " expired(tick,50) shipped(T:,c) " . P.SliceTime . " expired(tick,50) " . P.Shipped,
		"slice without expired1", "- - | shipped(T:,b) " . P.SliceTime . " expired(tick,50) shipped(T:,c) " . P.SliceTime . " expired(tick,50) " . P.Shipped,
		"slice without shipped2", "- - | marker there(T:) marker delete(T:\.bundle-verified) E<The file 'b' " . P.Altered . "yes).>",
		"slice without timing2", "- - | expired(tick,0) shipped(T:,c) " . P.SliceTime . " expired(tick,50) " . P.Shipped,
		"slice without expired2", "- - | shipped(T:,c) " . P.SliceTime . " expired(tick,50) " . P.Shipped,
		"slice without shipped3", "- - | marker there(T:) marker delete(T:\.bundle-verified) E<The file 'c' " . P.Altered . "yes).>",
		"slice without timing3", "- - | expired(tick,0) " . P.Shipped,
		"slice without expired3", "- - | " . P.Shipped,
		"slice without shipped1 raising", "raised Error no shipped1 |",
		"slice without timing1 raising", "raised Error no timing1 |",
		"slice without expired1 raising", "raised Error no expired1 |",
		"slice without shipped2 raising", "raised Error no shipped2 |",
		"slice without timing2 raising", "raised Error no timing2 |",
		"slice without expired2 raising", "raised Error no expired2 |",
		"slice without shipped3 raising", "raised Error no shipped3 |",
		"slice without timing3 raising", "raised Error no timing3 |",
		"slice without expired3 raising", "raised Error no expired3 |",
		"slice stopped by the clock", "T: 3 next 3 - | shipped(T:,a) " . P.SliceTime . " expired(tick,50) shipped(T:,b) " . P.SliceTime . " expired(tick,50) " . P.PauseTime . " arm(_Bundle_CheckSlice,50)",
		"slice stopped by the clock without shipped1", "- - | marker there(T:) marker delete(T:\.bundle-verified) E<The file 'a' " . P.Altered . "yes).>",
		"slice stopped by the clock without timing1", "T: 3 next 3 - | expired(tick,0) shipped(T:,b) " . P.SliceTime . " expired(tick,50) " . P.PauseTime . " arm(_Bundle_CheckSlice,50)",
		"slice stopped by the clock without expired1", "T: 3 next 3 - | shipped(T:,b) " . P.SliceTime . " expired(tick,50) " . P.PauseTime . " arm(_Bundle_CheckSlice,50)",
		"slice stopped by the clock without shipped2", "- - | marker there(T:) marker delete(T:\.bundle-verified) E<The file 'b' " . P.Altered . "yes).>",
		"slice stopped by the clock without timing2", "T: 3 next 3 - | expired(tick,0) " . P.PauseTime . " arm(_Bundle_CheckSlice,50)",
		"slice stopped by the clock without expired2", "- - | shipped(T:,c) " . P.SliceTime . " expired(tick,50) " . P.Shipped,
		"slice stopped by the clock without timing3", "T: 3 next 3 - | arm(_Bundle_CheckSlice,0)",
		"slice stopped by the clock without arm1", "T: 3 next 3 - | W<The files of this build could not be checked after the boot; the next launch does it.>",
		"slice stopped by the clock without shipped1 raising", "raised Error no shipped1 |",
		"slice stopped by the clock without timing1 raising", "raised Error no timing1 |",
		"slice stopped by the clock without expired1 raising", "raised Error no expired1 |",
		"slice stopped by the clock without shipped2 raising", "raised Error no shipped2 |",
		"slice stopped by the clock without timing2 raising", "raised Error no timing2 |",
		"slice stopped by the clock without expired2 raising", "raised Error no expired2 |",
		"slice stopped by the clock without timing3 raising", "raised Error no timing3 |",
		"slice stopped by the clock without arm1 raising", "raised Error no arm1 |",
		"slice stopped at the end", "- - | shipped(T:,a) " . P.SliceTime . " expired(tick,50) shipped(T:,b) " . P.SliceTime . " expired(tick,50) shipped(T:,c) " . P.SliceTime . " expired(tick,50) " . P.Shipped,
		"slice of the last", "- - | shipped(T:,c) " . P.SliceTime . " expired(tick,50) " . P.Shipped,
		"slice past the last", "- - | " . P.Shipped,
		"slice of nothing", "- - |",
		"slice of an altered file", "- - | shipped(T:,a) " . P.SliceTime . " expired(tick,50) shipped(T:,b) marker there(T:) marker delete(T:\.bundle-verified) E<The file 'b' " . P.Altered . "yes).>",
		"slice of an altered file without shipped1", "- - | marker there(T:) marker delete(T:\.bundle-verified) E<The file 'a' " . P.Altered . "yes).>",
		"slice of an altered file without timing1", "- - | expired(tick,0) shipped(T:,b) marker there(T:) marker delete(T:\.bundle-verified) E<The file 'b' " . P.Altered . "yes).>",
		"slice of an altered file without expired1", "- - | shipped(T:,b) marker there(T:) marker delete(T:\.bundle-verified) E<The file 'b' " . P.Altered . "yes).>",
		"slice of an altered file without shipped2", "- - | marker there(T:) marker delete(T:\.bundle-verified) E<The file 'b' " . P.Altered . "yes).>",
		"slice of an altered file without marker there1", "- - | marker",
		"slice of an altered file without marker1", "- - |",
		"slice of an altered file without delete1", "- - | E<The file 'b' " . P.Altered . "no).>",
		"slice of an altered file without shipped1 raising", "raised Error no shipped1 |",
		"slice of an altered file without timing1 raising", "raised Error no timing1 |",
		"slice of an altered file without expired1 raising", "raised Error no expired1 |",
		"slice of an altered file without shipped2 raising", "raised Error no shipped2 |",
		"slice of an altered file without marker there1 raising", "raised Error no marker there1 |",
		"slice of an altered file without marker1 raising", "raised Error no marker1 |",
		"slice of an altered file without delete1 raising", "raised Error no delete1 |",
		"slice of another build", "- - | shipped(T:,a) " . P.SliceTime . " expired(tick,50) shipped(T:,b) marker there(T:) marker"]
}

; The time of a reload.
_gates_Reload() {
	P := gatesPiece
	return ["launch", "started | set(" . P.Tick . "=77) start set(" . P.Tick . "=)",
		"launch without set1", "started | start set(" . P.Tick . "=)",
		"launch without start1", "0 | set(" . P.Tick . "=)",
		"launch without set2", "started |",
		"launch without set1 raising", "started | E<The reload launch time could not be stamped (no set1): this reload goes unmeasured.> start set(" . P.Tick . "=)",
		"launch without start1 raising", "raised Error no start1 | set(" . P.Tick . "=)",
		"launch without set2 raising", "started | E<The reload launch time could not be cleared after the launch: no set2.>",
		"launch now", "started now |",
		"inherited", "12 | environment(" . P.Tick . ") set(" . P.Tick . "=)",
		"inherited without environment1", "0 | set(" . P.Tick . "=)",
		"inherited without set1", "12 |",
		"inherited without environment1 raising", "raised Error no environment1 |",
		"inherited without set1 raising", "raised Error no set1 |",
		"inherited nothing", "- | environment(" . P.Tick . ")",
		"verdict before", "-1 |",
		"served from <>", "- |",
		"complete from <>", "- - |",
		"served from <x>", "- |",
		"complete from <x>", "- - | " . P.Malformed,
		"served from <12x>", "- |",
		"complete from <12x>", "- - | " . P.Malformed,
		"served from <x12>", "- |",
		"complete from <x12>", "- - | " . P.Malformed,
		"served from <100>", "10 | I<Keys served again 0 ms after the reload's launch, 10 ms after the previous driver ended.>",
		"complete from <100>", "0 0 | I<Reload completed in 0 ms (reload request to boot complete).> timing(budgets.driver_reload_ms) budget(Lifecycle,reload,0,50)",
		"served from <101>", "10 | I<Keys served again -1 ms after the reload's launch, 10 ms after the previous driver ended.>",
		"complete from <101>", "- - | E<The reload launch time lies 1 " . P.Unmeasured,
		"served from <99>", "10 | I<Keys served again 1 ms after the reload's launch, 10 ms after the previous driver ended.>",
		"complete from <99>", "1 1 | I<Reload completed in 1 ms (reload request to boot complete).> timing(budgets.driver_reload_ms) budget(Lifecycle,reload,1,50)",
		"served from <0>", "10 | I<Keys served again 100 ms after the reload's launch, 10 ms after the previous driver ended.>",
		"complete from <0>", "100 100 | I<Reload completed in 100 ms (reload request to boot complete).> timing(budgets.driver_reload_ms) budget(Lifecycle,reload,100,50)",
		"served from <123456789012345678>", "10 | I<Keys served again -123456789012345578 ms after the reload's launch, 10 ms after the previous driver ended.>",
		"complete from <123456789012345678>", "- - | E<The reload launch time lies 123456789012345578 " . P.Unmeasured,
		"served from <1234567890123456789>", "- |",
		"complete from <1234567890123456789>", "- - | " . P.Malformed,
		"complete", "60 60 | I<Reload completed in 60 ms (reload request to boot complete).> timing(budgets.driver_reload_ms) budget(Lifecycle,reload,60,50)",
		"complete without timing1", "60 60 | budget(Lifecycle,reload,60,0)",
		"complete without budget1", "60 60 |",
		"complete without timing1 raising", "raised Error no timing1 |",
		"complete without budget1 raising", "raised Error no budget1 |"]
}

; The keys given back before an exit.
_gates_Keys() {
	return ["keys at first", "{last_wait=no let_through=0 released=0 took_suspend=0 waits=0} |",
		"keys through", "1 {last_wait=no let_through=1 released=0 took_suspend=0 waits=0} | hooks out",
		"keys through without hooks out1", "0 {last_wait=no let_through=1 released=0 took_suspend=0 waits=0} |",
		"keys through without hooks out1 raising", "raised Error no hooks out1 |",
		"keys through, last wait asked", "1 {last_wait=asked let_through=1 released=0 took_suspend=0 waits=0} | hooks out",
		"keys again, last wait asked", "- {last_wait=hooks out let_through=0 released=0 took_suspend=0 waits=0} |",
		"keys again after, last wait asked", "- {last_wait=hooks out let_through=1 released=0 took_suspend=0 waits=0} |",
		"keys through, last wait hooks out", "1 {last_wait=over let_through=0 released=0 took_suspend=0 waits=0} |",
		"keys again, last wait hooks out", "- {last_wait=hooks out let_through=0 released=0 took_suspend=0 waits=0} |",
		"keys again after, last wait hooks out", "- {last_wait=no let_through=0 released=0 took_suspend=0 waits=0} | hooks in",
		"keys through, last wait over", "1 {last_wait=over let_through=1 released=0 took_suspend=0 waits=0} | hooks out",
		"keys again, last wait over", "- {last_wait=over let_through=0 released=0 took_suspend=0 waits=0} |",
		"keys again after, last wait over", "- {last_wait=no let_through=0 released=0 took_suspend=0 waits=0} | hooks in",
		"keys out", "0100 | hooks out hooks in",
		"keys again of none", "- {last_wait=no let_through=0 released=0 took_suspend=0 waits=0} |",
		"keys again", "- {last_wait=no let_through=0 released=0 took_suspend=0 waits=0} | hooks in",
		"keys again without hooks in1", "- {last_wait=no let_through=0 released=0 took_suspend=0 waits=0} |",
		"keys again without hooks in1 raising", "raised Error no hooks in1 |",
		"keys first", "1110 {last_wait=asked let_through=0 released=0 took_suspend=0 waits=3} | queued queued queued",
		"keys first without queued1", "0111 {last_wait=asked let_through=0 released=0 took_suspend=0 waits=3} | queued queued queued",
		"keys first without queued2", "1011 {last_wait=asked let_through=0 released=0 took_suspend=0 waits=3} | queued queued",
		"keys first without queued3", "1101 {last_wait=asked let_through=0 released=0 took_suspend=0 waits=3} | queued",
		"keys first without queued1 raising", "raised Error no queued1 |",
		"keys first without queued2 raising", "raised Error no queued2 |",
		"keys first without queued3 raising", "raised Error no queued3 |",
		"interrupt after 49", "1 | idle timing(ui.reload_recent_input_ms)",
		"interrupt after 50", "0 | idle timing(ui.reload_recent_input_ms)",
		"interrupt after 51", "0 | idle timing(ui.reload_recent_input_ms)",
		"interrupt by the clock of Windows", "1 | timing(ui.reload_recent_input_ms)",
		"release", "11 {last_wait=no let_through=0 released=1 took_suspend=1 waits=0} | answered paused suspend(1) answered",
		"release without answered1", "11 {last_wait=no let_through=0 released=1 took_suspend=1 waits=0} | paused suspend(1) answered",
		"release without paused1", "11 {last_wait=no let_through=0 released=1 took_suspend=1 waits=0} | suspend(1) answered",
		"release without suspend1", "11 {last_wait=no let_through=0 released=1 took_suspend=1 waits=0} | answered",
		"release without answered2", "11 {last_wait=no let_through=0 released=1 took_suspend=1 waits=0} |",
		"release without answered1 raising", "raised Error no answered1 |",
		"release without paused1 raising", "raised Error no paused1 |",
		"release without suspend1 raising", "raised Error no suspend1 |",
		"release without answered2 raising", "raised Error no answered2 |",
		"release while paused", "00 {last_wait=no let_through=0 released=1 took_suspend=0 waits=0} | answered answered",
		"release twice", "0 {last_wait=no let_through=0 released=1 took_suspend=1 waits=0} |",
		"release of the driver", "01111-0 {last_wait=no let_through=0 released=1 took_suspend=1 waits=1} | answered suspend(1) answered hooks out queued hooks in"]
}

_gates_In(Folder) {
	Expected := _gates_Gates()
	Expected.Push(_gates_Layouts()*)
	Expected.Push(_gates_Categories()*)
	Expected.Push(_gates_Receipt1()*)
	Expected.Push(_gates_Receipt2()*)
	Expected.Push(_gates_Later()*)
	Expected.Push(_gates_Reload()*)
	Expected.Push(_gates_Keys()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\lifecycle\gates_and_receipts_body.ahk", '"' . Folder . '"'))
}
_gates_All() => CoreScratchFolder(_gates_In)
Test("gates and receipts: a master, a build, a reload and an exit each settle what they own, whatever is refused (gates-receipts)", _gates_All)
