// apps/site/src/web/static/js/dashboards.js

/**
 * ==============================================================================
 * MODULE: Dashboards Starter
 * DESCRIPTION:
 * Opens one of the app's windows of statistics when the visitor asks for it.
 * Until then the page downloads nothing of them.
 * ==============================================================================
 */

const box = document.querySelector('[data-dashboards]');
const place = box.querySelector('[data-window]');
const status = box.querySelector('[role=status]');
const buttons = [...box.querySelectorAll('button')];
const words = JSON.parse(box.dataset.words);
const root = new URL(box.dataset.root, document.baseURI).href;

/** Open the window a button names in the place of the one before. */
async function show(button) {
	for (const each of buttons) {
		each.disabled = true;
		each.setAttribute('aria-pressed', String(each === button));
	}
	status.textContent = words.loading;
	try {
		const { open } = await import(new URL(box.dataset.dashboards, root).href);
		const frame = await open(place, {
			name: button.value,
			title: button.textContent,
			root,
			language: document.documentElement.lang,
			animate: !matchMedia('(prefers-reduced-motion: reduce)').matches
		});
		status.textContent = words.opened;
		frame.focus({ preventScroll: true });
		frame.scrollIntoView({ block: 'center' });
	} catch (error) {
		place.replaceChildren();
		button.setAttribute('aria-pressed', 'false');
		status.textContent = words.failed;
		throw error;
	} finally {
		for (const each of buttons) each.disabled = false;
	}
}

for (const button of buttons) {
	button.hidden = false;
	button.addEventListener('click', () => show(button));
}
