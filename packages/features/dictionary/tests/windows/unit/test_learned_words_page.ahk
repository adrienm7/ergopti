; tests/unit/dictionary/test_learned_words_page.ahk

; ==============================================================================
; MODULE: Page Of The Learned Words On Windows
; DESCRIPTION:
; The session of the page (dictionary/engine/learned_words_window.ahk) answers
; _shared/tests/corpus/dictionary/learned_session_vectors.json, which macOS and Linux
; replay too; its window opens once the words are started, and its export writes the
; file the user chose.
; ==============================================================================

#Requires AutoHotkey v2.0

; A window that keeps what it was told.
class _LWP_Host {
	Scripts := [], Closed := false

	Eval(Script) {
		this.Scripts.Push(Script)
	}

	Close() {
		this.Closed := true
	}
}

_LWP_List(Words) {
	Out := ""
	for Entry in Words
		Out .= (Entry is Map ? Entry["word"] . ":" . Entry["times"] : Entry[1] . ":" . Entry[2]) . ","
	return Out
}

_LWP_Joined(Words) {
	Out := ""
	for Word in Words
		Out .= Word . ","
	return Out
}

_LWP_Vectors(Computer) {
	Document := JsonParse(FileRead(A_ScriptDir . "\..\..\_shared\tests\corpus\dictionary\learned_session_vectors.json", "UTF-8"))
	Asked := { Text: "", Ending: "", Called: false }
	Export(Text) {
		Asked.Text := Text, Asked.Called := true
		return Asked.Ending
	}
	Import() {
		File_ := Asked.File
		return { Result: File_[1] == "cancelled" ? "" : File_[1], Text: File_.Length > 1 ? File_[2] : "" }
	}
	Session := LearnedWordsSession(Map("Limits", LearnedWords_Limits(), "Learning", () => true, "Export", Export, "Import", Import))
	for Index, Step in Document["steps"] {
		Label := "step " . Index, Message := Step["send"]
		if Message is Map && !Message.Has("session")
			Message["session"] := Session.Token
		Asked.File := Step.Get("import", 0), Asked.Text := "", Asked.Called := false, Asked.Ending := Map("saved", true, "failed", false).Get(Step.Get("export", ""), "")
		Answer := Session.Handle(Message)
		AssertEqual(Step.Get("close", false) ? 1 : 0, Answer["close"] ? 1 : 0, Label)
		AssertEqual(Step.Has("export") ? 1 : 0, Asked.Called ? 1 : 0, Label)
		AssertEqual(Step.Get("text", ""), Asked.Text, Label)
		if !(Step["reply"] is Map) {
			AssertEqual("", Answer["reply"], Label)
			continue
		}
		Reply := JsonParse(Answer["reply"])
		for Key, Value in Step["reply"]
			AssertEqual(Value, Reply[Key], Label . " " . Key)
		if Step.Has("never")
			AssertEqual(_LWP_Joined(Step["never"]), _LWP_Joined(Reply["never"]), Label . " never")
		if Step.Has("brought")
			for Kind, Count in Step["brought"]
				AssertEqual(Count, Reply["brought"][Kind], Label . " " . Kind)
		if Step.Has("list")
			AssertEqual(_LWP_List(Step["list"]), _LWP_List(Reply["words"]), Label)
	}
}
Test("learned words page: the steps every system replays", () => _LWT_With(_LWP_Vectors))

_LWP_Window(*) {
	Seen := { Options: 0, Host: _LWP_Host() }
	Open(Options) {
		Seen.Options := Options
		return Seen.Host
	}
	AssertTrue(LearnedWords_OpenWindow(Open))
	AssertTrue(Seen.Options["RunsWhilePaused"])
	Seen.Options["OnReady"].Call(Seen.Host)
	AssertTrue(InStr(Seen.Host.Scripts[1], "window.receiveLearnedWords({") == 1, "the page gets its state")
	Seen.Options["OnMessage"].Call(Seen.Host, Map("action", "unknown", "session", ""))
	AssertEqual(1, Seen.Host.Scripts.Length, "nothing is told for nothing")
	Seen.Options["OnMessage"].Call(Seen.Host, Map("action", "cancel", "session", ""))
	AssertTrue(Seen.Host.Closed)
}
Test("learned words page: its window opens, answers and closes", () => _LWT_With(_LWP_Window))

TestLearnedWordsPage_WaitsForTheWords() {
	global _LearnedWords
	Saved := _LearnedWords
	_LearnedWords := 0
	try AssertFalse(LearnedWords_OpenWindow((*) => _LWP_Host()), "no window before the words are started")
	finally _LearnedWords := Saved
}
Test("learned words page: stays closed until the words are started", TestLearnedWordsPage_WaitsForTheWords)

_LWP_Export(*) {
	Path := A_Temp . "\ergopti-words-" . A_ScriptHwnd . "-" . A_TickCount . ".txt"
	Offered := { Name: "" }
	Choose(Options, Name, *) {
		Offered.Name := Name
		return Path
	}
	try {
		AssertTrue(LearnedWords_ExportTo("été`t2`n", Choose))
		AssertEqual("été`t2`n", FileRead(Path, "UTF-8"))
		AssertEqual(".txt", SubStr(Offered.Name, -4))
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
	AssertEqual("", LearnedWords_ExportTo("été`t2`n", (*) => ""))
}
Test("learned words page: the export writes the file the user chose", () => _LWT_With(_LWP_Export))

_LWP_Import(*) {
	Path := A_Temp . "\ergopti-words-in-" . A_ScriptHwnd . "-" . A_TickCount . ".txt"
	Chosen := { Options: 0 }
	Choose(Options, *) {
		Chosen.Options := Options
		return Path
	}
	Write(Bytes) {
		Out := FileOpen(Path, "w", "UTF-8-RAW")
		for Byte in Bytes
			Out.WriteUChar(Byte)
		Out.Close()
	}
	try {
		AssertEqual("failed", LearnedWords_ImportFrom(Choose).Result, "no such file")
		AssertEqual(3, Chosen.Options, "only a file that exists")
		FileAppend("été`t2`n", Path, "UTF-8-RAW")
		Read := LearnedWords_ImportFrom(Choose)
		AssertEqual("read", Read.Result)
		AssertEqual("été`t2`n", Read.Text)
		Write([0xFF, 0xFE, 0x7A, 0x00])
		AssertEqual("not_text", LearnedWords_ImportFrom(Choose).Result)
		FileDelete(Path)
		FileAppend(HsTplRepeat("zorblax`n", LearnedWords_Limits()["import_most_bytes"] // 8 + 1), Path, "UTF-8-RAW")
		AssertEqual("too_big", LearnedWords_ImportFrom(Choose).Result)
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
	AssertEqual("", LearnedWords_ImportFrom((*) => "").Result)
}
Test("learned words page: the import reads the file the user chose", () => _LWT_With(_LWP_Import))
