; tests/unit/core/text/toml/steps/test_hotstring_files_steps.ahk

; ==============================================================================
; MODULE: Hotstring Files
; DESCRIPTION:
; The entries of the hotstring files read, counted and registered, over stand-ins
; of the files and of the engine that registers them (hotstring_files_body.ahk).
; A line is the answer and what stays read, then what was asked and logged.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class HotstringFilesPiece {
	static Read := " +toml.file_read read(V:\shared\cat.toml,UTF-8)"
	static Loading := " S<Loading extension TOML '*V:\shared\cat.toml'…>"
	static Counted := "counts {V:\shared\cat.toml={_meta=0,_meta.sections.one=0,off=1,one=7,two=1}}"
	static Skipped := ": an entry is skipped, its action fields are refused ("
	static Template := ": a template entry is skipped (brace at 4, -); it is never typed with its braces.>"
	static Ended := " unreadable 0 owners 0 |"
	static Locked := "': " . OSError(32).Message . ". Treated as empty for this call; not cached so a later read retries, and flagged unreadable so writers refuse to rebuild from it.>"
	static Blank := "{Color='',Delay='',Priority='',Sections={"
	static Half := ",TimeActivationSeconds=0.5})"
	static None := ",TimeActivationSeconds=0})"
	static Own := ",TimeActivationSeconds=0.75})"
	static Label := "{Category='label',FinalResult="
}

; What a line of a file is taken for.
_HotstringFiles_Entries() {
	return ["line of a comment after", "k|o|||||| |",
		"line of a dotted key", "none |",
		"line of a flag as text", "none |",
		"line of a flag in an alternative", "k||||||| |",
		"line of a flag in the output", "k|is_word = true, priority = 9|||||| |",
		"line of a long language", "none |",
		"line of a loose line", "k|o||true|||| |",
		"line of a priority in letters", "k|o|||||| |",
		"line of a quoted trigger", 'a \" b|x \" y|||||| |',
		"line of a space before", "none |",
		"line of a tight line", "k|o|true|||||3 |",
		"line of a trailing comma", "none |",
		"line of a workflow", "k||true||||| |",
		"line of an action", "k||||||| |",
		"line of an erased trigger", "k||||||| |",
		"line of an unknown member", "none |",
		"line of capitals", "K-_9|o|TRUE||||| |",
		"line of every member", "k|o|true|false|true|false|true|12 |",
		"line of no alternative", "k|o|||||| |",
		"line of no conflict", "k|o|||||| |",
		"line of no output", "none |",
		"line of nothing", "none |",
		"line of one language", "k|o|||||| |",
		"line of the output last", "k|o|false|||||7 |",
		"hints of a comment", "'' template 0 off 0 priority 4 |",
		"hints of a list alone", "'' template 0 off 0 priority 'usual' |",
		"hints of a list never closed", "'' template 1 off 1 priority 'usual' |",
		"hints of a negative one", "'' template 0 off 0 priority 'usual' |",
		"hints of a pick", "'' template 1 off 0 priority 'usual' |",
		"hints of a table alone", "'' template 1 off 1 priority 'usual' |",
		"hints of a tight line", "'de' template 1 off 1 priority 3 |",
		"hints of a tight line, off", "'fr' template 0 off 0 priority 'usual' |",
		"hints of all", "'en,de' template 1 off 1 priority 12 |",
		"hints of alternatives", "'' template 1 off 0 priority 'usual' |",
		"hints of another member", "'' template 0 off 0 priority 8 |",
		"hints of as text", "'' template 1 off 1 priority 'usual' |",
		"hints of capitals", "'' template 1 off 1 priority 4 |",
		"hints of in the output", "'' template 0 off 0 priority 'usual' |",
		"hints of no assignment", "'' template 1 off 1 priority 'usual' |",
		"hints of no table", "'' template 1 off 1 priority 'usual' |",
		"hints of not a template", "'' template 0 off 0 priority 'usual' |",
		"hints of one language as text", "'' template 0 off 0 priority 'usual' | E<Hotstring entry ignores unknown conflicts languages: de.>",
		"hints of unknown languages", "'de' template 0 off 0 priority 'usual' | E<Hotstring entry ignores unknown conflicts languages: xx, Integer, yy.>",
		"hints of unreadable", "'' template 1 off 1 priority 'usual' |"]
}

