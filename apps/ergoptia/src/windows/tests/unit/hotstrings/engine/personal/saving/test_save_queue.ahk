; tests/unit/hotstrings/engine/personal/saving/test_save_queue.ahk

; ==============================================================================
; MODULE: Two Saves At Once
; DESCRIPTION:
; Only one save of the personal hotstrings runs at a time. The newest one that
; arrives meanwhile waits and is told how it ended; an older one never undoes it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ One save =======
; ===========================
; ===========================

; Runs Body(World) on a file of its own with a fresh queue. World.Save(Text, …)
; saves one hotstring typing Text; World.Events lists what happened.
_PSQ_With(Body, Source := "") {
	Queue := _PersonalTomlLiveCommitState()
	Run(Path, Logged) {
		_PersonalTomlLiveCommitState(_PTIOCR_FreshCommitState())
		World := { Path: Path, Events: [], Logged: Logged, During: 0, Allowed: 0, Broken: 0 }
		Model(Text) {
			Data := _PRS_Model(_PSV_Row("x", Text))
			return Data
		}
		Reload(Data) {
			Typed := Data["sections"]["a"]["entries"][1]["output"]
			if World.Broken {
				World.Broken -= 1, World.Events.Push("broken:" . Typed)
				throw Error("no reload")
			}
			World.Events.Push("live:" . Typed)
			if World.During {
				Then := World.During, World.During := 0
				Then.Call()
			}
		}
		Save(This, Text, Ended := 0, Source := 0) => PersonalTomlCommitAndReload(Model(Text), , , , World.Allowed, Reload,
			Ended ? (Result) => World.Events.Push(Text . " ended " . Result) : 0, Source)
		World.DefineProp("Save", { Call: Save })
		Body.Call(World)
		Lease := _PersonalTomlWriteLeaseTryAcquire(Path)
		AssertTrue(_PersonalTomlWriteLeaseRelease(Lease), "the file is free at the end")
		AssertTrue(_PersonalTomlLiveCommitState().owner_active == false && _PersonalTomlLiveCommitState().pending == false, "nothing waits at the end")
	}
	try _PRS_WithFile(Source, Run)
	finally _PersonalTomlLiveCommitState(Queue)
}

_PSQ_Take(World) {
	Text := _JoinParts(World.Events)
	World.Events.Length := 0
	return Text
}

_PSQ_OnDisk(World) => _PFR_Text(ReadPersonalToml(true))

_PSQ_One() {
	global PERSONAL_TOML_COMMIT_OK, PERSONAL_TOML_COMMIT_FAILED
	Body(World) {
		Critical("On")
		Answer := World.Save("y", true), Held := A_IsCritical, Critical("Off")
		AssertEqual("1 1 live:y", Answer . " " . (Held > 0) . " " . _PSQ_Take(World), "a save that did not wait is told by its answer")
		AssertEqual("a=First: x>y/@2", _PSQ_OnDisk(World))
		for Allow in [() => 0, () => "yes", _PWS_Step([], "", Error("closed")), "nobody", 1] {
			World.Allowed := Allow
			AssertTrue(World.Save("z") == PERSONAL_TOML_COMMIT_FAILED)
			AssertEqual("", _PSQ_Take(World))
			AssertEqual("a=First: x>y/@2", _PSQ_OnDisk(World))
			AssertTrue((InStr(_PRS_Take(World.Logged), "PersonalToml: The personal-hotstring publication predicate failed: closed.") > 0) == (A_Index == 3))
		}
		World.Allowed := () => 2
		AssertTrue(World.Save("z") == PERSONAL_TOML_COMMIT_OK, "any other number allows")
		for Wrong in [[7, 0, "live reloader"], [0, 7, "completion callback"]] {
			AssertTrue(PersonalTomlCommitAndReload(_PRS_Model(), , , , , Wrong[1], Wrong[2]) == PERSONAL_TOML_COMMIT_FAILED)
			AssertEqual("PersonalToml: Refusing a personal-hotstring transaction with a non-callable " . Wrong[3] . ".", _PRS_Take(World.Logged))
		}
		AssertTrue(PersonalTomlCommitAndReload("x") == PERSONAL_TOML_COMMIT_FAILED)
		AssertEqual("PersonalToml: Refusing to write 'FILE': candidate data is not a Map.", _PRS_Take(World.Logged))
	}
	_PSQ_With(Body)
}
Test("save queue: a save is written, then taken over at once (personal-save-queue)", _PSQ_One)





