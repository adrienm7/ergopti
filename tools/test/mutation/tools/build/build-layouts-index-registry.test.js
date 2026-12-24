// tools/test/mutation/tools/build/build-layouts-index-registry.test.js

/**
 * ==============================================================================
 * MODULE: Layout Registry Index Tests
 * DESCRIPTION:
 * The index built from a registry folder: every field of an entry, the
 * extension's files with their checksums, each problem that stops the build,
 * and the command that writes or checks index.json. The folders are temporary;
 * the shared defaults and the composer's layouts are the test's own.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { parse, stringify } from 'smol-toml';
import paths from '../../../../lib/paths.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { ExitSignal, loadBuildTool, plain, tableFs } from './lib/load-build-tool.cjs';

const MAX_BYTES = 1000;
// A name with a backslash: the command prints it as a path with slashes.
const INDEX_FILE = 'in\\dex.json';
const KEYLAYOUT =
	'<keyboard name="Demo layout"><layouts><modifierMap id="m"><keyMapSet id="s"><keyMap index="0">';

const sha256 = (content) => createHash('sha256').update(content).digest('hex');

/** The text of a valid meta.toml, with some keys replaced or (undefined) removed. */
function meta(changes = {}) {
	const table = {
		name: 'Demo',
		family: 'demo',
		version: '1.2.3',
		author: 'Someone',
		licence: 'MIT',
		homepage: 'https://example.org/',
		languages: ['fr', 'en'],
		variants: [],
		source_url: 'https://example.org/demo',
		platforms: ['windows', 'linux'],
		keycode_convention: 'iso',
		...changes
	};
	for (const key of Object.keys(table)) if (table[key] === undefined) delete table[key];
	return stringify(table);
}

/** The text of a valid manifest.toml, with some keys of [extension] replaced or removed. */
function manifest(id, changes = {}) {
	const extension = { id, name: 'Pack', version: '2.0.0', ...changes };
	for (const key of Object.keys(extension)) if (extension[key] === undefined) delete extension[key];
	return stringify({ extension });
}

/** The three files of a valid layout, with some replaced or (undefined) removed. */
function layout(id, files = {}) {
	return {
		'meta.toml': meta(),
		'manifest.toml': manifest(id),
		[`${id}.keylayout`]: KEYLAYOUT,
		...files
	};
}

/**
 * A temporary registry, removed after the test.
 * @param {object} t The test's context.
 * @param {Object<string, Object<string, string>>} layouts Id → file → content.
 * @returns {{root: string, load: function(string[]=): object, table: object}} The folder
 *   and the tool loaded on it, with the file system it gets.
 */
function registry(t, layouts) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'layouts-index-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const [id, files] of Object.entries(layouts)) {
		fs.mkdirSync(path.join(root, id));
		for (const [file, content] of Object.entries(files)) {
			if (content === undefined) continue;
			fs.mkdirSync(path.dirname(path.join(root, id, file)), { recursive: true });
			fs.writeFileSync(path.join(root, id, file), content);
		}
	}
	const defaults = {
		registry: {
			folder: path.relative(repoPaths.REPO_ROOT, root).split(path.sep).join('/'),
			index_file: INDEX_FILE,
			max_file_bytes: MAX_BYTES
		},
		composer: { id: 'composed' }
	};
	const reference = repoPaths.abs(
		'editor',
		'src',
		'common',
		'layout_composer',
		'reference_layouts.js'
	);
	const table = tableFs(
		{
			[paths.shared('layouts', 'data', 'defaults.json')]: JSON.stringify(defaults),
			// The file's name is part of what it declares: an error in it must name it.
			[reference]:
				'const LAYOUT_COMPOSER_REFERENCE = { reference_a: 1, ' +
				`[new Error().stack.includes(${JSON.stringify(reference)}) ? 'named' : 'unnamed']: 1 };`
		},
		root
	);
	return {
		root,
		table,
		load: (argv) => loadBuildTool('build-layouts-index.cjs', { fs: table, argv })
	};
}

