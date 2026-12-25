; tests/unit/ai/nav_event_owner/test_native_plan_marshalling.ahk

; ==============================================================================
; MODULE: Native Plan Marshalling
; DESCRIPTION:
; The routes a navigation or profile plan becomes, the bytes the native owner
; receives for them and the swaps they open. The exports are fakes.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Navigation routes =======
; ====================================
; ====================================
_LNQP_AssertRoute(Expected, Route, Message) {
	AssertEqual(8, Route.Count, Message)
	for Index, Name in ["axis", "action", "modifiers", "pass_through", "code", "delta", "target", "input_level"]
		AssertEqual(Expected[Index], Route[Name], Message . " " . Name)
}

; A plan whose third entry has the physical identity ``Identity``.
_LNQP_PlanWith(Identity, Position := 3) {
	Plan := _LNEO_Plan()
	Plan[Position]["physical_id"] := Identity
	return Plan
}

_LNQP_BindingsCase() {
	Routes := _LLM_NavEventOwnerNativeBindings(_LNEO_Plan())
	AssertEqual(12, Routes.Length)
	_LNQP_AssertRoute([2, 1, 0x0F, 1, 0x100, -1, 0, 1], Routes[1], "the parked Up cycle")
	_LNQP_AssertRoute([2, 1, 0x0E, 1, 0x100, 1, 0, 1], Routes[2], "the parked Down cycle")
	for Index, Code in [0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30]
		_LNQP_AssertRoute([1, 2, 0, 0, Code, 0, Index, 1], Routes[Index + 2], "validation digit " . Index)
	for Row in [["^vk0031", 1, 0x01, 0x31], ["!vk0031", 1, 0x02, 0x31], ["+vk0031", 1, 0x04, 0x31],
			["#vk0031", 1, 0x08, 0x31], ["^!+#sc0002", 2, 0x0F, 0x02], ["^^VK00Ff", 1, 0x01, 0xFF],
			["SC0148", 2, 0, 0x148], ["scABCD", 2, 0, 0xABCD]] {
		Route := _LLM_NavEventOwnerNativeBindings(_LNQP_PlanWith(Row[1]))[3]
		_LNQP_AssertRoute([Row[2], 2, Row[3], 0, Row[4], 0, 1, 1], Route, Row[1])
	}
}
Test("native plan: every entry becomes one physical route", _LNQP_BindingsCase)

_LNQP_MalformedCase() {
	Short := _LNEO_Plan(), Short.Pop()
	Long := _LNEO_Plan(), Long.Push(Long[3])
	Hole := _LNEO_Plan(), Hole.Delete(12)
	Plain := _LNEO_Plan(), Plain[12] := "vk0031"
	for Plan in [0, "plan", Map(), Short, Long, Hole, Plain]
		AssertEqual(0, _LLM_NavEventOwnerNativeBindings(Plan), "malformed plan " . A_Index)
	for Position in [1, 3]
		for Identity in ["", "*vk0031", "vk031", "vk00031", "xk0031", "vk003g", "~vk0031", " vk0031", "vk0031 "]
			AssertEqual(0, _LLM_NavEventOwnerNativeBindings(_LNQP_PlanWith(Identity, Position)),
				"identity <" . Identity . "> at " . Position)
	for Target in [-1, 11, "1", 1.0, ""] {
		Plan := _LNEO_Plan()
		Plan[12]["jump_idx"] := Target
		AssertEqual(0, _LLM_NavEventOwnerNativeBindings(Plan), "target <" . Target . ">")
		Plan[2]["jump_idx"] := Target, Plan[12]["jump_idx"] := 10
		AssertEqual(0, _LLM_NavEventOwnerNativeBindings(Plan)[2]["target"], "a cycle route has no target")
	}
	Plan := _LNEO_Plan()
	Plan[3].Delete("jump_idx"), Plan[4]["jump_idx"] := 0
	Routes := _LLM_NavEventOwnerNativeBindings(Plan)
	AssertEqual(0, Routes[3]["target"], "an absent target is none")
	AssertEqual(0, Routes[4]["target"], "zero is a valid absence of target")
	Plan[3].Delete("physical_id")
	AssertEqual(0, _LLM_NavEventOwnerNativeBindings(Plan), "an entry without a key")
}
Test("native plan: a malformed entry refuses the whole plan", _LNQP_MalformedCase)

