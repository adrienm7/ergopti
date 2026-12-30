// tools/test/mutation/tools/build/phone_downloads.test.js

/**
 * ==============================================================================
 * MODULE: Android Libraries Downloads Tests
 * DESCRIPTION:
 * Runs libraries.cjs ({ergoptia.android}/tools) with a scripted curl that reads its
 * options as the real one does: what each try may cost, where the file goes, and
 * what is left when no server gives it.
 *
 * ROOT CAUSE ENCODED:
 * The libraries hold the compiler and the signer of the published app. An option
 * curl does not get makes a page of error a library, or a silent server a gate that
 * never ends.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import test from 'node:test';

import { fakeProcess, load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const sha = (text) => crypto.createHash('sha256').update(text).digest('hex');
const LIBRARY = { use: 'api', repository: 'main', path: 'group/a-1.jar', sha256: sha('jar') };
const LOCK = {
	repositories: { main: 'https://one.example' },
	mirrors: { main: 'https://two.example' },
	libraries: [LIBRARY]
};
/** The options of curl that take a value; the others are signs alone. */
const VALUED = [
	...['connect-timeout', 'speed-limit', 'speed-time', 'max-time', 'retry-max-time'],
	...['retry', 'retry-delay', 'o']
];

/** What curl understands of its arguments. */
function read(args) {
	const [options, urls] = [{}, []];
	for (let i = 0; i < args.length; i++) {
		const name = args[i].replace(/^--?/, '');
		if (name === args[i]) urls.push(args[i]);
		else options[name] = VALUED.includes(name) ? args[++i] : true;
	}
	return { options, urls };
}

/** The tool with this curl; the folder of the libraries does not exist yet. */
function tool(t, answer) {
	const box = sandbox(t);
	const asked = [];
	const spawnSync = (program, args, settings) => {
		const { options, urls } = read(args);
		asked.push({ program, options, urls });
		const said = answer(options.o, asked.length);
		// Without the encoding, Node gives bytes, which have no trim().
		const stderr = Buffer.from(said.stderr ?? '');
		return { ...said, stderr: settings.encoding === 'utf8' ? String(stderr) : stderr };
	};
	const loaded = load(toolOf('android', 'libraries.cjs'), {
		process: fakeProcess({ env: { ANDROID_LIBRARIES: box.at('new', 'cache') }, pid: 7 }),
		fakes: { fs, child_process: { spawnSync }, './libraries.json': LOCK }
	});
	return { ...loaded, api: loaded.exports, asked, box };
}

test('curl gets every limit of a download, and writes beside the file until it is whole', (t) => {
	const { api, asked, box } = tool(t, (to) => (fs.writeFileSync(to, 'jar'), { status: 0 }));
	assert.deepEqual(api.files('api'), [box.at('new', 'cache', 'a-1.jar')]);
	assert.deepEqual(asked, [
		{
			program: 'curl',
			urls: ['https://one.example/group/a-1.jar'],
			options: {
				// A page of error is refused, a redirection followed.
				...{ fsSL: true, 'retry-all-errors': true, retry: '2', 'retry-delay': '2' },
				...{ 'connect-timeout': '20', 'speed-limit': '1000', 'speed-time': '30' },
				...{ 'max-time': '120', 'retry-max-time': '240' },
				o: `${box.at('new', 'cache', 'a-1.jar')}.7.part`
			}
		}
	]);
	assert.deepEqual(fs.readdirSync(box.at('new', 'cache')), ['a-1.jar']);
});

test('the half of a file a server gave is gone before the next one is asked', (t) => {
	const { api, asked } = tool(t, (to, turn) => {
		assert.ok(!fs.existsSync(to), 'nothing is left of the server before');
		fs.writeFileSync(to, turn === 1 ? 'half' : 'jar');
		return { status: turn === 1 ? 18 : 0, stderr: 'closed' };
	});
	assert.equal(api.files('api').length, 1);
	assert.equal(asked.length, 2);
	const silent = tool(t, (to) => (fs.writeFileSync(to, 'half'), { status: 18, stderr: 'closed' }));
	assert.throws(() => silent.api.files('api'), {
		message: 'https://one.example/group/a-1.jar: closed\nhttps://two.example/group/a-1.jar: closed'
	});
	assert.deepEqual(fs.readdirSync(silent.box.at('new', 'cache')), []);
});

test('an error of the tool itself is told whole, and one of the network by its message', async (t) => {
	const { api, console: told, process } = tool(t, () => ({ status: 0 }));
	const mistake = new TypeError('a mistake');
	await api.runTool(() => {
		throw mistake;
	});
	assert.equal(told.err[0], String(mistake), 'with its kind, and not as the network');
	assert.equal(process.exitCode, 1);
	await api.runTool(async () => {
		throw new api.NetworkError('refused');
	});
	assert.equal(told.err[1], 'Network: refused');
});
