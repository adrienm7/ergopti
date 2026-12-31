; tests/unit/core/ui/windows/steps/test_setting_editors_steps.ahk

; ==============================================================================
; MODULE: Setting Editors
; DESCRIPTION:
; The small editors opened, closed and saved, and the settings of the hotstring
; engine flipped, over stand-ins of the windows, of the key capture and of the
; configuration (setting_editors_body.ahk). A line is the answer, the editor and
; the settings left, then what was asked after the faulty step.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class SettingEditorStepPiece {
	static Untouched := " editor closed RepeatEnabled=1 key ★ {hotstrings={},shortcuts={}} |"
	static Typed := " editor closed RepeatEnabled=1 key x {hotstrings={trigger_char='x'},shortcuts={}} |"
	static Linked := " editor closed RepeatEnabled=1 key ★ {hotstrings={},shortcuts={chatgpt_url='https://x!'}} |"
	static Window := " end keys window(,dialog.magic_key.title) window.add(Text,w300,dialog.magic_key.prompt) window.add(Text,w300,button.cancel → layer_editor.key.escape)"
	static Saved := " captured({Escape}) plan(c.toml,the magic key,[{Key='trigger_char',Section='hotstrings',Value='x'}],0) commit reload"
	static Malformed := " was refused or returned a malformed status after config.toml was already persisted.>"
	static Failed := " failed after config.toml was already persisted: no "
	static Unsaved := " box(onboarding.error.write_failed,editor.hotstrings.save_error,Icon!)"
	static Stuck := " E<Could not stop the Magic Key capture; cleanup ownership was retained: "
	static Capture := " capture(L2 E C I,{Enter}{Escape}) start! show(Center)! wait stop"
	static Plain := " key ★ {hotstrings={"
	static AskIdle := " input(menu.hotstrings.idle_reset_prompt,menu.hotstrings.idle_reset_title,w380 h150,#2.5)"
	static AskUndo := " input(menu.hotstrings.backspace_restore_window_prompt,menu.hotstrings.backspace_restore_window_title,w380 h170,#900)"
	static Link := " window(none,dialog.gpt_link.title) window.add(Text,w300,dialog.gpt_link.label) window.add(Edit,w300,"
}

; The editor of the magic key.
_SettingEditorStep_MagicKey() {
	P := SettingEditorStepPiece
	return ["magic key", "''" . P.Typed . P.Window . P.Capture . " destroy(window)" . P.Saved,
		"magic key without end keys1", "''" . P.Typed . " window(,dialog.magic_key.title) window.add(Text,w300,dialog.magic_key.prompt) window.add(Text,w300,button.cancel → layer_editor.key.escape) capture(L2 E C I,0{Escape}) start! show(Center)! wait stop destroy(window)" . P.Saved,
		"magic key without window1", "''" . P.Typed . " window.add(Text,w300,dialog.magic_key.prompt) window.add(Text,w300,button.cancel → layer_editor.key.escape)" . P.Capture . " destroy(window)" . P.Saved,
		"magic key without capture1", "''" . P.Typed . " start! show(Center)! wait stop destroy(window)" . P.Saved,
		"magic key without start1", "''" . P.Typed . " show(Center)! wait stop destroy(window)" . P.Saved,
		"magic key without show1", "''" . P.Typed . " wait stop destroy(window)" . P.Saved,
		"magic key without wait1", "''" . P.Typed . " stop destroy(window)" . P.Saved,
		"magic key without stop1", "''" . P.Typed . " destroy(window)" . P.Saved,
		"magic key without destroy1", "''" . P.Typed . P.Saved,
		"magic key without captured1", 'raised PropertyError This value of type "Integer" has no property named "Reason". |',
		"magic key without commit1", "''" . P.Untouched . P.Unsaved,
		"magic key without reload1", "''" . P.Typed . " E<Post-commit reload" . P.Malformed,
		"magic key without end keys1 raising", "raised Error no end keys1 |",
		"magic key without window1 raising", "raised Error no window1 |",
		"magic key without capture1 raising", "raised Error no capture1 | destroy(window)",
		"magic key without start1 raising", "raised Error no start1 | stop destroy(window)",
		"magic key without show1 raising", "raised Error no show1 | stop destroy(window)",
		"magic key without wait1 raising", "raised Error no wait1 | stop destroy(window)",
		"magic key without stop1 raising", "'' editor open in debt RepeatEnabled=1" . P.Plain . "},shortcuts={}} |" . P.Stuck . "no stop1.> destroy(window)",
		"magic key without destroy1 raising", "''" . P.Typed . P.Saved,
		"magic key without captured1 raising", "raised Error no captured1 |",
		"magic key without commit1 raising", "raised Error no commit1 |",
		"magic key without reload1 raising", "''" . P.Typed . " E<Post-commit reload" . P.Failed . "reload1.>",
		"magic key of a caller in a hurry", "''' critical 7'" . P.Typed . " end keys! window(,dialog.magic_key.title)! window.add(Text,w300,dialog.magic_key.prompt)! window.add(Text,w300,button.cancel → layer_editor.key.escape)! capture(L2 E C I,{Enter}{Escape})! start! show(Center)! wait stop destroy(window) captured({Escape})! plan(c.toml,the magic key,[{Key='trigger_char',Section='hotstrings',Value='x'}],0) commit reload",
		"magic key, a pause at end keys", "''" . P.Untouched . P.Window . " capture(L2 E C I,1{Escape}) destroy(window)",
		"magic key, a resume at end keys", "''" . P.Untouched . P.Window . " capture(L2 E C I,1{Escape}) destroy(window)",
		"magic key, a pause at start", "''" . P.Untouched . P.Window . " capture(L2 E C I,{Enter}{Escape}) start! stop destroy(window)",
		"magic key, a resume at start", "''" . P.Untouched . P.Window . " capture(L2 E C I,{Enter}{Escape}) start! stop destroy(window)",
		"magic key, closed at start", "''" . P.Untouched . P.Window . " capture(L2 E C I,{Enter}{Escape}) start! stop! destroy(window)",
		"magic key, closed in vain at start", "''" . P.Typed . P.Window . " capture(L2 E C I,{Enter}{Escape}) start! stop!" . P.Stuck . "busy.>! show(Center)! wait stop destroy(window)" . P.Saved,
		"magic key, a pause at show", "''" . P.Untouched . P.Window . " capture(L2 E C I,{Enter}{Escape}) start! show(Center)! stop destroy(window)",
		"magic key, a resume at show", "''" . P.Untouched . P.Window . " capture(L2 E C I,{Enter}{Escape}) start! show(Center)! stop destroy(window)",
		"magic key, closed at show", "''" . P.Untouched . P.Window . " capture(L2 E C I,{Enter}{Escape}) start! show(Center)! stop! destroy(window)",
		"magic key, closed in vain at show", "''" . P.Typed . P.Window . " capture(L2 E C I,{Enter}{Escape}) start! show(Center)! stop!" . P.Stuck . "busy.>! wait stop destroy(window)" . P.Saved,
		"magic key, a pause at wait", "''" . P.Untouched . P.Window . P.Capture . " destroy(window)",
		"magic key, a resume at wait", "''" . P.Untouched . P.Window . P.Capture . " destroy(window)",
		"magic key, closed at wait", "''" . P.Untouched . P.Window . P.Capture . " destroy(window)",
		"magic key, closed in vain at wait", "''" . P.Typed . P.Window . P.Capture . P.Stuck . "busy.> stop destroy(window)" . P.Saved,
		"magic key, a pause at stop", "''" . P.Untouched . P.Window . P.Capture . " destroy(window)",
		"magic key, a resume at stop", "''" . P.Untouched . P.Window . P.Capture . " destroy(window)",
		"magic key while paused", "''" . P.Typed . P.Window . P.Capture . " destroy(window)" . P.Saved,
		"magic key, nothing typed", "''" . P.Untouched . P.Window . P.Capture . " destroy(window) captured({Escape})",
		"magic key, half a character", "''" . P.Untouched . P.Window . P.Capture . " destroy(window) captured({Escape}) W<Discarded invalid Magic Key scalar capture (a half).>",
		"magic key asked again", "'' editor open shown RepeatEnabled=1" . P.Plain . "},shortcuts={}} | capture(,) present first",
		"magic key asked again without a window", "'' editor open RepeatEnabled=1" . P.Plain . "},shortcuts={}} | capture(,)",
		"magic key asked after a debt", "''" . P.Typed . " capture(,) stop" . P.Window . P.Capture . " destroy(window)" . P.Saved,
		"magic key asked after a debt that stays", "'' editor open shown in debt RepeatEnabled=1" . P.Plain . "},shortcuts={}} | capture(,) stop" . P.Stuck . "busy.>",
		"magic key, a successor at end keys", "'' editor open shown RepeatEnabled=1" . P.Plain . "},shortcuts={}} | end keys capture(,) window(,dialog.magic_key.title) window.add(Text,w300,dialog.magic_key.prompt) window.add(Text,w300,button.cancel → layer_editor.key.escape) capture(L2 E C I,1{Escape}) destroy(window)",
		"magic key, a successor at start", "'' editor open shown RepeatEnabled=1" . P.Plain . "},shortcuts={}} |" . P.Window . " capture(L2 E C I,{Enter}{Escape}) start! capture(,)! destroy(window)",
		"magic key, a successor at show", "'' editor open shown RepeatEnabled=1" . P.Plain . "},shortcuts={}} |" . P.Window . " capture(L2 E C I,{Enter}{Escape}) start! show(Center)! capture(,)! destroy(window)",
		"magic key, a successor at wait", "'' editor open shown RepeatEnabled=1" . P.Plain . "},shortcuts={}} |" . P.Window . " capture(L2 E C I,{Enter}{Escape}) start! show(Center)! wait capture(,) destroy(window)",
		"magic key, a successor at stop", "'' editor open shown RepeatEnabled=1" . P.Plain . "},shortcuts={}} |" . P.Window . P.Capture . " capture(,) destroy(window)",
		"magic key, a successor at a stop that fails", "'' editor open shown RepeatEnabled=1" . P.Plain . "},shortcuts={}} |" . P.Window . P.Capture . " capture(,) destroy(window)",
		"stop of nothing 0", "1" . P.Untouched . " capture(,)",
		"stop 0", "1" . P.Untouched . " stop",
		"stop of nothing 1", "0" . P.Untouched . " capture(,)",
		"stop 1", "1" . P.Untouched . " stop",
		"stop as it is", "1" . P.Untouched . " capture(,)"]
}

