// tools/test/mutation/tools/maintainer-moves/rename-hotstring-cases.test.js

/**
 * ==============================================================================
 * MODULE: Rename Of The Hotstring Case Tables Tests
 * DESCRIPTION:
 * maintainer/rename-hotstring-cases.cjs on a planted repository: which names it
 * rewrites, which it leaves to another folder's table, what a dry run changes,
 * and what it refuses. Goes with the script once the rename has landed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import isolated from '../../../lib/isolated-git-env.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const SCRIPT = repoPaths.abs('tools.maintainer', 'rename-hotstring-cases.cjs');
const TABLES = repoPaths.rel('hotstrings', 'tests', 'common', 'unit');
const REPORT = repoPaths.rel('docs.audits', 'old.md');
const PATTERN = String.raw`/(?:^|\/)(?:test_vectors|[^/]*_vectors)\.(?:json|toml)$/`;
const OWNER = '-- the table time_gate_vectors.json\n';
const sha256 = (text) => crypto.createHash('sha256').update(text).digest('hex');

const FILES = {
	[`${TABLES}/collision_priority_vectors.json`]: '{}\n',
	[`${TABLES}/time_gate_vectors.json`]: '{}\n',
	[`${TABLES}/vectors.json`]: '{}\n',
	[`${TABLES}/family_samples.json`]: '{}\n',
	'other/tap_hold/vectors.json': '{}\n',
	'owner.lua': OWNER,
	'review.json': `{ "sha256": "${sha256(OWNER)}" }\n`,
	'gate.txt': `${PATTERN}\n`,
	'alone.lua': '-- hotstrings/tests/common/unit/vectors.json, then vectors.json\n',
	'both.lua':
		'-- tests/common/unit/vectors.json, tap_hold/vectors.json, my_time_gate_vectors.json, time_gate_vectors\n',
	'README.md': 'time_gate_vectors.json\n',
	'README.fr.md': 'Le tableau : ',
	[REPORT]: 'time_gate_vectors.json\n'
};

/** A committed repository holding a copy of the script. */
function plant(t, files = FILES) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'rename-cases-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const write = (file, text) => {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), text);
	};
	for (const [file, text] of Object.entries(files)) write(file, text);
	write('scripts/rename-hotstring-cases.cjs', fs.readFileSync(SCRIPT, 'utf8'));
	// The script formats what it rewrites with the repository's own formatter.
	write('node_modules/prettier/package.json', '{ "name": "prettier" }');
	write('node_modules/prettier/bin/prettier.cjs', '');
	// Its own tests hold the prints of the translations: here, which texts reach them.
	write(
		'lib/translation-prints.cjs',
		`exports.restampTranslations = (texts, originals) =>
			texts.set('README.fr.md', texts.get('README.fr.md') + (originals.get('README.md') !== texts.get('README.md')));`
	);
	write('.gitignore', 'node_modules\n');
	const env = isolated.isolatedGitEnv();
	const git = (...args) => execFileSync('git', args, { cwd: root, env, encoding: 'utf8' });
	git('init', '-q');
	git('add', '.');
	git('-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-q', '-m', 'x', '--no-verify');
	const run = (...args) =>
		spawnSync(process.execPath, ['scripts/rename-hotstring-cases.cjs', ...args], {
			cwd: root,
			env,
			encoding: 'utf8'
		});
	const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');
	return { git, run, read, write };
}

test('a dry run writes the move list only', (t) => {
	const repo = plant(t);
	const { status, stdout, stderr } = repo.run();
	assert.equal(status, 0, stderr);
	assert.match(stdout, /3 table\(s\) to rename/);
	assert.equal(repo.git('diff', '--name-only'), '');
	assert.equal(
		repo.read('scripts/rename-hotstring-cases.moves.tsv'),
		['collision_priority_vectors', 'time_gate_vectors', 'vectors']
			.map((name) => {
				const to = name === 'vectors' ? 'matcher' : name.replace('_vectors', '');
				return `${name}.json\t${to}.cases.json\n`;
			})
			.join('')
	);
});

test('the tables and their names change, the other folders do not', (t) => {
	const repo = plant(t);
	const { status, stderr } = repo.run('--apply');
	assert.equal(status, 0, stderr);
	for (const name of ['collision_priority', 'time_gate', 'matcher'])
		assert.equal(repo.read(`${TABLES}/${name}.cases.json`), '{}\n');
	for (const kept of [`${TABLES}/family_samples.json`, 'other/tap_hold/vectors.json'])
		assert.equal(repo.read(kept), '{}\n');
	assert.equal(
		repo.read('alone.lua'),
		'-- hotstrings/tests/common/unit/matcher.cases.json, then matcher.cases.json\n'
	);
	assert.equal(
		repo.read('both.lua'),
		'-- tests/common/unit/matcher.cases.json, tap_hold/vectors.json, my_time_gate_vectors.json, time_gate_vectors\n'
	);
	assert.equal(repo.read(REPORT), 'time_gate_vectors.json\n');
	assert.equal(repo.read('README.fr.md'), 'Le tableau : true');
	assert.equal(repo.read('review.json'), `{ "sha256": "${sha256(repo.read('owner.lua'))}" }\n`);
	assert.match(repo.read('gate.txt'), /\[\^\/\]\*\\\.cases/);
});

test('a second run finds nothing, and changes of its own are refused', (t) => {
	const repo = plant(t);
	assert.equal(repo.run('--apply').status, 0);
	assert.match(repo.run('--apply').stderr, /changes of its own/);
	repo.git('-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qam', 'y', '--no-verify');
	assert.match(repo.run('--apply').stdout, /it is done/);
});

test('an unknown option, a taken name and a lost gate are refused', (t) => {
	assert.match(plant(t).run('--aply').stderr, /only option/);
	const taken = plant(t, { ...FILES, [`${TABLES}/time_gate.cases.json`]: '{}\n' });
	assert.match(taken.run().stderr, /exists already/);
	assert.match(plant(t, { ...FILES, 'gate.txt': '\n' }).run().stderr, /is in 0 file/);
});
