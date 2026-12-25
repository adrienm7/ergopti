// tools/test/analyzer-formats/info_popover.text.test.cjs

/**
 * ==============================================================================
 * MODULE: Studio Strings and Numbers Tests
 * DESCRIPTION:
 * What info_popover.js promises of the words and numbers of the Studio pages:
 * translation with placeholders, engine refusals, the page's language, number,
 * percent and unit writing, table cells, metric names and formulas.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../../lib/paths.cjs');
const { page, ENGINE } = require('./info_popover.page.cjs');

const NB = '\u00a0';
const EN = JSON.parse(
	fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
);

/** A refusal as the engine throws it. */
const refusalError = (code, values) =>
	Object.assign(new Error('engine words'), { name: 'AnalysisError', code, values });

// ===============================
// ======= 1/ Translation ========
// ===============================

function translation() {
	const { INFO, window } = page({
		strings: {
			hello: 'Hello {name}, {count} times {name}{missing}',
			braces: '{toString} stays',
			plain: 'Just {name}',
			odd: 7
		}
	});
	assert.equal(
		INFO.t('hello', { name: 'Ada', count: 12000 }),
		'Hello Ada, 12,000 times Ada{missing}'
	);
	assert.equal(INFO.t('braces', { a: 1 }), '{toString} stays');
	assert.equal(INFO.t('plain'), 'Just {name}', 'no values: the string as written');
	assert.equal(INFO.t('plain', { name: 0 }), 'Just 0');
	assert.equal(INFO.t('plain', { name: '1.5' }), 'Just 1.5', 'a text is shown as itself');
	assert.equal(INFO.t('no.such.key'), 'no.such.key');
	assert.equal(INFO.t('odd'), 'odd', 'a value that is no text is a gap');
	for (const bad of [1.5, NaN, Infinity])
		assert.throws(
			() => INFO.t('plain', { name: bad }),
			(error) =>
				error instanceof TypeError &&
				error.message.includes(`plain {name} is ${bad}`) &&
				error.message.includes('format(value, digits)')
		);
	delete window._i18n_strings;
	assert.equal(INFO.t('hello'), 'hello', 'no strings yet: the key');
}

// ===============================
// ======= 2/ Refusals ===========
// ===============================

function refusals() {
	const { INFO, window } = page({
		strings: {
			'layout_analysis.error.not_json': 'not JSON',
			'layout_analysis.error.load': '{finger} under {below} on {keyboard}: {sum} {count} {word}',
			'layout_analysis.error.bare': 'bare refusal',
			'layout_analysis.finger.lp': 'Left pinky',
			'layout_analysis.finger.lr': 'Left ring',
			'layout_analysis.keyboard.iso': 'ISO board',
			'layout_analysis.finger.iso': 'WRONG'
		}
	});
	assert.equal(INFO.refusal(new SyntaxError('x')), 'not JSON');
	assert.equal(
		INFO.refusal(
			refusalError('load', {
				finger: 'lp',
				below: 'lr',
				keyboard: 'iso',
				sum: 99.5,
				count: 2000,
				word: 'lp'
			})
		),
		'Left pinky under Left ring on ISO board: 99.50 2,000 lp'
	);
	assert.equal(
		INFO.refusal(
			refusalError('load', {
				finger: 'xx',
				below: 'lr',
				keyboard: 'iso',
				sum: 1,
				count: 1,
				word: ''
			})
		),
		'xx under Left ring on ISO board: 1 1 ',
		'a finger nobody knows shows as typed'
	);
	assert.equal(INFO.refusal(refusalError('bare')), 'bare refusal');
	delete window._i18n_strings;
	assert.equal(INFO.refusal(refusalError('bare')), 'layout_analysis.error.bare');
	// Anything else is a programming error: it comes back as it was.
	for (const other of [
		new TypeError('boom'),
		Object.assign(new Error('a file error'), { code: 'ENOENT' }),
		Object.assign(new Error('no code'), { name: 'AnalysisError' }),
		null,
		undefined
	])
		assert.throws(
			() => INFO.refusal(other),
			(thrown) => thrown === other
		);
}

// ===============================
// ======= 3/ Language ===========
// ===============================