; What is saved, by both ways a configuration is published.
_SettingEditorStep_Saves1() {
	P := SettingEditorStepPiece
	return ["save a wrong flag", "raised ValueError Unknown word-reset setting: other | current(other) plan(c.toml,the other toggle,[{Key='other',Section='hotstrings',Value=0}],0) commit",
		"save a wrong flag without current1", "raised ValueError Unknown word-reset setting: other | plan(c.toml,the other toggle,[{Key='other',Section='hotstrings',Value=1}],0) commit",
		"save a wrong flag without commit1", "0" . P.Untouched . P.Unsaved,
		"save a wrong flag without current1 raising", "raised Error no current1 |",
		"save a wrong flag without commit1 raising", "raised Error no commit1 |",
		"save a wrong flag, a text for an answer", "raised ValueError Unknown word-reset setting: other | current(other) plan(c.toml,the other toggle,[{Key='other',Section='hotstrings',Value=0}],0) commit",
		"save a wrong flag in the desired state", "raised ValueError Unknown word-reset setting: other | current(other) plan(c.toml,the other toggle,['desired','hotstrings.other',0,''],0) commit published",
		"save a wrong flag in a hurry", "raised ValueError Unknown word-reset setting: other CRITICAL | current(other)! plan(c.toml,the other toggle,[{Key='other',Section='hotstrings',Value=0}],0) commit",
		"save a wrong flag without the settings", "raised ValueError Unknown word-reset setting: other | current(other) plan(c.toml,the other toggle,[{Key='other',Section='hotstrings',Value=0}],0) commit",
		"save a wrong flag with callbacks", "raised ValueError Unknown word-reset setting: other | current(other) plan(c.toml,the other toggle,[{Key='other',Section='hotstrings',Value=0}],1) commit",
		"save a wrong flag refused, with callbacks", "0" . P.Untouched . " current(other) plan(c.toml,the other toggle,[{Key='other',Section='hotstrings',Value=0}],function) commit told ['text','options']",
		"save a wrong flag, its callback refused", "raised ValueError Unknown word-reset setting: other | current(other) plan(c.toml,the other toggle,[{Key='other',Section='hotstrings',Value=0}],0) commit",
		"save arrow", "1 editor closed ArrowResetsWord=0 RepeatEnabled=1" . P.Plain . "arrow_resets_word=0},shortcuts={}} | current(arrow_resets_word) plan(c.toml,the arrow_resets_word toggle,[{Key='arrow_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.arrow_resets_word set to 0.> menu",
		"save arrow without current1", "1 editor closed ArrowResetsWord=1 RepeatEnabled=1" . P.Plain . "arrow_resets_word=1},shortcuts={}} | plan(c.toml,the arrow_resets_word toggle,[{Key='arrow_resets_word',Section='hotstrings',Value=1}],0) commit I<hotstrings.arrow_resets_word set to 1.> menu",
		"save arrow without commit1", "0" . P.Untouched . P.Unsaved,
		"save arrow without menu1", "0 editor closed ArrowResetsWord=0 RepeatEnabled=1" . P.Plain . "arrow_resets_word=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"save arrow without current1 raising", "raised Error no current1 |",
		"save arrow without commit1 raising", "raised Error no commit1 |",
		"save arrow without menu1 raising", "0 editor closed ArrowResetsWord=0 RepeatEnabled=1" . P.Plain . "arrow_resets_word=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"save arrow, a text for an answer", "0 editor closed ArrowResetsWord=0 RepeatEnabled=1" . P.Plain . "arrow_resets_word=0},shortcuts={}} | current(arrow_resets_word) plan(c.toml,the arrow_resets_word toggle,[{Key='arrow_resets_word',Section='hotstrings',Value=0}],0) commit",
		"save arrow in the desired state", "1 editor closed ArrowResetsWord=0 RepeatEnabled=1" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | current(arrow_resets_word) plan(c.toml,the arrow_resets_word toggle,['desired','hotstrings.arrow_resets_word',0,''],0) commit published I<hotstrings.arrow_resets_word set to 0.> menu",
		"save arrow in a hurry", "'1 critical 7' editor closed ArrowResetsWord=0 RepeatEnabled=1" . P.Plain . "arrow_resets_word=0},shortcuts={}} | current(arrow_resets_word)! plan(c.toml,the arrow_resets_word toggle,[{Key='arrow_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.arrow_resets_word set to 0.> menu",
		"save arrow without the settings", "1 editor closed ArrowResetsWord=0 RepeatEnabled=1 key ★ {} | current(arrow_resets_word) plan(c.toml,the arrow_resets_word toggle,[{Key='arrow_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.arrow_resets_word set to 0.> menu",
		"save arrow with callbacks", "1 editor closed ArrowResetsWord=0 RepeatEnabled=1" . P.Plain . "arrow_resets_word=0},shortcuts={}} | current(arrow_resets_word) plan(c.toml,the arrow_resets_word toggle,[{Key='arrow_resets_word',Section='hotstrings',Value=0}],1) commit I<hotstrings.arrow_resets_word set to 0.> mine",
		"save arrow refused, with callbacks", "0" . P.Untouched . " current(arrow_resets_word) plan(c.toml,the arrow_resets_word toggle,[{Key='arrow_resets_word',Section='hotstrings',Value=0}],function) commit told ['text','options']",
		"save arrow, its callback refused", "0 editor closed ArrowResetsWord=0 RepeatEnabled=1" . P.Plain . "arrow_resets_word=0},shortcuts={}} | current(arrow_resets_word) plan(c.toml,the arrow_resets_word toggle,[{Key='arrow_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.arrow_resets_word set to 0.> mine E<Post-commit tray rebuild" . P.Malformed,
		"save arrows", "1 editor closed CascadeMaxArrows=4 RepeatEnabled=1" . P.Plain . "cascade_max_arrows=4},shortcuts={}} | valid(4) plan(c.toml,the cascade arrow count,[{Key='cascade_max_arrows',Section='hotstrings',Value=4}],0) commit I<hotstrings.cascade_max_arrows set to 4.> menu",
		"save arrows without valid1", "0" . P.Untouched . " E<Refused cascade arrow count: not a whole number from 1 to 10.>",
		"save arrows without commit1", "0" . P.Untouched . P.Unsaved,
		"save arrows without menu1", "0 editor closed CascadeMaxArrows=4 RepeatEnabled=1" . P.Plain . "cascade_max_arrows=4},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"save arrows without valid1 raising", "raised Error no valid1 |",
		"save arrows without commit1 raising", "raised Error no commit1 |",
		"save arrows without menu1 raising", "0 editor closed CascadeMaxArrows=4 RepeatEnabled=1" . P.Plain . "cascade_max_arrows=4},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"save arrows, a text for an answer", "0 editor closed CascadeMaxArrows=4 RepeatEnabled=1" . P.Plain . "cascade_max_arrows=4},shortcuts={}} | valid(4) plan(c.toml,the cascade arrow count,[{Key='cascade_max_arrows',Section='hotstrings',Value=4}],0) commit",
		"save arrows in the desired state", "1 editor closed CascadeMaxArrows=4 RepeatEnabled=1" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | valid(4) plan(c.toml,the cascade arrow count,['desired','hotstrings.cascade_max_arrows',4,''],0) commit published I<hotstrings.cascade_max_arrows set to 4.> menu",
		"save arrows in a hurry", "'1 critical 7' editor closed CascadeMaxArrows=4 RepeatEnabled=1" . P.Plain . "cascade_max_arrows=4},shortcuts={}} | valid(4)! plan(c.toml,the cascade arrow count,[{Key='cascade_max_arrows',Section='hotstrings',Value=4}],0) commit I<hotstrings.cascade_max_arrows set to 4.> menu",
		"save arrows without the settings", "1 editor closed CascadeMaxArrows=4 RepeatEnabled=1 key ★ {} | valid(4) plan(c.toml,the cascade arrow count,[{Key='cascade_max_arrows',Section='hotstrings',Value=4}],0) commit I<hotstrings.cascade_max_arrows set to 4.> menu",
		"save arrows with callbacks", "1 editor closed CascadeMaxArrows=4 RepeatEnabled=1" . P.Plain . "cascade_max_arrows=4},shortcuts={}} | valid(4) plan(c.toml,the cascade arrow count,[{Key='cascade_max_arrows',Section='hotstrings',Value=4}],1) commit I<hotstrings.cascade_max_arrows set to 4.> mine",
		"save arrows refused, with callbacks", "0" . P.Untouched . " valid(4) plan(c.toml,the cascade arrow count,[{Key='cascade_max_arrows',Section='hotstrings',Value=4}],function) commit told ['text','options']",
		"save arrows, its callback refused", "0 editor closed CascadeMaxArrows=4 RepeatEnabled=1" . P.Plain . "cascade_max_arrows=4},shortcuts={}} | valid(4) plan(c.toml,the cascade arrow count,[{Key='cascade_max_arrows',Section='hotstrings',Value=4}],0) commit I<hotstrings.cascade_max_arrows set to 4.> mine E<Post-commit tray rebuild" . P.Malformed,
		"save click", "1 editor closed ClickResetsWord=0 RepeatEnabled=1" . P.Plain . "click_resets_word=0},shortcuts={}} | current plan(c.toml,the click word-reset toggle,[{Key='click_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.click_resets_word set to 0.> menu",
		"save click without current1", "1 editor closed ClickResetsWord=1 RepeatEnabled=1" . P.Plain . "click_resets_word=1},shortcuts={}} | plan(c.toml,the click word-reset toggle,[{Key='click_resets_word',Section='hotstrings',Value=1}],0) commit I<hotstrings.click_resets_word set to 1.> menu",
		"save click without commit1", "0" . P.Untouched . P.Unsaved,
		"save click without menu1", "0 editor closed ClickResetsWord=0 RepeatEnabled=1" . P.Plain . "click_resets_word=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"save click without current1 raising", "raised Error no current1 |",
		"save click without commit1 raising", "raised Error no commit1 |",
		"save click without menu1 raising", "0 editor closed ClickResetsWord=0 RepeatEnabled=1" . P.Plain . "click_resets_word=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"save click, a text for an answer", "0 editor closed ClickResetsWord=0 RepeatEnabled=1" . P.Plain . "click_resets_word=0},shortcuts={}} | current plan(c.toml,the click word-reset toggle,[{Key='click_resets_word',Section='hotstrings',Value=0}],0) commit",
		"save click in the desired state", "1 editor closed ClickResetsWord=0 RepeatEnabled=1" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | current plan(c.toml,the click word-reset toggle,['desired','hotstrings.click_resets_word',0,''],0) commit published I<hotstrings.click_resets_word set to 0.> menu",
		"save click in a hurry", "'1 critical 7' editor closed ClickResetsWord=0 RepeatEnabled=1" . P.Plain . "click_resets_word=0},shortcuts={}} | current! plan(c.toml,the click word-reset toggle,[{Key='click_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.click_resets_word set to 0.> menu",
		"save click without the settings", "1 editor closed ClickResetsWord=0 RepeatEnabled=1 key ★ {} | current plan(c.toml,the click word-reset toggle,[{Key='click_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.click_resets_word set to 0.> menu",
		"save click with callbacks", "1 editor closed ClickResetsWord=0 RepeatEnabled=1" . P.Plain . "click_resets_word=0},shortcuts={}} | current plan(c.toml,the click word-reset toggle,[{Key='click_resets_word',Section='hotstrings',Value=0}],1) commit I<hotstrings.click_resets_word set to 0.> mine",
		"save click refused, with callbacks", "0" . P.Untouched . " current plan(c.toml,the click word-reset toggle,[{Key='click_resets_word',Section='hotstrings',Value=0}],function) commit told ['text','options']",
		"save click, its callback refused", "0 editor closed ClickResetsWord=0 RepeatEnabled=1" . P.Plain . "click_resets_word=0},shortcuts={}} | current plan(c.toml,the click word-reset toggle,[{Key='click_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.click_resets_word set to 0.> mine E<Post-commit tray rebuild" . P.Malformed,
		"save idle", "1 editor closed IdleResetSeconds=3 RepeatEnabled=1" . P.Plain . "idle_reset_seconds=3},shortcuts={}} | valid(3) check(entry of hotstrings.idle_reset_seconds,3) plan(c.toml,the idle-reset delay,[{Key='idle_reset_seconds',Section='hotstrings',Value=3}],0) commit I<hotstrings.idle_reset_seconds set to 3.> menu",
		"save idle without valid1", "0" . P.Untouched . " E<Refused idle-reset delay: not a number of seconds within its declared range.>",
		"save idle without check1", "0" . P.Untouched . " E<Refused idle-reset delay: not a number of seconds within its declared range.>",
		"save idle without commit1", "0" . P.Untouched . P.Unsaved,
		"save idle without menu1", "0 editor closed IdleResetSeconds=3 RepeatEnabled=1" . P.Plain . "idle_reset_seconds=3},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"save idle without valid1 raising", "raised Error no valid1 |",
		"save idle without check1 raising", "raised Error no check1 |",
		"save idle without commit1 raising", "raised Error no commit1 |",
		"save idle without menu1 raising", "0 editor closed IdleResetSeconds=3 RepeatEnabled=1" . P.Plain . "idle_reset_seconds=3},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"save idle, a text for an answer", "0 editor closed IdleResetSeconds=3 RepeatEnabled=1" . P.Plain . "idle_reset_seconds=3},shortcuts={}} | valid(3) check(entry of hotstrings.idle_reset_seconds,3) plan(c.toml,the idle-reset delay,[{Key='idle_reset_seconds',Section='hotstrings',Value=3}],0) commit",
		"save idle in the desired state", "1 editor closed IdleResetSeconds=3 RepeatEnabled=1" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | valid(3) check(entry of hotstrings.idle_reset_seconds,3) plan(c.toml,the idle-reset delay,['desired','hotstrings.idle_reset_seconds',3,''],0) commit published I<hotstrings.idle_reset_seconds set to 3.> menu",
		"save idle in a hurry", "'1 critical 7' editor closed IdleResetSeconds=3 RepeatEnabled=1" . P.Plain . "idle_reset_seconds=3},shortcuts={}} | valid(3)! check(entry of hotstrings.idle_reset_seconds,3)! plan(c.toml,the idle-reset delay,[{Key='idle_reset_seconds',Section='hotstrings',Value=3}],0) commit I<hotstrings.idle_reset_seconds set to 3.> menu",
		"save idle without the settings", "1 editor closed IdleResetSeconds=3 RepeatEnabled=1 key ★ {} | valid(3) check(entry of hotstrings.idle_reset_seconds,3) plan(c.toml,the idle-reset delay,[{Key='idle_reset_seconds',Section='hotstrings',Value=3}],0) commit I<hotstrings.idle_reset_seconds set to 3.> menu",
		"save idle with callbacks", "1 editor closed IdleResetSeconds=3 RepeatEnabled=1" . P.Plain . "idle_reset_seconds=3},shortcuts={}} | valid(3) check(entry of hotstrings.idle_reset_seconds,3) plan(c.toml,the idle-reset delay,[{Key='idle_reset_seconds',Section='hotstrings',Value=3}],1) commit I<hotstrings.idle_reset_seconds set to 3.> mine",
		"save idle refused, with callbacks", "0" . P.Untouched . " valid(3) check(entry of hotstrings.idle_reset_seconds,3) plan(c.toml,the idle-reset delay,[{Key='idle_reset_seconds',Section='hotstrings',Value=3}],function) commit told ['text','options']",
		"save idle, its callback refused", "0 editor closed IdleResetSeconds=3 RepeatEnabled=1" . P.Plain . "idle_reset_seconds=3},shortcuts={}} | valid(3) check(entry of hotstrings.idle_reset_seconds,3) plan(c.toml,the idle-reset delay,[{Key='idle_reset_seconds',Section='hotstrings',Value=3}],0) commit I<hotstrings.idle_reset_seconds set to 3.> mine E<Post-commit tray rebuild" . P.Malformed]
}

