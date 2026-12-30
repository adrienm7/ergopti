// tools/test/ci_readers/scan_log_leaks_empty.test.cjs

/**
 * ==============================================================================
 * MODULE: Leak Scanner Without Logs Tests
 * DESCRIPTION:
 * scan-log-leaks.cjs said that no leak survives of a folder where it had read nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');

const SCANNER = path.join(__dirname, '..', 'scan-log-leaks.cjs');

test('a folder without a line of log is no proof', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-no-logs-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const scan = () => spawnSync(process.execPath, [SCANNER, folder], { encoding: 'utf8' });
	const refused = () => {
		const { status, stdout, stderr } = scan();
		assert.deepEqual([status, stdout], [1, '']);
		assert.equal(stderr, `[FAIL] no line of log in ${path.basename(folder)}\n`);
	};
	refused();
	fs.writeFileSync(path.join(folder, 'notes.txt'), 'a line\n');
	refused();
	fs.writeFileSync(path.join(folder, 'day.log'), '\n\r\n');
	refused();
	fs.writeFileSync(path.join(folder, 'day.log'), 'a line\n');
	assert.equal(scan().status, 0);
});
