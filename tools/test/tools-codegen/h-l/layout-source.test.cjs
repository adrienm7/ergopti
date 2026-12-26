// tools/test/tools-codegen/h-l/layout-source.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source CLI Tests
 * DESCRIPTION:
 * Runs a copy of {tools}/layout-source.cjs against a recording source model and
 * exporters: which files each command writes and prints, what it hands to the
 * model, and that it never replaces an existing destination.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { makeTree, REPO } = require('../helpers/script-tree-site.cjs');

const SCRIPT = `${repoPath('{tools}')}/layout-source.cjs`;

// ===========================================
// ===========================================
// ======= 1/ Recording Model And Tree =======
// ===========================================
// ===========================================

// Documents are JSON here: `read` is the only parser the CLI may use.
const MODEL = `'use strict';
const source = {
	importKeylayout: (text, id, convention) => ({ how: 'preserved', text, id, convention }),
	importStructured: (text, id, convention) => ({ how: 'structured', text, id, convention }),
	write: (document) => 'W:' + JSON.stringify(document),
	read: (text) => JSON.parse(text.replace(/^\\uFEFF/, '')),
	compileEmulation: (document, { platform }) => ({
		platform,
		not_emulated: (document.not_emulated || {})[platform] || []
	}),
	compileKeylayout: (document) => ({ names: { internal: 'Int' }, text: 'XML ' + document.id }),
	targetKeylayout: (document, platform) => ({ text: 'target ' + platform }),
	hostTarget: (document) => ({ host: document.id }),
	exportKeylayout: (document) => 'KEYLAYOUT ' + document.id,
	exportMacos: (document, format, icons) => {
		if ((document.refuse || []).includes('macos')) throw new Error('no macos');
		return {
			files: [
				{ path: 'a/text.keylayout', text: 'é ' + (format === undefined ? 'default' : format) },
				...(document.duplicate ? [{ path: 'export.json', text: 'clash' }] : []),
				{ path: 'wide.strings', text: 'é', encoding: 'utf16le' },
				{ path: 'icon.icns', bytes: [0, 255, 10], encoding: 'binary' }
			],
			report: {
				target: 'macos',
				status: 'exact',
				icons: Object.fromEntries(Object.entries(icons).map(([k, v]) => [k, [...v]]))
			}
		};
	}
};
exports.loadLayoutSource = () => source;
`;

const exporter = (target, fn) => `'use strict';
exports.${fn} = (document) => {
	if ((document.refuse || []).includes('${target}')) throw new Error('no ${target}');
	return {
		files: new Map([
			['sub/${target}.file', '${target} ' + document.id],
			['export.json', JSON.stringify({ target: '${target}', status: 'exact' })]
		]),
		report: { target: '${target}', id: document.id }
	};
};
`;

const STUBS = {
	[`${repoPath('{tools.lib}')}/layouts/layout-source.cjs`]: MODEL,
	[`${repoPath('{tools.lib}')}/layouts/layout-source-xkb.cjs`]: exporter('linux', 'exportXkb'),
	[`${repoPath('{tools.lib}')}/layouts/layout-source-klc.cjs`]: exporter('windows', 'exportKlc'),
	[`${repoPath('{tools.lib}')}/layouts/layout-source-report.cjs`]: `'use strict';
exports.targetReport = (document, icons) => ({ reportOf: document.id, icons: Object.keys(icons) });
`
};

const DOC = { id: 'lay', format: 'ergopti-layout', version: 3, layout: { id: 'lay-id' } };

/** A tree holding the CLI, its recording libraries and one source document. */
function setup(t, document = DOC) {
	const repo = makeTree(t, [SCRIPT], { ...STUBS, 'work/source.toml': document });
	const input = repo.at('work/source.toml');
	const out = (name) => repo.at(`work/${name}`);
	const json = (rel) => JSON.parse(repo.read(rel));
	return { repo, input, out, json };
}

/** Runs a command that must fail and returns its message. */
function failure(repo, args) {
	const result = repo.run(SCRIPT, args);
	assert.equal(result.status, 1, `${args[0]} must fail`);
	assert.match(result.stderr, /^layout-source: /);
	return result.stderr.slice('layout-source: '.length).trim();
}

// ==========================
// ==========================
// ======= 2/ Imports =======
// ==========================
// ==========================