; What is saved, by both ways a configuration is published.
_SettingEditorStep_Saves2() {
	P := SettingEditorStepPiece
	return ["save link", "1" . P.Linked . " parse(entry of shortcuts.chatgpt_url,https://x,none) plan(c.toml,the ChatGPT link,[{Key='chatgpt_url',Section='shortcuts',Value='https://x!'}],0) commit reload destroy(editor)",
		"save link without parse1", "0" . P.Untouched . " refusal(shortcuts.chatgpt_url,{ok=0,value='https://x!'},https://x)",
		"save link without commit1", "0" . P.Untouched . P.Unsaved,
		"save link without reload1", "0" . P.Linked . " E<Post-commit reload" . P.Malformed,
		"save link without destroy1", "1" . P.Linked,
		"save link without parse1 raising", "raised Error no parse1 |",
		"save link without commit1 raising", "raised Error no commit1 |",
		"save link without reload1 raising", "0" . P.Linked . " E<Post-commit reload" . P.Failed . "reload1.>",
		"save link without destroy1 raising", "0" . P.Linked . " E<Could not destroy the ChatGPT-link editor after config.toml was already persisted: no destroy1.>",
		"save link, a text for an answer", "0" . P.Linked . " parse(entry of shortcuts.chatgpt_url,https://x,none) plan(c.toml,the ChatGPT link,[{Key='chatgpt_url',Section='shortcuts',Value='https://x!'}],0) commit",
		"save link in the desired state", "1 editor closed RepeatEnabled=1" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | parse(entry of shortcuts.chatgpt_url,https://x,none) plan(c.toml,the ChatGPT link,['desired','shortcuts.chatgpt_url','https://x!',''],0) commit published reload destroy(editor)",
		"save link in a hurry", "'1 critical 7'" . P.Linked . " parse(entry of shortcuts.chatgpt_url,https://x,none) plan(c.toml,the ChatGPT link,[{Key='chatgpt_url',Section='shortcuts',Value='https://x!'}],0) commit reload destroy(editor)",
		"save link without the settings", "1 editor closed RepeatEnabled=1 key ★ {} | parse(entry of shortcuts.chatgpt_url,https://x,none) plan(c.toml,the ChatGPT link,[{Key='chatgpt_url',Section='shortcuts',Value='https://x!'}],0) commit reload destroy(editor)",
		"save link with callbacks", "1" . P.Linked . " parse(entry of shortcuts.chatgpt_url,https://x,none) plan(c.toml,the ChatGPT link,[{Key='chatgpt_url',Section='shortcuts',Value='https://x!'}],1) commit mine destroy(editor)",
		"save link refused, with callbacks", "0" . P.Untouched . " parse(entry of shortcuts.chatgpt_url,https://x,none) plan(c.toml,the ChatGPT link,[{Key='chatgpt_url',Section='shortcuts',Value='https://x!'}],function) commit told ['text','options']",
		"save link, its callback refused", "0" . P.Linked . " parse(entry of shortcuts.chatgpt_url,https://x,none) plan(c.toml,the ChatGPT link,[{Key='chatgpt_url',Section='shortcuts',Value='https://x!'}],0) commit mine E<Post-commit reload" . P.Malformed,
		"save magic key", "1 editor closed RepeatEnabled=1 key k {hotstrings={trigger_char='k'},shortcuts={}} | plan(c.toml,the magic key,[{Key='trigger_char',Section='hotstrings',Value='k'}],0) commit reload destroy(editor)",
		"save magic key without commit1", "0" . P.Untouched . P.Unsaved,
		"save magic key without reload1", "0 editor closed RepeatEnabled=1 key k {hotstrings={trigger_char='k'},shortcuts={}} | E<Post-commit reload" . P.Malformed,
		"save magic key without destroy1", "1 editor closed RepeatEnabled=1 key k {hotstrings={trigger_char='k'},shortcuts={}} |",
		"save magic key without commit1 raising", "raised Error no commit1 |",
		"save magic key without reload1 raising", "0 editor closed RepeatEnabled=1 key k {hotstrings={trigger_char='k'},shortcuts={}} | E<Post-commit reload" . P.Failed . "reload1.>",
		"save magic key without destroy1 raising", "0 editor closed RepeatEnabled=1 key k {hotstrings={trigger_char='k'},shortcuts={}} | E<Could not destroy the magic-key editor after config.toml was already persisted: no destroy1.>",
		"save magic key, a text for an answer", "0 editor closed RepeatEnabled=1 key k {hotstrings={trigger_char='k'},shortcuts={}} | plan(c.toml,the magic key,[{Key='trigger_char',Section='hotstrings',Value='k'}],0) commit",
		"save magic key in the desired state", "1 editor closed RepeatEnabled=1 key k {hotstrings={repeat_key_enabled='live'},shortcuts={}} | plan(c.toml,the magic key,['desired','hotstrings.trigger_char','k',''],0) commit published reload destroy(editor)",
		"save magic key in a hurry", "'1 critical 7' editor closed RepeatEnabled=1 key k {hotstrings={trigger_char='k'},shortcuts={}} | plan(c.toml,the magic key,[{Key='trigger_char',Section='hotstrings',Value='k'}],0) commit reload destroy(editor)",
		"save magic key without the settings", "1 editor closed RepeatEnabled=1 key k {} | plan(c.toml,the magic key,[{Key='trigger_char',Section='hotstrings',Value='k'}],0) commit reload destroy(editor)",
		"save magic key with callbacks", "1 editor closed RepeatEnabled=1 key k {hotstrings={trigger_char='k'},shortcuts={}} | plan(c.toml,the magic key,[{Key='trigger_char',Section='hotstrings',Value='k'}],1) commit mine destroy(editor)",
		"save magic key refused, with callbacks", "0" . P.Untouched . " plan(c.toml,the magic key,[{Key='trigger_char',Section='hotstrings',Value='k'}],function) commit told ['text','options']",
		"save magic key, its callback refused", "0 editor closed RepeatEnabled=1 key k {hotstrings={trigger_char='k'},shortcuts={}} | plan(c.toml,the magic key,[{Key='trigger_char',Section='hotstrings',Value='k'}],0) commit mine E<Post-commit reload" . P.Malformed,
		"save repeat key", "1 editor closed RepeatEnabled=0" . P.Plain . "repeat_key_enabled=0},shortcuts={}} | plan(c.toml,the repeat-key toggle,[{Key='repeat_key_enabled',Section='hotstrings',Value=0}],0) commit generation projection menu",
		"save repeat key without commit1", "0" . P.Untouched . P.Unsaved,
		"save repeat key without menu1", "0 editor closed RepeatEnabled=0" . P.Plain . "repeat_key_enabled=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"save repeat key without commit1 raising", "raised Error no commit1 |",
		"save repeat key without menu1 raising", "0 editor closed RepeatEnabled=0" . P.Plain . "repeat_key_enabled=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"save repeat key, a text for an answer", "0 editor closed RepeatEnabled=0" . P.Plain . "repeat_key_enabled=0},shortcuts={}} | plan(c.toml,the repeat-key toggle,[{Key='repeat_key_enabled',Section='hotstrings',Value=0}],0) commit generation",
		"save repeat key in the desired state", "1 editor closed RepeatEnabled='live'" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | state(hotstrings.repeat_key_enabled) plan(c.toml,the repeat-key toggle,['desired','hotstrings.repeat_key_enabled',0,''],0) commit published generation projection menu",
		"save repeat key in a hurry", "'1 critical 7' editor closed RepeatEnabled=0" . P.Plain . "repeat_key_enabled=0},shortcuts={}} | plan(c.toml,the repeat-key toggle,[{Key='repeat_key_enabled',Section='hotstrings',Value=0}],0) commit generation projection menu",
		"save repeat key without the settings", "1 editor closed RepeatEnabled=0 key ★ {} | plan(c.toml,the repeat-key toggle,[{Key='repeat_key_enabled',Section='hotstrings',Value=0}],0) commit generation projection menu",
		"save repeat key with callbacks", "1 editor closed RepeatEnabled=0" . P.Plain . "repeat_key_enabled=0},shortcuts={}} | plan(c.toml,the repeat-key toggle,[{Key='repeat_key_enabled',Section='hotstrings',Value=0}],1) commit generation projection mine",
		"save repeat key refused, with callbacks", "0" . P.Untouched . " plan(c.toml,the repeat-key toggle,[{Key='repeat_key_enabled',Section='hotstrings',Value=0}],function) commit told ['text','options']",
		"save repeat key, its callback refused", "0 editor closed RepeatEnabled=0" . P.Plain . "repeat_key_enabled=0},shortcuts={}} | plan(c.toml,the repeat-key toggle,[{Key='repeat_key_enabled',Section='hotstrings',Value=0}],0) commit generation projection mine E<Post-commit tray rebuild" . P.Malformed,
		"save shortcut", "1 editor closed ShortcutResetsWord=0 RepeatEnabled=1" . P.Plain . "shortcut_resets_word=0},shortcuts={}} | current(shortcut_resets_word) plan(c.toml,the shortcut_resets_word toggle,[{Key='shortcut_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.shortcut_resets_word set to 0.> menu",
		"save shortcut without current1", "1 editor closed ShortcutResetsWord=1 RepeatEnabled=1" . P.Plain . "shortcut_resets_word=1},shortcuts={}} | plan(c.toml,the shortcut_resets_word toggle,[{Key='shortcut_resets_word',Section='hotstrings',Value=1}],0) commit I<hotstrings.shortcut_resets_word set to 1.> menu",
		"save shortcut without commit1", "0" . P.Untouched . P.Unsaved,
		"save shortcut without menu1", "0 editor closed ShortcutResetsWord=0 RepeatEnabled=1" . P.Plain . "shortcut_resets_word=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"save shortcut without current1 raising", "raised Error no current1 |",
		"save shortcut without commit1 raising", "raised Error no commit1 |",
		"save shortcut without menu1 raising", "0 editor closed ShortcutResetsWord=0 RepeatEnabled=1" . P.Plain . "shortcut_resets_word=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"save shortcut, a text for an answer", "0 editor closed ShortcutResetsWord=0 RepeatEnabled=1" . P.Plain . "shortcut_resets_word=0},shortcuts={}} | current(shortcut_resets_word) plan(c.toml,the shortcut_resets_word toggle,[{Key='shortcut_resets_word',Section='hotstrings',Value=0}],0) commit",
		"save shortcut in the desired state", "1 editor closed ShortcutResetsWord=0 RepeatEnabled=1" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | current(shortcut_resets_word) plan(c.toml,the shortcut_resets_word toggle,['desired','hotstrings.shortcut_resets_word',0,''],0) commit published I<hotstrings.shortcut_resets_word set to 0.> menu",
		"save shortcut in a hurry", "'1 critical 7' editor closed ShortcutResetsWord=0 RepeatEnabled=1" . P.Plain . "shortcut_resets_word=0},shortcuts={}} | current(shortcut_resets_word)! plan(c.toml,the shortcut_resets_word toggle,[{Key='shortcut_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.shortcut_resets_word set to 0.> menu",
		"save shortcut without the settings", "1 editor closed ShortcutResetsWord=0 RepeatEnabled=1 key ★ {} | current(shortcut_resets_word) plan(c.toml,the shortcut_resets_word toggle,[{Key='shortcut_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.shortcut_resets_word set to 0.> menu",
		"save shortcut with callbacks", "1 editor closed ShortcutResetsWord=0 RepeatEnabled=1" . P.Plain . "shortcut_resets_word=0},shortcuts={}} | current(shortcut_resets_word) plan(c.toml,the shortcut_resets_word toggle,[{Key='shortcut_resets_word',Section='hotstrings',Value=0}],1) commit I<hotstrings.shortcut_resets_word set to 0.> mine",
		"save shortcut refused, with callbacks", "0" . P.Untouched . " current(shortcut_resets_word) plan(c.toml,the shortcut_resets_word toggle,[{Key='shortcut_resets_word',Section='hotstrings',Value=0}],function) commit told ['text','options']",
		"save shortcut, its callback refused", "0 editor closed ShortcutResetsWord=0 RepeatEnabled=1" . P.Plain . "shortcut_resets_word=0},shortcuts={}} | current(shortcut_resets_word) plan(c.toml,the shortcut_resets_word toggle,[{Key='shortcut_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.shortcut_resets_word set to 0.> mine E<Post-commit tray rebuild" . P.Malformed]
}

