// tools/test/analyzer-comparer/movement.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Tables of One Layout
 * DESCRIPTION:
 * What « One layout » shows of the detailed layout, read as a reader reads it:
 * the movement and rhythm tables, the key pair matrix and its pairs, the words,
 * the classes, layers, standing, metrics, ways of typing, credit, loads and
 * missing characters, alone and beside a comparison.
 *
 * FEATURES & RATIONALE:
 * 1. Every number comes from the engine's public API on the tables the page
 *    analysed, or is worked out by hand from a corpus of a few pairs.
 * 2. One mount serves every case: layouts and corpora made for the edges (a
 *    twin, a layout lacking letters, a text without a pair) sit side by side.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read, strings, SAMPLE } = require('../lib/comparer-mount.cjs');

const EN = strings('en');
const NBSP = '\u00a0';
const ZWSP = '\u200b';
const SHY = '\u00ad';

/** A string of the page, its placeholders filled. */
const say = (key, values = {}) =>
	EN[`layout_analysis.${key}`].replace(/\{(\w+)\}/g, (_, name) => values[name]);
const metric = (id) => say(`metric.${id}`);
const num = (value, digits) =>
	value.toLocaleString('en', { minimumFractionDigits: digits, maximumFractionDigits: digits });
const plus = (value, digits) => (value > 0 ? '+' : '') + num(value, digits);
const points = (text) => `${text}${NBSP}points`;

/** A cell as one line: its tag, scope and class, then its text. */
const cell = (node) =>
	`${node.localName}${node.scope ? `[${node.scope}]` : ''}` +
	`${node.className ? `.${node.className}` : ''} ${node.textContent}`;
const cells = (rows) => rows.map((row) => row.children.map(cell));
const col = (text) => `th[col] ${text}`;
const row = (text) => `th[row] ${text}`;
const td = (text) => `td ${text}`;
const figure = (text) => `td.la-num ${text}`;

/** A table's sections and rows, each cell as one line. */
function grid(table) {
	const [head, body, ...rest] = table.children;
	assert.deepEqual([head.localName, body.localName, rest.length], ['thead', 'tbody', 0]);
	return { head: cells(head.children), body: cells(body.children) };
}

const round = (value) => Number(value.toFixed(6));

/** A bar figure's rows: label, written value, bar width in % and target mark. */
const bars = (table) =>
	table.children.map((line) => {
		const mark = line.querySelector('.la-target');
		return [
			line.children[0].textContent,
			line.children[2].textContent,
			round(parseFloat(line.querySelector('.la-bar').style.width))
		].concat(mark ? [round(parseFloat(mark.style.left))] : []);
	});

/** The bars of [label, value] entries on a scale, in % unless written otherwise. */
const drawn = (entries, scale, write = (v) => `${num(v, 1)}%`) =>
	entries.map(([label, value]) => [
		label,
		write(value),
		scale > 0 ? round(Math.min(100, (100 * value) / scale)) : 0
	]);

// Pairs one finger types on QWERTY, which a key typing both at once saves.
const CHORDS = 'br my ow zy lo de un rf ft ce ol ki';

/** The text of every corner: chords, two ways of a character, invisible characters. */
const TEXT =
	SAMPLE +
	`${CHORDS} `.repeat(3) +
	'Pack my box with five dozen liquor jugs; how vexingly quick daft zebras jump. ' +
	`é é bé né ${NBSP}${NBSP}x b${NBSP} v${NBSP} n${NBSP} v${NBSP} ${`x ${NBSP}`.repeat(3)}${ZWSP}${ZWSP}a${ZWSP}é c${ZWSP}x${ZWSP} á${SHY}`;

