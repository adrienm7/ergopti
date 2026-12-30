// tools/test/shipped_shell/lib/release_stage_world.cjs

/**
 * ==============================================================================
 * MODULE: Release Stage World
 * DESCRIPTION:
 * Plants a running app, a release archive and stand-ins of the macOS programs
 * release_stage.sh calls, then runs the script as the updater does. Real
 * programs of this host answer where they agree with those of macOS (digests,
 * archives, identities); codesign, ditto, PlistBuddy, plutil and curl are played.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { abs } = require('../../../lib/repo-paths.cjs');
const { HANG_BOUND_MS } = require('../../lib/hang-bound.cjs');
const { movedText, openStandIns, quote } = require('./moved_script.cjs');
const { DISPLAY } = require('./product_names.cjs');

const SCRIPT = abs('updater.package', '_generated/macos/adapters/release_stage.sh');
const URL = 'https://example.invalid/release.zip';
const VERSION = '9.8.7';
const BUNDLE = `${DISPLAY}.app`;
const TIMEOUT_MS = 90500;
const IDLE_MS = 15700;

const CURL = [
	'while [ "$#" -gt 0 ]; do [ "$1" != --output ] || destination="$2"; shift; done',
	'cp "$PAYLOAD" "$destination"'
].join('\n');
// GNU stat with the two formats of the BSD one the script asks for.
const STAT = 'format=%s; [ "$2" != %d:%i ] || format=%d:%i\nexec stat -c "$format" "$3"';
const PLUTIL = `sed -E 's/.*"'"$2"'":"?([^",}]*).*/\\1/; s/\\\\\\\\/\\\\/g' "\${@: -1}"`;
const DITTO = 'mkdir -p "$4" && cp -R "$APP_TREE/." "$4"';
const CODESIGN = [
	'if [ "$1" = -d ]; then printf "%b" "$DISPLAYED" >&2; exit 0; fi',
	'[ -d "${@: -1}" ]'
].join('\n');
const LAUNCHER = [
	'request=$(cat)',
	'destination=$(sed -E \'s/.*"output":"([^"]*).*/\\1/; s/\\\\\\\\/\\\\/g\' <<< "$request")',
	'cp "$PAYLOAD" "$destination"',
	'[ -z "${DURING:-}" ] || eval "$DURING"',
	'printf "%b" "$RECEIPT"',
	'exit "${LAUNCHER_STATUS:-0}"'
].join('\n');

/** The line the native downloader prints. */
const receipt = (reason, success = reason === 'complete') =>
	`{"version":1,"success":${success},"reason":"${reason}"}\n`;

/**
 * Plants one update ready to be staged.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 * @param {{format?: string, name?: string}} [options] The archive's format and the stage's name.
 */
function plantRelease({ folder, plant }, { format = 'zip', name = 'stage' } = {}) {
	const base = folder();
	const standIns = openStandIns(base);
	const tree = path.join(base, 'tree');
	plant(path.join(tree, BUNDLE, 'Contents', 'Info.plist'));
	const payload = path.join(base, 'payload');
	if (format === 'zip') plant(payload, 'zipped application\n');
	else spawnSync('tar', ['-cJf', payload, '-C', tree, BUNDLE]);
	const running = path.join(base, 'Running.app');
	const launcher = path.join(running, 'Contents', 'MacOS', DISPLAY);
	const log = path.join(base, 'launcher');
	plant(
		launcher,
		`#!/bin/bash\nPATH=/usr/bin:/bin\nprintf '%s\\n' "$@" >> ${quote(log)}\n${LAUNCHER}\n`,
		0o755
	);
	const identity = fs.statSync(launcher);
	const stage = path.join(base, name);
	const digest = createHash('sha256').update(fs.readFileSync(payload)).digest('hex');
	for (const program of ['mkdir', 'rm', 'sed', 'tar']) standIns.stub(program);
	standIns.stub('curl', CURL);
	standIns.stub('stat', STAT);
	standIns.stub('plutil', PLUTIL);
	standIns.stub('shasum', 'exec sha256sum "$3"');
	standIns.stub('ditto', DITTO);
	standIns.stub('PlistBuddy', `echo ${VERSION}`);
	standIns.stub('codesign', CODESIGN);
	const script = path.join(base, 'release_stage.sh');
	fs.writeFileSync(script, movedText(SCRIPT, standIns.tools));
	const request = {
		version: 1,
		url: URL,
		sha256: digest,
		output: path.join(stage, `release.${format}`),
		timeout_ms: TIMEOUT_MS,
		idle_timeout_ms: IDLE_MS
	};
	const at = {
		...standIns,
		base,
		stage,
		digest,
		running,
		launcher,
		request,
		archive: request.output,
		app: path.join(stage, 'app', BUNDLE),
		args: [URL, digest, stage, VERSION, running, format, BUNDLE],
		env: {
			PATH: '/usr/bin:/bin',
			LC_ALL: 'C',
			PAYLOAD: payload,
			APP_TREE: tree,
			RECEIPT: receipt('complete'),
			DISPLAYED: 'Executable=x\\ndesignated => identifier "app"\\n',
			ERGOPTI_RELEASE_STAGE_TIMEOUT_MS: String(TIMEOUT_MS),
			ERGOPTI_RELEASE_STAGE_IDLE_MS: String(IDLE_MS),
			ERGOPTI_LAUNCHER_EXECUTABLE: launcher,
			ERGOPTI_LAUNCHER_DEVICE: String(identity.dev),
			ERGOPTI_LAUNCHER_INODE: String(identity.ino)
		},
		/** The arguments of every download the native owner was asked for. */
		downloads: () => (fs.existsSync(log) ? fs.readFileSync(log, 'utf8').trim().split('\n') : [])
	};
	at.run = (env = {}, args = at.args) => {
		const asked = { ERGOPTI_RELEASE_STAGE_REQUEST: JSON.stringify(at.request), ...at.env, ...env };
		// An empty value is one the updater did not give.
		for (const [key, value] of Object.entries(asked)) if (value === undefined) delete asked[key];
		const result = spawnSync('/bin/sh', [script, ...args], {
			cwd: base,
			encoding: 'utf8',
			env: asked,
			timeout: HANG_BOUND_MS
		});
		if (result.error) throw result.error;
		return result;
	};
	return at;
}

module.exports = { BUNDLE, IDLE_MS, TIMEOUT_MS, URL, VERSION, plantRelease, receipt };
