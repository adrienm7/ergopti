// tools/test/test-commit-identity.cjs

/**
 * ==============================================================================
 * MODULE: Commit Identity Gate Regression
 * DESCRIPTION:
 * Builds a throwaway repository and proves the gate refuses an AI assistant
 * author or committer and an AI attribution trailer, in both the pending
 * (hook) and range (CI) modes, while the maintainer's identity passes.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const assert = require('node:assert/strict');
const { spawnSync, execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const GATE = path.resolve(__dirname, '..', 'lint', 'check-commit-identity.cjs');
const MAINTAINER = { name: 'Maintainer Example', email: 'maintainer@example.org' };
const ASSISTANT = { name: 'Claude', email: 'noreply@anthropic.com' };

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'commit-identity-'));

/**
 * Builds the environment for one identity, isolated from the host's Git config.
 * @param {{ name: string, email: string }} author Author identity.
 * @param {{ name: string, email: string }} committer Committer identity.
 * @returns {NodeJS.ProcessEnv} Environment.
 */
function identityEnv(author, committer) {
	return {
		...process.env,
		GIT_CONFIG_GLOBAL: path.join(root, 'empty-gitconfig'),
		GIT_CONFIG_NOSYSTEM: '1',
		GIT_AUTHOR_NAME: author.name,
		GIT_AUTHOR_EMAIL: author.email,
		GIT_COMMITTER_NAME: committer.name,
		GIT_COMMITTER_EMAIL: committer.email
	};
}

/**
 * Makes one empty commit and returns its id.
 * @param {string} message Commit message.
 * @param {{ name: string, email: string }} author Author identity.
 * @param {{ name: string, email: string }} committer Committer identity.
 * @returns {string} Commit id.
 */
function commit(message, author, committer) {
	const env = identityEnv(author, committer);
	execFileSync('git', ['commit', '--allow-empty', '--no-verify', '-q', '-m', message], {
		cwd: root,
		env
	});
	return execFileSync('git', ['rev-parse', 'HEAD'], { cwd: root, env, encoding: 'utf8' }).trim();
}

/**
 * Runs the gate and returns its exit status.
 * @param {string[]} args Gate arguments.
 * @param {NodeJS.ProcessEnv} env Environment.
 * @returns {number} Exit status.
 */
function gate(args, env) {
	return spawnSync(process.execPath, [GATE, ...args], { cwd: root, env, encoding: 'utf8' }).status;
}