/** Asserts the whole list of problems a registry has, « ROOT » standing for its folder. */
function refuses(t, layouts, problems, prepare = () => {}) {
	const { root, load } = registry(t, layouts);
	prepare(root);
	assert.throws(
		() => load().exports.buildIndex(root),
		(error) => {
			const message = error.message.replaceAll(root, 'ROOT');
			assert.equal(message, `Invalid layout registry:\n  ${problems.join('\n  ')}`);
			return true;
		}
	);
}

// ==========================
// ======= 1/ Entries =======
// ==========================

test('the registry folder and its index come from the shared defaults', (t) => {
	const { root, load, table } = registry(t, {});
	const tool = load();
	assert.equal(tool.exports.REGISTRY_DIR, root);
	assert.equal(tool.exports.INDEX_PATH, path.join(root, INDEX_FILE));
	assert.deepEqual([tool.logs, tool.errors, table.writes], [[], [], []], 'loading runs nothing');
});

test('an entry states the layout, its checksum and its extension', (t) => {
	const { root, load } = registry(t, { demo: layout('demo') });
	const { index, text } = load().exports.buildIndex(root);
	const file = (name, content) => ({
		path: name,
		file: `demo/${name}`,
		size: content.length,
		sha256: sha256(content)
	});
	const files = [file('demo.keylayout', KEYLAYOUT), file('manifest.toml', manifest('demo'))];
	const expected = {
		_comment:
			'Generated by tools/build/build-layouts-index.cjs from the <id>/meta.toml files of this folder. Do not edit: run npm run build:layouts-index.',
		schema_version: 1,
		layouts: [
			{
				id: 'demo',
				name: 'Demo',
				family: 'demo',
				keyboard_name: 'Demo layout',
				version: '1.2.3',
				file: 'demo/demo.keylayout',
				sha256: sha256(KEYLAYOUT),
				size: KEYLAYOUT.length,
				licence: 'MIT',
				homepage: 'https://example.org/',
				author: 'Someone',
				languages: ['fr', 'en'],
				variants: [],
				platforms: ['linux', 'windows'],
				keycode_convention: 'iso',
				source_url: 'https://example.org/demo',
				extension: {
					id: 'demo',
					name: 'Pack',
					version: '2.0.0',
					description: {},
					sha256: sha256(JSON.stringify(files)),
					files
				}
			}
		]
	};
	assert.equal(text, `${JSON.stringify(expected, null, '\t')}\n`);
	assert.deepEqual(index, expected, 'no field is stated as undefined');
});

test('optional facts are stated only when the record has them', (t) => {
	const hash = 'ab'.repeat(32);
	const { root, load } = registry(t, {
		demo: layout('demo', {
			'meta.toml': meta({
				geometry: 'ansi',
				source_sha256: hash,
				licence: 'CC-BY-NC-4.0',
				licence_file: 'LICENSE.txt',
				distribution: 'download',
				xkb: {
					keysym_overrides: [
						['a', 'b'],
						['c', 'd']
					],
					base_level_only: ['x', 'y']
				}
			}),
			'LICENSE.txt': 'terms'
		}),
		empty: layout('empty', { 'meta.toml': meta({ xkb: {} }) })
	});
	const [demo, empty] = plain(load().exports.buildIndex(root).index.layouts);
	assert.deepEqual(Object.keys(demo).slice(17), [
		'geometry',
		'source_sha256',
		'licence_file',
		'distribution',
		'xkb'
	]);
	assert.equal(demo.geometry, 'ansi');
	assert.equal(demo.source_sha256, hash);
	assert.equal(demo.licence_file, 'LICENSE.txt');
	assert.equal(demo.distribution, 'download');
	assert.deepEqual(demo.xkb, {
		keysym_overrides: [
			['a', 'b'],
			['c', 'd']
		],
		base_level_only: ['x', 'y']
	});
	assert.deepEqual(empty.xkb, {});
	assert.deepEqual(
		demo.extension.files.map((file) => [file.path, file.file]),
		[
			['LICENSE.txt', 'demo/LICENSE.txt'],
			['demo.keylayout', 'demo/demo.keylayout'],
			['manifest.toml', 'demo/manifest.toml']
		]
	);
});

