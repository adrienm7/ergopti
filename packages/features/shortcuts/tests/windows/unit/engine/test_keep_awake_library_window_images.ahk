; tests/unit/shortcuts/engine/test_keep_awake_library_window_images.ahk

; ==============================================================================
; MODULE: Anti-Sleep Library Window, Images (Windows)
; DESCRIPTION:
; The thumbnails, the ids given to new images, and « Add a button » from a
; drawn region or a picked file, through to the preset that keeps it.
; ==============================================================================

#Requires AutoHotkey v2.0

_TKWI_Thumbnails(State) {
	_TKWH_WriteBytes(State.Images . "\button.png", _TKWH_Png("b"))
	DirCreate(State.Images . "\gone.png")
	Thumbnails := _KALThumbnails(AutoClickOwner.doc)
	AssertEqual(1, Thumbnails.Count, "one entry per readable file")
	AssertEqual(_TKWH_Base64(State.Images . "\button.png"), Thumbnails["button.png"])
	DirDelete(State.Images . "\gone.png")
	AssertEqual(1, _KALThumbnails(AutoClickOwner.doc).Count, "a missing file has none")
}
Test("keep-awake library: a thumbnail for each image on disk (keep-awake-library-thumbnails)",
	() => _TKWH_Run(_TKWI_Thumbnails))

_TKWI_FreshIds() {
	Never := (Id) => false
	Long := "abcdefghij"
	Long .= Long . Long . Long . Long
	AssertEqual(SubStr(Long, 1, 48), KeepAwakeLibraryFreshId(Long, Never), "cut to 48 characters")
	AssertEqual("A-z_0", KeepAwakeLibraryFreshId("A-z_0", Never))
	AssertEqual("item", KeepAwakeLibraryFreshId("", Never))
	AssertEqual("12", KeepAwakeLibraryFreshId(12, Never))
	Asked := Map("x", true)
	AssertEqual("x_2", KeepAwakeLibraryFreshId("x", (Id) => Asked.Has(Id)), "numbering starts at 2")
}
Test("keep-awake library: the shape of a fresh id (keep-awake-library-fresh-shape)", _TKWI_FreshIds)

_TKWI_Signature() {
	AssertTrue(_KALIsPng(_TKWH_Png()))
	Short := Buffer(7, 0)
	NumPut("UInt", 0x474E5089, Short)
	AssertFalse(_KALIsPng(Short), "too short to be a PNG")
	AssertFalse(_KALIsPng(Buffer(8, 0)), "another signature")
	AssertFalse(_KALIsPng(0))
}
Test("keep-awake library: a PNG is told by its signature (keep-awake-library-png)", _TKWI_Signature)

