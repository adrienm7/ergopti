// tools/test/test-ci-jobs-install-packages.cjs

/**
 * A workflow job that starts a repository script needing an npm package installs
 * the packages first. The Windows load check had no installation because its
 * runner needed none; a shared helper then started to read a TOML file through
 * smol-toml, the job stopped at once on GitHub and the whole Windows lane, which
 * waits for it, was skipped. Everywhere else node_modules hides such a miss.
 */
'use strict';

const assert = require('node:assert/strict');
const { matching } = require('../lib/path_pattern.cjs');
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');
const { rel, expand: repoPath } = require('../lib/repo-paths.cjs');
const pipeline = require('./ci-pipeline.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const WORKFLOWS = rel('github.workflows');
// Only a require at the start of a line runs when the module loads: one inside a
// function belongs to a path the job may never take.
const LOADED = /^(?:const |let |var |\}|require\()?[^\t\n]*?\brequire\(\s*['"]([^'"]+)['"]\s*\)/gm;
const STARTED = matching.g`\bnode\s+(?:--[\w-]+(?:=\S+)?\s+)*(?:\./)?({tools}/[\w./-]+\.cjs)\b`;

const manifest = JSON.parse(fs.readFileSync(path.join(pipeline.ROOT, 'package.json'), 'utf8'));
// The declared packages, so that Lua or fixture text quoted in a script is not
// taken for one of its own loads.
const PACKAGES = new Set(
	Object.keys({
		...manifest.dependencies,
		...manifest.devDependencies,
		...manifest.optionalDependencies
	})
);
const packagesOfFile = new Map();

/**
 * The npm packages a script loads at start, through every repository module.
 * @param {string} file Absolute path of a CommonJS module.
 * @returns {Map<string, string>} Package name to the module that loads it.
 */
function packagesOf(file) {
	if (packagesOfFile.has(file)) return packagesOfFile.get(file);
	const found = new Map();
	packagesOfFile.set(file, found);
	const pending = [file];
	const seen = new Set(pending);
	while (pending.length > 0) {
		const current = pending.pop();
		for (const [, name] of fs.readFileSync(current, 'utf8').matchAll(LOADED)) {
			const owner = name.split('/', name.startsWith('@') ? 2 : 1).join('/');
			if (PACKAGES.has(owner)) found.set(owner, path.relative(pipeline.ROOT, current));
			// `#paths` and its like are repository files, named by package.json.
			if (!/^[.#]/.test(name)) continue;
			const target = createRequire(current).resolve(name);
			if (seen.has(target) || !/\.c?js$/.test(target)) continue;
			seen.add(target);
			pending.push(target);
		}
	}
	return found;
}

/**
 * The scripts of one job that need a package before any `npm ci` ran.
 * @param {string} body The job's text.
 * @returns {string[]} One sentence per script.
 */
function missingInstallations(body) {
	const problems = [];
	let installed = false;
	for (const line of body.split('\n')) {
		if (line.trimStart().startsWith('#')) continue;
		if (/\bnpm ci\b/.test(line)) installed = true;
		if (installed) continue;
		for (const [, script] of line.matchAll(STARTED)) {
			const file = path.join(pipeline.ROOT, script);
			if (!fs.existsSync(file)) continue;
			for (const [name, owner] of packagesOf(file))
				problems.push(`${script} loads ${name} (from ${owner})`);
		}
	}
	return problems;
}

const problems = [];
let scripts = 0;
for (const name of fs.readdirSync(path.join(pipeline.ROOT, WORKFLOWS))) {
	if (!name.endsWith('.yml')) continue;
	const workflow = `${WORKFLOWS}/${name}`;
	const source = readSpelled(path.join(pipeline.ROOT, workflow));
	for (const job of pipeline.jobsOfText(source, workflow)) {
		const body = Array.isArray(job.body) ? job.body.join('\n') : String(job.body);
		scripts += [...body.matchAll(STARTED)].length;
		for (const problem of missingInstallations(body))
			problems.push(`${workflow}, job ${job.id}: ${problem} without an npm ci before it`);
	}
}
assert.ok(scripts > 50, `the workflows start repository scripts, ${scripts} found`);
assert.deepEqual(problems, [], problems.join('\n'));

const load = `      - run: node ${rel('tools.test')}/run-ahk-wine-suite.cjs --load-check`;
assert.match(missingInstallations(load).join('\n'), /smol-toml/, 'the original miss is seen');
assert.deepEqual(missingInstallations(`      - run: npm ci\n${load}`), []);

console.log(`[OK] CI jobs install the packages their scripts load: ${scripts} starts checked.`);