test('entries are sorted by id and variants by name; files beside the folders are ignored', (t) => {
	const names = ['aa', 'bb', 'cc'];
	const { root, load } = registry(
		t,
		Object.fromEntries(
			names.map((id) => [
				id,
				layout(id, {
					'meta.toml': meta({ variants: names.filter((other) => other !== id).reverse() })
				})
			])
		)
	);
	fs.writeFileSync(path.join(root, 'README.md'), 'text');
	const { layouts } = load().exports.buildIndex(root).index;
	assert.deepEqual(
		layouts.map((entry) => [entry.id, ...entry.variants]),
		[
			['aa', 'bb', 'cc'],
			['bb', 'aa', 'cc'],
			['cc', 'aa', 'bb']
		]
	);
});

// ============================
// ======= 2/ Extension =======
// ============================

test('an extension lists its hotstrings and menus, sorted, with its descriptions', (t) => {
	const { root, load } = registry(t, {
		demo: layout('demo', {
			'manifest.toml': manifest('demo', {
				description: { en: 'Text', fr: 'Texte' },
				hotstring_bindings: {
					words: { category: 'cat', feature_section: 'hotstrings.sec', source: 'common' }
				}
			}),
			'hotstrings/words.toml': 'a',
			'hotstrings/a-b_2.toml': 'bb',
			'shortcuts/menu.lua': 'ccc',
			'shortcuts/menu.ahk': 'dddd'
		})
	});
	const [{ extension }] = load().exports.buildIndex(root).index.layouts;
	assert.deepEqual(plain(extension.description), { en: 'Text', fr: 'Texte' });
	assert.deepEqual(
		extension.files.map((file) => [file.path, file.file]),
		[
			'demo.keylayout',
			'hotstrings/a-b_2.toml',
			'hotstrings/words.toml',
			'manifest.toml',
			'shortcuts/menu.ahk',
			'shortcuts/menu.lua'
		].map((name) => [name, `demo/${name}`])
	);
	assert.deepEqual(
		extension.files.filter((file) => file.path.includes('/')).map((file) => file.size),
		[2, 1, 4, 3]
	);
	assert.equal(extension.files[4].sha256, sha256('dddd'));
});

test('a layout may take the extension of another, with its own keylayout and licence', (t) => {
	const own = KEYLAYOUT.replace('Demo layout', 'Another one');
	const { root, load } = registry(t, {
		demo: layout('demo', { 'hotstrings/words.toml': 'a', LICENSE: 'of demo' }),
		other: {
			'meta.toml': meta({ extension_source: 'demo', licence_file: 'LICENSE' }),
			'other.keylayout': own,
			LICENSE: 'of other!'
		}
	});
	const { extension } = load().exports.buildIndex(root).index.layouts[1];
	assert.equal(extension.id, 'demo');
	assert.deepEqual(
		extension.files.map((file) => [file.path, file.file, file.size]),
		[
			['LICENSE', 'other/LICENSE', 'of other!'.length],
			['hotstrings/words.toml', 'demo/hotstrings/words.toml', 1],
			['manifest.toml', 'demo/manifest.toml', manifest('demo').length],
			['other.keylayout', 'other/other.keylayout', own.length]
		]
	);
});

test('a manifest needs its folder id, a name and a semantic version', (t) => {
	const message = 'demo: demo: manifest.toml requires an extension id, name and semantic version';
	for (const text of [
		'other = 1\n',
		manifest('another'),
		manifest('demo', { name: ' ' }),
		manifest('demo', { version: '2' }),
		manifest('demo', { version: undefined })
	])
		refuses(t, { demo: layout('demo', { 'manifest.toml': text }) }, [message]);
});

