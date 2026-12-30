// tools/test/mutation/tools/build/macos-release-appcast.test.js

/**
 * ==============================================================================
 * MODULE: macOS Appcast and Publication Command Mutation Suite
 * DESCRIPTION:
 * Pins the whole appcast text, its input refusals and the command line of
 * macos-release-publication.cjs with fake signing, git and gh.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { APP, cli, put, refuses, require, ROOT, source, temporary } from './lib/macos-release.js';

const { generateAppcast, signArchives } = require(
	source('macos/release/macos-release-publication.cjs')
);

const SIG = `${'A'.repeat(86)}==`;
const fragmentText = (size) => `sparkle:edSignature="${SIG}" length="${size}"\n`;
const sha = (value) => crypto.createHash('sha256').update(value).digest('hex');
const defaults = {
	release_assets: { x: 'App.app.tar.xz', z: 'App.app.zip' },
	release_install: {
		macos_archives: [
			{ asset_key: 'x', format: 'tar.xz' },
			{ asset_key: 'z', format: 'zip' }
		]
	}
};
const DATE = 'Tue, 1 Dec 2026 10:00:00 +0100';

/** The historical inputs: a zip, its fragment and every required variable. */
function inputs(t, over = {}) {
	const directory = temporary(t);
	const env = {
		ERGOPTI_VERSION: '1.2.3',
		ERGOPTI_BUILD: '42',
		ERGOPTI_CHANNEL: 'main',
		GH_OWNER: 'own',
		GH_REPO: 'repo',
		OUTPUT_PATH: path.join(directory, 'feed.xml'),
		ZIP_PATH: put(path.join(directory, 'App.app.zip'), 'zipped'),
		SPARKLE_SIG_FILE: put(path.join(directory, 'sig'), fragmentText(6)),
		...over
	};
	return { directory, env, feed: () => fs.readFileSync(env.OUTPUT_PATH, 'utf8') };
}

const generate = (env, options = {}) =>
	generateAppcast(env, { defaults, pubDate: DATE, ...options });

const xml = ({
	owner,
	repo,
	version,
	build,
	date,
	url,
	fragment
}) => `<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0"
     xmlns:sparkle="http://www.andymattes.com/xml/namespaces/sparkle/1.0"
     xmlns:dc="http://purl.org/dc/elements/1.1/">
  <channel>
    <title>Ergopti</title>
    <link>https://github.com/${owner}/${repo}</link>
    <item>
      <title>Ergopti ${version}</title>
      <pubDate>${date}</pubDate>
      <sparkle:version>${build}</sparkle:version>
      <sparkle:shortVersionString>${version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>11.0</sparkle:minimumSystemVersion>
      <enclosure
        url="${url}"
        ${fragment}
        type="application/octet-stream"
      />
    </item>
  </channel>
</rss>
`;

test('the historical inputs give exactly this feed', (t) => {
	const { env, feed } = inputs(t);
	assert.deepEqual(generate(env), { name: 'App.app.zip', format: 'zip', size: 6 });
	assert.equal(
		feed(),
		xml({
			owner: 'own',
			repo: 'repo',
			version: '1.2.3',
			build: '42',
			date: DATE,
			url: 'https://github.com/own/repo/releases/download/v1.2.3/App.app.zip',
			fragment: fragmentText(6).slice(0, -1)
		})
	);
});

test('every interpolated value is XML escaped', (t) => {
	const value = '&"<>&"<>';
	const escaped = '&amp;&quot;&lt;&gt;&amp;&quot;&lt;&gt;';
	const { env, feed } = inputs(t, {
		GH_OWNER: value,
		GH_REPO: value,
		ERGOPTI_VERSION: value,
		ERGOPTI_BUILD: value
	});
	generate(env, { pubDate: 'Tue, 1 Dec 2026 10:00:00 +0100 (<&">)' });
	assert.equal(
		feed(),
		xml({
			owner: escaped,
			repo: escaped,
			version: escaped,
			build: escaped,
			date: 'Tue, 1 Dec 2026 10:00:00 +0100 (&lt;&amp;&quot;&gt;)',
			url: `https://github.com/${escaped}/${escaped}/releases/download/v${escaped}/App.app.zip`,
			fragment: fragmentText(6).slice(0, -1)
		})
	);
});