; What is saved, by both ways a configuration is published.
_SettingEditorStep_Saves3() {
	P := SettingEditorStepPiece
	return ["save tap", "1 editor closed TapHoldResetsWord=0 RepeatEnabled=1" . P.Plain . "tap_hold_resets_word=0},shortcuts={}} | current(tap_hold_resets_word) plan(c.toml,the tap_hold_resets_word toggle,[{Key='tap_hold_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.tap_hold_resets_word set to 0.> menu",
		"save tap without current1", "1 editor closed TapHoldResetsWord=1 RepeatEnabled=1" . P.Plain . "tap_hold_resets_word=1},shortcuts={}} | plan(c.toml,the tap_hold_resets_word toggle,[{Key='tap_hold_resets_word',Section='hotstrings',Value=1}],0) commit I<hotstrings.tap_hold_resets_word set to 1.> menu",
		"save tap without commit1", "0" . P.Untouched . P.Unsaved,
		"save tap without menu1", "0 editor closed TapHoldResetsWord=0 RepeatEnabled=1" . P.Plain . "tap_hold_resets_word=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"save tap without current1 raising", "raised Error no current1 |",
		"save tap without commit1 raising", "raised Error no commit1 |",
		"save tap without menu1 raising", "0 editor closed TapHoldResetsWord=0 RepeatEnabled=1" . P.Plain . "tap_hold_resets_word=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"save tap, a text for an answer", "0 editor closed TapHoldResetsWord=0 RepeatEnabled=1" . P.Plain . "tap_hold_resets_word=0},shortcuts={}} | current(tap_hold_resets_word) plan(c.toml,the tap_hold_resets_word toggle,[{Key='tap_hold_resets_word',Section='hotstrings',Value=0}],0) commit",
		"save tap in the desired state", "1 editor closed TapHoldResetsWord=0 RepeatEnabled=1" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | current(tap_hold_resets_word) plan(c.toml,the tap_hold_resets_word toggle,['desired','hotstrings.tap_hold_resets_word',0,''],0) commit published I<hotstrings.tap_hold_resets_word set to 0.> menu",
		"save tap in a hurry", "'1 critical 7' editor closed TapHoldResetsWord=0 RepeatEnabled=1" . P.Plain . "tap_hold_resets_word=0},shortcuts={}} | current(tap_hold_resets_word)! plan(c.toml,the tap_hold_resets_word toggle,[{Key='tap_hold_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.tap_hold_resets_word set to 0.> menu",
		"save tap without the settings", "1 editor closed TapHoldResetsWord=0 RepeatEnabled=1 key ★ {} | current(tap_hold_resets_word) plan(c.toml,the tap_hold_resets_word toggle,[{Key='tap_hold_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.tap_hold_resets_word set to 0.> menu",
		"save tap with callbacks", "1 editor closed TapHoldResetsWord=0 RepeatEnabled=1" . P.Plain . "tap_hold_resets_word=0},shortcuts={}} | current(tap_hold_resets_word) plan(c.toml,the tap_hold_resets_word toggle,[{Key='tap_hold_resets_word',Section='hotstrings',Value=0}],1) commit I<hotstrings.tap_hold_resets_word set to 0.> mine",
		"save tap refused, with callbacks", "0" . P.Untouched . " current(tap_hold_resets_word) plan(c.toml,the tap_hold_resets_word toggle,[{Key='tap_hold_resets_word',Section='hotstrings',Value=0}],function) commit told ['text','options']",
		"save tap, its callback refused", "0 editor closed TapHoldResetsWord=0 RepeatEnabled=1" . P.Plain . "tap_hold_resets_word=0},shortcuts={}} | current(tap_hold_resets_word) plan(c.toml,the tap_hold_resets_word toggle,[{Key='tap_hold_resets_word',Section='hotstrings',Value=0}],0) commit I<hotstrings.tap_hold_resets_word set to 0.> mine E<Post-commit tray rebuild" . P.Malformed,
		"save undo", "1 editor closed BackspaceRestoreEnabled=0 RepeatEnabled=1" . P.Plain . "backspace_restore_enabled=0},shortcuts={}} | current plan(c.toml,the Backspace undo toggle,[{Key='backspace_restore_enabled',Section='hotstrings',Value=0}],0) commit I<hotstrings.backspace_restore_enabled set to 0.> menu",
		"save undo without current1", "1 editor closed BackspaceRestoreEnabled=1 RepeatEnabled=1" . P.Plain . "backspace_restore_enabled=1},shortcuts={}} | plan(c.toml,the Backspace undo toggle,[{Key='backspace_restore_enabled',Section='hotstrings',Value=1}],0) commit I<hotstrings.backspace_restore_enabled set to 1.> menu",
		"save undo without commit1", "0" . P.Untouched . P.Unsaved,
		"save undo without menu1", "0 editor closed BackspaceRestoreEnabled=0 RepeatEnabled=1" . P.Plain . "backspace_restore_enabled=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"save undo without current1 raising", "raised Error no current1 |",
		"save undo without commit1 raising", "raised Error no commit1 |",
		"save undo without menu1 raising", "0 editor closed BackspaceRestoreEnabled=0 RepeatEnabled=1" . P.Plain . "backspace_restore_enabled=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"save undo, a text for an answer", "0 editor closed BackspaceRestoreEnabled=0 RepeatEnabled=1" . P.Plain . "backspace_restore_enabled=0},shortcuts={}} | current plan(c.toml,the Backspace undo toggle,[{Key='backspace_restore_enabled',Section='hotstrings',Value=0}],0) commit",
		"save undo in the desired state", "1 editor closed BackspaceRestoreEnabled=0 RepeatEnabled=1" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | current plan(c.toml,the Backspace undo toggle,['desired','hotstrings.backspace_restore_enabled',0,''],0) commit published I<hotstrings.backspace_restore_enabled set to 0.> menu",
		"save undo in a hurry", "'1 critical 7' editor closed BackspaceRestoreEnabled=0 RepeatEnabled=1" . P.Plain . "backspace_restore_enabled=0},shortcuts={}} | current! plan(c.toml,the Backspace undo toggle,[{Key='backspace_restore_enabled',Section='hotstrings',Value=0}],0) commit I<hotstrings.backspace_restore_enabled set to 0.> menu",
		"save undo without the settings", "1 editor closed BackspaceRestoreEnabled=0 RepeatEnabled=1 key ★ {} | current plan(c.toml,the Backspace undo toggle,[{Key='backspace_restore_enabled',Section='hotstrings',Value=0}],0) commit I<hotstrings.backspace_restore_enabled set to 0.> menu",
		"save undo with callbacks", "1 editor closed BackspaceRestoreEnabled=0 RepeatEnabled=1" . P.Plain . "backspace_restore_enabled=0},shortcuts={}} | current plan(c.toml,the Backspace undo toggle,[{Key='backspace_restore_enabled',Section='hotstrings',Value=0}],1) commit I<hotstrings.backspace_restore_enabled set to 0.> mine",
		"save undo refused, with callbacks", "0" . P.Untouched . " current plan(c.toml,the Backspace undo toggle,[{Key='backspace_restore_enabled',Section='hotstrings',Value=0}],function) commit told ['text','options']",
		"save undo, its callback refused", "0 editor closed BackspaceRestoreEnabled=0 RepeatEnabled=1" . P.Plain . "backspace_restore_enabled=0},shortcuts={}} | current plan(c.toml,the Backspace undo toggle,[{Key='backspace_restore_enabled',Section='hotstrings',Value=0}],0) commit I<hotstrings.backspace_restore_enabled set to 0.> mine E<Post-commit tray rebuild" . P.Malformed,
		"save undo window", "1 editor closed BackspaceRestoreWindowMs=700 RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms=700},shortcuts={}} | valid(700) check(entry of hotstrings.backspace_restore_window_ms,700) plan(c.toml,the Backspace undo window,[{Key='backspace_restore_window_ms',Section='hotstrings',Value=700}],0) commit I<hotstrings.backspace_restore_window_ms set to 700.> menu",
		"save undo window without valid1", "0" . P.Untouched . " E<Refused Backspace undo window: not a whole number of milliseconds within its declared range.>",
		"save undo window without check1", "0" . P.Untouched . " E<Refused Backspace undo window: not a whole number of milliseconds within its declared range.>",
		"save undo window without commit1", "0" . P.Untouched . P.Unsaved,
		"save undo window without menu1", "0 editor closed BackspaceRestoreWindowMs=700 RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms=700},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"save undo window without valid1 raising", "raised Error no valid1 |",
		"save undo window without check1 raising", "raised Error no check1 |",
		"save undo window without commit1 raising", "raised Error no commit1 |",
		"save undo window without menu1 raising", "0 editor closed BackspaceRestoreWindowMs=700 RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms=700},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"save undo window, a text for an answer", "0 editor closed BackspaceRestoreWindowMs=700 RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms=700},shortcuts={}} | valid(700) check(entry of hotstrings.backspace_restore_window_ms,700) plan(c.toml,the Backspace undo window,[{Key='backspace_restore_window_ms',Section='hotstrings',Value=700}],0) commit",
		"save undo window in the desired state", "1 editor closed BackspaceRestoreWindowMs=700 RepeatEnabled=1" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | valid(700) check(entry of hotstrings.backspace_restore_window_ms,700) plan(c.toml,the Backspace undo window,['desired','hotstrings.backspace_restore_window_ms',700,''],0) commit published I<hotstrings.backspace_restore_window_ms set to 700.> menu",
		"save undo window in a hurry", "'1 critical 7' editor closed BackspaceRestoreWindowMs=700 RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms=700},shortcuts={}} | valid(700)! check(entry of hotstrings.backspace_restore_window_ms,700)! plan(c.toml,the Backspace undo window,[{Key='backspace_restore_window_ms',Section='hotstrings',Value=700}],0) commit I<hotstrings.backspace_restore_window_ms set to 700.> menu",
		"save undo window without the settings", "1 editor closed BackspaceRestoreWindowMs=700 RepeatEnabled=1 key ★ {} | valid(700) check(entry of hotstrings.backspace_restore_window_ms,700) plan(c.toml,the Backspace undo window,[{Key='backspace_restore_window_ms',Section='hotstrings',Value=700}],0) commit I<hotstrings.backspace_restore_window_ms set to 700.> menu",
		"save undo window with callbacks", "1 editor closed BackspaceRestoreWindowMs=700 RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms=700},shortcuts={}} | valid(700) check(entry of hotstrings.backspace_restore_window_ms,700) plan(c.toml,the Backspace undo window,[{Key='backspace_restore_window_ms',Section='hotstrings',Value=700}],1) commit I<hotstrings.backspace_restore_window_ms set to 700.> mine",
		"save undo window refused, with callbacks", "0" . P.Untouched . " valid(700) check(entry of hotstrings.backspace_restore_window_ms,700) plan(c.toml,the Backspace undo window,[{Key='backspace_restore_window_ms',Section='hotstrings',Value=700}],function) commit told ['text','options']",
		"save undo window, its callback refused", "0 editor closed BackspaceRestoreWindowMs=700 RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms=700},shortcuts={}} | valid(700) check(entry of hotstrings.backspace_restore_window_ms,700) plan(c.toml,the Backspace undo window,[{Key='backspace_restore_window_ms',Section='hotstrings',Value=700}],0) commit I<hotstrings.backspace_restore_window_ms set to 700.> mine E<Post-commit tray rebuild" . P.Malformed,
		"save the repeat key from off", "1 editor closed RepeatEnabled=1" . P.Plain . "repeat_key_enabled=1},shortcuts={}} | plan(c.toml,the repeat-key toggle,[{Key='repeat_key_enabled',Section='hotstrings',Value=1}],0) commit generation projection menu",
		"save the magic key without a window", "1 editor closed RepeatEnabled=1 key k {hotstrings={trigger_char='k'},shortcuts={}} | plan(c.toml,the magic key,[{Key='trigger_char',Section='hotstrings',Value='k'}],0) commit reload"]
}

