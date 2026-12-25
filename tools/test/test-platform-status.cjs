// tools/test/test-platform-status.cjs

/**
 * ==============================================================================
 * MODULE: Platform Status Gate
 * DESCRIPTION:
 * The maturity of the app on a platform is stated in one place, and every
 * mention follows it: the site's badge, the marked documents, the release notes.
 *
 * ROOT CAUSE:
 * platform_parity.toml said Linux was a beta while the README, the app's README,
 * the development guide and the release notes still said alpha: each had typed the
 * word, so moving Linux on changed the site alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');
const { OUTPUTS } = require('../codegen/codegen-platform-status.cjs');
const status = require('../lib/platform-status.cjs');

const ROOT = repoPaths.REPO_ROOT;
const RELEASE_ACTION = repoPaths.rel('github', 'actions/publish-release/action.yml');
const read = (file) => fs.readFileSync(path.join(ROOT, file), 'utf8');
/** The tracked text files holding a pattern: Git reads the tree far faster than one file at a time. */
const holding = (pattern) => gitPaths(ROOT, ['grep', '-lIiE', '-z', pattern]);

const WORD = '(?:alpha|beta|bêta)';
const PLATFORM = '(?:linux|android)';
/** A platform and a maturity in one breath. */
const TOGETHER = new RegExp(
	`(?<![\\w/.])${PLATFORM}\\b[^.\\n/]{0,24}?(?<![\\w:./-])${WORD}\\b|(?<![\\w:./-])${WORD}\\b[^.\\n/]{0,24}?(?<![\\w/.])${PLATFORM}\\b`,
	'i'
);
/** The word alone, where a text about our app has no other use for it. */
const ALONE = new RegExp(`(?<![\\w:./-])${WORD}\\b`, 'i');

const TEXT = /\.(?:md|json|toml|yml|yaml|svelte|m?js|cjs|ts|html|xml|java|sh|py|lua|ahk|txt)$/;
/** Tests name what they check, audits are dated records, generated files carry the value itself. */
const EXEMPT = /(?:^|\/)(?:tests?|_generated|audits|history)\/|(?:^|\/)CHANGELOG\.md$/;
const STRICT = [
	/^README\.md$/,
	new RegExp(`^${repoPaths.rel('docs', 'development.md')}$`),
	/^\.github\//,
	new RegExp(`^${repoPaths.rel('site.lib', 'i18n/locales')}/`),
	new RegExp(`^${repoPaths.rel('i18n', 'data/locales')}/`)
];

/**
 * The lines of a file that type a maturity.
 * @param {string} file Its repository-relative path.
 * @param {string} text Its text.
 * @returns {string[]} « path:line: text ».
 */
function typed(file, text) {
	const forbidden = STRICT.some((rule) => rule.test(file)) ? ALONE : TOGETHER;
	return text
		.replace(status.MARKER, '$1$3')
		.split('\n')
		.flatMap((line, i) => (forbidden.test(line) ? [`${file}:${i + 1}: ${line.trim()}`] : []));
}

function checkReader() {
	const declared = require('smol-toml').parse(read(status.SOURCE)).platform_status;
	for (const os of status.PLATFORMS)
		assert.equal(
			status.statusOf(os),
			declared[os]?.status ?? null,
			`${os}: the TOML parser agrees`
		);
	assert.ok(Object.keys(declared).every((os) => status.PLATFORMS.includes(os)));
	assert.equal(
		status.statusOf('linux', '[platform_status.linux]\r\nstatus = "gamma"\r\n'),
		'gamma'
	);
	assert.equal(status.statusOf('linux', ''), null, 'No table, no maturity');
	for (const broken of ['', 'state = "gamma"', 'status = ""', 'status = "Not ready"'])
		assert.throws(
			() => status.statusOf('linux', `[platform_status.linux]\n${broken}\n`),
			/must be followed by status/
		);
	assert.throws(() => status.statusOf('amiga'), /no platform/);
	assert.throws(() => status.titleOf('linux', ''), /reword its text/);
	const run = (...args) =>
		execFileSync(process.execPath, [repoPaths.abs('tools.lib', 'platform-status.cjs'), ...args], {
			encoding: 'utf8',
			stdio: ['ignore', 'pipe', 'ignore']
		});
	const word = status.statusOf('android');
	assert.equal(run('android'), `${word}\n`);
	assert.equal(run('android', '--title'), `${word[0].toUpperCase()}${word.slice(1)}\n`);
	assert.throws(() => run('android', '--shout'));
	assert.throws(() => run());
}

function checkMarkers() {
	const marked = (word) => `In <!-- platform-status:linux -->${word}<!-- /platform-status -->.`;
	assert.equal(
		status.fillMarkers(marked('old'), () => 'gamma'),
		marked('gamma')
	);
	assert.throws(() => status.fillMarkers(marked('old'), () => null), /remove its platform-status/);
	assert.throws(
		() => status.fillMarkers(marked('old').replace('linux', 'amiga'), () => 'gamma'),
		/no platform/
	);
	for (const file of OUTPUTS) {
		const text = read(file);
		assert.ok(text.match(status.MARKER), `${file}: a listed document has a marker`);
		assert.equal(status.fillMarkers(text), text, `${file}: run npm run gen:platform-status`);
	}
	const unlisted = holding('<!-- platform-status:[a-z]+ -->').filter(
		(file) => file.endsWith('.md') && !OUTPUTS.includes(file)
	);
	assert.deepEqual(unlisted, [], 'A marked document is listed in codegen-platform-status.cjs');
}

function checkNobodyTypesIt() {
	// The words the gate exists for, then what it must leave alone.
	for (const line of [
		'| The app on Linux (alpha) | The .deb |',
		'## Linux driver (alpha)',
		'Une version bêta pour Android'
	])
		assert.equal(typed('other.md', line).length, 1, line);
	const [, notes] = ['', '> **Alpha.** CI exercises virtual input devices.'];
	assert.equal(typed(RELEASE_ACTION, notes).length, 1);
	for (const line of [
		'<View android:alpha="0.5" />',
		'In <!-- platform-status:linux -->beta<!-- /platform-status --> on Linux',
		'linux/beta.lua'
	])
		assert.deepEqual(typed('other.md', line), [], line);
	const files = holding('alpha|b(e|ê)ta').filter(
		(file) => TEXT.test(file) && !EXEMPT.test(file) && file !== status.SOURCE
	);
	assert.ok(files.length > 100, 'The scan reads the repository');
	for (const rule of STRICT)
		assert.ok(
			gitPaths(ROOT, ['ls-files', '-z']).some((file) => rule.test(file)),
			`${rule} names files`
		);
	assert.deepEqual(
		files.flatMap((file) => typed(file, read(file))),
		[],
		`The maturity comes from ${status.SOURCE}: read it (platform-status.cjs), never type it`
	);
}

function checkReleaseNotes() {
	const action = read(RELEASE_ACTION);
	const reader = repoPaths.rel('tools.lib', 'platform-status.cjs');
	assert.ok(action.includes(`linux_status="$(node ${reader} linux --title)"`));
	assert.match(action, /\*\*\$\{linux_status\}\.\*\*/);
}

checkReader();
checkMarkers();
checkNobodyTypesIt();
checkReleaseNotes();
console.log(`platform status: ${status.PLATFORMS.length} platforms, one source OK`);
