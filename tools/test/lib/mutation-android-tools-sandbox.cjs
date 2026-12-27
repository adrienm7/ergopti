// tools/test/lib/mutation-android-tools-sandbox.cjs

/**
 * ==============================================================================
 * MODULE: Android Tools Sandbox
 * DESCRIPTION:
 * A temporary repository for the Android tools: path id `a.b` is the folder `a.b`
 * of the sandbox. The real tool runs in a child process against it, so that no
 * test writes in the checkout or needs an Android SDK.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./hang-bound.cjs');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const HOOK = path.join(__dirname, 'mutation-android-tools-hook.cjs');
/** Where the stand-in manifest says a release keeps its files. */
const RELEASES = 'https://releases.example/{tag}/{asset}';

/** The real source of one Android tool. */
const toolSource = (name) => repoPaths.abs('ergoptia.android', 'tools', name);

/** A new sandbox, removed when the test ends. */
function sandbox() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'android-tools-'));
	process.on('exit', () => fs.rmSync(root, { recursive: true, force: true }));
	const at = (...parts) => path.join(root, ...parts);
	const plant = (file, text, mode) => {
		fs.mkdirSync(path.dirname(at(file)), { recursive: true });
		fs.writeFileSync(at(file), text);
		if (mode !== undefined) fs.chmodSync(at(file), mode);
	};
	const read = (file) => fs.readFileSync(at(file), 'utf8');
	plant(
		'fake-paths.cjs',
		`const path = require('node:path');
module.exports = {
	REPO_ROOT: __dirname,
	abs: (...parts) => path.join(__dirname, ...parts),
	manifest: { release_download: ${JSON.stringify(RELEASES)} }
};
`
	);
	plant(
		'fake-products.cjs',
		`module.exports = {
	manifest: { reverse_dns: { current: 'org.example' }, products: { app: { current: { display: 'Shown App' } } } },
	name: (product, key) => product + '-' + key
};
`
	);

	/** Every file of the sandbox with its content, to prove where a tool wrote. */
	const snapshot = () =>
		Object.fromEntries(
			fs
				.readdirSync(root, { recursive: true, withFileTypes: true })
				.filter((entry) => entry.isFile())
				.map((entry) => path.join(entry.parentPath, entry.name))
				.map((file) => [path.relative(root, file), fs.readFileSync(file, 'latin1')])
		);

	const node = (args, env = {}) =>
		childProcess.spawnSync(
			process.execPath,
			['--experimental-strip-types', '--no-warnings', '--require', HOOK, ...args],
			{
				cwd: root,
				encoding: 'utf8',
				// The release and the carried words of the host never reach a build.
				env: {
					...process.env,
					ANDROID_RELEASE_TAG: '',
					ANDROID_CARRY_WORDS: '',
					ANDROID_SANDBOX: root,
					...env
				},
				timeout: HANG_BOUND_MS
			}
		);

	return { root, at, plant, read, snapshot, node };
}

module.exports = { sandbox, toolSource, RELEASES };
