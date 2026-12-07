; hotstrings/engine/matcher/collisions.ahk

; ==============================================================================
; MODULE: Hotstring Collision Report
; DESCRIPTION:
; Finds the hotstrings the live HSE registry resolves against each other and
; says which one wins and why, in one compact line logged once per load.
;
; FEATURES & RATIONALE:
; 1. The AutoHotkey port of _shared/hotstrings/engine/matcher/collisions.lua:
;    an override is one case-folded trigger and completion kind registered by
;    several sections with different outputs; a mask is an identity entry
;    (arrê > arrê) hiding a shorter, lower-ranked entry ending its trigger. Both
;    replay _shared/tests/corpus/hotstrings/collision_report_vectors.json.
; 2. One order: effective priority, then trigger length, then registration
;    order (project-hotstring-collision-order); the reason names the deciding
;    step, a personal entry outranking a bundled one being its own reason.
; 3. Private specs never reach a record: their trigger is a fragment of a
;    secret and must never be logged.
;
; Record Maps hold trigger, output, auto, exact, priority, label, personal and
; order (registration rank, lower first), as the shared corpus spells them.
; ==============================================================================




; =====================================
; =====================================
; ======= 1/ Ranking ==================
; =====================================
; =====================================

; Whether record A outranks record B under the shared collision order.
; @param A {Map}
; @param B {Map}
; @returns {Boolean}
_HSE_CollisionBeats(A, B) {
	if (A["priority"] != B["priority"])
		return A["priority"] > B["priority"]
	if (A["tlen"] != B["tlen"])
		return A["tlen"] > B["tlen"]
	return A["order"] < B["order"]
}

; The step of the collision order that decided between a winner and a loser.
; @param Winner {Map}
; @param Loser {Map}
; @returns {String} "personal", "priority" or "order".
_HSE_CollisionReason(Winner, Loser) {
	if (Winner["priority"] != Loser["priority"])
		return (Winner["personal"] and !Loser["personal"]) ? "personal" : "priority"
	return "order"
}

; Whether a record types back exactly what triggered it.
; @param R {Map}
; @returns {Boolean}
_HSE_CollisionIsIdentity(R) {
	if (R["output"] == R["trigger"])
		return true
	return !R["exact"] and (StrLower(R["output"]) == R["fold"])
}

; Sorts an Array in place with a "comes first" predicate (insertion sort: the
; lists are short and the order must be stable).
; @param Items {Array}
; @param First {Func} (A, B) => true when A comes before B.
_HSE_CollisionSort(Items, First) {
	Loop Items.Length - 1 {
		Index := A_Index + 1
		Item := Items[Index]
		Slot := Index
		while (Slot > 1 and First(Item, Items[Slot - 1])) {
			Items[Slot] := Items[Slot - 1]
			Slot -= 1
		}
		Items[Slot] := Item
	}
}




; =====================================
; =====================================
; ======= 2/ Detection ================
; =====================================
; =====================================

; Detects the overrides and masks of a set of loaded records.
; @param Records {Array} Record Maps (see the module header).
; @returns {Map} "overrides": Maps trigger, winner, losers (Array), reason;
;          "masks": Maps trigger, label, hidden, hidden_label; each sorted by trigger.
HSE_CollisionDetect(Records) {
	Entries := []
	ByKey := Map()
	for Index, R in Records {
		if !(R is Map) or !R.Has("trigger") or R["trigger"] == "" or !R.Has("output") or !R.Has("label")
			throw ValueError("Collision record " . Index . " is malformed.")
		Fold := StrLower(R["trigger"])
		E := Map("trigger", R["trigger"], "output", R["output"], "auto", R["auto"] ? true : false,
			"exact", R["exact"] ? true : false, "priority", R["priority"], "label", R["label"],
			"personal", R["personal"] ? true : false, "order", R["order"], "fold", Fold,
			"tlen", StrLen(R["trigger"]))
		E["key"] := Fold . Chr(0x1F) . (E["auto"] ? "a" : "e")
		Entries.Push(E)
		if !ByKey.Has(E["key"])
			ByKey[E["key"]] := []
		ByKey[E["key"]].Push(E)
	}

	Overrides := []
	for _, List in ByKey {
		if (List.Length < 2)
			continue
		Sorted := List.Clone()
		_HSE_CollisionSort(Sorted, _HSE_CollisionBeats)
		Winner := Sorted[1]
		Seen := Map(Winner["label"], true)
		Losers := []
		Reason := ""
		Loop Sorted.Length - 1 {
			E := Sorted[A_Index + 1]
			Conflicting := !(Winner["exact"] and E["exact"] and !(Winner["trigger"] == E["trigger"]))
				and !(Winner["output"] == E["output"])
			if (!Seen.Has(E["label"]) and Conflicting) {
				Seen[E["label"]] := true
				Losers.Push(E["label"])
				if (Reason == "")
					Reason := _HSE_CollisionReason(Winner, E)
			}
		}
		if Losers.Length
			Overrides.Push(Map("trigger", Winner["trigger"], "winner", Winner["label"],
				"losers", Losers, "reason", Reason))
	}

	Masks := []
	for _, M in Entries {
		if !_HSE_CollisionIsIdentity(M)
			continue
		Kind := M["auto"] ? "a" : "e"
		; The longest hidden suffix first: it is the entry the mask exists for.
		Loop StrLen(M["fold"]) - 1 {
			Suffix := SubStr(M["fold"], A_Index + 1)
			Key := Suffix . Chr(0x1F) . Kind
			if !ByKey.Has(Key)
				continue
			Hidden := ""
			for _, E in ByKey[Key] {
				if (!_HSE_CollisionIsIdentity(E) and E["priority"] <= M["priority"]
						and (!IsObject(Hidden) or _HSE_CollisionBeats(E, Hidden)))
					Hidden := E
			}
			if IsObject(Hidden) {
				Masks.Push(Map("trigger", M["trigger"], "label", M["label"],
					"hidden", Hidden["trigger"], "hidden_label", Hidden["label"]))
				break
			}
		}
	}

	ByTrigger(A, B) {
		Order := StrCompare(A["trigger"], B["trigger"], true)
		if Order
			return Order < 0
		return StrCompare(A.Has("winner") ? A["winner"] : A["label"],
			B.Has("winner") ? B["winner"] : B["label"], true) < 0
	}
	_HSE_CollisionSort(Overrides, ByTrigger)
	_HSE_CollisionSort(Masks, ByTrigger)
	return Map("overrides", Overrides, "masks", Masks)
}




