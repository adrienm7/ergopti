// tools/test/mutation/tools/build/search_files_check.test.js

/**
 * ==============================================================================
 * MODULE: Search Files Check Tests
 * DESCRIPTION:
 * Runs build-site-seo.cjs ({tools.build}) on a copy of the site with one page a search
 * engine would take, and reads it as another tool does.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { setImmediate as settle } from 'node:timers/promises';

import { fakeProcess, load, tool } from '../lib/load-source.js';

/** The command on a copy with these pages; what the site-seo tool was asked. */
async function judged({ main, args = ['--check', 'site'], pages = [] }) {
	const asked = [];
	const modules = {
		'config.js': { loadConfig: () => ({ share_image: { directory: 'share' } }) },
		'site-pages.js': { readSite: () => ({ files: new Set(), pages }) },
		'gate.js': { runGate: () => [] }
	};
	const process = fakeProcess({ argv: ['node', 'seo', ...args], env: { BASE_PATH: '/dev' } });
	const { console: said } = load(tool('build', 'build-site-seo.cjs'), {
		...{ main, process },
		fakes: {
			'../lib/site/site-seo.cjs': { siteSeo: async (name) => asked.push(name) && modules[name] }
		}
	});
	await settle();
	return { asked, said, code: process.exitCode ?? 0 };
}

test('one page alone is enough to refuse a copy', async () => {
	const { code, said } = await judged({ main: true, pages: [{ path: '/open', indexable: true }] });
	assert.equal(code, 1);
	assert.equal(said.err.at(-1), 'build-site-seo: 1 problem(s) for search engines');
	assert.deepEqual(said.out, []);
});

test('read by another tool, the command judges nothing', async () => {
	const { asked, said } = await judged({ main: false });
	assert.deepEqual([asked, said.lines], [[], []]);
});
