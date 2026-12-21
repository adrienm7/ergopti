; layouts/ui/typing_trainer_window.ahk

; ==============================================================================
; MODULE: Typing Trainer Window (WebView2 host)
; DESCRIPTION:
; Hosts the typing trainer (_shared/ui/ergotype) in its own window, as macOS and Linux do: the tray root's row and the
; open_typing_trainer gesture and shortcut open it. The page types through the
; layout it trains on itself, so it needs nothing of the driver but the layout
; in use and the built-in corpora, which it reads with the Studio's own
; messages.
;
; FEATURES & RATIONALE:
; 1. WebViewHost singleton under the manifest id TYPING_TRAINER_APP_ID (its
;    size and virtual host come from apps.manifest.json): a second request
;    brings the open window to the front and keeps the running exercise.
; 2. On ready the page receives initData: the registry id of the layout typing
;    uses now (LayoutManager_ActiveId, "" for the system's), which the page
;    trains on when its library has it, and corpus_text, which turns on the
;    host's reader of the built-in corpus texts.
; 3. studio_corpus and studio_corpus_text are answered by the Studio's own
;    handlers (LayoutEditorWindow_StudioCorpus and
;    LayoutEditorWindow_StudioCorpusText, editor_window.ahk), so both windows
;    read a corpus through one owner; any other action is refused and logged.
; 4. The window opens while paused (RunsWhilePaused): a pause stops the
;    driver's typing, and the trainer types in its own page (EDD-1).
; 5. Typing starts at once: the ready page takes the keyboard again while its
;    window is active, so the field the page focuses receives the keys.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Contract constants =======
; =====================================
; =====================================

; The trainer's id in apps.manifest.json, which names its page folder too.
global TYPING_TRAINER_APP_ID := WindowApp.ERGOTYPE
; The only actions the page sends besides its ready, which WebViewHost answers.
global TYPING_TRAINER_WINDOW_ACTIONS := Map("studio_corpus", true, "studio_corpus_text", true)





; ==========================
; ==========================
; ======= 2/ Opening =======
; ==========================
; ==========================

/**
 * Opens the typing trainer, or brings the open one to the front: the tray
 * root's row and the open_typing_trainer action.
 * @returns {Boolean} Whether the window is shown.
 */
TypingTrainer_Open(*) {
	global TYPING_TRAINER_APP_ID
	return WebViewHost.TryOpen(TYPING_TRAINER_APP_ID, Map(
		"Title", t("typing_trainer.title"),
		"RunsWhilePaused", true,
		"OnReady", _TypingTrainer_OnReady,
		"OnMessage", _TypingTrainer_OnMessage)) ? true : false
}





; ===========================
; ===========================
; ======= 3/ Messages =======
; ===========================
; ===========================

/**
 * Builds the initData payload of the page.
 * @param {String} LayoutId - The registry id of the layout in use, "" for the system's.
 * @returns {Map} { layout, corpus_text }.
 */
TypingTrainer_InitData(LayoutId) {
	if !(LayoutId is String)
		throw TypeError("The typing trainer needs the layout id as a string.")
	return Map("layout", LayoutId, "corpus_text", LayMgrJsonBool_Of(true))
}

/**
 * Handles one message of the typing trainer page.
 * @param {Map} Payload - Decoded message.
 * @param {Map} Deps - "push" (FunctionName, Payload), "run_script" (Text,
 *   OnResult) and "shared_dir", the ports of the Studio's corpus handlers.
 * @returns {Boolean} Whether the message was accepted.
 */
TypingTrainer_HandleMessage(Payload, Deps) {
	global TYPING_TRAINER_WINDOW_ACTIONS
	if !(Payload is Map) || !(Payload.Get("action", 0) is String)
			|| !TYPING_TRAINER_WINDOW_ACTIONS.Has(Payload["action"]) {
		LoggerWarn("TypingTrainer", "Refused a typing trainer message outside the allowlist.")
		return false
	}
	if (Payload["action"] == "studio_corpus")
		return LayoutEditorWindow_StudioCorpus(Payload, Deps)
	return LayoutEditorWindow_StudioCorpusText(Payload, Deps)
}

; The ports of one window: answers go to that exact host only.
_TypingTrainer_Deps(Host) {
	global _SharedDir
	return Map(
		"push", _TypingTrainer_Push.Bind(Host),
		"run_script", (Text, OnResult) => Host.EvalForResult(Text, OnResult),
		"shared_dir", _SharedDir)
}

; Evaluates window.<Name>(Payload) in the host.
_TypingTrainer_Push(Host, Name, Payload) {
	Host.Eval("if(window." . Name . ")window." . Name . "(" . _LayMgrWeb_Json(Payload) . ")")
	return true
}

; Both native navigation and the page's own ready reach WebViewHost, which
; calls this once per page; a failure reaches the global error owner.
; WebViewHost moved the keyboard into the controller when the window opened,
; before the page existed; the page focuses its typing field once its text is
; ready, so the ready page takes the keyboard again, while its window is the
; active one only: never from a window the user went to during the load.
; IsActive is the test seam of that check (Host) => Boolean.
_TypingTrainer_OnReady(Host, IsActive := 0) {
	_TypingTrainer_Push(Host, "initData", TypingTrainer_InitData(LayoutManager_ActiveId()))
	if !IsObject(IsActive)
		IsActive := _TypingTrainer_WindowActive
	if IsActive.Call(Host)
		WebView_TakeFocus(Host.Controller)
}

; Whether the trainer's own window is the active one.
_TypingTrainer_WindowActive(Host) {
	return IsObject(Host.Gui) && WinActive("ahk_id " . Host.Gui.Hwnd) != 0
}

_TypingTrainer_OnMessage(Host, Payload) {
	TypingTrainer_HandleMessage(Payload, _TypingTrainer_Deps(Host))
}
