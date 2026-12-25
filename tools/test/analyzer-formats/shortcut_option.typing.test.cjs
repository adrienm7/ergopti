// tools/test/analyzer-formats/shortcut_option.typing.test.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Option Typing Tests
 * DESCRIPTION:
 * What shortcut_option.js promises before it shows anything: the hotstrings
 * and the text it types with, the refusals, the transform run off the page's
 * thread and kept, and what each layout types and saves with it.
 *
 * FEATURES & RATIONALE:
 * 1. See shortcut_option.page.cjs for what is real and what is replaced.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { page, fakeWorker, AZERTY, QWERTY, OTHER } = require('./shortcut_option.page.cjs');

const refused = (code) => (error) => error.code === code && error.message === code;

// ====================================
// ====================================
// ======= 1/ Refusals and input ======
// ====================================
// ====================================

/** The codes the option words, and the sections it knows. */
function refusals() {
	const { option } = page();
	const codes = [
		'corpus_has_no_text',
		'corpus_text_unavailable',
		'corpus_already_typed',
		'hotstrings_unreadable'
	];
	assert.deepStrictEqual(
		option.REFUSALS,
		Object.fromEntries(codes.map((c) => [c, `layout_analysis.plus_typing.error.${c}`]))
	);
	assert.ok(refused('corpus_has_no_text')(option.refusal('corpus_has_no_text')));
	assert.ok(option.refusal('corpus_has_no_text') instanceof Error);
	assert.throws(() => option.refusal('nope'), /shortcut_option: unknown refusal nope/);
	assert.equal(option.isRefusal(option.refusal('hotstrings_unreadable')), true);
	for (const other of [null, undefined, new Error('x'), { code: 'nope' }])
		assert.equal(option.isRefusal(other), false);

	assert.deepStrictEqual(option.knownSections(['b.literal', 'nope', 'a.key']), [
		'a.key',
		'b.literal'
	]);
	for (const none of [undefined, null, 'a.key'])
		assert.deepStrictEqual(option.knownSections(none), []);
}

/** The hotstrings of the host, else those of the sections ticked. */
async function hotstrings() {
	const { option, window } = page();
	const { terminators, cascade_max_arrows: arrows } = window.LAYOUT_HOTSTRING_CATALOGUE;
	for (const host of [undefined, null, {}, { loadHotstrings: 'no' }])
		assert.deepStrictEqual(await option.activeHotstrings(host, ['b.literal', 'x']), {
			sections: ['b.literal'],
			personal: [],
			terminators,
			cascadeMaxArrows: arrows,
			fromHost: false
		});

	const reading = (read) => option.activeHotstrings({ loadHotstrings: async () => read }, []);
	assert.deepStrictEqual(await reading({ sections: ['a.key'], personal: [] }), {
		sections: ['a.key'],
		personal: [],
		terminators,
		cascadeMaxArrows: arrows,
		fromHost: true
	});
	const own = await reading({
		sections: [],
		personal: [],
		terminators: [],
		cascade_max_arrows: 1
	});
	assert.deepStrictEqual([own.terminators, own.cascadeMaxArrows], [[], 1]);

	const bad = [null, {}, { sections: [] }, { personal: [] }, { sections: 'a', personal: [] }];
	for (const read of bad)
		await assert.rejects(reading(read), refused('hotstrings_unreadable'), JSON.stringify(read));
	const failing = {
		loadHotstrings: async () => {
			throw new Error('disk');
		}
	};
	await assert.rejects(option.activeHotstrings(failing, []), refused('hotstrings_unreadable'));
}

/** The text a corpus gives, or why it has none. */
async function texts() {
	const { option, calls } = page();
	await assert.rejects(option.corpusText({ host: true }), refused('corpus_already_typed'));
	const builtin = { id: 'fr' };
	assert.equal(await option.corpusText({ builtin, text: 'ignored' }), 'cela cela');
	assert.equal(calls.builtin[0], builtin);
	assert.equal(await option.corpusText({ text: '  a text \n' }), 'a text');
	for (const text of ['', '  \n', undefined, 5])
		await assert.rejects(option.corpusText({ text }), refused('corpus_text_unavailable'));
}

