// tools/test/mutation/tools/build/import-kalamine-layouts.test.js

/**
 * ==============================================================================
 * MODULE: Kalamine Layout Import Behaviour Tests
 * DESCRIPTION:
 * The pinned tables against the committed library, the git and Kalamine calls,
 * the entry made from a Kalamine JSON, the merge into the library and the
 * command, with fake child processes and an in-memory file system.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import loader from './lib/tool-loader.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { loadTool, memoryFs } = loader;
const TOOL = 'import-kalamine-layouts.cjs';
const LIBRARY = repoPaths.abs('analyzer', 'catalog', 'common', 'layout_library.json');
const COMMITTED = JSON.parse(fs.readFileSync(LIBRARY, 'utf8'));
const FOLDER = path.resolve('/checkouts');
const EXPOSE = [
	'REPOSITORIES',
	'DUPLICATES',
	'gitShow',
	'kalamineBuild',
	'checkKalamine',
	'readSource',
	'sortedRules',
	'sourcePath',
	'merge'
];
const TEMPORARY = `${path.join(os.tmpdir(), 'kalamine-')}test`;
const hash = (text) => crypto.createHash('sha256').update(text).digest('hex');
const git = (repository) => path.join(FOLDER, repository, '.git');

/** The files a full set of checkouts holds, with the small library given. */
const disk = (library) => ({
	...Object.fromEntries(
		[
			'ergol',
			'erglace_cmoinard',
			'erglace_lysquid',
			'erglace_ng',
			'ergaie',
			'colemak_french_touch',
			'x_keyboard'
		].map((name) => [git(name), ''])
	),
	[path.join(repoPaths.REPO_ROOT, '.git')]: '',
	...(library ? { [LIBRARY]: JSON.stringify(library) } : {})
});

/**
 * The tool with fake processes: git shows `show(commit:path)`, and kalamine
 * writes what `build(source text)` gives.
 * @param {object} options - loadTool's options, with files, show, build, stubs.
 * @returns {object} loadTool's result, with memory and calls.
 */
function load({ files = disk(), show, build, stubs, ...options } = {}) {
	const memory = memoryFs(files);
	const calls = [];
	const tool = loadTool(TOOL, {
		expose: EXPOSE,
		...options,
		stubs: {
			'node:fs': memory,
			'node:child_process': {
				execFileSync(command, args, settings) {
					calls.push([command, args, settings]);
					if (command === 'git') return Buffer.from(show(args[3]));
					memory.writeFileSync(args[3], build(memory.readFileSync(args[1], 'utf8')));
					return null;
				}
			},
			...stubs
		}
	});
	return { ...tool, memory, calls };
}

// ===================================
// ======= 1/ The pinned files =======
// ===================================

test('every layout is a committed entry, at its file', () => {
	const { exports, internals } = load();
	const byId = new Map(COMMITTED.layouts.map((entry) => [entry.id, entry]));
	assert.equal(exports.LAYOUTS.length, 34);
	for (const spec of exports.LAYOUTS) {
		const entry = byId.get(spec.id);
		assert.deepEqual(
			[spec.name, spec.version, spec.language || 'fr', internals.sourcePath(spec)],
			[entry.name, entry.version, entry.language, entry.source_path],
			spec.id
		);
		assert.equal(internals.REPOSITORIES[spec.repository].source, entry.source, spec.id);
		assert.match(spec.sha256, /^[0-9a-f]{64}$/, spec.id);
		assert.match(spec.commit, /^[0-9a-f]{40}$/, spec.id);
	}
	assert.equal(new Set(exports.LAYOUTS.map((spec) => spec.sha256)).size, 34);
});

test('every duplicate is a committed entry left out', () => {
	const { DUPLICATES, REPOSITORIES, sourcePath } = load().internals;
	assert.equal(DUPLICATES.length, 8);
	for (const spec of DUPLICATES) {
		const source = REPOSITORIES[spec.repository].source;
		const at = sourcePath(spec);
		assert.deepEqual(
			{ source, source_path: at, reason: spec.reason, same_as: spec.same_as },
			COMMITTED.not_imported.find((one) => one.source === source && one.source_path === at)
		);
		assert.match(spec.commit, /^[0-9a-f]{40}$/);
	}
});

test('every source is the committed one, less the licence fields the library adds', () => {
	const { SOURCES } = load().exports;
	assert.equal(Object.keys(SOURCES).length, 8);
	for (const [id, source] of Object.entries(SOURCES)) {
		const { licence_id: _id, reencoded: _reencoded, ...rest } = COMMITTED.sources[id];
		assert.deepEqual(source, rest, id);
	}
});

