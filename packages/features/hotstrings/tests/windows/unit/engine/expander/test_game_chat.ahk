; tests/unit/hotstrings/engine/expander/test_game_chat.ahk

; ==============================================================================
; MODULE: Game Chat Tests (Windows)
; DESCRIPTION:
; Game mode and chat mode (maintainer decision of 2026-12-07). Replays the
; shared vectors macOS and Linux replay (_shared/tests/corpus/layouts/
; game_chat_vectors.json) against the twin of game_chat.lua: the chat keys a
; person types, the settings, the switches between game mode and chat mode
; and the gates of Ergopti, the hotstrings and the QWERTY layout.
; ==============================================================================

#Requires AutoHotkey v2.0

_GCT_Vectors() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\layouts\game_chat_vectors.json", "UTF-8"))
}

; JSON null and an absent field are the same here.
_GCT_Null(Value) => (IsObject(Value) && Value == JSON_NULL)

; A stable rendering of a value: lists in order, maps sorted by key.
_GCT_Render(Value) {
	if Value is Array {
		Parts := ""
		for Item in Value
			Parts .= (Parts == "" ? "" : ",") . _GCT_Render(Item)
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
			Parts .= (Parts == "" ? "" : ",") . Key . "=" . _GCT_Render(Value[Key])
		return "{" . Parts . "}"
	}
	if IsObject(Value)
		return _GCT_Null(Value) ? "nil" : "?"
	return Value is Integer && (Value == 0 || Value == 1) ? (Value ? "true" : "false") : String(Value)
}

_GCT_ParsesAndShows() {
	Vectors := _GCT_Vectors()
	for Vector in Vectors["parse"] {
		Parsed := GameChat_Parse(Vector["text"])
		if _GCT_Null(Vector["codes"]) {
			AssertEqual(0, Parsed["codes"], Vector["text"])
			AssertEqual(Vector["bad"], Parsed["bad"], Vector["text"])
		} else
			AssertEqual(_GCT_Render(Vector["codes"]), _GCT_Render(Parsed["codes"]), Vector["text"])
	}
	for Vector in Vectors["format"]
		AssertEqual(Vector["text"], GameChat_Format(Vector["codes"]), Vector["text"])
}
Test("game chat: the chat keys a person types replay the shared vectors (game-chat-parse)", _GCT_ParsesAndShows)

_GCT_ResolvesSettings() {
	Vectors := _GCT_Vectors()
	for Vector in Vectors["resolve"] {
		Settings := GameChat_Resolve(Map("layout", Vector["layout"]))
		AssertEqual(_GCT_Render(Vector["expected"]), _GCT_Render(Settings), Vector["name"])
	}
	for Vector in Vectors["keys_for"] {
		Keys := GameChat_KeysFor(Vector["settings"], Vector["platform"], Vector["app"])
		AssertEqual(_GCT_Render(Vector["expected"]["codes"]), _GCT_Render(Keys["codes"]), Vector["name"])
		AssertEqual(Vector["expected"]["own"] ? true : false, Keys["own"], Vector["name"])
	}
	for Vector in Vectors["write"] {
		Codes := _GCT_Null(Vector["codes"]) ? 0 : Vector["codes"]
		AssertEqual(_GCT_Render(Vector["expected"]),
			_GCT_Render(GameChat_AppsWith(Vector["settings"], Vector["platform"], Vector["app"], Codes)), Vector["name"])
	}
	for Vector in Vectors["listed"] {
		App := _GCT_Null(Vector["app"]) ? "" : Vector["app"]
		AssertEqual(Vector["expected"] ? true : false, GameChat_AppListed(Vector["list"], Vector["platform"], App), App)
	}
}
Test("game chat: the settings and the game table replay the shared vectors (game-chat-resolve)", _GCT_ResolvesSettings)

_GCT_ReplaysSequences() {
	for Sequence in _GCT_Vectors()["sequences"] {
		Machine := GameChat_New()
		for Step in Sequence["steps"] {
			Name := Sequence["name"] . " #" . A_Index
			if Step.Has("focus") {
				Focus := Step["focus"]
				Changed := GameChat_Focus(Machine, Focus["app"], Focus["game"] ? true : false, Focus.Get("keys", 0))
				AssertEqual(Step["changed"] ? true : false, Changed, Name)
			} else if Step.Has("vision") {
				AssertEqual(Step["changed"] ? true : false, GameChat_Vision(Machine, Step["vision"] ? true : false), Name)
			} else if Step.Has("resync") {
				AssertEqual(Step["changed"] ? true : false, GameChat_Resync(Machine), Name)
			} else {
				Code := _GCT_Null(Step["key"]) ? "" : Step["key"]
				Result := GameChat_Key(Machine, Code, Step["down"] ? true : false,
					Map("shift", Step.Get("shift", false) ? true : false, "ctrl", Step.Get("ctrl", false) ? true : false))
				AssertEqual(Step["mode"], Result["mode"], Name)
				AssertEqual(Step["changed"] ? true : false, Result["changed"], Name)
			}
			AssertEqual(Step["state"], Machine["state"], Name)
		}
	}
}
Test("game chat: game mode and chat mode switch on the shared sequences (game-chat-sequences)", _GCT_ReplaysSequences)

_GCT_Gates() {
	for Vector in _GCT_Vectors()["gates"] {
		Name := Vector["state"] . " " . Vector["app"]
		AssertEqual(Vector["ergopti"] ? true : false, GameChat_ErgoptiOn(Vector["state"]), Name)
		AssertEqual(Vector["hotstrings"] ? true : false,
			GameChat_HotstringsOn(Vector["state"], Vector["disabled_apps"], "windows", Vector["app"]), Name)
		AssertEqual(Vector["qwerty"] ? true : false, GameChat_WantsQwerty(Vector["state"]), Name)
	}
}
Test("game chat: Ergopti, the hotstrings and the QWERTY layout follow the state (game-chat-gates)", _GCT_Gates)
