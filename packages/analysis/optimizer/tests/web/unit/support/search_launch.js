// packages/analysis/optimizer/tests/web/unit/support/search_launch.js

/**
 * ==============================================================================
 * MODULE: Search Launch
 * DESCRIPTION:
 * Opens the Optimiser page for a search, clicks its button, and reads what the
 * reader has of the search from outside: the button shown, which of them
 * answer, the focus, and the line under them.
 * ==============================================================================
 */

'use strict';

const { openPage } = require('./optimizer_page.js');

const LAUNCH = ['lo-run', 'lo-stop', 'lo-retry'];

/** The page on a library of two layouts: a run needs its start and QWERTY. */
const open = (options) => openPage({ library: ['azerty', 'qwerty'], workers: true, ...options });

/** The search's button: the one shown, whether Run and Stop answer, and the focus. */
const launch = (page) => ({
	shown: LAUNCH.filter((id) => !page.$(id).hidden),
	enabled: ['lo-run', 'lo-stop'].filter((id) => !page.$(id).disabled),
	focus: page.document.activeElement.id
});
const IDLE = { shown: ['lo-run'], enabled: ['lo-run'], focus: '' };
const RUNNING = { shown: ['lo-stop'], enabled: ['lo-stop'], focus: '' };
const FAILED = { shown: ['lo-retry'], enabled: ['lo-run'], focus: '' };

/** The line under the button: its words and whether they are an error's. */
const status = (page) => ({
	text: page.$('lo-status').textContent,
	error: page.$('lo-status').classList.contains('lo-error')
});

/** Clicks « Optimize » and lets the run reach its runners. */
async function run(page) {
	page.$('lo-run').click();
	await page.clock.advance(0);
}

/** A host that loads the built-in corpora itself, as the app does; `load` answers. */
const corporaFrom = (load) => (window) => {
	const kept = window.LAYOUT_ANALYSIS_CORPORA;
	window.LAYOUT_ANALYSIS_CORPORA = {};
	window.LAYOUT_ANALYSIS_HOST = {
		loadCorpus: (id) =>
			load(id, () => {
				window.LAYOUT_ANALYSIS_CORPORA[id] = kept[id];
			})
	};
};

module.exports = { FAILED, IDLE, RUNNING, corporaFrom, launch, open, run, status };
