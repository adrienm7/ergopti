// tools/test/analyzer-comparer/state-figures.test.cjs

/**
 * ==============================================================================
 * MODULE: Which Figures the Comparer Shows
 * DESCRIPTION:
 * Mounts the Comparer with a few layouts and reads what each view and settings
 * section lists: the metrics of every table and chart, the weights of each
 * group, the icons, the classes of the cells that stay in view, the short
 * titles, the shareable link and what the page tells the frame around it.
 * ==============================================================================
 */

'use strict';

require('./state-fast-ids.cjs');
const assert = require('node:assert/strict');
const {
	mount,
	corpusOf,
	strings,
	read,
	dom,
	SAMPLE,
	someLayouts
} = require('../lib/comparer-mount.cjs');

const EN = strings('en');
const say = (key, values = {}) =>
	EN[key].replace(/\{(\w+)\}/g, (whole, name) => (name in values ? values[name] : whole));
const metric = (id) => say(`layout_analysis.metric.${id}`);

const clean = (node) => node.textContent.replace(/\s+/g, ' ').trim();
const texts = (p, selector) => Array.from(p.all(selector), clean);
/** A row's or a header's words without its « i » button. */
const plain = (node) => {
	const copy = node.cloneNode(true);
	copy.querySelectorAll('button.la-info, .la-info').forEach((button) => button.remove());
	return clean(copy);
};

function ownLayout(id, name) {
	const base = read('LAYOUT_ANALYSIS')
		.libraryLayouts()
		.find((layout) => layout.id === 'qwerty');
	return JSON.parse(JSON.stringify({ ...base, id, name, origin: 'user', family: undefined }));
}

const WEIGHTS = {
	pairs: 'sfb sfs sfb_distance lsb scissors half_scissors pinky_ring row_jump',
	rolls: 'roll_in roll_out roll3_in roll3_out alternation hand_run redirect redirect_bad',
	load: 'finger_imbalance hand_imbalance pinky_load',
	position: 'home_row distance outer_column',
	access: 'modifier_usage altgr_usage dead_key_usage',
	bonuses:
		'unsupported compact_fit char_coverage coverage_bonus simplicity direct_digits shortcut_left'
};
const TABS = {
	fingers: 'finger_imbalance hand_imbalance pinky_load',
	bigrams:
		'sfb sfs sfb_distance lsb scissors half_scissors pinky_ring row_jump repeat roll_in ' +
		'roll_out hand_change',
	trigrams: 'roll3_in roll3_out alternation hand_run redirect redirect_bad',
	rows: 'home_row top_row bottom_row number_row distance outer_column',
	misc:
		'unsupported char_coverage distinct_chars coverage_bonus simplicity compact_fit ' +
		'direct_digits shortcut_left modifier_usage altgr_usage dead_key_usage context_key_usage'
};
const LEADERS = 'sfb sfs lsb scissors redirect distance home_row roll_in finger_imbalance';
const BIGRAMS =
	'sfb repeat lsb scissors half_scissors pinky_ring row_jump roll_in roll_out hand_change';
const FINGERS = 'lp lr lm li ri rm rr rp';
const words = (list) => list.split(' ');

/** The settings sections and the layout list's own actions. */
async function settings(p) {
	const groups = Array.from(p.all('.la-weight-group'));
	assert.deepEqual(
		groups.map((group) => group.getAttribute('aria-labelledby')),
		Object.keys(WEIGHTS).map((id) => `la-weight-group-${id}`)
	);
	groups.forEach((group, index) => {
		const id = Object.keys(WEIGHTS)[index];
		assert.equal(group.classList.contains(`la-accent-${index + 1}`), true, `${id}: its accent`);
		assert.deepEqual(
			Array.from(group.querySelectorAll('.la-weight-card input'))
				.map((input) => input.id)
				.filter((name) => name.startsWith('la-weight-')),
			words(WEIGHTS[id]).map((weight) => `la-weight-${weight}`),
			id
		);
	});
	const icons = Array.from(p.all('.la-section-icon path'));
	const sections = p.all('#la-side-score [data-section-icon]').length;
	assert.equal(icons.length, groups.length + sections, 'one icon a section');
	const drawings = icons.map((path) => path.getAttribute('d'));
	for (const d of drawings) assert.match(d, /^M\d/);
	assert.equal(new Set(drawings).size, drawings.length, 'each its own drawing');
	assert.equal(icons[0].parentNode.namespaceURI, dom.SVG_NS);
	assert.equal(icons[0].namespaceURI, dom.SVG_NS);
	assert.equal(icons[0].parentNode.getAttribute('viewBox'), '0 0 24 24');
	const mine = Array.from(p.all('.la-own .la-mine-button path'), (path) => path.getAttribute('d'));
	assert.equal(mine.length, 3);
	for (const d of mine) assert.match(d, /^M\d/);
	assert.equal(new Set(mine).size, 3);
	const options = (id) => Array.from(p.$(id).options, (option) => option.value);
	const E = read('LAYOUT_ANALYSIS');
	assert.deepEqual(options('la-heat-metric'), [
		'presses',
		'score',
		...E.KEY_COST_METRICS,
		...E.KEY_GAINS,
		...E.KEY_INFO_METRICS
	]);
	assert.deepEqual(options('la-matrix-by'), ['count', 'points']);
	assert.deepEqual(options('la-heats-count'), ['2', '4', '6', '9', '12']);
	assert.deepEqual(
		[0, 1, 2].map((i) => p.$(`la-blend-weight-${i}`).value),
		['50', '50', '0']
	);
	assert.equal(p.one('.la-letter-group h3').textContent, '#', 'a name starting with a digit');
	assert.equal(p.one('.la-letter-group').getAttribute('aria-labelledby'), 'la-letter-other');
	assert.deepEqual(
		p.api.tabMetrics(),
		Object.fromEntries(Object.entries(TABS).map(([tab, ids]) => [tab, words(ids)]))
	);
}

