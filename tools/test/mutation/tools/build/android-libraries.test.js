// tools/test/mutation/tools/build/android-libraries.test.js

/**
 * ==============================================================================
 * MODULE: Android Libraries Tests
 * DESCRIPTION:
 * Runs libraries.cjs ({ergoptia.android}/tools) with a scripted curl and a small
 * lock: what is asked of which server, what is kept, and what is refused.
 *
 * ROOT CAUSE ENCODED:
 * These files compile and judge the application. One that is not the locked one
 * must never take its name, and a refused download must not read as a red change.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { setImmediate as settle } from 'node:timers/promises';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeProcess, load } from '../lib/load-source.js';

const SCRIPT = repoPaths.rel('ergoptia.android', 'tools', 'libraries.cjs');
const { NETWORK_EXIT } = await import('../../../../lib/android-app.cjs').then((m) => m.default);
const sha = (text) => crypto.createHash('sha256').update(text).digest('hex');
const entry = (use, name, text = name) => ({
	...{ use, repository: 'main', path: `group/${name}`, sha256: sha(text) }
});
const LOCK = {
	repositories: { main: 'https://one.example', lonely: 'https://three.example' },
	mirrors: { main: 'https://two.example' },
	libraries: [entry('api', 'a-1.jar'), entry('api', 'b-2.jar'), entry('sdk', 'c-3.jar')]
};

/**
 * Runs the tool. `serve` answers an address: the text of the file, or what curl did.
 * @returns {object} What it exports, said and asked, and how it ended.
 */
async function tool(t, { serve = (url) => path.posix.basename(url), lock = LOCK, env, main } = {}) {
	const cache = fs.mkdtempSync(path.join(os.tmpdir(), 'libraries-'));
	t.after(() => fs.rmSync(cache, { recursive: true, force: true }));
	const asked = [];
	const spawnSync = (program, args) => {
		assert.equal(program, 'curl');
		const url = args.at(-1);
		asked.push(url);
		for (const limit of ['--connect-timeout', '--speed-time', '--max-time', '--retry-max-time'])
			assert.ok(args.includes(limit), `a silent server would hold the gate: ${limit}`);
		const answer = serve(url);
		if (typeof answer !== 'string') return { stderr: '', ...answer };
		fs.writeFileSync(args.at(-2), answer);
		return { status: 0, stderr: '' };
	};
	const process = fakeProcess({ env: env?.(cache) ?? { ANDROID_LIBRARIES: cache }, pid: 7 });
	const loaded = load(SCRIPT, {
		main,
		process,
		fakes: { fs, child_process: { spawnSync }, './libraries.json': lock }
	});
	await settle();
	return { ...loaded, api: loaded.exports, asked, cache, code: process.exitCode ?? 0 };
}

test('the libraries of one use are downloaded once, in the order of the lock', async (t) => {
	const { api, asked, cache } = await tool(t);
	const kept = ['a-1.jar', 'b-2.jar'].map((name) => path.join(cache, name));
	assert.deepEqual(api.missing(['api', 'sdk']), LOCK.libraries);
	assert.deepEqual(api.files('api'), kept);
	assert.deepEqual(asked, [
		'https://one.example/group/a-1.jar',
		'https://one.example/group/b-2.jar'
	]);
	assert.deepEqual(api.files('api'), kept);
	assert.equal(asked.length, 2, 'what is kept is not asked again');
	assert.deepEqual(fs.readdirSync(cache).sort(), ['a-1.jar', 'b-2.jar']);
	assert.deepEqual(api.missing(['api', 'sdk']), [LOCK.libraries[2]]);
	assert.throws(() => api.files('other'), {
		message: 'libraries.json: no library is for « other »'
	});
});

test('a file with another digest is refused and never kept', async (t) => {
	const { api, cache } = await tool(t, { serve: () => 'something else' });
	assert.throws(() => api.files('sdk'), {
		message: `https://one.example/group/c-3.jar: its SHA-256 is ${sha('something else')}, not the locked ${sha('c-3.jar')}`
	});
	assert.deepEqual(fs.readdirSync(cache), []);
});

test('the mirror serves when the first server refuses, and both are told when it does too', async (t) => {
	const refusing =
		(...hosts) =>
		(url) =>
			hosts.some((host) => url.includes(host))
				? { status: 22, stderr: 'refused\n' }
				: path.posix.basename(url);
	const first = await tool(t, { serve: refusing('one') });
	assert.deepEqual(first.api.files('sdk'), [path.join(first.cache, 'c-3.jar')]);
	assert.deepEqual(first.asked, [
		'https://one.example/group/c-3.jar',
		'https://two.example/group/c-3.jar'
	]);
	const both = await tool(t, { serve: refusing('one', 'two') });
	assert.throws(
		() => both.api.files('sdk'),
		(error) => {
			assert.ok(error instanceof both.api.NetworkError);
			assert.equal(
				error.message,
				'https://one.example/group/c-3.jar: refused\nhttps://two.example/group/c-3.jar: refused'
			);
			return true;
		}
	);
	// A curl that ends well without a file gave nothing.
	const alone = { ...LOCK, libraries: [{ ...LOCK.libraries[2], repository: 'lonely' }] };
	const silent = await tool(t, { serve: () => ({ status: 0 }), lock: alone });
	assert.throws(() => silent.api.files('sdk'), {
		message: 'https://three.example/group/c-3.jar: no file came'
	});
	const error = new Error('no curl');
	const absent = await tool(t, { serve: () => ({ error }) });
	assert.throws(() => absent.api.files('sdk'), error);
});

test('the command downloads what is missing, and says « not run » for the network alone', async (t) => {
	const good = await tool(t, { main: true });
	assert.deepEqual(good.console.out, [`Android libraries: 3 in ${good.cache}, 3 downloaded.`]);
	assert.equal(good.code, 0);
	const offline = await tool(t, { main: true, serve: () => ({ status: 6, stderr: 'no host' }) });
	assert.equal(offline.code, NETWORK_EXIT);
	assert.match(
		offline.console.err[0],
		/^Network: https:\/\/one\.example\/group\/a-1\.jar: no host/
	);
	const wrong = await tool(t, { main: true, serve: () => 'other' });
	assert.equal(wrong.code, 1);
	assert.match(wrong.console.err[0], /its SHA-256 is/);
});

test('the folder is the one named, else a folder of the cache of the user', async (t) => {
	const own = await tool(t, { env: (cache) => ({ XDG_CACHE_HOME: cache }) });
	assert.equal(own.api.folder(), path.join(own.cache, 'ergopti-android'));
	const home = await tool(t, { env: () => ({}) });
	assert.equal(home.api.folder(), path.join(os.homedir(), '.cache', 'ergopti-android'));
});