; Copies ``Size`` bytes the native side was given.
_LNQP_Copy(Source, Size) {
	Copy := Buffer(Size, 0)
	DllCall("RtlMoveMemory", "Ptr", Copy, "Ptr", Source, "Ptr", Size)
	return Copy
}

_LNQP_AssertBytes(Bytes, Offset, Fields, Message) {
	Types := ["UChar", "UChar", "UChar", "UChar", "UShort", "Char", "UChar", "UChar"], At := Offset
	for Index, Type in Types {
		AssertEqual(Fields[Index], NumGet(Bytes, At, Type), Message . " field " . Index)
		At += Type == "UShort" ? 2 : 1
	}
	AssertEqual(0, NumGet(Bytes, At, "UChar") + NumGet(Bytes, At + 1, "UShort"), Message . " padding")
}

_LNQP_PreparePlanCase() {
	State := {Status: 0, Bytes: 0}
	State.Write := (Args) => (State.Bytes := _LNQP_Copy(Args[1], 144), NumPut("UInt64", 0x1234567890, Args[3]))
	_LNQF_WithExport("ErgoptiNav_PreparePlan", 3, State, Body)
	Body(Asked) {
		AssertEqual(0, _LLM_NavEventOwnerNativePreparePlan([]), "a malformed plan prepares nothing")
		AssertEqual(0, State.Calls.Length)
		AssertEqual(0x1234567890, _LLM_NavEventOwnerNativePreparePlan(_LNEO_Plan()), "the native generation")
		AssertEqual(12, State.Calls[1][2] & 0xFFFFFFFF, "twelve routes cross")
		_LNQP_AssertBytes(State.Bytes, 0, [2, 1, 0x0F, 1, 0x100, -1, 0, 1], "the Up route")
		_LNQP_AssertBytes(State.Bytes, 12, [2, 1, 0x0E, 1, 0x100, 1, 0, 1], "the Down route")
		for Index, Code in [0x31, 0x32, 0x33, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x30]
			_LNQP_AssertBytes(State.Bytes, 12 * (Index + 1), [1, 2, 0, 0, Code, 0, Index, 1], "digit " . Index)
		State.Status := 3
		_LNQF_AssertRefused("Navigation owner plan preparation failed with status 3",
			_LLM_NavEventOwnerNativePreparePlan.Bind(_LNEO_Plan()))
		State.Status := 0, State.DeleteProp("Write")
		AssertEqual(0, _LLM_NavEventOwnerNativePreparePlan(_LNEO_Plan()), "no generation was prepared")
	}
}
Test("native plan: twelve routes cross in one twelve-byte layout", _LNQP_PreparePlanCase)





; ===============================
; ===============================
; ======= 2/ Profile swap =======
; ===============================
; ===============================
_LNQP_ProfilePlan(Changes*) {
	Plan := []
	for Index, Identity in ["vk0031", "^vk0032", "!vk0033", "+vk0034", "#vk0035", "^!+#sc0007", "sc0008", "VK0038", "^+SC01FF"]
		Plan.Push(Map("profile_idx", Index, "physical_id", Identity))
	Loop Changes.Length // 2
		Plan[Changes[A_Index * 2 - 1]]["physical_id"] := Changes[A_Index * 2]
	return Plan
}

