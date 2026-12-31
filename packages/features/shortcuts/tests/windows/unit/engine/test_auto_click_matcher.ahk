; tests/unit/shortcuts/engine/test_auto_click_matcher.ahk

; ==============================================================================
; MODULE: Auto-Click Matcher and Policy (Windows ports)
; DESCRIPTION:
; Replays common/tests/corpus/keep_awake/auto_click_match_vectors.json and
; auto_click_policy_vectors.json (auto_click_refusal_vectors.json for what the
; matcher refuses), which the macOS and Linux suites replay
; through common/shortcuts/engine/keep_awake/auto_click_*.lua, through the AutoHotkey
; ports shortcuts/engine/auto_click_matcher.ahk and auto_click_policy.ahk.
;
; ROOT CAUSE ENCODED:
; The auto-clicker clicks a button found by a tolerance. A Windows port that
; rounded, scaled or ranked candidates differently would find another button,
; or the same one at another tolerance, than macOS and Linux; one that skipped
; a refusal would click outside the allowed apps.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Corpus scenes ===================
; ============================================
; ============================================

; @returns {Map} One decoded corpus under common/tests/corpus/keep_awake.
_TACM_Corpus(Name) {
	global _SharedDir
	AssertTrue(IsSet(_SharedDir), "the harness must expose _SharedDir")
	Path := _SharedDir . "\tests\corpus\keep_awake\" . Name
	AssertTrue(FileExist(Path) != "", "the corpus must exist at " . Path)
	return JsonParse(FileRead(Path, "UTF-8"))
}

_TACM_Clamp(V) {
	return V < 0 ? 0 : (V > 255 ? 255 : V)
}

; A template image from its character rows.
_TACM_Template(Corpus, Name) {
	Rows := []
	for Text in Corpus["templates"][Name] {
		Row := []
		for Char in StrSplit(Text)
			Row.Push(Corpus["palette"][Char])
		Rows.Push(Row)
	}
	return AutoClickFromRows(Rows)
}

; Adds the corpus noise (Park-Miller) to an image in place.
_TACM_Noise(Image, Noise) {
	if !IsObject(Noise) || Noise["amplitude"] = 0
		return
	State := Noise["seed"], Span := 2 * Noise["amplitude"] + 1
	Loop Image.Width * Image.Height {
		State := Mod(State * 16807, 2147483647)
		Image.Pixels[A_Index] := _TACM_Clamp(Image.Pixels[A_Index] + Mod(State, Span) - Noise["amplitude"])
	}
}

; A scene image from its recipe.
_TACM_Scene(Corpus, Scene) {
	Pixels := []
	Loop Scene["width"] * Scene["height"]
		Pixels.Push(Scene["background"])
	Image := { Width: Scene["width"], Height: Scene["height"], Pixels: Pixels }
	_TACM_Noise(Image, Scene["noise"])
	for Paste in Scene["pastes"] {
		Tpl := AutoClickScale(_TACM_Template(Corpus, Paste["template"]), Paste["scale"],
			Corpus["options"]["display_scales"])
		Y := 0
		while Y < Tpl.Height {
			X := 0
			while X < Tpl.Width {
				Image.Pixels[(Paste["y"] + Y) * Scene["width"] + Paste["x"] + X + 1] :=
					_TACM_Clamp(Tpl.Pixels[Y * Tpl.Width + X + 1] + Paste["delta"])
				X += 1
			}
			Y += 1
		}
	}
	_TACM_Noise(Image, Scene.Has("overlay_noise") ? Scene["overlay_noise"] : "")
	return Image
}