test('each repository is cloned from the site its source names', () => {
	const { internals, exports } = load();
	assert.deepEqual(
		Object.entries(internals.REPOSITORIES).map(([key, { url }]) => [key, url]),
		[
			['ergol', 'https://github.com/Nuclear-Squid/ergol.git'],
			['erglace_cmoinard', 'https://github.com/cmoinard/Erglace.git'],
			['erglace_lysquid', 'https://github.com/Lysquid/Erglace.git'],
			['erglace_ng', 'https://github.com/cyxae/erglace-ng.git'],
			['ergaie', 'https://github.com/MacDamien/Ergaie.git'],
			['colemak_french_touch', 'https://codeberg.org/cedricr/colemak-french-touch.git'],
			['x_keyboard', 'https://github.com/OneDeadKey/x-keyboard.git'],
			['ergopti', null]
		]
	);
	for (const { url, source } of Object.values(internals.REPOSITORIES))
		if (url) assert.ok(exports.SOURCES[source].url.startsWith(url.slice(0, -4)), source);
});

test('a path names its commit unless it is the source’s own', () => {
	const { sourcePath } = load().internals;
	const at = (commit) => sourcePath({ repository: 'ergol', commit, path: 'a/b.json' });
	assert.equal(at('03c6c7c8b3aaaa'), 'a/b.json');
	assert.equal(at('0123456789abcdef'), '0123456789:a/b.json');
	assert.equal(at('ffff03c6c7c8b3'), 'ffff03c6c7:a/b.json');
});

// ==========================
// ======= 2/ Reading =======
// ==========================

test('git shows a file of the clone at its commit', () => {
	const { internals, calls } = load({ show: (at) => `bytes of ${at}` });
	const bytes = internals.gitShow(FOLDER, 'ergaie', 'c0', 'a/b.json');
	assert.equal(bytes.toString(), 'bytes of c0:a/b.json');
	internals.gitShow(FOLDER, 'ergopti', 'c1', 'x');
	const settings = { maxBuffer: 67108864 };
	assert.deepEqual(calls, [
		['git', ['-C', path.join(FOLDER, 'ergaie'), 'show', 'c0:a/b.json'], settings],
		['git', ['-C', path.resolve(repoPaths.REPO_ROOT), 'show', 'c1:x'], settings]
	]);
});

test('a missing clone is named with its URL', () => {
	const { internals, calls } = load({ files: { [path.join(FOLDER, 'ergaie', 'x')]: '' } });
	assert.throws(() => internals.gitShow(FOLDER, 'ergaie', 'c0', 'x'), {
		message: `${path.join(FOLDER, 'ergaie')}: no clone of https://github.com/MacDamien/Ergaie.git`
	});
	assert.deepEqual(calls, []);
});

test('a TOML is built in a temporary folder, removed even after a failure', () => {
	const build = (text) => JSON.stringify({ built: text });
	const { internals, calls, memory } = load({ build, env: { KALAMINE: '' } });
	assert.deepEqual(internals.kalamineBuild(Buffer.from('toml'), 'a.toml'), { built: 'toml' });
	const out = path.join(TEMPORARY, 'layout.json');
	const args = ['build', path.join(TEMPORARY, 'a.toml'), '--out', out];
	assert.deepEqual(calls, [['kalamine', args, { stdio: ['ignore', 'ignore', 'inherit'] }]]);
	const removed = [TEMPORARY, { recursive: true, force: true }];
	assert.deepEqual(memory.removed, [removed]);

	const broken = load({ build: () => '{', env: { KALAMINE: '/opt/kalamine' } });
	assert.throws(() => broken.internals.kalamineBuild(Buffer.from(''), 'b.toml'), SyntaxError);
	assert.equal(broken.calls[0][0], '/opt/kalamine');
	assert.deepEqual(broken.memory.removed, [removed]);
});

