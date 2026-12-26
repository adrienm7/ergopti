// tools/test/test-linux-ownership-receipt.cjs

/**
 * ==============================================================================
 * TEST MODULE: Linux Ownership Receipt
 * DESCRIPTION:
 * Runs the installer's receipt writer on a small payload: every file is listed
 * with its hash, and a folder or file that cannot be read refuses the receipt.
 *
 * ROOT CAUSE ENCODED:
 * The batched writer asked `wait` for the status of a process substitution.
 * bash sometimes no longer had it, and one installation in some two thousand
 * refused a readable payload. A `wait` that always answers so makes it certain.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { appPath } = require('../lib/paths.cjs');
const { abs } = require('../lib/repo-paths.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');

if (process.platform !== 'linux') {
	reportNotExecuted('Linux ownership receipt', 'the installer runs on Linux only');
	process.exit(0);
}

const DRIVER = abs('ergoptia.linux');
const BATCHED = ['install.sh', 'uninstall.sh', 'install/ownership.sh'];
// What bash answers for a process whose status it no longer has.
const LOST_STATUS = { 'BASH_FUNC_wait%%': '() { return 127; }' };

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-receipt-'));
const files = {
	'linux/ergopti_hotstrings.lua': 'driver\n',
	'linux/a name, 日本.txt': 'spaced\n',
	'_shared/core/i18n/data/locales/en.json': '{}\n'
};

/** Writes the receipt of the payload; returns the finished process. */
function writeReceipt(environment = {}) {
	return spawnSync(
		bashExecutable(),
		[
			path.join(DRIVER, 'install', 'ownership.sh'),
			...['linux', '_shared', 'root'].map((folder) => path.join(work, folder))
		],
		{ encoding: 'utf8', env: { ...process.env, ...environment } }
	);
}

try {
	fs.mkdirSync(path.join(work, 'root'));
	for (const [name, text] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(work, name)), { recursive: true });
		fs.writeFileSync(path.join(work, name), text);
	}
	for (const environment of [{}, LOST_STATUS]) {
		const written = writeReceipt(environment);
		assert.equal(written.status, 0, `a readable payload is recorded: ${written.stderr}`);
		const rows = fs.readFileSync(path.join(work, 'root', '.ergopti-owned-files'), 'utf8');
		assert.deepEqual(
			rows.trimEnd().split('\n').sort(),
			Object.entries(files)
				.map(([name, text]) => `${crypto.createHash('sha256').update(text).digest('hex')}\t${name}`)
				.sort()
		);
	}

	// Root reads everything: only another user can prove the refusals.
	if (process.getuid() === 0) reportNotExecuted('unreadable payload', 'root reads every file');
	else {
		const closed = path.join(work, 'linux', 'closed');
		fs.mkdirSync(closed);
		fs.chmodSync(closed, 0);
		const folder = writeReceipt();
		fs.chmodSync(closed, 0o700);
		assert.notEqual(folder.status, 0);
		assert.match(folder.stderr, /code=unreadable_source/);

		const file = path.join(work, 'linux', 'ergopti_hotstrings.lua');
		fs.chmodSync(file, 0);
		const unreadable = writeReceipt();
		fs.chmodSync(file, 0o600);
		assert.notEqual(unreadable.status, 0);
		assert.match(unreadable.stderr, /code=invalid_checksum path=.*ergopti_hotstrings\.lua/);
	}

	// The updater reads the writer's install/ownership_schema.sh; a constant it cannot
	// find refuses every receipt, so no installation could ever be updated.
	const verifier = spawnSync(
		'luajit',
		[
			'-e',
			[
				'local driver, shared, source = arg[1], arg[2], arg[3]',
				"package.path = driver .. '/?.lua;' .. driver .. '/?/init.lua;' .. shared .. '/?.lua;' .. shared .. '/?/init.lua;' .. package.path",
				"local schema, failure = require('updater.engine.ownership_receipt').read_schema(source)",
				"io.write(schema and 'read' or tostring(failure))"
			].join('\n'),
			'-',
			DRIVER,
			appPath('_shared'),
			path.dirname(DRIVER)
		],
		{ encoding: 'utf8', input: '' }
	);
	if (verifier.error?.code === 'ENOENT')
		reportNotExecuted('updater schema reading', 'no luajit on this host');
	else assert.equal(verifier.stdout, 'read', verifier.stderr);

	for (const script of BATCHED)
		assert.doesNotMatch(
			fs.readFileSync(path.join(DRIVER, script), 'utf8'),
			/^\s*[^#\n]*\bwait\s+"\$!"/m,
			`${script} must not ask wait for the status of a process substitution`
		);
	console.log('[OK] the ownership receipt lists a readable payload and refuses any other.');
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
