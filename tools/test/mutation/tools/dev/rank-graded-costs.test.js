// tools/test/mutation/tools/dev/rank-graded-costs.test.js

/**
 * ==============================================================================
 * MODULE: Graded Costs Ranking Report Tests
 * DESCRIPTION:
 * The ranking tool with a fake analysis engine whose ranks are chosen here:
 * what each model's engine receives, the whole Markdown report and every
 * refusal.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { load, tool, fakeFs, fakeProcess, fakeConsole } from '../lib/load-source.js';

const LA = '/ui/layout_analysis';
const SCRIPTS = [
	'/ui/_generated/key_legend.js',
	`${LA}/_generated/analysis_data.js`,
	`${LA}/analysis_engine.js`
];
const CORPORA = ['fr_don_quichotte', 'fr_wikipedia_1m', 'en_don_quixote', 'en_wikipedia_1m'];
const IDS = ['ergopti', 'ergopti_b', 'c', 'e', 'd', 'f', 'g', 'h', 'i', 'xergopti', 'j'];
// Ranks by library order: flat, then graded (j ties with i's move).
const FLAT = [5, 1, 2, 3, 4, 6, 7, 8, 9, 10, 11];
const GRADED = [1, 2, 3, 4, 5, 6, 7, 8, 11, 9, 10];

/**
 * Runs the tool.
 * @param {{args?: string[], files?: object, incomplete?: string[], extra?: boolean,
 *   tables?: boolean, ids?: string[]}} [options]
 */
function run({ args = [], files = {}, incomplete = ['h'], extra, tables = true, ids = IDS } = {}) {
	const corpora = args.find((a) => a.startsWith('--corpora='));
	const all = corpora ? corpora.slice(10).split(',') : CORPORA;
	const fs = fakeFs({
		...Object.fromEntries(SCRIPTS.map((f) => [f, `script ${f}`])),
		...Object.fromEntries(all.map((c) => [`${LA}/_generated/corpus_${c}.js`, `corpus ${c}`])),
		...files
	});
	const engines = [];
	const vm = {
		createContext: (sandbox) => {
			const engine = {
				ran: [],
				data: { grades: 'shipped', weights: { row_jump: 1, hand_run: 2 }, floors: 'shipped' },
				analysed: []
			};
			engine.E = {
				flatGrades: () => 'FLAT',
				prepareNgrams: (t) => ({ prepared: t }),
				libraryLayouts: () => ids.map((id) => ({ id, name: `N-${id}` })),
				analyse: (layout, table, how) => {
					engine.analysed.push([layout.id, table, how]);
					return { layout, incomplete: incomplete.includes(layout.id) };
				},
				rank: (results) => {
					const flat = engine.data.grades === 'FLAT';
					const ranks = flat ? FLAT : GRADED;
					const list = results.map((r, i) => ({
						...r,
						rank: ranks[i],
						score: {
							total: 100 - ranks[i] - (flat ? 0.25 : 0),
							contributions: flat
								? { sfb: 1, row_jump: 0, distance: 2, hand_run: 0 }
								: { sfb: 1 + i, row_jump: -0.5, distance: 2, hand_run: r.incomplete ? 999 : 0.25 }
						}
					}));
					return extra && !flat ? list.concat({ ...list[0], layout: { id: 'z' } }) : list;
				}
			};
			sandbox.engine = engine;
			engines.push(engine);
		},
		runInContext: (code, sandbox, options) => {
			const { engine } = sandbox;
			if (options) {
				engine.ran.push([code, options.filename]);
				return undefined;
			}
			if (code === 'LAYOUT_ANALYSIS') return engine.E;
			if (code === 'LAYOUT_ANALYSIS_DATA') return engine.data;
			engine.expression = code;
			return tables ? `tables of ${code}` : undefined;
		}
	};
	const console_ = fakeConsole();
	const process_ = fakeProcess({ argv: ['node', 'x', ...args] });
	load(tool('dev', 'measure/rank-graded-costs.cjs'), {
		console: console_,
		process: process_,
		fakes: {
			fs,
			path,
			vm,
			'../../lib/paths.cjs': { shared: (name) => `/${name}` }
		}
	});
	return { out: process_.written.join(''), err: console_.err, engines, writes: process_.written };
}

const corpusExpression = (c) => `LAYOUT_ANALYSIS_CORPORA["${c}"]`;

test('each model ranks every default corpus in its own engine', () => {
	const { engines, err, writes } = run();
	assert.equal(engines.length, 8);
	assert.deepEqual(engines[0].ran, [
		...SCRIPTS.map((f) => [`script ${f}`, f]),
		[`corpus ${CORPORA[0]}`, `${LA}/_generated/corpus_${CORPORA[0]}.js`]
	]);
	assert.equal(engines[0].expression, corpusExpression(CORPORA[0]));
	const [flat, graded] = engines;
	assert.deepEqual(flat.data, {
		grades: 'FLAT',
		weights: { row_jump: 0, hand_run: 0 },
		floors: 'shipped'
	});
	assert.deepEqual(graded.data, {
		grades: 'shipped',
		weights: { row_jump: 1, hand_run: 2 },
		floors: 'shipped'
	});
	assert.deepEqual(flat.analysed[0], [
		'ergopti',
		{ prepared: `tables of ${corpusExpression(CORPORA[0])}` },
		{ keyboard: 'iso' }
	]);
	assert.deepEqual(
		err,
		CORPORA.map((c) => `rank-graded-costs: ${c} ranked (11 layouts)`)
	);
	assert.equal(writes.length, 1);
});