; ==============================
; ==============================
; ======= 2/ Two at once =======
; ==============================
; ==============================

_PSQ_Two() {
	global PERSONAL_TOML_COMMIT_DEFERRED
	Body(World) {
		World.During := () => World.Events.Push("second:" . World.Save("b", true))
		AssertEqual(1, World.Save("a", true))
		AssertEqual("live:a second:2 live:b b ended 1", _PSQ_Take(World), "the second one waits, then runs")
		AssertEqual("a=First: x>b/@2", _PSQ_OnDisk(World))
		Three() => World.Events.Push("second:" . World.Save("b", true), "third:" . World.Save("c", true))
		World.During := Three
		World.Save("a")
		AssertEqual("live:a b ended 0 second:2 third:2 live:c c ended 1", _PSQ_Take(World), "only the newest of those that wait runs")
		AssertEqual("a=First: x>c/@2", _PSQ_OnDisk(World))
		World.During := () => World.Events.Push("second:" . World.Save("b"))
		World.Save("a")
		AssertEqual("live:a second:0", _PSQ_Take(World), "one that nobody could be told about is refused")
		AssertEqual("PersonalToml: Refusing to defer a personal-hotstring save without a terminal completion callback.", _PRS_Take(World.Logged))
		Other := _PersonalTomlWriteLeaseTryAcquire(World.Path)
		AssertEqual(0, World.Save("d", true), "the file is held by something else")
		_PersonalTomlWriteLeaseRelease(Other)
		AssertEqual("", _PSQ_Take(World))
	}
	_PSQ_With(Body)
}
Test("save queue: a save that arrives during another waits its turn (personal-save-queue)", _PSQ_Two)

_PSQ_NotTaken() {
	Body(World) {
		World.Broken := 1
		AssertEqual(0, World.Save("a"), "saved but not taken over at the first try")
		AssertEqual("broken:a live:a", _PSQ_Take(World), "it is tried once more")
		AssertEqual("PersonalToml: The personal hotstrings were saved but could not be reloaded: no reload.", _PRS_Take(World.Logged))
		AssertTrue(_PersonalTomlLiveCommitState().resync == false)
		World.Broken := 2
		AssertEqual(0, World.Save("b"))
		AssertEqual("broken:b broken:b", _PSQ_Take(World))
		AssertEqual("a=First: x>b/@2", _PSQ_OnDisk(World), "the file has it")
		World.Broken := 1
		AssertEqual(0, World.Save("c"), "what was saved before comes first")
		AssertEqual("broken:b", _PSQ_Take(World))
		AssertEqual("a=First: x>b/@2", _PSQ_OnDisk(World))
		AssertEqual(1, World.Save("c"))
		AssertEqual("live:b live:c", _PSQ_Take(World))
		AssertTrue(_PersonalTomlLiveCommitState().resync == false)
		_PRS_Take(World.Logged)
	}
	_PSQ_With(Body)
}
Test("save queue: a save the driver could not take over is taken over later (personal-save-queue)", _PSQ_NotTaken)

_PSQ_Moved() {
	Body(World) {
		global ScriptInformation
		World.During := () => ScriptInformation["PersonalTomlPath"] := World.Path . "2"
		AssertEqual(0, World.Save("a"), "the user chose another file during the save")
		AssertEqual("live:a", _PSQ_Take(World))
		Late := _PersonalTomlLiveCommitState().resync
		AssertTrue(IsObject(Late) && Late.FilePath == World.Path)
		AssertEqual(0, World.Save("b"), "what the old file still needs is never put in the new one")
		AssertEqual("", _PSQ_Take(World))
		AssertFalse(FileExist(World.Path . "2"))
		ScriptInformation["PersonalTomlPath"] := World.Path
		AssertEqual(1, World.Save("b"))
		AssertEqual("live:a live:b", _PSQ_Take(World))
	}
	_PSQ_With(Body)
}
Test("save queue: a file the user changes during a save keeps its own hotstrings (personal-save-queue)", _PSQ_Moved)

