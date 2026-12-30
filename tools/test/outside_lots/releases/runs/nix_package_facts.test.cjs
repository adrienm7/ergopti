// tools/test/outside_lots/releases/runs/nix_package_facts.test.cjs

/**
 * ==============================================================================
 * MODULE: Nix Package Facts Test
 * DESCRIPTION:
 * The facts the Nix run rests on, read one by one: the certificate it may keep, the
 * files the repository follows, the list Git writes, the package Nix built, a program
 * or a list that moves while it is read, and the help of the installed driver.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { linked, linux, program, sha256 } = require('../../support/native_run_world.cjs');
const { DERIVATION, HELP, OUT, RUNNER } = require('../../support/nix_package_world.cjs');

/** Reads a file while its facts change at one look, by its name or once open. */
function withFacts(change, act) {
	const { lstatSync, fstatSync } = fs;
	const seen = { lstat: 0, fstat: 0 };
	const other =
		(name, real) =>
		(...given) => {
			const fact = real(...given);
			seen[name] += 1;
			const [at, time, facts] = change;
			if (name !== at || seen[name] !== time) return fact;
			return Object.assign(Object.create(Object.getPrototypeOf(fact)), fact, facts(fact));
		};
	fs.lstatSync = other('lstat', lstatSync);
	fs.fstatSync = other('fstat', fstatSync);
	try {
		return act();
	} finally {
		Object.assign(fs, { lstatSync, fstatSync });
	}
}

