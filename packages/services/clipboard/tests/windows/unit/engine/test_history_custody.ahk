; clipboard/tests/windows/unit/engine/test_history_custody.ahk

; ==============================================================================
; MODULE: Clipboard History Custody (Windows)
; DESCRIPTION:
; What the history leaves on the disk: encrypted lines and pictures under a key
; only this Windows account opens, nothing in clear, nothing after it is
; forgotten, nothing in the logs, and no place a backup, an export or a report
; takes files from. The files are real ones, in a folder of the test.
; ==============================================================================

#Requires AutoHotkey v2.0

; The real store, whose clock and timers the test turns.
class _CHC_Store extends ClipboardStore {
	Clock := 1798761600000
	Timers := []

	Now() => this.Clock

	After(Seconds, Fn) {
		Timer := { at: this.Clock + Seconds * 1000, fn: Fn }
		this.Timers.Push(Timer)
		return Timer
	}

	Cancel(Handle) {
		for Index, Timer in this.Timers {
			if Timer == Handle {
				this.Timers.RemoveAt(Index)
				return
			}
		}
	}

	; Lets time pass: every timer due by then runs, the earliest first.
	Pass(Seconds) {
		Ending := this.Clock + Seconds * 1000
		loop {
			Next := 0
			for Timer in this.Timers {
				if Timer.at <= Ending && (!Next || Timer.at < Next.at)
					Next := Timer
			}
			if !Next
				break
			this.Clock := Max(this.Clock, Next.at)
			this.Cancel(Next)
			Next.fn.Call()
		}
		this.Clock := Ending
	}
}

; Runs Body with a new folder, removed after.
_CHC_With(Body) {
	static Sequence := 0
	Sequence += 1
	Folder := A_Temp . "\ergopti_clipboard_history_" . ProcessExist() . "_" . Sequence
	try Body.Call(Folder)
	finally if DirExist(Folder)
		DirDelete(Folder, true)
}

_CHC_Service(Folder, Settings := 0, Enabled := true) {
	return ClipboardHistoryService(_CHC_Store(Folder), _CHV_Rules(), Enabled, _CHV_Settings(Settings))
}

_CHC_Place(Overrides := 0) {
	Place := Map("app", "editor.exe", "label", "Editor", "locked", false, "password", false, "private", false)
	if Overrides is Map
		for Name, Value in Overrides
			Place[Name] := Value
	return Place
}

; The files below a folder, their paths relative to it.
_CHC_Files(Folder) {
	Files := []
	loop files Folder . "\*", "FR"
		Files.Push(SubStr(A_LoopFilePath, StrLen(Folder) + 2))
	return Files
}

