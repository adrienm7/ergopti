; tests/unit/hotstrings/engine/expander/test_game_chat_vision.ahk

; ==============================================================================
; MODULE: Game Chat Vision Tests (Windows)
; DESCRIPTION:
; The chat detection of game mode and chat mode. Replays the shared vectors macOS and
; Linux replay (_shared/tests/corpus/layouts/game_chat_vision_vectors.json)
; against the twin of game_chat_vision.lua: the references, the region looked
; at, the refusals and the pace of the looks.
; ==============================================================================

#Requires AutoHotkey v2.0

_GCVT_Vectors() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\layouts\game_chat_vision_vectors.json", "UTF-8"))
}

_GCVT_Null(Value) => (IsObject(Value) && Value == JSON_NULL)

; A stable rendering of a value: lists in order, maps sorted by key, numbers
; as Lua's tostring writes them (an integral float as an integer).
_GCVT_Render(Value) {
	if Value is Array {
		Parts := ""
		for Item in Value
			Parts .= (Parts == "" ? "" : ",") . _GCVT_Render(Item)
		return "[" . Parts . "]"
	}
	if Value is Map {
		if !Value.Count
			return "[]"
		Sorted := ""
		for Key in Value
			Sorted .= Key . "`n"
		Parts := ""
		for Key in StrSplit(Sort(RTrim(Sorted, "`n")), "`n")
			Parts .= (Parts == "" ? "" : ",") . Key . "=" . _GCVT_Render(Value[Key])
		return "{" . Parts . "}"
	}
	if IsObject(Value)
		return _GCVT_Null(Value) ? "nil" : "?"
	if Value is Float && Value == Floor(Value)
		return String(Integer(Value))
	if Value is Float
		return Format("{:.6f}", Value)
	return String(Value)
}

_GCVT_Settings() {
	Vectors := _GCVT_Vectors()
	for Vector in Vectors["valid"]
		AssertEqual(Vector["expected"] ? true : false, GameChatVision_ValidRef(Vector["ref"]), "valid #" . A_Index)
	for Vector in Vectors["resolve"]
		AssertEqual(_GCVT_Render(Vector["expected"]), _GCVT_Render(GameChatVision_Resolve(Map("layout", Vector["layout"]))), Vector["name"])
	for Vector in Vectors["ref_for"] {
		Ref := GameChatVision_RefFor(Map("apps", Vector["apps"]), Vector["platform"], Vector["app"])
		AssertEqual(_GCVT_Null(Vector["expected"]) ? "" : Vector["expected"], IsObject(Ref) ? Ref["image"] : "", Vector["app"])
	}
	for Vector in Vectors["write"] {
		Ref := _GCVT_Null(Vector["ref"]) ? 0 : Vector["ref"]
		Apps := GameChatVision_AppsWith(Map("apps", Vector["apps"]), Vector["platform"], Vector["app"], Ref)
		Names := []
		for Name in Apps
			Names.Push(Name)
		AssertEqual(_GCVT_Render(Vector["expected"]), _GCVT_Render(Names), Vector["name"])
	}
	for Vector in Vectors["image_name"]
		AssertEqual(Vector["expected"], GameChatVision_ImageName(Vector["platform"], Vector["app"]), Vector["app"])
}
Test("game chat vision: the references replay the shared vectors (game-chat-vision-settings)", _GCVT_Settings)

_GCVT_Region() {
	Vectors := _GCVT_Vectors()
	Limits := Vectors["limits"]
	for Vector in Vectors["selection"] {
		Result := GameChatVision_RefOfSelection(Vector["selection"], Vector["frame"], "g.png")
		if _GCVT_Null(Vector["expected"]) {
			AssertEqual(0, Result["ref"], Vector["name"])
			AssertEqual(Vector["reason"], Result["reason"], Vector["name"])
		} else
			AssertEqual(_GCVT_Render(Vector["expected"]), _GCVT_Render(Result["ref"]), Vector["name"])
	}
	for Vector in Vectors["region"] {
		Result := GameChatVision_Region(Vector["ref"], Vector["frame"], Limits)
		if _GCVT_Null(Vector["expected"]) {
			AssertEqual(0, Result["rect"], Vector["name"])
			AssertEqual(Vector["reason"], Result["reason"], Vector["name"])
		} else
			AssertEqual(_GCVT_Render(Vector["expected"]), _GCVT_Render(Result["rect"]), Vector["name"])
	}
	for Vector in Vectors["reason_keys"]
		AssertEqual(Vector["key"], GameChatVision_ReasonKey(Vector["reason"]), Vector["reason"])
	for Vector in Vectors["detector"] {
		Result := GameChatVision_DetectorOk(Vector["ref"])
		AssertEqual(Vector["ok"] ? true : false, Result["ok"], "detector #" . A_Index)
		AssertEqual(Vector.Get("reason", ""), Result["reason"], "detector #" . A_Index)
	}
}
Test("game chat vision: only the drawn region of the game window is looked at (game-chat-vision-region)", _GCVT_Region)

_GCVT_Tracker() {
	Vectors := _GCVT_Vectors()
	Limits := Vectors["limits"]
	for Sequence in Vectors["trackers"] {
		Tracker := GameChatVision_New(Sequence["interval"])
		for Step in Sequence["steps"] {
			Name := Sequence["name"] . " #" . A_Index
			if Step.Has("key_changed")
				GameChatVision_KeyChanged(Tracker, Step["key_changed"], Limits)
			else if Step.Has("delay")
				AssertEqual(Step["expected"], GameChatVision_NextDelay(Tracker, Step["delay"], Limits), Name)
			else {
				Outcome := GameChatVision_Observe(Tracker, Step["state"], Step["look"], Step["now"], Limits)
				Expected := Step["expected"]
				AssertEqual(Expected.Has("visible") ? (Expected["visible"] ? "true" : "false") : "",
					Outcome.Has("visible") ? (Outcome["visible"] ? "true" : "false") : "", Name . " visible")
				AssertEqual(Expected.Get("stop", ""), Outcome.Get("stop", ""), Name . " stop")
			}
		}
	}
}
Test("game chat vision: looks confirm, wait out the grace, stop on a refusal and pace themselves (game-chat-vision-tracker)", _GCVT_Tracker)