test('this Kalamine must build the Ergo-L JSON, field by field', () => {
	const committed = { keymap: { KeyA: ['a'] }, deadkeys: { x: 1 }, altgr: ['b'], version: '1' };
	const check = (built) => {
		const run = load({
			show: (at) => (at.endsWith('.json') ? JSON.stringify(committed) : 'toml'),
			build: () => JSON.stringify({ ...committed, version: '2', ...built })
		});
		run.internals.checkKalamine(FOLDER);
		return run;
	};
	const { calls } = check({});
	const commit = '03c6c7c8b329d53dcf9c8a5b40a82f75e80b64c1';
	const ergol = path.join(FOLDER, 'ergol');
	assert.deepEqual(
		calls.map(([, args]) => args),
		[
			['-C', ergol, 'show', `${commit}:keymaps/fr.contrib/erglace_jf.toml`],
			[
				'build',
				path.join(TEMPORARY, 'erglace_jf.toml'),
				'--out',
				path.join(TEMPORARY, 'layout.json')
			],
			['-C', ergol, 'show', `${commit}:keymaps/fr.contrib/erglace_jf.json`]
		]
	);
	for (const field of ['keymap', 'deadkeys', 'altgr'])
		assert.throws(() => check({ [field]: { other: 1 } }), {
			message:
				"kalamine build keymaps/fr.contrib/erglace_jf.toml differs from the Ergo-L repository's " +
				`keymaps/fr.contrib/erglace_jf.json (${field}): use Kalamine 0.40`
		});
});

test('a source is read only at its SHA-256, a TOML through Kalamine', () => {
	const run = load({ show: () => '{"a":"é"}', build: (text) => JSON.stringify({ built: text }) });
	const spec = { id: 'x', repository: 'ergol', commit: 'c', path: 'd/x.json' };
	const pinned = { ...spec, sha256: hash('{"a":"é"}') };
	assert.deepEqual(run.internals.readSource(FOLDER, pinned), { a: 'é' });
	assert.equal(run.calls.length, 1);
	assert.deepEqual(run.internals.readSource(FOLDER, { ...pinned, path: 'd/x.toml' }), {
		built: '{"a":"é"}'
	});
	assert.equal(run.calls[2][1][1], path.join(TEMPORARY, 'x.toml'));
	assert.throws(() => run.internals.readSource(FOLDER, { ...spec, sha256: 'other' }), {
		message: `x: d/x.json has the SHA-256 ${pinned.sha256}, not other`
	});
});

// ==========================
// ======= 3/ Entries =======
// ==========================

const SPEC = {
	id: 'one',
	name: 'One',
	version: '1.2',
	language: 'fr',
	source: 's',
	source_path: 'p'
};

/**
 * The entry of a layout as the Studio's reader would give it.
 * @param {object} rows - code → cells.
 * @param {object} [dead] - state → typed → output.
 * @param {object} [more] - unmapped, composed (state → typed → output) and codes.
 * @returns {{entry: object, asked: Array}} The entry and the composed states.
 */
function entryOf(rows, dead = {}, { unmapped = [], composed = {}, codes = ['KeyA', 'KeyB'] } = {}) {
	const asked = [];
	const json = { keymap: {} };
	const F = {
		fromKalamineJson(given) {
			assert.equal(given, json);
			return { layout: { rows, dead }, unmapped };
		},
		composeAccent(layout, state, accent) {
			asked.push([layout, state, accent]);
			return composed[state] || {};
		}
	};
	return { entry: load().exports.entryFrom(json, SPEC, F, codes), asked };
}

const BASE = {
	id: 'one',
	name: 'One',
	language: 'fr',
	source: 's',
	source_path: 'p',
	fingering: 'standard',
	version: '1.2'
};

test('an entry keeps four levels of each measured key', () => {
	const { entry, asked } = entryOf({ KeyA: ['a', 'A', null, 'á', 'x', 'y'], KeyZ: [null, null] });
	assert.deepEqual(entry, { ...BASE, rows: { KeyA: ['a', 'A', null, 'á'] } });
	assert.deepEqual(asked, []);
});

test('a character off the measured keys, or unplaced, is refused', () => {
	assert.throws(() => entryOf({ KeyA: ['a'], KeyZ: [null, 'z'] }), {
		message: 'one: KeyZ is not a measured key'
	});
	const rules = { what: 'dead_key_rules', detail: 'd' };
	const lost = { what: 'key', detail: 'k' };
	assert.throws(() => entryOf({ KeyA: ['a'] }, {}, { unmapped: [rules, lost] }), {
		message: 'one: unmapped [{"what":"key","detail":"k"}]'
	});
	assert.ok(entryOf({ KeyA: ['a'] }, {}, { unmapped: [rules] }).entry);
});

test('a dead key keeps the rules composition does not give', () => {
	const rows = { KeyA: ['a', { dead: 'acute' }], KeyB: [{ dead: 'grave' }] };
	const { entry, asked } = entryOf(
		rows,
		{
			acute: { a: 'á', e: 'E!', z: 'ź' },
			grave: { a: 'à' },
			unused: { a: 'x' }
		},
		{ composed: { acute: { a: 'á', e: 'é' }, grave: { a: 'à' } } }
	);
	assert.deepEqual(entry, { ...BASE, rows, dead_rules: { acute: { e: 'E!', z: 'ź' } } });
	assert.deepEqual(asked, [
		[{ rows, dead: {} }, 'acute', 'acute'],
		[{ rows, dead: {} }, 'grave', 'grave']
	]);
});

