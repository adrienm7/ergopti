; tests/unit/ai/ui_mutation/lifecycle_fixture.ahk

; ==============================================================================
; MODULE: Lifecycle Mutation Fixture
; DESCRIPTION:
; Shared state owner of the lifecycle mutation tests. Every case runs against
; private menu, auxiliary, lifecycle and logger state, may replace neighbouring
; production functions through a scoped seam, and gets everything put back.
; Registers no test itself.
;
; A closure cannot read the variable of a `for` loop, which AutoHotkey unsets
; again: the cases copy it to an ordinary local first.
; ==============================================================================

#Requires AutoHotkey v2.0

; A menu state whose reads and writes a case can observe or interrupt.
class _LifecycleMut_ObservedMap extends Map {
	OnRead := 0
	OnWrite := 0

	__Item[Key] {
		get {
			if IsObject(this.OnRead)
				this.OnRead.Call(Key)
			return super[Key]
		}
		set {
			super[Key] := Value
			if IsObject(this.OnWrite)
				this.OnWrite.Call(Key, Value)
		}
	}

	Get(Key, Default?) {
		if IsObject(this.OnRead)
			this.OnRead.Call(Key)
		return super.Get(Key, Default?)
	}
}

/** One case's captured log lines, menu builds and scoped function seams. */
class _LifecycleMut_Env {
	__New() {
		this.Logs := []
		this.Builds := []
		this.Stubs := []
		this.Calls := []
	}

	/**
	 * Answers a production neighbour's calls until the case ends. A call made
	 * by name and one made through the function object both reach Impl.
	 */
	Stub(Fn, Impl) {
		Fn.DefineProp("Call", {Call: (Self, Args*) => Impl(Args*)})
		this.Stubs.Push(Fn)
	}

	/** Stubs Fn with a recorder that logs Name and its arguments, then answers Result. */
	Record(Fn, Name, Result := "") {
		this.Stub(Fn, (Args*) => (this.Calls.Push({Name: Name, Args: Args}), Result))
	}

	/** The recorded call names, in order. */
	Names() {
		Joined := ""
		for Entry in this.Calls
			Joined .= (A_Index > 1 ? "," : "") . Entry.Name
		return Joined
	}

	/** How many captured lines are exactly "[Level] [Tag] Body" after their time. */
	Logged(Level, Tag, Body) {
		Expected := " [" . Level . "] [" . Tag . "] " . Body
		Count := 0
		for Line in this.Logs {
			if SubStr(Line, -StrLen(Expected)) == Expected
				Count += 1
		}
		return Count
	}

	/** Forgets the captured lines, and the last one the logger would not repeat. */
	ClearLogs() {
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		this.Logs := []
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	}

	/** How many lines were captured at Level. */
	LevelCount(Level) {
		Count := 0
		for Line in this.Logs {
			if InStr(Line, " [" . Level . "] [", true)
				Count += 1
		}
		return Count
	}

	Release() {
		for Fn in this.Stubs {
			if Fn.HasOwnProp("Call")
				Fn.DeleteProp("Call")
		}
		this.Stubs := []
	}
}

_LifecycleMut_Menu(Backend := "ollama", Enabled := true) {
	return Map("backend", Backend, "enabled", Enabled, "api_entry_id", "remote-a",
		"model", "local-a", "bootstrap_pending", "untouched")
}

/** Asserts that both Maps hold exactly the same keys with identical values. */
_LifecycleMut_AssertMap(Expected, Actual, Message) {
	AssertTrue(Actual is Map, Message . ": a Map")
	AssertEqual(Expected.Count, Actual.Count, Message . ": number of keys")
	for Key, Value in Expected {
		AssertTrue(Actual.Has(Key), Message . ": key " . Key)
		AssertEqual(Value, Actual[Key], Message . ": " . Key)
		AssertEqual(Type(Value), Type(Actual[Key]), Message . ": type of " . Key)
	}
}

