; tests/unit/ai/nav_event_owner/test_profile_order_admission.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Profile Order Admission
; DESCRIPTION:
; Which profile plans, orders, candidate sets and pending masks the owner accepts
; before it asks the native port to change anything.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================================
; ===================================================
; ======= 1/ Plans, orders and candidate sets =======
; ===================================================
; ===================================================
_LPOA_PlanWith(Index, Entry) {
	Plan := _LNEO_ProfilePlan()
	Plan[Index] := Entry
	return Plan
}

_LPOA_PlanTable() {
	AssertTrue(_LLM_NavEventOwnerProfilePlanIsValid(_LNEO_ProfilePlan()),
		"nine distinct routes numbered one to nine are the only valid plan")
	Short := _LNEO_ProfilePlan()
	Short.Pop()
	Long := _LNEO_ProfilePlan()
	Long.Push(Map("profile_idx", 10, "physical_id", "^vk0099"))
	Hole := _LNEO_ProfilePlan()
	Hole.Delete(5)
	Twin := _LNEO_ProfilePlan()
	Twin[9]["physical_id"] := Twin[8]["physical_id"]
	for Name, Plan in Map(
		"an integer", 0, "a string", "", "a map", Map(),
		"no route", [], "eight routes", Short, "ten routes", Long,
		"an unset route", Hole, "two routes on one key", Twin,
		"a first route that is no map", _LPOA_PlanWith(1, 1),
		"a last route that is no map", _LPOA_PlanWith(9, "^vk0039"),
		"a first route without its index",
			_LPOA_PlanWith(1, Map("physical_id", "^vk0031")),
		"a last route without its index",
			_LPOA_PlanWith(9, Map("physical_id", "^vk0039")),
		"a route with its neighbor's index",
			_LPOA_PlanWith(4, Map("profile_idx", 5, "physical_id", "^vk0034")),
		"a route without a key", _LPOA_PlanWith(3, Map("profile_idx", 3)),
		"a route with an empty key",
			_LPOA_PlanWith(3, Map("profile_idx", 3, "physical_id", "")),
		"a route whose key is a number",
			_LPOA_PlanWith(3, Map("profile_idx", 3, "physical_id", 33)))
		AssertEqual(false, _LLM_NavEventOwnerProfilePlanIsValid(Plan),
			"a plan is refused with " . Name)
}

Test("LLM nav event owner: a profile plan is nine distinct numbered routes",
	_LPOA_PlanTable)

_LPOA_OrderTable() {
	Nine := ["a", "b", "c", "d", "e", "f", "g", "h", "i"]
	for Order in [[], ["a"], ["b", "a"], Nine] {
		Copy := _LLM_NavEventOwnerProfileOrderClone(Order)
		AssertTrue(Copy is Array, "an order of distinct ids is accepted")
		AssertFalse(ObjPtr(Copy) == ObjPtr(Order),
			"the owner must keep its own copy of the order")
		AssertEqual(Order.Length, Copy.Length, "the copy keeps every profile")
		for Index, Id in Order
			AssertEqual(Id, Copy[Index], "the copy keeps the order")
	}
	Ten := Nine.Clone()
	Ten.Push("j")
	for Name, Order in Map("a map", Map("a", 1), "a string", "a", "ten profiles", Ten,
		"an empty id", ["a", ""], "a numeric id", ["a", 2], "a repeated id", ["a", "b", "a"]) {
		Result := _LLM_NavEventOwnerProfileOrderClone(Order)
		AssertTrue(Result is Integer, "an order is refused with " . Name)
		AssertEqual(0, Result, "the refusal is zero with " . Name)
	}
}

Test("LLM nav event owner: a profile order is at most nine distinct ids",
	_LPOA_OrderTable)

_LPOA_IdSetTable() {
	Given := Map("a", 1, "b", 2)
	Copy := _LLM_NavEventOwnerProfileIdSet(Given)
	AssertTrue(Copy is Map && ObjPtr(Copy) != ObjPtr(Given),
		"a set of ids is copied, so a later edit cannot change an admission")
	AssertEqual(2, Copy.Count)
	AssertEqual(2, Copy["b"])
	Ten := _LLM_NavEventOwnerProfileIdSet(
		["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"])
	AssertTrue(Ten is Map, "more profiles may exist than the nine with a hotkey")
	AssertEqual(10, Ten.Count)
	AssertTrue(Ten.Has("j") && Ten.Has("a"), "the set holds every listed id")
	AssertEqual(0, _LLM_NavEventOwnerProfileIdSet([]).Count, "no profile is a valid set")
	for Name, Ids in Map("a string", "a", "an integer", 3, "an empty id", [""],
		"a numeric id", [7], "a repeated id", ["a", "a"]) {
		Result := _LLM_NavEventOwnerProfileIdSet(Ids)
		AssertTrue(Result is Integer, "a candidate set is refused with " . Name)
		AssertEqual(0, Result, "the refusal is zero with " . Name)
	}
}

Test("LLM nav event owner: a candidate set holds distinct nonempty ids",
	_LPOA_IdSetTable)