test('import and import-structured write the written source of their reading', async (t) => {
	for (const [command, how] of [
		['import', 'preserved'],
		['import-structured', 'structured']
	])
		await t.test(command, (st) => {
			const { repo, out } = setup(st);
			// The byte-order mark of the original must reach the importer.
			repo.write('work/in.keylayout', '﻿<é/>');
			const args = [command, 'myid', 'ansi', repo.at('work/in.keylayout'), out('o.toml')];
			repo.ok(SCRIPT, args);
			assert.equal(
				repo.read('work/o.toml'),
				`W:${JSON.stringify({ how, text: '﻿<é/>', id: 'myid', convention: 'ansi' })}`
			);
			repo.write('work/o.toml', 'mine');
			assert.match(failure(repo, args), /EEXIST/);
			assert.equal(repo.read('work/o.toml'), 'mine');
		});
});

test('an input that is not UTF-8 is refused and nothing is written', (t) => {
	const { repo, out } = setup(t);
	fs.writeFileSync(repo.at('work/bad.keylayout'), Buffer.from([0x61, 0xff, 0xfe]));
	failure(repo, ['import', 'x', 'iso', repo.at('work/bad.keylayout'), out('o.toml')]);
	assert.equal(repo.exists('work/o.toml'), false);
});

// ==========================
// ==========================
// ======= 3/ Exports =======
// ==========================
// ==========================

test('export-macos publishes each file in its encoding, with the report', (t) => {
	const { repo, input, out, json } = setup(t, {
		...DOC,
		exports: { macos: { icon: 'i.png', ansi_icon: 'a.png' } }
	});
	fs.writeFileSync(repo.at('work/i.png'), Buffer.from([1, 2]));
	fs.writeFileSync(repo.at('work/a.png'), Buffer.from([3]));
	const result = repo.ok(SCRIPT, ['export-macos', input, out('mac'), 'iso']);
	assert.equal(repo.read('work/mac/a/text.keylayout'), 'é iso');
	assert.deepEqual([...fs.readFileSync(repo.at('work/mac/wide.strings'))], [0xe9, 0]);
	assert.deepEqual([...fs.readFileSync(repo.at('work/mac/icon.icns'))], [0, 255, 10]);
	const report = {
		target: 'macos',
		status: 'exact',
		icons: { 'i.png': [1, 2], 'a.png': [3] }
	};
	assert.deepEqual(json('work/mac/export.json'), report);
	assert.equal(result.stdout, `${JSON.stringify(report, null, 2)}\n`);
});

test('two artifacts of one name are refused instead of replacing each other', (t) => {
	const { repo, input, out } = setup(t, { ...DOC, duplicate: true });
	assert.match(failure(repo, ['export-macos', input, out('mac')]), /EEXIST/);
	assert.equal(repo.read('work/mac/export.json'), 'clash');
});

test('export-macos without a format and without icons', (t) => {
	const { repo, input, out, json } = setup(t, {
		...DOC,
		exports: { macos: { icon: 7 } }
	});
	repo.ok(SCRIPT, ['export-macos', input, out('mac')]);
	assert.equal(repo.read('work/mac/a/text.keylayout'), 'é default');
	assert.deepEqual(json('work/mac/export.json').icons, {});
});

test('a named icon that does not exist stops the export', (t) => {
	const { repo, input, out } = setup(t, { ...DOC, exports: { macos: { icon: 'none.png' } } });
	assert.match(failure(repo, ['export-macos', input, out('mac')]), /none\.png/);
	assert.equal(repo.exists('work/mac'), false);
});

test('an existing output directory is never written into', async (t) => {
	for (const command of ['export-macos', 'export-xkb', 'export-klc', 'export-all'])
		await t.test(command, (st) => {
			const { repo, input, out } = setup(st);
			repo.write('work/there/keep', 'mine');
			assert.match(failure(repo, [command, input, out('there')]), /EEXIST/);
			assert.deepEqual(fs.readdirSync(repo.at('work/there')), ['keep']);
		});
});

test('export-xkb and export-klc publish their own exporter and print its report', async (t) => {
	for (const [command, target] of [
		['export-xkb', 'linux'],
		['export-klc', 'windows']
	])
		await t.test(command, (st) => {
			const { repo, input, out } = setup(st);
			const result = repo.ok(SCRIPT, [command, input, out('dir')]);
			assert.equal(repo.read(`work/dir/sub/${target}.file`), `${target} lay`);
			assert.deepEqual(JSON.parse(result.stdout), { target, id: 'lay' });
		});
});

