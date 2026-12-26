/**
 * ==============================================================================
 * MODULE: iOS Keyboard Resources
 * DESCRIPTION:
 * Writes what the keyboard carries, from the repository's own data: the layouts,
 * the hotstrings and the emojis as the Android build prepares them, an image of
 * each vocabulary that the keyboard maps in memory, and the settings. Everything
 * goes to out/, which Git ignores.
 *
 * USAGE: node make-resources.mjs (needs a Swift toolchain)
 * ==============================================================================
 */

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { parse } from 'smol-toml';
import repoPaths from '#paths';

const IOS = repoPaths.abs('ergoptia.ios');
const ANDROID = repoPaths.abs('ergoptia.android');
const DICTIONARY = repoPaths.abs('dictionary.package');
const OUT = path.join(IOS, 'out');
/** Never « resources »: iOS would take the keyboard for a bundle of the old Mac kind and miss its Info.plist. */
const RESOURCES = path.join(OUT, 'carried');
const PREPARED = path.join(ANDROID, 'out');
/** What the Android build prepares that both keyboards read, and what each folder of it becomes here. */
const SHARED = [
	'layouts',
	'hotstrings',
	'index.json',
	'boards.json',
	'families.json',
	'emoji-list.txt',
	'emoji-words.txt',
	'emoji-license.txt'
];
/** The languages with a vocabulary, and the folder of their context. */
const LANGUAGES = { fr: 'french', en: 'english' };

const run = (command, args) =>
	execFileSync(command, args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] });

/** Takes what the Android build prepares, and the cases its engine is held to. */
function shared() {
	run('node', [path.join(ANDROID, 'tools', 'make-assets.mjs')]);
	for (const name of SHARED)
		fs.cpSync(path.join(PREPARED, 'assets', name), path.join(RESOURCES, name), {
			recursive: true
		});
	fs.copyFileSync(path.join(PREPARED, 'cases.tsv'), path.join(OUT, 'cases.tsv'));
}

/** The words: what the engine reads as text, and one image for each language. */
function words() {
	const catalog = (...parts) => path.join(DICTIONARY, 'catalog', ...parts);
	const to = (name) => path.join(RESOURCES, 'words', name);
	fs.mkdirSync(to(''), { recursive: true });
	const charset = catalog('common', 'charset.txt');
	fs.copyFileSync(charset, to('charset.txt'));
	fs.copyFileSync(catalog('languages', 'context.toml'), to('context.toml'));
	const build = [
		'build',
		'-c',
		'release',
		'--package-path',
		DICTIONARY,
		'--scratch-path',
		path.join(OUT, 'dictionary')
	];
	run('swift', [...build, '--product', 'vocabulary-image']);
	const tool = path.join(run('swift', [...build, '--show-bin-path']).trim(), 'vocabulary-image');
	for (const [language, folder] of Object.entries(LANGUAGES))
		run(tool, [
			charset,
			catalog('common', 'dictionaries', `${language}.txt`),
			catalog('languages', folder, 'context.txt'),
			to(`${language}.words`)
		]);
}

/** The settings, checked once here rather than on each phone. */
function settings() {
	const { pages } = parse(fs.readFileSync(path.join(IOS, 'data', 'settings.toml'), 'utf8'));
	const ids = new Set();
	for (const row of pages.flatMap((page) => page.rows)) {
		if (ids.has(row.id)) throw new Error(`settings.toml: two rows are called ${row.id}`);
		ids.add(row.id);
		const isSound = {
			switch: () => typeof row.default === 'boolean',
			text: () => typeof row.default === 'string',
			choice: () => row.values.includes(row.default) && row.values.length === row.names.length,
			slider: () => row.default >= row.min && row.default <= row.max && row.step > 0
		}[row.type];
		if (!isSound?.()) throw new Error(`settings.toml: ${row.id} is no sound ${row.type}`);
	}
	fs.writeFileSync(path.join(RESOURCES, 'settings.json'), JSON.stringify({ pages }));
	return ids.size;
}

fs.rmSync(RESOURCES, { recursive: true, force: true });
fs.mkdirSync(RESOURCES, { recursive: true });
const count = settings();
shared();
words();
console.log(`${count} settings, ${Object.keys(LANGUAGES).length} vocabularies.`);