; =====================================
; =====================================
; ======= 3/ Formatting ===============
; =====================================
; =====================================

; Formats a report as one log line.
; @param Report {Map} As returned by HSE_CollisionDetect.
; @param Limit {Integer} Items named before « +K more »; the registry's
;   [hotstrings] collision_report_items when unset.
; @returns {String} The line; "" when there is nothing to report.
HSE_CollisionFormat(Report, Limit := unset) {
	if !IsSet(Limit)
		Limit := TimingsGet("hotstrings", "collision_report_items")
	Overrides := Report["overrides"]
	Masks := Report["masks"]
	Total := Overrides.Length + Masks.Length
	if !Total
		return ""
	Items := []
	for _, O in Overrides {
		if (Items.Length >= Limit)
			break
		Losers := ""
		for Index, Label in O["losers"]
			Losers .= (Index > 1 ? ", " : "") . Label
		Items.Push("'" . O["trigger"] . "' " . O["winner"] . " wins over " . Losers . " (" . O["reason"] . ")")
	}
	for _, M in Masks {
		if (Items.Length >= Limit)
			break
		Items.Push("'" . M["trigger"] . "' " . M["label"] . " masks '" . M["hidden"] . "' "
			. M["hidden_label"] . " (mask)")
	}
	Line := "Hotstring collisions: " . Overrides.Length . " overridden, " . Masks.Length . " masked"
	for _, Item in Items
		Line .= "; " . Item
	if (Total > Items.Length)
		Line .= "; +" . (Total - Items.Length) . " more"
	return Line . "."
}




; =====================================
; =====================================
; ======= 4/ Registry Report ==========
; =====================================
; =====================================

; The records of the live HSE registry, private and output-less specs left out.
; @returns {Array} Record Maps.
HSE_CollisionRecordsFromRegistry() {
	global HSE_RegistryByLastChar
	Records := []
	for _, Specs in HSE_RegistryByLastChar {
		for _, Spec in Specs {
			if (Spec.HasOwnProp("IsPrivate") and Spec.IsPrivate)
				continue
			if (Spec.HasOwnProp("IsRepeat") and Spec.IsRepeat)
				continue
			Output := Spec.PlainRepl
			if !(Output is String) or Output == ""
				continue
			Records.Push(Map("trigger", Spec.Trigger, "output", Output, "auto", Spec.Star,
				"exact", Spec.CaseSensitive, "priority", Spec.Priority, "label", Spec.Group,
				"personal", (Spec.HasOwnProp("Category") and Spec.Category == "personal"),
				"order", Spec.GroupOrder * 1000000000 + Spec.Seq))
		}
	}
	return Records
}

; Logs the collision line of the live registry once, when anything collides.
; @returns {String} The line logged, "" when nothing collides.
HSE_LogCollisions() {
	Line := HSE_CollisionFormat(HSE_CollisionDetect(HSE_CollisionRecordsFromRegistry()))
	if (Line != "")
		LoggerInfo("Hotstrings", "{1}", Line)
	return Line
}