; ====================================================
; ====================================================
; ======= 2/ Published order and pending masks =======
; ====================================================
; ====================================================
_LPOA_Entry(Order, Active := true, Retired := false) {
	return {Order: Order, Active: Active, Retired: Retired}
}

_LPOA_MatchCase(State) {
	global _LLM_NavEventOwnerActiveProfileToken, _LLM_NavEventOwnerProfileOwners
	_LLM_NavEventOwnerActiveProfileToken := 0
	AssertEqual(true, LLM_NavEventOwner_ProfileSurfaceMatches(["a"], 0),
		"no published owner matches disabled hotkeys")
	AssertEqual(true, LLM_NavEventOwner_ProfileSurfaceMatches(["a"], "1"),
		"only the integer one enables the hotkeys")
	AssertEqual(true, LLM_NavEventOwner_ProfileSurfaceMatches(["a"], 2),
		"only the integer one enables the hotkeys")
	AssertEqual(false, LLM_NavEventOwner_ProfileSurfaceMatches(["a", "a"], 0),
		"a malformed order matches nothing, even while disabled")
	_LLM_NavEventOwnerProfileOwners := Map(
		0, _LPOA_Entry(["a"]), -1, _LPOA_Entry(["a"]))
	AssertEqual(false, LLM_NavEventOwner_ProfileSurfaceMatches(["a"], 1),
		"token zero never names a published order")
	_LLM_NavEventOwnerActiveProfileToken := -1
	AssertEqual(false, LLM_NavEventOwner_ProfileSurfaceMatches(["a"], 1),
		"a negative token never names a published order")

	_LLM_NavEventOwnerActiveProfileToken := 1
	_LLM_NavEventOwnerProfileOwners := Map()
	AssertEqual(false, LLM_NavEventOwner_ProfileSurfaceMatches(["a"], 0),
		"a published owner does not match disabled hotkeys")
	AssertEqual(false, LLM_NavEventOwner_ProfileSurfaceMatches(["a"], 1),
		"a token without its order matches nothing")
	Cases := [
		["the exact order", _LPOA_Entry(["a", "b"]), ["a", "b"], true],
		["an empty order on both sides", _LPOA_Entry([]), [], true],
		["a swapped order", _LPOA_Entry(["b", "a"]), ["a", "b"], false],
		["another last id", _LPOA_Entry(["a", "c"]), ["a", "b"], false],
		["a longer published order", _LPOA_Entry(["a", "b", "c"]), ["a", "b"], false],
		["a shorter published order", _LPOA_Entry(["a"]), ["a", "b"], false],
		["an inactive owner", _LPOA_Entry(["a", "b"], false), ["a", "b"], false],
		["a retired owner", _LPOA_Entry(["a", "b"], true, true), ["a", "b"], false],
		["an owner without an order", _LPOA_Entry("ab"), ["a", "b"], false],
		["an entry that is no object", 7, ["a", "b"], false]]
	for Row in Cases {
		_LLM_NavEventOwnerProfileOwners := Map(1, Row[2])
		AssertEqual(Row[4], LLM_NavEventOwner_ProfileSurfaceMatches(Row[3], 1),
			"published profile order against " . Row[1])
	}
}

Test("LLM nav event owner: a profile surface matches only its exact published order",
	(*) => _LNAF_WithOwner(_LPOA_MatchCase))

_LPOA_MaskReadCase(State) {
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerQuarantined
	Calls := _LNAF_Answer(State, "profile_pending_mask", 5)
	for Token in [0, -1, "3", 3.0]
		AssertEqual(-1, _LLM_NavEventOwnerProfilePendingMask(Token),
			"an invalid token has an unknown mask")
	AssertEqual(0, Calls.Length, "an invalid token must not reach the port")
	AssertEqual(5, _LLM_NavEventOwnerProfilePendingMask(1),
		"token one is the first valid owner")
	AssertEqual(1, Calls[1][1], "the port is asked about that exact token")
	Other := Map("profile_pending_mask", (Token) => Token + 1)
	AssertEqual(5, _LLM_NavEventOwnerProfilePendingMask(4, Other),
		"an explicit port answers instead of the installed one")
	for Row in [[0, 0], [0x1FF, 0x1FF], [0x200, -1], [-1, -1], [-2, -1],
		["3", -1], [3.0, -1], ["", -1], [Error("mask"), -1]] {
		_LNAF_Answer(State, "profile_pending_mask", Row[1])
		AssertEqual(Row[2], _LLM_NavEventOwnerProfilePendingMask(3),
			"a mask outside nine bits, or none, is unknown")
	}
	Calls := _LNAF_Answer(State, "profile_pending_mask", 5)
	_LLM_NavEventOwnerStarted := false
	AssertEqual(0, _LLM_NavEventOwnerProfilePendingMask(3),
		"a stopped owner holds no profile receipt")
	_LLM_NavEventOwnerQuarantined := true
	AssertEqual(-1, _LLM_NavEventOwnerProfilePendingMask(3),
		"a quarantined owner cannot prove that nothing is pending")
	AssertEqual(0, Calls.Length, "neither state may ask the port")
	_LLM_NavEventOwnerStarted := true
}

