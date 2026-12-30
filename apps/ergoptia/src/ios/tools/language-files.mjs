/**
 * ==============================================================================
 * MODULE: iOS Files Of The Languages
 * DESCRIPTION:
 * What an offline application carries of the languages, and what the tests read:
 * each file as it is published, and beside it the folder the application would
 * make of it. iOS gives a keyboard too little memory to make one, and an offline
 * application must type before anyone opens it.
 *
 * FEATURES & RATIONALE:
 * 1. Which files those are, and which application this is, are said by the tool of
 *    the Android build: one option, PHONE_DATA, for both phones.
 * 2. The folders are those LanguageFile.swift makes: the words by the same engine,
 *    the other parts as they are. The tests of the application open them.
 * 3. The key the application was written with says which files it accepts: those
 *    published, or those of the tests, which a throwaway key signed.
 * ==============================================================================
 */

import { execFile, execFileSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import { promisify } from 'node:util';
import zlib from 'node:zlib';
import repoPaths from '#paths';

const require = createRequire(import.meta.url);
const Catalog = require(repoPaths.abs('tools.lib', 'language-file-catalog.cjs'));
const Carried = require(repoPaths.abs('ergoptia.android', 'tools', 'carried-files.cjs'));
const makeData = require(repoPaths.abs('ergoptia.android', 'tools', 'make-data.cjs'));

const IOS = repoPaths.abs('ergoptia.ios');
const OUT = path.join(IOS, 'out');
const DICTIONARY = repoPaths.abs('dictionary.package');
const CHARSET = path.join(DICTIONARY, 'catalog', 'common', 'charset.txt');
/** The files made for the tests, the key that signs them, and all of them ready to open. */
const TRIAL = path.join(OUT, 'trial');
const READY = path.join(TRIAL, 'ready');
/** What the package holds beside its own data; empty in a light application. */
export const PACKAGED = path.join(OUT, Carried.FOLDER);
const POLICY = path.join(OUT, 'carried', 'language_files.json');

const policy = Catalog.buildPolicy();

/** What the folder of a prepared file ends with, which its reader changes with what it makes. */
const [, VERSION] = /static let version = (\d+)/.exec(
	fs.readFileSync(path.join(IOS, 'src', 'core', 'files', 'LanguageFile.swift'), 'utf8')
);

/** Empties a folder. */
function empty(folder) {
	fs.rmSync(folder, { recursive: true, force: true });
	fs.mkdirSync(folder, { recursive: true });
}

/** Builds the program that writes the words as the keyboard maps them, and gives its place. */
function imageTool() {
	const build = [
		...['build', '-c', 'release', '--package-path', DICTIONARY],
		...['--scratch-path', path.join(OUT, 'dictionary')]
	];
	const run = (args) =>
		execFileSync('swift', args, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] });
	run([...build, '--product', 'vocabulary-image']);
	return path.join(run([...build, '--show-bin-path']).trim(), 'vocabulary-image');
}

/** Writes the folder the application makes of a file. */
async function prepareOne(tool, name, bytes, folder) {
	const { kind } = Catalog.readName(name);
	const parts = Catalog.split(zlib.gunzipSync(bytes));
	const made = path.join(folder, `${name}.${VERSION}`);
	fs.mkdirSync(made);
	const at = (part) => path.join(made, part);
	policy.kinds[kind].parts.forEach((part, i) => fs.writeFileSync(at(part), parts[i]));
	if (kind !== 'words') return;
	const [list, context] = ['list', 'context'].map(at);
	await promisify(execFile)(tool, [CHARSET, list, context, at('words'), at('tree')]);
	for (const read of [list, context]) fs.rmSync(read);
}

/**
 * Writes the signed list and what the application makes of the files, not the files themselves: they would only
 * double the weight of a package.
 * @param {Map<string, Buffer>} files Each file by its name, the signed list among them.
 * @param {string} folder Where, emptied first.
 */
async function prepare(files, folder) {
	empty(folder);
	const tool = imageTool();
	const left = [...files].filter(([name]) => Catalog.readName(name));
	fs.writeFileSync(path.join(folder, policy.catalog.file), files.get(policy.catalog.file));
	const worker = async () => {
		for (let next = left.pop(); next; next = left.pop()) await prepareOne(tool, ...next, folder);
	};
	// The words of one language take most of a gigabyte of a small host for a moment.
	await Promise.all(Array.from({ length: Math.min(2, os.availableParallelism()) }, worker));
}

/**
 * What the application knows of these files: what both phones hold to, and what a file of each kind is made of.
 * @param {string} [key] Another key than the published one, for the tests.
 */
export const policyOf = (key) => ({
	...makeData.languageFiles(key),
	kinds: Object.entries(policy.kinds).map(([id, kind]) => ({ id, ...kind }))
});

/** Makes the files of the tests from this repository, ready to open, and gives the key that signs them. */
export async function makeTrial() {
	empty(TRIAL);
	const key = Carried.makeTrial(TRIAL, repoPaths.abs('ergoptia.android', 'out', 'files'));
	await prepare(await Carried.taken(TRIAL, key, {}), READY);
	return key;
}

/** The key of the application written last, when it is not the published one. */
export function trialKey() {
	const { key } = JSON.parse(fs.readFileSync(POLICY, 'utf8'));
	return key === policyOf().key ? undefined : key;
}

/** Takes every file out of the package: a light application downloads them. */
export const carryNothing = () => empty(PACKAGED);

/** Puts in the package the files its application accepts, for the languages that PHONE_LANGUAGES names. */
export async function carry() {
	const key = trialKey();
	carryNothing();
	await prepare(await Carried.taken(key ? TRIAL : OUT, key), PACKAGED);
}
