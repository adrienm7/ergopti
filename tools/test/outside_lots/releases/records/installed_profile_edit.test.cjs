// tools/test/outside_lots/releases/records/installed_profile_edit.test.cjs

/**
 * ==============================================================================
 * MODULE: Installed Settings Edit Test
 * DESCRIPTION:
 * The upgrade proof edits the settings an old release really wrote, as a user would.
 * This holds that edit: the comments join their lines, nothing else moves, and
 * settings of another shape are left as they are.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { sha256 } = require('../../support/evidence_records.cjs');
const {
	EDITED,
	HEADER,
	METRICS,
	NATIVE,
	SCHEMA,
	TAIL,
	inFolder
} = require('../../support/installed_profiles.cjs');

const UNTOUCHED = `${HEADER}[metrics]\nmetrics_enabled = false\n${TAIL}`;

/** The edit stops with a sentence; the settings and the folder stay as they were. */
function refusesEdit(source, message) {
	inFolder(source, ({ folder, file, prepare }) => {
		assert.throws(prepare, (error) => {
			assert.equal(error.message.split('\n')[0], message, source);
			return true;
		});
		assert.equal(fs.readFileSync(file, 'utf8'), source);
		assert.deepEqual(
			fs.readdirSync(folder).filter((name) => name.endsWith('.tmp')),
			[]
		);
	});
}

test('the comments join the three lines and nothing else moves', () => {
	for (const [name, wear] of [
		['Unix lines', (text) => text],
		['Windows lines', (text) => text.replace(/\n/g, '\r\n')],
		['a byte order mark', (text) => `\uFEFF${text}`]
	])
		inFolder(wear(NATIVE), ({ file, native, edit, prepare }) => {
			const answer = prepare();
			assert.equal(fs.readFileSync(file, 'utf8'), wear(EDITED), name);
			const [before, after] = [wear(NATIVE), wear(EDITED)].map(sha256);
			const untouched = sha256(wear(UNTOUCHED));
			const seen = {
				sha256: before,
				schema_version: SCHEMA,
				metrics_enabled: false,
				metrics_shortcut_typing: 'Ctrl+Alt+M',
				metrics_shortcut_apps: 'Ctrl+Alt+A',
				future_dashboard: { keep: 9, enabled: false },
				source_records_observed: 1
			};
			const receipt = {
				schema_version: 1,
				contract: 'offline-installed-user-edit',
				before_sha256: before,
				after_sha256: after,
				untouched_before_sha256: untouched,
				untouched_after_sha256: untouched,
				profile_schema_version: SCHEMA,
				preserved_records: 5,
				changed: true
			};
			assert.deepEqual(answer, {
				native_profile_before_edit: seen,
				installed_user_edit: receipt,
				saved_profile: { sha256: after, preserved_records: 5, schema_version: SCHEMA }
			});
			// What is kept beside the answer: both images of the file, both receipts.
			assert.equal(fs.readFileSync(`${native}.toml`, 'utf8'), wear(NATIVE));
			assert.equal(fs.readFileSync(`${edit}.toml`, 'utf8'), wear(EDITED));
			assert.equal(fs.readFileSync(native, 'utf8'), `${JSON.stringify(seen)}\n`);
			assert.equal(fs.readFileSync(edit, 'utf8'), `${JSON.stringify(receipt)}\n`);
			for (const kept of [native, `${native}.toml`, edit, `${edit}.toml`, file])
				assert.equal(fs.statSync(kept).mode & 0o777, 0o600, kept);
		});
});

test('settings already edited are written back as they are', () => {
	inFolder(EDITED, ({ file, prepare }) => {
		const answer = prepare();
		assert.equal(fs.readFileSync(file, 'utf8'), EDITED);
		assert.equal(answer.installed_user_edit.changed, false);
		assert.equal(answer.native_profile_before_edit.source_records_observed, 5);
	});
});

test('a section named by a quoted word, and a last line without an end, are read', () => {
	const module = '[hotstrings.modules."ext:a.b \\"c\\""]\non = true\n';
	const last = METRICS.trimEnd();
	inFolder(HEADER + module + last, ({ file, prepare }) => {
		prepare();
		const text = fs.readFileSync(file, 'utf8');
		assert.ok(text.startsWith(HEADER + module));
		assert.ok(text.endsWith('# retained foreign extension'));
	});
});

test('the section may come first, under its comment or without', () => {
	const comment = '# retained installed dashboard bindings\n';
	const rest = `[metrics]\nmetrics_enabled = false\n[_meta]\nschema_version = ${SCHEMA}\n`;
	for (const before of ['', comment])
		inFolder(before + METRICS + HEADER.trimEnd(), ({ file, prepare }) => {
			const { installed_user_edit: edit } = prepare();
			const text = fs.readFileSync(file, 'utf8');
			assert.equal(text, EDITED.slice(HEADER.length, -TAIL.length) + HEADER.trimEnd());
			assert.equal(edit.untouched_before_sha256, sha256(rest.trimEnd()));
			assert.equal(edit.untouched_after_sha256, sha256(rest.trimEnd()));
		});
});