test('an entry whose rules all compose has no dead_rules', () => {
	const rows = { KeyA: [{ dead: 'acute' }] };
	const { entry } = entryOf(rows, { acute: { a: 'á' } }, { composed: { acute: { a: 'á' } } });
	assert.deepEqual(Object.hasOwn(entry, 'dead_rules'), false);
	assert.deepEqual(entryOf(rows).entry, { ...BASE, rows }, 'a dead key without a table');
});

test('the states a rule enters are kept whole, however deep, and never composed', () => {
	const rows = { KeyA: [{ dead: 'one' }] };
	const dead = {
		one: { a: { dead: 'two' }, b: '1' },
		two: { a: { dead: 'three' }, b: '2' },
		three: { a: { dead: 'one' }, b: '3' },
		four: { b: '4' }
	};
	const { entry, asked } = entryOf(rows, dead, {
		composed: { two: { b: '2' }, three: { b: '3' } }
	});
	const { four: _four, ...reached } = dead;
	assert.deepEqual(entry.dead_rules, reached);
	assert.deepEqual(
		asked.map(([, state]) => state),
		['one']
	);
});

test('a rule entering a state without rules is dropped', () => {
	const { entry } = entryOf({ KeyA: [{ dead: 'one' }] }, { one: { a: { dead: 'none' }, b: '1' } });
	assert.deepEqual(entry.dead_rules, { one: { b: '1' } });
	const entering = { dead: 'one' };
	const same = entryOf(
		{ KeyA: [entering] },
		{ one: { a: entering } },
		{ composed: { one: { a: entering } } }
	);
	assert.deepEqual(
		same.entry.dead_rules,
		{ one: { a: { dead: 'one' } } },
		'an entry never composes'
	);
});

test('a dead key typed in a state is kept when a cell holds it', () => {
	const { entry } = entryOf(
		{ KeyA: [{ dead: 'one' }] },
		{ one: { 'dead:one': 'x', 'dead:gone': 'y', gone: 'z', 'my dead:gone': 'w' } }
	);
	assert.deepEqual(entry.dead_rules, { one: { 'dead:one': 'x', gone: 'z', 'my dead:gone': 'w' } });
});

test('the rules are sorted by state then typed key', () => {
	const { sortedRules } = load().internals;
	assert.equal(
		JSON.stringify(sortedRules({ b: { z: '1', a: '2', m: '3' }, c: { x: '4' }, a: { y: '5' } })),
		'{"a":{"y":"5"},"b":{"a":"2","m":"3","z":"1"},"c":{"x":"4"}}'
	);
	const { entry } = entryOf({ KeyA: [{ dead: 'one' }] }, { one: { b: '1', a: '2' } });
	assert.equal(JSON.stringify(entry.dead_rules), '{"one":{"a":"2","b":"1"}}');
});

// ==============================
// ======= 4/ The library =======
// ==============================

test('the merge replaces its entries in place, drops the gone and appends the new', () => {
	const { internals, exports } = load();
	const library = {
		schema_version: 1,
		sources: { other: { name: 'O' }, ergol_repo: { name: 'stale' } },
		layouts: [
			{ id: 'gone', source: 'ergol_repo' },
			{ id: 'mine', source: 'ergol_repo', old: true },
			{ id: 'new', source: 'other' }
		],
		not_imported: [
			{ source: 'ergol_repo', source_path: 'theirs' },
			{ source: 'other', source_path: 'mine' },
			{ source: 'ergol_repo', source_path: 'mine', old: true }
		]
	};
	const merged = internals.merge(
		library,
		[
			{ id: 'new', source: 'x_keyboard' },
			{ id: 'mine', source: 'ergol_repo' }
		],
		[
			{ source: 'ergol_repo', source_path: 'added' },
			{ source: 'ergol_repo', source_path: 'mine' }
		]
	);
	assert.deepEqual(merged, {
		schema_version: 1,
		sources: { other: { name: 'O' }, ...exports.SOURCES },
		layouts: [
			{ id: 'mine', source: 'ergol_repo' },
			{ id: 'new', source: 'other' },
			{ id: 'new', source: 'x_keyboard' }
		],
		not_imported: [
			{ source: 'ergol_repo', source_path: 'theirs' },
			{ source: 'other', source_path: 'mine' },
			{ source: 'ergol_repo', source_path: 'mine' },
			{ source: 'ergol_repo', source_path: 'added' }
		]
	});
});

