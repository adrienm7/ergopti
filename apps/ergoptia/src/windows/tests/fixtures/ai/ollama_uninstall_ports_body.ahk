; tests/fixtures/ai/ollama_uninstall_ports_body.ahk

; ==============================================================================
; MODULE: Ollama Uninstall Ports Child
; DESCRIPTION:
; Runs the shipped uninstall ports and menu action over recording stand-ins of
; the daemon, the model client, the dialogs and the notifier. The managed root
; is a scratch folder its parent owns; nothing real is asked, stopped or removed.
; ==============================================================================

#Requires AutoHotkey v2.0

; What each stand-in answers; a case sets what it needs.
global _LOUP_Set := 0
global _LLM_ManagedBootstrap := 0

_LOUP_Reset() {
	global _LOUP_Set, _LLM_ManagedBootstrap
	_LLM_ManagedBootstrap := 0
	_LOUP_Set := {Checking: false, Ready: true, Receipt: Map("ok", true, "names", Map("a:1", true, "b:2", true)),
		Deleted: Map(), Cancelled: true, Answers: [], Attributes: "D", Root: _LOUP_LongPath(A_Args[1]) . "\managed"}
	if DirExist(_LOUP_Set.Root)
		DirDelete(_LOUP_Set.Root, true)
}

; The uninstall compares long names, and a hosted machine gives its temporary
; folder as a short one (RUNNER~1).
_LOUP_LongPath(Folder) {
	Size := DllCall("Kernel32\GetLongPathNameW", "Str", Folder, "Ptr", 0, "UInt", 0, "UInt"), Name := Buffer(Size * 2, 0)
	if !Size || !DllCall("Kernel32\GetLongPathNameW", "Str", Folder, "Ptr", Name, "UInt", Size, "UInt")
		throw OSError(A_LastError, "GetLongPathNameW")
	return StrGet(Name)
}

LoggerInfo(Tag, Text, Values*) => _LOUP_Log("info", Tag, Text, Values)
LoggerError(Tag, Text, Values*) => _LOUP_Log("error", Tag, Text, Values)
LoggerStart(Tag, Text, Values*) => _LOUP_Log("start", Tag, Text, Values)
LoggerSuccess(Tag, Text, Values*) => _LOUP_Log("success", Tag, Text, Values)

; A failure is part of the order of the steps; every line is kept aside for the case.
global _LOUP_Lines := []
_LOUP_Log(Level, Tag, Text, Values) {
	_LOUP_Lines.Push(Level . " " . Tag . " " . Format(Text, Values*))
	if Level == "error"
		_LOCH_Note("logged error")
}

; The journal holds, since the last question, one line of this level with this text.
_LOUP_Said(Level, Needle) {
	global _LOUP_Lines
	Count := 0
	for Line in _LOUP_Lines
		Count += InStr(Line, Level . " LLM.managed ") == 1 && InStr(Line, Needle, true) > 0
	_LOUP_Lines := []
	_LOCH_Equal(1, Count, "the journal says: " . Needle)
}

LLM_Deps_IsChecking() => _LOUP_Set.Checking
LLM_Deps_IsReady() => _LOUP_Set.Ready

LLM_Deps_Cancel() {
	_LOCH_Note("cancel")
	return _LOUP_Set.Cancelled
}

LLM_OllamaListModels_Async(Done, Owner, Strict) {
	_LOCH_Note("list " . _LOCH_Show(Owner) . " " . Strict)
	Done.Call(_LOUP_Set.Receipt)
	return "listing"
}

LLM_OllamaDeleteModel_Async(Tag, Done) {
	_LOCH_Note("delete " . Tag)
	return Done.Call(_LOUP_Set.Deleted.Get(Tag, true))
}