// ====================================
// ====================================
// ======= 2/ The transform ===========
// ====================================
// ====================================

/** The typer types once for the same input, again for any other. */
async function kept() {
	const { option, calls } = page();
	const typer = option.createTyper();
	let read = { sections: ['a.key'], personal: [] };
	const host = { loadHotstrings: async () => ({ ...read }) };
	const type = (id, text) => typer.type({ id, corpus: { text }, host, ticked: [] });

	const first = await type('one', 'cela cela');
	assert.equal(first.active.fromHost, true);
	assert.equal(first.typed.report.replaced, 2);
	assert.ok(first.typed.byChar instanceof Map && first.typed.byChar.size === 0);
	assert.equal(first.typed.plainPrepared, null);
	assert.equal((await type('one', 'cela cela')).typed, first.typed);
	assert.equal(calls.runs, 1);

	const changes = [
		() => type('two', 'cela cela'),
		() => type('two', 'cela'),
		() => ((read = { ...read, sections: ['b.literal'] }), type('two', 'cela')),
		() => (
			(read = { ...read, personal: [{ trigger: 'x★', output: 'xylo' }] }),
			type('two', 'cela')
		),
		() => ((read = { ...read, terminators: [] }), type('two', 'cela')),
		() => ((read = { ...read, cascade_max_arrows: 1 }), type('two', 'cela'))
	];
	for (const [index, change] of changes.entries()) {
		await change();
		assert.equal(calls.runs, index + 2);
	}

	// Personal hotstrings alone are enough; none at all types nothing.
	read = { sections: [], personal: [{ trigger: 'x★', output: 'xylophone', auto_expand: true }] };
	assert.equal((await type('p', 'xylophone')).typed.report.replaced, 1);
	read = { sections: [], personal: [] };
	const none = await type('p', 'xylophone');
	assert.equal(none.typed, null);
	assert.equal(none.active.fromHost, true);
}

/** The job goes to a worker when the page can start one. */
async function inWorker() {
	const value = () => ({ ngrams: {}, plain: {}, report: {} });
	const { Fake, made } = fakeWorker((worker) =>
		worker.onmessage({ data: { id: 1, result: value() } })
	);
	const { option, calls } = page({ url: 'https://site/worker.js', Worker: Fake });
	const typer = option.createTyper();
	const type = (corpus) => typer.type({ id: 'c', corpus, host: null, ticked: ['a.key'] });
	const { typed } = await type({ text: 'cela' });
	assert.deepStrictEqual(typed.report, {});
	assert.equal(calls.runs, 0);
	assert.deepStrictEqual(calls.urls, ['shortcut_typing/shortcut_typing_worker.js']);
	assert.equal(made[0].url, 'https://site/worker.js');
	assert.equal(made[0].terminated, 1);
	const [{ id, job }] = made[0].posted;
	assert.equal(id, 1);
	assert.equal(job.text, 'cela');
	assert.equal(job.wordList, false);
	assert.deepStrictEqual(
		job.mappings.map((m) => m.trigger),
		['c★']
	);
	assert.equal(job.options.cascadeMaxArrows, 3);
	assert.equal(job.options.terminators.length, 2);

	for (const [format, wordList] of [
		['word_frequencies', true],
		['tsv', false]
	]) {
		await type({ builtin: { format } });
		// The same text typed again is not run again, whatever its format.
		made.length = 1;
		const fresh = option.createTyper();
		await fresh.type({ id: 'c', corpus: { builtin: { format } }, ticked: ['a.key'] });
		assert.equal(made[1].posted[0].job.wordList, wordList, format);
	}
}

