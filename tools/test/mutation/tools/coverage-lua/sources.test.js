// tools/test/mutation/tools/coverage-lua/sources.test.js

/**
 * ==============================================================================
 * MODULE: Lua Coverage Sources Tests
 * DESCRIPTION:
 * Checks which files coverage/lua measures and under which name, how a file is judged
 * from the copies the drivers run, and how the kept files name their paths.
 *
 * ROOT CAUSE ENCODED:
 * Shared Lua is edited in one place and run from a copy: a copy judged alone would
 * show as untested code that the other driver runs, and a lost one as no code at all.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { REPO, fakeFs, load, tool } from '../lib/load-source.js';

const require = createRequire(import.meta.url);
const names = require('../../../../coverage/lua/file-names.cjs');
const LINUX = repoPaths.rel('ergoptia.linux');
const MACOS = repoPaths.rel('ergoptia.macos');
const COMMON = repoPaths.rel('ergoptia.shared');
const PACKAGE = `${repoPaths.rel('packages')}/invented/a.lua`;
const BOTH = ['macos', 'linux'];

/** Loads the list of sources on an invented tree. */
function sources({ tracked = [], mounts = [], spawnSync } = {}) {
	return load(tool('coverage', 'lua', 'sources.cjs'), {
		fakes: {
			fs,
			child_process: { spawnSync },
			'../../build/build-module-mounts.cjs': { mountFiles: () => mounts },
			'../../lib/drivers/driver-files.cjs': {
				trackedUnder: ([prefix]) => tracked.filter((file) => file.startsWith(prefix))
			}
		}
	}).exports;
}

test('names each file once, by the one people edit, with every place it runs from', () => {
	const { measuredSources } = sources({
		tracked: [
			`${MACOS}/own.lua`,
			`${MACOS}/mounted/a.lua`,
			`${LINUX}/mounted/a.lua`,
			`${LINUX}/tests/unit/test_x.lua`,
			`${LINUX}/vendor/v.lua`,
			`${LINUX}/data.json`,
			`${COMMON}/shared.lua`
		],
		mounts: [
			{ mount: `${MACOS}/mounted/a.lua`, source: PACKAGE },
			{ mount: `${LINUX}/mounted/a.lua`, source: PACKAGE }
		]
	});
	const found = measuredSources();
	const files = found.map(({ file }) => file);
	assert.deepEqual(files, [...files].sort());
	assert.deepEqual(Object.fromEntries(found.map(({ file, copies }) => [file, copies])), {
		[`${MACOS}/own.lua`]: [{ path: `${MACOS}/own.lua`, drivers: ['macos'] }],
		[`${COMMON}/shared.lua`]: [{ path: `${COMMON}/shared.lua`, drivers: BOTH }],
		[PACKAGE]: [
			{ path: `${MACOS}/mounted/a.lua`, drivers: ['macos'] },
			{ path: `${LINUX}/mounted/a.lua`, drivers: ['linux'] },
			{ path: PACKAGE, drivers: BOTH }
		]
	});
});

test('lists nothing for no file, without starting an interpreter', () => {
	assert.equal(sources().codeOf('macos', []).size, 0);
});

test('fails when an interpreter is absent or refuses a file', () => {
	const absent = sources({ spawnSync: () => ({ error: new Error('ENOENT') }) });
	assert.throws(() => absent.codeOf('macos', ['a.lua']), /luac could not start: ENOENT/);
	const refusing = sources({ spawnSync: () => ({ status: 1, stderr: 'a.lua:1: bad' }) });
	assert.throws(() => refusing.codeOf('linux', ['a.lua']), /luajit failed: a\.lua:1: bad/);
});

test('counts only the lines control reaches in a listing', () => {
	const rows = [
		['1', 'VARARGPREP', ''],
		['2', 'LFALSESKIP', ''],
		['3', 'LOADTRUE', ''],
		['4', 'JMP', '; to 6'],
		['5', 'LOADI', ''],
		['6', 'FORLOOP', '; to 8'],
		['7', 'RETURN0', ''],
		['8', 'TAILCALL', ''],
		['9', 'RETURN', '']
	].map(
		([line, name, note], index) => `\t${index + 1}\t[${line}]\t${name}\t0${note && `\t${note}`}`
	);
	const stdout = `\nmain <a.lua:0,0> (9 instructions)\n0+ params\n${rows.join('\n')}\n`;
	const { codeOf } = sources({ spawnSync: () => ({ status: 0, stdout }) });
	// Line 3 is skipped, 5 is jumped over, and 9 follows a call that never comes back.
	assert.deepEqual(codeOf('macos', ['a.lua']).get('a.lua'), [
		{ first: 0, last: 0, lines: new Set([2, 4, 6, 7, 8]) }
	]);
});

test('the kept ledger and reasons speak of Lua sources that exist', () => {
	const ledger = require('../../../../coverage/lua/ledger.cjs').readLedger();
	const reasons = require('../../../../coverage/lua/reasons.cjs').readReasons();
	assert.ok(Object.keys(ledger).length > 0 && Object.keys(reasons).length > 0);
	const gone = [...Object.keys(ledger), ...Object.keys(reasons)].filter(
		(file) => !file.endsWith('.lua') || !fs.existsSync(path.join(REPO, file))
	);
	assert.deepEqual(gone, []);
});

test('joins what each driver ran from its own copy', () => {
	const asked = {};
	const file = 'edited.lua';
	const code = [{ first: 0, last: 3, lines: new Set([1, 2, 3]) }];
	const { combine } = load(tool('coverage', 'lua', 'combine.cjs'), {
		fakes: {
			fs: fakeFs({ [path.join(REPO, file)]: 'a()\nb()\nc()\n' }),
			'./sources.cjs': {
				DRIVERS: BOTH,
				measuredSources: () => assert.fail('the given files are judged'),
				codeOf(driver, files) {
					asked[driver] = files;
					return new Map(files.map((name) => [name, code]));
				}
			}
		}
	}).exports;
	const copies = [
		{ path: 'mac.lua', drivers: ['macos'] },
		{ path: 'lin.lua', drivers: ['linux'] }
	];
	const ran = (name, lines) =>
		new Map([[name, { lines: new Set(lines), functions: new Set([0]) }]]);
	const judged = combine({ macos: ran('mac.lua', [1]), linux: ran('lin.lua', [3]) }, [
		{ file, copies }
	]);
	assert.deepEqual(asked, { macos: ['mac.lua'], linux: ['lin.lua'] });
	assert.deepEqual(judged, {
		[file]: { lines: 3, functions: 1, unrunLines: [2], unrunFunctions: [] }
	});
	const never = combine({ macos: new Map(), linux: new Map() }, [{ file, copies }]);
	assert.deepEqual(never[file].unrunLines, [1, 2, 3]);
});

test('keeps paths by the name of their folder, in order, and reads them back', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'lua-names-'));
	try {
		const kept = path.join(folder, 'kept.json');
		const files = { [PACKAGE]: 2, [`${LINUX}/a.lua`]: 1, [`${COMMON}/b.lua`]: 3 };
		names.writeByFile(kept, files);
		assert.deepEqual(names.readByFile(kept), files);
		assert.deepEqual(Object.keys(JSON.parse(fs.readFileSync(kept, 'utf8')).files), [
			'{ergoptia.linux}/a.lua',
			'{ergoptia.shared}/b.lua',
			'{packages}/invented/a.lua'
		]);
		assert.throws(() => names.writeByFile(kept, { 'elsewhere/a.lua': 1 }), /in no folder/);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
