; tests/unit/hotstrings/engine/personal/saving/test_save_queue_edges.ahk

; ==============================================================================
; MODULE: Who Waits For A Save
; DESCRIPTION:
; A save of the personal hotstrings holds its file until it ends. Whoever waits
; meanwhile is told once how it ended, and a save that lost its file changes
; nothing of what now holds it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ One request =======
; ==============================
; ==============================

; A request as the queue holds it: saves one hotstring typing Text.
_PQE_Request(World, Number, Text) => {
	Generation: Number, FilePath: World.Path, Candidate: _PRS_Model(_PSV_Row("x", Text)), WriterFn: 0, ReplaceFn: 0, DeleteFn: 0, AuthorizeFn: 0,
	ReloadFn: (Data) => World.Events.Push("live:" . Text), CompletionFn: (Result) => World.Events.Push(Text . " ended " . Result),
	OpeningSource: 0, Deferred: true
}

_PQE_LostFile() {
	Body(World) {
		Lease := _PersonalTomlWriteLeaseTryAcquire(World.Path), Request := _PQE_Request(World, 1, "a")
		Request.AuthorizeFn := () => (World.Events.Push("asked"), 1)
		Current() => _PersonalTomlRequestContextIsCurrent(Request, Lease)
		AssertTrue(Current() == true)
		AssertTrue(_HUI_With([[PersonalTomlPath, _PWS_Step([], "", Error("no place"))]], Current) == false, "nobody knows which file is chosen")
		Request.OpeningSource := 5
		AssertTrue(Current() == false, "a window that is no window")
		Request.OpeningSource := 0
		AssertTrue(_PersonalTomlAuthorizeLiveRequest(Request, Lease) == true)
		AssertExact("asked", _PSQ_Take(World))
		_PersonalTomlWriteLeaseRelease(Lease)
		AssertTrue(_PersonalTomlAuthorizeLiveRequest(Request, Lease) == false, "the file was let go")
		AssertTrue(_PersonalTomlSetResyncOwned(Request, Lease) == false)
		AssertTrue(_PersonalTomlReloadRequestOwned(Request, Lease) == false)
		AssertTrue(_PersonalTomlPublishRequestOwned(Request, Lease) == PERSONAL_TOML_COMMIT_FAILED)
		AssertExact("", _PSQ_Take(World), "nobody is asked, nothing is taken over")
		AssertExact("", _PRS_Take(World.Logged), "and no write is tried")
		AssertFalse(FileExist(World.Path))
	}
	_PSQ_With(Body)
}
Test("save queue: a save that lost its file does nothing more (personal-save-queue-edges)", _PQE_LostFile)

_PQE_StillNeeded() {
	Body(World) {
		Lease := _PersonalTomlWriteLeaseTryAcquire(World.Path), State := _PersonalTomlLiveCommitState()
		AssertTrue(_PersonalTomlSetResyncOwned(_PQE_Request(World, 5, "new"), Lease) == true)
		AssertTrue(_PersonalTomlSetResyncOwned(_PQE_Request(World, 4, "old"), Lease, false) == true)
		AssertTrue(IsObject(State.resync) && State.resync.Generation == 5, "an older save does not forget what a newer one still needs")
		AssertTrue(_PersonalTomlSetResyncOwned(_PQE_Request(World, 5, "new"), Lease, false) == true)
		AssertTrue(State.resync == false)
		_PersonalTomlWriteLeaseRelease(Lease)
	}
	_PSQ_With(Body)
}
Test("save queue: what a save still needs is forgotten once it has it (personal-save-queue-edges)", _PQE_StillNeeded)

_PQE_Permission() {
	Body(World) {
		World.Allowed := "nobody"
		AssertTrue(World.Save("a") == PERSONAL_TOML_COMMIT_FAILED)
		AssertTrue(InStr(_PRS_Take(World.Logged), "predicate failed") == 0, "nobody was asked, so nobody failed to answer")
		AssertFalse(FileExist(World.Path))
	}
	_PSQ_With(Body)
}
Test("save queue: a permission nobody can give is refused without an error (personal-save-queue-edges)", _PQE_Permission)

