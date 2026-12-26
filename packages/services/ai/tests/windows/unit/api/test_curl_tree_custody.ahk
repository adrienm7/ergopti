; tests/unit/ai/api/test_curl_tree_custody.ahk

; ==============================================================================
; MODULE: Wrapped Curl Tree Custody Tests
; DESCRIPTION:
; A wrapped curl launch hands its command and private environment to the shared
; tree runner, and keeps the returned task until the whole tree has ended. The
; runner is a recording stand-in here: no process is created.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Private Environment ================
; ===============================================
; ===============================================

; Reads a Unicode environment block back into names and values.
_LTC_ReadEnvironment(Block) {
	Values := Map(), Offset := 0
	while Offset < Block.Size && NumGet(Block, Offset, "UShort") {
		Entry := StrGet(Block.Ptr + Offset, "UTF-16")
		Separator := InStr(Entry, "=", true, 2)
		Values[SubStr(Entry, 1, Separator - 1)] := SubStr(Entry, Separator + 1)
		Offset += (StrLen(Entry) + 1) * 2
	}
	return Values
}

_LTC_EnvironmentIsPrivate() {
	Block := _LLM_CurlBuildEnvironment(Map("_ERGOPTI_CURL_COMMAND", 'curl "100% !x! & é"'))
	Values := _LTC_ReadEnvironment(Block)
	AssertEqual('curl "100% !x! & é"', Values["_ERGOPTI_CURL_COMMAND"], "the child reads the exact text")
	AssertTrue(Values.Count > 1, "the child keeps what this process inherited")
	AssertEqual("", EnvGet("_ERGOPTI_CURL_COMMAND"), "nothing is left in this process")
	for Invalid in [0, [], Map("a=b", "value"), Map("name", 5)]
		_LRL_AssertRefused("TypeError", "nvironment", _LLM_CurlBuildEnvironment.Bind(Invalid),
			"a malformed environment")
}
Test("curl tree: overrides reach the child and never this process", _LTC_EnvironmentIsPrivate)




; ===============================================
; ===============================================
; ======= 2/ Launch =============================
; ===============================================
; ===============================================

class _LTC_Task {
	Started := true
	Pid := 4242
	Observe := 0

	start() {
		if this.Observe
			this.Observe.Call()
		if this.Started is Error
			throw this.Started
		return this.Started
	}

	processId() {
		return this.Pid
	}

	requestTerminate() {
		return true
	}
}

_LTC_Factory(Seen, Task, Application, Command, Environment, Directory, Done, Chunk := "unset",
		Adopt := "unset", MaxBytes := "unset", Capture := "unset", Private := "unset") {
	Seen["arguments"] := [Application, Command, Environment, Directory, Chunk, Adopt, MaxBytes, Capture, Private]
	Seen["done"] := Done
	return Task
}

_LTC_LaunchPublishesCustodyFirst() {
	Seen := Map(), Task := _LTC_Task(), Environment := Buffer(4, 0)
	Pid := 0, Owner := 0, During := []
	Task.Observe := (*) => During.Push(Owner is Map ? "owned" : "lost", Pid, A_IsCritical > 0)
	_LLM_CurlArtifactRunTree("curl --version", Environment, "C:\work", &Pid, &Owner,
		_LTC_Factory.Bind(Seen, Task))
	Expected := [A_ComSpec, "curl --version", Environment, "C:\work", "unset", "unset", 0, false, true]
	for Index, Value in Expected
		AssertEqual(Value, Seen["arguments"][Index], "tree launch argument " . Index)
	AssertEqual("owned,0,1", _LRL_Joined(During), "the owner exists before the process can")
	AssertEqual(0, A_IsCritical, "the launch gives the message pump back")
	AssertEqual(4242, Pid)
	Fields := Map("pid", 4242, "handle", 0, "released", false, "releasing", false,
		"cleanup_debt_id", 0, "tree", Task, "terminal", 0)
	AssertEqual(Fields.Count, Owner.Count)
	for Key, Value in Fields
		AssertEqual(Value, Owner[Key], "tree owner field " . Key)

	Seen["done"].Call(28, "output", "errors")
	AssertEqual(28, Owner["terminal"]["exit"], "the runner's completion carries the exit code")
	AssertEqual(1, Owner["terminal"].Count, "the output of the child is not retained")
}
Test("curl tree: custody is published before the process starts", _LTC_LaunchPublishesCustodyFirst)