; The free values and the preview switches.
_SettingEditorStep_Asks() {
	P := SettingEditorStepPiece
	return ["ask idle", "1 editor closed IdleResetSeconds='4!' RepeatEnabled=1" . P.Plain . "idle_reset_seconds='4!'},shortcuts={}} |" . P.AskIdle . " parse(entry of hotstrings.idle_reset_seconds,4,default of hotstrings.idle_reset_seconds) valid(4!) check(entry of hotstrings.idle_reset_seconds,4!) plan(c.toml,the idle-reset delay,[{Key='idle_reset_seconds',Section='hotstrings',Value='4!'}],0) commit I<hotstrings.idle_reset_seconds set to 4!.> menu",
		"ask idle without input1", "0" . P.Untouched,
		"ask idle without parse1", "0" . P.Untouched . " refusal(hotstrings.idle_reset_seconds,{ok=0,value='4!'},4)",
		"ask idle without valid1", "0" . P.Untouched . " E<Refused idle-reset delay: not a number of seconds within its declared range.>",
		"ask idle without check1", "0" . P.Untouched . " E<Refused idle-reset delay: not a number of seconds within its declared range.>",
		"ask idle without commit1", "0" . P.Untouched . P.Unsaved,
		"ask idle without menu1", "0 editor closed IdleResetSeconds='4!' RepeatEnabled=1" . P.Plain . "idle_reset_seconds='4!'},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"ask idle without input1 raising", "raised Error no input1 |",
		"ask idle without parse1 raising", "raised Error no parse1 |",
		"ask idle without valid1 raising", "raised Error no valid1 |",
		"ask idle without check1 raising", "raised Error no check1 |",
		"ask idle without commit1 raising", "raised Error no commit1 |",
		"ask idle without menu1 raising", "0 editor closed IdleResetSeconds='4!' RepeatEnabled=1" . P.Plain . "idle_reset_seconds='4!'},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"ask idle cancelled", "0" . P.Untouched . P.AskIdle,
		"ask idle in a hurry", "'1 critical 7' editor closed IdleResetSeconds='4!' RepeatEnabled=1" . P.Plain . "idle_reset_seconds='4!'},shortcuts={}} |" . P.AskIdle . " parse(entry of hotstrings.idle_reset_seconds,4,default of hotstrings.idle_reset_seconds) valid(4!) check(entry of hotstrings.idle_reset_seconds,4!) plan(c.toml,the idle-reset delay,[{Key='idle_reset_seconds',Section='hotstrings',Value='4!'}],0) commit I<hotstrings.idle_reset_seconds set to 4!.> menu",
		"ask idle with callbacks", "1 editor closed IdleResetSeconds='9!' RepeatEnabled=1" . P.Plain . "idle_reset_seconds='9!'},shortcuts={}} | asked ['menu.hotstrings.idle_reset_prompt','menu.hotstrings.idle_reset_title','w380 h150','#2.5'] parse(entry of hotstrings.idle_reset_seconds,9,default of hotstrings.idle_reset_seconds) valid(9!) check(entry of hotstrings.idle_reset_seconds,9!) plan(c.toml,the idle-reset delay,[{Key='idle_reset_seconds',Section='hotstrings',Value='9!'}],1) commit I<hotstrings.idle_reset_seconds set to 9!.> mine",
		"ask idle refused, with callbacks", "0" . P.Untouched . P.AskIdle . " parse(entry of hotstrings.idle_reset_seconds,4,default of hotstrings.idle_reset_seconds) W<Invalid idle-reset delay typed — ignored.> told ['parts of entry of hotstrings.idle_reset_seconds?','Icon!']",
		"ask undo window", "1 editor closed BackspaceRestoreWindowMs='4!' RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms='4!'},shortcuts={}} |" . P.AskUndo . " parse(entry of hotstrings.backspace_restore_window_ms,4,default of hotstrings.backspace_restore_window_ms) valid(4!) check(entry of hotstrings.backspace_restore_window_ms,4!) plan(c.toml,the Backspace undo window,[{Key='backspace_restore_window_ms',Section='hotstrings',Value='4!'}],0) commit I<hotstrings.backspace_restore_window_ms set to 4!.> menu",
		"ask undo window without input1", "0" . P.Untouched,
		"ask undo window without parse1", "0" . P.Untouched . " refusal(hotstrings.backspace_restore_window_ms,{ok=0,value='4!'},4)",
		"ask undo window without valid1", "0" . P.Untouched . " E<Refused Backspace undo window: not a whole number of milliseconds within its declared range.>",
		"ask undo window without check1", "0" . P.Untouched . " E<Refused Backspace undo window: not a whole number of milliseconds within its declared range.>",
		"ask undo window without commit1", "0" . P.Untouched . P.Unsaved,
		"ask undo window without menu1", "0 editor closed BackspaceRestoreWindowMs='4!' RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms='4!'},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"ask undo window without input1 raising", "raised Error no input1 |",
		"ask undo window without parse1 raising", "raised Error no parse1 |",
		"ask undo window without valid1 raising", "raised Error no valid1 |",
		"ask undo window without check1 raising", "raised Error no check1 |",
		"ask undo window without commit1 raising", "raised Error no commit1 |",
		"ask undo window without menu1 raising", "0 editor closed BackspaceRestoreWindowMs='4!' RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms='4!'},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"ask undo window cancelled", "0" . P.Untouched . P.AskUndo,
		"ask undo window in a hurry", "'1 critical 7' editor closed BackspaceRestoreWindowMs='4!' RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms='4!'},shortcuts={}} |" . P.AskUndo . " parse(entry of hotstrings.backspace_restore_window_ms,4,default of hotstrings.backspace_restore_window_ms) valid(4!) check(entry of hotstrings.backspace_restore_window_ms,4!) plan(c.toml,the Backspace undo window,[{Key='backspace_restore_window_ms',Section='hotstrings',Value='4!'}],0) commit I<hotstrings.backspace_restore_window_ms set to 4!.> menu",
		"ask undo window with callbacks", "1 editor closed BackspaceRestoreWindowMs='9!' RepeatEnabled=1" . P.Plain . "backspace_restore_window_ms='9!'},shortcuts={}} | asked ['menu.hotstrings.backspace_restore_window_prompt','menu.hotstrings.backspace_restore_window_title','w380 h170','#900'] parse(entry of hotstrings.backspace_restore_window_ms,9,default of hotstrings.backspace_restore_window_ms) valid(9!) check(entry of hotstrings.backspace_restore_window_ms,9!) plan(c.toml,the Backspace undo window,[{Key='backspace_restore_window_ms',Section='hotstrings',Value='9!'}],1) commit I<hotstrings.backspace_restore_window_ms set to 9!.> mine",
		"ask undo window refused, with callbacks", "0" . P.Untouched . P.AskUndo . " parse(entry of hotstrings.backspace_restore_window_ms,4,default of hotstrings.backspace_restore_window_ms) W<Invalid Backspace undo window typed — ignored.> told ['parts of entry of hotstrings.backspace_restore_window_ms?','Icon!']",
		"switch preview_star_enabled", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_star_enabled=0},shortcuts={}} | current(preview_star_enabled) plan(c.toml,the preview_star_enabled toggle,[{Key='preview_star_enabled',Section='hotstrings',Value=0}],0) commit switch(preview_star_enabled,0) I<hotstrings.preview_star_enabled set to 0.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_star,0)",
		"switch on preview_star_enabled", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_star_enabled=1},shortcuts={}} | current(preview_star_enabled) plan(c.toml,the preview_star_enabled toggle,[{Key='preview_star_enabled',Section='hotstrings',Value=1}],0) commit switch(preview_star_enabled,1) I<hotstrings.preview_star_enabled set to 1.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_star,1)",
		"switch preview_autocorrect_enabled", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_autocorrect_enabled=0},shortcuts={}} | current(preview_autocorrect_enabled) plan(c.toml,the preview_autocorrect_enabled toggle,[{Key='preview_autocorrect_enabled',Section='hotstrings',Value=0}],0) commit switch(preview_autocorrect_enabled,0) I<hotstrings.preview_autocorrect_enabled set to 0.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_autocorrect,0)",
		"switch on preview_autocorrect_enabled", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_autocorrect_enabled=1},shortcuts={}} | current(preview_autocorrect_enabled) plan(c.toml,the preview_autocorrect_enabled toggle,[{Key='preview_autocorrect_enabled',Section='hotstrings',Value=1}],0) commit switch(preview_autocorrect_enabled,1) I<hotstrings.preview_autocorrect_enabled set to 1.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_autocorrect,1)",
		"switch preview_ai_enabled", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_ai_enabled=0},shortcuts={}} | current(preview_ai_enabled) plan(c.toml,the preview_ai_enabled toggle,[{Key='preview_ai_enabled',Section='hotstrings',Value=0}],0) commit switch(preview_ai_enabled,0) I<hotstrings.preview_ai_enabled set to 0.> menu hide(PreviewSwitch,1) cancel timer notify(menu.hotstrings.notify_bubble_ai,0)",
		"switch on preview_ai_enabled", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_ai_enabled=1},shortcuts={}} | current(preview_ai_enabled) plan(c.toml,the preview_ai_enabled toggle,[{Key='preview_ai_enabled',Section='hotstrings',Value=1}],0) commit switch(preview_ai_enabled,1) I<hotstrings.preview_ai_enabled set to 1.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_ai,1)",
		"switch preview_colored_tooltips", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_colored_tooltips=0},shortcuts={}} | current(preview_colored_tooltips) plan(c.toml,the preview_colored_tooltips toggle,[{Key='preview_colored_tooltips',Section='hotstrings',Value=0}],0) commit switch(preview_colored_tooltips,0) I<hotstrings.preview_colored_tooltips set to 0.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_colored,0)",
		"switch on preview_colored_tooltips", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_colored_tooltips=1},shortcuts={}} | current(preview_colored_tooltips) plan(c.toml,the preview_colored_tooltips toggle,[{Key='preview_colored_tooltips',Section='hotstrings',Value=1}],0) commit switch(preview_colored_tooltips,1) I<hotstrings.preview_colored_tooltips set to 1.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_colored,1)",
		"switch preview_category_glyphs", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_category_glyphs=0},shortcuts={}} | current(preview_category_glyphs) plan(c.toml,the preview_category_glyphs toggle,[{Key='preview_category_glyphs',Section='hotstrings',Value=0}],0) commit switch(preview_category_glyphs,0) I<hotstrings.preview_category_glyphs set to 0.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_glyphs,0)",
		"switch on preview_category_glyphs", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_category_glyphs=1},shortcuts={}} | current(preview_category_glyphs) plan(c.toml,the preview_category_glyphs toggle,[{Key='preview_category_glyphs',Section='hotstrings',Value=1}],0) commit switch(preview_category_glyphs,1) I<hotstrings.preview_category_glyphs set to 1.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_glyphs,1)",
		"switch preview_announcements", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_announcements=0},shortcuts={}} | current(preview_announcements) plan(c.toml,the preview_announcements toggle,[{Key='preview_announcements',Section='hotstrings',Value=0}],0) commit switch(preview_announcements,0) I<hotstrings.preview_announcements set to 0.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_announcements,0)",
		"switch on preview_announcements", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_announcements=1},shortcuts={}} | current(preview_announcements) plan(c.toml,the preview_announcements toggle,[{Key='preview_announcements',Section='hotstrings',Value=1}],0) commit switch(preview_announcements,1) I<hotstrings.preview_announcements set to 1.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_announcements,1)",
		"switch preview_other", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_other=0},shortcuts={}} | current(preview_other) plan(c.toml,the preview_other toggle,[{Key='preview_other',Section='hotstrings',Value=0}],0) commit switch(preview_other,0) I<hotstrings.preview_other set to 0.> menu hide(PreviewSwitch,1)",
		"switch on preview_other", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_other=1},shortcuts={}} | current(preview_other) plan(c.toml,the preview_other toggle,[{Key='preview_other',Section='hotstrings',Value=1}],0) commit switch(preview_other,1) I<hotstrings.preview_other set to 1.> menu hide(PreviewSwitch,1)",
		"switch other", "0" . P.Untouched . " E<Refused unknown preview switch.>",
		"switch on other", "0" . P.Untouched . " E<Refused unknown preview switch.>",
		"switch refused", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_ai_enabled=0},shortcuts={}} | current(preview_ai_enabled) plan(c.toml,the preview_ai_enabled toggle,[{Key='preview_ai_enabled',Section='hotstrings',Value=0}],0) commit switch(preview_ai_enabled,0) I<hotstrings.preview_ai_enabled set to 0.> menu hide(PreviewSwitch,1) cancel timer notify(menu.hotstrings.notify_bubble_ai,0)",
		"switch refused without current1", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_ai_enabled=1},shortcuts={}} | plan(c.toml,the preview_ai_enabled toggle,[{Key='preview_ai_enabled',Section='hotstrings',Value=1}],0) commit switch(preview_ai_enabled,1) I<hotstrings.preview_ai_enabled set to 1.> menu hide(PreviewSwitch,1) notify(menu.hotstrings.notify_bubble_ai,1)",
		"switch refused without commit1", "0" . P.Untouched . P.Unsaved . " current(preview_ai_enabled)",
		"switch refused without menu1", "0 editor closed RepeatEnabled=1" . P.Plain . "preview_ai_enabled=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed . " current(preview_ai_enabled) hide(PreviewSwitch,1) cancel timer",
		"switch refused without current1 raising", "raised Error no current1 |",
		"switch refused without commit1 raising", "raised Error no commit1 |",
		"switch refused without menu1 raising", "0 editor closed RepeatEnabled=1" . P.Plain . "preview_ai_enabled=0},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.> current(preview_ai_enabled) hide(PreviewSwitch,1) cancel timer",
		"switch with callbacks", "1 editor closed RepeatEnabled=1" . P.Plain . "preview_ai_enabled=0},shortcuts={}} | current(preview_ai_enabled) plan(c.toml,the preview_ai_enabled toggle,[{Key='preview_ai_enabled',Section='hotstrings',Value=0}],1) commit switch(preview_ai_enabled,0) I<hotstrings.preview_ai_enabled set to 0.> mine hide(PreviewSwitch,1) cancel timer notify(menu.hotstrings.notify_bubble_ai,0)"]
}

