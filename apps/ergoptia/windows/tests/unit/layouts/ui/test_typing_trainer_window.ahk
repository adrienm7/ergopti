; tests/unit/layouts/ui/test_typing_trainer_window.ahk

; ==============================================================================
; MODULE: Typing Trainer Window (Windows)
; DESCRIPTION:
; The typing trainer's window (layouts/ui/typing_trainer_window.ahk): the tray
; root's row opens it, its page receives the layout in use and the corpus
; text reader on ready, and its two corpus messages reach the Studio's own
; handlers while every other action is refused, as on macOS and Linux.
; ==============================================================================

#Requires AutoHotkey v2.0





; The page receives the layout in use, or "" for the system's, and the corpus
; text reader as a JSON true (the page tests it with ===).
_TTW_InitData() {
	AssertEqual('{"corpus_text":true,"layout":"bepo"}',
		_LayMgrWeb_Json(TypingTrainer_InitData("bepo")))
	AssertEqual('{"corpus_text":true,"layout":""}', _LayMgrWeb_Json(TypingTrainer_InitData("")))
	AssertThrows(() => TypingTrainer_InitData(0), "a layout id that is not a string is refused")
	; The ready answer pushes them, with the layout typing uses now, to that host.
	Scripts := []
	Host := {}
	Host.DefineProp("Eval", {Call: (Self, Js) => Scripts.Push(Js)})
	Host.Controller := _TTW_FocusController()
	_TypingTrainer_OnReady(Host, (H) => false)
	AssertEqual(1, Scripts.Length, "one script answers the ready")
	AssertEqual("if(window.initData)window.initData("
		. _LayMgrWeb_Json(TypingTrainer_InitData(LayoutManager_ActiveId())) . ")", Scripts[1])
}
Test("Typing trainer window: the page receives the layout in use on ready (typing-trainer-init)",
	_TTW_InitData)

; A controller that counts the keyboard focus it is given.
_TTW_FocusController() {
	Controller := {Moves: []}
	Controller.DefineProp("MoveFocus", {Call: (Self, Reason) => Self.Moves.Push(Reason)})
	return Controller
}

; Typing starts at once: the ready page of the active window takes the keyboard
; (a programmatic MoveFocus), so the field the page focuses receives the keys;
; a window the user left during the load keeps it where the user went.
_TTW_ReadyTakesFocus() {
	global WEBVIEW_MOVE_FOCUS_PROGRAMMATIC
	Host := {}
	Host.DefineProp("Eval", {Call: (Self, Js) => true})
	Host.Controller := _TTW_FocusController()
	Asked := []
	_TypingTrainer_OnReady(Host, (H) => (Asked.Push(H), true))
	AssertEqual(1, Asked.Length, "the ready asks whether its window is active")
	AssertTrue(Asked[1] == Host, "about its own window")
	AssertEqual(1, Host.Controller.Moves.Length, "the active window's page takes the keyboard")
	AssertEqual(WEBVIEW_MOVE_FOCUS_PROGRAMMATIC, Host.Controller.Moves[1])
	Host.Controller := _TTW_FocusController()
	_TypingTrainer_OnReady(Host, (H) => false)
	AssertEqual(0, Host.Controller.Moves.Length, "an inactive window leaves the keyboard alone")
	; Without its own check, an unshown host reads as inactive.
	Host.Gui := 0
	_TypingTrainer_OnReady(Host)
	AssertEqual(0, Host.Controller.Moves.Length, "a host without its window takes nothing")
}
Test("Typing trainer window: the ready page of the active window takes the keyboard (typing-trainer-focus)",
	_TTW_ReadyTakesFocus)