test('every required variable must be a nonempty string', (t) => {
	for (const key of [
		'ERGOPTI_VERSION',
		'ERGOPTI_BUILD',
		'ERGOPTI_CHANNEL',
		'GH_OWNER',
		'GH_REPO',
		'OUTPUT_PATH'
	])
		for (const value of ['', undefined, 4]) {
			const { env } = inputs(t);
			env[key] = value;
			refuses(() => generate(env), 'Required appcast input is absent.');
		}
});

test('the historical branch needs an explicit zip and signature file', (t) => {
	const message = 'Explicit historical appcast input refused.';
	for (const over of [
		{ ZIP_PATH: undefined },
		{ ZIP_PATH: ['App.app.zip'] },
		{ ZIP_PATH: '/x/Other.zip' },
		{ SPARKLE_SIG_FILE: undefined }
	])
		refuses(() => generate(inputs(t, over).env), message);
	const only = {
		release_assets: { x: 'App.app.tar.xz' },
		release_install: { macos_archives: [{ asset_key: 'x', format: 'tar.xz' }] }
	};
	refuses(() => generate(inputs(t).env, { defaults: only }), message);
});

test('an archive directory gives the preferred validated archive', (t) => {
	const { env, directory, feed } = inputs(t);
	const archives = path.join(directory, 'archives');
	put(path.join(archives, 'App.app.tar.xz'), 'tarred archive');
	put(path.join(archives, 'App.app.zip'), 'z');
	signArchives(archives, 't', 'k', {
		defaults,
		execute: (tool, args) => ({
			status: 0,
			stdout: args[0] === '-f' ? fragmentText(fs.statSync(args[2]).size) : ''
		})
	});
	assert.deepEqual(generate({ ...env, ARCHIVE_DIR: archives }), {
		name: 'App.app.tar.xz',
		format: 'tar.xz',
		size: 14
	});
	assert.match(
		feed(),
		/\/v1\.2\.3\/App\.app\.tar\.xz"\n {8}sparkle:edSignature="A+==" length="14"\n/
	);
	for (const value of ['', 4])
		refuses(() => generate({ ...env, ARCHIVE_DIR: value }), 'Appcast archive directory refused.');
});

test('the date comes from git at the release revision', (t) => {
	const calls = [];
	const execute = (tool, args) => {
		calls.push([tool, args]);
		return { status: 0, stdout: `${DATE}\n` };
	};
	const { env, feed } = inputs(t);
	generateAppcast(env, { defaults, execute });
	assert.match(feed(), new RegExp(`<pubDate>${DATE.replace('+', '\\+')}</pubDate>`));
	generateAppcast({ ...env, GITHUB_SHA: 'b'.repeat(40) }, { defaults, execute });
	const show = (revision) => ['git', ['-C', ROOT, 'show', '-s', '--format=%cD', revision]];
	assert.deepEqual(calls, [show('HEAD'), show('b'.repeat(40))]);
});

test('a revision that is not a full commit hash is refused', (t) => {
	const { env } = inputs(t);
	for (const value of [
		'HEAD',
		'b'.repeat(39),
		'b'.repeat(41),
		`x${'b'.repeat(40)}`,
		'B'.repeat(40),
		null,
		4,
		['b'.repeat(40)]
	])
		refuses(() => generate({ ...env, GITHUB_SHA: value }), 'Appcast source revision refused.');
});

test('an unusable publication date is refused', (t) => {
	const { env } = inputs(t);
	for (const pubDate of [4, '', `${DATE}\n`, `${DATE}\r`, 'not a date']) {
		refuses(() => generate(env, { pubDate }), 'Appcast publication date refused.');
		assert.equal(fs.existsSync(env.OUTPUT_PATH), false);
	}
});

// ===== Command line =====

/** Fake sign_update and gh behind spawnSync; names follow the shared defaults. */
const fake = `
	const fs = require('fs');
	require('child_process').spawnSync = (tool, args) => {
		const out = (stdout) => ({ status: 0, signal: null, stdout });
		if (tool === 'gh') {
			if (args[0] === 'api') return out(JSON.stringify({ draft: false, tag_name: 'v1', assets: [
				{ name: '${APP}.app.zip', digest: 'sha256:${sha('data')}', size: 4 }] }));
			fs.writeFileSync(require('path').join(args[8], args[6]), 'data');
			return out('');
		}
		if (tool === 'git') return out(${JSON.stringify(DATE)} + '\\n');
		return out(args[0] === '-f'
			? 'sparkle:edSignature="${SIG}" length="' + fs.statSync(args[2]).size + '"\\n' : '');
	};`;

