// tools/test/shipped_shell/release_stage_verification.test.cjs

/**
 * ==============================================================================
 * MODULE: Release Stage Verification
 * DESCRIPTION:
 * Runs the macOS release_stage.sh from the downloaded archive to READY: its
 * digest, its content, its version and the signature of the running app. An app
 * is named ready only once every one of them holds.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { BUNDLE, plantRelease } = require('./lib/release_stage_world.cjs');

linuxOnly('Release Stage Verification');

const cases = openCases('release stage verification');
const { check, finish } = cases;
const plant = (options) => plantRelease(cases, options);
const VERIFY = ['--verify', '--deep', '--strict', '-R'];

/** A refusal once the archive is there: its status, no app named, no stage left. */
const refusal = (name, status, arrange, options) =>
	check(name, () => {
		const at = plant(options);
		const run = at.run(arrange(at) || {}, at.args);
		assert.deepEqual([run.status, run.stdout], [status, '']);
		assert.ok(!fs.existsSync(at.stage), 'the stage is gone');
	});

/** The two archives a release ships as. */
function accepted() {
	for (const format of ['zip', 'tar.xz'])
		check(`a ${format} release is unpacked, verified and named`, () => {
			const at = plant({ format });
			const run = at.run();
			assert.deepEqual([run.status, run.stdout, run.stderr], [0, `READY ${at.app}\n`, '']);
			assert.ok(fs.existsSync(`${at.app}/Contents/Info.plist`));
			assert.ok(!fs.existsSync(at.archive), 'the archive is not kept');
			assert.deepEqual(at.calls('codesign'), [
				['-d', '-r-', at.running],
				[...VERIFY, '=identifier "app"', at.app]
			]);
			assert.deepEqual(at.calls('PlistBuddy'), [
				['-c', 'Print :CFBundleShortVersionString', `${at.app}/Contents/Info.plist`]
			]);
			assert.deepEqual(
				at.calls('ditto'),
				format === 'zip' ? [['-x', '-k', at.archive, `${at.stage}/app`]] : []
			);
		});
	check('a stage whose name holds a backslash is verified', () => {
		const at = plant({ name: 'back\\slash' });
		assert.equal(at.run().status, 0);
	});
	check('a designation codesign wrote as a comment is read', () => {
		const at = plant();
		assert.equal(at.run({ DISPLAYED: '# designated => anchor apple\\n' }).status, 0);
		assert.deepEqual(at.calls('codesign')[1], [...VERIFY, '=anchor apple', at.app]);
	});
}

/** The digest and the content of the archive. */
function archives() {
	refusal('an archive with another digest is refused', 21, (at) => {
		fs.appendFileSync(at.env.PAYLOAD, 'more');
	});
	refusal('an archive whose digest cannot be read is refused', 20, (at) =>
		at.hook('shasum', 'sha256sum "$3"; exit 1')
	);
	refusal('a zip that does not open is refused', 22, (at) =>
		at.hook('ditto', 'mkdir -p "$4"; cp -R "$APP_TREE/." "$4"; exit 1')
	);
	refusal(
		'a tar.xz that does not open is refused',
		22,
		(at) => at.hook('tar', 'tar "$@"; exit 1'),
		{ format: 'tar.xz' }
	);
	refusal(
		'a stage without room for the app is refused',
		22,
		(at) => at.hook('mkdir', 'mkdir "$@"; exit 1', 2),
		{ format: 'tar.xz' }
	);
	refusal('an archive without the app is refused', 23, (at) => {
		fs.renameSync(`${at.env.APP_TREE}/${BUNDLE}`, `${at.env.APP_TREE}/Other.app`);
	});
	refusal('an app whose version cannot be read is refused', 24, (at) =>
		at.hook('PlistBuddy', 'echo 9.8.7; exit 1')
	);
	refusal('an app of another version is refused', 25, (at) =>
		at.hook('PlistBuddy', 'echo 9.8.6; exit 0')
	);
}

/** The new app must satisfy the requirement of the running one. */
function signatures() {
	refusal('a running app whose signature cannot be read is refused', 26, (at) =>
		at.hook('codesign', 'printf "%b" "$DISPLAYED" >&2; exit 1', 1)
	);
	for (const [name, DISPLAYED] of [
		['without a requirement', 'Executable=x\\n'],
		['with two requirements', 'designated => a\\ndesignated => b\\n'],
		['with a requirement of each form', 'designated => a\\n# designated => b\\n'],
		['with an empty requirement', 'designated => \\n'],
		['with a requirement and an empty one', 'designated => \\ndesignated => a\\n'],
		['with an empty requirement after its own', 'designated => a\\ndesignated => \\n']
	])
		refusal(`a running app ${name} is refused`, 26, () => ({ DISPLAYED }));
	for (const [call, name] of [
		[1, 'counted'],
		[2, 'read']
	])
		refusal(`a requirement that cannot be ${name} is refused`, 26, (at) =>
			at.hook('sed', 'sed "$@"; exit 1', call)
		);
	refusal('an app the running one’s requirement does not accept is refused', 27, (at) =>
		at.hook('codesign', 'exit 3', 2)
	);
	check('an archive that cannot be removed keeps no stage', () => {
		const at = plant();
		at.hook('rm', 'exit 1', 1);
		const run = at.run();
		assert.deepEqual([run.status, run.stdout], [28, '']);
		assert.match(run.stderr, /could not be retired/);
		assert.ok(!fs.existsSync(at.stage));
	});
}

try {
	accepted();
	archives();
	signatures();
} finally {
	finish();
}
