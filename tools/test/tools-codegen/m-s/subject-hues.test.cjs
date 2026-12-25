// tools/test/tools-codegen/m-s/subject-hues.test.cjs

/**
 * ==============================================================================
 * MODULE: Subject Hues Derivation
 * DESCRIPTION:
 * Runs codegen-subject-hues.cjs on a small fixture palette and fixture window
 * greys, in a throwaway tree, and states what it derives, what contrast each
 * colour holds, which tables it refuses and the stylesheet it writes.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const toml = require('smol-toml');
const { contrast, oklchToHex } = require('../../../lib/colors/oklch.cjs');
const { makeTree } = require('../helpers/script-tree-catalogue.cjs');

// ==========================================
// ==========================================
// ======= 1/ Fixture =======================
// ==========================================
// ==========================================

const SCRIPT = `${repoPath('{tools.codegen}')}/site/codegen-subject-hues.cjs`;
const UI = `${repoPath('{ergoptia.shared}')}/core/ui/data`;
const TARGET = `${repoPath('{lab.ui}')}/_generated/subject_hues.css`;

/** Window greys reduced to the four roles the hues are measured against. */
function scaleSource(overrides = {}) {
	const roles = {
		page: [0.973, 0.235],
		card: [1.0, 0.29],
		inset: [0.979, 0.262],
		text: [0.24, 0.96],
		...overrides
	};
	return toml.stringify({
		base: { accent_hue: 0, accent_chroma: 0, neutral_hue: 0, neutral_chroma: 0 },
		status: { ok_hue: 0, fail_hue: 0, chroma: 0 },
		role: Object.entries(roles).map(([name, [light, dark]]) => ({
			name,
			family: 'neutral',
			light: [light, 0],
			dark: [dark, 0]
		})),
		categories: { hue: {}, steps: {}, share: {} },
		fixed: {}
	});
}

const look = (hue, chroma, light, dark, ink) => ({ hue, chroma, light, dark, ink });

/** Three hues covering the four inks. */
function table() {
	return {
		hue: {
			a: look(262, 1.1, [0.4, 0.15], [0.37, 0.11], ['light', 'light']),
			b: look(92, 0.9, [0.87, 0.18], [0.86, 0.175], ['dark', 'plain']),
			c: look(45, 1.1, [0.555, 0.17], [0.53, 0.155], ['large', 'large'])
		},
		tabs: { first: { one: 'a', two: 'b', three: 'c' }, second: { one: 'a' } }
	};
}

/** A tree whose generator reads the fixtures; returns it and its module. */
function load(t, { hues = table(), greys } = {}) {
	const repo = makeTree(t, {
		copy: [SCRIPT, `${repoPath('{tools.codegen}')}/app/codegen-web-theme-scale.cjs`],
		files: {
			[`${UI}/subject_hues.toml`]: toml.stringify(hues),
			[`${UI}/web_theme_scale.toml`]: scaleSource(greys),
			[`${repoPath('{lab.ui}')}/_generated/.keep`]: ''
		}
	});
	return { repo, subjects: require(repo.path(SCRIPT)) };
}

const PROPERTIES = [
	'block',
	'block-ink',
	'block-muted',
	'block-mark',
	'block-line',
	'block-edge',
	'tint',
	'accent',
	'mark',
	'second',
	'heat-0',
	'heat-1',
	'heat-2',
	'heat-3',
	'heat-4',
	'heat-5'
];

const GOLDEN = {
	light: [
		'#144097 #ffffff #dbe0e8 #cfe1ff #5e7fba #7895cc #cfe0ff #003aaa #4783f9 #7091ce #e9f1fe #d7e5ff #c5daff #b1cdff #9dc0ff #86b1ff',
		'#fecf00 #0f0d08 #413e38 #4b3d12 #9a884d #837240 #eadfbe #554300 #a48400 #a29055 #f4f0e4 #ede4ca #e6d9b0 #decb93 #d5be76 #cbaf54',
		'#bb4c00 #ffffff #ffffff #ffffff #e9a07f #ffbea0 #ffd5c3 #772e00 #e45e00 #c68060 #fcece5 #ffdccd #ffccb6 #ffba9b #fea77f #fa9262'
	],
	dark: [
		'#1d3c79 #ffffff #d0d4dd #bdd5ff #5777b2 #6f8dc2 #2a3d60 #bad3ff #659bff #5777b2 #2f343f #2c3950 #293d61 #254072 #214284 #1b4495',
		'#facc08 #0f0d08 #0f0d08 #0f0d08 #98854b #81703e #473c19 #f5ce47 #bc9900 #88763b #37342b #3f3823 #483c18 #504003 #564400 #5b4800',
		'#af4700 #ffffff #ffffff #ffffff #df9675 #f5b395 #59311e #ffc2a6 #fd7327 #aa6646 #3d312c #4c3125 #5a311d #682f11 #752d00 #7b3000'
	]
};