const run = (t, args, env) =>
	cli(t, 'macos/release/macos-release-publication.cjs', args, { preload: fake, env });

test('sign, validate, preferred and appcast print their results', (t) => {
	const directory = temporary(t);
	put(path.join(directory, `${APP}.app.tar.xz`), 'tar');
	put(path.join(directory, `${APP}.app.zip`), 'zip!');
	const signed = run(t, ['sign', directory, 'tool', 'key']);
	assert.equal(signed.status, 0, signed.stderr);
	const receipt = JSON.parse(signed.stdout);
	assert.equal(signed.stdout, `${JSON.stringify(receipt)}\n`);
	assert.equal(receipt.archives.length, 2);
	const validated = JSON.parse(run(t, ['validate', directory]).stdout);
	assert.deepEqual(
		validated.map((record) => record.name),
		[`${APP}.app.tar.xz`, `${APP}.app.zip`]
	);
	assert.deepEqual(JSON.parse(run(t, ['preferred', directory]).stdout), validated[0]);
	const { env } = inputs(t);
	delete env.GITHUB_SHA;
	const appcast = run(t, ['appcast'], {
		...env,
		ARCHIVE_DIR: directory,
		GITHUB_SHA: 'c'.repeat(40)
	});
	assert.equal(
		appcast.stdout,
		`{"name":"${APP}.app.tar.xz","format":"tar.xz","size":3}\n`,
		appcast.stderr
	);
});

test('download prints the selected asset', (t) => {
	const target = path.join(temporary(t), 'dl');
	const result = run(t, ['download', 'o/r', 'v1', target]);
	assert.equal(result.status, 0, result.stderr);
	assert.equal(
		result.stdout,
		`${JSON.stringify({ name: `${APP}.app.zip`, format: 'zip', sha256: sha('data'), size: 4 })}\n`
	);
});

test('every refusal and wrong argument count is one closed message', (t) => {
	const directory = temporary(t);
	put(path.join(directory, `${APP}.app.tar.xz`), 'tar');
	put(path.join(directory, `${APP}.app.zip`), 'zip!');
	assert.equal(run(t, ['sign', directory, 'tool', 'key']).status, 0);
	const refused = {
		status: 1,
		stdout: '',
		stderr: 'Public macOS archive operation refused.\n'
	};
	for (const args of [
		[],
		['sign', 'a', 'b'],
		['validate'],
		['validate', directory, 'x'],
		['preferred', directory, 'x'],
		['download', 'o/r', 'v1'],
		['other', directory]
	])
		assert.deepEqual(run(t, args), refused, args.join(' '));
	const target = path.join(directory, 'dl');
	for (const args of [
		['other', 'o/r', 'v1', target],
		['download', 'o/r', 'v1', target, 'x']
	])
		assert.deepEqual(run(t, args), refused, args.join(' '));
	assert.equal(fs.existsSync(target), false);
	const { env } = inputs(t);
	assert.deepEqual(run(t, ['appcast', 'x'], { ...env, ARCHIVE_DIR: directory }), refused);
});

test('a command with arguments it does not take does no work', (t) => {
	const directory = temporary(t);
	put(path.join(directory, `${APP}.app.tar.xz`), 'tar');
	put(path.join(directory, `${APP}.app.zip`), 'zip!');
	assert.equal(run(t, ['sign', directory, 'tool', 'key', 'extra']).status, 1);
	assert.equal(fs.readdirSync(directory).length, 2);
	assert.equal(run(t, ['sign', directory, 'tool', 'key']).status, 0);
	// Everything an appcast needs, under an operation that does not exist.
	const { env } = inputs(t);
	const unknown = run(t, ['nonsense'], {
		...env,
		ARCHIVE_DIR: directory,
		GITHUB_SHA: 'c'.repeat(40)
	});
	assert.equal(unknown.status, 1);
	assert.equal(fs.existsSync(env.OUTPUT_PATH), false);
});