_PQE_ToldOnce() {
	Body(World) {
		Request := _PQE_Request(World, 1, "a"), Ended := Request.CompletionFn
		_PersonalTomlNotifyDeferredCompletion(Request, 1)
		AssertExact("a ended 1", _PSQ_Take(World))
		AssertTrue(_PersonalTomlQueueLiveRequest(Request) == PERSONAL_TOML_COMMIT_FAILED, "who was told does not wait again")
		AssertExact("PersonalToml: Refusing to defer a personal-hotstring save without a terminal completion callback.", _PRS_Take(World.Logged))
		Request.CompletionFn := Ended
		_PersonalTomlNotifyDeferredCompletion(Request, 0)
		AssertExact("", _PSQ_Take(World), "the end it was told stays the end")
	}
	_PSQ_With(Body)
}
Test("save queue: a request that was told its end is over (personal-save-queue-edges)", _PQE_ToldOnce)

; The number of a request is what tells its answer from the others'.
_PQE_Renumbered() {
	Body(World) {
		Request := _PQE_Request(World, 1, "a")
		Request.ReloadFn := (Data) => Request.Generation := 2
		AssertExact("0", String(_EXP_Answer(() => _PersonalTomlTryPublishRequest(Request))), "never told as saved")
	}
	_PSQ_With(Body)
}
Test("save queue: a request that is no longer itself is no success (personal-save-queue-edges)", _PQE_Renumbered)





; =================================
; =================================
; ======= 2/ Those who wait =======
; =================================
; =================================

_PQE_SameNumber() {
	Body(World) {
		State := _PersonalTomlLiveCommitState(), State.owner_active := Lease := _PersonalTomlWriteLeaseTryAcquire(World.Path)
		First := _PQE_Request(World, 5, "first"), Second := _PQE_Request(World, 5, "second")
		AssertTrue(_PersonalTomlQueueLiveRequest(First) == PERSONAL_TOML_COMMIT_DEFERRED)
		AssertTrue(_PersonalTomlQueueLiveRequest(Second) == PERSONAL_TOML_COMMIT_DEFERRED)
		AssertTrue(State.pending == Second, "the last one asked waits")
		AssertExact("first ended 0", _PSQ_Take(World))
		State.pending := State.owner_active := false
		_PersonalTomlWriteLeaseRelease(Lease)
	}
	_PSQ_With(Body)
}
Test("save queue: of two with one number, the last one waits (personal-save-queue-edges)", _PQE_SameNumber)

; Someone waits though no save runs: a save that starts settles it first.
_PQE_LeftWaiting() {
	Starts(Number, Expected, Typed) {
		Body(World) {
			State := _PersonalTomlLiveCommitState(), State.pending := _PQE_Request(World, Number, "w")
			World.During := () => World.Events.Push(State.pending == false ? "alone" : "someone waits")
			AssertEqual(1, World.Save("a"))
			AssertExact(Expected, _PSQ_Take(World), "number " . Number)
			AssertExact("a=First: x>" . Typed . "/@2", _PSQ_OnDisk(World))
		}
		_PSQ_With(Body)
	}
	Starts(0, "w ended 0 live:a alone", "a")
	Starts(1, "w ended 0 live:a alone", "a")
	Starts(2, "live:a someone waits live:w w ended 1", "w")
}
Test("save queue: a save takes the place of an older one left waiting, not of a newer one (personal-save-queue-edges)", _PQE_LeftWaiting)

_PQE_WaitsForAnotherFile() {
	Body(World) {
		State := _PersonalTomlLiveCommitState()
		Elsewhere := _PQE_Request(World, 9, "w"), Elsewhere.FilePath := World.Path . "2"
		World.During := () => State.pending := Elsewhere
		AssertEqual(1, World.Save("a"))
		AssertExact("live:a w ended 0", _PSQ_Take(World), "it is told, since nobody will save it")
		AssertFalse(FileExist(World.Path . "2"))
		Later := _PQE_Request(World, 10, "later")
		Elsewhere := _PQE_Request(World, 9, "w"), Elsewhere.FilePath := World.Path . "2"
		Elsewhere.CompletionFn := (Result) => State.pending := Later
		World.During := () => State.pending := Elsewhere
		AssertEqual(1, World.Save("b"))
		AssertTrue(State.pending == Later, "the save was over when this one came")
		AssertExact("live:b", _PSQ_Take(World))
		State.pending := false
	}
	_PSQ_With(Body)
}
Test("save queue: one that waits for another file is told it is not saved (personal-save-queue-edges)", _PQE_WaitsForAnotherFile)