_TACM_Options(Corpus, Threshold := "", Overrides := 0) {
	Options := Map()
	for Key, Value in Corpus["options"]
		Options[Key] := Value
	; A vector's own options replace the corpus' (the fractional vectors' scales).
	if (Overrides is Map) {
		for Key, Value in Overrides
			Options[Key] := Value
	}
	if Threshold != ""
		Options["threshold"] := Threshold
	return Options
}




; ============================================
; ============================================
; ======= 2/ Matcher vectors =================
; ============================================
; ============================================

; One vector per call, so the assertions read parameters, not loop variables.
_TACM_MatchVector(Corpus, Vector) {
	Image := _TACM_Scene(Corpus, Vector["scene"])
	Template := AutoClickScale(_TACM_Template(Corpus, Vector["template"]),
		Vector.Has("template_scale") ? Vector["template_scale"] : 1)
	Match := AutoClickFind(Image, Template, _TACM_Options(Corpus, Vector.Has("threshold") ? Vector["threshold"] : "",
		Vector.Has("options") ? Vector["options"] : 0), &Reason)
	Expect := Vector["expect"]
	if Expect == JSON_NULL {
		AssertFalse(IsObject(Match), Vector["id"] . " must not match")
	} else {
		AssertTrue(IsObject(Match), Vector["id"] . " must match")
		AssertEqual(Expect["x"], Match.X, Vector["id"] . " x")
		AssertEqual(Expect["y"], Match.Y, Vector["id"] . " y")
		AssertEqual(Expect["width"], Match.Width, Vector["id"] . " width")
		AssertEqual(Expect["height"], Match.Height, Vector["id"] . " height")
		AssertEqual(Expect["scale"], Match.Scale, Vector["id"] . " scale")
	}
	AssertEqual(Vector.Has("reason") ? Vector["reason"] : "", Reason, Vector["id"] . " reason")
	if Vector.Has("score_near") {
		Best := AutoClickFind(Image, Template, _TACM_Options(Corpus, 0.01))
		AssertTrue(Abs(Best.Score - Vector["score_near"]) < 1e-6, Vector["id"] . " score " . Best.Score)
	}
}

_TACM_MatchVectors() {
	Corpus := _TACM_Corpus("auto_click_match_vectors.json")
	Checked := 0
	for Vector in Corpus["vectors"] {
		_TACM_MatchVector(Corpus, Vector)
		Checked += 1
	}
	AssertTrue(Checked >= 9, "expected the matcher vectors, found " . Checked)
}
Test("auto-click matcher: the port replays every corpus scene (auto-click-vectors)", _TACM_MatchVectors)

; The 1.25 and 1.5 scales: a button captured at 125 % or 150 % display scaling is
; found at the scale it was captured at, at its pasted place and resized size.
_TACM_FractionalVectors() {
	Corpus := _TACM_Corpus("auto_click_match_vectors.json")
	Checked := 0
	for Vector in Corpus["fractional_vectors"] {
		_TACM_MatchVector(Corpus, Vector)
		Checked += 1
	}
	AssertTrue(Checked >= 10, "expected the fractional matcher vectors, found " . Checked)
}
Test("auto-click matcher: a button at 125 % and 150 % is found at its scale (auto-click-fractional-scales)",
	_TACM_FractionalVectors)

; The rational resize is the corpus' integer rule, byte for byte, for every factor.
_TACM_ResizeVectors() {
	Corpus := _TACM_Corpus("auto_click_match_vectors.json")
	Checked := 0
	for Vector in Corpus["resize_vectors"] {
		Got := AutoClickScale(AutoClickFromRows(Vector["rows"]), Vector["factor"], Corpus["options"]["display_scales"])
		Expect := AutoClickFromRows(Vector["expect"])
		AssertEqual(Expect.Width, Got.Width, Vector["id"] . " width")
		AssertEqual(Expect.Height, Got.Height, Vector["id"] . " height")
		Index := 1
		while Index <= Expect.Pixels.Length {
			AssertEqual(Expect.Pixels[Index], Got.Pixels[Index], Vector["id"] . " pixel " . Index)
			Index += 1
		}
		Checked += 1
	}
	AssertTrue(Checked >= 17, "expected the resize vectors, found " . Checked)
	Known := Corpus["options"]["display_scales"]
	Probe := AutoClickFromRows([[1, 2], [3, 4]])
	AssertThrows(() => AutoClickScale(Probe, 1.3), "a factor that is no supported scale")
	AssertThrows(() => AutoClickScale(Probe, 1.2), "1.2 without the registry")
	for Refused in [1.1, 1.3, 0.55, 5, 0.9, 1.9]
		AssertThrows(AutoClickScale.Bind(Probe, Refused, Known), "factor " . Refused . " with the registry")
}
Test("auto-click matcher: the resize reproduces the corpus' integer rule (auto-click-fractional-scales)",
	_TACM_ResizeVectors)

; The exact ratio of a capture scale to a display scale, for every pair of the registry.
_TACM_RatioVectors() {
	Corpus := _TACM_Corpus("auto_click_match_vectors.json")
	Known := Corpus["options"]["display_scales"]
	Checked := 0
	for Vector in Corpus["ratio_vectors"] {
		Got := AutoClickRatio(Vector["capture_scale"], Vector["display_scale"], Known)
		if Vector["expect"] == JSON_NULL {
			AssertFalse(IsObject(Got), Vector["id"] . " is refused")
		} else {
			AssertTrue(IsObject(Got), Vector["id"] . " has a ratio")
			AssertEqual(Vector["expect"][1], Got.P, Vector["id"] . " p")
			AssertEqual(Vector["expect"][2], Got.Q, Vector["id"] . " q")
		}
		Checked += 1
	}
	AssertTrue(Checked >= 54, "expected the ratio vectors, found " . Checked)
}
Test("auto-click matcher: the ratio between two display scales is the corpus' fraction (auto-click-capture-scale)",
	_TACM_RatioVectors)

; A capture scale, a factor or a registry no search can use is refused with the
; corpus' word, never by a division by zero.
_TACM_RefusalRatios() {
	Checked := 0
	for Vector in _TACM_Corpus("auto_click_refusal_vectors.json")["ratio_vectors"] {
		Got := AutoClickRatio(Vector["capture_scale"], Vector["display_scale"], Vector["known"])
		if Vector["expect"] == JSON_NULL {
			AssertFalse(IsObject(Got), Vector["id"] . " has no ratio")
		} else {
			AssertEqual(Vector["expect"][1], Got.P, Vector["id"] . " p")
			AssertEqual(Vector["expect"][2], Got.Q, Vector["id"] . " q")
		}
		Checked += 1
	}
	AssertTrue(Checked >= 9, "expected the refused ratios, found " . Checked)
}
Test("auto-click matcher: a display scale under one percent has no ratio (auto-click-refusals)", _TACM_RefusalRatios)

_TACM_RefusalOptions() {
	Corpus := _TACM_Corpus("auto_click_refusal_vectors.json")
	Image := AutoClickFromRows(Corpus["image"]), Template := AutoClickFromRows(Corpus["template"])
	Checked := 0
	for Vector in Corpus["option_vectors"] {
		Match := AutoClickFind(Image, Template, _TACM_Options(Corpus, , Vector["options"]), &Reason)
		if Vector["reason"] == JSON_NULL {
			AssertEqual("", Reason, Vector["id"] . " is accepted")
			AssertEqual(2, IsObject(Match) ? Match.Scale : 0, Vector["id"] . " finds the doubled copy")
		} else {
			AssertFalse(IsObject(Match), Vector["id"] . " finds nothing")
			AssertEqual(Vector["reason"], Reason, Vector["id"] . " reason")
		}
		Checked += 1
	}
	AssertTrue(Checked >= 11, "expected the refused options, found " . Checked)
}
Test("auto-click matcher: scales no search can use are refused with one reason (auto-click-refusals)",
	_TACM_RefusalOptions)

; A factor too large for the capture is skipped before its copy takes the memory:
; the resizes asked for are measured, and one larger than the capture is not made.
_TACM_RefusalSizes() {
	Corpus := _TACM_Corpus("auto_click_refusal_vectors.json")
	Image := AutoClickFromRows(Corpus["image"]), Template := AutoClickFromRows(Corpus["template"])
	Checked := 0
	for Vector in Corpus["size_vectors"] {
		_TACM_RefusalSize(Image, Template, _TACM_Options(Corpus, , Vector["options"]), Vector)
		Checked += 1
	}
	AssertTrue(Checked >= 4, "expected the skipped factors, found " . Checked)
}
Test("auto-click matcher: a factor too large for the capture costs no resize (auto-click-refusals)",
	_TACM_RefusalSizes)

_TACM_RefusalSize(Image, Template, Options, Vector) {
	Widest := 0, Reason := ""
	Made := Func.Prototype.GetOwnPropDesc("Call").Call
	Asked(Width) {
		Widest := Max(Widest, Width)
		if Width > Image.Width
			throw Error("A resize larger than the capture is not made here.")
	}
	Double(Source) {
		Asked(2 * Source.Width)
		return Made(AutoClickDouble, Source)
	}
	Resize(Source, P, Q) {
		Asked(Source.Width * P / Q)
		return Made(AutoClickResizeRational, Source, P, Q)
	}
	Match := UpdaterDoubles_With([[AutoClickDouble, Double], [AutoClickResizeRational, Resize]],
		() => AutoClickFind(Image, Template, Options, &Reason))
	AssertTrue(Widest <= Image.Width, Vector["id"] . " asked for a copy " . Widest . " pixels wide")
	AssertEqual("", Reason, Vector["id"] . " refuses nothing")
	if Vector["expect"] == JSON_NULL {
		AssertFalse(IsObject(Match), Vector["id"] . " finds nothing")
		return
	}
	for Key in ["X", "Y", "Width", "Height", "Scale"]
		AssertEqual(Vector["expect"][StrLower(Key)], Match.%Key%, Vector["id"] . " " . Key)
}

_TACM_TemplateAndClickPoint() {
	Corpus := _TACM_Corpus("auto_click_match_vectors.json")
	AssertEqual("template_uniform", AutoClickCheckTemplate(_TACM_Template(Corpus, "flat")), "a flat template")
	AssertEqual("", AutoClickCheckTemplate(_TACM_Template(Corpus, "button")), "the button template")
	AutoClickClickPoint(100, 50, 2, { X: 50, Y: 30, Width: 48, Height: 24 }, &X, &Y)
	AssertEqual(137, X, "click x")
	AssertEqual(71, Y, "click y")
	AssertEqual(105, AutoClickGray(255, 0, 255), "BT.601 gray of magenta, rounded as the shared module")
	AssertThrows(() => AutoClickScale(_TACM_Template(Corpus, "button"), 3), "a scale that is no power of two")
}
Test("auto-click matcher: a flat template is refused and a match is clicked at its center (auto-click-vectors)",
	_TACM_TemplateAndClickPoint)




; ============================================
; ============================================
; ======= 3/ Policy vectors ==================
; ============================================
; ============================================

_TACM_PolicyVector(Corpus, Vector) {
	State := Map()
	for Key, Value in Corpus["base"]
		State[Key] := Value
	for Key, Value in Vector["state"]
		State[Key] := Value
	Removed := []
	for Key, Value in State {
		if Value == JSON_NULL
			Removed.Push(Key)
	}
	for Key in Removed
		State.Delete(Key)
	Click := AutoClickMayClick(State, &Reason)
	AssertEqual(Vector["click"], Click ? 1 : 0, Vector["id"] . " click")
	AssertEqual(Vector["reason"], Reason, Vector["id"] . " reason")
	Known := false
	for Word in AutoClickReasons() {
		if Word == Reason
			Known := true
	}
	AssertTrue(Known, Vector["id"] . " reason is in the vocabulary")
}

_TACM_PolicyVectors() {
	Corpus := _TACM_Corpus("auto_click_policy_vectors.json")
	Checked := 0
	for Vector in Corpus["vectors"] {
		_TACM_PolicyVector(Corpus, Vector)
		Checked += 1
	}
	AssertTrue(Checked >= 14, "expected the policy vectors, found " . Checked)
}
Test("auto-click policy: the port decides every corpus state (auto-click-vectors)", _TACM_PolicyVectors)
