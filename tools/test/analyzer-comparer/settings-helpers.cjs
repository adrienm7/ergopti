// tools/test/analyzer-comparer/settings-helpers.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Settings Test Page
 * DESCRIPTION:
 * Mounts the Comparer for the settings tests and hands each what it reads: the
 * saved settings, the status line, the history button and the analyses run.
 *
 * FEATURES & RATIONALE:
 * 1. Numbers come from the engine's public API: what a visit has not saved yet
 *    is read as the engine's defaults.
 * ==============================================================================
 */

'use strict';

const { mount, read, dom } = require('../lib/comparer-mount.cjs');

/** The score settings the engine starts from, as the page saves them. */
function engineSettings(E) {
	return {
		weights: E.defaultWeights(),
		floors: E.defaultFloors(),
		grades: E.defaultGrades(),
		idealLoad: { ...E.defaultIdealLoad() },
		shortcuts: E.defaultShortcuts(),
		formWeights: E.defaultFormFactorWeights()
	};
}

/**
 * Mounts a page and returns it with the helpers of the settings tests.
 * @param {object} [options] - mount()'s options.
 * @returns {Promise<object>} The page's helpers.
 */
async function open(options) {
	const page = await mount(options);
	const E = read('LAYOUT_ANALYSIS');
	const engine = engineSettings(E);
	let analyses = 0;
	page.comparer.onResults(() => analyses++);
	analyses = 0;
	const saved = () => ({ ...engine, ...page.saved() });
	return {
		...page,
		dom,
		E,
		INFO: window.LAYOUT_ANALYSIS_INFO,
		HOST: window.LAYOUT_ANALYSIS_HOST,
		engine,
		saved,
		parts() {
			const { weights, floors, grades, idealLoad, shortcuts, formWeights } = saved();
			return { weights, floors, grades, idealLoad, shortcuts, formWeights };
		},
		runs: () => analyses,
		resetRuns: () => (analyses = 0),
		attr: (node, name) => node.getAttribute(name),
		status: () => page.$('la-config-status'),
		undoName: () => page.$('la-undo').getAttribute('aria-label'),
		focused: () => page.document.activeElement,
		async send(target, type, more) {
			const sent = new dom.Event(type, { bubbles: true, cancelable: true, ...(more || {}) });
			(typeof target === 'string' ? page.$(target) : target).dispatchEvent(sent);
			await page.settle();
			return sent;
		}
	};
}

module.exports = { open };