test('descriptions are a table of texts', (t) => {
	for (const description of ['text', ['a'], { en: 'a', fr: 1 }])
		refuses(t, { demo: layout('demo', { 'manifest.toml': manifest('demo', { description }) }) }, [
			'demo: demo: invalid extension descriptions in manifest.toml'
		]);
});

test('an extension source must be a registry id', (t) => {
	refuses(t, { demo: layout('demo', { 'meta.toml': meta({ extension_source: 'A' }) }) }, [
		'demo: extension_source must identify a registry folder',
		'demo: demo: invalid extension source'
	]);
});

test('the licence file of an extension is a plain text file name', (t) => {
	for (const [file, valid] of [
		['LICENSE', true],
		['a', true],
		['MY-licence_2.txt', true],
		['LICENSE.md', false],
		['terms/LICENSE', false],
		['LICENSE.txt2', false]
	]) {
		const layouts = {
			demo: layout('demo', { 'meta.toml': meta({ licence_file: file }), [file]: 'terms' })
		};
		if (!valid) {
			refuses(t, layouts, ['demo: demo: extension licence_file must be a plain text filename']);
			continue;
		}
		const { root, load } = registry(t, layouts);
		const [entry] = load().exports.buildIndex(root).index.layouts;
		assert.ok(entry.extension.files.some((item) => item.path === file));
	}
});

test('an extension folder holds supported files only', (t) => {
	for (const file of [
		'hotstrings/A.toml',
		'hotstrings/1a.toml',
		'hotstrings/-a.toml',
		'hotstrings/a.toml.bak',
		'hotstrings/a.txt',
		'hotstrings/menu.ahk',
		'shortcuts/xmenu.ahk',
		'shortcuts/menu.ahk2',
		'shortcuts/menu.txt',
		'shortcuts/words.toml'
	])
		refuses(t, { demo: layout('demo', { [file]: 'a' }) }, [
			`demo: demo: unsupported extension file ${file}`
		]);
	refuses(t, { demo: layout('demo', { 'hotstrings/a.toml/inner': 'a' }) }, [
		'demo: demo: unsupported extension file hotstrings/a.toml'
	]);
	const { root, load } = registry(t, { demo: layout('demo', { 'hotstrings/a.toml': 'a' }) });
	assert.equal(load().exports.buildIndex(root).index.layouts[0].extension.files.length, 3);
});

test('an extension folder is a real folder', (t) => {
	for (const category of ['hotstrings', 'shortcuts']) {
		const message = `demo: demo: ${category} must be a real extension directory`;
		refuses(t, { demo: layout('demo', { [category]: 'a file' }) }, [message]);
		refuses(t, { demo: layout('demo') }, [message], (root) => {
			const target = fs.mkdtempSync(path.join(os.tmpdir(), 'layouts-index-target-'));
			t.after(() => fs.rmSync(target, { recursive: true, force: true }));
			fs.symlinkSync(target, path.join(root, 'demo', category));
		});
	}
});

test('an extension file is a regular file', (t) => {
	const layouts = { demo: layout('demo', { 'meta.toml': meta({ licence_file: 'LICENSE' }) }) };
	const message = 'demo: demo: extension files must be regular files: LICENSE';
	const licence = (root) => path.join(root, 'demo', 'LICENSE');
	refuses(t, layouts, [message], (root) =>
		fs.symlinkSync(path.join(root, 'demo', 'meta.toml'), licence(root))
	);
	refuses(t, layouts, [message], (root) => fs.mkdirSync(licence(root)));
});

test('a binding names one of the hotstrings files, no other file', (t) => {
	const bindings = (...stems) => ({
		'manifest.toml': manifest('demo', {
			hotstring_bindings: Object.fromEntries(
				stems.map((stem) => [
					stem,
					{ category: 'cat', feature_section: 'hotstrings.sec', source: 'common' }
				])
			)
		})
	});
	// « en » is what the hotstrings prefix and extension would leave of shortcuts/menu.ahk.
	refuses(
		t,
		{
			demo: layout('demo', {
				...bindings('en', 'zz'),
				'hotstrings/words.toml': 'a',
				'shortcuts/menu.ahk': 'a'
			})
		},
		[
			'demo: demo: manifest.toml hotstring binding en names no hotstrings file; ' +
				'hotstring binding zz names no hotstrings file'
		]
	);
});

