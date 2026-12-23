// packages/layout/keyviz/src/web/press.js

/**
 * Keeps a board still under a press: a drawing replaces the keys it changes, and
 * a click whose key is replaced between the press and the release never comes.
 * @param {Element} board - The element pressed.
 * @returns {{run: (task: () => void) => void, stop: () => void}} `run` calls a task now, or
 *   once the click of the press under way is over (the last task alone); `stop` drops it.
 */
export function pressGuard(board) {
	let pressed = false;
	let waiting = null;
	const down = () => (pressed = true);
	const settle = () => {
		pressed = false;
		const task = waiting;
		waiting = null;
		task?.();
	};
	// The click follows the release in the same turn: what waits runs in the next one.
	const up = () => pressed && setTimeout(settle, 0);
	const document = board.ownerDocument;
	board.addEventListener('pointerdown', down);
	document.addEventListener('pointerup', up);
	document.addEventListener('pointercancel', up);
	return {
		run(task) {
			if (pressed) waiting = task;
			else task();
		},
		stop() {
			waiting = null;
			board.removeEventListener('pointerdown', down);
			document.removeEventListener('pointerup', up);
			document.removeEventListener('pointercancel', up);
		}
	};
}
