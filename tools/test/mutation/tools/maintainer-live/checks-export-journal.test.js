// tools/test/mutation/tools/maintainer-live/checks-export-journal.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, The Log Export Conversation
 * DESCRIPTION:
 * What the export check configures and types, its wait for the export to start,
 * Windows paths in the archive and a user with no Downloads folder.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { assertPass, runCheck } from './lib/expect.cjs';

/** A driver whose export writes one sound archive in Downloads. */
function exportWorld(o = {}) {
	let downloads = '';
	return {
		stubs: o.stubs,
		spawn: (command, args) => {
			if (command !== 'tar.exe') return undefined;
			for (const [name, text] of Object.entries(o.files ?? { 'a_2026-12-26.log': 'ok' })) {
				const file = path.join(args[3], ...name.split('/'));
				fs.mkdirSync(path.dirname(file), { recursive: true });
				fs.writeFileSync(file, text);
			}
			return { status: 0 };
		},
		script: (name, world) => {
			downloads = path.join(world.home, 'Downloads');
			if (o.noDownloads) fs.rmSync(downloads, { recursive: true });
			return {
				run: {
					edit_value: 'value=ASA ',
					click: (args, session) => {
						if (o.silent) return;
						session.logs.push('Exporting the logs as one archive');
						fs.writeFileSync(path.join(downloads, 'logs.zip'), 'zip');
					}
				}
			};
		}
	};
}

test('the export check logs in detail, types a rule and asks for the archive', async () => {
	await assertPass(
		'logs-export',
		exportWorld(),
		'an expansion: "ASA "; logs.zip holds a_2026-12-26.log'
	);
});

test('the start of the export is awaited fifteen seconds before the archive', async () => {
	const { lines, verdict } = await runCheck('logs-export', exportWorld({ silent: true }));
	assert.equal(verdict.detail, '0 archives in the Downloads folder');
	assert.deepEqual(
		lines.filter((line) => line.startsWith('sleep')),
		['sleep 250 x60', 'sleep 500 x60']
	);
});

test('with no Downloads folder there is no archive to judge', async () => {
	const { verdict } = await runCheck(
		'logs-export',
		exportWorld({ noDownloads: true, silent: true })
	);
	assert.equal(verdict.detail, '0 archives in the Downloads folder');
});

test('a Windows path in the archive is shown with forward slashes', async () => {
	const relative = (from, to) => path.relative(from, to).replaceAll('/', '\\');
	const { verdict } = await runCheck(
		'logs-export',
		exportWorld({
			stubs: { path: { ...path, relative } },
			files: { 'logs/a_2026-12-26.log': 'ok' }
		})
	);
	assert.equal(verdict.detail, 'an expansion: "ASA "; logs.zip holds logs/a_2026-12-26.log');
});
