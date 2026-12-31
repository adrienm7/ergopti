// tools/test/mutation/tools/maintainer-live/checks-browsers.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Browsers
 * DESCRIPTION:
 * The windows of the real browsers: a private one never recorded, an ordinary one
 * recorded, each in two languages and on a profile of its own.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { runCheck } from './lib/expect.cjs';

const CHROME = ['Google', 'Chrome', 'Application', 'chrome.exe'];
const EDGE = ['Microsoft', 'Edge', 'Application', 'msedge.exe'];
const ORDINARY = 'title=Page name=Page tab=0 marked=0 known=0 filtered=0 leaked=1';
const PRIVATE = 'title=Page name=Page (Incognito) tab=0 marked=1 known=1 filtered=1 leaked=0';

/** Runs a check with its browser installed in one of the two program folders. */
async function check(t, id, parts, { answer, errors, variable = 'ProgramFiles', asked = [] } = {}) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'live-browser-'));
	const saved = { ...process.env };
	t.after(() => {
		for (const name of ['ProgramFiles', 'ProgramFiles(x86)'])
			if (saved[name] === undefined) delete process.env[name];
			else process.env[name] = saved[name];
		fs.rmSync(folder, { recursive: true, force: true });
	});
	delete process.env.ProgramFiles;
	delete process.env['ProgramFiles(x86)'];
	if (parts) {
		fs.mkdirSync(path.join(folder, ...parts.slice(0, -1)), { recursive: true });
		fs.writeFileSync(path.join(folder, ...parts), '');
		process.env[variable] = folder;
	}
	const usual = (args) => (args[3] === '-' ? ORDINARY : PRIVATE);
	const { verdict } = await runCheck(id, {
		script: {
			errors,
			run: {
				browser_window: (args, session) => {
					const page = args[4] === '-' ? null : fs.readFileSync(new URL(args[4]), 'utf8');
					asked.push({ args, page, root: session.root });
					return (answer ?? usual)(args, asked.length);
				}
			}
		}
	});
	return { verdict, asked, folder };
}

test('Chrome: three windows in English and in German', async (t) => {
	const { verdict, asked, folder } = await check(t, 'private-windows-chrome', CHROME);
	assert.equal(verdict.state, 'PASS', verdict.detail);
	assert.ok(
		verdict.detail.startsWith(`en-US, an ordinary page: ${ORDINARY}; en-US, a private page: `)
	);
	assert.deepEqual(
		asked.map(({ args }) => [args[2], args[3], args[4] === '-']),
		['en-US', 'de'].flatMap((language) => [
			[language, '-', false],
			[language, '--incognito', false],
			[language, '--incognito', true]
		])
	);
	assert.equal(asked[0].args[0], path.join(folder, ...CHROME));
	assert.equal(new Set(asked.map(({ args }) => args[1])).size, 6, 'one profile for each window');
	for (const { args, page, root } of asked) {
		assert.equal(path.dirname(args[1]), root);
		if (page) assert.ok(page.includes(`<title>${args[5]}</title><textarea autofocus>`));
	}
});

test('Edge is found in the other program folder, in English and in French', async (t) => {
	const { verdict, asked } = await check(t, 'private-windows-edge', EDGE, {
		variable: 'ProgramFiles(x86)'
	});
	assert.equal(verdict.state, 'PASS', verdict.detail);
	assert.deepEqual([...new Set(asked.map(({ args }) => args[2]))], ['en-US', 'fr']);
	assert.equal(asked[1].args[3], '--inprivate');
});

test('a browser that is not installed is not judged', async (t) => {
	const { verdict, asked } = await check(t, 'private-windows-edge', null);
	assert.deepEqual({ ...verdict }, { state: 'NOT EXECUTED', detail: 'Edge is not installed' });
	assert.equal(asked.length, 0);
});

for (const [why, index, wrong, message] of [
	[
		'an ordinary window left out',
		1,
		ORDINARY.replace('filtered=0', 'filtered=1'),
		'en-US, an ordinary page: an ordinary window is not recorded'
	],
	[
		'a private window recorded',
		2,
		PRIVATE.replace('filtered=1', 'filtered=0'),
		'en-US, a private page: the private window is not recognized'
	],
	[
		'a private window recorded for a moment',
		6,
		PRIVATE.replace('leaked=0', 'leaked=1'),
		'de, a blank private tab: a key would have been recorded'
	],
	['an answer without a verdict', 2, '', 'en-US, a private page: a key would have been recorded']
])
	test(`${why} is named`, async (t) => {
		const { verdict } = await check(t, 'private-windows-chrome', CHROME, {
			answer: (args, count) => (count === index ? wrong : args[3] === '-' ? ORDINARY : PRIVATE)
		});
		assert.deepEqual({ ...verdict }, { state: 'FAIL', detail: `${message} (${wrong})` });
	});

test('an error the driver logged is a failure', async (t) => {
	const { verdict } = await check(t, 'private-windows-chrome', CHROME, { errors: ['broken'] });
	assert.deepEqual({ ...verdict }, { state: 'FAIL', detail: 'the log holds an error: broken' });
});