; Wine makes no junction, so the case names the folder's attributes itself.
FileGetAttrib(Path) {
	if Path == _LOUP_Set.Root
		return _LOUP_Set.Attributes
	if InStr(Path, _LOUP_Set.Root . "\") != 1
		throw ValueError("Only the managed folder and what it holds are asked for their attributes.")
	return "N"
}

AppFoldersManagedOllamaRoot() => _LOUP_Set.Root

t(Key) => "<" . Key . ">"

Ui_MsgBox(Body, Title, Options) {
	_LOCH_Note("ask " . Body . " " . Title . " " . Options)
	return _LOUP_Set.Answers.RemoveAt(1)
}

NotifierSend(Body, Options) {
	_LOCH_Note("notify " . Body . " " . Options["title"] . " " . Options["level"] . " " . Options.Count)
	return "shown"
}

_LOUP_Done(Ok) {
	_LOCH_Note("done " . (Ok is Integer ? "" : Type(Ok) . " ") . Ok)
	return "answered " . Ok
}

_LOUP_Present() {
	_LOUP_Reset()
	Root := _LOUP_Set.Root
	_LOCH_Equal(false, LLM_OllamaManagedRuntimePresent(), "no managed folder")
	DirCreate(Root . "\versions\v1")
	_LOCH_Equal(false, LLM_OllamaManagedRuntimePresent(), "a version without its program")
	FileAppend("x", Root . "\versions\ollama.exe")
	FileAppend("x", Root . "\ollama.exe")
	DirCreate(Root . "\models\m")
	FileAppend("x", Root . "\models\m\ollama.exe")
	_LOCH_Equal(false, LLM_OllamaManagedRuntimePresent(), "a program outside a version folder")
	DirCreate(Root . "\versions\v2")
	FileAppend("x", Root . "\versions\v2\ollama.exe")
	_LOCH_Equal(true, LLM_OllamaManagedRuntimePresent(), "a published version")
}

_LOUP_Busy() {
	global _LLM_ManagedBootstrap
	_LOUP_Reset()
	Busy := _LLM_OllamaUninstallPorts()["busy"]
	_LOCH_Equal(false, Busy() ? true : false, "nothing runs")
	_LOUP_Set.Checking := true
	_LOCH_Equal(true, Busy() ? true : false, "a bootstrap runs")
	_LOUP_Set.Checking := false
	for Row in [[0, 0, false], [{}, 0, true], [0, Map(), true], [0, 1, false], [1, 0, false]] {
		_LLM_ManagedBootstrap := {PullTask: Row[1], MenuPull: Row[2]}
		_LOCH_Equal(Row[3], Busy() ? true : false, "downloads " . A_Index)
	}
}

_LOUP_DeleteModels() {
	_LOUP_Reset()
	Delete := _LLM_OllamaUninstallPorts()["delete_models"]
	_LOCH_Equal("listing", Delete(_LOUP_Done))
	_LOCH_Equal("list 0 1 | delete a:1 | delete b:2 | done 1", _LOCH_Take(), "each listed model once, in order")
	_LOUP_Said("info", "Deleted 2 model(s) of ")
	_LOUP_Set.Receipt := Map("ok", true, "names", Map())
	Delete(_LOUP_Done)
	_LOCH_Equal("list 0 1 | done 1", _LOCH_Take(), "no model to delete")
	_LOUP_Set.Ready := false
	_LOCH_Equal("answered 0", Delete(_LOUP_Done))
	_LOCH_Equal("logged error | done 0", _LOCH_Take(), "a stopped daemon is not asked")
	_LOUP_Set.Ready := true
	for Receipt in [0, [], Map(), Map("ok", false, "names", Map("a:1", true)), Map("names", Map("a:1", true)),
			Map("ok", true), Map("ok", true, "names", ["a:1"])] {
		_LOUP_Set.Receipt := Receipt
		Delete(_LOUP_Done)
		_LOCH_Equal("list 0 1 | logged error | done 0", _LOCH_Take(), "list receipt " . A_Index)
	}
	for Answer in [false, "1", 1.0, 2, ""] {
		_LOUP_Reset()
		_LOUP_Set.Deleted["a:1"] := Answer
		Delete(_LOUP_Done)
		_LOCH_Equal("list 0 1 | delete a:1 | logged error | done 0", _LOCH_Take(), "a refused deletion stops the others " . A_Index)
	}
	_LOUP_Reset()
	_LOUP_Set.Deleted["b:2"] := false
	Delete(_LOUP_Done)
	_LOCH_Equal("list 0 1 | delete a:1 | delete b:2 | logged error | done 0", _LOCH_Take())
}

_LOUP_Stop() {
	_LOUP_Reset()
	Stop := _LLM_OllamaUninstallPorts()["stop"]
	_LOCH_Equal("answered 1", Stop(_LOUP_Done))
	_LOCH_Equal("cancel | done 1", _LOCH_Take())
	for Answer in [false, "1", 1.0, 2, ""] {
		_LOUP_Set.Cancelled := Answer
		_LOCH_Equal("answered 0", Stop(_LOUP_Done))
		_LOCH_Equal("cancel | logged error | done 0", _LOCH_Take(), "cancel receipt " . A_Index)
	}
}

_LOUP_Scratch() {
	Root := _LOUP_Set.Root
	DirCreate(Root . "\versions\v1")
	DirCreate(Root . "\Models\blobs")
	FileAppend("x", Root . "\receipt.json")
	FileAppend("x", Root . "\Models\blobs\kept")
	return Root
}

_LOUP_Files() {
	_LOUP_Reset()
	Remove := _LLM_OllamaUninstallPorts()["remove_files"]
	Root := _LOUP_Set.Root
	_LOCH_Equal("answered 1", Remove(false, _LOUP_Done), "an absent folder")
	_LOCH_Equal("done 1", _LOCH_Take(), "is already uninstalled")
	_LOUP_Said("info", "folder is already absent.")
	_LOUP_Scratch()
	_LOCH_Equal("answered 1", Remove(false, _LOUP_Done))
	_LOCH_Equal("done 1", _LOCH_Take())
	_LOUP_Said("info", "files are removed (models kept).")
	_LOCH_Equal("X", FileRead(Root . "\Models\blobs\kept") == "x" ? "X" : "", "the models stay, whatever the folder's case")
	_LOCH_Equal("", FileExist(Root . "\versions") . FileExist(Root . "\receipt.json"))
	_LOCH_Equal("answered 1", Remove(true, _LOUP_Done))
	_LOCH_Equal("done 1", _LOCH_Take())
	_LOUP_Said("info", "files are removed (models removed).")
	_LOCH_Equal("", DirExist(Root), "the app folder's managed root is the default")
	; A file another program holds is reported, and what is left is not hidden.
	_LOUP_Scratch()
	Held := FileOpen(Root . "\receipt.json", "r -rwd")
	try _LOCH_Equal("answered 0", Remove(true, _LOUP_Done))
	finally Held.Close()
	_LOCH_Equal("logged error | done 0", _LOCH_Take())
	_LOCH_Equal(true, FileExist(Root . "\receipt.json") != "")
}

_LOUP_Linked() {
	_LOUP_Reset()
	Root := _LOUP_Scratch()
	_LOUP_Set.Attributes := "DL"
	_LOCH_Equal("answered 0", _LLM_OllamaUninstallRemoveFiles(true, _LOUP_Done))
	_LOCH_Equal("logged error | done 0", _LOCH_Take())
	_LOCH_Equal(true, FileExist(Root . "\receipt.json") != "" && DirExist(Root . "\versions") != "",
		"nothing behind the link is removed")
}

_LOUP_Menu() {
	First := "ask <ollama.uninstall.confirm_body> <ollama.uninstall.confirm_title> OKCancel Icon! Default2"
	Second := "ask <ollama.uninstall.models_body> <ollama.uninstall.models_title> YesNoCancel Icon? Default2"
	Success := "notify <ollama.uninstall.done> <ollama.uninstall.done_title> success 2"
	_LOUP_Reset()
	for Answer in ["Cancel", "", "Yes", "ok "] {
		_LOUP_Set.Answers := [Answer]
		_LOCH_Equal(false, LLM_Menu_OllamaUninstall(), "first answer " . A_Index)
		_LOCH_Equal(First, _LOCH_Take())
	}
	for Answer in ["Cancel", "", "OK"] {
		_LOUP_Set.Answers := ["OK", Answer]
		_LOCH_Equal(false, LLM_Menu_OllamaUninstall(), "second answer " . A_Index)
		_LOCH_Equal(First . " | " . Second, _LOCH_Take())
	}
	; The shipped ports and notifier are the defaults.
	Root := _LOUP_Scratch()
	_LOUP_Set.Answers := ["OK", "No"]
	_LOCH_Equal(true, LLM_Menu_OllamaUninstall())
	_LOCH_Equal(First . " | " . Second . " | cancel | " . Success, _LOCH_Take())
	_LOCH_Equal(true, FileExist(Root . "\Models\blobs\kept") != "")
	_LOUP_Said("start", "(models kept)…")
	_LOUP_Set.Answers := ["OK", "Yes"]
	_LOCH_Equal(true, LLM_Menu_OllamaUninstall())
	_LOUP_Said("success", "is uninstalled.")
	_LOUP_Scratch()
	_LOUP_Set.Answers := ["OK", "Yes"]
	_LOCH_Take()
	_LOCH_Equal(true, LLM_Menu_OllamaUninstall())
	_LOUP_Said("start", "(models removed)…")
	_LOCH_Equal(First . " | " . Second . " | list 0 1 | delete a:1 | delete b:2 | cancel | "
		. "notify <ollama.uninstall.done_models> <ollama.uninstall.done_title> success 2", _LOCH_Take())
	_LOCH_Equal("", DirExist(Root))
	; Each refusal is told with its own reason, and ends the sequence.
	_LOUP_Scratch()
	for Row in [["Checking", true, "busy", ""], ["Ready", false, "models", "logged error | "],
			["Cancelled", false, "stop", "list 0 1 | delete a:1 | delete b:2 | cancel | logged error | "]] {
		_LOUP_Set.%Row[1]% := Row[2]
		_LOUP_Set.Answers := ["OK", "Yes"]
		_LOCH_Equal(true, LLM_Menu_OllamaUninstall(), Row[3])
		_LOCH_Equal(First . " | " . Second . " | " . Row[4] . "logged error | notify <ollama.uninstall.reason_" . Row[3]
			. "> <ollama.uninstall.failed_title> error 2", _LOCH_Take())
		_LOUP_Set.%Row[1]% := !Row[2]
	}
	_LOCH_Equal(true, FileExist(Root . "\receipt.json") != "", "a refused uninstall removes nothing")
	_LOCH_Equal("shown", _LLM_OllamaUninstallNotify("b", "t", "info"), "the notifier's receipt is given back")
	_LOCH_Equal("notify b t info 2", _LOCH_Take())
}

for _LOUP_Row in [["present", _LOUP_Present], ["busy", _LOUP_Busy], ["models", _LOUP_DeleteModels], ["stop", _LOUP_Stop],
	["files", _LOUP_Files], ["linked", _LOUP_Linked], ["menu", _LOUP_Menu]]
	_LOCH_Case(_LOUP_Row*)
_LOCH_RunAll()