_PSQ_Ends() {
	Body(World) {
		Ended := (Result) => World.Events.Push("ended " . Result)
		Tell(Request) => (_PersonalTomlNotifyDeferredCompletion(Request, 1), _PSQ_Take(World))
		Request := { Deferred: true, CompletionFn: Ended }
		AssertEqual("ended 1", Tell(Request))
		AssertEqual("", Tell(Request), "told once")
		AssertEqual("", Tell({ Deferred: false, CompletionFn: Ended }) . Tell({ CompletionFn: Ended }) . Tell(0) . Tell({ Deferred: true, CompletionFn: 0 }))
		Tell({ Deferred: true, CompletionFn: _PWS_Step([], "", Error("window closed")) })
		AssertEqual("PersonalToml: Reporting a deferred personal-hotstring publication failed: window closed.", _PRS_Take(World.Logged))
		State := _PersonalTomlLiveCommitState()
		Lease := _PersonalTomlWriteLeaseTryAcquire(World.Path)
		State.owner_active := Lease
		Waits(Number) => { Generation: Number, FilePath: World.Path, CompletionFn: Ended }
		AssertEqual(2, _PersonalTomlQueueLiveRequest(Newest := Waits(5)))
		AssertEqual(0, _PersonalTomlQueueLiveRequest(Waits(4)), "an older one never takes the place")
		AssertTrue(State.pending == Newest)
		AssertEqual(0, _PersonalTomlQueueLiveRequest({ Generation: 9, FilePath: World.Path . "x", CompletionFn: Ended }), "another file")
		Claim := _PersonalTomlClaimPendingOrRelease(Lease, World.Path)
		AssertTrue(Claim.Request == Newest && Claim.Rejected == false && Claim.Released == false && State.pending == false && State.owner_active == Lease)
		State.pending := Elsewhere := { FilePath: World.Path . "x" }
		Claim := _PersonalTomlClaimPendingOrRelease(Lease, World.Path)
		AssertTrue(Claim.Request == false && Claim.Rejected == Elsewhere && Claim.Released == true && State.pending == false && State.owner_active == false)
		_PersonalTomlSetResyncOwned(Newest, Lease, true)
		AssertTrue(State.resync == false, "only the owner of the file decides")
		AssertTrue(_PersonalTomlRequestContextIsCurrent(0, Lease) == false && _PersonalTomlRequestContextIsCurrent(Newest, Lease) == false)
	}
	_PSQ_With(Body)
}
Test("save queue: who waits is told once how it ended (personal-save-queue)", _PSQ_Ends)





; ================================
; ================================
; ======= 3/ Interruptions =======
; ================================
; ================================