// ==========================================
// ==========================================
// ======= 2/ Derivation ====================
// ==========================================
// ==========================================

test('the table is read from the fixture TOML', (t) => {
	const { subjects } = load(t);
	assert.equal(subjects.readSource().tabs.second.one, 'a');
	assert.equal(subjects.readSource().hue.c.hue, 45);
});

test('each hue receives exactly these colours in each appearance', (t) => {
	const { subjects } = load(t);
	const { colours, failures } = subjects.buildSubjects(table());
	assert.deepEqual(failures, []);
	for (const appearance of ['light', 'dark']) {
		assert.deepEqual(Object.keys(colours[appearance]), ['a', 'b', 'c']);
		for (const [i, name] of ['a', 'b', 'c'].entries()) {
			assert.deepEqual(Object.keys(colours[appearance][name]), PROPERTIES);
			assert.deepEqual(
				Object.values(colours[appearance][name]).join(' '),
				GOLDEN[appearance][i],
				`${appearance} ${name}`
			);
		}
	}
});

test('the block is the declared lightness and chroma of its hue', (t) => {
	const { subjects } = load(t);
	const { colours } = subjects.buildSubjects(table());
	assert.equal(colours.light.a.block, oklchToHex(0.4, 0.15, 262));
	assert.equal(colours.dark.c.block, oklchToHex(0.53, 0.155, 45));
});

test('solved colours meet their contrast and stay close to their grounds', (t) => {
	const { subjects } = load(t);
	const { colours } = subjects.buildSubjects(table());
	const grey = (l) => oklchToHex(l, 0, 0);
	const grounds = { light: [0.973, 1.0, 0.979], dark: [0.235, 0.29, 0.262] };
	const worst = (fore, backs) => Math.min(...backs.map((back) => contrast(fore, back)));
	// Each ratio with its rounding margin, and at most a rounding step above it.
	const near = (ratio, target, what) =>
		assert.ok(ratio >= target + 0.15 && ratio < target + 0.45, `${what}: ${ratio}`);
	for (const appearance of ['light', 'dark']) {
		const card = grey(grounds[appearance][1]);
		for (const [name, own] of Object.entries(colours[appearance])) {
			const where = `${appearance} ${name}`;
			const all = [...grounds[appearance].map(grey), own.tint];
			near(worst(own.accent, all), 7, `${where} accent`);
			near(worst(own.mark, [card]), appearance === 'light' ? 3.4 : 5, `${where} mark`);
			near(worst(own.second, [card]), 3, `${where} second`);
			near(worst(own['block-line'], [own.block]), 2.2, `${where} block-line`);
			near(worst(own['block-edge'], [own.block]), 3, `${where} block-edge`);
		}
	}
});

test('white or near-black text follows the declared ink', (t) => {
	const { subjects } = load(t);
	const { colours } = subjects.buildSubjects(table());
	const black = oklchToHex(0.16, 0.01, 92);
	assert.equal(colours.light.a['block-ink'], '#ffffff');
	assert.equal(colours.light.b['block-ink'], black);
	// Solved inks differ from the main one; plain and large keep it everywhere.
	assert.notEqual(colours.light.a['block-muted'], '#ffffff');
	assert.notEqual(colours.light.b['block-muted'], black);
	for (const property of ['block-muted', 'block-mark']) {
		assert.equal(colours.dark.b[property], black);
		assert.equal(colours.light.c[property], '#ffffff');
		assert.ok(contrast(colours.light.a[property], colours.light.a.block) >= 7.15);
		assert.ok(contrast(colours.light.b[property], colours.light.b.block) >= 7.15);
	}
});

// ==========================================
// ==========================================
// ======= 3/ Refusals ======================
// ==========================================
// ==========================================

/** The result of the fixture table after one change. */
function planted(t, change, options) {
	const { subjects } = load(t, options);
	const source = table();
	change(source);
	return subjects.buildSubjects(source);
}

test('a ground no colour of the hue can stand on stops the derivation', (t) => {
	assert.throws(
		() => planted(t, () => {}, { greys: { card: [0.6, 0.29] } }),
		/no colour of hue 262 reaches 7\.15:1 on #[0-9a-f]{6}, #[0-9a-f]{6}, #[0-9a-f]{6}, #[0-9a-f]{6}$/
	);
});

test('a block too light for its white text is reported per property and floor', (t) => {
	const { failures } = planted(t, (s) => {
		s.hue.c.light = [0.66, 0.17];
		s.hue.c.ink = ['large', 'large'];
	});
	const own = failures.filter((line) => line.startsWith('c light block-'));
	assert.deepEqual(
		own.map((line) => line.replace(/: [\d.]+ </, ': <')),
		['block-ink', 'block-muted', 'block-mark'].map((name) => `c light ${name}: < 4.5`)
	);
	assert.match(own[0], /: \d\.\d\d < 4\.5$/);
});

