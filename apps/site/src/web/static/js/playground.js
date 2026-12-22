// apps/site/src/web/static/js/playground.js

/**
 * ==============================================================================
 * MODULE: Playground Starter
 * DESCRIPTION:
 * Loads the live playground when the visitor asks for it. Until then the page
 * is a drawing and its text, and downloads nothing more.
 * ==============================================================================
 */

const box = document.querySelector('[data-playground]');
const button = box.querySelector('button');
const status = box.querySelector('[role=status]');
const words = JSON.parse(box.dataset.words);

button.hidden = false;
button.addEventListener('click', async () => {
	button.disabled = true;
	status.textContent = words.loading;
	try {
		const { start } = await import(new URL(box.dataset.playground, document.baseURI).href);
		start(box, {
			words,
			board: document.querySelector('.board .keyviz-root'),
			layout: box.dataset.layout,
			language: document.documentElement.lang
		});
	} catch (error) {
		button.disabled = false;
		status.textContent = words.failed;
		throw error;
	}
});