function languageChoice() {
	for (const [strings, asked, lang, wanted] of [
		[{ '_meta.locale': 'de' }, 'tr', 'en', 'de'],
		[{}, 'tr', 'en', 'tr'],
		[{}, undefined, 'en', 'en'],
		[{ '_meta.locale': '' }, 'tr', 'en', 'tr'],
		[{ '_meta.locale': 'not a tag' }, 123, 'en', 'en'],
		[{ '_meta.locale': 'en_US!' }, '', '', 'fr']
	]) {
		const p = page({ strings, lang });
		p.window._i18n_locale = asked;
		assert.equal(p.INFO.locale(), wanted);
		assert.equal(p.INFO.locale(), wanted, 'and again');
		assert.equal(p.warnings.length, wanted === 'fr' ? 1 : 0, 'said once');
	}
}

function languageWarning() {
	const p = page({ lang: '' });
	delete p.window._i18n_strings;
	assert.equal(p.INFO.locale(), 'fr');
	p.INFO.locale();
	assert.deepEqual(p.warnings, [
		'[layout_analysis] no usable page language ([null,null,""]): numbers use fr'
	]);
}

function intlFailure() {
	// A failure of Intl that is not about the tag stays visible.
	const failure = new TypeError('Intl broke');
	const p = page({
		globals: {
			Intl: {
				getCanonicalLocales() {
					throw failure;
				}
			}
		}
	});
	assert.throws(
		() => p.INFO.locale(),
		(thrown) => thrown === failure
	);
}

function cachedIntl() {
	// One check per tag and one formatter per language and decimals: a
	// ranking writes tens of thousands of numbers.
	const made = [];
	const checked = [];
	const counting = {
		getCanonicalLocales(tag) {
			checked.push(tag);
			return Intl.getCanonicalLocales(tag);
		},
		NumberFormat: class extends Intl.NumberFormat {
			constructor(lang, options) {
				super(lang, options);
				made.push(`${lang} ${options.style || options.minimumFractionDigits}`);
			}
		}
	};
	const p = page({ lang: 'not a tag', globals: { Intl: counting } });
	p.window._i18n_locale = 'en';
	p.window._i18n_strings = { '_meta.locale': '??' };
	for (let i = 0; i < 3; i++) {
		assert.equal(p.INFO.format(1.25, 1), '1.3');
		assert.equal(p.INFO.format(2, 2), '2.00');
		assert.equal(p.INFO.withUnit('2', '%'), '2%');
	}
	assert.deepEqual(made, ['en 1', 'en 2', 'en percent']);
	assert.deepEqual(checked, ['??', 'en']);
}

// ===============================
// ======= 4/ Numbers ============
// ===============================

function numbers() {
	for (const [lang, written, percent] of [
		['en', '12,345.68', '12.3%'],
		['fr', '12\u202f345,68', `12,3${NB}%`],
		['tr', '12.345,68', '%12,3'],
		['de', '12.345,68', `12,3${NB}%`]
	]) {
		const { INFO } = page({ lang });
		assert.equal(INFO.format(12345.678, 2), written);
		assert.equal(INFO.format('3', 0), '3', 'a numeric text counts as its number');
		assert.equal(INFO.measure(12.34, 1, '%'), percent);
		assert.equal(INFO.measure(5, 0, 'mm'), `5${NB}mm`);
		assert.equal(INFO.withUnit('-1', 'points'), `-1${NB}points`);
		assert.equal(INFO.NO_BREAK_SPACE, NB);
	}
}

function spacedPercent() {
	// A language whose pattern holds a plain space ties it too.
	class Spaced extends Intl.NumberFormat {
		formatToParts() {
			return [
				{ type: 'percentSign', value: '%' },
				{ type: 'literal', value: ' ' },
				{ type: 'integer', value: '50' },
				{ type: 'literal', value: ' ' },
				{ type: 'unit', value: 'x' }
			];
		}
	}
	const { INFO } = page({
		globals: { Intl: { getCanonicalLocales: Intl.getCanonicalLocales, NumberFormat: Spaced } }
	});
	assert.equal(INFO.withUnit('7', '%'), `%${NB}7${NB}x`);
}

// ===================================
// ======= 5/ Difference cell ========
// ===================================

function differenceCells() {
	const { INFO, make } = page();
	for (const [delta, digits, text] of [
		[1.234, 2, '+1.23'],
		[-1.234, 2, '-1.23'],
		[-0.001, 2, '0.00'],
		[0.004, 2, '0.00'],
		[0, 0, '0']
	]) {
		const row = make('tr');
		const cell = INFO.differenceCell(row, delta, digits, [3, 2]);
		assert.equal(cell.textContent, text);
		assert.equal(cell.localName, 'td');
		assert.equal(cell.className, 'la-num');
		assert.equal(row.dataset.figures, '', 'the row is marked as holding figures to redo');
		assert.equal(cell.dataset.figureOf, 'difference: td:nth-child(3), td:nth-child(2)');
	}
}