/** The leaders of the overview and the cells of the ranking. */
async function ranking(p, show) {
	await show('overview');
	assert.deepEqual(texts(p, '.la-leaders dt'), [
		say('layout_analysis.chart.title'),
		...words(LEADERS).map(metric)
	]);
	assert.equal(p.one('#la-chart .la-chart-value').classList.contains('la-cell-mark'), true);

	await show('table');
	const cells = Array.from(p.one('#la-table tbody tr').children);
	assert.deepEqual(
		cells.slice(0, 3).map((cell) => cell.className),
		['la-rank', 'la-name-col', 'la-cell-mark']
	);
	assert.equal(p.all('#la-table thead th')[1].classList.contains('la-name-col'), true);
}

/** The rows of the face to face, each measure once. */
async function duel(p, show) {
	await show('duel');
	const fingers = words(FINGERS).map((id) =>
		say('layout_analysis.frame.diff_finger', { finger: say(`layout_analysis.finger.${id}`) })
	);
	const seen = new Set();
	const rest = Object.values(TABS)
		.flatMap(words)
		.filter((id) => !words(LEADERS).includes(id) && !seen.has(id) && seen.add(id));
	assert.deepEqual(Array.from(p.all('#view_duel tbody th'), plain), [
		say('layout_analysis.table.score'),
		...words(LEADERS).map(metric),
		...fingers,
		...rest.map(metric)
	]);
}

/** The classes of pairs and trigrams and the stacked parts. */
async function classes(p, show) {
	await show('chains');
	const rows = (id) => Array.from(p.all(`#${id} th`), plain);
	assert.deepEqual(rows('la-bigram-classes'), words(BIGRAMS).map(metric));
	assert.deepEqual(rows('la-trigram-classes'), [
		metric('roll3_in'),
		metric('roll3_out'),
		metric('alternation'),
		metric('redirect'),
		say('layout_analysis.classes.roll_mixed'),
		say('layout_analysis.classes.same_finger')
	]);

	await show('trigrams');
	assert.deepEqual(texts(p, '#la-trigram-mix .la-legend li'), [
		metric('roll3_in'),
		metric('roll3_out'),
		metric('alternation'),
		metric('redirect'),
		say('layout_analysis.classes.roll_mixed'),
		say('layout_analysis.classes.same_finger')
	]);
	await show('rows');
	assert.deepEqual(texts(p, '#la-row-mix .la-legend li'), [
		metric('number_row'),
		metric('top_row'),
		metric('home_row'),
		metric('bottom_row')
	]);
}

/** The Pareto drawings, its quantiles and the sample of the trace. */
async function paretoAndTrace(p, show) {
	await show('pareto');
	const boxes = Array.from(p.all('.la-pareto-svg'), (svg) => svg.getAttribute('viewBox'));
	assert.equal(boxes.length, 2);
	for (const box of boxes) assert.match(box, /^0 0 \d+ \d+$/);
	assert.deepEqual(texts(p, '#la-pareto-quantiles tbody th'), [
		'P0',
		'P10',
		'P25',
		'P50',
		'P75',
		'P90',
		'P100'
	]);

	await show('trace');
	assert.equal(p.$('la-trace-text').value, say('layout_analysis.trace.sample'));
}

/** The colour scale of the heat maps. */
async function heatScale(p, show) {
	// The space bar takes the most presses and is left out of the colour scale.
	await show('heatmaps');
	const shares = (card) =>
		Array.from(card.querySelectorAll('[aria-description]'), (key) =>
			key.getAttribute('aria-description').match(/^(.+?) · [^:]+: ([\d.]+)%/)
		).map((found) => [found[1], Number(found[2])]);
	const cards = Array.from(p.all('.la-heat-card'), shares);
	const space = Math.max(
		...cards
			.flat()
			.filter(([key]) => key === '␣')
			.map(([, v]) => v)
	);
	const scales = cards.map((card) =>
		Math.max(...card.filter(([key]) => key !== '␣').map(([, v]) => v))
	);
	const legend = Number(p.text('la-heats-legend').match(/≥\s*([\d.]+)/)[1]);
	assert.equal(legend, Math.max(...scales));
	assert.ok(space > legend, `${space} > ${legend}`);
}