linux('a certificate of the caller is a plain file it names whole', async () => {
	const { cleanEnvironment } = require(RUNNER);
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-nix-certificate-'));
	const file = path.join(folder, 'ca.pem');
	const made = (name) => cleanEnvironment({ SSL_CERT_FILE: name }, '/h', '/c', '/t').SSL_CERT_FILE;
	const refusal = { message: 'Nix native admission refused' };
	try {
		fs.writeFileSync(file, 'x');
		assert.equal(made(file), file);
		assert.equal(made(''), undefined);
		assert.throws(() => made(path.relative(process.cwd(), file)), refusal);
		const bound = 8 * 1024 * 1024;
		fs.truncateSync(file, bound);
		assert.equal(made(file), file);
		fs.truncateSync(file, bound + 1);
		assert.throws(() => made(file), refusal);
		fs.truncateSync(file, 1);
		linked(file);
		assert.throws(() => made(file), refusal);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

linux('what is followed is a file or a link below the repository', () => {
	const { inspectSource } = require(RUNNER);
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-nix-source-'));
	const at = (name) => path.join(folder, name);
	const refusal = { message: 'Nix native admission refused' };
	try {
		fs.writeFileSync(at('one'), 'x');
		fs.chmodSync(at('one'), 0o755);
		fs.symlinkSync('one', at('link'));
		fs.mkdirSync(at('more'));
		assert.deepEqual(inspectSource(folder, ['one', 'link']), {
			one: { kind: 'file', sha256: sha256('x'), mode: 0o755 },
			link: { kind: 'link', target: 'one' }
		});
		for (const name of ['', at('one'), 'more/../one', './one', 'more/./../one', 'more'])
			assert.throws(() => inspectSource(folder, [name]), refusal, name);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

linux('the spool is told by its creator, field by field', () => {
	const { gitInventoryReceipt } = require(RUNNER);
	const uid = String(process.getuid());
	const good = { schema: 1, dev: '1', ino: '0', uid, mode: 0o600, nlink: 1 };
	const told = (value, more) =>
		gitInventoryReceipt({
			status: 0,
			signal: null,
			stdout: typeof value === 'string' ? value : `${JSON.stringify(value)}\n`,
			stderr: '',
			...more
		});
	assert.deepEqual(told(good), good);
	const refusal = { message: 'Nix native admission refused' };
	for (const value of [
		null,
		{ ...good, more: 1 },
		{ ...good, schema: 2 },
		{ ...good, mode: 0o640 },
		{ ...good, nlink: 2 },
		{ ...good, uid: `${uid}1` },
		{ ...good, dev: 1 },
		{ ...good, dev: '01' },
		{ ...good, dev: 'x1' },
		{ ...good, ino: '1x' },
		`${JSON.stringify(good)} \n`,
		JSON.stringify(good)
	])
		assert.throws(() => told(value), refusal, JSON.stringify(value));
	assert.throws(() => told(good, { status: 1 }), refusal);
	assert.throws(() => told(good, { stderr: 'x' }), refusal);
	const long = `${JSON.stringify(good)}\n`;
	assert.throws(() => told(long.padEnd(1025)), refusal);
});

linux('one package is built, and it is ours', () => {
	const { outputReceipt } = require(RUNNER);
	const row = (change) => [{ drvPath: DERIVATION, outputs: { out: OUT }, ...change }];
	assert.equal(outputReceipt(row()), OUT);
	const refusal = { message: 'Nix native admission refused' };
	for (const value of [
		row()[0],
		[],
		[...row(), ...row()],
		row({ drvPath: 7 }),
		row({ drvPath: [DERIVATION] }),
		row({ drvPath: `x${DERIVATION}` }),
		row({ drvPath: `${DERIVATION}x` }),
		row({ outputs: null }),
		row({ outputs: { out: OUT, dev: OUT } }),
		row({ outputs: { o: 1, ut: 2, out: OUT } }),
		row({ outputs: { out: [OUT] } }),
		row({ outputs: { out: `x${OUT}` } }),
		row({ outputs: { out: OUT.replace('ergopti', 'other') } }),
		row({ outputs: { out: `${OUT}/bin` } })
	])
		assert.throws(() => outputReceipt(value), refusal, JSON.stringify(value));
});

linux('a program or a spool that moves while it is read is refused', () => {
	const { nativeExecutableHash, readGitInventory } = require(RUNNER);
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-nix-facts-'));
	const refusal = { message: 'Nix native admission refused' };
	const touched = ({ mtimeNs }) => ({ mtimeNs: mtimeNs + 1n });
	try {
		const file = program(folder, 'nix');
		const none = ['lstat', 0, () => ({})];
		assert.equal(
			withFacts(none, () => nativeExecutableHash(file)),
			sha256(fs.readFileSync(file))
		);
		for (const [look, time] of [
			['fstat', 1],
			['fstat', 2],
			['lstat', 2]
		])
			assert.throws(
				() => withFacts([look, time, touched], () => nativeExecutableHash(file)),
				refusal,
				`${look} ${time}`
			);
		// The last piece may be a single byte.
		fs.truncateSync(file, 64 * 1024 + 1);
		assert.equal(nativeExecutableHash(file), sha256(fs.readFileSync(file)));
		const spooled = path.join(folder, 'spool');
		const names = ['one', '\ufeffmarked', 'a/b'];
		fs.writeFileSync(spooled, names.map((name) => `${name}\0`).join(''), { mode: 0o600 });
		const { dev, ino, uid } = fs.lstatSync(spooled, { bigint: true });
		const receipt = { dev: String(dev), ino: String(ino), uid: String(uid) };
		const read = (change = none) =>
			withFacts(change, () => readGitInventory(spooled, receipt, () => {}));
		assert.deepEqual(read(), names);
		for (const [look, time] of [
			['fstat', 1],
			['fstat', 2],
			['lstat', 2],
			['lstat', 3]
		])
			assert.throws(() => read([look, time, touched]), refusal, `${look} ${time}`);
		fs.writeFileSync(spooled, '\ufeffone\0');
		assert.deepEqual(read(), ['\ufeffone']);
		for (const name of ['/one', '', 'a//b', '../a', './a', 'a/..']) {
			fs.writeFileSync(spooled, `one\0${name}\0`);
			assert.throws(() => read(), refusal, name);
		}
		fs.writeFileSync(path.join(folder, 'short'), Buffer.from([127, 69, 76]));
		assert.throws(() => nativeExecutableHash(path.join(folder, 'short')), refusal);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

test('the help of the driver is said once, whole, after what it logs', () => {
	const { helpReceipt } = require(RUNNER);
	const said = (stdout) => helpReceipt({ status: 0, signal: null, stdout, stderr: '' });
	assert.equal(said(`log\n${HELP}`), true);
	for (const text of [`${HELP}${HELP}`, `${HELP}more\n`, HELP.trimEnd(), `x${HELP}`, ''])
		assert.equal(said(text), false);
});
