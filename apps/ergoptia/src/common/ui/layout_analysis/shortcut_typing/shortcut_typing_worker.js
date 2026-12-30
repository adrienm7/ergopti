// packages/analysis/analyzer/src/web/shortcut_typing/shortcut_typing_worker.js

/**
 * ==============================================================================
 * MODULE: Shortcut Typing Worker
 * DESCRIPTION:
 * Types a corpus with the user's Ergopti+ shortcuts off the page's thread
 * (about 1 s per 150,000 characters, so a corpus of millions would freeze the
 * Studio for tens of seconds). It loads the engine (for its n-gram counter)
 * and shortcut_typing.js, with its expander, next to it and answers {id, job} with
 * {id, result} or {id, error: {code, message}}; the job is
 * LAYOUT_SHORTCUT_TYPING.run's.
 * packages/analysis/analyzer/docs/layout-analysis.md, « Typed with the Ergopti+ shortcuts ».
 * ==============================================================================
 */

/* global LAYOUT_ANALYSIS, LAYOUT_SHORTCUT_TYPING */
'use strict';

importScripts(
	'../_generated/analysis_data.js',
	'../analysis_engine.js',
	'forward_typing.js',
	'shortcut_typing.js'
);

self.onmessage = (event) => {
	const { id, job } = event.data || {};
	try {
		self.postMessage({
			id,
			result: LAYOUT_SHORTCUT_TYPING.run(job, LAYOUT_ANALYSIS.ngramsFromText)
		});
	} catch (error) {
		self.postMessage({
			id,
			error: { code: error.code || '', message: String(error.message) }
		});
	}
};