test('export-all writes every target and one report naming each', (t) => {
	const { repo, input, out, json } = setup(t);
	const result = repo.ok(SCRIPT, ['export-all', input, out('all')]);
	assert.deepEqual(fs.readdirSync(repo.at('work/all')).sort(), [
		'emulation',
		'linux',
		'macos',
		'report.json',
		'web',
		'windows'
	]);
	const reports = json('work/all/report.json');
	assert.deepEqual(
		reports.map((r) => [r.target, r.status]),
		[
			['macos', 'exact'],
			['linux', 'exact'],
			['windows', 'exact'],
			['emulation', 'emulated'],
			['web', 'emulated']
		]
	);
	assert.equal(result.stdout, repo.read('work/all/report.json'));
	assert.equal(repo.read('work/all/macos/a/text.keylayout'), 'é default');
	assert.equal(repo.read('work/all/web/Int.keylayout'), 'XML lay');
	assert.deepEqual(json('work/all/web/emulation.json'), { platform: 'macos', not_emulated: [] });
	assert.deepEqual(reports[4], {
		target: 'web',
		status: 'emulated',
		artifact: 'web_emulation',
		keylayout: 'Int.keylayout',
		not_emulated: []
	});
	assert.deepEqual(reports[3], {
		target: 'emulation',
		status: 'emulated',
		artifact: 'emulation_table',
		not_emulated: { macos: [], linux: [], windows: [] }
	});
	for (const platform of ['macos', 'linux', 'windows'])
		assert.deepEqual(json(`work/all/emulation/emulation.${platform}.json`), {
			platform,
			not_emulated: []
		});
});

test('an emulation gap on any platform marks it partial', async (t) => {
	for (const platform of ['macos', 'linux', 'windows'])
		await t.test(platform, (st) => {
			const { repo, input, out, json } = setup(st, {
				...DOC,
				not_emulated: { [platform]: ['dead key'] }
			});
			repo.ok(SCRIPT, ['export-all', input, out('all')]);
			const [, , , emulation, web] = json('work/all/report.json');
			assert.equal(emulation.status, 'partial');
			assert.deepEqual(emulation.not_emulated[platform], ['dead key']);
			// The web performs the macOS table only.
			assert.equal(web.status, platform === 'macos' ? 'partial' : 'emulated');
		});
});

test('a refused target publishes no folder and the others still publish', (t) => {
	const { repo, input, out, json } = setup(t, { ...DOC, refuse: ['macos', 'windows'] });
	repo.ok(SCRIPT, ['export-all', input, out('all')]);
	assert.deepEqual(fs.readdirSync(repo.at('work/all')).sort(), [
		'emulation',
		'linux',
		'report.json',
		'web'
	]);
	const reports = json('work/all/report.json');
	assert.deepEqual(reports[0], { target: 'macos', status: 'unavailable', reason: 'no macos' });
	assert.deepEqual(reports[2], { target: 'windows', status: 'unavailable', reason: 'no windows' });
});

test('export-emulation writes the three platform tables into one new file', (t) => {
	const { repo, input, out, json } = setup(t);
	const args = ['export-emulation', input, out('e.json')];
	repo.ok(SCRIPT, args);
	assert.deepEqual(json('work/e.json'), {
		macos: { platform: 'macos', not_emulated: [] },
		linux: { platform: 'linux', not_emulated: [] },
		windows: { platform: 'windows', not_emulated: [] }
	});
	assert.match(failure(repo, args), /EEXIST/);
});

test('export-keylayout writes the XML into a new file', (t) => {
	const { repo, input, out } = setup(t);
	const args = ['export-keylayout', input, out('k.keylayout')];
	repo.ok(SCRIPT, args);
	assert.equal(repo.read('work/k.keylayout'), 'KEYLAYOUT lay');
	assert.match(failure(repo, args), /EEXIST/);
});

// ==================================
// ==================================
// ======= 4/ Install Payload =======
// ==================================
// ==================================

