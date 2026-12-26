// tools/test/ui-pages/fixes/redact-email-non-ascii.test.cjs

/**
 * ==============================================================================
 * MODULE: Redaction of E-mail Addresses with Accents
 * DESCRIPTION:
 * The part of an address before the @ was read as ASCII letters only, so
 * josé@example.com was left whole and zoé.durand@example.com kept its first
 * name. The field report redactor, which rewrites what is pushed to the public
 * repository, had the same rule and its verification the same blind spot.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { loadRedactor } = require('../support/redact-page.cjs');
const { reportNotExecuted } = require('../../lib/host-capabilities.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');

const FIELD_REDACTOR = path.resolve(
	__dirname,
	'../../../..',
	repoPaths.rel('tools'),
	'dev/field-report/field-report-redact.py'
);
const ADDRESSES = ['josé', 'zoé.durand', 'élodie', 'jos\u0065\u0301', '李雷', '😀'].map(
	(local) => `${local}@example.com`
);

const redact = loadRedactor();

test('a non-ASCII local part is masked whole', () => {
	for (const address of ADDRESSES) assert.equal(redact(`to ${address}, ok`), 'to <email>, ok');
});

test('an @ without a dotted domain stays text', () => {
	assert.equal(redact('josé@example and é @example.com'), 'josé@example and é @example.com');
});

/** The first interpreter that really runs: Windows has a python3 Store stub. */
const python = ['python3', 'python'].find((name) => spawnSync(name, ['--version']).status === 0);

test('a field report loses the same addresses', () => {
	if (!python) {
		reportNotExecuted('field report e-mail redaction', 'no Python interpreter runs on this host');
		return;
	}
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-redact-email-'));
	try {
		const file = path.join(folder, 'report.txt');
		fs.writeFileSync(file, ADDRESSES.map((address) => `to ${address}, ok\n`).join(''));
		const run = spawnSync(python, ['-I', FIELD_REDACTOR, folder], { encoding: 'utf8' });
		assert.equal(run.status, 0, run.stderr);
		assert.equal(fs.readFileSync(file, 'utf8'), 'to <email>, ok\n'.repeat(ADDRESSES.length));
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
