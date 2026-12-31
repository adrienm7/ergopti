; tests/unit/shortcuts/engine/desktop/test_workflow_model_false_images.ahk

; ==============================================================================
; MODULE: Workflow images key holding false (Windows)
; DESCRIPTION:
; Only an absent « images » key means no images: the editor refuses false, and so
; must every driver.
; ==============================================================================

#Requires AutoHotkey v2.0

_TWFI_FalseImagesAreRefused() {
	Workflow := _TWMR_Workflow([_TWMR_Note("hello")])
	AssertEqual(true, _TWMR_Check(Workflow)["ok"], "without the key the workflow is accepted")
	Workflow["images"] := false
	_TWMR_Refused(_TWMR_Check(Workflow), "not_object", "/images", "false is not an image list")
}
Test("workflow model: images set to false is refused", _TWFI_FalseImagesAreRefused)