const SMALL = {
	sources: {},
	layouts: [{ id: 'theirs', source: 'other' }],
	not_imported: []
};

/**
 * A whole run on fake sources: each file's text is its « commit:path », which
 * the fake hash turns into the pin, and its one key types that path.
 * @param {object} [options] - load's options, with the library, and `built`, the
 *   fields this Kalamine builds differently.
 * @returns {object} load's result.
 */
function whole({ library = SMALL, built, ...options } = {}) {
	const pins = new Map(
		load().exports.LAYOUTS.map((spec) => [`${spec.commit}:${spec.path}`, spec.sha256])
	);
	const text = (at) => JSON.stringify({ at, keymap: 1 });
	return load({
		files: disk(library),
		show: text,
		build: (source) => JSON.stringify({ ...JSON.parse(source), ...built }),
		...options,
		stubs: {
			'node:crypto': {
				createHash: () => ({
					update: (bytes) => ({ digest: () => pins.get(JSON.parse(bytes.toString()).at) })
				})
			},
			'./import-kla-layouts.cjs': {
				loadReaders: () => ({
					E: { typingCodes: () => ['KeyA'], boardExtraCodes: () => ['IntlRo'] },
					F: {
						fromKalamineJson: ({ at }) => ({
							layout: { rows: { KeyA: [at], IntlRo: ['/'] }, dead: {} },
							unmapped: []
						})
					}
				})
			}
		}
	});
}

test('an import reads every file into the library', () => {
	const run = whole();
	const library = run.exports.importInto(FOLDER);
	assert.deepEqual(library.layouts[0], SMALL.layouts[0]);
	const committed = new Map(COMMITTED.layouts.map((entry) => [entry.id, entry]));
	assert.deepEqual(
		library.layouts.slice(1),
		run.exports.LAYOUTS.map((spec) => {
			const { id, name, language, source, source_path, version } = committed.get(spec.id);
			const rows = { KeyA: [`${spec.commit}:${spec.path}`], IntlRo: ['/'] };
			const fingering = 'standard';
			return { id, name, language, source, source_path, fingering, rows, version };
		})
	);
	assert.equal(library.not_imported.length, 8);
	for (const entry of library.not_imported)
		assert.deepEqual(
			entry,
			COMMITTED.not_imported.find(
				(one) => one.source === entry.source && one.source_path === entry.source_path
			)
		);
	assert.deepEqual(run.memory.written.includes(LIBRARY), false);
});

test('Kalamine is checked when a layout is a TOML, and only then', () => {
	const other = whole({ built: { keymap: 2 } });
	assert.throws(() => other.exports.importInto(FOLDER), /\(keymap\): use Kalamine 0\.40$/);
	const { LAYOUTS } = other.exports;
	const json = LAYOUTS.filter((spec) => spec.path.endsWith('.json'));
	LAYOUTS.splice(0, LAYOUTS.length, ...json);
	const before = other.calls.length;
	assert.equal(other.exports.importInto(FOLDER).layouts.length, json.length + 1);
	assert.deepEqual(
		other.calls.slice(before).map(([command]) => command),
		json.map(() => 'git')
	);
});

test('the command writes the library, then --check accepts it and refuses another', () => {
	const run = whole({ argv: [FOLDER], main: true });
	const text = run.memory.store.get(LIBRARY);
	assert.equal(text, `${JSON.stringify(JSON.parse(text), null, '\t')}\n`);
	assert.equal(JSON.parse(text).layouts.length, 35);
	assert.deepEqual(run.out, ['import-kalamine-layouts — 34 layouts written']);

	const current = JSON.parse(text);
	const checked = whole({ library: current, argv: ['--check', FOLDER], main: true });
	assert.deepEqual(checked.out, ['import-kalamine-layouts --check — 34 layouts match their files']);
	assert.equal(checked.memory.written.includes(LIBRARY), false);

	current.layouts[1].name = 'Another';
	assert.throws(() => whole({ library: current, argv: [FOLDER, '--check'], main: true }), {
		message: 'layout_library.json differs from the Kalamine sources: run the import'
	});
});

test('nothing runs on require, and the command needs an existing folder', () => {
	const idle = whole({ argv: [FOLDER] });
	assert.deepEqual([idle.out, idle.calls, idle.memory.written], [[], [], []]);
	const usage = {
		message: 'usage: node tools/build/import-kalamine-layouts.cjs <folder of checkouts> [--check]'
	};
	assert.throws(() => whole({ argv: ['--check'], main: true }), usage);
	assert.throws(() => whole({ argv: [path.resolve('/missing')], main: true }), usage);
});