test('the same names in another section are not the ones edited', () => {
	const other =
		'\n[other]\nmetrics_shortcut_typing = "F1"\nmetrics_shortcut_apps = "F2"\nfuture_dashboard = 1\n';
	inFolder(HEADER + METRICS + other, ({ file, prepare }) => {
		prepare();
		assert.ok(fs.readFileSync(file, 'utf8').endsWith(other));
	});
});

test('settings of another shape are left as they are', () => {
	for (const [source, message] of [
		[`${NATIVE}note = """a\nb"""\n`, 'Unsupported installed multiline source'],
		[`${NATIVE}note = '''a\nb'''\n`, 'Unsupported installed multiline source'],
		[`${NATIVE}[ spaced ]\n`, 'Unsupported installed section layout'],
		[`${NATIVE}  [indented]\n`, 'Unsupported installed section layout'],
		[`${NATIVE}[[list]]\n`, 'Unsupported installed section layout'],
		[`${NATIVE}[last] # note\n`, 'Unsupported installed section layout'],
		[
			NATIVE.replace('[metrics]', '# retained installed dashboard bindings\n\n[metrics]'),
			'Retained comment is outside its installed section'
		],
		[
			`${NATIVE}# retained installed dashboard bindings\n`,
			'Retained comment is outside its installed section'
		],
		[
			`# retained installed dashboard bindings\n# retained installed dashboard bindings\n${NATIVE}`,
			'Duplicate installed retained comment'
		],
		[
			NATIVE.replace('metrics_shortcut_typing =', '"metrics_shortcut_typing" ='),
			'Missing installed source records'
		],
		[
			NATIVE.replace(/^\[metrics\]\n((?:.*=.*\n)+)/m, (_, lines) =>
				lines.replace(/^/gm, 'metrics.').replace(/metrics\.$/, '')
			).replace(HEADER, '') + HEADER,
			'Missing installed source records'
		]
	])
		refusesEdit(source, message);
});

test('a file that is no text, or no file, is refused', () => {
	inFolder(Buffer.concat([Buffer.from(NATIVE), Buffer.from([0x23, 0xff, 0x0a])]), ({ prepare }) =>
		assert.throws(prepare, TypeError)
	);
	inFolder(NATIVE, ({ folder, file, prepare }) => {
		const real = path.join(folder, 'real.toml');
		fs.renameSync(file, real);
		fs.symlinkSync(real, file);
		assert.throws(prepare, { message: 'Installed source is not a regular file' });
		fs.unlinkSync(file);
		fs.mkdirSync(file);
		assert.throws(prepare, { message: 'Installed source is not a regular file' });
	});
});

test('a mark before the section itself is seen, and the edit refused', () =>
	inFolder(`\uFEFF${METRICS}${HEADER}`, ({ file, prepare }) => {
		// The comment would come before the mark, which no reader takes there.
		assert.throws(prepare, /Invalid TOML document/);
		assert.equal(fs.readFileSync(file, 'utf8'), `\uFEFF${METRICS}${HEADER}`);
	}));

test('two marks, a word that is no text and a table over several lines are read as they are', () => {
	const { inspectNativePriorProfile } = require('../../../compiled-upgrade-contract.cjs');
	const comment = '# retained installed dashboard bindings\n';
	const observed = (source) =>
		inFolder(source, ({ file }) => inspectNativePriorProfile(file, SCHEMA).source_records_observed);
	assert.equal(observed(`\uFEFF\uFEFF${NATIVE}`), 1);
	assert.equal(observed(`${comment}${NATIVE}`), 2);
	assert.equal(observed(`\uFEFF\uFEFF${comment}${NATIVE}`), 1, 'one mark is dropped, no more');
	inFolder(`\uFEFF\uFEFF# first\n${NATIVE}`, ({ file, prepare }) => {
		prepare();
		assert.equal(fs.readFileSync(file, 'utf8'), `\uFEFF\uFEFF# first\n${EDITED}`);
	});
	const broken = Buffer.concat([Buffer.from(`${NATIVE}# `), Buffer.from([0xff, 10])]);
	inFolder(broken, ({ file }) => assert.throws(() => inspectNativePriorProfile(file, SCHEMA)));
	const twice = NATIVE.replace(
		'[metrics]\n',
		'[metrics]\nother = {\nmetrics_shortcut_typing = "Ctrl+Alt+M"\n}\n'
	);
	refusesEdit(twice, 'Duplicate installed target key');
});