/** The layouts made for the edges, over QWERTY's keys. */
function madeLayouts(qwerty) {
	const mine = structuredClone(qwerty.rows);
	const digits = 'Digit1 Digit2 Digit3 Digit4 Digit5 Digit6 Digit7 Digit8 Digit9 Digit0';
	`${digits} Minus Equal`.split(' ').forEach((code, i) => {
		mine[code] = [CHORDS.split(' ')[i], null, null, null];
	});
	mine.BracketRight = [` ${NBSP}`, null, null, null];
	mine.KeyB[2] = 'é';
	mine.KeyV[2] = NBSP;
	mine.KeyC[2] = ZWSP;
	mine.KeyN[2] = { dead: 'acute' };
	const lacking = structuredClone(qwerty.rows);
	delete lacking.KeyZ;
	delete lacking.Space;
	return [
		{
			id: 'personal',
			name: 'Mine',
			licence: 'MIT',
			rows: mine,
			dead: { acute: { ' ': '´', e: 'é', a: 'á', x: NBSP, c: ZWSP } }
		},
		{ id: 'lacking', name: 'Lacking', origin: 'library', source: 'neo_layout', rows: lacking },
		{
			id: 'twin',
			name: 'Twin',
			origin: 'library',
			source: 'plain',
			licence: 'WTFPL',
			authors: ['Ada', 'Bo'],
			url: 'https://twin.test/',
			rows: qwerty.rows
		}
	];
}

/**
 * A corpus whose busiest 32 keys only alternate hands (no point), while three
 * rarer keys hold every same-finger pair: with each other and with a busy key.
 */
function rareCorpus() {
	const left = '2345qwertasdfgzx';
	const right = '7890yuiophjkl;,m';
	const bigrams = { vb: 1, dc: 1, cd: 1 };
	const chars = { v: 1, b: 1, c: 2, d: 2 };
	for (const [i, char] of Array.from(left).entries()) {
		bigrams[char + right[i]] = 10;
		chars[char] = (chars[char] || 0) + 10;
		chars[right[i]] = 10;
	}
	return { chars, bigrams, trigrams: {} };
}

// What a pair's cell looks like: by share, or by the sign of its points.
const byCount = () => ['count', ''];
const bySign = (v) => (v > 0 ? ['gain', '+'] : v < 0 ? ['loss', '−'] : ['zero', '']);

const E = () => read('LAYOUT_ANALYSIS');

