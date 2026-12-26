// tools/test/test-lib-hotstring-import-file.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import File Bounds Test
 * DESCRIPTION:
 * Locates the personal file on each system from planted environments, edits planted
 * files one change at a time, and undoes an import only when it still can.
 *
 * ROOT CAUSE ENCODED:
 * The command writes a file the user wrote by hand. A comment lost, a row removed
 * from the wrong section or an undo over a later edit destroys their work.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const File = require('../lib/hotstrings/hotstring-import-file.cjs');
const products = require('../lib/product/products.cjs');
const { folderName } = require('./lib/app-dirs.cjs');

const Import = {
	tomlEscape: (value) => value.replaceAll('"', '\\"'),
	renderEntry: ({ trigger, output }) => `"${trigger}" = { output = "${output}" }`
};
const APP = folderName('windows');
const XDG = folderName('linux');
const TAIL = ['hotstrings', 'personal_hotstrings.toml'];

// ================================
// ======= 1/ Where it is =========
// ================================

const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-import-file-'));
try {
	const home = path.join(temporary, 'home');
	const linux = (env) => File.personalFile({ platform: 'linux', env, home });
	assert.equal(linux({}), path.join(home, '.config', XDG, ...TAIL));
	assert.equal(linux({ XDG_CONFIG_HOME: '/xdg' }), path.join('/xdg', XDG, ...TAIL));
	assert.equal(linux({ XDG_CONFIG_HOME: 'relative' }), path.join(home, '.config', XDG, ...TAIL));

	const local = 'C:\\Users\\me\\AppData\\Local';
	const windows = (env) => File.personalFile({ platform: 'win32', env, home });
	assert.equal(windows({ LOCALAPPDATA: local }), [local, APP, 'config', ...TAIL].join('\\'));
	assert.throws(() => windows({}), /LOCALAPPDATA is not set/);
	assert.throws(() => File.personalFile({ platform: 'aix', env: {}, home }), /runs on aix/);

	const here = { platform: process.platform, env: process.env, home: os.homedir() };
	assert.equal(File.personalFile(), File.personalFile(here), 'this machine unless told otherwise');
	const everywhere = { base: 'HOME', segments: [] };
	const homes = {
		sources: [
			{
				id: 'home',
				name: 'Home',
				locations: { linux: [everywhere], macos: [everywhere], windows: [everywhere] }
			}
		]
	};
	assert.deepEqual(File.detectInstalled(homes), [{ id: 'home', name: 'Home', path: os.homedir() }]);
	const mac = () => File.personalFile({ platform: 'darwin', env: {}, home });
	const usual = path.join(home, '.config', XDG, ...TAIL);
	assert.equal(mac(), usual);
	const paths = path.join(home, 'Library', 'Application Support', APP, 'paths.toml');
	fs.mkdirSync(path.dirname(paths), { recursive: true });
	for (const [text, expected] of [
		['ConfigDirPath = " /moved "', path.join('/moved', ...TAIL)],
		['ConfigDirPath = "  "', usual],
		['ConfigDirPath = 5', usual],
		['Other = "/moved"', usual]
	]) {
		fs.writeFileSync(paths, text);
		assert.equal(mac(), expected, text);
	}

	const elsewhere = [local, APP, 'paths.toml'].join('\\');
	const disk = { exists: fs.existsSync, read: fs.readFileSync };
	fs.existsSync = (file) => file === elsewhere;
	fs.readFileSync = (file, ...rest) =>
		file === elsewhere ? "ConfigDirPath = 'E:\\mine'" : disk.read(file, ...rest);
	try {
		assert.equal(windows({ LOCALAPPDATA: local }), ['E:\\mine', ...TAIL].join('\\'));
	} finally {
		fs.existsSync = disk.exists;
		fs.readFileSync = disk.read;
	}

	// =====================================
	// ======= 2/ Which tools are here =====
	// =====================================

	const source = (id, locations) => ({ id, name: `Tool ${id}`, locations });
	const seen = new Set([
		'/people/me/a/match',
		'/people/me/lib/apple',
		'/people/me/lib',
		'/people/me/lib/app-2',
		'/people/me/lib/app-1/x',
		'/people/me/lib/app-1',
		'/set/only'
	]);
	const detect = (sources, extra = {}) =>
		File.detectInstalled(
			{ sources },
			{
				platform: 'linux',
				env: { SET: '/set', RELATIVE: 'here' },
				home: '/people/me',
				exists: (file) => seen.has(file),
				list: (folder) => {
					assert.equal(folder, '/people/me/lib', 'only an existing folder is listed');
					return ['other', 'app-2', 'apple', 'app-1'];
				},
				...extra
			}
		);
	const at = (base, segments, fallback) => ({ base, segments, fallback });
	assert.deepEqual(
		detect([
			source('first', { linux: [at('HOME', ['a', 'match']), at('HOME', ['a', 'absent'])] }),
			source('unset', { linux: [at('NOWHERE', ['only']), at('SET', ['only'])] }),
			source('relative', { linux: [at('RELATIVE', ['only'])] }),
			source('star', { linux: [at('HOME', ['lib', 'app-*'])] }),
			source('inside', { linux: [at('HOME', ['lib', 'app-*', 'x'])] }),
			source('none', { linux: [at('HOME', ['missing', 'app-*'])] }),
			source('deep', { linux: [at('HOME', ['missing', 'app-*', 'x'])] }),
			source('mac', { macos: [at('HOME', ['a', 'match'])] }),
			{ id: 'bare', name: 'Bare' }
		]),
		[
			{ id: 'first', name: 'Tool first', path: '/people/me/a/match' },
			{ id: 'unset', name: 'Tool unset', path: '/set/only' },
			{ id: 'star', name: 'Tool star', path: '/people/me/lib/app-1' },
			{ id: 'star', name: 'Tool star', path: '/people/me/lib/app-2' },
			{ id: 'inside', name: 'Tool inside', path: '/people/me/lib/app-1/x' }
		]
	);
	assert.deepEqual(
		detect([source('w', { windows: [at('SET', ['Tool'])] })], {
			platform: 'win32',
			env: { SET: 'D:\\data' },
			exists: (file) => file === 'D:\\data\\Tool'
		}).map((found) => found.path),
		['D:\\data\\Tool']
	);
	fs.mkdirSync(path.join(home, 'real-1'));
	assert.deepEqual(
		File.detectInstalled(
			{ sources: [source('disk', { linux: [at('HOME', ['real-*'])] })] },
			{ platform: 'linux', env: {}, home }
		).map((found) => found.path),
		[path.join(home, 'real-1')],
		'the disk is read when no reader is given'
	);

	// ================================
	// ======= 3/ What it holds =======
	// ================================

	const text = [
		'top = 1',
		'[_meta]',
		'sections_order = ["b", "-", "gone", "a"]',
		'[_meta.sections]',
		'a = "Section A"',
		'b = 5',
		'[[a]]',
		'x = { output = "1", is_word = true }',
		'bad = { word = "no output" }',
		'plain = "text"',
		'[[a]]',
		'y = { output = "2" }',
		'[b]',
		'z = { output = "3" }',
		'[["-"]]',
		'w = { output = "4" }',
		'[[c]]',
		''
	].join('\n');
	assert.deepEqual(File.readModel(text), {
		sections: [
			{ name: 'b', description: 'b', entries: [{ trigger: 'z', output: '3' }] },
			{
				name: 'a',
				description: 'Section A',
				entries: [
					{ trigger: 'x', output: '1', is_word: true },
					{ trigger: 'y', output: '2' }
				]
			},
			{ name: 'top', description: 'top', entries: [] },
			{ name: 'c', description: 'c', entries: [] }
		]
	});
	assert.deepEqual(File.readModel(''), { sections: [] });
	assert.deepEqual(File.readModel('[_meta]\nsections_order = "a"\n[[a]]\n').sections.length, 1);

	// ================================
	// ======= 4/ The text edit =======
	// ================================

	const entry = (trigger, output) => ({ trigger, output });
	const section = (name, description) => ({ op: 'section', name, description });
	const add = (into, trigger, output) => ({
		op: 'add',
		section: into,
		entry: entry(trigger, output)
	});
	const remove = (from, trigger) => ({ op: 'remove', section: from, trigger });
	assert.equal(
		File.editText('', [], Import),
		'[_meta]\ndescription = "Personal"\nsections_order = []\n'
	);
	assert.equal(
		File.editText(
			'',
			[section('new', 'A "new" one'), add('new', 'a', 'b'), add('new', 'c', 'd')],
			Import
		),
		[
			'[_meta]',
			'description = "Personal"',
			'sections_order = ["new"]',
			'[_meta.sections]',
			'new = "A \\"new\\" one"',
			'',
			'[[new]]',
			'"a" = { output = "b" }',
			'"c" = { output = "d" }',
			''
		].join('\n')
	);

	const original = [
		'# mine',
		'[_meta] # kept',
		'description = "x"',
		'sections_order = ["one", "two"]',
		'',
		'[_meta.sections]',
		'one = "One"',
		'',
		'',
		'[one]',
		'"a" = { output = "not in the array" }',
		'[[ "one" ]]',
		'# "a" = { output = "comment" }',
		'"a" = { output = "first" }',
		'"b" = { output = "kept" }',
		'',
		'[[two]]',
		'"a" = { output = "of two" }',
		'"long" = { output = """',
		'x""" }',
		'[[one]]',
		'"late" = { output = "l" }',
		''
	];
	const edit = (...changes) => File.editText(original.join('\n'), changes, Import).split('\n');
	const without = (...lines) => original.filter((_, index) => !lines.includes(index));
	assert.deepEqual(edit(), original, 'no change keeps every byte');
	assert.deepEqual(edit(remove('one', 'a')), without(13));
	assert.deepEqual(edit(remove('two', 'a')), without(17));
	assert.deepEqual(edit(remove('one', 'late')), without(21), 'a later block of the section counts');
	assert.throws(() => edit(remove('two', 'long')), /« long » spans several lines/);
	const twins = [
		'[[one]]',
		'"two" = { output = """',
		'x""" }',
		'[[two]]',
		'"a" = { output = "b" }'
	];
	assert.throws(
		() => File.editText(twins.join('\n'), [remove('one', 'two')], Import),
		/« two » spans several lines/,
		"the header of a category is no row, even under the trigger's name"
	);
	assert.throws(() => edit(remove('one', 'none')), /« none »/);
	assert.deepEqual(edit(add('two', 'n', 'v')), original.toSpliced(20, 0, '"n" = { output = "v" }'));
	assert.deepEqual(edit(add('one', 'n', 'v')), original.toSpliced(22, 0, '"n" = { output = "v" }'));
	assert.throws(() => edit(add('three', 'n', 'v')), /no section three/);
	assert.throws(() => edit({ op: 'rename' }), /unknown change rename/);
	const grown = edit(section('three', 'Three'));
	assert.deepEqual(grown, [
		...original.slice(0, 3),
		'sections_order = ["one", "two", "three"]',
		...original.slice(4, 7),
		'three = "Three"',
		...original.slice(7, 22),
		'',
		'[[three]]',
		''
	]);
	assert.equal(
		File.editText('[_meta]\ndescription = "d"\n\n[[a]]\n', [section('b', 'B')], Import),
		'[_meta]\ndescription = "d"\nsections_order = ["b"]\n[_meta.sections]\nb = "B"\n\n[[a]]\n\n[[b]]\n'
	);
	assert.equal(
		File.editText('[_meta]\r\n[[a]]\r\nx = { output = "1" }', [remove('a', 'x')], Import),
		'[_meta]\r\n[[a]]\r\n',
		'the line ends of the file are kept'
	);

	const inside = (text, change) => File.editText(text, [change], Import);
	const row = '"n" = { output = "v" }';
	const head = '[_meta]\nsections_order = ["a"]\n';
	for (const [text, expected] of [
		['[[a]]\nx=[["v"]]\n', `[[a]]\nx=[["v"]]\n${row}\n`],
		['[[a]]\nx = """\n[[b]] text\n"""\n', `[[a]]\nx = """\n[[b]] text\n"""\n${row}\n`],
		['[[a]]\n  \n[[b]]\n', `[[a]]\n${row}\n  \n[[b]]\n`],
		['  [[a]]\n', `  [[a]]\n${row}\n`]
	])
		assert.equal(inside(head + text, add('a', 'n', 'v')), head + expected, text);
	assert.throws(() => inside(`${head}[a] # [[\nx = 1\n`, remove('a', 'x')), /« x »/);
	assert.ok(inside(head, section('b', 'B')).startsWith('[_meta]\nsections_order = ["a", "b"]\n'));

	const holding = (...triggers) => ({
		sections: [{ entries: triggers.map((name) => entry(name, '')) }]
	});
	const two = '[[a]]\nx = { output = "1" }\n[[b]]\ny = { output = "2" }\n';
	File.verify(two, { sections: [...holding('x').sections, ...holding('y').sections] });
	assert.throws(() => File.verify(two, holding('x', 'z')), /lost « z »/);
	assert.throws(() => File.verify(two, holding('x')), /expected number of rows/);

	// ================================
	// ======= 5/ Write and undo ======
	// ================================

	const date = new Date('2026-12-24T09:08:07.654Z');
	const file = path.join(temporary, 'deep', 'er', 'personal.toml');
	const folder = path.dirname(file);
	const created = File.writeImport(file, '', 'new\n', date);
	assert.equal(created.backup, null);
	assert.equal(
		created.journal,
		path.join(folder, `.${products.name('app', 'slug')}-import-undo.json`)
	);
	assert.equal(fs.readFileSync(file, 'utf8'), 'new\n');
	const journal = fs.readFileSync(created.journal, 'utf8');
	assert.equal(JSON.parse(journal).date, date.toISOString());
	assert.match(journal, /^\{\n\t"file": .+\n\}\n$/s, 'a person can read the journal');
	assert.deepEqual(fs.readdirSync(folder).sort(), [
		path.basename(created.journal),
		'personal.toml'
	]);
	assert.equal(File.undo(file), 'removed the file the import created');
	assert.deepEqual(fs.readdirSync(folder), []);
	assert.throws(() => File.undo(file), /no import to undo/);

	fs.writeFileSync(file, 'old\n');
	const written = File.writeImport(file, 'old\n', 'new\n', date);
	assert.equal(written.backup, path.join(folder, 'personal.backup-20261224-090807.toml'));
	assert.equal(fs.readFileSync(written.backup, 'utf8'), 'old\n');
	assert.throws(() => File.writeImport(file, 'new\n', 'newer\n', date), /EEXIST/);
	assert.equal(fs.readFileSync(file, 'utf8'), 'new\n', 'a taken backup name writes nothing');
	fs.writeFileSync(file, 'mine\n');
	assert.throws(() => File.undo(file), /changed after the import/);
	assert.equal(fs.readFileSync(file, 'utf8'), 'mine\n');
	fs.rmSync(file);
	assert.throws(() => File.undo(file), /changed after the import/);
	fs.writeFileSync(file, 'new\n');
	assert.equal(File.undo(file), `restored ${written.backup}`);
	assert.equal(fs.readFileSync(file, 'utf8'), 'old\n');
	assert.throws(() => File.undo(file), /no import to undo/);
} finally {
	fs.rmSync(temporary, { recursive: true, force: true });
}
console.log(
	'[OK] hotstring import file: every other line is kept and a later edit is never undone.'
);
