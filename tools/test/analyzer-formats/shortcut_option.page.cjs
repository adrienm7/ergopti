// tools/test/analyzer-formats/shortcut_option.page.cjs

/**
 * ==============================================================================
 * MODULE: Page for the Shortcut Option Tests
 * DESCRIPTION:
 * shortcut_option.js with the real typing module and engine, a small hotstring
 * catalogue in the generated one's shape, and a page's files, strings and
 * workers replaced.
 *
 * FEATURES & RATIONALE:
 * 1. A small catalogue keeps each expectation readable; its fields are those of
 *    _generated/hotstring_catalogue.js.
 * ==============================================================================
 */

'use strict';

const { load } = require('./load.cjs');
const { createDocument } = require('./dom.cjs');

let engine = null;
/** The real engine over the real model, loaded once. */
function realEngine() {
	if (!engine) {
		const data = load('_generated/analysis_data.js', 'LAYOUT_ANALYSIS_DATA');
		engine = load('analysis_engine.js', 'LAYOUT_ANALYSIS', { LAYOUT_ANALYSIS_DATA: data });
	}
	return engine;
}

const section = (id, extra) => ({ id, priority: 10, entries: [], ...extra });

/** A catalogue in the generated one's shape; bit 2 is « auto expand ». */
function catalogue() {
	return {
		terminators: [
			{ key: 'space', chars: [' '], consume: false },
			{ key: 'star', chars: ['★'], consume: true }
		],
		priority_tiers: { common: 10, package: 30, personal: 50 },
		cascade_max_arrows: 3,
		magic_key: {
			families: [
				{ id: 'azerty', base: { KeyQ: 'a', KeyW: 'z', KeyA: 'q' }, default_char: 'ù' },
				{ id: 'qwerty', base: { KeyQ: 'q', KeyW: 'w' }, default_char: ';' }
			],
			fallback: '★'
		},
		sections: [
			section('a.key', { label_key: 'menu.a', entries: [['c★', 'cela', 2]] }),
			section('b.literal', { label: 'Literal', entries: [['bj★', 'bonjour', 2]] }),
			section('c.german', { label: { de: 'Drei', en: 'Three' } }),
			section('d.english', { label: { en: 'Four', fr: 'Quatre' } }),
			section('e.french', { label: { fr: 'Cinq' } }),
			section('f.bare', { label: {} }),
			section('g.rule', { label: 'Rule', driver_rule: true })
		]
	};
}

const AZERTY = { name: 'Azerty', rows: { KeyQ: ['a'], KeyW: ['z'], KeyA: ['q'] } };
const QWERTY = { name: 'Qwerty', rows: { KeyQ: ['q'], KeyW: ['w'] } };
const OTHER = { name: 'Other', rows: { KeyQ: ['b'] } };

const t = (key, values) => (values ? `${key}${JSON.stringify(values)}` : key);
const format = (value, digits) => Number(value).toFixed(digits);

/**
 * The option's script on a page.
 * @param {object} [options] - url: the worker's address (null: none);
 *   Worker: the page's Worker; lang: the page's language.
 */
function page({ url = null, Worker, lang = 'de' } = {}) {
	const typing = load('shortcut_typing/shortcut_typing.js', 'LAYOUT_SHORTCUT_TYPING', {
		LAYOUT_FORWARD_TYPING: load('shortcut_typing/forward_typing.js', 'LAYOUT_FORWARD_TYPING')
	});
	const real = realEngine();
	const calls = { prepared: [], urls: [], builtin: [], runs: 0 };
	const window = {
		LAYOUT_SHORTCUT_TYPING: {
			...typing,
			run(job, count) {
				calls.runs += 1;
				return typing.run(job, count);
			}
		},
		LAYOUT_HOTSTRING_CATALOGUE: catalogue(),
		LAYOUT_ANALYSIS: {
			hashText: real.hashText,
			ngramsFromText: real.ngramsFromText,
			prepareNgrams(ngrams) {
				calls.prepared.push(ngrams);
				return { prepared: ngrams };
			}
		},
		LAYOUT_ANALYSIS_FILES: {
			siblingUrl(path) {
				calls.urls.push(path);
				return url;
			},
			async builtinText(corpus) {
				calls.builtin.push(corpus);
				return 'cela cela';
			}
		},
		LAYOUT_ANALYSIS_INFO: { t, format, locale: () => lang }
	};
	const document = createDocument();
	const option = load('shortcut_typing/shortcut_option.js', 'LAYOUT_SHORTCUT_OPTION', {
		window,
		document,
		Worker
	});
	return { option, window, document, calls, typing };
}

/** A Worker class that records its instances and answers as told. */
function fakeWorker(answer) {
	const made = [];
	class Fake {
		constructor(url) {
			this.url = url;
			this.posted = [];
			this.terminated = 0;
			made.push(this);
		}
		postMessage(message) {
			this.posted.push(message);
			queueMicrotask(() => answer(this, message));
		}
		terminate() {
			this.terminated += 1;
		}
	}
	return { Fake, made };
}

module.exports = { page, fakeWorker, AZERTY, QWERTY, OTHER, t };