_LTC_LaunchRefusals() {
	Launch(Task, Command := "curl") {
		Pid := 0, Owner := 0
		_LLM_CurlArtifactRunTree(Command, Buffer(4, 0), "", &Pid, &Owner, (*) => Task)
	}
	for Command in ["", 0, 5, Map()]
		_LRL_AssertRefused("TypeError", "nonempty command string", Launch.Bind(_LTC_Task(), Command), "an empty command")
	Pid := 0, Owner := 0
	_LRL_AssertRefused("TypeError", "factory must be callable",
		() => _LLM_CurlArtifactRunTree("curl", Buffer(4, 0), "", &Pid, &Owner, "factory"), "a factory that is text")

	Stub := (*) => true
	for Task in [0, "task", {}, {start: Stub, requestTerminate: Stub}, {start: Stub, processId: Stub},
		{requestTerminate: Stub, processId: Stub}]
		_LRL_AssertRefused("TypeError", "canonical tree task", Launch.Bind(Task), "an incomplete tree task")
}
Test("curl tree: a malformed launch is refused by name", _LTC_LaunchRefusals)

_LTC_StartRefusals() {
	Launch(Started, NativePid) {
		Task := _LTC_Task(), Pid := 0, Owner := 0
		Task.Started := Started, Task.Pid := NativePid
		Err := _LRL_Thrown(() => _LLM_CurlArtifactRunTree("curl", Buffer(4, 0), "", &Pid, &Owner, (*) => Task))
		AssertEqual(0, A_IsCritical, "a failed launch gives the message pump back")
		AssertTrue(Owner is Map && Owner["tree"] == Task, "a failed launch still names what must be cleaned")
		AssertEqual(Err ? 0 : NativePid, Owner["pid"], "only a valid identity is recorded")
		return Err
	}
	for Started in [0, 2, "1", ""]
		AssertEqual("The wrapped curl tree could not start.", Launch(Started, 4242).Message)
	Failure := Error("controlled start failure")
	AssertTrue(Launch(Failure, 4242) == Failure, "the runner's own error reaches the caller")
	for NativePid in [0, -5, "4242", 4242.0]
		AssertEqual("The wrapped curl tree returned an invalid native identity.", Launch(true, NativePid).Message)
	AssertEqual(0, Launch(true, 1), "one is a process identity")
}
Test("curl tree: a tree that did not start keeps its task for the cleanup", _LTC_StartRefusals)




; ===============================================
; ===============================================
; ======= 3/ Release ============================
; ===============================================
; ===============================================

_LTC_ReleaseOwner(Receipt := true) {
	Task := _LRL_Task()
	Task.Receipt := Receipt
	return Map("tree", Task, "released", false, "terminal", 0)
}

_LTC_ReleaseWithTermination() {
	Owner := _LTC_ReleaseOwner(), Task := Owner["tree"]
	AssertEqual(true, _LLM_CurlTryReleaseTree(Owner, true))
	AssertEqual(1, Task.Calls)
	AssertEqual(0, Owner["tree"], "a released owner drops its task")
	AssertEqual(true, Owner["released"])
	for Receipt in [0, 2, "1", "", Error("controlled termination failure")] {
		Owner := _LTC_ReleaseOwner(Receipt), Task := Owner["tree"]
		AssertEqual(false, _LLM_CurlTryReleaseTree(Owner, true), "only true means that the whole tree ended")
		AssertTrue(Owner["tree"] == Task && Owner["released"] == false, "the task stays for the retry")
	}
	AssertEqual(0, A_IsCritical)
}
Test("curl tree: a termination counts only once the whole tree has ended", _LTC_ReleaseWithTermination)

_LTC_ReleaseAfterCompletion() {
	for Unfinished in [0, "", 1, "missing"] {
		Owner := _LTC_ReleaseOwner(), Task := Owner["tree"]
		if Unfinished == "missing"
			Owner.Delete("terminal")
		else
			Owner["terminal"] := Unfinished
		AssertEqual(false, _LLM_CurlTryReleaseTree(Owner, false), "a running tree cannot be released")
		AssertTrue(Owner["tree"] == Task && Owner["released"] == false)
		AssertEqual(0, Task.Calls, "and it is not terminated either")
	}
	Owner := _LTC_ReleaseOwner(), Task := Owner["tree"]
	_LLM_CurlTreeCompleted(Owner, 0)
	AssertEqual(0, Owner["terminal"]["exit"])
	AssertEqual(true, _LLM_CurlTryReleaseTree(Owner, false))
	AssertEqual(0, Task.Calls, "a finished tree needs no termination")
	AssertEqual(0, Owner["tree"])
	AssertEqual(true, Owner["released"])
}
Test("curl tree: a natural end releases the tree without a termination", _LTC_ReleaseAfterCompletion)