Test("LLM nav event owner: a pending profile mask is nine bits or unknown",
	(*) => _LNAF_WithOwner(_LPOA_MaskReadCase))

_LPOA_MaskTable() {
	Nine := ["a", "b", "c", "d", "e", "f", "g", "h", "i"]
	All := _LLM_NavEventOwnerProfileIdSet(Nine)
	WithoutLast := All.Clone()
	WithoutLast.Delete("i")
	Two := _LPOA_Entry(["a", "b"])
	Full := _LPOA_Entry(Nine)
	for Row in [
		["nothing pending", Two, 0, Map(), true],
		["the first profile kept", Two, 1, Map("a", 1), true],
		["the first profile deleted", Two, 1, Map("b", 1), false],
		["the second profile kept", Two, 2, Map("b", 1), true],
		["the second profile deleted", Two, 2, Map("a", 1), false],
		["one of two deleted", Two, 3, Map("a", 1), false],
		["a bit beyond the order", Two, 4, All, false],
		["all nine kept", Full, 0x1FF, All, true],
		["the ninth deleted", Full, 0x100, WithoutLast, false],
		["the ninth deleted, eight others pending", Full, 0xFF, WithoutLast, true],
		["ten bits", Full, 0x200, All, false],
		["a negative mask", Full, -1, All, false],
		["a mask that is text", Full, "1", All, false],
		["candidates that are no set", Two, 0, ["a", "b"], false],
		["an owner without an order", _LPOA_Entry("ab"), 0, All, false],
		["no owner", 0, 0, All, false]]
		AssertEqual(Row[5],
			_LLM_NavEventOwnerProfileMaskIsAdmissible(Row[2], Row[3], Row[4]),
			"pending profiles against a candidate set: " . Row[1])
}

Test("LLM nav event owner: every pending profile must survive the candidate set",
	_LPOA_MaskTable)

_LPOA_CandidateCase(State) {
	global _LLM_NavEventOwnerProfileOwners
	Masks := Map(5, 0, 6, 0)
	Asked := []
	State.Port["profile_pending_mask"] := (Token) => (Asked.Push(Token), Masks[Token])
	AssertEqual(true, LLM_NavEventOwner_ProfileCandidateIsAdmissible([]),
		"without a published order any candidate set is admissible")
	AssertEqual(false, LLM_NavEventOwner_ProfileCandidateIsAdmissible("a"),
		"a malformed candidate set is never admissible")
	_LLM_NavEventOwnerProfileOwners := Map(
		5, _LPOA_Entry(["a", "b"]), 6, _LPOA_Entry(["b", "c"], false, true))
	AssertEqual(true, LLM_NavEventOwner_ProfileCandidateIsAdmissible(["z"]),
		"no pending receipt leaves every deletion admissible")
	AssertEqual(2, Asked.Length, "each retained order is asked for its receipts")
	AssertEqual(true, LLM_NavEventOwner_ProfileCandidateIsAdmissible(["c"], , 5),
		"a fenced token without a mask requires no more than its live receipts")
	Masks[6] := 2
	AssertEqual(false, LLM_NavEventOwner_ProfileCandidateIsAdmissible(["a", "b"]),
		"a retired order still protects its pending profile")
	AssertEqual(true, LLM_NavEventOwner_ProfileCandidateIsAdmissible(["c"]),
		"the pending profile alone is required")
	Masks[5] := 2
	AssertEqual(false, LLM_NavEventOwner_ProfileCandidateIsAdmissible(["c"], , 5),
		"a fenced token without a mask is still asked")

	; The mask read under the fence replaces the live one of that token alone.
	Masks := Map(5, 1, 6, 0)
	for Row in [["the fenced mask zero", 0, ["z"], true, 1],
		["a fenced mask of all nine", 0x1FF, ["a", "b"], false, 0],
		["a fenced second profile", 2, ["b"], true, 1],
		["a negative fenced mask", -1, ["b"], false, 1],
		["a fenced mask of ten bits", 0x200, ["a"], true, 2],
		["a fenced mask that is text", "2", ["a"], true, 2]] {
		Asked := []
		AssertEqual(Row[4], LLM_NavEventOwner_ProfileCandidateIsAdmissible(
			Row[3], State.Port, 5, Row[2]), "candidates against " . Row[1])
		AssertEqual(Row[5], Asked.Length, "live masks read with " . Row[1])
	}
	Other := Map("profile_pending_mask", (Token) => Token == 6 ? 1 : 0)
	AssertEqual(false, LLM_NavEventOwner_ProfileCandidateIsAdmissible(["a"], Other),
		"an explicit port is the one that is asked")
	_LLM_NavEventOwnerProfileOwners := Map(1, _LPOA_Entry(["a"]))
	Masks := Map(1, 1)
	AssertEqual(false, LLM_NavEventOwner_ProfileCandidateIsAdmissible(["z"], State.Port, , 0),
		"a mask without its token replaces no live one, not even the first owner's")
}

Test("LLM nav event owner: a profile deletion waits for every retained order",
	(*) => _LNAF_WithOwner(_LPOA_CandidateCase))