try {
	fs.writeFileSync(path.join(root, 'empty-gitconfig'), '');
	const clean = identityEnv(MAINTAINER, MAINTAINER);
	execFileSync('git', ['init', '-q'], { cwd: root, env: clean });
	const base = commit('chore: base', MAINTAINER, MAINTAINER);
	const good = commit('feat: maintainer work', MAINTAINER, MAINTAINER);
	assert.equal(
		gate(['--range', `${base}..${good}`], clean),
		0,
		'the maintainer identity must pass'
	);

	const badAuthor = commit('feat: assistant author', ASSISTANT, MAINTAINER);
	assert.equal(
		gate(['--range', `${good}..${badAuthor}`], clean),
		1,
		'an assistant author must be refused'
	);
	const badCommitter = commit('feat: assistant committer', MAINTAINER, ASSISTANT);
	assert.equal(
		gate(['--range', `${badAuthor}..${badCommitter}`], clean),
		1,
		'an assistant committer must be refused'
	);
	const trailer = commit(
		'feat: trailer\n\nCo-Authored-By: Claude <noreply@anthropic.com>',
		MAINTAINER,
		MAINTAINER
	);
	assert.equal(
		gate(['--range', `${badCommitter}..${trailer}`], clean),
		1,
		'an attribution trailer must be refused'
	);
	const session = commit(
		'feat: session\n\nClaude-Session: https://claude.ai/code/x',
		MAINTAINER,
		MAINTAINER
	);
	assert.equal(
		gate(['--range', `${trailer}..${session}`], clean),
		1,
		'a session trailer must be refused'
	);

	// A fixture identity leaked from a test (2026-12-16) is refused, in a range
	// and pending alike; only the seven listed dev commits are exempt.
	const FIXTURE = { name: 'Commit fixture', email: 'fixture@example.invalid' };
	const leaked = commit('feat: leaked fixture identity', MAINTAINER, FIXTURE);
	assert.equal(
		gate(['--range', `${session}..${leaked}`], clean),
		1,
		'a fixture committer outside the exception list must be refused'
	);
	const { isExempt, FIXTURE_EXEMPT, refuseIdentity } = require(GATE);
	const listed = [
		'3528c69355b434a595515da01c2c67aa22e9a9ce',
		'a1697ea6e537646cd8f4ab315d93ca7af09a615b',
		'ecbed42921452bf58f02ce2a3ac0b9ccac9c49ad',
		'686ac6f567911ffbd9d4efb1d1f5aa58c55af8ae',
		'88b98560940ec90ef3490749917644747f2b506e',
		'fc56362d873b40d4130d5889444df539738952ce',
		'66809f67657abd40be31c95163475cc5a4c706a5'
	];
	assert.deepEqual(
		[...FIXTURE_EXEMPT].sort(),
		[...listed].sort(),
		'the exception names exactly the seven commits'
	);
	const fixtureRefusal = refuseIdentity('committer', FIXTURE.name, FIXTURE.email);
	assert.ok(fixtureRefusal, 'a fixture identity is refused');
	for (const sha of listed)
		assert.ok(isExempt(sha, fixtureRefusal), `${sha.slice(0, 10)} is exempt`);
	assert.equal(isExempt(leaked, fixtureRefusal), false, 'another commit is not exempt');
	assert.equal(isExempt(listed[0].slice(0, 10), fixtureRefusal), false, 'a short id is not exempt');
	assert.equal(
		isExempt(listed[0], refuseIdentity('author', ASSISTANT.name, ASSISTANT.email)),
		false,
		'a listed commit is not exempt from the assistant refusal'
	);
	assert.equal(
		gate(['--pending'], identityEnv(MAINTAINER, FIXTURE)),
		1,
		'a pending fixture committer is refused'
	);

	const messageFile = path.join(root, 'MSG');
	fs.writeFileSync(messageFile, 'feat: pending\n');
	assert.equal(gate(['--pending', messageFile], clean), 0, 'a pending maintainer commit must pass');
	assert.equal(
		gate(['--pending', messageFile], identityEnv(ASSISTANT, MAINTAINER)),
		1,
		'a pending assistant author must be refused'
	);
	assert.equal(
		gate(['--pending', messageFile], identityEnv(MAINTAINER, ASSISTANT)),
		1,
		'a pending assistant committer must be refused'
	);
	fs.writeFileSync(
		messageFile,
		'feat: pending\n\nCo-Authored-By: Claude Opus <noreply@anthropic.com>\n'
	);
	assert.equal(
		gate(['--pending', messageFile], clean),
		1,
		'a pending attribution trailer must be refused'
	);
	// What the developer reads: who is refused, in which commit, and why.
	const said = (args, env) => {
		const run = spawnSync(process.execPath, [GATE, ...args], { cwd: root, env, encoding: 'utf8' });
		return { status: run.status, stdout: run.stdout, stderr: run.stderr };
	};
	const report = (...refusals) =>
		[
			'check-commit-identity: refused.',
			...refusals.map((refusal) => `  ${refusal}`),
			"Commit in the maintainer's name (git config user.name / user.email) without AI trailers,",
			'with scopes from the closed list (npm run lint:commit-scopes -- --list).',
			''
		].join('\n');
	const refusedAs = (role, { name, email }, kind = 'an AI assistant identity') =>
		`${role} « ${name} <${email}> » is ${kind}`;
	const short = (sha) => sha.slice(0, 10);

	assert.deepEqual(said(['--range', `${base}..${good}`], clean), {
		status: 0,
		stdout: 'check-commit-identity: OK (--range).\n',
		stderr: ''
	});
	const named = { name: 'claude', email: 'someone@example.org' };
	const mailed = { name: 'Somebody', email: 'bot@Anthropic.com' };
	const byName = commit('feat: by name', named, MAINTAINER);
	const byMail = commit('feat: by address', MAINTAINER, mailed);
	// Long enough to need more than a few hundred bytes of log.
	const scoped = commit(`fix(zz-nowhere): x\n\n${'detail '.repeat(200)}`, MAINTAINER, MAINTAINER);
	const mixed = said(['--range', `${leaked}..${scoped}`], clean);
	assert.equal(mixed.status, 1);
	assert.equal(mixed.stdout, '');
	assert.ok(
		mixed.stderr.startsWith(
			[
				'check-commit-identity: refused.',
				`  ${short(byMail)}: ${refusedAs('committer', mailed)}`,
				`  ${short(byName)}: ${refusedAs('author', named)}`,
				`  ${short(scoped)} « fix(zz-nowhere): x »: unknown scope « zz-nowhere »`,
				''
			].join('\n')
		),
		mixed.stderr
	);
	const signed = commit('feat: signed\n\n  Claude-Session: x  ', MAINTAINER, MAINTAINER);
	assert.equal(
		said(['--range', `${scoped}..${signed}`], clean).stderr,
		report(`${short(signed)}: message carries an AI attribution trailer: « Claude-Session: »`)
	);

	assert.deepEqual(said(['--pending'], clean), {
		status: 0,
		stdout: 'check-commit-identity: OK (--pending).\n',
		stderr: ''
	});
	assert.equal(
		said(['--pending'], identityEnv(ASSISTANT, ASSISTANT)).stderr,
		report(refusedAs('author', ASSISTANT), refusedAs('committer', ASSISTANT))
	);
	// Comment lines are Git's, and the subject is the first line that says something.
	const comments = '# Co-Authored-By: Claude\n#fix(zz-comment): x\n\n  \n';
	fs.writeFileSync(messageFile, `${comments}fix(zz-nowhere): x\n\nfix(zz-body): y\n`);
	const pending = said(['--pending', messageFile], clean);
	assert.equal(pending.status, 1);
	assert.ok(
		pending.stderr.startsWith(
			'check-commit-identity: refused.\n' +
				'  pending « fix(zz-nowhere): x »: unknown scope « zz-nowhere »\n'
		),
		pending.stderr
	);
	assert.doesNotMatch(pending.stderr, /zz-comment|zz-body|attribution/);
	fs.writeFileSync(messageFile, '# only comments\n');
	assert.equal(said(['--pending', messageFile], clean).status, 0);

	for (const args of [[], ['--range'], ['--bogus', 'x']]) {
		const run = said(args, clean);
		assert.equal(run.status, 1, args.join(' '));
		assert.match(
			run.stderr,
			/Error: usage: check-commit-identity\.cjs --pending \[message-file\] \| --range <base>\.\.<head>/
		);
	}
	const { parseIdent } = require(GATE);
	assert.deepEqual(parseIdent('A Name <a@b.c> 1 +0000'), { name: 'A Name', email: 'a@b.c' });
	assert.throws(
		() => parseIdent('no address'),
		/^Error: check-commit-identity: unparsable identity « no address »$/
	);
	console.log('PASS commit identity gate refuses assistant identities and attribution trailers');
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