test('a text ink on its block is held to 7:1', (t) => {
	const { failures } = planted(t, (s) => (s.hue.b.dark = [0.5, 0.1]));
	assert.ok(
		failures.some((line) => /^b dark block-ink: \d\.\d\d < 7$/.test(line)),
		failures
	);
});

test('body text too faint on the tint and the heat steps is reported', (t) => {
	const { failures } = planted(t, () => {}, { greys: { text: [0.45, 0.96] } });
	const lines = failures.filter((line) => line.startsWith('a light text on tint'));
	assert.deepEqual(
		lines.map((line) => line.split(':')[0]),
		[0, 1, 2, 3, 4, 5, 6].map((i) => `a light text on tint ${i}`)
	);
});

test('an unknown ink is refused by name', (t) => {
	assert.throws(
		() => planted(t, (s) => (s.hue.a.ink = ['bold', 'light'])),
		/subject_hues\.toml: a has unknown ink "bold"/
	);
});

test('a tab naming no declared hue is refused', (t) => {
	assert.throws(
		() => planted(t, (s) => (s.tabs.second.one = 'z')),
		/subject_hues\.toml: second names no hue "z"/
	);
});

test('a hue used twice in a window is a failure, neighbours or not', (t) => {
	const { failures } = planted(t, (s) => (s.tabs.first.three = 'a'));
	assert.deepEqual(failures, ['first uses a hue twice']);
});

test('two neighbour tabs too close in colour are reported for each appearance', (t) => {
	const { failures } = planted(t, (s) => {
		s.hue.twin = { ...s.hue.a };
		s.tabs.first = { one: 'b', two: 'a', three: 'twin' };
	});
	assert.equal(failures.length, 2);
	assert.match(failures[0], /^first light: a and twin are 0\.0 apart \(typical\)$/);
	assert.match(failures[1], /^first dark: a and twin are 0\.0 apart \(typical\)$/);
});

test('the same close hues in tabs that are not neighbours pass', (t) => {
	const { failures } = planted(t, (s) => {
		s.hue.twin = { ...s.hue.a };
		s.tabs.first = { one: 'a', two: 'b', three: 'twin' };
	});
	assert.deepEqual(failures, []);
});

// ==========================================
// ==========================================
// ======= 4/ Stylesheet and command ========
// ==========================================
// ==========================================

test('the stylesheet carries light, system dark and chosen dark rules', (t) => {
	const { subjects } = load(t);
	const css = subjects.render({
		light: { blue: { block: '#000001', tint: '#000002' }, b: { block: '#000003' } },
		dark: { blue: { block: '#000004' }, b: { block: '#000005' } }
	});
	assert.equal(
		css,
		[
			'/* _shared/ui/_generated/subject_hues.css */',
			'',
			`/* Generated by ${repoPath('{tools.codegen}')}/site/codegen-subject-hues.cjs from`,
			'   _shared/core/ui/data/subject_hues.toml; do not edit. */',
			'',
			'.subject-blue {',
			'\t--subject-block: #000001;',
			'\t--subject-tint: #000002;',
			'}',
			'',
			'.subject-b {',
			'\t--subject-block: #000003;',
			'}',
			'',
			'@media (prefers-color-scheme: dark) {',
			"\t:root:not([data-theme='light']) .subject-blue {",
			'\t\t--subject-block: #000004;',
			'\t}',
			'',
			"\t:root:not([data-theme='light']) .subject-b {",
			'\t\t--subject-block: #000005;',
			'\t}',
			'}',
			'',
			":root[data-theme='dark'] .subject-blue,",
			":root[data-a11y-contrast='high'] .subject-blue {",
			'\t--subject-block: #000004;',
			'}',
			'',
			":root[data-theme='dark'] .subject-b,",
			":root[data-a11y-contrast='high'] .subject-b {",
			'\t--subject-block: #000005;',
			'}',
			''
		].join('\n')
	);
});

test('the command writes the stylesheet of the table', (t) => {
	const { repo, subjects } = load(t);
	const run = repo.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, `[codegen-subject-hues] wrote ${TARGET}\n`);
	assert.equal(repo.read(TARGET), subjects.render(subjects.buildSubjects(table()).colours));
});

test('the command writes nothing when a contract is missed', (t) => {
	const hues = table();
	hues.tabs.first.three = 'a';
	hues.tabs.second.two = 'a';
	const { repo } = load(t, { hues });
	const run = repo.run(SCRIPT);
	assert.equal(run.status, 1);
	assert.match(
		run.stderr,
		/the subject hues miss their contracts:\n {2}first uses a hue twice\n {2}second uses a hue twice\n/
	);
	assert.ok(!repo.exists(TARGET));
});