; A built-in corpus's tables run in the page through the Studio's handler.
_TTW_CorpusRoutes() {
	Script := 'var LAYOUT_ANALYSIS_CORPORA = {};'
	Files := Map("C:\shared\ui\layout_analysis\_generated\corpus_fr_swann.js", Script)
	Events := []
	Deps := Map("shared_dir", "C:\shared",
		"studio_ports", Map("exists", (Path) => Files.Has(Path),
			"read", (Path, MaxBytes) => Files.Has(Path) ? Files[Path] : false),
		"run_script", (Text, OnResult) => (Events.Push("run " . Text), OnResult.Call(true, "true")),
		"push", (Name, Payload) => (Events.Push(Name . " " . _LayMgrWeb_Json(Payload)), true))
	AssertTrue(TypingTrainer_HandleMessage(Map("action", "studio_corpus", "request", 1, "id", "fr_swann"), Deps))
	AssertEqual(2, Events.Length, "the tables run, then the page is answered")
	AssertEqual("run " . Script . "`n;true", Events[1])
	AssertEqual('studioCorpus {"ok":true,"request":1}', Events[2])
}
Test("Typing trainer window: a built-in corpus's tables run in the page (typing-trainer-corpus)",
	_TTW_CorpusRoutes)

; A built-in corpus text is answered as base64 through the Studio's handler.
_TTW_CorpusTextRoutes() {
	Pushed := []
	Reader(Settings, Text, OnDone) => OnDone.Call(true, "TG9uZ3RlbXBz")
	Deps := Map("read_corpus_text", Reader,
		"push", (Name, Payload) => (Pushed.Push(Name . " " . _LayMgrWeb_Json(Payload)), true))
	; The page sends no refresh field: a missing one reads as false.
	AssertTrue(TypingTrainer_HandleMessage(Map("action", "studio_corpus_text", "request", 2,
		"path", "corpus/original/fr/swann.txt", "sha256", Format("{:064}", 0), "bytes", 9), Deps))
	AssertEqual(1, Pushed.Length)
	AssertEqual('studioCorpusText {"data":"TG9uZ3RlbXBz","ok":true,"request":2}', Pushed[1])
}
Test("Typing trainer window: a built-in corpus text is read for the page (typing-trainer-corpus-text)",
	_TTW_CorpusTextRoutes)

; Only the two corpus actions are admitted: the Studio's other actions save,
; install and emulate, which the trainer must never reach.
_TTW_RefusesOtherActions() {
	Pushed := []
	Deps := Map("shared_dir", "C:\shared",
		"run_script", (Text, OnResult) => (Pushed.Push("run"), true),
		"push", (Name, Payload) => (Pushed.Push(Name), true))
	for Payload in [Map("action", "studio_layout_save", "request", 1), Map("action", "composer_save"),
			Map("action", "source_export"), Map("action", "close"), Map("action", "ready"),
			Map("action", 1), Map("request", 1), "studio_corpus"]
		AssertFalse(TypingTrainer_HandleMessage(Payload, Deps), "an action outside the allowlist is refused")
	AssertEqual(0, Pushed.Length, "a refused message runs and answers nothing")
	AssertEqual(2, TYPING_TRAINER_WINDOW_ACTIONS.Count, "the page sends two actions")
}
Test("Typing trainer window: every other page action is refused (typing-trainer-allowlist)",
	_TTW_RefusesOtherActions)

; The tray root stages one command row that opens the trainer, live while paused.
_TTW_MenuRow() {
	global _TrayMenuStage
	Builders := _MI_TopLevelBuilders()
	AssertTrue(Builders.Has(MenuCommand.TYPING_TRAINER), "the tray root has a builder for the row")
	Stage := TrayMenuStage_Begin()
	try {
		Builders[MenuCommand.TYPING_TRAINER].Call()
		AssertEqual(1, Stage.Length, "the builder stages exactly one row")
		AssertEqual("action", Stage[1]["kind"], "the row is a command, registered with the startup admission")
		AssertEqual(t("menu.typing_trainer.title"), Stage[1]["label"])
		AssertTrue(HasMethod(Stage[1]["target"], "Call"), "the row runs a command")
		AssertFalse(Stage[1].Has("feature"), "the row stays live while paused (EDD-1)")
	} finally TrayMenuStage_Abort()
	AssertFalse(IsObject(_TrayMenuStage), "the stage is released")
}
Test("Typing trainer window: the tray root's row opens the trainer (typing-trainer-menu-row)",
	_TTW_MenuRow)
