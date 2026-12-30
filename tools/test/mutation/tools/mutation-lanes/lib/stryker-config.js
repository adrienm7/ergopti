// tools/test/mutation/tools/mutation-lanes/lib/stryker-config.js

/**
 * ==============================================================================
 * MODULE: Stryker Configurations As Stryker Loads Them
 * DESCRIPTION:
 * Loads a configuration of tools/mutation/modules anew, with the variables of one
 * command line and a machine of a known size, and lists what it names on the disk.
 * ==============================================================================
 */

import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';

import repoPaths from '../../../../../lib/repo-paths.cjs';

const MODULES = new URL('../../../../../mutation/modules/', import.meta.url);
const require = createRequire(import.meta.url);
let loads = 0;

/** Runs some work as if the machine had this many processors. */
async function withProcessors(count, work) {
	const real = { availableParallelism: os.availableParallelism, cpus: os.cpus };
	os.availableParallelism = () => count;
	os.cpus = () => Array.from({ length: count }, () => ({}));
	try {
		return await work();
	} finally {
		Object.assign(os, real);
	}
}

/** Runs some work with these variables, undefined for one that is not set. */
async function withVariables(variables, work) {
	const names = Object.keys(variables);
	const before = Object.fromEntries(names.map((name) => [name, process.env[name]]));
	const set = (values) => {
		for (const name of names)
			if (values[name] === undefined) delete process.env[name];
			else process.env[name] = values[name];
	};
	set(variables);
	try {
		return await work();
	} finally {
		set(before);
	}
}

/**
 * Loads a configuration's module.
 * @param {string} name Its file in the modules folder.
 * @param {Record<string, string|undefined>} [variables] What the command line sets.
 * @param {number} [processors] The size of the machine.
 * @returns {Promise<object>} What the module exports.
 */
export const loadModule = (name, variables = {}, processors = 9) =>
	withProcessors(processors, () =>
		withVariables(variables, async () => {
			const url = new URL(name, MODULES);
			if (!name.endsWith('.cjs')) return import(`${url.href}?load=${(loads += 1)}`);
			const file = require.resolve(url.pathname);
			delete require.cache[file];
			return { default: require(file) };
		})
	);

/** A configuration alone. */
export const configOf = async (...given) => (await loadModule(...given)).default;

/** How many mutants a configuration judges at once, on machines of these sizes. */
export async function workers(name, variables, ...sizes) {
	const counts = [];
	// One after the other: they share the variables and the machine.
	for (const size of sizes) counts.push((await configOf(name, variables, size)).concurrency);
	return counts;
}

/** The files of the repository a configuration mutates. */
export function mutatedFiles({ mutate }) {
	const left = mutate
		.filter((pattern) => pattern.startsWith('!'))
		.map((pattern) => pattern.slice(1));
	const found = (patterns) =>
		patterns.flatMap((pattern) => {
			// « file:first-last » is a part of a file.
			const files = fs.globSync(pattern.replace(/:\d+-\d+$/, ''), { cwd: repoPaths.REPO_ROOT });
			if (files.length === 0) throw new Error(`${pattern} is no file`);
			return files;
		});
	const without = new Set(found(left));
	return found(mutate.filter((pattern) => !pattern.startsWith('!'))).filter(
		(file) => !without.has(file)
	);
}

/** The scripts a configuration's command starts, without the ones that are not there. */
export const scriptsOf = ({ commandRunner: { command } }) =>
	command.split(' && ').map((one) => {
		const script = one.split(' ').find((word) => /\.[cm]?js$/.test(word));
		return fs.existsSync(new URL(script, `file://${repoPaths.REPO_ROOT}/`))
			? script
			: `no ${script}`;
	});