/** Each view's figures. */
async function views(p) {
	const framed = {};
	const show = async (view) => {
		await p.openView(view);
		framed[view] = !p.$('la-frame').hidden;
	};

	await ranking(p, show);
	await duel(p, show);
	await classes(p, show);
	await paretoAndTrace(p, show);
	await heatScale(p, show);
	await show('analysers');
	assert.deepEqual(framed, {
		overview: false,
		table: false,
		duel: true,
		chains: true,
		trigrams: true,
		rows: true,
		pareto: true,
		trace: true,
		heatmaps: false,
		analysers: false
	});

	// The page's search finds a figure by its heading, its term or its row.
	await p.choose('measure_search', metric('pinky_load').split(' ')[0]);
	assert.ok(p.all('.page-search ul button').length > 0);
}

/** What is written on the filter bar, in the link and to the frame around. */
async function barAndLink() {
	const E = read('LAYOUT_ANALYSIS');
	const library = E.libraryLayouts().find((layout) => layout.origin === 'library').id;
	const own = someLayouts(3)[2];
	const ids = ['qwerty', own, library, 'mine_1'];
	const long = 'An extraordinarily long corpus title, with words';
	const posted = [];
	const p = await mount({
		saved: {
			corpus: 'custom',
			selected: ids.concat(
				E.libraryLayouts()
					.slice(20, 26)
					.map((l) => l.id)
			),
			imported: [ownLayout('mine_1', 'Mine alone')]
		},
		mountOptions: { reportHeight: true },
		before: (page) => {
			window.parent = {
				postMessage: (message, origin) => posted.push({ message, origin })
			};
			Object.defineProperty(page.document.documentElement, 'scrollHeight', { value: 321 });
		}
	});
	p.observers.find(({ observer }) => observer.targets.has(p.document.body)).observer.callback([]);
	window.parent = window;
	assert.match(posted[0].message.type, /-layout-analysis:height$/);
	assert.deepEqual([posted[0].message.height, posted[0].origin], [321, '*']);
	const summary = p.text('la-layouts-summary');
	const names = Array.from(p.all('#la-layout-list input:checked'), (box) =>
		clean(box.closest('label'))
	);
	assert.equal(names.length, 10);
	assert.match(summary, /^10 layouts compared — /);
	assert.match(summary, / and 2 more$/);

	p.location.protocol = 'file:';
	await p.press('la-share');
	while (p.clipboard.length === 0) await new Promise((resolve) => setTimeout(resolve, 5));
	const link = new URL(p.clipboard.at(-1));
	assert.match(`${link.origin}${link.pathname}`, /^https:\/\/[a-z]+\.fr\/lab\/comparer$/);
	const linked = link.searchParams.get('layouts').split(',');
	for (const id of ['qwerty', own, library]) assert.ok(linked.includes(id), id);
	assert.equal(linked.includes('mine_1'), false, 'the visitor’s own layout stays on the device');

	for (const [title, short] of [
		[long, 'An extraordinarily long…'],
		['Abcdefghij klmnopqrst uvw, xyzabc', 'Abcdefghij klmnopqrst uvw…'],
		['Exactly twenty-eight letters', 'Exactly twenty-eight letters']
	]) {
		await p.fire(p.document, 'studio-ngrams', { detail: corpusOf('x', 'abc abc').tables });
		await p.comparer.setCorpus({ ...corpusOf('t', 'abc abc'), title, default: true });
		await p.settle();
		await p.choose('la-keyboard', 'iso');
		assert.equal(p.text('la-now-text'), short);
		assert.equal(p.$('la-now-text').title, title);
		p.comparer.setCorpus({ id: 't', tables: corpusOf('t', 'abc').tables });
		await p.settle();
	}
	const mine = Array.from(p.$('la-corpus').options).find((o) => o.value === 'my_typing');
	assert.equal(mine.textContent, say('layout_analysis.corpus.my_typing'), 'the app’s event');
}

/** The site's page mounts the Comparer into its own element by itself. */
async function standalone() {
	const p = await mount({
		saved: { corpus: 'custom', selected: [] },
		before: (page) => {
			page.root.id = 'layout-analysis';
			let api;
			Object.defineProperty(window, 'LAYOUT_ANALYSIS_COMPARER', {
				configurable: true,
				set: (next) => (api = next),
				// The helper's own mount would be a second one.
				get: () => (api ? { ...api, mount: () => null } : api)
			});
		}
	});
	assert.equal(p.root.classList.contains('layout-analysis'), true);
	assert.ok(p.$('la-results'));
	Object.defineProperty(window, 'LAYOUT_ANALYSIS_COMPARER', {
		configurable: true,
		writable: true,
		value: undefined
	});
}

async function main() {
	await mount({ saved: { corpus: 'custom', selected: [] } });
	const p = await mount({
		saved: {
			selected: [...someLayouts(3), 'qwerty', 'mine_1'],
			imported: [ownLayout('mine_1', '1 board')]
		},
		host: { corpora: [corpusOf('sample', SAMPLE.repeat(2))] }
	});
	await settings(p);
	await views(p);
	await barAndLink();
	await standalone();
	console.log('[OK] the figures the Comparer lists');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