_LNQP_ProfileSwapCase() {
	State := {Status: 0}
	State.Write := (Args) => (State.Bytes := _LNQP_Copy(Args[2], 108), State.Owner := _LNQP_Copy(Args[4], 24),
		NumPut("UInt64", 0x700000007, Args[5]), NumPut("UShort", 0x105, Args[6]))
	_LNQF_WithExport("ErgoptiNav_BeginProfileSwap", 6, State, Body)
	Body(Asked) {
		Reply := _LLM_NavEventOwnerNativeBeginProfileSwap(5, _LNQP_ProfilePlan(), 901, 9)
		AssertEqual(2, Reply.Count)
		AssertEqual(0x700000007, Reply["ticket"])
		AssertEqual(0x105, Reply["pending_mask"])
		AssertEqual(5, State.Calls[1][1], "the expected owner crosses first")
		AssertEqual(9, State.Calls[1][3] & 0xFFFFFFFF, "nine routes cross")
		for Index, Row in [[1, 0, 0x31], [1, 1, 0x32], [1, 2, 0x33], [1, 4, 0x34], [1, 8, 0x35], [2, 15, 7],
				[2, 0, 8], [1, 0, 0x38], [2, 5, 0x1FF]]
			_LNQP_AssertBytes(State.Bytes, (Index - 1) * 12, [Row[1], 3, Row[2], 0, Row[3], 0, Index, 1], "profile " . Index)
		_LNQP_AssertOwner(State.Owner, [901, 901, 9, 0, 0])
		_LLM_NavEventOwnerNativeBeginProfileSwap(901, _LNQP_ProfilePlan(), 0, 0)
		_LNQP_AssertOwner(State.Owner, [0, 0, 0, 0, 0])
		_LLM_NavEventOwnerNativeBeginProfileSwap(0, _LNQP_ProfilePlan(), 1, 1)
		_LNQP_AssertOwner(State.Owner, [1, 1, 1, 0, 0])
		_LNQP_AssertProfileStatuses(State)
	}
}

_LNQP_AssertOwner(Owner, Expected) {
	for Index, Field in [["UInt64", 0], ["UInt64", 8], ["UChar", 16], ["UChar", 17], ["UChar", 18]]
		AssertEqual(Expected[Index], NumGet(Owner, Field[2], Field[1]), "owner field " . Index)
}

_LNQP_AssertProfileStatuses(State) {
	Begin := _LLM_NavEventOwnerNativeBeginProfileSwap.Bind(0, _LNQP_ProfilePlan(), 1, 1)
	for Status in [5, 8] {
		State.Status := Status
		AssertEqual(0, Begin(), "a busy or stale owner refuses quietly")
	}
	State.Status := 4
	_LNQF_AssertRefused("Profile hotkey owner preparation failed with status 4", Begin)
	State.Status := 0, State.DeleteProp("Write")
	Reply := Begin()
	AssertEqual(0, Reply["ticket"] + Reply["pending_mask"], "nothing written is nothing issued")
}
Test("native plan: nine profile routes cross with their owner", _LNQP_ProfileSwapCase)

_LNQP_ProfileArgumentsCase() {
	global _LLM_NavEventOwnerReportTimes
	Saved := _LLM_NavEventOwnerReportTimes
	Calls := []
	State := {Status: 0}
	try _LNQF_WithExport("ErgoptiNav_BeginProfileSwap", 6, State, Body)
	finally _LLM_NavEventOwnerReportTimes := Saved
	Body(Asked) {
		Plan := _LNQP_ProfilePlan()
		for Row in [[0, 0, 1, 1, "1", "1"], [-1, Plan, 1, 1, "1", "1"], ["5", Plan, 1, 1, "1", "1"],
				[0, Plan, -1, 1, "-1", "1"], [0, Plan, "1", 1, "String", "1"], [0, Plan, 1, -1, "1", "-1"],
				[0, Plan, 1, "1", "1", "String"], [0, Plan, 1, 10, "1", "10"], [0, Plan, 0, 1, "0", "1"],
				[0, Plan, 1, 0, "1", "0"], [0, Plan, 1.5, 1, "Float", "1"]] {
			_LLM_NavEventOwnerReportTimes := Map()
			AssertEqual(0, _LLM_NavEventOwnerNativeBeginProfileSwap(Row[1], Row[2], Row[3], Row[4]), "argument set " . A_Index)
			_LNAF_AssertReported("Profile hotkey owner preparation received an invalid argument set (new_token="
				. Row[5] . ", profile_count=" . Row[6] . ")", "a caller bug is named")
		}
		_LLM_NavEventOwnerReportTimes := Map()
		for Identity in ["*vk0031", "vk031", "vk00031", "xk0031", "?vk0031", "vk0031 "]
			AssertEqual(0, _LLM_NavEventOwnerNativeBeginProfileSwap(0, _LNQP_ProfilePlan(9, Identity), 1, 1),
				"identity <" . Identity . ">")
		AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count, "an unreadable key is no argument mistake")
		AssertEqual(0, State.Calls.Length, "no invalid plan reaches the native side")
	}
}
Test("native plan: a profile swap with inconsistent arguments is named, not sent", _LNQP_ProfileArgumentsCase)





