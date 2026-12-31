; clipboard/tests/windows/unit/engine/test_history_vectors.ahk

; ==============================================================================
; MODULE: Clipboard History Vectors (Windows)
; DESCRIPTION:
; Replays history_vectors.json, the cases the phone, the page and the two other
; drivers answer too, on the Windows history: what a code is, and what is kept
; after each step of every story.
; ==============================================================================

#Requires AutoHotkey v2.0

_CHV_Shared(Path) {
	global _SharedDir
	return JsonParse(FSReadStrict(_SharedDir . "\" . Path))
}

_CHV_Rules() => _CHV_Shared("clipboard\clipboard.json")
_CHV_Vectors() => _CHV_Shared("tests\corpus\clipboard\history_vectors.json")

; The settings a history starts from, with what a case changes.
_CHV_Settings(Changes := 0) {
	Settings := _CHV_Vectors()["settings"]
	if Changes is Map {
		for Name, Value in Changes
			Settings[Name] := Value
	}
	return Settings
}

; The id of the copy a story names by its text.
_CHV_Id(History, Text) {
	for Clip in History.Clips {
		if Clip.text == Text
			return Clip.id
	}
	throw Error("The story names a copy that is gone: " . Text)
}

; What a story's « kept » says of the history: the texts, a star before a pinned
; one, and a picture's name between brackets.
_CHV_Kept(History, Names) {
	Text := ""
	for Clip in History.Clips
		Text .= (A_Index == 1 ? "" : "`n") . (Clip.pinned ? "*" : "")
			. (Clip.picture ? "[" . Names[Clip.id] . "]" : Clip.text)
	return Text
}

_CHV_Step(History, Step, State) {
	switch Step["do"], true {
		case "copy":
			History.Tidy(State.at)
			History.Copy(Step["text"], Step, State.at)
		case "picture":
			Clip := History.CopyPicture({ mime: "image/png", bytes: 1, digest: Step["name"] }, Step, State.at)
			if Clip
				State.names[Clip.id] := Step["name"]
		case "pin": History.Patch(_CHV_Id(History, Step["text"]), Map("pinned", Step["pinned"]))
		case "sort":
			Changes := Map()
			for Name in ["name", "group"] {
				if Step.Has(Name)
					Changes[Name] := Step[Name]
			}
			History.Patch(_CHV_Id(History, Step["text"]), Changes)
		case "rank": History.Patch(_CHV_Id(History, Step["text"]), Map("rank", Step["rank"]))
		case "remove": State.removed := History.Remove([_CHV_Id(History, Step["text"])])
		case "clear": State.removed := History.Clear()
		case "restore": History.Restore(State.removed)
		case "tidy": History.Tidy(State.at)
		case "settings": History.Configure(Step["settings"])
		; The page's questions: they change nothing.
		case "search", "apps", "groups": return
		default: throw Error("The story has an unknown step: " . Step["do"])
	}
}

_CHV_Kinds() {
	History := ClipboardHistory(_CHV_Rules(), _CHV_Settings(), (*) => 0), Kinds := _CHV_Vectors()["kinds"]
	AssertTrue(Kinds.Length > 20, "the corpus was read")
	for Sample in Kinds
		AssertEqual(Sample["kind"] == "code", History.IsCode({ text: Sample["text"], length: ClipboardHistory_Length(Sample["text"]), picture: 0 }) ? true : false, "« " . Sample["text"] . " »")
}
Test("clipboard history: a code is what the corpus says it is (clipboard-history)", _CHV_Kinds)

_CHV_Stories() {
	static NOON := 1798761600000
	Rules := _CHV_Rules(), Vectors := _CHV_Vectors(), Checked := 0
	for Story in Vectors["stories"] {
		History := ClipboardHistory(Rules, _CHV_Settings(Story.Get("settings", 0)), (*) => 0)
		State := { at: NOON, names: Map(), removed: [] }
		for Index, Step in Story["steps"] {
			State.at := Step.Get("at", State.at)
			_CHV_Step(History, Step, State)
			if !Step.Has("kept")
				continue
			Expected := ""
			for Text in Step["kept"]
				Expected .= (A_Index == 1 ? "" : "`n") . Text
			AssertEqual(Expected, _CHV_Kept(History, State.names), Story["name"] . ", step " . Index)
			Checked += 1
		}
	}
	AssertTrue(Vectors["stories"].Length > 10 && Checked > 30, "the stories were read: " . Checked . " answers")
}
Test("clipboard history: every shared story keeps the same copies (clipboard-history)", _CHV_Stories)

_CHV_Defaults() {
	Expected := _CHV_Settings()
	; The settings of a new configuration are the usual ones of the shared rules.
	Defaults := ManifestBuildFeaturesMap()
	Read := ClipboardHistory_ReadSettings((Path) => (Found := FeatureLocateV2(Defaults, Path), Found["v2_node"][Found["key"]]))
	AssertTrue(Read["enabled"], "the history is on by default")
	for Name, Value in Expected
		AssertEqual(Value, Read["settings"][Name], "default of " . Name)
	AssertEqual(Expected.Count, Read["settings"].Count, "every setting has its default")
	History := ClipboardHistory(_CHV_Rules(), Expected)
	AssertThrows(() => History.Configure(Map("no_such_setting", 1)), "an unknown setting is refused")
	AssertThrows(() => ClipboardHistory(_CHV_Rules(), 0), "a history without its settings is refused")
}
Test("clipboard history: a new configuration starts from the shared settings (clipboard-history)", _CHV_Defaults)