; What an entry line gives its options.
_HotstringFiles_Applied() {
	P := HotstringFilesPiece
	return ["applied a pick alone", "1 {FinalResult=1,OnlyText=1,Template={compiled='o'}} | template('o',0,0,{pick='x'})",
		"applied, refused, a pick alone", "0 {FinalResult=0} | template('o',0,0,{pick='x'}) W<Section [cat.sec]" . P.Template,
		"applied a refused action", "0 {FinalResult=0} | W<Section [cat.sec]" . P.Skipped . "unknown_action).>",
		"applied, refused, a refused action", "0 {FinalResult=0} | W<Section [cat.sec]" . P.Skipped . "unknown_action).>",
		"applied a template", "1 {FinalResult=1,OnlyText=1,Template={compiled='{x'}} | template('{x',1,0,{})",
		"applied, refused, a template", "0 {FinalResult=0} | template('{x',1,0,{}) W<Section [cat.sec]: a template entry is skipped (brace at 4, x); it is never typed with its braces.>",
		"applied a template and more", "1 {FinalResult=1,OnlyText=1,Template={compiled='o'}} | template('o',1,0,{})",
		"applied, refused, a template and more", "0 {FinalResult=0} | template('o',1,0,{}) W<Section [cat.sec]" . P.Template,
		"applied a template as text", "1 {FinalResult=1,OnlyText=1,Template={compiled='o'}} | template('o','',0,{})",
		"applied, refused, a template as text", "0 {FinalResult=0} | template('o','',0,{}) W<Section [cat.sec]" . P.Template,
		"applied a template with an action", "1 {FinalResult=1,OnlyText=1,Template={compiled='o'}} | template('o',1,1,{})",
		"applied, refused, a template with an action", "0 {FinalResult=0} | template('o',1,1,{}) W<Section [cat.sec]" . P.Template,
		"applied a template without assignment", "1 {FinalResult=1,OnlyText=1,Template={compiled=''}} | template('','',0,0)",
		"applied, refused, a template without assignment", "0 {FinalResult=0} | template('','',0,0) W<Section [cat.sec]" . P.Template,
		"applied a text", "1 {FinalResult=0} |",
		"applied, refused, a text", "1 {FinalResult=0} |",
		"applied a tight action", "1 {Action={action='run'},FinalResult=1} |",
		"applied, refused, a tight action", "1 {Action={action='run'},FinalResult=1} |",
		"applied a tight template", "1 {FinalResult=1,OnlyText=1,Template={compiled='o'}} | template('o',1,0,{})",
		"applied, refused, a tight template", "0 {FinalResult=0} | template('o',1,0,{}) W<Section [cat.sec]" . P.Template,
		"applied a workflow", "1 {Action={action='a',erase_trigger='json no',workflow='w'},FinalResult=1} |",
		"applied, refused, a workflow", "1 {Action={action='a',erase_trigger='json no',workflow='w'},FinalResult=1} |",
		"applied a wrong erase", "1 {Action={action='a',erase_trigger=2},FinalResult=1} |",
		"applied, refused, a wrong erase", "1 {Action={action='a',erase_trigger=2},FinalResult=1} |",
		"applied an action", "1 {Action={action='run',erase_trigger='json yes'},FinalResult=1} |",
		"applied, refused, an action", "1 {Action={action='run',erase_trigger='json yes'},FinalResult=1} |",
		"applied an action without assignment", "0 {FinalResult=0} | W<Section [cat.sec]" . P.Skipped . "A hotstring entry line has no assignment.).>",
		"applied, refused, an action without assignment", "0 {FinalResult=0} | W<Section [cat.sec]" . P.Skipped . "A hotstring entry line has no assignment.).>",
		"applied an erase with a text", "1 {FinalResult=0} |",
		"applied, refused, an erase with a text", "1 {FinalResult=0} |",
		"applied an unreadable action", "0 {FinalResult=0} | W<Section [cat.sec]" . P.Skipped . "Empty TOML inline table member).>",
		"applied, refused, an unreadable action", "0 {FinalResult=0} | W<Section [cat.sec]" . P.Skipped . "Empty TOML inline table member).>",
		"applied an unreadable template", "1 {FinalResult=1,OnlyText=1,Template={compiled=''}} | template('','',0,0)",
		"applied, refused, an unreadable template", "0 {FinalResult=0} | template('','',0,0) W<Section [cat.sec]" . P.Template,
		"applied erase as 0", "1 {Action={action='a',erase_trigger='json no'},FinalResult=1} |",
		"applied, refused, erase as 0", "1 {Action={action='a',erase_trigger='json no'},FinalResult=1} |",
		"applied erase as 1", "1 {Action={action='a',erase_trigger='json yes'},FinalResult=1} |",
		"applied, refused, erase as 1", "1 {Action={action='a',erase_trigger='json yes'},FinalResult=1} |",
		"applied no action table", "0 {FinalResult=0} | W<Section [cat.sec]" . P.Skipped . "A hotstring entry is not an inline table.).>",
		"applied, refused, no action table", "0 {FinalResult=0} | W<Section [cat.sec]" . P.Skipped . "A hotstring entry is not an inline table.).>",
		"applied nothing to do", "0 {FinalResult=0} | W<Section [cat.sec]" . P.Skipped . "no_output).>",
		"applied, refused, nothing to do", "0 {FinalResult=0} | W<Section [cat.sec]" . P.Skipped . "no_output).>",
		"applied several results", "1 {FinalResult=1,OnlyText=1,Template={compiled=''}} | template('',1,1,{alternatives=['a','b'],pick='x'})",
		"applied, refused, several results", "0 {FinalResult=0} | template('',1,1,{alternatives=['a','b'],pick='x'}) W<Section [cat.sec]" . P.Template]
}

