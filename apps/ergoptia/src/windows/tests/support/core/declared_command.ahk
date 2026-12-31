; tests/support/core/declared_command.ahk

; ==============================================================================
; MODULE: Declared Command Drawing
; DESCRIPTION:
; Draws one command a menu of the manifest declares into a menu of the test, as
; MenuRenderer_Build draws that row, so a test reads one row and not a whole menu.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * Draws one declared command alone.
 * @param {Menu} TargetMenu The menu that receives the row.
 * @param {String} ManifestKey The menu that declares it.
 * @param {String} CommandId The command's id.
 * @param {Map} Commands Callbacks by command id.
 * @param {Map} StateGetters State readers by name.
 * @returns {Integer} The rows drawn: 0 when the menu declares no such command here.
 */
DrawDeclaredCommand(TargetMenu, ManifestKey, CommandId, Commands, StateGetters := Map()) {
	Item := _MR_FindItemById(ManifestKey, CommandId)
	if !(Item is Map) || _MR_Get(Item, "type") != "command"
		return 0
	return _MR_RenderCommand(TargetMenu, Item, ManifestKey, Commands, StateGetters)
}
