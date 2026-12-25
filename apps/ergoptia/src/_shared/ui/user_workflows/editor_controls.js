// _shared/ui/user_workflows/editor_controls.js

/**
 * ==============================================================================
 * MODULE: Keyboard Focus of the Workflow Editor
 * DESCRIPTION:
 * Where the focus goes once the editor redraws the element that held it.
 * ==============================================================================
 */

/**
 * Gives the focus to the first control of a step that can take it: a disabled
 * button takes none, and the only step of a list has Up and Down disabled.
 * Remove is never chosen, or a second press of Enter would undo the addition.
 * @param {HTMLElement} node The step's element.
 * @param {string} [preferred] Selector of the button to try first.
 */
function focusStep(node, preferred = '.btn-up') {
	const target = [
		node.querySelector(preferred),
		node.querySelector('.btn-up'),
		node.querySelector('.btn-down'),
		node.querySelector('.step-fields').querySelector('input, select, textarea')
	].find((control) => control && !control.disabled);
	if (target) target.focus();
}

/**
 * Gives the focus back to a control after a redraw.
 * @param {string} id The control's id.
 */
function focusById(id) {
	const again = document.getElementById(id);
	if (again) again.focus();
}
