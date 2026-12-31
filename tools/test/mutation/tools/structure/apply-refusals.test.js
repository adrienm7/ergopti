// tools/test/mutation/tools/structure/apply-refusals.test.js

/**
 * ==============================================================================
 * MODULE: What Stops A Step
 * DESCRIPTION:
 * A step that cannot be applied whole is not applied at all: every refusal says
 * what to settle first and leaves the tree as it was. The check of the whole
 * sequence finds the same refusals before the first step.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { matching } from '../../../../lib/path_pattern.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { NOTES, at, plantDrivers } from '../lib/structure-drivers.cjs';
import { STRUCTURE } from '../lib/structure-tree.cjs';

const { rel } = repoPaths;

/** Expects a step to be refused with nothing changed. */
function refused(repo, args, message, phase = '2') {
	const before = repo.git('status', '--porcelain');
	const run = repo.apply(args, phase);
	assert.equal(run.status, 1, run.stdout);
	assert.match(run.stderr, message);
	assert.equal(repo.git('status', '--porcelain'), before);
	return run;
}

test('an unknown step, or an apply without the go, is refused', (t) => {
	const repo = plantDrivers(t);
	refused(repo, ['zzz'], /no step named zzz; run --list/);
	refused(repo, ['S99', '--apply'], /no step named S99/);
	const go = /refusing --apply: phase 2 of the structure plan needs ERGOPTI_STRUCTURE_PHASE=2/;
	for (const phase of ['', '1']) refused(repo, ['core/logger', '--apply'], go, phase);
});

test('a local change in a file of the step is named and refused, any other is not', (t) => {
	const repo = plantDrivers(t);
	repo.write(at('linux/infra/crypto.lua'), 'mine\n');
	assert.doesNotMatch(repo.apply(['core/logger']).stdout, /local changes/);
	repo.write(NOTES, `${repo.read(NOTES)}mine\n`);
	const dry = repo.apply(['core/logger']);
	assert.equal(dry.status, 0);
	assert.match(
		dry.stdout,
		matching`\n {2}1 touched path\(s\) have local changes:\n {4} M {docs}/notes\.md\n`
	);
	refused(repo, ['core/logger', '--apply'], /commit or set aside the local changes above first/);
	repo.git('checkout', '-q', '--', NOTES);
	assert.equal(repo.apply(['core/logger', '--apply']).status, 0);
});

test('a module that would answer the name of a shared one is refused', (t) => {
	const repo = plantDrivers(t, { [at('common/core/logger/logger.lua')]: 'return 1\n' });
	const said =
		/\n {2}collision: core\.logger\.logger would be answered by linux\/core\/logger\/logger\.lua and by common\/lua — retire or rename the shim in this step\n/;
	assert.match(repo.apply(['core/logger']).stdout, said);
	refused(repo, ['core/logger', '--apply'], /resolve the Lua module collisions above first/);
	assert.doesNotMatch(repo.apply(['core']).stdout, /collision/, 'another step creates none');
});

const SITE = 'require("infra." .. name)\n';

test('a reference no rule can spell is refused before anything is written', (t) => {
	const repo = plantDrivers(t, { [at('linux/main.lua')]: `require("infra.logger")\n${SITE}` });
	const run = refused(
		repo,
		['core/logger', '--apply'],
		/1 refused reference\(s\), nothing changed:/
	);
	assert.match(run.stderr, /linux\/main\.lua: infra\. \(unlisted runtime prefix\)/);
});

test('the check of the whole sequence says each step, then that it can run', (t) => {
	const repo = plantDrivers(t, { [at('linux/modules/old/README.md')]: 'old\n' });
	const run = repo.apply(['--check-all']);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(
		run.stdout,
		[
			'step\tfeature\tmoves\trenames\trewrites\treview\trefused',
			'S01\tcommon\t2\t0\t0\t0\t0',
			'S02\tcore\t1\t0\t0\t0\t0',
			'S03\tcore/logger\t4\t0\t7\t0\t0',
			'S04\tmodules\t1\t0\t0\t0\t0',
			'',
			'[OK] 4 steps, 8 references: the sequence runs without design work.',
			''
		].join('\n')
	);
	assert.equal(repo.git('status', '--porcelain'), '');
});