; The personal information, and the link's window.
_SettingEditorStep_Others() {
	P := SettingEditorStepPiece
	return ["publish the repeat key without its engine", "1 editor closed RepeatEnabled=1" . P.Plain . "repeat_key_enabled=1},shortcuts={}} |",
		"publish the wanted repeat key without its engine", "'live' editor closed RepeatEnabled='live'" . P.Plain . "repeat_key_enabled='live'}} | published",
		"save failure", "0" . P.Untouched . " box(dialog.personal_info.save_failed,dialog.personal_info.save_failed_title,Iconx)",
		"save failure without box1", "0" . P.Untouched,
		"save failure without box1 raising", "0" . P.Untouched . " E<Could not display the personal-information save failure: no box1.>",
		"save failure told", "0" . P.Untouched . " told ['dialog.personal_info.save_failed','Iconx']",
		"personal information", "1" . P.Untouched . " page",
		"personal information refused", "0" . P.Untouched . " page refuse(personal information editor,no runtime)",
		"link window", "'11'" . P.Untouched . P.Link . ") window.add(Button,w100 Center,button.ok) show(Center) destroy(window) destroy(window)",
		"link window of a link", "'11' editor closed RepeatEnabled=1" . P.Plain . "},shortcuts={chatgpt_url='https://a'}} |" . P.Link . "https://a) window.add(Button,w100 Center,button.ok) show(Center) destroy(window) destroy(window)",
		"link window without the settings", "'' editor closed RepeatEnabled=1 key ★ {} |" . P.Link . ") window.add(Button,w100 Center,button.ok) show(Center)",
		"link clicked", "1 editor closed RepeatEnabled=1" . P.Plain . "},shortcuts={chatgpt_url='https://b!'}} |" . P.Link . "https://a) window.add(Button,w100 Center,button.ok) show(Center) destroy(window) destroy(window) parse(entry of shortcuts.chatgpt_url,https://b,none) plan(c.toml,the ChatGPT link,[{Key='chatgpt_url',Section='shortcuts',Value='https://b!'}],0) commit reload destroy(window)"]
}

