// apps/site/src/web/static/js/taphold.js

/**
 * ==============================================================================
 * MODULE: Tap-hold Try-out
 * DESCRIPTION:
 * Makes each drawn tap-hold key a button. Pressed for less than the app's own
 * delay it answers with the tap, held longer with the hold, as the app does.
 * It works with a pointer, a finger, and Space or Enter; without this file the
 * page shows the same two roles as text.
 * ==============================================================================
 */

const PRESS_KEYS = [' ', 'Enter'];

const list = document.querySelector('.tapholds');
const answer = document.querySelector('.tapholds + [role=status]');
const threshold = Number(list.dataset.threshold);

/** Mark the role that answers and say it; no role clears the card. */
function show(card, role) {
	for (const other of list.querySelectorAll('[data-role]')) delete other.dataset.active;
	if (!role) return;
	const chosen = card.querySelector(`[data-role=${role}]`);
	chosen.dataset.active = '';
	answer.textContent = [...chosen.children].map((part) => part.textContent.trim()).join(' → ');
}

for (const card of list.children) {
	const drawing = card.querySelector('kbd');
	const button = document.createElement('button');
	button.type = 'button';
	drawing.replaceWith(button);
	button.append(drawing);

	let timer = null;
	const press = () => {
		if (timer !== null) return;
		show(card, null);
		timer = setTimeout(() => {
			timer = 'held';
			show(card, 'hold');
		}, threshold);
	};
	const release = () => {
		if (timer === null) return;
		if (timer !== 'held') {
			clearTimeout(timer);
			show(card, 'tap');
		}
		timer = null;
	};
	button.addEventListener('pointerdown', (event) => {
		button.setPointerCapture(event.pointerId);
		press();
	});
	for (const end of ['pointerup', 'pointercancel', 'blur']) button.addEventListener(end, release);
	// A long press opens no menu here: it is the hold.
	button.addEventListener('contextmenu', (event) => event.preventDefault());
	button.addEventListener('keydown', (event) => {
		if (!PRESS_KEYS.includes(event.key)) return;
		event.preventDefault();
		press();
	});
	button.addEventListener('keyup', (event) => {
		if (PRESS_KEYS.includes(event.key)) release();
	});
	// A screen reader clicks without a press: the tap.
	button.addEventListener('click', (event) => {
		if (event.detail === 0 && timer === null) show(card, 'tap');
	});
}