; One section of a file, one category, one whole file.
_HotstringFiles_Sections() {
	P := HotstringFilesPiece
	return ["section", "'' raw 1 counts {}" . P.Ended . " resolve(Cat,One) cache T<Loading section [Cat.One]…>" . P.Read . " add(0,*,'a✦','✦b',{Category='Cat',FinalResult=1,IsPrivate=1,Priority=31,Section='One',SourceTrigger='a★'" . P.Half . " add(1,?,'plain','p',{Category='Cat',FinalResult=0,IsPrivate=1,Priority=12,Section='One',SourceTrigger='plain'" . P.Half . " add(0,C,'strict','s',{Category='Cat',ConflictMask=5,FinalResult=0,IsPrivate=1,Priority=31,Section='One',SourceTrigger='strict'" . P.Half . " add(0,?,'act','',{Action={action='run'},Category='Cat',FinalResult=1,IsPrivate=1,Priority=31,Section='One',SourceTrigger='act'" . P.Half . " W<Section [Cat.One]" . P.Skipped . "unknown_action).> add(0,,'quoted" . '"' . "','u',{Category='Cat',FinalResult=1,IsPrivate=1,Priority=31,Section='One',SourceTrigger='quoted" . '"' . "'" . P.Half . " add(0,?,'again','3',{Category='Cat',FinalResult=0,IsPrivate=1,Priority=31,Section='One',SourceTrigger='again'" . P.Half . " D<Section [Cat.One]: 6 entry(ies) loaded.>",
		"section of the menu", "'' raw 1 counts {}" . P.Ended . " resolve(cat,two) cache T<Loading section [cat.two]…>" . P.Read . " add(0,?,'z','2',{Category='cat',FinalResult=0,Priority=31,Section='two',SourceTrigger='z'" . P.Half . " D<Section [cat.two]: 1 entry(ies) loaded.>",
		"section with a delay of its own", "'' raw 1 counts {}" . P.Ended . " resolve(cat,two) cache T<Loading section [cat.two]…>" . P.Read . " add(0,?,'z','2',{Category='cat',FinalResult=0,Priority=10,Section='two',SourceTrigger='z',TimeActivationSeconds=3}) D<Section [cat.two]: 1 entry(ies) loaded.>",
		"section unresolved", "'' raw 1 counts {}" . P.Ended . " resolve(cat,two) cache T<Loading section [cat.two]…>" . P.Read . " add(0,?,'z','2',{Category='cat',FinalResult=0,Priority=10,Section='two',SourceTrigger='z'" . P.None . " D<Section [cat.two]: 1 entry(ies) loaded.>",
		"section without a delay", "'' raw 1 counts {}" . P.Ended . " resolve(cat,two) cache T<Loading section [cat.two]…>" . P.Read . " add(0,?,'z','2',{Category='cat',FinalResult=0,Priority=10,Section='two',SourceTrigger='z'" . P.None . " D<Section [cat.two]: 1 entry(ies) loaded.>",
		"section absent", "'' raw 1 counts {}" . P.Ended . " resolve(cat,none) cache T<Loading section [cat.none]…>" . P.Read . " D<Section [cat.none]: 0 entry(ies) loaded.>",
		"section without a file", "'' raw 0 counts {}" . P.Ended . " resolve(missing,one) cache W<Section [*missing.one]: file *V:\shared\missing.toml not found.>",
		"section of the user", "'' raw 1 counts {}" . P.Ended . " resolve(Personal,two) cache T<Loading section [*Personal.two]…> +toml.file_read read(C:\own.toml,UTF-8) add(0,?,'z','2',{Category='Personal',FinalResult=0,Priority=31,Section='two'" . P.Half . " D<Section [*Personal.two]: 1 entry(ies) loaded.>",
		"section bound", "'' raw 1 counts {}" . P.Ended . " resolve(cat,one) cache T<Loading section [cat.one]…> +toml.file_read read(C:\bound.toml,UTF-8) add(0,,'b3','3',{Category='cat',FinalResult=1,Priority=31,Section='one',SourceTrigger='b3'" . P.Half . " add(0,?,'#b','4',{Category='cat',FinalResult=0,Priority=31,Section='one',SourceTrigger='#b'" . P.Half . " add(0,,'#c','5',{Category='cat',FinalResult=1,Priority=31,Section='one',SourceTrigger='#c'" . P.Half . " add(0,?,'#d','6',{Category='cat',FinalResult=0,Priority=31,Section='one',SourceTrigger='#d'" . P.Half . " D<Section [cat.one]: 4 entry(ies) loaded.>",
		"section with a word never corrected", "'' raw 1 counts {}" . P.Ended . " resolve(cat,One) cache T<Loading section [cat.One]…>" . P.Read . " add(0,*,'a✦','✦b',{Category='cat',FinalResult=1,Priority=31,Section='One',SourceTrigger='a★'" . P.Half . " add(0,C,'strict','s',{Category='cat',ConflictMask=5,FinalResult=0,Priority=31,Section='One',SourceTrigger='strict'" . P.Half . " add(0,?,'act','',{Action={action='run'},Category='cat',FinalResult=1,Priority=31,Section='One',SourceTrigger='act'" . P.Half . " W<Section [cat.One]" . P.Skipped . "unknown_action).> add(0,,'quoted" . '"' . "','u',{Category='cat',FinalResult=1,Priority=31,Section='One',SourceTrigger='quoted" . '"' . "'" . P.Half . " add(0,?,'again','3',{Category='cat',FinalResult=0,Priority=31,Section='One',SourceTrigger='again'" . P.Half . " D<Section [cat.One]: 5 entry(ies) loaded.>",
		"section cached", "'' raw 0 counts {}" . P.Ended . " resolve(Cat,One) cache T<Using generated loader for [Cat.One].> generated({Enabled=1,TimeActivationSeconds=0.5},{x=1},31) D<Generated section [Cat.One] loaded.>",
		"rows cached", "'['r1','r2']' raw 0 counts {}" . P.Ended . " resolve(Cat,One) cache rows(cat.one,['r1','r2'],{Enabled=1,TimeActivationSeconds=0.5},{x=1},31)",
		"rows cached alone", "'['r1','r2']' raw 0 counts {}" . P.Ended . " resolve(Cat,One) cache rows(cat.one,['r1','r2'],{Enabled=1,TimeActivationSeconds=0.5},{},31)",
		"rows not cached", "0 raw 0 counts {}" . P.Ended . " resolve(cat,two) cache",
		"rows bound", "0 raw 0 counts {}" . P.Ended . " resolve(cat,one) cache",
		"rows of the user", "0 raw 0 counts {}" . P.Ended . " resolve(personal,one) cache",
		"rows lost", "0 raw 0 counts {}" . P.Ended . " resolve(cat,one) cache",
		"corrections refused", "raised Error Common autocorrection cannot register before override migration is acknowledged. |",
		"corrections off", "'' raw 0 counts {}" . P.Ended . " resolve(autocorrection,one) cache W<Section [*autocorrection.one]: file *V:\shared\autocorrection.toml not found.>",
		"corrections unsaid", "'' raw 0 counts {}" . P.Ended . " resolve(autocorrection,one) cache W<Section [*autocorrection.one]: file *V:\shared\autocorrection.toml not found.>",
		"corrections refused from the menu", "raised Error Common autocorrection cannot register before override migration is acknowledged. |",
		"corrections unsaid by the menu", "'' raw 0 counts {}" . P.Ended . " resolve(autocorrection,one) cache W<Section [*autocorrection.one]: file *V:\shared\autocorrection.toml not found.>",
		"category refused", "raised Error Common autocorrection cannot register before override migration is acknowledged. |",
		"category without an order", "raised Error Hotstring source order is unavailable. | cache resolve(cat,one) resolve(cat,one.more) resolve(cat,two)",
		"category", "'' raw 0 counts {}" . P.Ended . " cache resolve(Cat,one) resolve(Cat,one.more) resolve(Cat,two) rows(cat.two,['r5'],{Enabled=1,TimeActivationSeconds=2},{x=1},22) rows(cat.one,['r1'],{Enabled=1,TimeActivationSeconds=0.5},{x=1},31) rows(cat.one,['r2'],{Enabled=1,TimeActivationSeconds=0.5},{x=1},31) rows(cat.one.more,['r4'],{Enabled=1,TimeActivationSeconds=4},{x=1},44)",
		"category alone", "'' raw 0 counts {}" . P.Ended . " cache resolve(Cat,one) resolve(Cat,one.more) resolve(Cat,two) rows(cat.two,['r5'],{Enabled=1,TimeActivationSeconds=2},{},22) rows(cat.one,['r1'],{Enabled=1,TimeActivationSeconds=0.5},{},31) rows(cat.one,['r2'],{Enabled=1,TimeActivationSeconds=0.5},{},31) rows(cat.one.more,['r4'],{Enabled=1,TimeActivationSeconds=4},{},44)",
		"category with bound sections", "'' raw 1 counts {}" . P.Ended . " resolve(cat,one) cache T<Using generated loader for [cat.one].> generated({Enabled=1,TimeActivationSeconds=0.5},{},31) D<Generated section [cat.one] loaded.> resolve(cat,one.more) cache T<Loading section [cat.one.more]…>" . P.Read . " D<Section [cat.one.more]: 0 entry(ies) loaded.> resolve(cat,two) cache T<Loading section [cat.two]…> +toml.file_cache_hit! add(0,?,'z','2',{Category='cat',FinalResult=0,Priority=31,Section='two',SourceTrigger='z'" . P.Half . " D<Section [cat.two]: 1 entry(ies) loaded.>",
		"category bound", "'' raw 1 counts {}" . P.Ended . " resolve(cat,one) cache T<Using generated loader for [cat.one].> generated({Enabled=1,TimeActivationSeconds=0.5},{x=1},31) D<Generated section [cat.one] loaded.> resolve(cat,one.more) cache T<Loading section [cat.one.more]…>" . P.Read . " D<Section [cat.one.more]: 0 entry(ies) loaded.> resolve(cat,two) cache T<Loading section [cat.two]…> +toml.file_cache_hit! add(0,?,'z','2',{Category='cat',FinalResult=0,Priority=31,Section='two',SourceTrigger='z',TimeActivationSeconds=0.5,x=1}) D<Section [cat.two]: 1 entry(ies) loaded.>",
		"file", "8 raw 1 counts {}" . P.Ended . P.Loading . P.Read . " add(0,*,'a✦','✦b'," . P.Label . "1,Group='default',IsRepeat=0,Priority=30,Section='one'" . P.None . " add(1,?,'plain','p'," . P.Label . "0,Group='default',IsRepeat=0,Priority=12,Section='one'" . P.None . " add(0,C,'strict','s'," . P.Label . "0,Group='default',IsRepeat=0,Priority=30,Section='one'" . P.None . " add(0,?,'act','',{Action={action='run'},Category='label',FinalResult=1,Group='default',IsRepeat=0,Priority=30,Section='one'" . P.None . " W<Section [one]" . P.Skipped . "unknown_action).> simple(,'quoted" . '"' . "','u'," . P.Label . "1,Group='default',Priority=30,Section='one'" . P.None . " add(0,?,'z','2'," . P.Label . "0,Group='default',IsRepeat=0,Priority=30,Section='two'" . P.None . " add(0,?,'w','w'," . P.Label . "0,Group='default',IsRepeat=0,Priority=30,Section='off'" . P.None . " add(0,?,'again','3'," . P.Label . "0,Group='default',IsRepeat=0,Priority=30,Section='one'" . P.None . " OK<Extension TOML '*V:\shared\cat.toml': 8 entry(ies) loaded.>",
		"file with a source", "8 raw 1 counts {}" . P.Ended . P.Loading . P.Read . " add(0,*,'a✦','✦b'," . P.Label . "1,Group='default',IsRepeat=0,PersonalSource=source,Priority=30,Section='one'" . P.None . " add(1,?,'plain','p'," . P.Label . "0,Group='default',IsRepeat=0,PersonalSource=source,Priority=12,Section='one'" . P.None . " add(0,C,'strict','s'," . P.Label . "0,Group='default',IsRepeat=0,PersonalSource=source,Priority=30,Section='one'" . P.None . " add(0,?,'act','',{Action={action='run'},Category='label',FinalResult=1,Group='default',IsRepeat=0,PersonalSource=source,Priority=30,Section='one'" . P.None . " W<Section [one]" . P.Skipped . "unknown_action).> simple(,'quoted" . '"' . "','u'," . P.Label . "1,Group='default',PersonalSource=source,Priority=30,Section='one'" . P.None . " add(0,?,'z','2'," . P.Label . "0,Group='default',IsRepeat=0,PersonalSource=source,Priority=30,Section='two'" . P.None . " add(0,?,'w','w'," . P.Label . "0,Group='default',IsRepeat=0,PersonalSource=source,Priority=30,Section='off'" . P.None . " add(0,?,'again','3'," . P.Label . "0,Group='default',IsRepeat=0,PersonalSource=source,Priority=30,Section='one'" . P.None . " OK<Extension TOML '*V:\shared\cat.toml': 8 entry(ies) loaded.>",
		"file selected", "6 raw 1 counts {}" . P.Ended . P.Loading . P.Read . " resolve(label,one) add(0,*,'a✦','✦b'," . P.Label . "1,IsRepeat=0,Priority=31,Section='one'" . P.Half . " resolve(label,one) add(1,?,'plain','p'," . P.Label . "0,IsRepeat=0,Priority=12,Section='one'" . P.Half . " resolve(label,one) add(0,C,'strict','s'," . P.Label . "0,IsRepeat=0,Priority=31,Section='one'" . P.Half . " resolve(label,one) add(0,?,'act','',{Action={action='run'},Category='label',FinalResult=1,IsRepeat=0,Priority=31,Section='one'" . P.Half . " resolve(label,one) W<Section [one]" . P.Skipped . "unknown_action).> resolve(label,one) simple(,'quoted" . '"' . "','u'," . P.Label . "1,Priority=31,Section='one'" . P.Half . " resolve(label,one) add(0,?,'again','3'," . P.Label . "0,IsRepeat=0,Priority=31,Section='one'" . P.Half . " OK<Extension TOML '*V:\shared\cat.toml': 6 entry(ies) loaded.>",
		"file selected, its source told", "1 raw 1 counts {}" . P.Ended . P.Loading . P.Read . " resolve(label,two) add(0,?,'z','2'," . P.Label . "0,IsRepeat=0,PersonalSource=source,Priority=31,Section='two'" . P.Half . " OK<Extension TOML '*V:\shared\cat.toml': 1 entry(ies) loaded.>",
		"file missing", "'' raw 0 counts {}" . P.Ended . " W<Extension TOML '*C:\missing.toml' not found — skipped.>",
		"file missing, selected", "raised Error The selected extension source is unavailable: C:\missing.toml |",
		"file locked", "0 raw 0 counts {} unreadable 1 owners 0 | S<Loading extension TOML '*C:\locked.toml'…> +toml.file_read read(C:\locked.toml,UTF-8) E<Cannot read 'C:\locked.toml" . P.Locked . " OK<Extension TOML '*C:\locked.toml': 0 entry(ies) loaded.>",
		"file locked, selected", "raised Error The selected extension source could not be read: C:\locked.toml | S<Loading extension TOML '*C:\locked.toml'…> +toml.file_read read(C:\locked.toml,UTF-8) E<Cannot read 'C:\locked.toml" . P.Locked,
		"file without the section", "raised Error The selected extension section is unavailable: none |" . P.Loading . P.Read,
		"file selecting its metadata", "0 raw 1 counts {}" . P.Ended . P.Loading . P.Read . " OK<Extension TOML '*V:\shared\cat.toml': 0 entry(ies) loaded.>",
		"file with a wrong source", "raised TypeError Invalid personal hotstring source descriptor. |",
		"file of repeats", "3 raw 1 counts {}" . P.Ended . " S<Loading extension TOML '*C:\MagicKey.toml'…> +toml.file_read read(C:\MagicKey.toml,UTF-8) add(0,?,'✦a','aa'," . P.Label . "0,Group='default',IsRepeat=1,Priority=30,Section='repeatcorrections'" . P.None . " add(0,?,'b','b'," . P.Label . "0,Group='default',IsRepeat=0,Priority=30,Section='repeatcorrections'" . P.None . " add(0,?,'✦c','c'," . P.Label . "0,Group='default',IsRepeat=0,Priority=30,Section='other'" . P.None . " OK<Extension TOML '*C:\MagicKey.toml': 3 entry(ies) loaded.>",
		"file of plain entries", "1 raw 1 counts {}" . P.Ended . " S<Loading extension TOML '*C:\plain.toml'…> +toml.file_read read(C:\plain.toml,UTF-8) simple(,'m✦','✦n'," . P.Label . "1,Group='default',Priority=30,Section='one'" . P.None . " OK<Extension TOML '*C:\plain.toml': 1 entry(ies) loaded.>",
		"file adopted", "7 raw 0 counts {}" . P.Ended . " authorize(C:\own.toml,source) S<Loading extension TOML '*C:\own.toml'…> enabled(one) own(one) add(0,*,'a✦','✦b',{Category='owned',FinalResult=1,Group='owned.one',IsRepeat=0,PersonalSource=source,Priority=71,Section='one'" . P.Own . " enabled(one) own(one) add(1,?,'plain','p',{Category='owned',FinalResult=0,Group='owned.one',IsRepeat=0,PersonalSource=source,Priority=12,Section='one'" . P.Own . " enabled(one) own(one) add(0,C,'strict','s',{Category='owned',FinalResult=0,Group='owned.one',IsRepeat=0,PersonalSource=source,Priority=71,Section='one'" . P.Own . " enabled(one) enabled(one) own(one) add(0,?,'act','',{Action={action='run'},Category='owned',FinalResult=1,Group='owned.one',IsRepeat=0,PersonalSource=source,Priority=71,Section='one'" . P.Own . " enabled(one) own(one) W<Section [one]" . P.Skipped . "unknown_action).> enabled(one) enabled(one) own(one) simple(,'quoted" . '"' . "','u',{Category='owned',FinalResult=1,Group='owned.one',PersonalSource=source,Priority=71,Section='one'" . P.Own . " enabled(one) enabled(one) enabled(two) own(two) add(0,?,'z','2',{Category='owned',FinalResult=0,Group='owned.two',IsRepeat=0,PersonalSource=source,Priority=71,Section='two'" . P.Own . " enabled(off) enabled(one) own(one) add(0,?,'again','3',{Category='owned',FinalResult=0,Group='owned.one',IsRepeat=0,PersonalSource=source,Priority=71,Section='one'" . P.Own . " OK<Extension TOML '*C:\own.toml': 7 entry(ies) loaded.>",
		"file adopted, selected", "1 raw 0 counts {}" . P.Ended . " authorize(C:\own.toml,source) S<Loading extension TOML '*C:\own.toml'…> enabled(two) resolve(label,two) own(two) add(0,?,'z','2',{Category='owned',FinalResult=0,Group='owned.two',IsRepeat=0,PersonalSource=source,Priority=71,Section='two'" . P.Own . " OK<Extension TOML '*C:\own.toml': 1 entry(ies) loaded.>",
		"file adopted without a source", "raised Error The explicit personal-file activation owner is unavailable. |",
		"file adopted by another", "raised Error The explicit personal-file activation owner is unavailable. |",
		"file adoption refused", "raised Error The explicit personal-file activation owner is unavailable. | authorize(C:\own.toml,source)",
		"file adopted with comments", "0 raw 0 counts {}" . P.Ended . " authorize(C:\own.toml,source) S<Loading extension TOML '*C:\own.toml'…> OK<Extension TOML '*C:\own.toml': 0 entry(ies) loaded.>"]
}

