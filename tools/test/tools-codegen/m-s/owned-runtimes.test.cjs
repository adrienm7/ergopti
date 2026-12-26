// tools/test/tools-codegen/m-s/owned-runtimes.test.cjs

/**
 * ==============================================================================
 * MODULE: Owned Runtimes Table Command Behaviour
 * DESCRIPTION:
 * The command that writes the document's tables from the registry: it writes a
 * stale document, leaves a current one, and with --check reports without
 * writing. A copy runs on a one-row registry in a temporary tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const test = require('node:test');
const { makeTree } = require('../helpers/script-tree-glossary.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/network/codegen-owned-runtimes.cjs`;
const tree = makeTree([SCRIPT]);
test.after(() => tree.remove());
const repoPaths = tree.require(`${repoPath('{tools.lib}')}/repo-paths.cjs`);
const DOC = repoPaths.rel('ergoptia.docs', 'design/owned-runtimes.md');
const REGISTRY = `${repoPath('{ergoptia.shared}')}/core/network/data/owned_runtimes.json`;

const row = (os) => ({
	os,
	tool: `tool-${os}`,
	programs: [],
	used_for: 'u',
	today: 't',
	current_class: 'c',
	version_needed: 'v',
	if_missing: 'i',
	pin_possible: 'p',
	decision: 'd',
	decision_text: 'x',
	alternative: null,
	status: 's'
});
tree.write(REGISTRY, {
	version: 1,
	decision_classes: { d: { label: 'Owned' } },
	current_classes: { c: {} },
	statuses: { s: { label: 'Done', follow_up: true } },
	rows: ['macos', 'linux', 'windows'].map(row)
});

const region = (name) =>
	`<!-- BEGIN GENERATED ${name}: ${SCRIPT}; do not edit -->\nold\n<!-- END GENERATED ${name} -->\n`;
const stale = `intro\n${['headline', 'macos', 'linux', 'windows'].map(region).join('')}outro\n`;
const run = (args) => tree.run(SCRIPT, args);
// The command names the document relative to where it runs: the tree root.
const NAME = DOC;

test('--check reports a stale document, fails and leaves it', () => {
	tree.write(DOC, stale);
	const result = run(['--check']);
	assert.equal(result.status, 1);
	assert.equal(result.stderr, `${NAME} is stale: run node ${SCRIPT}\n`);
	assert.equal(tree.read(DOC), stale);
});

test('the command writes the tables, then reports the document as current', () => {
	tree.write(DOC, stale);
	const first = run();
	assert.equal(first.status, 0, first.stderr);
	assert.equal(first.stdout, `Wrote ${NAME}.\n`);
	const written = tree.read(DOC);
	assert.ok(written.startsWith('intro\n') && written.endsWith('outro\n'));
	assert.ok(!written.includes('\nold\n'));
	assert.match(written, /\| tool-linux \|/);
	const second = run();
	assert.equal(second.stdout, `${NAME} already matches the registry.\n`);
	assert.equal(tree.read(DOC), written);
	const check = run(['--check']);
	assert.equal(check.status, 0);
	assert.equal(check.stdout, `${NAME} is up to date.\n`);
});