; =======================================
; =======================================
; ======= 3/ The hold on the file =======
; =======================================
; =======================================

_PQE_LetGoMeanwhile() {
	Body(World) {
		State := _PersonalTomlLiveCommitState(), Other := 0
		Lost := "PersonalToml: The personal-hotstring publication completed, but its exact path owner could not be released."
		World.During := () => World.Events.Push(_ConfigWriteLeaseCurrent(World.Path).kind)
		AssertEqual(1, World.Save("a"))
		AssertExact("live:a personal-toml-personal-hotstrings-live-publication", _PSQ_Take(World), "the holder says what it does")
		World.During := () => _PersonalTomlWriteLeaseRelease(State.owner_active)
		AssertEqual(0, World.Save("a"), "the file was let go during the save")
		AssertExact(Lost, _PRS_Take(World.Logged), "nothing holds it any more, and the log does not say so")
		AssertTrue(State.owner_active == false)
		AnotherTakes() {
			_PersonalTomlWriteLeaseRelease(State.owner_active)
			State.owner_active := Other := _PersonalTomlWriteLeaseTryAcquire(World.Path)
		}
		World.During := AnotherTakes
		AssertEqual(0, World.Save("b"))
		AssertExact(Lost, _PRS_Take(World.Logged))
		AssertTrue(State.owner_active == Other && _PersonalTomlWriteLeaseOwns(Other, World.Path), "the new holder keeps it")
		State.owner_active := false
		_PersonalTomlWriteLeaseRelease(Other)
	}
	_PSQ_With(Body)
}
Test("save queue: a save whose file was let go leaves the new holder alone (personal-save-queue-edges)", _PQE_LetGoMeanwhile)

_PQE_CannotLetGo() {
	Body(World) {
		State := _PersonalTomlLiveCommitState(), State.owner_active := Lease := _PersonalTomlWriteLeaseTryAcquire(World.Path)
		Claim := _HUI_With([[_PersonalTomlWriteLeaseRelease, (*) => false]], () => _PersonalTomlClaimPendingOrRelease(Lease, World.Path))
		AssertTrue(Claim.Released == false && State.owner_active == Lease, "a file that is still held keeps its holder")
		_PersonalTomlWriteLeaseRelease(Lease), State.owner_active := false
		Seen := [], Held := 0
		Keeps(Token) {
			Seen.Push(A_IsCritical > 0 ? "alone" : "interrupted"), Held := Token
			return false
		}
		_HUI_With([[_PersonalTomlWriteLeaseRelease, Keeps]], () => World.Save("a"))
		AssertExact("alone alone", _JoinParts(Seen), "no key comes between the last look at who waits and the end")
		_PersonalTomlWriteLeaseRelease(Held), _PRS_Take(World.Logged), State.owner_active := false
	}
	_PSQ_With(Body)
}
Test("save queue: a file that cannot be let go is tried again alone (personal-save-queue-edges)", _PQE_CannotLetGo)

; Two saves at once must not get one number.
_PQE_Numbers() {
	Body(World) {
		State := _PTIOCR_FreshCommitState(), Number := 0, Seen := Map()
		Note() => Seen[A_IsCritical > 0 ? "alone" : "interrupted"] := true
		State.DefineProp("next_generation", { get: (This) => (Note(), Number), set: (This, Value) => (Note(), Number := Value) })
		_PersonalTomlLiveCommitState(State)
		AssertEqual(1, World.Save("a"))
		AssertTrue(Number == 1 && Seen.Count == 1 && Seen.Has("alone"), "nothing comes between reading a number and taking it")
	}
	_PSQ_With(Body)
}
Test("save queue: a save takes its number alone (personal-save-queue-edges)", _PQE_Numbers)





; ============================================
; ============================================
; ======= 4/ What an earlier save left =======
; ============================================
; ============================================

; Leaves a save « old » whose file held Image and that is still to be taken over.
_PQE_Leave(World, Image) {
	Old := _PQE_Request(World, 0, "old"), Old.DurableImage := Image
	_PersonalTomlLiveCommitState().resync := Old
}

