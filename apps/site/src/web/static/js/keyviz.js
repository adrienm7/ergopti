// apps/site/src/web/static/js/keyviz.js

/**
 * ==============================================================================
 * MODULE: Live Keyboard Starter
 * DESCRIPTION:
 * Replaces the still drawing of the keyboard package's page by a live one, once
 * the visitor comes near it. Without a script, or if the live one cannot load,
 * the drawing stays.
 * ==============================================================================
 */

const box = document.querySelector('[data-live-board]');

/** Load the live board in the place of the drawing. */
async function live() {
	const { start } = await import(new URL(box.dataset.liveBoard, document.baseURI).href);
	const { layout, words } = box.dataset;
	start(box, layout, words ? JSON.parse(words) : undefined);
}

const near = new IntersectionObserver((entries) => {
	if (!entries.some((entry) => entry.isIntersecting)) return;
	near.disconnect();
	live();
});
near.observe(box);
