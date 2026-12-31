// tools/test/tools-codegen/a-g/analysis-data-output.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Data Codegen, References and Output
 * DESCRIPTION:
 * The « i » references codegen-layout-analysis-data-js.cjs resolves, the data
 * file it writes, and the model checks its whole build runs before writing.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { load } = require('../helpers/memory-sandbox.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { shared } = require('../../../lib/paths.cjs');
const { SCANCODES_FILE } = require('../../../lib/layouts/scancodes-source.cjs');

const SCRIPT = 'layouts/codegen-layout-analysis-data-js.cjs';
const catalog = (name) => repoPaths.abs('analyzer', 'catalog', 'common', name);
const SOURCES = catalog('sources.json');
const ANALYSERS = catalog('analyser_models.json');
const REPOSITORY = shared('updater', 'data', 'defaults.json');
const IDENTIFIERS = shared('core', 'text', 'data', 'identifiers.json');
const DOC = path.join(repoPaths.REPO_ROOT, 'fixture-docs', 'a.md');

function codegen(options = {}) {
	return load(SCRIPT, {
		...options,
		expose: ['headingAnchor', 'buildInfoSources']
	}).internals;
}

const plain = (value) => JSON.parse(JSON.stringify(value));

// ================================
// ================================
// ======= 1/ References ==========
// ================================
// ================================

test('a heading anchor is lower case, without punctuation, spaces as hyphens', () => {
	const anchor = codegen().headingAnchor;
	assert.equal(anchor('  Thumb keys  '), 'thumb-keys');
	assert.equal(anchor('« Été » (v2.0) : a_b - c'), '-été--v20--a_b---c');
});

const engine = { METRICS: { sfb: {} } };
const sources = () => ({
	repository_branch: 'main',
	references: {
		doc: { title: 'Doc', path: 'fixture-docs/a.md', anchor: 'the-load' },
		bare: { title: 'Bare', path: 'fixture-docs/a.md' },
		web: { title: 'Web', url: 'https://x', checked: '2026-01-01' },
		unread: { title: 'Unread', url: 'https://y', checked: null }
	},
	items: {
		sfb: ['doc'],
		ideal_finger_load: ['web'],
		shortcut_letters: ['web'],
		weights: ['bare'],
		fingering: ['unread'],
		'analyser.genkey': ['web']
	}
});

function resolve(data, { repo = 'r', owner = 'o', host = 'h' } = {}) {
	return plain(
		codegen({
			files: {
				[SOURCES]: JSON.stringify(data),
				[ANALYSERS]: JSON.stringify({ analysers: { genkey: {} } }),
				[REPOSITORY]: JSON.stringify({ github: { owner, repo } }),
				[IDENTIFIERS]: JSON.stringify({ hosts: { github: host } }),
				[DOC]: '# Title\n\n## The load\n\ntext # not a heading\n'
			}
		}).buildInfoSources(engine)
	);
}

test('references keep their link in parts, and whether someone read them', () => {
	const data = sources();
	assert.deepEqual(resolve(data), {
		repository: { host: 'h', owner: 'o', repo: 'r', branch: 'main' },
		references: {
			doc: { title: 'Doc', path: 'fixture-docs/a.md', anchor: 'the-load', checked: true },
			bare: { title: 'Bare', path: 'fixture-docs/a.md', anchor: '', checked: true },
			web: { title: 'Web', url: 'https://x', checked: true },
			unread: { title: 'Unread', url: 'https://y', checked: false }
		},
		items: data.items
	});
});

test('every metric, value and analyser needs references, and nothing else may be listed', () => {
	for (const id of [
		'sfb',
		'ideal_finger_load',
		'shortcut_letters',
		'weights',
		'fingering',
		'analyser.genkey'
	]) {
		for (const value of [undefined, [], 'web']) {
			const data = sources();
			data.items[id] = value;
			assert.throws(
				() => resolve(data),
				(error) => error.message === `sources.json: no references for ${id}`
			);
		}
	}
	const data = sources();
	data.items.ghost = ['web'];
	assert.throws(() => resolve(data), /unknown item ghost/);
});

test('each unresolved reference is named', () => {
	const cases = [
		[(d) => (d.references.bare.path = 'fixture-docs/b.md'), /bare: no fixture-docs\/b\.md/],
		[(d) => (d.references.doc.anchor = 'not-a-heading'), /doc: no heading #not-a-heading/],
		[(d) => (d.references.web.url = 'http://x'), /web: needs an https url or a repository path/],
		[(d) => delete d.references.web.url, /web: needs an https url/],
		[(d) => d.items.sfb.push('lost'), /unknown reference lost/],
		[(d) => (d.references.idle = { url: 'https://z' }), /unused reference idle/],
		[(d) => delete d.repository_branch, /owner, name, host or branch is missing/]
	];
	for (const [breakIt, message] of cases) {
		const data = sources();
		breakIt(data);
		assert.throws(() => resolve(data), message);
	}
	for (const missing of [{ owner: '' }, { repo: '' }, { host: '' }])
		assert.throws(() => resolve(sources(), missing), /host or branch is missing/);
});

// ================================
// ================================
// ======= 2/ Whole Build =========
// ================================
// ================================

const MODEL = catalog('analysis_model.json');
const WEIGHTS = catalog('score_weights.json');

/** The repository's own catalogue, with the corpus counts (minutes of work) faked. */
function build(overrides = {}, main = false) {
	const counted = {
		tables: { chars: { a: 2 }, bigrams: {}, trigrams: {}, references: {} }
	};
	return load(SCRIPT, {
		main,
		files: overrides,
		modules: { '../../lib/host/derived-cache.cjs': { derived: () => counted } }
	});
}

const read = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

test('the build refuses every broken model setting before it returns any data', () => {
	const cases = [
		[(m) => (m.ideal_finger_load.lp = 40), /ideal_finger_load/],
		[(m) => (m.keyboard_formats = []), /keyboard_formats/],
		[(m) => (m.required_characters = 'a'), /required_characters/],
		[(m) => (m.similar_mark_gap = -1), /similar_mark_gap/],
		[(m) => (m.thumb_keys = []), /thumb_keys/],
		[(m) => m.board_only_keys.push(m.board_only_keys[0]), /board_only_keys: a code twice/],
		[(m, w) => (w.change_penalty.presets.free = 1), /presets\.free: must be 0/]
	];
	for (const [breakIt, message] of cases) {
		const model = read(MODEL);
		const weights = read(WEIGHTS);
		breakIt(model, weights);
		const api = build({
			[MODEL]: JSON.stringify(model),
			[WEIGHTS]: JSON.stringify(weights)
		}).exports;
		assert.throws(() => api.buildData(), message);
	}
});

/** Runs a generated data file as the page does. */
function evaluate(source) {
	const sandbox = {};
	vm.createContext(sandbox);
	vm.runInContext(source, sandbox);
	return plain(vm.runInContext('LAYOUT_ANALYSIS_DATA', sandbox));
}

test('the generator writes the data the page reads, then one file per corpus', () => {
	const run = build({}, true);
	const out = run.writes.get(run.exports.OUT_PATH);
	const data = evaluate(out);
	const model = read(MODEL);
	const weights = read(WEIGHTS);
	const library = read(catalog('layout_library.json'));
	const corpora = read(catalog('corpora.json')).corpora;

	assert.equal(data.schema_version, 1);
	assert.equal(Object.hasOwn(data.model, '_description'), false);
	assert.deepEqual(data.model.ideal_finger_load_hands, [
		['lp', 'lr', 'lm', 'li'],
		['rp', 'rr', 'rm', 'ri']
	]);
	assert.deepEqual(data.weights, weights.weights);
	assert.deepEqual(data.floors, weights.floors);
	assert.deepEqual(data.grades, weights.grades);
	assert.deepEqual(data.change_penalty, weights.change_penalty);
	assert.deepEqual(data.library_sources, library.sources);
	assert.deepEqual(data.licences, library.licences);
	for (const section of ['geometry', 'boards', 'scancodes', 'sources', 'analysers'])
		assert.ok(Object.keys(data[section]).length > 0, section);
	const keys = read(shared('layouts', 'data', 'keycodes', 'physical_keys.json')).keys;
	assert.equal(data.geometry.KeyA.iso.row, keys.KeyA.geometry.iso.row);
	assert.equal(data.scancodes['1e'], 'KeyA');
	assert.ok(Object.keys(model.keyboards).length > 0);
	assert.deepEqual(
		data.corpora.map((entry) => entry.id),
		corpora.map((entry) => entry.id)
	);
	for (const id of library.layouts.map((layout) => layout.id))
		assert.ok(
			data.layouts.some((layout) => layout.id === id),
			id
		);
	// The corpus tables are their own files, never inlined in the data.
	assert.equal(Object.hasOwn(data, 'corpusTables'), false);
	assert.equal(out.endsWith('};\n'), true);
	assert.equal(out.includes('\r'), false);

	const dir = path.dirname(run.exports.OUT_PATH);
	assert.deepEqual(
		[...run.writes.keys()].sort(),
		[
			run.exports.OUT_PATH,
			path.join(dir, SCANCODES_FILE),
			...corpora.map((entry) => path.join(dir, `corpus_${entry.id}.js`))
		].sort()
	);
	// A page that reads a layout file without the analysis takes the scan codes alone.
	const { codes } = vm.runInNewContext(
		`${run.writes.get(path.join(dir, SCANCODES_FILE))};({ codes: LAYOUT_SCANCODES })`
	);
	assert.deepEqual({ ...codes }, { ...data.scancodes });
	// Each file carries the licence of its own corpus.
	for (const { id } of corpora) {
		const file = run.writes.get(path.join(dir, `corpus_${id}.js`));
		const listed = data.corpora.find((entry) => entry.id === id);
		assert.ok(file.includes(`LAYOUT_ANALYSIS_CORPORA["${id}"]`), id);
		assert.ok(file.includes(`Attribution: ${listed.attribution}.`), id);
	}
});

test('each banner source is a path from the repository root', () => {
	const run = build({}, true);
	const banner = run.writes.get(run.exports.OUT_PATH).split('\n');
	const named = banner.filter((line) => line.startsWith('// Source: '));
	const paths = named
		.map((line) => line.slice('// Source: '.length))
		.filter((source) => !source.includes(' '));
	assert.ok(paths.length >= 10);
	for (const source of paths)
		assert.ok(fs.existsSync(path.join(repoPaths.REPO_ROOT, source)), source);
});

test('requiring the generator writes nothing', () => {
	assert.equal(build().writes.size, 0);
});
