// tools/test/mutation/tools/lib/structure-runner.cjs

/**
 * ==============================================================================
 * MODULE: A Planted Repository For The Structure Step Runner
 * DESCRIPTION:
 * run-phase2.cjs drives eight other commands. Here each one is a stand-in that
 * writes down how it was called and answers what the test planned: a status, an
 * output, files it writes. The runner itself and Git are the real ones.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { rel } = require('../../../../lib/repo-paths.cjs');
const { STRUCTURE, plantTools } = require('./structure-tree.cjs');

// The stand-in of every command: its answers are read in order, the last one is
// repeated, and a command nobody planned succeeds in silence.
const STAND_IN = `'use strict';
const fs = require('node:fs');
const path = require('node:path');
module.exports = (name, args = process.argv.slice(2)) => {
	const git = path.join(__dirname, '.git');
	fs.appendFileSync(path.join(git, 'calls'), JSON.stringify([name, ...args, ...(process.env.ERGOPTI_STRUCTURE_PHASE === '2' ? ['(go)'] : [])]) + '\\n');
	const planned = JSON.parse(fs.readFileSync(path.join(git, 'answers.json'), 'utf8'));
	const answers = planned[name] || [{}];
	const answer = answers.length > 1 ? answers.shift() : answers[0];
	fs.writeFileSync(path.join(git, 'answers.json'), JSON.stringify(planned));
	for (const [file, text] of Object.entries(answer.writes || {}))
		fs.writeFileSync(path.join(__dirname, file), text);
	for (const [option, value] of Object.entries(answer.options || {}))
		fs.writeFileSync(args[args.indexOf(option) + 1], JSON.stringify(value));
	process.stdout.write(answer.out || '');
	process.stderr.write(answer.err || '');
	process.exitCode = answer.status || 0;
};
if (require.main === module) module.exports(process.argv[2], process.argv.slice(3));
`;
const standIn = (name) => `require(require('node:path').resolve('stand-in.cjs'))('${name}');\n`;

// Moves <key>/old to <key>/new: the steps left are the ones whose old file stands.
const APPLY = `'use strict';
const fs = require('node:fs');
const { execFileSync } = require('node:child_process');
module.exports = { pathBatches: (paths) => (paths.length ? [paths] : []) };
if (require.main === module) {
	const args = process.argv.slice(2);
	const keys = ['one', 'two', 'three'];
	if (args[0] === '--list') {
		keys.forEach((key, i) => {
			if (fs.existsSync(key + '/old')) console.log('S0' + (i + 1) + '\\t' + key + '\\t1 move(s)');
		});
	} else {
		const [key] = args;
		if (process.env.ERGOPTI_STRUCTURE_PHASE !== '2') process.exit(9);
		execFileSync('git', ['mv', key + '/old', key + '/new']);
	}
	require(require('node:path').resolve('stand-in.cjs'))(args[0] === '--list' ? 'list' : 'apply');
}
`;

const FILES = {
	'stand-in.cjs': STAND_IN,
	[`${STRUCTURE}/apply-step.cjs`]: APPLY,
	[rel('tools.lint', 'lint-conventions.js')]: standIn('lint'),
	[rel('tools.lint', 'format.cjs')]: standIn('format'),
	[rel('tools.test', 'test-structure-folder-bounds.cjs')]: standIn('bounds'),
	[rel('tools.test', 'test-driver-tree-parity.cjs')]: standIn('parity'),
	[rel('tools.test', 'test-shared-literal-inventory.cjs')]: standIn('literals'),
	'one/old': '1\n',
	'two/old': '2\n',
	'three/old': '3\n',
	'made.txt': 'made\n'
};
// The real module writes the section of the commit; only the command stands in,
// and it does so before the module loads the plan.
const REPIN = (source) =>
	source.replace(
		"'use strict';",
		`'use strict';\nif (require.main === module) return void ${standIn('repin')}`
	);
// npm itself starts slowly: this one goes straight to the script it is asked for.
const NPM = '#!/bin/sh\nexec node stand-in.cjs "$3" "$1" "$2"\n';

const PINS_HOLD = '[repin] 0 file(s) re-pinned.\n';
const APPLIED = 'warming up\nS01 one: 1 move(s)\nS99 later\n';

/**
 * Plants the repository.
 * @param {import('node:test').TestContext} context The running test.
 * @param {Record<string, object[]>} [answers] The planned answers of each command.
 */
function plantRunner(context, answers = {}) {
	const repo = plantTools(context, FILES);
	const repin = `${STRUCTURE}/repin.cjs`;
	repo.write(repin, REPIN(repo.read(repin)));
	repo.commit('stand-ins');
	repo.write('.git/bin/npm', NPM);
	fs.chmodSync(repo.at('.git/bin/npm'), 0o755);
	const PATH = `${repo.at('.git/bin')}${path.delimiter}${process.env.PATH}`;
	repo.git('config', 'user.name', 't');
	repo.git('config', 'user.email', 't@t');
	repo.write('.git/calls', '');
	repo.write(
		'.git/answers.json',
		JSON.stringify({ apply: [{ out: APPLIED }], repin: [{ out: PINS_HOLD }], ...answers })
	);
	const start = (args = [], env = { ERGOPTI_STRUCTURE_PHASE: '2' }) =>
		repo.run('run-phase2.cjs', ['--receipt', '.git/receipt.json', ...args], { ...env, PATH });
	const calls = () =>
		repo
			.read('.git/calls')
			.split('\n')
			.filter(Boolean)
			.map((line) => JSON.parse(line));
	const receipts = () => JSON.parse(repo.read('.git/receipt.json'));
	const subjects = () => repo.git('log', '--format=%s').split('\n').filter(Boolean);
	return { ...repo, start, PATH, calls, receipts, subjects };
}

/** Runs the first two steps with some planned answers and expects the first to stop. */
function stopsAtOne(t, answers, message, more = []) {
	const repo = plantRunner(t, answers);
	const run = repo.start(['--to', 'two', ...more]);
	assert.equal(run.status, 1, run.stdout);
	assert.ok(run.stderr.startsWith('[phase2] stopped at one:\none: '), run.stderr);
	assert.match(run.stderr, message);
	const receipts = repo.receipts();
	assert.equal(receipts.length, 1, 'the next step does not start');
	assert.equal(receipts[0].key, 'one');
	assert.match(receipts[0].error, message);
	assert.ok(Array.isArray(receipts[0].actions), 'the receipt keeps what ran');
	assert.doesNotMatch(repo.git('log', '-1', '--format=%s'), /refactor/, 'nothing is committed');
	return { repo, receipt: receipts[0] };
}

module.exports = { plantRunner, stopsAtOne, PINS_HOLD };