// =================================
// ======= 6/ Units, names =========
// =================================

function unitsAndAnalysers() {
	const { INFO } = page({ strings: EN });
	assert.equal(INFO.metricUnit('sfb'), '%');
	assert.equal(INFO.metricUnit('distance'), 'mm');
	assert.equal(INFO.metricUnit('distinct_chars'), 'characters');
	assert.throws(() => INFO.metricUnit('nothing'), /no metric nothing/);
	for (const [unit, text] of [
		['%', '%'],
		['points', 'points'],
		['effort', 'effort'],
		['penalty per character', 'penalty'],
		['cost', 'cost']
	])
		assert.equal(INFO.analyserUnit({ id: 'kla', unit }), text);
	assert.throws(
		() => INFO.analyserUnit({ id: 'new', unit: 'toString' }),
		/analyser new has no words for unit toString/
	);
}

function unknownUnits() {
	const real = page().ENGINE.METRICS;
	const METRICS = { sfb: real.sfb, x: { unit: 'kg' } };
	const p = page();
	p.window.LAYOUT_ANALYSIS = { METRICS };
	assert.throws(() => p.INFO.metricUnit('x'), /metric x has no unit text for kg/);
	assert.throws(() => p.INFO.formulaOf('x'), /metric x has no formula/);
}

function metricNames() {
	const names = {
		plain: 'Home row',
		sfb: 'Same-finger bigrams (SFB) ',
		wide: '同指（SFS）',
		long: 'Too long (ABCDEF)',
		single: 'One (A)',
		inside: 'Before (SFB) after'
	};
	const { INFO } = page({
		strings: Object.fromEntries(
			Object.entries(names).map(([id, name]) => [`layout_analysis.metric.${id}`, name])
		)
	});
	for (const [id, short, spoken] of [
		['plain', null, 'Home row'],
		['sfb', 'SFB', 'SFB, Same-finger bigrams'],
		['wide', 'SFS', 'SFS, 同指'],
		['long', null, 'Too long (ABCDEF)'],
		['single', null, 'One (A)'],
		['inside', null, 'Before (SFB) after']
	]) {
		assert.equal(INFO.metricShort(id), short, id);
		assert.equal(INFO.metricSpoken(id), spoken, id);
	}
}

function shortTitles() {
	const { INFO } = page();
	const long = 'Left-hand shortcuts, weighted by use';
	assert.equal(INFO.shortTitle('Exactly twenty-eight letters'), 'Exactly twenty-eight letters');
	assert.equal(INFO.shortTitle(long), 'Left-hand shortcuts…', 'the comma goes with the cut');
	assert.equal(INFO.shortTitle('One two three four five six: seven'), 'One two three four five…');
	assert.equal(INFO.shortTitle('abcdefghij  klmnopqrst ; uvwxyzabc'), 'abcdefghij  klmnopqrst…');
	assert.equal(INFO.shortTitle(`${'a'.repeat(40)}`), `${'a'.repeat(28)}…`);
}

// =================================
// ======= 7/ Formulas =============
// =================================

function formulas() {
	// A metric with formula words of its own uses them; any other takes the
	// formula of what it is a share of; the weights give the score's.
	const { INFO, window } = page();
	const shares = ['bigrams', 'trigrams', 'keystrokes', 'characters'];
	let own = 0;
	for (const [id, metric] of Object.entries(ENGINE.METRICS)) {
		const mine = EN[`layout_analysis.formula.${id}`] !== undefined && !shares.includes(id);
		if (mine) own++;
		assert.equal(INFO.formulaOf(id), mine ? id : metric.of, id);
		assert.ok(EN[`layout_analysis.formula.${INFO.formulaOf(id)}`], `words for ${id}`);
	}
	assert.ok(own > 8, 'own formulas are in the set');
	assert.equal(INFO.formulaOf('weights'), 'score');
	assert.equal(INFO.formulaOf('fingering'), null);
	assert.equal(INFO.formulaOf('toString'), null);
	delete window.LAYOUT_ANALYSIS;
	assert.equal(INFO.formulaOf('sfb'), null, 'no engine on the page: no formula');
	assert.equal(INFO.formulaOf('weights'), 'score');
}

module.exports = async () => {
	translation();
	refusals();
	languageChoice();
	languageWarning();
	intlFailure();
	cachedIntl();
	numbers();
	spacedPercent();
	differenceCells();
	unitsAndAnalysers();
	unknownUnits();
	metricNames();
	shortTitles();
	formulas();
};