test('the check counts what is renamed and what a reader has to look at', (t) => {
	const module = 'linux/modules/metrics';
	const files = ['metrics_store', 'raw_x', 'raw_y', 'deep/other'];
	const repo = plantDrivers(t, {
		...Object.fromEntries(files.map((name) => [at(`${module}/${name}.lua`), 'return 1\n'])),
		[rel('docs', 'more.md')]: `In ${at(module)} here.\n`,
		[rel('tools', 'x.cjs')]: `walk('${at(module)}');\n`
	});
	// Two files change their name; the tool walks a folder that splits in two.
	assert.match(repo.apply(['--check-all']).stdout, /^S04\tmetrics\t4\t2\t2\t1\t0$/m);
});

test('the check lists what would stop a step, twenty of a kind at most', (t) => {
	const sites = Object.fromEntries(
		Array.from({ length: 22 }, (_, i) => [at(`linux/zzz/f${i}.lua`), SITE])
	);
	const walks = Object.fromEntries(
		Array.from({ length: 22 }, (_, i) => [
			rel('tools', `w${i}.cjs`),
			`walk('${at('linux/infra')}');\n`
		])
	);
	const repo = plantDrivers(t, { ...sites, ...walks, [at('linux/infra/llm_x.lua')]: 'return 1\n' });
	repo.write(NOTES, `${repo.read(NOTES)}mine\n`);
	const run = repo.apply(['--check-all']);
	assert.equal(run.status, 1);
	const said = run.stderr.split('\n  - ');
	const step = said.filter((line) =>
		matching` dir-split {tools}/w\d+\.cjs: .*linux/infra \(split\)`.test(line)
	);
	assert.equal(step.length, 20);
	assert.equal(said.filter((line) => /^S\d\d \S+: 2 more refusal\(s\)$/.test(line)).length, 1);
	const loose = said.filter((line) => /^no step: lua-prefix-split .*f\d+\.lua: infra\./.test(line));
	assert.equal(loose.length, 20);
	assert.equal(said[1], `1 touched file(s) have local changes: ${NOTES}`);
	assert.equal(said[0], `\n[REFUSED] ${said.length - 1} problem(s):`);
	assert.doesNotMatch(run.stdout, /\[OK\]/);
});

test('the check says how many refusals it leaves out, and only then', (t) => {
	for (const [count, more] of [
		[20, null],
		[21, /^S\d\d \S+: 1 more refusal\(s\)$/m]
	]) {
		const walks = Array.from({ length: count }, (_, i) => [
			rel('tools', `w${i}.cjs`),
			`walk('${at('linux/infra')}');\n`
		]);
		const repo = plantDrivers(t, {
			...Object.fromEntries(walks),
			[at('linux/infra/llm_x.lua')]: 'return 1\n'
		});
		const said = repo.apply(['--check-all']).stderr.replaceAll('  - ', '');
		if (more) assert.match(said, more);
		else assert.doesNotMatch(said, /more refusal/);
	}
});

test('a stray file on a place the step needs is a local change too', (t) => {
	const repo = plantDrivers(t);
	repo.write(at('linux/core/logger/logger.lua'), 'mine\n');
	const run = repo.apply(['--check-all']);
	assert.equal(run.status, 1);
	assert.match(
		run.stderr,
		/1 touched file\(s\) have local changes: .*linux\/core\/logger\/logger\.lua/
	);
	refused(repo, ['core/logger', '--apply'], /commit or set aside the local changes above first/);
});

test('rules that would move a file twice are refused by the check', (t) => {
	const rules = rel('docs', 'design', 'structure-plan', '2026-11', 'rules.json');
	const repo = plantDrivers(t, {
		[at('linux/infra/odd/a.lua')]: 'return 1\n',
		[at('linux/infra/odd/b.lua')]: 'return 1\n',
		[at('linux/adapters/notifier.lua')]: 'return 1\n',
		[at('linux/adapters/power_source.lua')]: 'return 1\n'
	});
	// platform/strange/ is no domain: the next pass would send it to platform/system/.
	const tables = JSON.parse(repo.read(rules));
	tables.aliases.odd = 'platform/strange';
	repo.write(rules, JSON.stringify(tables));
	repo.commit('odd rule');
	const run = repo.apply(['--check-all']);
	assert.equal(run.status, 1);
	assert.equal(
		run.stderr,
		'\n[REFUSED] 1 problem(s):\n  - 2 path(s) the rules would move a second time, ' +
			'e.g. linux/platform/system/notifier.lua -> linux/platform/notifier.lua\n'
	);
});