test('install-payload sends the source, keylayout and emulation of the platform', async (t) => {
	for (const [platform, imported, hasTarget] of [
		['macos', false, false],
		['linux', false, true],
		['linux', true, false]
	])
		await t.test(`${platform} imported=${imported}`, (st) => {
			const document = imported ? { ...DOC, imported_keylayout: 'x' } : DOC;
			const { repo, input, out } = setup(st, document);
			const args = ['install-payload', input, platform, out('p.json')];
			repo.ok(SCRIPT, args);
			const text = repo.read('work/p.json');
			assert.equal(text.endsWith('\n'), true);
			assert.deepEqual(JSON.parse(text), {
				source: `W:${JSON.stringify(document)}`,
				keylayout: `target ${platform}`,
				emulation: JSON.stringify({ platform, not_emulated: [] }),
				...(hasTarget ? { target: JSON.stringify({ host: 'lay' }) } : {})
			});
			assert.match(failure(repo, args), /EEXIST/);
		});
});

test('install-payload refuses any other platform', (t) => {
	const { repo, input, out } = setup(t);
	assert.equal(
		failure(repo, ['install-payload', input, 'windows', out('p.json')]),
		'install-payload: the platform is macos or linux'
	);
	assert.equal(repo.exists('work/p.json'), false);
});

// =======================================
// =======================================
// ======= 5/ Validation And Usage =======
// =======================================
// =======================================

test('validate names the format, version and layout; report names the targets', (t) => {
	const { repo, input } = setup(t, { ...DOC, exports: { macos: { icon: 'i.png' } } });
	repo.write('work/i.png', 'x');
	assert.deepEqual(JSON.parse(repo.ok(SCRIPT, ['validate', input]).stdout), {
		valid: true,
		format: 'ergopti-layout',
		version: 3,
		id: 'lay-id'
	});
	assert.deepEqual(JSON.parse(repo.ok(SCRIPT, ['report', input]).stdout), {
		reportOf: 'lay',
		icons: ['i.png']
	});
});

test('an unknown command or a wrong argument count prints the usage and writes nothing', async (t) => {
	const cases = [
		[],
		['nope'],
		['import', 'a', 'iso', 'IN'],
		['import', 'a', 'iso', 'IN', 'OUT', 'extra'],
		['import-structured', 'a', 'iso', 'IN'],
		['import-structured', 'a', 'iso', 'IN', 'OUT', 'x'],
		['export-macos', 'IN'],
		['export-macos', 'IN', 'OUT', 'iso', 'x'],
		['export-all', 'IN'],
		['export-all', 'IN', 'OUT', 'x'],
		['export-emulation', 'IN'],
		['export-emulation', 'IN', 'OUT', 'x'],
		['install-payload', 'IN', 'macos'],
		['install-payload', 'IN', 'macos', 'OUT', 'x'],
		['export-keylayout', 'IN'],
		['export-keylayout', 'IN', 'OUT', 'x'],
		['validate'],
		['validate', 'IN', 'x'],
		['report'],
		['report', 'IN', 'x'],
		['export-xkb', 'IN'],
		['export-xkb', 'IN', 'OUT', 'x'],
		['export-klc', 'IN'],
		['export-klc', 'IN', 'OUT', 'x']
	];
	for (const args of cases)
		await t.test(args.join(' ') || '(none)', (st) => {
			const { repo, input, out } = setup(st);
			const real = args.map((a) => (a === 'IN' ? input : a === 'OUT' ? out('out') : a));
			assert.match(failure(repo, real), /^Usage: layout-source\.cjs import <id> <iso\|ansi>/);
			assert.equal(repo.exists('work/out'), false);
		});
});

test('requiring the CLI runs nothing and exposes main', (t) => {
	const { repo, input, out } = setup(t);
	const { main } = require(repo.at(SCRIPT));
	assert.throws(() => main(['nope']), /^Error: Usage:/);
	main(['export-keylayout', input, out('k')]);
	assert.equal(repo.read('work/k'), 'KEYLAYOUT lay');
});

test('the recording model stands for methods the real model has', () => {
	const real = require(
		path.join(REPO, `${repoPath('{tools.lib}')}/layouts/layout-source.cjs`)
	).loadLayoutSource();
	for (const name of [
		'importKeylayout',
		'importStructured',
		'write',
		'read',
		'compileEmulation',
		'compileKeylayout',
		'targetKeylayout',
		'hostTarget',
		'exportKeylayout',
		'exportMacos'
	])
		assert.equal(typeof real[name], 'function', name);
});