const REPORT = `### one

Spearman rank correlation 0.8818; 3 of the flat top 4 stay in the graded top 4.

Mean change of each graded metric's points over the 10 complete layouts: sfb 4.80, row_jump -0.50, distance 0.00, hand_run 0.25.

| Graded rank | Layout | Graded score | Flat rank | Flat score | Move |
| ---: | --- | ---: | ---: | ---: | :---: |
| 1 | N-ergopti | 99.0 | 5 | 94.8 | +4 |
| 2 | N-ergopti_b | 98.0 | 1 | 98.8 | −1 |
| 3 | N-c | 97.0 | 2 | 97.8 | −1 |
| 4 | N-e | 96.0 | 3 | 96.8 | −1 |

Ergopti's layouts:

| Layout | Graded rank | Graded score | Flat rank | Flat score | Move |
| --- | ---: | ---: | ---: | ---: | :---: |
| N-ergopti | 1 | 99.0 | 5 | 94.8 | +4 |
| N-ergopti_b | 2 | 98.0 | 1 | 98.8 | −1 |

Largest moves up: N-ergopti (+4), N-j (+1), N-xergopti (+1), N-f (=), N-g (=), N-c (−1), N-d (−1), N-e (−1).

Largest moves down: N-i (−2), N-ergopti_b (−1), N-e (−1), N-d (−1), N-c (−1), N-g (=), N-f (=), N-xergopti (+1).

`;

test('the report of one corpus', () => {
	assert.equal(run({ args: ['--corpora=one', '--top=4'] }).out, REPORT);
});

test('corpora follow each other, and --all adds every score', () => {
	const { out } = run({ args: ['--corpora=a,b', '--top=4', '--all'] });
	const one = (c) => REPORT.slice(0, -1).replace('### one', `### ${c}`);
	const every = IDS.map((id, i) => {
		const cell = `${(99.75 - FLAT[i]).toFixed(1)} → ${(100 - GRADED[i]).toFixed(1)}`;
		return `| N-${id} | ${cell} | ${cell} |`;
	});
	const table = [
		'### Every layout score',
		'',
		'| Layout | a flat → graded | b flat → graded |',
		'| --- | ---: | ---: |',
		...every,
		''
	].join('\n');
	assert.equal(out, `${one('a')}\n${one('b')}\n${table}\n`);
});

test('thirty rows by default', () => {
	const { out } = run({ args: ['--corpora=one'] });
	assert.match(out, /of the flat top 30 stay in the graded top 30\./);
	assert.match(out, /11 of the flat top 30/);
	const rows = [...out.split("Ergopti's")[0].matchAll(/^\| \d+ \| (\S+) /gm)].map((m) => m[1]);
	assert.deepEqual(rows.slice(-3), ['N-xergopti', 'N-j', 'N-i']);
});

test('a candidate file gives the graded model its weights, floors and grades', () => {
	const candidate = { weights: { w: 1 }, floors: { f: 2 }, grades: { g: 3 } };
	const { engines } = run({
		args: ['--corpora=one', '--candidate=/c=d.json'],
		files: { '/c=d.json': JSON.stringify(candidate) }
	});
	assert.deepEqual(engines[1].data, candidate);
	assert.equal(engines[0].data.grades, 'FLAT');
});

test('a candidate missing a part is refused', () => {
	for (const key of ['weights', 'floors', 'grades'])
		for (const bad of [undefined, 5, null]) {
			const candidate = { weights: {}, floors: {}, grades: {}, [key]: bad };
			assert.throws(
				() =>
					run({
						args: ['--candidate=/c.json'],
						files: { '/c.json': JSON.stringify(candidate) }
					}),
				{ message: `rank-graded-costs: /c.json has no ${key}` }
			);
		}
});

test('bad --top, unknown corpus and rankings of two sizes are refused', () => {
	for (const top of ['0', '-1', '1.5', 'x'])
		assert.throws(() => run({ args: [`--top=${top}`] }), {
			message: 'rank-graded-costs: --top is a positive integer'
		});
	assert.match(run({ args: ['--top=1', '--corpora=one'] }).out, /flat top 1 stay/);
	assert.throws(() => run({ tables: false }), {
		message: 'rank-graded-costs: no corpus fr_don_quichotte'
	});
	assert.throws(() => run({ extra: true }), {
		message: 'rank-graded-costs: the two rankings differ in size'
	});
});

test('an unmoved layout shows « = » and the flat top includes its last rank', () => {
	const { out } = run({ args: ['--corpora=one'] });
	assert.match(out, /^\| 6 \| N-f \| 94\.0 \| 6 \| 93\.8 \| = \|$/m);
	assert.match(run({ args: ['--corpora=one', '--top=5'] }).out, /5 of the flat top 5 stay/);
});