; ===============================
; ===============================
; ======= 3/ Surface swap =======
; ===============================
; ===============================
_LNQP_SurfaceSwapCase() {
	State := {Status: 0}
	State.Write := (Args) => (State.Owner := _LNQP_Copy(Args[2], 24), NumPut("UInt64", 0x900000009, Args[3]))
	_LNQF_WithExport("ErgoptiNav_BeginOwnerSwap", 3, State, Body)
	Body(Asked) {
		AssertEqual(0x900000009, _LLM_NavEventOwnerNativeBeginSwap(4, 901, 7, 3, 1), "the native ticket")
		AssertEqual(4, State.Calls[1][1], "the replaced owner crosses first")
		_LNQP_AssertOwner(State.Owner, [901, 901, 7, 3, 1])
		_LLM_NavEventOwnerNativeBeginSwap(4, 1, 7, 3)
		_LNQP_AssertOwner(State.Owner, [1, 1, 7, 3, 0])
		_LLM_NavEventOwnerNativeBeginSwap(4, 0, 7, 3, 1)
		_LNQP_AssertOwner(State.Owner, [0, 0, 0, 0, 0])
		State.Status := 8
		AssertEqual(-1, _LLM_NavEventOwnerNativeBeginSwap(4, 901, 7, 3, 1), "a stale repaint retries")
		for Required in [0, 2]
			_LNQF_AssertRefused("Navigation owner surface preparation failed with status 8",
				_LLM_NavEventOwnerNativeBeginSwap.Bind(4, 901, 7, 3, Required))
		State.Status := 5
		_LNQF_AssertRefused("Navigation owner surface preparation failed with status 5",
			_LLM_NavEventOwnerNativeBeginSwap.Bind(4, 901, 7, 3, 1))
		State.Status := 0, State.DeleteProp("Write")
		AssertEqual(0, _LLM_NavEventOwnerNativeBeginSwap(4, 901, 7, 3), "no ticket was issued")
	}
}
Test("native plan: a surface swap stages the new owner and its index", _LNQP_SurfaceSwapCase)





; ================================
; ================================
; ======= 4/ Test dispatch =======
; ================================
; ================================
_LNQP_DispatchCase() {
	State := {Status: 0}
	State.Write := (Args) => (State.Event := _LNQP_Copy(Args[1], 16),
		NumPut("UChar", 1, "UChar", 2, "UChar", 200, "UChar", 0, "UInt64", 0xA00000001, Args[2]))
	_LNQF_WithExport("ErgoptiNav_TestDispatch", 2, State, Body)
	Body(Asked) {
		Event := _LNEO_NativeEvent(0x137, 0x148, 5, 2, 1, 0x1122334455667788)
		Result := _LLM_NavEventOwnerNativeTestDispatch(Event)
		_LNQP_AssertEvent(State.Event, [0x137, 0x148, 5, 2, 1, 0, 0x1122334455667788])
		AssertEqual(4, Result.Count)
		for Name, Value in Map("disposition", 1, "receipt_created", 2, "route_idx", 200, "seq", 0xA00000001)
			AssertEqual(Value, Result[Name], Name)
		_LLM_NavEventOwnerNativeTestDispatch(Map())
		_LNQP_AssertEvent(State.Event, [0, 0, 0, 0, 0, 0, 0])
		for Value in [0, "event", [Event]]
			AssertEqual(0, _LLM_NavEventOwnerNativeTestDispatch(Value), "only a Map is an event")
		AssertEqual(2, State.Calls.Length)
		State.Status := 2
		_LNQF_AssertRefused("Navigation test dispatch failed with status 2",
			_LLM_NavEventOwnerNativeTestDispatch.Bind(Event))
	}
}

_LNQP_AssertEvent(Bytes, Expected) {
	for Index, Field in [["UShort", 0], ["UShort", 2], ["UChar", 4], ["UChar", 5], ["UChar", 6], ["UChar", 7], ["UInt64", 8]]
		AssertEqual(Expected[Index], NumGet(Bytes, Field[2], Field[1]), "event field " . Index)
}
Test("native plan: a dispatched event keeps every field", _LNQP_DispatchCase)
