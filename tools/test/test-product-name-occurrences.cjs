// tools/test/test-product-name-occurrences.cjs

/**
 * ==============================================================================
 * MODULE: Product Name Inventory Test
 * DESCRIPTION:
 * Runs the product-name inventory (product-name-occurrences.cjs) over the tree,
 * and its self-test. Root cause it guards: nothing ran the inventory, so when
 * the path id « benchmarks » was retired (2026-12-19) two of its rules kept
 * naming it and every command of the tool crashed until 2026-12-24, while
 * TODO.md told people to measure the rename with it.
 * It checks that the tool answers, never how many occurrences are left: the
 * tool is a measurement, the gates on names are elsewhere.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { mountOutputs } = require('../build/build-module-mounts.cjs');
const { mirrorOutputs } = require('../build/build-remote-mirrors.cjs');
const products = require('../lib/product/products.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const {
	classify,
	compileRules,
	occurrences,
	readRules,
	scan,
	summarize
} = require('../audit/product-name-occurrences.cjs');

const ROOT = repoPaths.REPO_ROOT;
const TOOL = repoPaths.rel('tools', 'audit', 'product-name-occurrences.cjs');

/**
 * Runs the inventory from the repository root.
 * @param {...string} args Its arguments.
 * @returns {string} What it printed.
 */
function inventory(...args) {
	const run = spawnSync(process.execPath, [TOOL, ...args], { cwd: ROOT, encoding: 'utf8' });
	assert.equal(run.status, 0, `the inventory failed:\n${run.stderr}`);
	return run.stdout;
}

assert.match(inventory('--self-test'), /self-test: OK/);
const summary = inventory();
const total = Number(/^(\d+) occurrences in \d+ files\.$/m.exec(summary)?.[1]);
assert.ok(total > 0, `the inventory read no occurrence:\n${summary}`);
const counted = [...summary.matchAll(/^ {2}\w+: (\d+)$/gm)].reduce(
	(sum, [, count]) => sum + Number(count),
	0
);
assert.equal(counted, total, 'every occurrence is counted in exactly one class');

// A folder that moved left its rule behind and its names without their reason to
// stay: a rule that protects a user's machine must still find what it protects.
const raw = readRules(ROOT);
const { by_rule: found } = summarize(compileRules(raw), ROOT);
assert.deepEqual(
	raw.rules.filter((rule) => rule.defer && !found[rule.id]).map((rule) => rule.id),
	[],
	'these rules match nothing any more: their paths or their names moved'
);

// A tracked copy of a file counts nothing: its source already did.
const read = new Set();
scan(compileRules({ ...raw, rules: [] }), (hit) => read.add(hit.file), ROOT);
const copied = [...mountOutputs('sources'), ...mountOutputs('generated'), ...mirrorOutputs()];
assert.ok(copied.length > 0 && read.size > 0);
assert.deepEqual(
	copied.filter((file) => read.has(file)),
	[]
);

// What the sentence is about decides, and the words around the name say it.
const LAYOUT = products.name('layout', 'display');
const { rules } = compileRules(raw);
const about = (sentence) => {
	const rule = classify(rules, occurrences('any/note.md', sentence)[0]);
	return rule.deferred ? 'kept' : rule.class;
};
assert.equal(about(`Quit ${LAYOUT} and open it again.`), 'app');
assert.equal(about(`The home row of ${LAYOUT} is its vowels.`), 'layout');
assert.equal(about(`a game that has the installed ${LAYOUT} layout`), 'layout');
assert.equal(about(`The GitHub owner and repository of ${LAYOUT} live in one file.`), 'repo');
assert.equal(about(`"^${LAYOUT.toLowerCase()}_[a-z0-9_]+_$"`), 'kept');
// The name of an HTTP header has no letter case, and one test writes it in mixed case.
for (const header of [`X-${LAYOUT}-Native-Proof`, `x-${LAYOUT.toLowerCase()}-NATIVE-proof`])
	assert.equal(about(`headers = [("${header}", proof)]`), 'kept', header);
console.log(`product-name inventory: OK (${total} occurrences classified)`);
