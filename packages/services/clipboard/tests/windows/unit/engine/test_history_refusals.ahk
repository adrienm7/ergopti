; clipboard/tests/windows/unit/engine/test_history_refusals.ahk

; ==============================================================================
; MODULE: Clipboard History When Something Refuses (Windows)
; DESCRIPTION:
; clipboard/engine/history.ahk, service.ahk, store.ahk, watcher.ahk and runtime.ahk
; where a line, a file, a key or the clipboard is not what was asked for: what the
; user's copies become, and what is said. The store of these tests is a real folder,
; on the clock of test_history_custody.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The copies ==========
; ================================
; ================================

_CHX_History(Settings := 0) => ClipboardHistory(_CHV_Rules(), _CHV_Settings(Settings))
_CHX_Picture(Name, Bytes := 1) => { mime: "image/png", bytes: Bytes, digest: Name }

_CHX_Head() {
	AssertEqual("ab", ClipboardHistory_Head("ab", 2), "a short text is whole")
	AssertEqual("ab", ClipboardHistory_Head("abc", 2))
	AssertEqual("a🙂", ClipboardHistory_Head("a🙂bc", 2), "a character outside the plane counts once and is never cut")
	AssertEqual("🙂🙂", ClipboardHistory_Head("🙂🙂", 3), "a text shorter than asked is whole")
}
Test("clipboard history: the beginning of a text cuts no character (clipboard-history)", _CHX_Head)

_CHX_Asked() {
	AssertThrows(() => ClipboardHistory_WholePattern(""), "a rule without a pattern")
	AssertThrows(() => ClipboardHistory("no rules", _CHV_Settings()), "a history without its rules")
	AssertThrows(() => ClipboardHistory(_CHV_Rules(), "no settings"), "a history without its settings")
	AssertThrows(() => ClipboardHistory_ReadSettings((Key) => "many"), "a limit that is no number")
	AssertThrows(() => ClipboardHistoryService(0, _CHV_Rules(), true, _CHV_Settings()), "a history without its ports")
	AssertThrows(() => _ClipboardHistory_Setting("clipboard.no_such_setting"), "a setting the manifest does not hold")
	AssertEqual("1" . Chr(0x202F) . "234" . Chr(0x202F) . "567", _ClipboardHistory_Grouped(1234567), "thousands apart")
}
Test("clipboard history: what it is given is checked at the start (clipboard-history)", _CHX_Asked)

_CHX_PictureLimits() {
	Names(History) {
		Out := ""
		for Clip in History.Clips
			Out .= Clip.picture.digest
		return Out
	}
	Few := _CHX_History(Map("pictures", true, "pictureCount", 2))
	for Name in ["a", "b", "c"]
		Few.CopyPicture(_CHX_Picture(Name), _CHC_Place(), A_Index)
	Few.Bound()
	AssertEqual("cb", Names(Few), "the oldest picture leaves when there are too many")
	Light := _CHX_History(Map("pictures", true, "pictureTotal", 10))
	for Name in ["a", "b", "c"]
		Light.CopyPicture(_CHX_Picture(Name, 5), _CHC_Place(), A_Index)
	Light.Bound()
	AssertEqual("cb", Names(Light), "or when they weigh too much")
	Off := _CHX_History(Map("pictures", false))
	AssertEqual(0, Off.CopyPicture(_CHX_Picture("a"), _CHC_Place(), 1), "none while pictures are off")
	Small := _CHX_History(Map("pictures", true, "pictureSize", 10))
	AssertEqual(0, Small.CopyPicture(_CHX_Picture("a", 11), _CHC_Place(), 1), "nor one that is too large")
	AssertTrue(IsObject(Small.CopyPicture(_CHX_Picture("b", 10), _CHC_Place(), 1)))
	AssertEqual(0, Small.Find("1"), "an id is a number")
	AssertEqual(0, Small.Patch(999, Map("pinned", true)), "a copy that is gone is not changed")
}
Test("clipboard history: pictures have their own limits (clipboard-history)", _CHX_PictureLimits)