_PQE_LeftGone() {
	Body(World) {
		_PQE_Leave(World, "")
		AssertEqual(0, World.Save("a"), "a file that is gone is not one with nothing in it")
		AssertExact("", _PSQ_Take(World))
		AssertFalse(FileExist(World.Path))
		FileAppend("", World.Path)
		AssertEqual(1, World.Save("a"))
		AssertExact("live:old live:a", _PSQ_Take(World))
	}
	_PSQ_With(Body)
}
Test("save queue: what an earlier save left needs its file (personal-save-queue-edges)", _PQE_LeftGone)

_PQE_LeftAndClosed() {
	Body(World) {
		Opened(Source, Path, Window) {
			_PQE_Leave(World, "[[a]]")
			Reads := 0, Lease := _PersonalTomlWriteLeaseTryAcquire(Path), Request := _PQE_Request(World, 1, "a"), Request.OpeningSource := Source
			Closes(Args*) {
				global _HsEdWeb_SessionEpoch
				_HsEdWeb_SessionEpoch := 8
				return true
			}
			Read(File) => (Reads += 1, Map("admitted", true, "present", true, "content", "[[a]]"))
			Answer := _HUI_With([[_PersonalTomlOpeningImageMatches, Closes], [_PersonalTomlReadOpeningImage, Read]], () => _PersonalTomlPublishRequestOwned(Request, Lease))
			AssertTrue(Answer == PERSONAL_TOML_COMMIT_FAILED, "the window closed before the earlier save was looked at")
			AssertEqual(0, Reads, "its file is not read for nobody")
			AssertExact("", _PSQ_Take(World))
			_PersonalTomlWriteLeaseRelease(Lease)
		}
		_PWC_Opened(World.Path, Opened)
	}
	_PSQ_With(Body, "[[a]]")
}
Test("save queue: a closed window does not finish an earlier save (personal-save-queue-edges)", _PQE_LeftAndClosed)

_PQE_LeftNoPlace() {
	Body(World) {
		_PQE_Leave(World, "[[a]]")
		Lost := false
		Read(File) => (Lost := true, Map("admitted", true, "present", true, "content", "[[a]]"))
		Place() {
			if Lost {
				Lost := false
				throw Error("no place")
			}
			return World.Path
		}
		AssertEqual(0, _HUI_With([[_PersonalTomlReadOpeningImage, Read], [PersonalTomlPath, Place]], () => World.Save("a")))
		AssertExact("PersonalToml: Personal-hotstring durable/live publication failed: no place.", _PRS_Take(World.Logged), "the log says why")
		AssertExact("", _PSQ_Take(World))
		AssertExact("[[a]]", FSReadUtf8Exact(World.Path))
	}
	_PSQ_With(Body, "[[a]]")
}
Test("save queue: an earlier save is not finished when the chosen file is unknown (personal-save-queue-edges)", _PQE_LeftNoPlace)

_PQE_RebuiltOnce() {
	Body(Path, Logged) {
		Asked := []
		Timer(_This, Fn, Period := 250, Args*) => Fn == HotstringPrefixWatcherRebuildIndex ? Asked.Push(Period) : 0
		_HUI_With([[HotstringsPersonalSections, (*) => []], [HotstringsLoadPersonalSections, (*) => 0]],
			() => _EXP_WithPorts(Map(SetTimer, Timer), ReloadPersonalHotstrings))
		AssertExact("-120", _JoinParts(Asked), "once, not again and again")
	}
	_PRS_WithFile("[[a]]", Body)
}
Test("personal reload: the suggestions are rebuilt a single time (personal-save-queue-edges)", _PQE_RebuiltOnce)

_PQE_NotRebuilt() {
	Body(Path, Logged) {
		Said := []
		Timer(_This, Fn, Args*) {
			if (Fn == HotstringPrefixWatcherRebuildIndex)
				throw Error("no timer")
		}
		_HUI_With([[HotstringsPersonalSections, (*) => []], [HotstringsLoadPersonalSections, (*) => 0],
			[LoggerError, (Tag, Text, Values*) => Said.Push(Format(Text, Values*))]],
			() => _EXP_WithPorts(Map(SetTimer, Timer), ReloadPersonalHotstrings))
		AssertExact("Could not arm the preview-index resync after reloading the personal hotstrings: no timer", _JoinParts(Said),
			"the hotstrings are loaded, and the log says what is old")
	}
	_PRS_WithFile("[[a]]", Body)
}
Test("personal reload: suggestions that cannot be rebuilt are said (personal-save-queue-edges)", _PQE_NotRebuilt)
