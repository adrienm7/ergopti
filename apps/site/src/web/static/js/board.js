// apps/site/src/web/static/js/board.js

/**
 * ==============================================================================
 * MODULE: Keyboard Layers
 * DESCRIPTION:
 * Shows the layer chosen in the list under a keyboard drawing. Each layer is a
 * drawing of its own, made with the page and fetched when it is chosen.
 *
 * FEATURES & RATIONALE:
 * 1. Until a layer is chosen the stylesheet decides, by the width of the
 *    screen; the list only says which one it shows.
 * 2. The caption is a status: a screen reader hears what the drawing became.
 * 3. A drawing that does not come leaves the last one, and the caption says so.
 * ==============================================================================
 */

/** The list of one figure. */
function connect(figure) {
	const { source, label, failed } = figure.dataset;
	const list = figure.querySelector('select');
	const drawings = [...figure.querySelectorAll('[data-layer]')];
	const [chosen, caption] = figure.querySelectorAll('.chosen');
	let shown;

	/** The layer the stylesheet shows. */
	const byWidth = () => drawings.find((drawing) => drawing.offsetParent !== null).dataset.layer;

	/** Put a caption in place of those of the two widths. */
	function say(text) {
		figure.dataset.chosen = '';
		caption.hidden = false;
		caption.textContent = text;
	}

	list.value = byWidth();
	addEventListener('resize', () => {
		if (shown === undefined) list.value = byWidth();
	});
	list.addEventListener('change', async () => {
		const [option] = list.selectedOptions;
		const before = shown ?? byWidth();
		shown = option.value;
		try {
			const answer = await fetch(`${source}/${option.value}.svg`);
			if (!answer.ok) throw new Error(`${answer.url}: ${answer.status}`);
			const svg = await answer.text();
			// Another layer was chosen meanwhile: its drawing is the one to show.
			if (shown !== option.value) return;
			chosen.innerHTML = svg;
			chosen.hidden = false;
			chosen.setAttribute('aria-label', `${label}. ${option.text}`);
			figure.dataset.drawn = '';
			say(option.dataset.caption);
		} catch (error) {
			console.error('[board] The layer did not come:', error);
			shown = before;
			list.value = before;
			say(failed);
		}
	});
}

document.querySelectorAll('.layered').forEach(connect);