_CHX_Lines() {
	Clip := _CHX_History().Copy("kept", _CHC_Place(), 5)
	AssertEqual("kept", ClipboardLine_Decode(ClipboardLine_Encode(Clip)).text)
	for Line in ["not json", "[]", '{"id":"1","at":5}', '{"id":1}', '{"id":1,"at":5,"text":3}', '{"id":1,"at":5,"pinned":"yes"}',
			'{"id":1,"at":5,"picture":3}', '{"id":1,"at":5,"picture":{"mime":"image/png","bytes":"many","digest":"a"}}',
			'{"id":1,"at":5,"picture":{"mime":"image/png","bytes":1}}']
		AssertEqual(0, ClipboardLine_Decode(Line), "« " . Line . " » is no copy")
}
Test("clipboard history: a line of another shape is no copy (clipboard-history)", _CHX_Lines)





; =================================
; =================================
; ======= 2/ The service ==========
; =================================
; =================================

; Runs Body(Service, Store, Folder) with a history already started.
_CHX_Started(Body, Settings := 0) {
	Check(Folder) {
		Service := _CHC_Service(Folder, Settings)
		Service.Start()
		Body.Call(Service, Service.Ports, Folder)
	}
	_CHC_With(Check)
}

; Opens a file so that nobody else may write, rename or delete it, runs Body, then lets it go.
_CHX_Held(Path, Body) {
	Held := FileOpen(Path, "r-wd")
	try return Body.Call()
	finally Held.Close()
}