/** Asserts that Callback raises exactly this class and message. */
_LifecycleMut_AssertRaises(Callback, ErrorClass, Text, Message) {
	Caught := 0
	try Callback()
	catch as Err
		Caught := Err
	AssertTrue(IsObject(Caught), Message . ": must raise")
	AssertEqual(ErrorClass.Prototype.__Class, Type(Caught), Message . ": error class")
	AssertEqual(Text, Caught.Message, Message . ": error text")
}

/** Runs Body(Env) on private state and restores every value it may replace. */
_LifecycleMut_Run(Body) {
	global _LLM_Menu, Features, _LLM_BackendLifecycleEpoch, _LLM_BackendLifecycleReadyContinuation
	global _LLM_MenuBuildCoordinator, _LLM_AuxGeneration, _LLM_AuxOwnerCounter, _LLM_AuxOwners
	global _LLM_AuxCleanupDebt, _LLM_AuxCleanupDebtCounter, _LLM_InstalledTagsCache, _LLM_InstalledTagsCacheAt
	global _LLM_Menu_DeleteReconcilePending, _LLM_Menu_EnableAdmission, LLM_OLLAMA_BASE_URL
	global _LLM_CurlCleanupDebt, _LLM_CurlCleanupRetryTimer, _LLM_ManagedBootstrap, ConfigurationFile
	global _LLM_Deps_State, _LLM_Ollama_IsReady, LLM_API_PROVIDERS, _LLM_Menu_ApiPrivateAuthorityGeneration
	global _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED, _LOGGER_WARN_ENABLED, _LOGGER_ERROR_ENABLED
	global _LOGGER_FLUSH_ACTIVE, _LOGGER_FORCE_FLUSH_PENDING, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS
	global _LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT
	global _LastErrTime, LOGGER_RING_BUFFER, LOGGER_RING_CURSOR
	Env := _LifecycleMut_Env()
	HadCache := IsSet(_LLM_InstalledTagsCache), HadAt := IsSet(_LLM_InstalledTagsCacheAt)
	HadPending := IsSet(_LLM_Menu_DeleteReconcilePending)
	SavedCache := HadCache ? _LLM_InstalledTagsCache : 0
	SavedAt := HadAt ? _LLM_InstalledTagsCacheAt : 0
	SavedPending := HadPending ? _LLM_Menu_DeleteReconcilePending : 0
	Saved := [_LLM_Menu, Features, _LLM_BackendLifecycleEpoch, _LLM_BackendLifecycleReadyContinuation,
		_LLM_MenuBuildCoordinator, _LLM_AuxGeneration, _LLM_AuxOwnerCounter, _LLM_AuxOwners,
		_LLM_AuxCleanupDebt, _LLM_AuxCleanupDebtCounter, _LLM_Menu_EnableAdmission, LLM_OLLAMA_BASE_URL,
		_LLM_CurlCleanupDebt, _LLM_CurlCleanupRetryTimer, _LLM_ManagedBootstrap, ConfigurationFile,
		_LLM_Deps_State, _LLM_Ollama_IsReady, LLM_API_PROVIDERS, _LLM_Menu_ApiPrivateAuthorityGeneration]
	SavedLog := [_LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED, _LOGGER_WARN_ENABLED, _LOGGER_ERROR_ENABLED,
		_LOGGER_FLUSH_ACTIVE, _LOGGER_FORCE_FLUSH_PENDING, _LOGGER_PENDING, _LOGGER_PENDING_ERRORS,
		_LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_LEVEL, _LOGGER_DEDUP_COUNT,
		_LastErrTime, LOGGER_RING_BUFFER, LOGGER_RING_CURSOR]
	WasSuspended := A_IsSuspended
	WasCritical := A_IsCritical
	SavedResponder := TestMsgBoxResponder()
	try {
		_LLM_Menu := _LifecycleMut_Menu()
		_LLM_BackendLifecycleEpoch := 10
		_LLM_BackendLifecycleReadyContinuation := 0
		_LLM_MenuBuildCoordinator := LLMMenuBuildCoordinator(
			() => (Env.Builds.Push(_LLM_MenuBuildCoordinator.LatestReason), 1), () => false)
		_LLM_AuxGeneration := 41, _LLM_AuxOwnerCounter := 0, _LLM_AuxOwners := Map()
		_LLM_AuxCleanupDebt := Map(), _LLM_AuxCleanupDebtCounter := 0
		_LLM_InstalledTagsCache := ["initial"], _LLM_InstalledTagsCacheAt := 777
		_LLM_Menu_DeleteReconcilePending := Map()
		_LLM_Menu_EnableAdmission := 0
		LLM_OLLAMA_BASE_URL := "http://127.0.0.1:18148"
		_LLM_CurlCleanupDebt := Map(), _LLM_CurlCleanupRetryTimer := 0
		_LLM_ManagedBootstrap := 0
		_LLM_Deps_State := "pending"
		_LLM_Ollama_IsReady := false
		_LOGGER_TEST_SINK := (Line) => Env.Logs.Push(Line)
		_LOGGER_INFO_ENABLED := true, _LOGGER_WARN_ENABLED := true, _LOGGER_ERROR_ENABLED := true
		; The real logger keeps its lines in memory: no file append is admitted.
		_LOGGER_FLUSH_ACTIVE := true, _LOGGER_FORCE_FLUSH_PENDING := false
		_LOGGER_PENDING := [], _LOGGER_PENDING_ERRORS := []
		_LOGGER_REPEAT_ENABLED := false
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_LEVEL := "INFO", _LOGGER_DEDUP_COUNT := 0
		_LastErrTime := 0, LOGGER_RING_BUFFER := [], LOGGER_RING_CURSOR := 0
		Body.Call(Env)
	} finally {
		Env.Release()
		Critical(WasCritical)
		if A_IsSuspended != WasSuspended
			Suspend(WasSuspended)
		TestMsgBoxResponder(SavedResponder)
		if HasMethod(_LLM_CurlCleanupRetryTimer, "Call")
			SetTimer(_LLM_CurlCleanupRetryTimer, 0)
		_LLM_Menu := Saved[1], Features := Saved[2]
		_LLM_BackendLifecycleEpoch := Saved[3], _LLM_BackendLifecycleReadyContinuation := Saved[4]
		_LLM_MenuBuildCoordinator := Saved[5]
		_LLM_AuxGeneration := Saved[6], _LLM_AuxOwnerCounter := Saved[7], _LLM_AuxOwners := Saved[8]
		_LLM_AuxCleanupDebt := Saved[9], _LLM_AuxCleanupDebtCounter := Saved[10]
		_LLM_Menu_EnableAdmission := Saved[11], LLM_OLLAMA_BASE_URL := Saved[12]
		_LLM_CurlCleanupDebt := Saved[13], _LLM_CurlCleanupRetryTimer := Saved[14]
		_LLM_ManagedBootstrap := Saved[15], ConfigurationFile := Saved[16]
		_LLM_Deps_State := Saved[17], _LLM_Ollama_IsReady := Saved[18], LLM_API_PROVIDERS := Saved[19]
		_LLM_Menu_ApiPrivateAuthorityGeneration := Saved[20]
		_LLM_InstalledTagsCache := HadCache ? SavedCache : unset
		_LLM_InstalledTagsCacheAt := HadAt ? SavedAt : unset
		_LLM_Menu_DeleteReconcilePending := HadPending ? SavedPending : unset
		_LOGGER_TEST_SINK := SavedLog[1], _LOGGER_INFO_ENABLED := SavedLog[2]
		_LOGGER_WARN_ENABLED := SavedLog[3], _LOGGER_ERROR_ENABLED := SavedLog[4]
		_LOGGER_FLUSH_ACTIVE := SavedLog[5], _LOGGER_FORCE_FLUSH_PENDING := SavedLog[6]
		_LOGGER_PENDING := SavedLog[7], _LOGGER_PENDING_ERRORS := SavedLog[8]
		_LOGGER_REPEAT_ENABLED := SavedLog[9], _LOGGER_DEDUP_KEY := SavedLog[10]
		_LOGGER_DEDUP_LEVEL := SavedLog[11], _LOGGER_DEDUP_COUNT := SavedLog[12]
		_LastErrTime := SavedLog[13], LOGGER_RING_BUFFER := SavedLog[14], LOGGER_RING_CURSOR := SavedLog[15]
	}
}