_PSQ_Window() {
	Body(World) {
		World.Broken := 2
		AssertEqual(0, World.Save("a"))
		AssertEqual("broken:a broken:a", _PSQ_Take(World))
		Opened(Source, Path, Window) {
			global _HsEdWeb_SessionEpoch
			_HsEdWeb_SessionEpoch := 8
			AssertEqual(0, World.Save("b", , Source))
			AssertEqual("", _PSQ_Take(World), "a window that is closed changes nothing, not even what an earlier save left")
			_HsEdWeb_SessionEpoch := 7
			World.During := () => World.During := () => _HsEdWeb_SessionEpoch := 8
			AssertEqual(0, World.Save("b", , Source), "the window closed while its save was taken over")
			AssertEqual("live:a live:b", _PSQ_Take(World), "and it is not tried again for nobody")
			AssertTrue(IsObject(_PersonalTomlLiveCommitState().resync), "it is taken over again at the next save")
			_HsEdWeb_SessionEpoch := 7
			AssertEqual(1, World.Save("c", , Source))
			AssertEqual("live:b live:c", _PSQ_Take(World))
			World.Broken := 2
			AssertEqual(0, World.Save("d", , Source))
			_PSQ_Take(World), Mine := FSReadUtf8Exact(Path), Reads := 0
			Read(File) {
				global _HsEdWeb_SessionEpoch
				if (++Reads == 2)
					_HsEdWeb_SessionEpoch := 8
				return Map("admitted", true, "present", true, "content", Mine)
			}
			AssertEqual(0, _HUI_With([[_PersonalTomlReadOpeningImage, Read]], () => World.Save("e", , Source)))
			AssertEqual("", _PSQ_Take(World), "closed while the file was read again")
			_HsEdWeb_SessionEpoch := 7
			FileAppend("# mine", Path, "UTF-8-RAW")
			AssertEqual(0, World.Save("e"), "the file is no longer what was saved")
			AssertEqual("", _PSQ_Take(World))
			FileOpen(Path, "w", "UTF-8-RAW").Write(Mine)
			AssertEqual(1, World.Save("e"))
			AssertEqual("live:d live:e", _PSQ_Take(World))
			_PRS_Take(World.Logged)
		}
		_PWC_Opened(World.Path, Opened)
	}
	_PSQ_With(Body)
}
Test("save queue: a window that closes stops its own save (personal-save-queue)", _PSQ_Window)

_PSQ_Broken() {
	Body(World) {
		global ScriptInformation
		Moved(Stage, File) => (FileMove(Stage, File, true), ScriptInformation["PersonalTomlPath"] := File . "2", 1)
		Live := (Data) => World.Events.Push("live")
		AssertEqual(0, PersonalTomlCommitAndReload(_PRS_Model(), , Moved, , , Live))
		AssertEqual("", _PSQ_Take(World), "the hotstrings of a file the user has left are not taken over")
		AssertTrue(InStr(_PRS_Take(World.Logged), "its suspend/path authority changed before live reload") > 0)
		ScriptInformation["PersonalTomlPath"] := World.Path
		AssertTrue(_PersonalTomlLiveCommitState().resync.FilePath == World.Path)
		AssertEqual(1, World.Save("a"))
		_PSQ_Take(World)
		AssertEqual(0, _HUI_With([[WritePersonalToml, (Args*) => _PWS_Step([], "", Error("no memory"))()]], () => World.Save("b")))
		AssertEqual("PersonalToml: Personal-hotstring durable/live publication failed: no memory.", _PRS_Take(World.Logged))
		Held := []
		Keep := [[_PersonalTomlWriteLeaseRelease, (Lease) => (Held.Push(Lease), false)]]
		for Second in [false, true] {
			World.During := Second ? () => World.Save("b", true) : 0
			AssertEqual(Second ? 1 : 0, _HUI_With(Keep, () => World.Save("a")), "a file that cannot be let go is no whole success")
			AssertEqual("PersonalToml: The personal-hotstring publication completed, but its exact path owner could not be released. | PersonalToml: The personal-hotstring path owner remained latched after its terminal publication outcome.", _PRS_Take(World.Logged))
			AssertEqual(2, Held.Length, "it is tried once more before the end")
			Held.Pop()
			_PersonalTomlWriteLeaseRelease(Held.Pop())
		}
		_PSQ_Take(World)
		Claims := 0
		Claim(Args*) {
			if (++Claims == 1)
				throw Error("no memory")
			return Func.Prototype.Call.Call(_PersonalTomlClaimPendingOrRelease, Args*)
		}
		World.During := () => World.Save("b", true)
		AssertEqual("Error: no memory", _HUI_With([[_PersonalTomlClaimPendingOrRelease, Claim]], () => _EXP_Answer(() => World.Save("a"))))
		AssertEqual("live:a b ended 0", _PSQ_Take(World), "the one that waited is told")
	}
	_PSQ_With(Body)
}
Test("save queue: a save that breaks leaves nothing behind (personal-save-queue)", _PSQ_Broken)
