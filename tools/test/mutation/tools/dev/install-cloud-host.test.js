// tools/test/mutation/tools/dev/install-cloud-host.test.js

/**
 * ==============================================================================
 * MODULE: Cloud Host Installer Environment Tests
 * DESCRIPTION:
 * The installer is documented to run under sudo, which strips the proxy and
 * certificate variables: the gate user's environment file came out empty and
 * that user could reach neither GitHub nor npm. The script's own functions run
 * here below a stand-in named « sudo » that still holds those variables, as the
 * real one does, then the written file is sourced as the gate user would.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawnSync } from 'node:child_process';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import androidApp from '../../../../lib/android-app.cjs';
import gitBash from '../../../../lib/host/git-bash.cjs';

const { bashExecutable } = gitBash;

const SCRIPT = repoPaths.abs('tools', 'dev', 'install-cloud-host.sh');
// The recovery reads /proc, and the installer only ever runs on Ubuntu.
const SKIP = process.platform === 'linux' ? false : 'the installer is for Ubuntu only';

const CERTIFICATE = '-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----\n';
const KEY = '-----BEGIN PRIVATE KEY-----\nBBBB\n-----END PRIVATE KEY-----\n';
const PROXY = 'http://proxy.invalid:3128';

/** Sources the installer, then writes the gate user's file in a scratch folder. */
const INNER = `
set -eu
source "$1"
runuser() { case "\${@: -1}" in *private*) return 1 ;; *) return 0 ;; esac; }
TOOLS_DIR="$2"
USER_ENV="$2/gate-user.env"
GATE_USER="$(id -gn)"
recover_sudo_environment >&2
share_environment
`;

/**
 * Runs the installer's functions in a shell sudo has stripped.
 * @param {object} t The test context.
 * @param {(dir: string) => object} variables What the caller of sudo had set.
 * @param {object} [options] `underSudo` false leaves SUDO_USER unset.
 * @returns {{dir: string, file: string, source: (extra?: object) => object}}
 */
function install(t, variables, { underSudo = true } = {}) {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cloud-host-'));
	t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
	for (const [name, content] of [
		['private-ca.crt', CERTIFICATE],
		['public-ca.crt', CERTIFICATE],
		['private-key.pem', CERTIFICATE + KEY]
	])
		fs.writeFileSync(path.join(dir, name), content);
	const out = path.join(dir, 'tools');
	fs.mkdirSync(out);
	fs.symlinkSync('/bin/bash', path.join(dir, 'sudo'));
	const stripped = underSudo ? 'SUDO_USER=someone' : '';
	const run = spawnSync(
		path.join(dir, 'sudo'),
		// The trailing « true » keeps the stand-in alive as the parent.
		[
			'-c',
			`env -i PATH="$PATH" ${stripped} bash --norc -c "$0" inner "$1" "$2"; true`,
			INNER,
			SCRIPT,
			out
		],
		{ env: { PATH: process.env.PATH, ...variables(dir) }, encoding: 'utf8' }
	);
	assert.equal(run.stderr.replace(/^\[cloud-host\] .*\n/gm, ''), '');
	const file = path.join(out, 'gate-user.env');
	const source = (extra = {}) => {
		const shown = spawnSync(bashExecutable(), ['--norc', '-c', '. "$1" && env -0', 'x', file], {
			env: { PATH: process.env.PATH, ...extra },
			encoding: 'utf8'
		});
		assert.equal(shown.status, 0, shown.stderr);
		return Object.fromEntries(
			shown.stdout
				.split('\0')
				.filter(Boolean)
				.map((entry) => entry.split(/=(.*)/s, 2))
		);
	};
	return { dir, out, file, source };
}

test('under sudo the gate user still gets the certificates and the proxy', { skip: SKIP }, (t) => {
	const run = install(t, (dir) => ({
		SSL_CERT_FILE: path.join(dir, 'private-ca.crt'),
		NODE_EXTRA_CA_CERTS: path.join(dir, 'public-ca.crt'),
		HTTPS_PROXY: PROXY,
		no_proxy: 'localhost,.invalid',
		UNRELATED_TOKEN: 'never-written'
	}));
	const env = run.source();
	assert.equal(env.SSL_CERT_FILE, path.join(run.out, 'private-ca.crt'));
	assert.equal(fs.readFileSync(env.SSL_CERT_FILE, 'utf8'), CERTIFICATE);
	assert.equal(env.NODE_EXTRA_CA_CERTS, path.join(run.dir, 'public-ca.crt'));
	assert.equal(env.HTTPS_PROXY, PROXY);
	assert.equal(env.no_proxy, 'localhost,.invalid');
	assert.doesNotMatch(fs.readFileSync(run.file, 'utf8'), /never-written/);
});

test('a value the gate user already has wins over the recorded one', { skip: SKIP }, (t) => {
	const run = install(t, (dir) => ({
		HTTPS_PROXY: PROXY,
		NODE_EXTRA_CA_CERTS: path.join(dir, 'public-ca.crt'),
		SSL_CERT_FILE: path.join(dir, 'private-ca.crt')
	}));
	const env = run.source({
		HTTPS_PROXY: 'http://newer.invalid:1',
		NODE_EXTRA_CA_CERTS: '/newer.crt',
		SSL_CERT_FILE: '/unreadable.crt'
	});
	assert.equal(env.HTTPS_PROXY, 'http://newer.invalid:1');
	assert.equal(env.NODE_EXTRA_CA_CERTS, '/newer.crt');
	// The unreadable file of root must not survive: only its copy can be read.
	assert.equal(env.SSL_CERT_FILE, path.join(run.out, 'private-ca.crt'));
});

test('a proxy password is not left readable by every account', { skip: SKIP }, (t) => {
	const run = install(t, () => ({ https_proxy: 'http://user:secret@proxy.invalid:3128' }));
	assert.equal(fs.statSync(run.file).mode & 0o777, 0o640);
	assert.equal(run.source().https_proxy, 'http://user:secret@proxy.invalid:3128');
});

test('a file holding a private key is never shared', { skip: SKIP }, (t) => {
	const run = install(t, (dir) => ({ CURL_CA_BUNDLE: path.join(dir, 'private-key.pem') }));
	assert.equal(run.source().CURL_CA_BUNDLE, undefined);
	assert.deepEqual(fs.readdirSync(run.out), ['gate-user.env']);
});

test('without sudo nothing is taken from the parent process', { skip: SKIP }, (t) => {
	const run = install(t, () => ({ HTTPS_PROXY: PROXY }), { underSudo: false });
	assert.equal(fs.readFileSync(run.file, 'utf8'), '');
});

test('every package that builds the Android keyboard is installed', { skip: SKIP }, (t) => {
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cloud-host-'));
	t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
	const asked = path.join(dir, 'asked');
	const run = spawnSync(
		bashExecutable(),
		[
			'--norc',
			'-c',
			'set -eu; source "$1"; ln() { :; }; asked="$2"; apt-get() { printf "%s\\n" "$@" >>"$asked"; }; install_packages',
			'inner',
			SCRIPT,
			asked
		],
		{ encoding: 'utf8' }
	);
	assert.equal(run.status, 0, run.stderr);
	const installed = fs.readFileSync(asked, 'utf8').split('\n');
	assert.deepEqual(
		androidApp.PACKAGES.filter((name) => !installed.includes(name)),
		[],
		'test:android stops on a host that lacks one'
	);
});