_CHX_ReadBackInSlices() {
	Check(Service, Store, Folder) {
		Long := ""
		loop TimingsGet("adapters", "clipboard_history_slice") // 4
			Long .= "abcd"
		for Text in [Long . "1", Long . "2", "same", "other"]
			Service.Copied(Text, _CHC_Place())
		Same := Service.History.Clips[2]
		Service.Patch(Same.id, Map("pinned", true, "name", "my name", "group", "my group"))
		Same.sensitive := true
		Service.Stop()
		FileAppend("`n`n", Folder . "\history", "UTF-8-RAW")
		Again := _CHC_Service(Folder)
		Again.Start()
		AssertFalse(Again.Loaded, "a long history is read in several turns")
		AssertThrows(() => Again.Start(), "it starts once")
		AssertFalse(Again.Save(), "a file half read is not written over")
		; The user copies meanwhile: a text they had named, and a picture.
		Again.Copied("same", _CHC_Place())
		Bytes := _CHC_Bytes(700, 3)
		Again.CopiedPicture("image/png", Bytes, _CHC_Place())
		Id := Again.History.Clips[1].id
		AssertEqual(1, Again.Bytes.Count, "its picture waits for the key")
		Again.Ports.Pass(60)
		AssertTrue(Again.Loaded)
		AssertEqual(5, Again.History.Clips.Length, "no copy is there twice, none is lost")
		Kept := Again.History.Clips[2]
		AssertEqual("same|my name|my group|1|1", Kept.text . "|" . Kept.name . "|" . Kept.group . "|" . (Kept.pinned ? 1 : 0)
			. "|" . (Kept.sensitive ? 1 : 0), "a copy made again keeps what the user made of it")
		AssertEqual(0, Again.Bytes.Count, "the picture is written once the history is read")
		AssertTrue(FileExist(Folder . "\pictures\" . Id) != "")
		Again.Stop()
	}
	_CHX_Started(Check, Map("longest", 1000000, "heaviest", 10000000))
}
Test("clipboard history: what is copied while the file is read keeps its name (clipboard-history)", _CHX_ReadBackInSlices)

_CHX_StoppedWhileRead() {
	Check(Service, Store, Folder) {
		Long := ""
		loop TimingsGet("adapters", "clipboard_history_slice") // 4
			Long .= "abcd"
		Service.Copied(Long . "1", _CHC_Place()), Service.Copied(Long . "2", _CHC_Place())
		Service.Stop()
		Again := _CHC_Service(Folder)
		Again.Start(), Again.Forget()
		Again.Ports.Pass(60)
		AssertEqual(0, Again.History.Clips.Length, "what was being read does not come back once forgotten")
		Again.Stop()
	}
	_CHX_Started(Check, Map("longest", 1000000, "heaviest", 10000000))
}
Test("clipboard history: a history forgotten while it is read stays forgotten (clipboard-history)", _CHX_StoppedWhileRead)

_CHX_OffWithLeftovers() {
	Check(Service, Store, Folder) {
		Service.Copied("kept", _CHC_Place()), Service.Stop()
		AssertEqual("history`nkey", _CHC_Joined(_CHC_Files(Folder)))
		Off := _CHC_Service(Folder, , false)
		Off.Start()
		AssertEqual("", _CHC_Joined(_CHC_Files(Folder)), "turned off while the driver was not running: nothing stays")
	}
	_CHX_Started(Check)
}
Test("clipboard history: turned off, it forgets what an earlier run left (clipboard-history)", _CHX_OffWithLeftovers)

_CHX_NoKeyNoFile() {
	Check(Folder) {
		Store := _CHC_Store(Folder)
		Store.DefineProp("KeySet", { Call: (*) => false })
		Service := ClipboardHistoryService(Store, _CHV_Rules(), true, _CHV_Settings())
		Service.Start()
		AssertEqual("refused", Service.Usage()["reason"], "a new key Windows does not keep is not used")
		Service.CopiedPicture("image/png", _CHC_Bytes(300, 3), _CHC_Place())
		Store.Pass(60)
		AssertEqual("", _CHC_Joined(_CHC_Files(Folder)), "without a key nothing is written")
		Got := []
		Service.Picture(Service.History.Clips[1].id, (Bytes) => Got.Push(Bytes))
		AssertTrue(Got[1] is Buffer, "a picture in memory is shown all the same")
		Service.Picture(999, (Bytes) => Got.Push(Bytes))
		AssertEqual(0, Got[2], "one that is gone is said to be")
		Service.Stop()
	}
	_CHC_With(Check)
	Unreadable(Service, Store, Folder) {
		Service.Copied("kept", _CHC_Place()), Service.Stop()
		Again := _CHC_Service(Folder)
		Locked := FileOpen(Folder . "\history", "r-rwd")
		try Again.Start()
		finally Locked.Close()
		AssertEqual("unreadable", Again.Usage()["reason"])
		Again.Copied("in memory", _CHC_Place()), Again.Ports.Pass(60)
		Again.Unlock()
		AssertEqual(2, Again.History.Clips.Length, "asked again, the file gives its copies")
		Again.Stop()
	}
	_CHX_Started(Unreadable)
}
Test("clipboard history: without its key or its file it stays in memory (clipboard-history)", _CHX_NoKeyNoFile)

_CHX_WriteRefused() {
	Check(Service, Store, Folder) {
		Service.Copied("first", _CHC_Place()), Store.Pass(5)
		Service.Copied("second", _CHC_Place())
		Said := _DCL_Log(() => AssertFalse(_CHX_Held(Folder . "\history", () => Service.Save())))
		AssertContains(Said, "A file of the history was not written")
		AssertContains(Said, "The history could not be written.")
		AssertTrue(Service.Save(), "the next change writes them all")
		Service.Stop()
		Again := _CHC_Service(Folder)
		Again.Start()
		AssertEqual(2, Again.History.Clips.Length)
		Again.Stop()
	}
	_CHX_Started(Check)
}
Test("clipboard history: a history Windows refuses to write is told, and written later (clipboard-history)", _CHX_WriteRefused)

_CHX_PictureNotWritten() {
	Check(Service, Store, Folder) {
		FileAppend("in the way", Folder . "\pictures", "UTF-8-RAW")
		Bytes := _CHC_Bytes(700, 3), Id := 0
		Copy() {
			AssertTrue(Service.CopiedPicture("image/png", Bytes, _CHC_Place()), "a picture is a copy even so")
			Id := Service.History.Clips[1].id
			Store.Pass(5)
		}
		Said := _DCL_Log(Copy)
		AssertContains(Said, "The pictures' folder could not be made")
		AssertContains(Said, "it stays in memory")
		AssertContains(Said, "The pictures' folder could not be read")
		AssertTrue(Service.Bytes.Has(Id), "it is still shown")
		Service.Remove([Id]), Service.Settle(), Service.Settle()
		AssertEqual(0, Service.Bytes.Count, "and leaves the memory with its copy")
		Service.Stop()
	}
	_CHX_Started(Check, Map("pictures", true))
}
Test("clipboard history: a picture that cannot be written stays in memory (clipboard-history)", _CHX_PictureNotWritten)

_CHX_SealedTooLate() {
	Check(Service, Store, Folder) {
		Late := 0
		Store.DefineProp("PictureSeal", { Call: (Self, Id, Bytes, Key, Done) => Late := { id: Id, done: Done } })
		Service.CopiedPicture("image/png", _CHC_Bytes(700, 3), _CHC_Place())
		Service.Forget()
		DirCreate(Folder . "\pictures")
		FileAppend("sealed", Folder . "\pictures\" . Late.id, "UTF-8-RAW")
		Late.done.Call(true)
		AssertFalse(FileExist(Folder . "\pictures\" . Late.id), "a file that comes after everything was forgotten goes")
		Service.Stop()
	}
	_CHX_Started(Check, Map("pictures", true))
}
Test("clipboard history: a picture written after everything was forgotten is deleted (clipboard-history)", _CHX_SealedTooLate)

_CHX_NotTaken() {
	Check(Service, Store, Folder) {
		AssertFalse(Service.CopiedPicture("image/png", _CHC_Bytes(11, 3), _CHC_Place()), "a picture too large is not a copy")
		AssertFalse(Service.CopiedPicture("image/png", _CHC_Bytes(5, 3), _CHC_Place(Map("locked", true))), "nor one of a locked session")
		AssertFalse(Service.Patch(999, Map("pinned", true)), "a copy that is gone is not changed")
		Service.Stop()
	}
	_CHX_Started(Check, Map("pictures", true, "pictureSize", 10))
}
Test("clipboard history: a picture the settings refuse is not kept (clipboard-history)", _CHX_NotTaken)

_CHX_NotForgotten() {
	Check(Service, Store, Folder) {
		Service.Copied("kept", _CHC_Place()), Store.Pass(5)
		Forget() => _CHX_Held(Folder . "\history", () => _CHX_Held(Folder . "\key", () => Service.Forget()))
		Said := _DCL_Log(Forget)
		AssertContains(Said, "A file of the forgotten history could not be deleted.")
		AssertContains(Said, "The key of the forgotten history could not be removed from its store.")
		AssertEqual(0, Service.History.Clips.Length, "what was forgotten is not read back")
		Service.Copied("new", _CHC_Place()), Store.Pass(5), Service.Stop()
		Again := _CHC_Service(Folder)
		Again.Start()
		AssertEqual(1, Again.History.Clips.Length, "the next write takes the place of the file that stayed")
		AssertEqual("new", Again.History.Clips[1].text)
		Again.Stop()
	}
	_CHX_Started(Check)
}
Test("clipboard history: what cannot be deleted is told (clipboard-history)", _CHX_NotForgotten)





; ===============================
; ===============================
; ======= 3/ The store ==========
; ===============================
; ===============================

_CHX_BadKey() {
	Check(Folder) {
		Key := CryptoRandomBytes(32)
		AssertThrows(() => ClipboardCipher(Key).Seal("text"), "a copy that is not encrypted is not written")
		DirCreate(Folder)
		File := ClipboardPictureFile(Folder . "\1", 1, Key)
		AssertThrows(() => File.SealNext(_CHC_Bytes(50, 3)), "nor a picture")
		File.Close()
		AssertEqual("", _CHC_Joined(_CHC_Files(Folder)), "nothing is left of it")
	}
	_HUI_With([[CryptoAesCbc, (*) => ""]], () => _CHC_With(Check))
}
Test("clipboard store: what is not encrypted is not written (clipboard-history)", _CHX_BadKey)

_CHX_PictureFiles() {
	Check(Folder) {
		Key := CryptoRandomBytes(32), Bytes := _CHC_Bytes(300, 7), Path := Folder . "\1"
		DirCreate(Folder)
		Full := ClipboardPictureFile(Path, 1, Key)
		Full.File := { RawWrite: (*) => 0, Close: (*) => 0 }
		AssertThrows(() => Full.SealNext(Bytes), "a full disk is told")
		Full.Close()
		; Its place is held by another program: the earlier picture stays.
		FileAppend("earlier", Path, "UTF-8-RAW")
		Taken := ClipboardPictureFile(Path, 1, Key)
		_CHX_Held(Path, () => AssertThrows(() => Taken.SealNext(Bytes), "a file that is held is not replaced"))
		Taken.Close()
		AssertEqual("earlier", FileRead(Path, "UTF-8"))
		AssertEqual("1", _CHC_Joined(_CHC_Files(Folder)), "without a stage left")
		Sealed := ClipboardPictureFile(Path, 1, Key)
		AssertTrue(Sealed.SealNext(Bytes))
		Sealed.Close()
		Narrow := ClipboardPictureFile(Path, 1, Key), At := 0
		AssertThrows(() => Narrow.OpenNext(Buffer(10), &At), "more than the picture may hold")
		Narrow.Close()
		Whole := FileRead(Path, "RAW")
		Cut := FileOpen(Path, "w")
		Cut.RawWrite(Whole, Whole.Size - 5), Cut.Close()
		Short := ClipboardPictureFile(Path, 1, Key)
		AssertThrows(() => Short.OpenNext(Buffer(300), &At), "a file cut in a record")
		Short.Close()
		Held := ClipboardPictureFile(Path, 1, Key)
		Held.Writes := true
		FileAppend("half", Held.Stage, "UTF-8-RAW")
		AssertContains(_DCL_Log(() => _CHX_Held(Held.Stage, () => Held.Close())), "The unfinished file of a picture could not be deleted.")
	}
	_CHC_With(Check)
}
Test("clipboard store: a picture's file is whole, or refused (clipboard-history)", _CHX_PictureFiles)

_CHX_Folders() {
	Check(Folder) {
		Store := _CHC_Store(Folder)
		FileAppend("in the way", Folder, "UTF-8-RAW")
		try AssertContains(_DCL_Log(() => AssertFalse(Store.Write("text"))), "The history's folder could not be made")
		finally FileDelete(Folder)
		DirCreate(Folder . "\pictures")
		FileAppend("half", Folder . "\pictures\4.stage", "UTF-8-RAW"), FileAppend("whole", Folder . "\pictures\7", "UTF-8-RAW")
		Listed := ""
		List() => Listed := _CHC_Joined(Store.PictureList())
		AssertContains(_DCL_Log(() => _CHX_Held(Folder . "\pictures\4.stage", List)), "A file left in the pictures' folder could not be deleted.")
		AssertEqual("7", Listed, "a stage is no picture")
		List()
		AssertEqual("7", _CHC_Joined(_CHC_Files(Folder . "\pictures")), "it goes with the next look")
		Store._SealTurn(7)
		Got := []
		Store.PictureOpen(9, CryptoRandomBytes(32), (Bytes) => Got.Push(Bytes))
		AssertEqual(0, Got[1], "a picture without a file does not open")
		; The folder leaves while a picture is encrypted.
		Ended := []
		Store.PictureSeal(5, _CHC_Bytes(300, 7), CryptoRandomBytes(32), (Ok) => Ended.Push(Ok))
		DirDelete(Folder . "\pictures", true)
		AssertContains(_DCL_Log(() => Store.Pass(5)), "The file of a picture was not written")
		AssertFalse(Ended[1], "and the caller is told")
	}
	_CHC_With(Check)
}
Test("clipboard store: a folder in the way is told (clipboard-history)", _CHX_Folders)

_CHX_Timers() {
	Store := ClipboardStore(A_Temp), Ran := 0
	Store.After(0, () => Ran += 1)
	Left := Store.After(0, () => Ran += 10)
	Store.Cancel(Left)
	TestTimerTurn()
	AssertEqual(1, Ran, "a timer runs once, a canceled one never")
	AssertEqual(A_NowUTC, DateAdd("19700101", Store.Now() // 1000, "Seconds"), "the clock is Windows'")
}
Test("clipboard store: its timers and its clock are Windows' (clipboard-history)", _CHX_Timers)





; =================================
; =================================
; ======= 4/ The watcher ==========
; =================================
; =================================

_CHX_Busy() {
	Check(Watcher, Copy, Desk, Kept, Drain) {
		Said := []
		_HUI_With([[LoggerWarn, (Args*) => Said.Push(Args[2])], [CB_TakeCopied, (*) => 0]], () => Copy([_CHW_Text("busy")]))
		AssertEqual(0, Kept.Length)
		AssertEqual("A copy was not kept: the clipboard stayed busy.", Said[1])
		AssertEqual(1, Said.Length, "it is told once, after the last try")
		Watcher.Read(), Watcher.Encode()
		AssertEqual(0, Kept.Length, "a turn with nothing to read reads nothing")
		; The clipboard changed before the read, and its notification is still to come.
		_CHW_Put([_CHW_Text("first")])
		Watcher.OnChange(1)
		_CHW_Put([_CHW_Text("second")])
		Watcher.Read()
		AssertEqual(0, Kept.Length, "the later copy is not read in the place of the first")
		Watcher.OnChange(1), Drain()
		AssertEqual("1 second", Kept.Length . " " . Kept[1][2])
		Kept.Length := 0
		_CHW_Put([_CHW_Text("ours now")])
		Watcher.OnChange(1)
		_HUI_With([[CB_IsOwnContent, () => true]], Drain)
		AssertEqual(0, Kept.Length, "a clipboard the driver took meanwhile is not the user's copy")
	}
	_CHW_With(Check)
}
Test("clipboard watcher: a copy that stays out of reach is told once (clipboard-history)", _CHX_Busy)

_CHX_PasswordMeanwhile() {
	Check(Watcher, Copy, Desk, Kept, Drain) {
		_CHW_Put([_CHW_Text("hunter2")])
		Watcher.OnChange(1)
		Desk["password"] := true
		Drain()
		AssertTrue(Kept[1][3]["password"], "a field read as a password one since is told")
	}
	_CHW_With(Check)
}
Test("clipboard watcher: a field found to be a password one before the read is told (clipboard-history)", _CHX_PasswordMeanwhile)

_CHX_Bitmaps() {
	Check(Watcher, Copy, Desk, Kept, Drain) {
		Said := []
		Bitmap(Next) => { encoder: { Next: Next }, place: _CHC_Place(), generation: 0 }
		Refuse(*) {
			throw Error("no memory")
		}
		Watcher.Encoding := [Bitmap(Refuse), Bitmap((*) => Buffer(3))]
		_HUI_With([[LoggerWarn, (Args*) => Said.Push(Args[2])]], () => (Watcher.Encode(), Drain()))
		AssertEqual("A copied bitmap could not be turned into a PNG: {1}.", Said[1])
		AssertEqual(1, Kept.Length, "the next one is kept all the same")
		Watcher.Encoding := [Bitmap((*) => Buffer(3))]
		Watcher.Service.Generation += 1
		Watcher.Encode()
		AssertEqual(1, Kept.Length, "one copied before everything was forgotten is not kept")
	}
	_CHW_With(Check)
}
Test("clipboard watcher: a bitmap that cannot be encoded holds no other (clipboard-history)", _CHX_Bitmaps)

_CHX_Labels() {
	App := "wordpad-" . A_TickCount . ".exe"
	AssertEqual("", ClipboardWatch_Label(0, ""), "no application")
	AssertEqual(SubStr(App, 1, -4), ClipboardWatch_Label(0, App), "without a description, the name of its file")
	AssertEqual("tool-" . App . ".bin", ClipboardWatch_Label(0, "tool-" . App . ".bin"), "whole when it is no program's")
	; The window of this process is hidden; one that copies is on the screen.
	Hidden := A_DetectHiddenWindows, Asked := 0
	DetectHiddenWindows(true)
	try _HUI_With([[AppPicker_FileDescription, (Path) => (Asked += 1, "The Editor")]], () => (
		AssertEqual("The Editor", ClipboardWatch_Label(A_ScriptHwnd, "described-" . App), "as Windows describes it"),
		ClipboardWatch_Label(A_ScriptHwnd, "described-" . App)))
	finally DetectHiddenWindows(Hidden)
	AssertEqual(1, Asked, "read once")
}
Test("clipboard watcher: an application has the name Windows shows (clipboard-history)", _CHX_Labels)





; =================================
; =================================
; ======= 5/ The runtime ==========
; =================================
; =================================

_CHX_LockNotWatched() {
	Check(Service, Folder) {
		Runtime := ClipboardHistoryRuntime
		ClipboardHistory_Stop()
		ClipboardHistory_Stop()
		AssertEqual(0, Runtime.Service, "a second stop does nothing")
		ClipboardHistory_Follow()
		AssertEqual(0, Runtime.Service, "a change of settings starts nothing")
		Refuse(*) {
			throw Error("refused")
		}
		Runtime.LockWatched := false
		Said := _DCL_Log(() => _HUI_With([[GameChatPorts_WatchSessionLock, Refuse]], () => ClipboardHistory_Start(_CHC_Store(Folder))))
		AssertContains(Said, "The session's lock is not watched (refused)")
		AssertTrue(Runtime.Listening, "the history works all the same")
	}
	_CHU_With(Check)
}
Test("clipboard history: it works where the session's lock cannot be watched (clipboard-history)", _CHX_LockNotWatched)