test('an extension fits the download bound, exactly at most', (t) => {
	const rest = KEYLAYOUT.length + manifest('demo').length;
	const sized = (bytes) => ({
		demo: layout('demo', { 'hotstrings/words.toml': 'a'.repeat(bytes - rest) })
	});
	const { root, load } = registry(t, sized(MAX_BYTES));
	assert.equal(load().exports.buildIndex(root).index.layouts.length, 1);
	refuses(t, sized(MAX_BYTES + 1), ['demo: demo: extension exceeds the registry download bound']);
});

// ===========================
// ======= 3/ Problems =======
// ===========================

test('an empty registry is refused', (t) => {
	refuses(t, {}, ['the registry folder holds no layout']);
});

test('the ids of the composer and of its reference layouts are reserved', (t) => {
	const ids = ['composed', 'named', 'reference_a'];
	refuses(
		t,
		Object.fromEntries(ids.map((id) => [id, {}])),
		ids.map((id) => `${id}: the id is reserved for the layout composer`)
	);
});

test('every problem of every layout is listed', (t) => {
	const broken = 'name = \n';
	let parseMessage;
	try {
		parse(broken);
	} catch (error) {
		parseMessage = error.message;
	}
	refuses(
		t,
		{
			a: layout('a', { 'meta.toml': undefined }),
			b: layout('b', { 'b.keylayout': undefined }),
			c: layout('c', { 'meta.toml': broken }),
			d: layout('d', {
				'meta.toml': meta({ name: '', licence_file: 'NONE', variants: ['z'] }),
				'd.keylayout': KEYLAYOUT.replace('<layouts>', '')
			}),
			e: layout('e', { 'manifest.toml': undefined })
		},
		[
			'a: meta.toml is missing',
			'b: b.keylayout is missing',
			`c: meta.toml does not parse: ${parseMessage}`,
			'd: name must be a non-empty string',
			'd: licence_file "NONE" does not exist',
			'd: the .keylayout has no <layouts> element',
			"d: ENOENT: no such file or directory, lstat 'ROOT/d/NONE'",
			"e: ENOENT: no such file or directory, open 'ROOT/e/manifest.toml'",
			'd: variant z is not a registry layout'
		]
	);
});

// ==========================
// ======= 4/ Command =======
// ==========================

test('the command writes the index', (t) => {
	const { root, load, table } = registry(t, { demo: layout('demo') });
	const { text } = load().exports.buildIndex(root);
	const run = load([]);
	const index = path.join(root, INDEX_FILE);
	const shown = path.relative(repoPaths.REPO_ROOT, index).replaceAll('\\', '/');
	assert.ok(shown.endsWith('/in/dex.json'));
	assert.equal(run.failure, null);
	assert.deepEqual(table.writes, [index]);
	assert.equal(table.files.get(index), text);
	assert.deepEqual([run.logs, run.errors], [[`Wrote ${shown}.`], []]);

	const upToDate = load(['--check']);
	assert.equal(upToDate.failure, null);
	assert.deepEqual([upToDate.logs, upToDate.errors], [[`${shown} is up to date.`], []]);
	assert.equal(table.writes.length, 1, 'a check writes nothing');

	table.files.set(index, `${text} `);
	const outdated = load(['--check']);
	assert.ok(outdated.failure instanceof ExitSignal);
	assert.equal(outdated.failure.code, 1);
	assert.deepEqual(
		[outdated.logs, outdated.errors],
		[[], [`${shown} is out of date: run npm run build:layouts-index`]]
	);

	table.files.delete(index);
	const absent = load(['--check']);
	assert.ok(absent.failure instanceof ExitSignal);
	assert.equal(table.writes.length, 1);
});