; The counts, and what a read keeps when the file changes during it.
_HotstringFiles_Counts() {
	P := HotstringFilesPiece
	return ["count", "7 raw 1 " . P.Counted . P.Ended . " counts(V:\shared\cat.toml)" . P.Read . " +toml.section_count_scan",
		"count of a section absent", "0 raw 1 " . P.Counted . P.Ended . " counts(V:\shared\cat.toml)" . P.Read . " +toml.section_count_scan",
		"count of the user", "1 raw 1 counts {C:\own.toml={_meta=0,_meta.sections.one=0,off=1,one=7,two=1}}" . P.Ended . " counts(C:\own.toml) +toml.file_read read(C:\own.toml,UTF-8) +toml.section_count_scan",
		"count of a path", "2 raw 1 counts {C:\bound.toml={bound=2,one=4}}" . P.Ended . " counts(C:\bound.toml) +toml.file_read read(C:\bound.toml,UTF-8) +toml.section_count_scan",
		"count of all", "9 raw 1 " . P.Counted . P.Ended . " counts(V:\shared\cat.toml)" . P.Read . " +toml.section_count_scan",
		"count of all the user's", "9 raw 1 counts {C:\own.toml={_meta=0,_meta.sections.one=0,off=1,one=7,two=1}}" . P.Ended . " counts(C:\own.toml) +toml.file_read read(C:\own.toml,UTF-8) +toml.section_count_scan",
		"count of all in a path", "6 raw 1 counts {C:\bound.toml={bound=2,one=4}}" . P.Ended . " counts(C:\bound.toml) +toml.file_read read(C:\bound.toml,UTF-8) +toml.section_count_scan",
		"count without a file", "0 raw 0 counts {V:\shared\missing.toml={}}" . P.Ended . " counts(V:\shared\missing.toml)",
		"count locked", "0 raw 0 counts {} unreadable 1 owners 0 | counts(C:\locked.toml) +toml.file_read read(C:\locked.toml,UTF-8) E<Cannot read 'C:\locked.toml" . P.Locked . " +toml.section_count_scan",
		"count bound", "4 raw 1 counts {C:\bound.toml={bound=2,one=4}}" . P.Ended . " counts(C:\bound.toml) +toml.file_read read(C:\bound.toml,UTF-8) +toml.section_count_scan",
		"count of all, bound", "6 raw 2 counts {C:\bound.toml={bound=2,one=4},V:\shared\cat.toml={_meta=0,_meta.sections.one=0,off=1,one=7,two=1}}" . P.Ended . " counts(V:\shared\cat.toml)" . P.Read . " +toml.section_count_scan counts(C:\bound.toml) +toml.file_read read(C:\bound.toml,UTF-8) +toml.section_count_scan",
		"count admitted", "40 raw 0 counts {V:\shared\cat.toml={one=40,two=2}}" . P.Ended . " counts(V:\shared\cat.toml)",
		"count admitted twice", "'4242' raw 0 counts {V:\shared\cat.toml={one=40,two=2}}" . P.Ended . " counts(V:\shared\cat.toml)",
		"count of the user without a path", "'00' raw 0 counts {V:\shared\personal.toml={}}" . P.Ended . " counts(V:\shared\personal.toml)",
		"read, asked again meanwhile", "601 raw 0 counts {} unreadable 0 owners 1 |" . P.Read,
		"count, asked again meanwhile", "7 raw 0 counts {} unreadable 0 owners 1 | counts(V:\shared\cat.toml)" . P.Read . " +toml.section_count_scan",
		"group, asked again meanwhile", "'1 0' raw 0 counts {} unreadable 0 owners 1 | +toml.group_config_parse" . P.Read,
		"admitted count, asked again meanwhile", "9 raw 0 counts {} unreadable 0 owners 1 | counts(V:\shared\cat.toml)",
		"locked read, asked again meanwhile", "'' raw 0 counts {} unreadable 0 owners 1 |" . P.Read,
		"read, changed meanwhile", "601 raw 0 counts {}" . P.Ended . P.Read . " bump",
		"count, changed meanwhile", "7 raw 0 counts {}" . P.Ended . " counts(V:\shared\cat.toml)" . P.Read . " bump +toml.section_count_scan",
		"group, changed meanwhile", "'1 0' raw 0 counts {}" . P.Ended . " +toml.group_config_parse" . P.Read . " bump",
		"admitted count, changed meanwhile", "9 raw 0 counts {}" . P.Ended . " counts(V:\shared\cat.toml) bump",
		"locked read, changed meanwhile", "'' raw 0 counts {}" . P.Ended . P.Read . " bump",
		"read, changed elsewhere meanwhile", "601 raw 1 counts {}" . P.Ended . P.Read . " bump",
		"count, changed elsewhere meanwhile", "7 raw 1 " . P.Counted . P.Ended . " counts(V:\shared\cat.toml)" . P.Read . " bump +toml.section_count_scan",
		"group, changed elsewhere meanwhile", "'1 1' raw 1 counts {}" . P.Ended . " +toml.group_config_parse" . P.Read . " bump",
		"admitted count, changed elsewhere meanwhile", "9 raw 0 counts {V:\shared\cat.toml={one=9}}" . P.Ended . " counts(V:\shared\cat.toml) bump",
		"locked read, changed elsewhere meanwhile", "'' raw 0 counts {} unreadable 1 owners 0 |" . P.Read . " bump E<Cannot read 'V:\shared\cat.toml" . P.Locked,
		"read, emptied meanwhile", "601 raw 0 counts {}" . P.Ended . P.Read,
		"count, emptied meanwhile", "7 raw 0 counts {}" . P.Ended . " counts(V:\shared\cat.toml)" . P.Read . " +toml.section_count_scan",
		"group, emptied meanwhile", "'1 0' raw 0 counts {}" . P.Ended . " +toml.group_config_parse" . P.Read,
		"admitted count, emptied meanwhile", "9 raw 0 counts {}" . P.Ended . " counts(V:\shared\cat.toml)",
		"locked read, emptied meanwhile", "'' raw 0 counts {}" . P.Ended . P.Read,
		"count, removed meanwhile", "0 raw 0 counts {}" . P.Ended . " counts(V:\shared\cat.toml)" . P.Read . " +toml.section_count_scan",
		"group, removed meanwhile", "'0 0' raw 0 counts {}" . P.Ended . " +toml.group_config_parse" . P.Read,
		"count, its map renewed meanwhile", "7 raw 1 counts {}" . P.Ended . " counts(V:\shared\cat.toml)" . P.Read . " +toml.section_count_scan",
		"group, its map renewed meanwhile", "'1 0' raw 1 counts {}" . P.Ended . " +toml.group_config_parse" . P.Read,
		"read twice", "'119,119' raw 1 counts {}" . P.Ended . " +toml.file_read read(C:\bound.toml,UTF-8) +toml.file_cache_hit!",
		"read missing", "'' raw 0 counts {}" . P.Ended . " +toml.file_read read(C:\missing.toml,UTF-8)",
		"read by a revoked owner", "'''0' raw 0 counts {}" . P.Ended,
		"read, kept, by an owner", "'1191' raw 1 counts {} unreadable 0 owners 1 | +toml.file_read read(C:\bound.toml,UTF-8) +toml.file_cache_hit!",
		"read after a failure", "119 raw 1 counts {}" . P.Ended . " +toml.file_read read(C:\bound.toml,UTF-8)",
		"end by an old owner", "'' raw 0 counts {} unreadable 0 owners 1 |",
		"ended", "'' raw 0 counts {}" . P.Ended,
		"group kept", "'{Color='',Delay='',Priority=1,Sections={},ShowTooltip=''}1' raw 1 counts {}" . P.Ended . " +toml.group_config_parse +toml.file_read read(C:\meta.toml,UTF-8) +toml.group_config_hit!",
		"group missing", "'" . P.Blank . "},ShowTooltip=''}1' raw 0 counts {}" . P.Ended . " +toml.group_config_parse",
		"group locked", "'" . P.Blank . "},ShowTooltip=''}0' raw 0 counts {} unreadable 1 owners 0 | +toml.group_config_parse +toml.file_read read(C:\locked.toml,UTF-8) E<Cannot read 'C:\locked.toml" . P.Locked]
}

