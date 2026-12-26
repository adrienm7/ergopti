// tools/test/mutation/tools/build/import-kalamine-library.test.js

/**
 * ==============================================================================
 * MODULE: Kalamine Layout Library Tests
 * DESCRIPTION:
 * The merge into the layout library, a whole import on fake sources and the
 * command with its --check.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import { LIBRARY, COMMITTED, FOLDER, disk, load } from './lib/kalamine-world.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

// ==============================
// ======= 1/ The library =======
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
		message: `usage: node ${repoPaths.rel('tools.build', 'imports/import-kalamine-layouts.cjs')} <folder of checkouts> [--check]`
	};
	assert.throws(() => whole({ argv: ['--check'], main: true }), usage);
	assert.throws(() => whole({ argv: [path.resolve('/missing')], main: true }), usage);
});