; Whether the bytes of any file hold Text, in UTF-8 or UTF-16.
_CHC_Holds(Folder, Text) {
	for Name in _CHC_Files(Folder) {
		Bytes := FileRead(Folder . "\" . Name, "RAW")
		for Encoding in ["UTF-8", "UTF-16"] {
			Needle := Buffer(StrPut(Text, Encoding)), StrPut(Text, Needle, Encoding)
			Size := Needle.Size - (Encoding == "UTF-8" ? 1 : 2)
			loop Max(0, Bytes.Size - Size + 1) {
				if DllCall("msvcrt\memcmp", "Ptr", Bytes.Ptr + A_Index - 1, "Ptr", Needle, "UPtr", Size, "CDecl Int") == 0
					return true
			}
		}
	}
	return false
}

_CHC_Bytes(Size, Seed) {
	Bytes := Buffer(Size)
	loop Size
		NumPut("UChar", Mod(A_Index * Seed, 251), Bytes, A_Index - 1)
	return Bytes
}

_CHC_Same(First, Second) => First.Size == Second.Size
	&& DllCall("msvcrt\memcmp", "Ptr", First, "Ptr", Second, "UPtr", First.Size, "CDecl Int") == 0

_CHC_Written() {
	Check(Folder) {
		First := _CHC_Service(Folder), First.Start()
		AssertTrue(First.Copied("un secret très privé`nsur deux lignes", _CHC_Place()))
		AssertTrue(First.Copied("a second copy", _CHC_Place(Map("password", true))))
		First.Patch(First.History.Clips[2].id, Map("pinned", true, "name", "my name", "group", "my group"))
		First.Ports.Pass(5)
		First.Stop()
		AssertTrue(FileExist(Folder . "\history") && FileExist(Folder . "\key"), "the history and its key are written")
		for Text in ["secret", "second copy", "my name", "my group", "editor.exe", "Editor"]
			AssertFalse(_CHC_Holds(Folder, Text), "« " . Text . " » is not on the disk in clear")
		AssertTrue(_CHC_Holds(Folder, SubStr(FileRead(Folder . "\history"), 1, 8)), "the search reads the files")
		Again := _CHC_Service(Folder), Again.Start()
		Clips := Again.History.Clips
		AssertEqual(2, Clips.Length, "both copies are read back")
		AssertEqual("un secret très privé`nsur deux lignes", Clips[2].text)
		AssertEqual("my name|my group|1", Clips[2].name . "|" . Clips[2].group . "|" . Clips[2].pinned)
		AssertTrue(Clips[1].sensitive ? true : false, "a password stays one")
		AssertTrue(Again.Usage()["stored"])
		Again.Stop()
		; A line of another key is dropped, the others stay.
		Line := ClipboardCipher(CryptoRandomBytes(32)).Seal(ClipboardLine_Encode(Clips[2]))
		FileAppend("`n" . Line . "`nnot a line", Folder . "\history", "UTF-8-RAW")
		Third := _CHC_Service(Folder), Third.Start()
		AssertEqual(2, Third.History.Clips.Length, "only what this key sealed opens")
		Third.Stop()
	}
	_CHC_With(Check)
}
Test("clipboard history: written encrypted, read back whole (clipboard-history)", _CHC_Written)

_CHC_Pictures() {
	Check(Folder) {
		Service := _CHC_Service(Folder), Service.Start()
		; Two chunks and a piece, then one that ends exactly on a chunk.
		Large := _CHC_Bytes(2 * KL_TRANSFER_SLICE_BYTES + 77, 7), Even := _CHC_Bytes(KL_TRANSFER_SLICE_BYTES, 11)
		AssertTrue(Service.CopiedPicture("image/png", Large, _CHC_Place()))
		AssertTrue(Service.CopiedPicture("image/png", Even, _CHC_Place()))
		Ids := [Service.History.Clips[2].id, Service.History.Clips[1].id]
		AssertEqual(2, Service.Bytes.Count, "the bytes stay in memory until they are on the disk")
		Service.Ports.Pass(5)
		AssertEqual(0, Service.Bytes.Count, "then they leave it")
		Service.Stop()
		AssertEqual(4, _CHC_Files(Folder).Length, "the key, the history and two pictures, no stage left")
		Again := _CHC_Service(Folder), Again.Start()
		for Index, Expected in [Large, Even] {
			Got := []
			Again.Picture(Ids[Index], (Bytes) => Got.Push(Bytes))
			Again.Ports.Pass(5)
			AssertTrue(Got.Length == 1 && (Got[1] is Buffer) && _CHC_Same(Expected, Got[1]), "picture " . Index . " opens whole")
		}
		; A changed byte, and a file cut after its first record, are refused.
		Path := Folder . "\pictures\" . Ids[1], Whole := FileRead(Path, "RAW")
		Bad := Buffer(Whole.Size), DllCall("RtlMoveMemory", "Ptr", Bad, "Ptr", Whole, "UPtr", Whole.Size)
		NumPut("UChar", NumGet(Bad, 4000, "UChar") ^ 1, Bad, 4000)
		for Broken in [Bad, { Ptr: Whole.Ptr, Size: 4 + NumGet(Whole, 0, "UInt") + 16 + 32 }] {
			File := FileOpen(Path, "w"), File.RawWrite(Broken.Ptr, Broken.Size), File.Close()
			Got := []
			Again.Picture(Ids[1], (Bytes) => Got.Push(Bytes))
			Again.Ports.Pass(5)
			AssertEqual(0, Got[1], "a changed file does not open")
		}
		Again.Remove([Ids[2]])
		Again.Ports.Pass(5)
		AssertTrue(FileExist(Folder . "\pictures\" . Ids[2]) != "", "a removed picture waits for the undo")
		Again.Settle()
		Again.Ports.Pass(5)
		AssertFalse(FileExist(Folder . "\pictures\" . Ids[2]), "then its file goes")
		Again.Stop()
	}
	_CHC_With(Check)
}
Test("clipboard history: pictures are encrypted, whole or refused (clipboard-history)", _CHC_Pictures)

_CHC_StopEndsPictures() {
	Check(Folder) {
		Service := _CHC_Service(Folder), Service.Start()
		Bytes := _CHC_Bytes(KL_TRANSFER_SLICE_BYTES + 5, 3)
		Service.CopiedPicture("image/png", Bytes, _CHC_Place())
		Id := Service.History.Clips[1].id
		Service.Stop()
		Again := _CHC_Service(Folder), Again.Start()
		Got := []
		Again.Picture(Id, (Opened) => Got.Push(Opened))
		Again.Ports.Pass(5)
		AssertTrue((Got[1] is Buffer) && _CHC_Same(Bytes, Got[1]), "a picture copied just before the stop is there")
		Again.Stop()
	}
	_CHC_With(Check)
}
Test("clipboard history: the stop writes what was just copied (clipboard-history)", _CHC_StopEndsPictures)

_CHC_Forget() {
	Check(Folder) {
		Service := _CHC_Service(Folder), Service.Start()
		Service.Copied("kept until forgotten", _CHC_Place())
		Service.Patch(Service.History.Clips[1].id, Map("pinned", true))
		Service.CopiedPicture("image/png", _CHC_Bytes(3000, 5), _CHC_Place())
		Service.Ports.Pass(5)
		OldKey := FileRead(Folder . "\key")
		; One more picture is still being written when everything is forgotten.
		Service.CopiedPicture("image/png", _CHC_Bytes(2 * KL_TRANSFER_SLICE_BYTES, 9), _CHC_Place())
		Service.Ports.Pass(0.01)
		Service.Forget()
		AssertEqual(0, Service.History.Clips.Length, "the pinned copies go too")
		AssertEqual("key", _CHC_Joined(_CHC_Files(Folder)), "at once only a new key is there")
		Service.Ports.Pass(60)
		AssertEqual("history`nkey", _CHC_Joined(_CHC_Files(Folder)), "no picture and no stage outlives it")
		AssertEqual("", FileRead(Folder . "\history"), "the new history is empty")
		AssertTrue(FileRead(Folder . "\key") !== OldKey, "the old key is gone")
		; Turned off, not even a new key stays.
		Service.Copied("another", _CHC_Place())
		Service.CopiedPicture("image/png", _CHC_Bytes(3000, 5), _CHC_Place())
		Service.Ports.Pass(5)
		Service.Configure(false, Service.History.Settings)
		Service.Ports.Pass(60)
		AssertEqual("", _CHC_Joined(_CHC_Files(Folder)), "nothing stays once it is off")
		AssertFalse(Service.Copied("while off", _CHC_Place()), "and nothing is recorded")
		Service.Stop()
	}
	_CHC_With(Check)
}
Test("clipboard history: forgetting leaves no copy, picture nor key (clipboard-history)", _CHC_Forget)

; What is still being written when the store is told to give up.
class _CHC_WitnessStore extends _CHC_Store {
	Witness := 0

	Abandon() {
		if this.Witness
			this.Witness.Call("before")
		super.Abandon()
		if this.Witness
			this.Witness.Call("after")
	}
}

_CHC_Abandon() {
	Check(Folder) {
		Store := _CHC_WitnessStore(Folder)
		Service := ClipboardHistoryService(Store, _CHV_Rules(), true, _CHV_Settings()), Service.Start()
		Service.CopiedPicture("image/png", _CHC_Bytes(2 * KL_TRANSFER_SLICE_BYTES, 9), _CHC_Place())
		Store.Pass(0.01)
		Key := Service.Key, Before := KL_Vault_Hex(Key), Wiped := Format("{:0" . 2 * Key.Size . "}", 0)
		Seen := Map()
		Store.Witness := (Moment) => Seen[Moment] := { key: KL_Vault_Hex(Key), writes: Store.Sealing.Count, stages: _CHC_Pending(Folder) }
		AssertEqual(1, Store.Sealing.Count, "the picture is under way")
		Service.Forget()
		AssertTrue(Seen.Has("after"), "the writes under way are given up")
		AssertEqual(1, Seen["before"].writes)
		AssertEqual(Before, Seen["before"].key, "while the key is still whole")
		AssertEqual(0, Seen["after"].writes, "nothing is being written any more")
		AssertEqual(0, Seen["after"].stages, "nor left half written")
		AssertEqual(Before, Seen["after"].key, "and only then is the key wiped")
		AssertEqual(Wiped, KL_Vault_Hex(Key), "the key is wiped from memory")
		Service.Stop()
	}
	_CHC_With(Check)
}
; How many files of pictures are on the disk, whole or not.
_CHC_Pending(Folder) {
	Count := 0
	loop files Folder . "\pictures\*", "F"
		Count += 1
	return Count
}
Test("clipboard history: what is being written is given up before the key is wiped (clipboard-history)", _CHC_Abandon)

; « Erase everything » at the uninstall removes folders: the key is in one of them.
_CHC_Uninstalled() {
	global _ConfigDir
	Folders := UninstallDataLocations(AppFoldersRoot(), _ConfigDir, LoggerLogsDir())["Folders"]
	KeyPath := ClipboardStore(ClipboardHistory_Folder()).KeyPath, Held := false
	for Named in Folders
		Held := Held || InStr(KeyPath, Named . "\") == 1
	AssertTrue(Held, "the key and the copies go with the application's folders")
}
Test("clipboard history: the uninstall that erases everything takes its key (clipboard-history)", _CHC_Uninstalled)

_CHC_Joined(Values) {
	Text := ""
	for Value in Values
		Text .= (A_Index == 1 ? "" : "`n") . Value
	return Text
}

_CHC_Refused() {
	Check(Folder) {
		Service := _CHC_Service(Folder), Service.Start()
		Service.Copied("before", _CHC_Place()), Service.Ports.Pass(5), Service.Stop()
		; A key another account protected: what is there is neither read nor replaced.
		Kept := FileRead(Folder . "\history")
		FileDelete(Folder . "\key"), FileAppend(CryptoBase64Encode(_CHC_Bytes(64, 3)), Folder . "\key", "UTF-8-RAW")
		Again := _CHC_Service(Folder), Again.Start()
		AssertFalse(Again.Usage()["stored"], "nothing is written without the key")
		AssertEqual("refused", Again.Usage()["reason"])
		AssertTrue(Again.Copied("in memory", _CHC_Place()), "the history works in memory")
		Again.Ports.Pass(60), Again.Stop()
		AssertEqual(Kept, FileRead(Folder . "\history"), "the file waits for its key")
	}
	_CHC_With(Check)
}
Test("clipboard history: a key Windows refuses leaves the file alone (clipboard-history)", _CHC_Refused)

_CHC_Ends() {
	Check(Folder) {
		Service := _CHC_Service(Folder), Service.Start()
		Service.Copied("4821", _CHC_Place()), Service.Copied("a text", _CHC_Place())
		Service.Ports.Pass(3700)
		AssertEqual(1, Service.History.Clips.Length, "the code left after its hour, with nothing asked")
		AssertEqual("a text", Service.History.Clips[1].text)
		Service.Stop()
	}
	_CHC_With(Check)
}
Test("clipboard history: a copy leaves on time by itself (clipboard-history)", _CHC_Ends)

_CHC_Quiet() {
	Said := []
	Heard(Args*) {
		for Value in Args
			Said.Push(IsSet(Value) ? String(Value) : "")
	}
	Fakes := []
	for Fn in [LoggerDebug, LoggerInfo, LoggerWarn, LoggerError, LoggerStart, LoggerSuccess]
		Fakes.Push([Fn, Heard])
	Check(Folder) {
		Service := _CHC_Service(Folder), Service.Start()
		Place := _CHC_Place(Map("app", "zebra.exe", "label", "Zebra Viewer"))
		Service.Copied("wombat text", Place)
		Service.Patch(Service.History.Clips[1].id, Map("name", "wombat name", "group", "wombat group"))
		Service.CopiedPicture("image/png", _CHC_Bytes(900, 5), Place)
		Service.Ports.Pass(5)
		; Every failure that has something to say: a cut picture, a broken line, a refused key.
		Id := Service.History.Clips[1].id
		FileDelete(Folder . "\pictures\" . Id), FileAppend("cut", Folder . "\pictures\" . Id, "UTF-8-RAW")
		Service.Picture(Id, (*) => 0), Service.Ports.Pass(5), Service.Stop()
		FileAppend("`nbroken", Folder . "\history", "UTF-8-RAW")
		Again := _CHC_Service(Folder), Again.Start(), Again.Forget(), Again.Stop()
	}
	_HUI_With(Fakes, () => _CHC_With(Check))
	AssertTrue(Said.Length > 5, "the history does speak: " . Said.Length)
	for Text in Said
		AssertFalse(RegExMatch(Text, "i)wombat|zebra"), "a log line names a copy or its application: " . Text)
}
Test("clipboard history: no log holds a copy, a name or an application (clipboard-history)", _CHC_Quiet)

_CHC_Apart() {
	global _ConfigDir
	Home := ClipboardHistory_Folder() . "\"
	; What is copied, exported or sent is taken from these folders, none of which holds the history's.
	for Name, Place in Map("the configuration", _ConfigDir, "the default configuration", AppFoldersDefaultConfigDir(),
			"the logs", LoggerLogsDir(), "the metrics", KL_MetricsDirFor(_ConfigDir)) {
		Place := StrReplace(RTrim(Place, "\/"), "/", "\") . "\"
		AssertFalse(InStr(Home, Place) == 1 || InStr(Place, Home) == 1, Name . " and the history share no folder")
	}
}
Test("clipboard history: no backup, export or report reads its folder (clipboard-history)", _CHC_Apart)
