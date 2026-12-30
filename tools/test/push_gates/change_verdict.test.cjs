// tools/test/push_gates/change_verdict.test.cjs

/**
 * ==============================================================================
 * MODULE: Change Verdict Units
 * DESCRIPTION:
 * Holds what a red Lua file is asked and called, and where the base of a change is
 * checked out. The general part has its tests in the check runner.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { writeJournal } = require('../lib/journal-fixture.cjs');
const Verdict = require('../lib/change-verdict.cjs');
const { UNNAMED } = require('../lib/lua-shards.cjs');
const { privateRepository } = require('./helpers/private_repository.cjs');

/** The verdict of one Lua run, with the questions its base was asked. */
async function lua(shards, alone, answer) {
	let asked = null;
	const verdict = await Verdict.classifyLuaFiles({
		shards,
		redAlone: async () => new Map(Object.entries(alone)),
		baseline: async (questions) => {
			asked = questions;
			return questions.map(answer);
		}
	});
	return { verdict, asked };
}

test('a Lua file is asked alone for what fails alone, and after its shard for the rest', async () => {
	const shards = [
		{
			files: ['a.lua', 'b.lua', 'c.lua'],
			red: ['b.lua', 'c.lua'],
			names: { 'b.lua': ['one', 'two', 'three', UNNAMED] }
		},
		{ files: ['d.lua'], red: ['d.lua'], names: { 'd.lua': ['four'] } }
	];
	const { verdict, asked } = await lua(
		shards,
		{ 'b.lua': ['one'], 'd.lua': ['four'] },
		({ names, file }) =>
			file === 'd.lua'
				? { red: ['four'], unknown: false }
				: { red: names, unknown: names.includes('two') || names.includes(UNNAMED) }
	);
	assert.deepEqual(asked, [
		{ file: 'b.lua', files: ['b.lua'], names: ['one'], alone: true },
		{ file: 'b.lua', files: ['a.lua', 'b.lua'], names: ['two', 'three'], alone: false },
		{ file: 'c.lua', files: ['a.lua', 'b.lua', 'c.lua'], names: [UNNAMED], alone: false },
		{ file: 'd.lua', files: ['d.lua'], names: ['four'], alone: true }
	]);
	assert.deepEqual(verdict, {
		environment: [],
		passedAlone: [],
		preExisting: ['d.lua'],
		blocking: [
			'b.lua (green alone, red after the files of its shard) — two; three',
			`c.lua (green alone, red after the files of its shard) — ${UNNAMED}`
		]
	});
	const plain = await lua(shards.slice(1), { 'd.lua': ['four'] }, () => ({
		red: [],
		unknown: false
	}));
	assert.deepEqual(plain.verdict.blocking, ['d.lua — four']);
	await assert.rejects(lua([{ files: ['a'], red: [] }], {}, assert.fail), {
		message: 'classifyLuaFiles needs at least one red file'
	});
});

test('the red checks of a folder are those its journals do not call passed', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-journals-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	writeJournal(path.join(folder, 'runner'));
	assert.deepEqual(Verdict.redChecksFromJournals(folder), ['red', 'killed']);
});

/** A repository with dependencies of its own, and its base worktree. */
function basedOn(t) {
	const repo = privateRepository(t);
	const base = repo.commit({ 'a.txt': 'base', '.gitignore': 'node_modules\n.claude\n' });
	repo.commit({ 'a.txt': 'change' });
	repo.write({ 'node_modules/shared/index.js': 'x' });
	return { repo, base };
}

test('the base is checked out beside the checkouts, with the shared dependencies', (t) => {
	const { repo, base } = basedOn(t);
	const { root, dispose } = Verdict.createBaseWorktree(repo.root, base);
	assert.equal(path.dirname(root), path.join(repo.root, '.claude', 'worktrees'));
	assert.equal(fs.readFileSync(path.join(root, 'a.txt'), 'utf8'), 'base');
	assert.equal(fs.existsSync(path.join(root, 'node_modules', 'shared', 'index.js')), true);
	assert.equal(fs.lstatSync(path.join(root, 'node_modules')).isSymbolicLink(), true);
	dispose();
	assert.equal(fs.existsSync(root), false);
	assert.equal(fs.existsSync(path.join(repo.root, 'node_modules', 'shared', 'index.js')), true);
	assert.equal(repo.git('worktree', 'list').split('\n').length, 1);
});