; A toggle of the hotstrings that starts on: its engine value, its key and its name in the log of the save.
_SettingEditorStep_Toggle(Name, Engine, Key, What) {
	P := SettingEditorStepPiece
	Save := "save " . Name
	Left := (Value) => " editor closed " . Engine . "=" . Value . " RepeatEnabled=1" . P.Plain . Key . "=" . Value . "},shortcuts={}} |"
	Plan := (Value, Writer := 0) => " plan(c.toml," . What . ",[{Key='" . Key . "',Section='hotstrings',Value=" . Value . "}]," . Writer . ") commit"
	Logged := (Value) => " I<hotstrings." . Key . " set to " . Value . ".>"
	return [Save, "1" . Left(0) . " current" . Plan(0) . Logged(0) . " menu",
		Save . " without current1", "1" . Left(1) . Plan(1) . Logged(1) . " menu",
		Save . " without commit1", "0" . P.Untouched . P.Unsaved,
		Save . " without menu1", "0" . Left(0) . " E<Post-commit tray rebuild" . P.Malformed,
		Save . " without current1 raising", "raised Error no current1 |",
		Save . " without commit1 raising", "raised Error no commit1 |",
		Save . " without menu1 raising", "0" . Left(0) . " E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		Save . ", a text for an answer", "0" . Left(0) . " current" . Plan(0),
		Save . " in the desired state", "1 editor closed " . Engine . "=0 RepeatEnabled=1" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | current plan(c.toml,"
			. What . ",['desired','hotstrings." . Key . "',0,''],0) commit published" . Logged(0) . " menu",
		Save . " in a hurry", "'1 critical 7'" . Left(0) . " current!" . Plan(0) . Logged(0) . " menu",
		Save . " without the settings", "1 editor closed " . Engine . "=0 RepeatEnabled=1 key ★ {} | current" . Plan(0) . Logged(0) . " menu",
		Save . " with callbacks", "1" . Left(0) . " current" . Plan(0, 1) . Logged(0) . " mine",
		Save . " refused, with callbacks", "0" . P.Untouched . " current" . Plan(0, "function") . " told ['text','options']",
		Save . ", its callback refused", "0" . Left(0) . " current" . Plan(0) . Logged(0) . " mine E<Post-commit tray rebuild" . P.Malformed]
}

; A setting with several answers, saved as Value: every refusal, then each other way.
_SettingEditorStep_Answer(Name, Engine, Key, Value, What, Refusal) {
	P := SettingEditorStepPiece
	return ["save " . Name, "1 editor closed " . Engine . "='" . Value . "' RepeatEnabled=1" . P.Plain . Key . "='" . Value . "'},shortcuts={}} | valid(" . Value . ") plan(c.toml," . What . ",[{Key='" . Key . "',Section='hotstrings',Value='" . Value . "'}],0) commit I<hotstrings." . Key . " set to " . Value . ".> menu",
		"save " . Name . " without valid1", "0" . P.Untouched . " E<" . Refusal . ">",
		"save " . Name . " without commit1", "0" . P.Untouched . P.Unsaved,
		"save " . Name . " without menu1", "0 editor closed " . Engine . "='" . Value . "' RepeatEnabled=1" . P.Plain . Key . "='" . Value . "'},shortcuts={}} | E<Post-commit tray rebuild" . P.Malformed,
		"save " . Name . " without valid1 raising", "raised Error no valid1 |",
		"save " . Name . " without commit1 raising", "raised Error no commit1 |",
		"save " . Name . " without menu1 raising", "0 editor closed " . Engine . "='" . Value . "' RepeatEnabled=1" . P.Plain . Key . "='" . Value . "'},shortcuts={}} | E<Post-commit tray rebuild" . P.Failed . "menu1.>",
		"save " . Name . ", a text for an answer", "0 editor closed " . Engine . "='" . Value . "' RepeatEnabled=1" . P.Plain . Key . "='" . Value . "'},shortcuts={}} | valid(" . Value . ") plan(c.toml," . What . ",[{Key='" . Key . "',Section='hotstrings',Value='" . Value . "'}],0) commit",
		"save " . Name . " in the desired state", "1 editor closed " . Engine . "='" . Value . "' RepeatEnabled=1" . P.Plain . "repeat_key_enabled='live'},shortcuts={}} | valid(" . Value . ") plan(c.toml," . What . ",['desired','hotstrings." . Key . "','" . Value . "',''],0) commit published I<hotstrings." . Key . " set to " . Value . ".> menu",
		"save " . Name . " in a hurry", "'1 critical 7' editor closed " . Engine . "='" . Value . "' RepeatEnabled=1" . P.Plain . Key . "='" . Value . "'},shortcuts={}} | valid(" . Value . ")! plan(c.toml," . What . ",[{Key='" . Key . "',Section='hotstrings',Value='" . Value . "'}],0) commit I<hotstrings." . Key . " set to " . Value . ".> menu",
		"save " . Name . " without the settings", "1 editor closed " . Engine . "='" . Value . "' RepeatEnabled=1 key ★ {} | valid(" . Value . ") plan(c.toml," . What . ",[{Key='" . Key . "',Section='hotstrings',Value='" . Value . "'}],0) commit I<hotstrings." . Key . " set to " . Value . ".> menu",
		"save " . Name . " with callbacks", "1 editor closed " . Engine . "='" . Value . "' RepeatEnabled=1" . P.Plain . Key . "='" . Value . "'},shortcuts={}} | valid(" . Value . ") plan(c.toml," . What . ",[{Key='" . Key . "',Section='hotstrings',Value='" . Value . "'}],1) commit I<hotstrings." . Key . " set to " . Value . ".> mine",
		"save " . Name . " refused, with callbacks", "0" . P.Untouched . " valid(" . Value . ") plan(c.toml," . What . ",[{Key='" . Key . "',Section='hotstrings',Value='" . Value . "'}],function) commit told ['text','options']",
		"save " . Name . ", its callback refused", "0 editor closed " . Engine . "='" . Value . "' RepeatEnabled=1" . P.Plain . Key . "='" . Value . "'},shortcuts={}} | valid(" . Value . ") plan(c.toml," . What . ",[{Key='" . Key . "',Section='hotstrings',Value='" . Value . "'}],0) commit I<hotstrings." . Key . " set to " . Value . ".> mine E<Post-commit tray rebuild" . P.Malformed]
}

_SettingEditorStep_All() {
	Expected := _SettingEditorStep_MagicKey()
	Expected.Push(_SettingEditorStep_Saves1()*)
	Expected.Push(_SettingEditorStep_Saves2()*)
	Expected.Push(_SettingEditorStep_Saves3()*)
	Expected.Push(_SettingEditorStep_Toggle("space", "MagicKeySpaceEnabled", "magic_key_space_enabled", "the magic key space toggle")*)
	Expected.Push(_SettingEditorStep_Answer("reminder", "ReminderMode", "reminder_mode", "strict", "the hotstring reminder",
		"Refused reminder mode: not off, reminder or strict.")*)
	Expected.Push(_SettingEditorStep_Answer("sums", "TypedSums", "typed_sums", "write", "the answer after an equals sign",
		"Refused typed_sums: not offer, write or off.")*)
	Expected.Push(_SettingEditorStep_Asks()*)
	Expected.Push(_SettingEditorStep_Others()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\ui\setting_editors_body.ahk"))
}
Test("setting editors: a refused step leaves the live settings with what is saved (setting-editors-steps)", _SettingEditorStep_All)