; The metadata of a file, and the names a log line may hold.
_HotstringFiles_Metadata() {
	P := HotstringFilesPiece
	return ["log name of cat", "'cat' raw 0 counts {}" . P.Ended,
		"log name of Pack", "'*Pack' raw 0 counts {}" . P.Ended,
		"log name of beside", "'*beside' raw 0 counts {}" . P.Ended,
		"log name of personal", "'*personal' raw 0 counts {}" . P.Ended,
		"log name of missing", "'*missing' raw 0 counts {}" . P.Ended,
		"log name of nothing", "'' raw 0 counts {}" . P.Ended,
		"group of nothing", "'" . P.Blank . "},ShowTooltip=''}1' raw 1 counts {}" . P.Ended . " +toml.group_config_parse +toml.file_read read(C:\meta.toml,UTF-8)",
		"group of refused values", "'" . P.Blank . "s={Color='',Delay='',Description='',Priority='',ShowTooltip=''}},ShowTooltip=''}1' raw 1 counts {}" . P.Ended . " +toml.group_config_parse +toml.file_read read(C:\meta.toml,UTF-8)",
		"group of spaces", "'{Color='c',Delay=2,Priority=3,Sections={s={Color='',Delay=6,Description='',Priority=4,ShowTooltip=''}},ShowTooltip=0}1' raw 1 counts {}" . P.Ended . " +toml.group_config_parse +toml.file_read read(C:\meta.toml,UTF-8)",
		"group of the whole file", "'{Color='#a\b',Delay=1.5,Glyph='★',GlyphNameKey='g.k',Priority=9,Sections={a-_9={Color='last',Delay=3,Description='say " . '"' . "hi" . '"' . "',Priority=42,ShowTooltip=1},long={Color='',Delay='',Description='',Priority='',ShowTooltip=''},new={Color='',Delay=4.25,Description='',Priority='',ShowTooltip=0}},ShowTooltip=1}1' raw 1 counts {}" . P.Ended . " +toml.group_config_parse +toml.file_read read(C:\meta.toml,UTF-8)",
		"group of values not to be cut", "'" . P.Blank . "},ShowTooltip=''}1' raw 1 counts {}" . P.Ended . " +toml.group_config_parse +toml.file_read read(C:\meta.toml,UTF-8)",
		"order of an empty list", "[] raw 1 counts {}" . P.Ended . " +toml.file_read read(C:\meta.toml,UTF-8)",
		"order of another block", "[] raw 1 counts {}" . P.Ended . " +toml.file_read read(C:\meta.toml,UTF-8)",
		"order of none", "[] raw 1 counts {}" . P.Ended . " +toml.file_read read(C:\meta.toml,UTF-8)",
		"order of some", "['a, b','c" . '"' . "'] raw 1 counts {}" . P.Ended . " +toml.file_read read(C:\meta.toml,UTF-8)",
		"order of two", "['a'] raw 1 counts {}" . P.Ended . " +toml.file_read read(C:\meta.toml,UTF-8)",
		"order of the catalogue", "[] raw 1 counts {}" . P.Ended . P.Read,
		"order missing", "[] raw 0 counts {}" . P.Ended]
}

_HotstringFiles_All() {
	Expected := _HotstringFiles_Entries()
	Expected.Push(_HotstringFiles_Applied()*)
	Expected.Push(_HotstringFiles_Sections()*)
	Expected.Push(_HotstringFiles_Counts()*)
	Expected.Push(_HotstringFiles_Metadata()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\text\hotstring_files_body.ahk"))
}
Test("hotstring files: an entry is read, counted and registered as it is written (hotstring-files-steps)", _HotstringFiles_All)