test('a shared module that takes the name a driver still holds is refused too', (t) => {
	const text = 'core/text/engine';
	const repo = plantDrivers(t, {
		[at(`linux/${text}/text_json.lua`)]: 'return 1\n',
		[at(`linux/${text}/other.lua`)]: 'return 1\n',
		[at('linux/core/text/ui/a.lua')]: 'return 1\n',
		[at('linux/core/text/ui/b.lua')]: 'return 1\n',
		[at('common/core/text/data/a.json')]: '{}\n',
		[at('common/core/text/data/b.json')]: '{}\n',
		[at('common/lua/text_json.lua')]: 'return 1\n',
		[at('common/lua/json.lua')]: 'return 1\n'
	});
	const said = /collision: core\.text\.engine\.text_json would be answered by linux\/core/;
	assert.match(repo.apply(['common']).stdout, said);
	refused(repo, ['common', '--apply'], /resolve the Lua module collisions above first/);
	// The collision stands between two other files: this step makes none.
	repo.move(at('common/lua/text_json.lua'), at(`common/${text}/text_json.lua`));
	repo.move(at('common/lua/json.lua'), at(`common/${text}/json.lua`));
	repo.commit('shared first');
	assert.doesNotMatch(repo.apply(['core/logger']).stdout, /collision/);
});

test('a long list of changed files is read whole', (t) => {
	const names = Array.from({ length: 90 }, (_, i) => `log_${'x'.repeat(170)}${i}.lua`);
	const repo = plantDrivers(
		t,
		Object.fromEntries(names.map((name) => [at(`linux/infra/${name}`), 'return 1\n']))
	);
	for (const name of names) repo.write(at(`linux/infra/${name}`), 'return 2\n');
	const said = repo.apply(['core/logger']).stdout.split('\n');
	const changed = said.filter((line) => /^ {4} M \S+$/.test(line)).map((line) => line.trim());
	assert.deepEqual(changed.sort(), names.map((name) => `M ${at(`linux/infra/${name}`)}`).sort());
	assert.ok(said.includes('  90 touched path(s) have local changes:'));
});

test('the check names the first five changed files a step would touch', (t) => {
	const repo = plantDrivers(t);
	repo.write('stray.txt', 'x\n');
	for (const file of ['linux/main.lua', 'linux/infra/logger.lua', 'linux/infra/crypto.lua'])
		repo.write(at(file), `${repo.read(at(file))}-- mine\n`);
	for (const file of ['windows/Main.ahk', 'windows/infra/logger.ahk', 'windows/infra/log_sink.ahk'])
		repo.write(at(file), `${repo.read(at(file))}; mine\n`);
	const run = repo.apply(['--check-all']);
	assert.equal(run.status, 1);
	const [, listed] = run.stderr.match(/6 touched file\(s\) have local changes: (.+)/);
	assert.equal(listed.split(', ').length, 5);
	assert.doesNotMatch(listed, /stray/);
});

test('a marker the step cannot write is refused before anything moves', (t) => {
	const files = ['metadata.json', 'b.js'].map((name) => at(`linux/desktop_focus/gnome/${name}`));
	const moved = Object.fromEntries(files.map((file) => [file, '{}\n']));
	const marker = 'macos/platform/desktop_focus/README.md';
	const taken = plantDrivers(t, { ...moved, [at(marker)]: 'mine\n' });
	const overwrite = new RegExp(`platform marker would overwrite ${at(marker)}`);
	refused(taken, ['platform', '--apply'], overwrite);
	const lost = plantDrivers(t, moved);
	lost.git('rm', '-q', `${STRUCTURE}/markers/${marker}`);
	lost.commit('lost');
	refused(lost, ['platform', '--apply'], /platform marker source missing: .*macos.*README\.md/);
});
