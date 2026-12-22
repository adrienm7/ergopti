// apps/site/src/web/static/js/motion.js

/**
 * ==============================================================================
 * MODULE: Entrance Motion
 * DESCRIPTION:
 * Headings and blocks rise into place the first time they enter the window,
 * the bars of a chart draw themselves with it, and the content of a disclosure
 * fades in when it opens. js/site.js loads this file once the page is idle, and
 * only for a visitor who did not ask for less motion.
 *
 * FEATURES & RATIONALE:
 * 1. Nothing is ever hidden while it waits: a block is as the stylesheet draws
 *    it until its entrance starts, so a print, the browser's search, a script
 *    that stops or an old browser always show the whole page.
 * 2. What the first screen shows never moves: the visitor is reading it.
 * 3. Opacity and transforms only, which move nothing else of the page; each
 *    block once; no loop.
 * 4. Running text does not move, only what announces or illustrates it.
 * ==============================================================================
 */

const BLOCKS =
	'.intro, .card, .features > li, .reading h2, .group h2, .ranking, .statement section';
/** The bars of a drawing and the image each starts from. */
const BARS = { '.track > span': { scale: '0 1' }, '.columns > span': { scale: '1 0' } };
const RISE = '1rem';
const DURATION_MS = 400;
const STAGGER_MS = 60;
/** The rank after which the blocks of a group enter together. */
const LAST_STEP = 5;
const EASING = 'cubic-bezier(0.2, 0.7, 0.3, 1)';
/** A block is met a little before it shows, so its entrance is seen from the start. */
const AHEAD = '0px 0px 5% 0px';

/** Play an entrance; until it starts, a delayed one keeps its first image. */
function enter(element, from, delay) {
	element.animate([from, {}], { delay, duration: DURATION_MS, easing: EASING, fill: 'backwards' });
}

/** A block rises, and the bars it holds draw themselves. */
function reveal(block, delay) {
	enter(block, { opacity: 0, translate: `0 ${RISE}` }, delay);
	for (const [bars, from] of Object.entries(BARS))
		for (const bar of block.querySelectorAll(bars)) enter(bar, from, delay);
}

let first = true;
const watcher = new IntersectionObserver(
	(entries) => {
		const steps = new Map();
		for (const { isIntersecting, target } of entries) {
			if (!isIntersecting) continue;
			watcher.unobserve(target);
			if (first) continue;
			const step = steps.get(target.parentNode) ?? 0;
			steps.set(target.parentNode, step + 1);
			reveal(target, Math.min(step, LAST_STEP) * STAGGER_MS);
		}
		first = false;
	},
	{ rootMargin: AHEAD }
);
for (const block of document.querySelectorAll(`main :is(${BLOCKS})`)) watcher.observe(block);

document.addEventListener('click', ({ target }) => {
	const details = target.closest('summary')?.parentNode;
	if (!details || details.open) return;
	details.addEventListener(
		'toggle',
		() => {
			for (const part of details.children)
				if (part.tagName !== 'SUMMARY') enter(part, { opacity: 0 }, 0);
		},
		{ once: true }
	);
});