/** A worker that fails refuses with its reason; a page without one types itself. */
async function workerFailures() {
	const outcome = async (answer) => {
		const { Fake, made } = fakeWorker(answer);
		const { option } = page({ url: 'u', Worker: Fake });
		const call = option
			.createTyper()
			.type({ id: 'c', corpus: { text: 'cela' }, host: null, ticked: ['a.key'] });
		const error = await call.then(
			() => assert.fail('a failed worker gives nothing'),
			(e) => e
		);
		assert.equal(made[0].terminated, 1);
		return error;
	};
	const answered = await outcome((w) =>
		w.onmessage({ data: { id: 1, error: { code: 'word_list_line', message: 'line 2' } } })
	);
	assert.deepStrictEqual([answered.code, answered.message], ['word_list_line', 'line 2']);
	for (const [message, expected] of [
		['boom', 'boom'],
		['', 'shortcut typing worker failed']
	]) {
		let prevented = 0;
		const error = await outcome((w) =>
			w.onerror({ message, preventDefault: () => (prevented += 1) })
		);
		assert.equal(error.message, expected);
		assert.equal(prevented, 1);
	}

	const { Fake, made } = fakeWorker(() => {});
	class Refusing {
		constructor() {
			throw new Error('blocked by the page policy');
		}
	}
	for (const setup of [{ url: null, Worker: Fake }, { url: 'u' }, { url: 'u', Worker: Refusing }]) {
		const { option, calls } = page(setup);
		const { typed } = await option
			.createTyper()
			.type({ id: 'c', corpus: { text: 'cela' }, host: null, ticked: ['a.key'] });
		assert.equal(typed.report.replaced, 1);
		assert.equal(calls.runs, 1);
	}
	assert.equal(made.length, 0, 'no worker without an address');
}

// ====================================
// ====================================
// ======= 3/ Per layout ==============
// ====================================
// ====================================

/** The magic key's character and the tables each layout types. */
function perLayout() {
	const { option, calls } = page();
	const cases = [
		[AZERTY, 'ù'],
		[QWERTY, ';'],
		[OTHER, '★'],
		[{}, '★'],
		[{ rows: {} }, '★'],
		[{ rows: { KeyQ: [null], KeyW: [] } }, '★']
	];
	for (const [layout, char] of cases) assert.equal(option.magicCharOf(layout), char);

	const typed = {
		ngrams: { chars: { '★': 2 }, bigrams: {}, trigrams: {} },
		plain: { chars: { a: 1 } },
		byChar: new Map(),
		plainPrepared: null
	};
	assert.deepStrictEqual(option.countsFor(typed, AZERTY).chars, { ù: 2 });

	const azerty = option.tablesFor(typed, AZERTY);
	assert.deepStrictEqual(azerty.prepared.chars, { ù: 2 });
	assert.equal(option.tablesFor(typed, { ...AZERTY }), azerty);
	assert.deepStrictEqual(option.tablesFor(typed, QWERTY).prepared.chars, { ';': 2 });
	assert.equal(calls.prepared.length, 2);

	const plain = option.plainTables(typed);
	assert.equal(plain.prepared, typed.plain);
	assert.equal(option.plainTables(typed), plain);
	assert.equal(calls.prepared.length, 3);
}

/** What a layout cannot type, and the presses it saves. */
function savings() {
	const { option } = page();
	const result = (presses, unsupportedChars) => ({ coverage: { presses, unsupportedChars } });
	assert.deepStrictEqual(option.untypeable(AZERTY, result(1, { ù: 3 })), {
		name: 'Azerty',
		char: 'ù',
		count: 3
	});
	for (const chars of [undefined, {}, { ù: 0 }, { x: 4 }])
		assert.equal(option.untypeable(AZERTY, result(1, chars)), null);

	const report = { undos: 5 };
	assert.deepStrictEqual(option.layoutSaving(AZERTY, result(60), result(200), report), {
		name: 'Azerty',
		saved: 135,
		share: 67.5
	});
	assert.deepStrictEqual(option.layoutSaving(AZERTY, result(0), result(0), { undos: 0 }), {
		name: 'Azerty',
		saved: 0,
		share: 0
	});
	assert.equal(option.layoutSaving(AZERTY, result(60, { ù: 1 }), result(200), report), null);
}

module.exports = async () => {
	refusals();
	await hotstrings();
	await texts();
	await kept();
	await inWorker();
	await workerFailures();
	perLayout();
	savings();
};