_TKWI_Keep(State, Id, Base, Scale*) {
	Source := State.Root . "\source.png"
	_TKWH_WriteBytes(Source, _TKWH_Png(Base))
	State.Page.Scripts := []
	_KALKeepImage(State.Page, "one", Source, Base, Scale*)
	AssertFalse(FileExist(Source) != "", "the temporary image is removed")
	Answer := _TKWH_Payload(State.Page.Scripts[1], "onImage")
	AssertEqual(1, Answer["ok"])
	AssertEqual(Id, Answer["id"])
	AssertFalse(Answer.Has("reason"))
	Images := _TKWH_Payload(State.Page.Scripts[2], "onDoc")["doc"]["presets"][1]["images"]
	Kept := Images[Images.Length]
	AssertEqual(Id, Kept["id"])
	AssertEqual(Id . ".png", Kept["file"])
	AssertEqual(1, Kept["enabled"])
	AssertEqual(_TKWH_Base64(State.Images . "\" . Id . ".png"), CryptoBase64Encode(_TKWH_Png(Base)))
	return Kept
}

_TKWI_KeepImages(State) {
	DirDelete(State.Images)
	AssertEqual(1.5, _TKWI_Keep(State, "scaled", "scaled", 1.5)["capture_scale"])
	AssertTrue(_TKWH_Logged(State,
		"info KeepAwakeLibrary: Library image scaled added to preset one (capture scale 1.5)."))
	AssertFalse(_TKWI_Keep(State, "image", "image").Has("capture_scale"), "an imported file has no scale")
	AssertTrue(_TKWH_Logged(State,
		"info KeepAwakeLibrary: Library image image added to preset one (capture scale unknown)."))
	AssertFalse(_TKWI_Keep(State, "zero", "zero", 0).Has("capture_scale"), "0 means unknown")
	AssertEqual(0.5, _TKWI_Keep(State, "half", "half", 0.5)["capture_scale"])
	; « shared » is an image of the other preset, « word » one of its captions.
	_TKWI_Keep(State, "shared_2", "shared")
	_TKWI_Keep(State, "word_2", "word")
}
Test("keep-awake library: a new image is written and added to its preset (keep-awake-library-keep-image)",
	() => _TKWH_Run(_TKWI_KeepImages))

_TKWI_NotPng(State, Source, Label) {
	State.Page.Scripts := []
	_KALKeepImage(State.Page, "one", Source, "button")
	Answer := _TKWH_Payload(State.Page.Scripts[1], "onImage")
	AssertEqual(0, Answer["ok"], Label)
	AssertEqual("import_failed", Answer["reason"], Label)
	AssertEqual(1, State.Page.Scripts.Length, Label)
	AssertEqual(0, _TKWH_Count(State.Images . "\*"), Label)
}

_TKWI_BadImages(State) {
	Source := State.Root . "\bad.png"
	_TKWI_NotPng(State, Source, "a file that cannot be read")
	FileAppend("not a picture at all", Source)
	_TKWI_NotPng(State, Source, "a file that is no PNG")
	AssertFalse(FileExist(Source) != "", "it is removed all the same")
	DirDelete(State.Images)
	FileAppend("in the way", State.Images)
	_TKWH_WriteBytes(Source, _TKWH_Png())
	State.Page.Scripts := []
	_KALKeepImage(State.Page, "one", Source, "button")
	AssertEqual("presets_write_failed", _TKWH_Payload(State.Page.Scripts[1], "onImage")["reason"])
	AssertEqual(1, State.Page.Scripts.Length)
	AssertTrue(InStr(State.Logs[1], "error KeepAwakeLibrary: The library image could not be written: ") == 1)
	AssertEqual(1, AutoClickOwner.doc["presets"][1]["images"].Length)
	FileDelete(State.Images)
	DirCreate(State.Images)
}
Test("keep-awake library: an image that cannot be kept is refused (keep-awake-library-bad-image)",
	() => _TKWH_Run(_TKWI_BadImages))

; A drawn region answered by the capture: RegionAnswer and CaptureAnswer are what
; the overlay and the worker answer.
_TKWI_Capture(State, RegionAnswer, CaptureAnswer, Started := true) {
	State.Calls := []
	_TKWH_Replace(State, AutoClickVision, (Self) => State.Calls.Push("vision"))
	_TKWH_Replace(State, RegionSelect, (Self, Callback) => (Started
		? (Callback.Call(RegionAnswer*), true) : false))
	_TKWH_Replace(State, ScreenVisionCaptureRegion, (Self, Rect, Callback) => (State.Calls.Push(Rect),
		Callback.Call(CaptureAnswer*)))
	_TKWH_Replace(State, Ui_FileSelect, (Self, *) => (State.Calls.Push("picker"), ""))
	_KALMessage(State.Page, Map("action", "add_image", "preset", "one", "source", "capture"))
	AssertEqual("vision", State.Calls[1], "the vision service is started first")
}

_TKWI_CaptureKept(State) {
	Source := State.Root . "\capture-1.png"
	_TKWH_WriteBytes(Source, _TKWH_Png("c"))
	Rect := Map("x", 1)
	_TKWI_Capture(State, [Rect, ""], [Map("source", Source, "display_scale", 1.25), ""])
	AssertEqual(2, State.Calls.Length, "no file is asked for")
	AssertTrue(State.Calls[2] == Rect, "the drawn region is captured")
	Answer := _TKWH_Payload(State.Page.Scripts[1], "onImage")
	AssertEqual("button_2", Answer["id"])
	Images := AutoClickOwner.doc["presets"][1]["images"]
	AssertEqual(1.25, Images[Images.Length]["capture_scale"])
	AssertEqual(2, State.Page.Scripts.Length)
}
Test("keep-awake library: a drawn button is captured and kept (keep-awake-library-capture)",
	() => _TKWH_Run(_TKWI_CaptureKept))

_TKWI_OneRefusal(State, Reason) {
	AssertEqual(1, State.Page.Scripts.Length, "one answer for " . Reason)
	Answer := _TKWH_Payload(State.Page.Scripts[1], "onImage")
	AssertEqual(0, Answer["ok"])
	AssertEqual(Reason, Answer["reason"])
}

_TKWI_RegionCancelled(State) {
	_TKWI_Capture(State, [0, "cancelled"], [0, "unused"])
	_TKWI_OneRefusal(State, "cancelled")
	AssertEqual(1, State.Calls.Length, "nothing is captured")
}
_TKWI_CaptureFailed(State) {
	_TKWI_Capture(State, [Map(), ""], [0, "screen_locked"])
	_TKWI_OneRefusal(State, "screen_locked")
}
_TKWI_OverlayBusy(State) {
	_TKWI_Capture(State, [0, ""], [0, ""], false)
	_TKWI_OneRefusal(State, "capture_unavailable")
}
Test("keep-awake library: a canceled region is told to the page (keep-awake-library-region-canceled)",
	() => _TKWH_Run(_TKWI_RegionCancelled))
Test("keep-awake library: a failed capture gives its reason (keep-awake-library-capture-failed)",
	() => _TKWH_Run(_TKWI_CaptureFailed))
Test("keep-awake library: a selection already open refuses (keep-awake-library-overlay-busy)",
	() => _TKWH_Run(_TKWI_OverlayBusy))

_TKWI_Picked(State, Picked, Import) {
	State.Calls := []
	_TKWH_Replace(State, AutoClickVision, (Self) => State.Calls.Push("vision"))
	_TKWH_Replace(State, Ui_FileSelect, (Self, Args*) => (State.Calls.Push(Args), Picked))
	_TKWH_Replace(State, ScreenVisionImport, Import)
	_KALMessage(State.Page, Map("action", "add_image", "preset", "one", "source", "file"))
	AssertEqual("vision", State.Calls[1])
	Asked := State.Calls[2]
	AssertEqual(3, Asked[1], "an existing file")
	AssertEqual("", Asked[2])
	AssertEqual(t("keepawake.library.import_image"), Asked[3])
	AssertEqual("Images (*.png; *.jpg; *.jpeg; *.gif; *.bmp; *.tif; *.tiff; *.webp; *.heic)", Asked[4])
}

_TKWI_Convert(State, Self, Path, Out, Callback) {
	State.Calls.Push(Path, Out)
	_TKWH_WriteBytes(Out, _TKWH_Png("f"))
	Callback.Call(Map("width", 1, "height", 1))
}

_TKWI_FileKept(State) {
	_TKWI_Picked(State, "D:\photo.jpg", _TKWI_Convert.Bind(State))
	AssertEqual("D:\photo.jpg", State.Calls[3])
	Out := State.Calls[4]
	Prefix := A_Temp . "\ergopti-import-"
	AssertEqual(Prefix, SubStr(Out, 1, StrLen(Prefix)))
	AssertTrue(RegExMatch(SubStr(Out, StrLen(Prefix) + 1), "^\d+\.png$"), "a temporary PNG")
	AssertEqual("image", _TKWH_Payload(State.Page.Scripts[1], "onImage")["id"])
	Images := AutoClickOwner.doc["presets"][1]["images"]
	AssertFalse(Images[Images.Length].Has("capture_scale"))
}
Test("keep-awake library: a picked file is converted and kept (keep-awake-library-import-image)",
	() => _TKWH_Run(_TKWI_FileKept))

_TKWI_FileRefused(State) {
	_TKWI_Picked(State, "D:\broken.heic", (Self, Path, Out, Callback) => Callback.Call(0, "image_unreadable"))
	_TKWI_OneRefusal(State, "image_unreadable")
}
_TKWI_NoFile(State) {
	_TKWI_Picked(State, "", (Self, *) => State.Calls.Push("converted"))
	_TKWI_OneRefusal(State, "cancelled")
	AssertEqual(2, State.Calls.Length, "nothing is converted")
}
Test("keep-awake library: an image Windows cannot convert gives its reason (keep-awake-library-convert-failed)",
	() => _TKWH_Run(_TKWI_FileRefused))
Test("keep-awake library: a closed picker is a cancel (keep-awake-library-pick-canceled)",
	() => _TKWH_Run(_TKWI_NoFile))