async function main() {
	let qwerty;
	const opened = [];
	// Read by the mount once the engine is loaded, which both are made with.
	const host = {
		openLink: (url) => opened.push(url),
		get layouts() {
			qwerty = E()
				.libraryLayouts()
				.find((l) => l.id === 'qwerty');
			return madeLayouts(qwerty);
		},
		get corpora() {
			const of = (text) => E().ngramsFromText(text);
			read('LAYOUT_ANALYSIS_DATA').library_sources.plain = { name: 'Plain', licence_id: 'MIT' };
			return [
				{ id: 'text', title: 'Text', tables: { ...of(TEXT), words: E().wordsFromText(TEXT) } },
				{ id: 'lone', title: 'Lone', tables: { ...of('q'), words: {} } },
				{ id: 'calm', title: 'Calm', tables: { ...of('qp'), words: { fj: 3, ed: 1 } } },
				{ id: 'rare', title: 'Rare', tables: rareCorpus() }
			];
		}
	};
	const page = await mount({
		host,
		saved: {
			tab: 'chains',
			corpus: 'text',
			selected: ['qwerty', 'azerty', 'aptv3', 'personal', 'lacking', 'twin']
		}
	});
	const { $, choose, openView, press, text } = page;
	// What the page last analysed: its results, by layout, on the tables it used.
	let last;
	page.comparer.onResults((results, tables, { layouts, tablesOf }) => {
		last = { results, of: (id) => results.find((r) => r.layout.id === id), layouts, tablesOf };
	});
	const board = { keyboard: 'iso' };
	const engine = (call, id) => E()[call](last.layouts.get(id), last.tablesOf(last.of(id)), board);
	const shown = async (main, versus = '') => {
		await choose('la-frame-main', main);
		await choose('la-frame-comp', versus);
	};

	await movementCase();
	await rankTooFewCase();
	await matrixCase();
	await classesCase();
	await wordsCase();
	await typingCase();
	await metricsCase();
	await detailsCase();
	await edgeCorporaCase();
	await missingKeysCase();
	await aloneCase();
	assert.deepEqual(page.warnings, []);

	/** Movement and rhythm: every class of both layouts, then their difference. */
	async function movementCase() {
		const pct = (v) => figure(`${num(v, 2)}%`);
		const classes = [...E().MOVEMENT_CLASSES, ...E().MOVEMENT_EXTRA];
		const className = (id) =>
			E().MOVEMENT_EXTRA.includes(id) || id.endsWith('_sfs') ? say(`movement.${id}`) : metric(id);
		const tables = (names, ms) => {
			const pair = ms.length === 2;
			const movement = {
				head: [
					[
						say('movement.class'),
						...names.flatMap((layout) => [
							say('movement.bigrams', { layout }),
							say('movement.skipgrams', { layout })
						]),
						...(pair ? [say('movement.delta_bigrams'), say('movement.delta_skipgrams')] : [])
					].map(col)
				],
				body: classes.map((id) => [
					row(className(id)),
					...ms.flatMap((m) => [pct(m.bigram[id]), pct(m.skipgram[id])]),
					...(pair
						? ['bigram', 'skipgram'].map((kind) =>
								figure(plus(ms[1][kind][id] - ms[0][kind][id], 2))
							)
						: [])
				])
			};
			const rhythm = {
				head: [
					[
						say('movement.class'),
						...names.flatMap((layout) => [
							say('movement.all', { layout }),
							say('movement.no_thumbs', { layout })
						]),
						...(pair ? [say('movement.delta_all')] : [])
					].map(col)
				],
				body: E().RHYTHM_CLASSES.map((id) => [
					row(className(id)),
					...ms.flatMap((m) => [pct(m.rhythm.all[id]), pct(m.rhythm.noThumbs[id])]),
					...(pair ? [figure(plus(ms[1].rhythm.all[id] - ms[0].rhythm.all[id], 2))] : [])
				])
			};
			return [movement, rhythm];
		};
		for (const [names, ids] of [
			[
				['AZERTY (FR)', 'Mine'],
				['azerty', 'personal']
			],
			[['Mine'], ['personal']]
		]) {
			await shown(...ids);
			const ms = ids.map((id) => engine('movementTable', id));
			assert.deepEqual([grid($('la-movement')), grid($('la-rhythm'))], tables(names, ms));
		}
		assert.equal(page.all('#la-movement button, #la-rhythm button').length, 0);
		assert.equal(text('la-movement-rank-status'), '');
	}

	/** Neither the user's own layout nor one lacking letters is a reference. */
	async function rankTooFewCase() {
		await press('la-movement-rank');
		assert.equal(
			text('la-movement-rank-status'),
			say('movement.rank_too_few', { count: 4, min: 20 })
		);
		assert.equal($('la-movement-rank').disabled, false);
		assert.equal(page.all('#la-movement button').length, 0);
	}

	/** What a key of a layout types alone, as the tables name it. */
	function keyName(id, code) {
		if (code === 'Space') return '␣';
		const [base] = last.layouts.get(id).rows[code] || [];
		return typeof base === 'string' ? base : code;
	}

	/** A pair's sentence, for its cell's tooltip and assistive technology. */
	function pairText(id, pair) {
		return say('matrix.cell', {
			first: keyName(id, pair.keys[0]),
			second: keyName(id, pair.keys[1]),
			share: num(pair.share, 2),
			count: num(pair.count, 0),
			events: pair.events.map(metric).join(', '),
			points: plus(pair.points, 2)
		});
	}

	/** The matrix as the reader sees it, against the engine's pairs. */
	function matrixIs(id, value, look) {
		const { keys, pairs } = engine('bigramMatrix', id);
		const busiest = keys.slice(0, 32);
		assert.equal(
			text('la-matrix-caption'),
			say('matrix.caption', { keys: busiest.length, all: keys.length })
		);
		const at = new Map(pairs.map((pair) => [pair.keys.join(), pair]));
		const inside = pairs.filter((pair) => pair.keys.every((code) => busiest.includes(code)));
		const most = inside.reduce((max, pair) => Math.max(max, Math.abs(value(pair))), 0);
		const { head, body } = grid($('la-matrix'));
		assert.deepEqual(head, [['td ', ...busiest.map((c) => `th[col].la-keys ${keyName(id, c)}`)]]);
		assert.deepEqual(
			body,
			busiest.map((first) => [
				`th[row].la-keys ${keyName(id, first)}`,
				...busiest.map((second) => {
					const pair = at.get([first, second].join());
					if (!pair) return 'td.la-cell ';
					const [kind, mark] = look(value(pair));
					return `td.la-cell la-cell-${kind} ${mark}${pairText(id, pair)}`;
				})
			])
		);
		for (const [y, line] of $('la-matrix').children[1].children.entries())
			for (const [x, node] of line.children.slice(1).entries()) {
				const pair = at.get([busiest[y], busiest[x]].join());
				assert.equal(node.title || '', pair ? pairText(id, pair) : '');
				const spoken = node.querySelector('.la-sr-only');
				assert.equal(spoken ? spoken.textContent : '', pair ? pairText(id, pair) : '');
				assert.equal(
					node.style.getPropertyValue('--la-share'),
					pair ? `${most > 0 ? Math.round((Math.abs(value(pair)) / most) * 100) : 0}%` : ''
				);
			}
		return most;
	}

	/** The matrix's legend, each part as one line. */
	function legend() {
		return $('la-matrix-legend').childNodes.map((node) =>
			node.nodeType === 3 ? node.data : `${node.localName}.${node.className} ${node.textContent}`
		);
	}

	/** The matrix by share and by points, then every pair in the sortable table. */
	async function matrixCase() {
		await shown('personal');
		const most = matrixIs('personal', (pair) => pair.share, byCount);
		assert.deepEqual(legend(), [
			'0.00%',
			'span.la-heat-ramp ',
			`${num(most, 2)}%`,
			`small.la-muted ${say('heat.scale', { metric: say('matrix.by_count') })}`
		]);
		await choose('la-matrix-by', 'points');
		const widest = matrixIs('personal', (pair) => pair.points, bySign);
		assert.deepEqual(legend(), [
			'span.la-heat-key + Points gained',
			'span.la-heat-key − Points lost',
			`small.la-muted ± ${points(num(widest, 2))}`
		]);
		assert.deepEqual(
			page.all('#la-matrix-legend .la-swatch').map((node) => node.className),
			['la-swatch la-swatch-less', 'la-swatch la-swatch-more']
		);
		await choose('la-matrix-by', 'count');
		await pairsCase();
	}

	/** Each header sorts its own column: a number from the most, a text from A. */
	async function pairsCase() {
		const { pairs } = engine('bigramMatrix', 'personal');
		assert.ok(pairs.length > 100);
		const kept = pairs.slice(0, 100);
		assert.equal(
			text('la-matrix-count'),
			say('matrix.table_count', { shown: 100, total: pairs.length })
		);
		const columns = [
			['matrix.first', (pair) => keyName('personal', pair.keys[0]), 'ascending'],
			['matrix.second', (pair) => keyName('personal', pair.keys[1]), 'ascending'],
			['worst.count', (pair) => pair.count, 'descending'],
			['worst.share', (pair) => pair.share, 'descending'],
			['matrix.events', (pair) => pair.events.map(metric).join(', '), 'ascending'],
			['matrix.points', (pair) => pair.points, 'descending']
		];
		const line = (pair) => [
			`td.la-keys ${keyName('personal', pair.keys[0])}`,
			`td.la-keys ${keyName('personal', pair.keys[1])}`,
			td(`${num(pair.count, 0)}${NBSP}times`),
			td(`${num(pair.share, 2)}%`),
			td(pair.events.map(metric).join(', ')),
			td(points(plus(pair.points, 2)))
		];
		const heads = () => $('la-matrix-pairs').children[0].children[0].children;
		const sorts = () => heads().map((th) => th.getAttribute('aria-sort'));
		const check = (index, direction) => {
			const { head, body } = grid($('la-matrix-pairs'));
			assert.deepEqual(head, [columns.map(([key]) => `th[col].la-sortable ${say(key)}`)]);
			assert.deepEqual(
				sorts(),
				columns.map((_, i) => (i === index ? direction : null))
			);
			const read = columns[index][1];
			const turn = direction === 'ascending' ? 1 : -1;
			const order = (a, b) =>
				typeof read(a) === 'string' ? read(a).localeCompare(read(b), 'en') : read(a) - read(b);
			assert.deepEqual(body, kept.toSorted((a, b) => turn * order(a, b)).map(line));
		};
		check(2, 'descending');
		for (const [index, [, , first]] of columns.entries()) {
			if (index === 2) continue;
			await press(heads()[index].querySelector('button'));
			check(index, first);
		}
		await press(heads()[2].querySelector('button'));
		check(2, 'descending');
		await press(heads()[2].querySelector('button'));
		check(2, 'ascending');
	}

	/** The kinds of pairs and trigrams, each a share of 100 %. */
	async function classesCase() {
		const own = last.of('personal');
		const pairs =
			'sfb repeat lsb scissors half_scissors pinky_ring row_jump roll_in roll_out hand_change';
		assert.deepEqual(
			bars($('la-bigram-classes')),
			drawn(
				pairs.split(' ').map((id) => [metric(id), own.metrics[id]]),
				100
			)
		);
		assert.deepEqual(
			bars($('la-trigram-classes')),
			drawn(
				[
					...['roll3_in', 'roll3_out', 'alternation', 'redirect'].map((id) => [metric(id), id]),
					['Roll and hand change', 'roll_mixed'],
					['Same finger twice in a row', 'same_finger']
				].map(([label, id]) => [label, own.trigramClasses[id]]),
				100
			)
		);
	}

	/** The words: the mean of both layouts, the spread and the fifteen hardest. */
	async function wordsCase() {
		await openView('trace');
		const words = E().wordsFromText(TEXT);
		const effort = (id) => E().wordEfforts(last.layouts.get(id), words, board);
		for (const [main, versus, name] of [
			['personal', 'qwerty', 'QWERTY (US)'],
			['qwerty', 'personal', 'Mine'],
			['qwerty', 'twin', 'Twin'],
			['personal', '']
		]) {
			await shown(main, versus);
			const own = effort(main);
			const mean = say('words.mean', {
				mean: num(own.mean, 1),
				words: own.words.length,
				unsupported: own.unsupported.length
			});
			const theirs = versus && effort(versus).mean;
			assert.equal(
				text('la-words-mean'),
				versus
					? `${mean} ${say('words.mean_versus', {
							layout: name,
							mean: num(theirs, 1),
							delta: plus(own.mean - theirs, 1)
						})}`
					: mean
			);
			assert.deepEqual([$('la-words-none').hidden, $('la-words-body').hidden], [true, false]);
			const bins = E().effortDistribution(own.words, 10);
			assert.deepEqual(
				bars($('la-words-bins')),
				drawn(
					bins.map((bin) => [
						say('words.bin', { from: num(bin.from, 0), to: num(bin.to, 0) }),
						bin.share
					]),
					Math.max(...bins.map((bin) => bin.share))
				)
			);
			assert.ok(own.words.length > 15 && own.unsupported.length > 0);
			assert.deepEqual(grid($('la-words')), {
				head: [['Word', 'Times in the corpus', 'Effort (points)', 'Mostly from'].map(col)],
				body: own.words.slice(0, 15).map((entry) => {
					const most = Math.max(...Object.values(entry.parts));
					const id = Object.keys(entry.parts).find((key) => entry.parts[key] === most);
					return [
						`td.la-keys ${entry.word}`,
						td(`${entry.count}${NBSP}times`),
						td(points(num(entry.effort, 1))),
						td(`${metric(id)} ${points(num(most, 1))}`)
					];
				})
			});
		}
	}

	/** The layers, the ways of typing (an invisible character by its code) and the rules. */
	async function typingCase() {
		await openView('typing');
		const own = last.of('personal');
		const layers = ['modifier_usage', 'altgr_usage', 'dead_key_usage'];
		assert.ok(layers.every((id) => own.metrics[id] > 0));
		assert.deepEqual(
			bars($('la-layers')),
			drawn(
				layers.map((id) => [metric(id), own.metrics[id]]),
				100
			)
		);
		const all = E().typingRows(own, last.layouts.get('personal'));
		assert.ok(all.length > 12, `${all.length} characters with a choice`);
		assert.equal(
			text('la-typing-caption'),
			say('details.typing_caption', {
				share: num(own.typing.changed, 2),
				count: own.typing.alternatives
			})
		);
		const names = { [NBSP]: 'U+00A0', [ZWSP]: 'U+200B' };
		const top = all.slice(0, 12);
		// Both invisible characters and the chord that only starts and ends with one.
		for (const char of [NBSP, ZWSP, ` ${NBSP}`])
			assert.ok(
				top.some((entry) => entry.char === char),
				JSON.stringify(char)
			);
		assert.ok(top.some((entry) => entry.ways.length > 1));
		assert.deepEqual(grid($('la-typing')), {
			head: [['Character', 'Ways used (share)'].map(col)],
			body: top.map((entry) => [
				row(names[entry.char] || entry.char),
				td(
					entry.ways
						.map((way) => `${say(`typing.${way.kind}`)} ${way.keys} (${num(way.share, 0)}%)`)
						.join(' · ')
				)
			])
		});
		assert.equal($('la-typing').hidden, false);
		await shown('qwerty');
		assert.equal(text('la-typing-caption'), say('details.typing_none'));
		assert.deepEqual([$('la-typing').hidden, $('la-typing').children.length], [true, 0]);
		const { accents, pairs, digits } = last.of('qwerty').simplicity;
		assert.equal(accents, null);
		assert.deepEqual(
			$('la-simplicity').children.map((part) => [part.localName, cells(part.children)]),
			[
				[
					'tbody',
					[
						[row(say('simplicity.accents')), td('not measured')],
						[row(say('simplicity.pairs')), td(`${num(pairs.value, 0)}%`)],
						[row(say('simplicity.digits')), td(`${num(digits.value, 0)}%`)]
					]
				]
			]
		);
	}

	/** Every metric, alone then beside a better, a worse and an equal layout. */
	async function metricsCase() {
		await openView('figures');
		const verdicts = {
			better: '▲ better',
			worse: '▼ worse',
			same: '= equal',
			none: 'not scored'
		};
		const seen = new Set();
		for (const [main, name, versus, other] of [
			['qwerty', 'QWERTY (US)'],
			['personal', 'Mine', 'qwerty', 'QWERTY (US)'],
			['qwerty', 'QWERTY (US)', 'personal', 'Mine'],
			['twin', 'Twin', 'qwerty', 'QWERTY (US)']
		]) {
			await shown(main, versus);
			const own = last.of(main);
			const diff = versus && E().diff(own, last.of(versus));
			const withUnit = (id, value) => {
				const { unit } = E().METRICS[id];
				if (unit === '%') return `${value}%`;
				return `${value}${NBSP}${say(`unit.${unit}`)}`;
			};
			const delta = ({ verdict }, value) => {
				seen.add(verdict);
				return `td.la-delta ${value} ${verdicts[verdict]}`;
			};
			assert.deepEqual(grid($('la-metrics')), {
				head: [['Metric', name, ...(versus ? [other, 'Difference'] : [])].map(col)],
				body: (versus
					? [
							[
								row(say('table.score')),
								td(points(num(diff.score.a, 1))),
								td(points(num(diff.score.b, 1))),
								delta(diff.score, points(plus(diff.score.delta, 1)))
							]
						]
					: []
				).concat(
					Object.keys(E().METRICS).map((id) => {
						const digits = E().metricDigits(id);
						const base = [row(`${metric(id)} i`), td(withUnit(id, num(own.metrics[id], digits)))];
						if (!versus) return base;
						const entry = diff.metrics[id];
						return base.concat(
							td(withUnit(id, num(entry.b, digits))),
							delta(entry, withUnit(id, plus(entry.delta, digits)))
						);
					})
				)
			});
			assert.deepEqual(
				page.all('#la-metrics .la-verdict').map((node) => node.className),
				versus
					? [diff.score, ...Object.values(diff.metrics)].map(
							({ verdict }) => `la-verdict la-verdict-${verdict}`
						)
					: []
			);
			// The mark repeats the word: drawn only, and none where nothing is scored.
			assert.deepEqual(
				page
					.all('#la-metrics .la-verdict')
					.map((node) =>
						node.children.map((mark) => [
							mark.className,
							mark.getAttribute('aria-hidden'),
							mark.textContent
						])
					),
				versus
					? [diff.score, ...Object.values(diff.metrics)].map(({ verdict }) =>
							verdict === 'none' ? [] : [['la-verdict-mark', 'true', verdicts[verdict][0]]]
						)
					: []
			);
			assert.deepEqual(
				page.all('#la-metrics tbody .la-info').map((node) => node.dataset.info),
				Object.keys(E().METRICS)
			);
		}
		assert.deepEqual([...seen].sort(), ['better', 'none', 'same', 'worse']);
	}

	/** Who made a layout, its licence, what it lacks, its standing and its points. */
	async function detailsCase() {
		await openView('details');
		const licence = (name) => say('details.licence', { licence: name });
		const cases = [
			['qwerty', 'By Christopher Latham Sholes.', qwerty.url, 'licence not stated', null],
			['azerty', 'From the reference collection.', '', 'licence not stated', null],
			[
				'aptv3',
				'From the oxeylyzer collection.',
				'',
				`${licence('Apache 2.0')} · layout re-encoded`,
				'https://www.apache.org/licenses/LICENSE-2.0'
			],
			['personal', '', '', '', null],
			[
				'lacking',
				'From the neo_layout collection.',
				'',
				'licence not stated · layout re-encoded',
				null
			],
			[
				'twin',
				'By Ada, Bo.',
				'https://twin.test/',
				licence('WTFPL'),
				'https://www.wtfpl.net/txt/copying/'
			]
		];
		for (const [id, credit, url, line, licenceUrl] of cases) {
			await shown(id);
			const own = last.of(id);
			assert.equal(text('la-details-title'), `${own.layout.name} — rank ${own.rank}`);
			assert.equal(text('la-details-credit'), credit);
			const link = $('la-details-link');
			assert.deepEqual(
				[link.hidden, link.getAttribute('href'), link.textContent],
				[url === '', url || '#', url]
			);
			assert.equal(text('la-details-licence'), line);
			assert.deepEqual(
				$('la-details-licence').children.map((a) => [
					a.localName,
					a.className,
					a.getAttribute('href'),
					a.target,
					a.rel
				]),
				licenceUrl ? [['a', '', licenceUrl, '_blank', 'noopener']] : []
			);
		}
		// Both links open through the host, which has the browser.
		opened.length = 0;
		$('la-details-link').click();
		$('la-details-licence').children[0].click();
		assert.deepEqual(opened, ['https://twin.test/', 'https://www.wtfpl.net/txt/copying/']);

		await shown('qwerty');
		const lacks = last.of('qwerty').coverage.unsupportedChars;
		const codes = { [NBSP]: 'U+00A0', [ZWSP]: 'U+200B', [SHY]: 'U+00AD', ' ': 'U+0020' };
		const named = (chars) =>
			Object.keys(chars)
				.sort((a, b) => chars[b] - chars[a])
				.map((char) => codes[char] || char)
				.join(' ');
		assert.ok(named(lacks).includes('U+00AD') && named(lacks).includes('U+200B'));
		assert.equal(text('la-unsupported'), say('details.unsupported', { chars: named(lacks) }));
		assert.ok(' ' in last.of('lacking').coverage.unsupportedChars);
		await shown('lacking');
		assert.equal(
			text('la-unsupported'),
			`${say('incomplete.details', { chars: 'space z Z' })} ` +
				say('details.unsupported', { chars: named(last.of('lacking').coverage.unsupportedChars) })
		);

		await shown('personal');
		const standing = E().standing(last.results, 'personal');
		assert.deepEqual(
			bars($('la-standing')),
			Object.entries(standing).map(([id, { beats }]) => [
				metric(id),
				say('standing.value', { beats, others: 5 }),
				round((100 * beats) / 5)
			])
		);
		const parts = Object.entries(last.of('personal').score.contributions).filter(
			([, v]) => v !== 0
		);
		assert.ok(parts.length < Object.keys(last.of('personal').score.contributions).length);
		assert.deepEqual(
			bars($('la-contributions')).map((bar) => bar.slice(0, 2)),
			parts
				.toSorted((a, b) => Math.abs(b[1]) - Math.abs(a[1]))
				.map(([id, v]) => [metric(id), points(plus(v, 1))])
		);
		await loadsCase();
	}

	/** The travel of each finger, its load beside the ideal, the hands and the rows. */
	async function loadsCase() {
		await openView('load');
		const own = last.of('personal');
		const travel = Object.entries(own.fingerDistance);
		assert.deepEqual(
			bars($('la-travel')),
			drawn(
				travel.map(([id, mm]) => [say(`finger.${id}`), mm]),
				Math.max(...travel.map(([, mm]) => mm)),
				(mm) => `${num(mm, 2)}${NBSP}mm`
			)
		);
		const shares = Object.entries(own.fingerShares);
		const top = Math.max(...shares.flatMap(([id, v]) => [v, own.idealLoad[id]]));
		assert.deepEqual(
			bars($('la-fingers')),
			shares.map(([id, value]) => [
				say(`finger.${id}`),
				`${num(value, 1)}% (Ideal load: ${num(own.idealLoad[id], 1)}%)`,
				round((100 * value) / top),
				round((100 * own.idealLoad[id]) / top)
			])
		);
		assert.deepEqual(
			bars($('la-hands-rows')),
			drawn(
				[
					['Left hand', own.hands.left],
					['Right hand', own.hands.right],
					...['number_row', 'top_row', 'home_row', 'bottom_row'].map((id) => [
						metric(id),
						own.metrics[id]
					])
				],
				100
			)
		);
	}

	/** A text without a pair, one hand change, no word table, and pairs beyond the 32 busiest keys. */
	async function edgeCorporaCase() {
		await shown('twin');
		await openView('load');
		await choose('la-corpus', 'lone');
		// « q » alone: one finger moves and bears the whole load, over any ideal.
		for (const id of ['la-travel', 'la-fingers'])
			assert.deepEqual(
				bars($(id))
					.filter(([, , width]) => width > 0)
					.map(([label, , width]) => [label, width]),
				[['Left pinky', 100]]
			);
		await openView('trace');
		assert.deepEqual([$('la-words-none').hidden, $('la-words-body').hidden], [false, true]);
		await openView('chains');
		assert.deepEqual(legend().slice(0, 3), ['0.00%', 'span.la-heat-ramp ', '0.00%']);
		assert.equal(text('la-matrix-count'), say('matrix.table_count', { shown: 0, total: 0 }));
		assert.deepEqual(grid($('la-matrix')), { head: [['td ']], body: [] });

		await choose('la-corpus', 'calm');
		await choose('la-matrix-by', 'points');
		assert.equal(
			matrixIs('twin', (pair) => pair.points, bySign),
			0
		);
		assert.equal(page.all('#la-matrix .la-cell-zero').length, 1);
		await openView('trace');
		// « fj » rests on the home keys: no effort, so nothing it comes from.
		const [ed, fj] = grid($('la-words')).body;
		assert.equal(ed[0], 'td.la-keys ed');
		assert.ok(ed[3].endsWith(`${NBSP}points`));
		assert.deepEqual(fj, ['td.la-keys fj', td(`3${NBSP}times`), td(points('0.0')), td('')]);

		await choose('la-corpus', 'rare');
		assert.deepEqual([$('la-words-none').hidden, $('la-words-body').hidden], [false, true]);
		await openView('chains');
		assert.equal(
			matrixIs('twin', (pair) => pair.points, bySign),
			0
		);
		assert.equal(text('la-matrix-caption'), say('matrix.caption', { keys: 32, all: 35 }));
		// The costly pairs hold a key out of the matrix: its scale ignores them.
		assert.equal(legend()[2], `small.la-muted ± ${points('0.00')}`);
		assert.equal(grid($('la-matrix-pairs')).body.length, 19);
		await choose('la-matrix-by', 'count');
	}

	/** A board without a number row says which keys of the layout it lacks. */
	async function missingKeysCase() {
		await choose('la-corpus', 'calm');
		await openView('details');
		await choose('la-keyboard', 'corne');
		const { missingKeys, missingRequired } = last.of('twin').coverage;
		assert.ok(missingKeys.includes('Digit1') && missingRequired.length === 0);
		assert.equal(
			text('la-unsupported'),
			say('details.missing_keys', { keys: missingKeys.join(' ') })
		);
		await choose('la-keyboard', 'iso');
		assert.equal(text('la-unsupported'), '');
	}

	/** A layout compared with none beats none of none. */
	async function aloneCase() {
		await press('la-clear');
		const label = page
			.all('#la-layout-list label')
			.find((node) => node.textContent.trim() === 'Twin');
		const box = label.querySelector('input');
		box.checked = true;
		await page.fire(box, 'change');
		assert.deepEqual(
			last.results.map((r) => r.layout.id),
			['twin']
		);
		assert.ok(bars($('la-standing')).length > 0);
		for (const [, value, width] of bars($('la-standing')))
			assert.deepEqual([value, width], [say('standing.value', { beats: 0, others: 0 }), 0]);
	}
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
