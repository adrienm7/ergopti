// tools/test/mutation/tools/build/lib/phone-tools.js

/**
 * ==============================================================================
 * MODULE: Sandbox Of The Phone Tools
 * DESCRIPTION:
 * A folder of one test where the tools of both phone applications read and write,
 * and the two ways to run one there: the CommonJS tools go through load(), an ES
 * module is imported anew with its modules answered by the test.
 *
 * FEATURES & RATIONALE:
 * 1. The path id `a.b` is the folder `a.b` of the sandbox: a tool that wrote in the
 *    checkout would write files that ship.
 * 2. No program starts: the test answers for java, for the phone and for the
 *    simulator, and reads what they were asked.
 * ==============================================================================
 */

import fs from 'node:fs';
import { registerHooks } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import process from 'node:process';
import { pathToFileURL } from 'node:url';

import repoPaths from '../../../../../lib/repo-paths.cjs';
import { load } from '../../lib/load-source.js';

/** What each imported tool gets in place of its modules, by its address. */
const worlds = new Map();
globalThis.phoneToolWorlds = worlds;
let imported = 0;
const PROGRAMS = 'node:child_process';

/** A module whose exports are those of an object of the test. */
function standIn(address, specifier) {
	const names = Object.keys(worlds.get(address)[specifier]).filter((name) => name !== 'default');
	const text = `const from = globalThis.phoneToolWorlds.get(${JSON.stringify(address)})[${JSON.stringify(specifier)}];
export default from.default ?? from;
${names.map((name) => `export const ${name} = from.${name};`).join('\n')}`;
	return { url: `data:text/javascript,${encodeURIComponent(text)}`, shortCircuit: true };
}

registerHooks({
	resolve(specifier, context, next) {
		const world = worlds.get(context.parentURL);
		if (world && Object.hasOwn(world, specifier)) return standIn(context.parentURL, specifier);
		const found = next(specifier, context);
		// A module the tool keeps beside it starts programs too: the test answers there as well.
		if (!world?.[PROGRAMS] || !specifier.startsWith('./')) return found;
		const url = `${found.url}?run=${++imported}`;
		worlds.set(url, { [PROGRAMS]: world[PROGRAMS] });
		return { ...found, url };
	}
});

/**
 * A folder of one test, removed after it.
 * @param {import('node:test').TestContext} t The test.
 * @returns {{root: string, at: Function, plant: Function, read: Function, json: Function, paths: object}}
 *   `paths` stands for the paths of the repository.
 */
export function sandbox(t) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'phone-tools-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const at = (...parts) => path.join(root, ...parts);
	const plant = (file, content = '') => {
		const text = typeof content === 'string' || Buffer.isBuffer(content);
		fs.mkdirSync(path.dirname(at(file)), { recursive: true });
		fs.writeFileSync(at(file), text ? content : JSON.stringify(content));
	};
	const read = (file) => fs.readFileSync(at(file), 'utf8');
	const json = (file) => JSON.parse(read(file));
	const paths = { REPO_ROOT: root, abs: at, rel: (...parts) => parts.join('/') };
	return { root, at, plant, read, json, paths };
}

const APPS = { android: 'ergoptia.android', ios: 'ergoptia.ios' };

/** A file of the tools of one application, repository-relative. */
export const toolOf = (system, name) => repoPaths.rel(APPS[system], 'tools', name);

/**
 * The link of the tools to a phone, whole, over an adb of the test.
 * @param {Function} spawnSync The adb that answers.
 * @param {object} paths The paths phone.cjs is given.
 * @returns {object} The module, by the address phone.cjs asks for.
 */
export function adbLink(spawnSync, paths) {
	const { exports } = load(repoPaths.rel('tools.lib', 'adb-link.cjs'), {
		fakes: { child_process: { spawnSync } }
	});
	return { [paths.abs('tools.lib', 'adb-link.cjs')]: exports };
}

/**
 * Imports an ES module that acts as it is read, as if it were started by itself.
 * @param {import('node:test').TestContext} t The test.
 * @param {string} rel The tool, repository-relative.
 * @param {{fakes: object, argv?: string[], env?: object}} options `fakes` maps a specifier
 *   to the object that answers for it.
 * @returns {Promise<{out: string[], err: string[], code: number|undefined, error: Error|undefined, module: object|undefined}>}
 *   What it said, the exit code it set, the error that ended it and what it exports.
 */
export async function runModule(t, rel, { fakes, argv = [], env = {} }) {
	const url = `${pathToFileURL(path.join(repoPaths.REPO_ROOT, rel)).href}?run=${++imported}`;
	worlds.set(url, fakes);
	const said = { out: [], err: [] };
	const before = { argv: process.argv, code: process.exitCode, env: process.env };
	const log = t.mock.method(console, 'log', (line) => said.out.push(line));
	const wrong = t.mock.method(console, 'error', (line) => said.err.push(line));
	process.argv = ['node', rel, ...argv];
	process.env = { ...process.env, ...env };
	process.exitCode = undefined;
	let error;
	let module;
	try {
		module = await import(url);
	} catch (thrown) {
		error = thrown;
	}
	const code = process.exitCode;
	process.argv = before.argv;
	process.env = before.env;
	process.exitCode = before.code;
	log.mock.restore();
	wrong.mock.restore();
	return { ...said, code, error, module };
}
