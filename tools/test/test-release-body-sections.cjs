// tools/test/test-release-body-sections.cjs

/**
 * ==============================================================================
 * MODULE: Release Body Sections Regression Test
 * DESCRIPTION:
 * The in-app Versions pages must show a release's changelog before its
 * downloads, whatever order github.com needs. The shared splitter
 * (common/ui/changelog/release_body.js) is replayed against every body format
 * CI has published, against the body the current workflow actually writes, and
 * against a body rebuilt from the public Atom feed.
 *
 * ROOT CAUSE ENCODED:
 * de5ef9ebf moved the downloads above a folded changelog for github.com, and
 * every in-app viewer rendered the body verbatim, so the changelog ended up
 * last, behind literal <details> tags. Nothing in the body marked where a
 * section started, so no viewer could reorder it.
 *
 * FEATURES & RATIONALE:
 * 1. Real CI body: the release-body step of .github/workflows/ci-release.yml is
 *    interpreted (heredocs, echo lines inside the body group, the changelog
 *    sed) instead of being copied into a fixture, so a workflow edit that drops
 *    or garbles a section marker fails here. An unrecognised statement throws
 *    rather than being skipped.
 * 2. Shared vectors: common/tests/corpus/updater/release_body_vectors.json is
 *    the cross-driver contract; the Windows native notes view replays the same
 *    file through its port.
 * 3. Atom path: GitHub strips comments from rendered notes, so a feed body has
 *    no markers and must split on the fold and headings.
 * 4. Versions page: every fixture goes through the real page (recording DOM):
 *    the changelog section comes first and expanded, the downloads follow
 *    collapsed, and no fold, summary, anchor or marker line survives as text.
 * 5. Update prompt pane: common/ui/release_notes/ (the Windows prompt's notes)
 *    shows the changelog only, posts link clicks with its seeded session, and
 *    refuses to start without a seeded body.
 * 6. Update-check window: the same renderer shows the offered release's
 *    changelog in place when the host seeds it (macOS and Linux), posts a link
 *    click as open_url with the URL only, and shows no pane without a seed.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const products = require('../lib/product/products.cjs');
const { fillCatalogue } = products;

const fs = require('fs');
const path = require('path');
const vm = require('vm');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { byTag, runPage, textNodes } = require('./support/changelog-page-dom.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const SHARED = path.join(ROOT, 'apps', 'ergoptia', 'src', 'common');
const CHANGELOG_UI = path.join(SHARED, 'ui', 'changelog');
const CORPUS = path.join(SHARED, 'tests', 'corpus', 'updater');
// The release body is written by the shared publication action that
// ci-release.yml and prerelease-fast.yml both run.
const WORKFLOW = path.join(ROOT, '.github', 'actions', 'publish-release', 'action.yml');
const BODY_STEP = 'Write release body with platform sections';
const signing = require('../ci/release/windows-stable-signing.cjs');
const { stageOf } = require('../lib/platform-stages.cjs');
const { NOTICES, noticeName } = require('../build/build-computer-words.cjs');
const crypto = require('node:crypto');
const MIN_VECTORS = 8;
const EN = fillCatalogue(
	JSON.parse(
		fs.readFileSync(path.join(SHARED, 'core', 'i18n', 'data', 'locales', 'en.json'), 'utf8')
	)
);
/** The one optional file of a release, with the offline one beside it. */
const ANDROID_APK = `${products.name('app', 'asset_stem')}-android.apk`;
/** The one that carries its languages, there only when they are published. */
const OFFLINE_APK = ANDROID_APK.replace('.apk', '-offline.apk');
const IOS_IPA = `${products.name('app', 'asset_stem')}-ios.ipa`;
const OFFLINE_IPA = IOS_IPA.replace('.ipa', '-offline.ipa');
/** The license of the words, which the job that makes them attaches with them. */
const WORDS_NOTICE = noticeName(NOTICES[0]);
/** The site's page that says how to install it, « downloadIos » among its routes. */
const IOS_PAGE = '/download/ios';
const CI_ENV = {
	VERSION: '1.2.3',
	TAG: 'v1.2.3',
	CHANNEL: 'main',
	GITHUB_REPOSITORY: 'adrienm7/ergopti',
	GITHUB_REPOSITORY_OWNER: 'adrienm7',
	GITHUB_RUN_ID: '4242',
	LINUX_BUNDLE_ASSET: JSON.parse(
		fs.readFileSync(path.join(SHARED, 'updater', 'data', 'defaults.json'), 'utf8')
	).release_assets.linux_bundle,
	RUNNER_TEMP: '/tmp/runner',
	PLATFORMS: 'windows,macos,linux',
	FAST: 'false',
	NOTES: '',
	RELEASE_SHA: 'a'.repeat(40)
};

const failures = [];

function expect(condition, message) {
	if (!condition) failures.push(message);
}

// ==========================================
// ==========================================
// ======= 1/ Page Modules =================
// ==========================================
// ==========================================

/** Loads the splitter and the feed reader exactly as the page ships them. */
function loadModules() {
	const sandbox = { console, URL };
	sandbox.window = sandbox;
	vm.createContext(sandbox);
	const generated = path.join(CHANGELOG_UI, '..', '_generated', 'identifiers.js');
	vm.runInContext(fs.readFileSync(generated, 'utf8'), sandbox, { filename: 'identifiers.js' });
	for (const file of ['release_body.js', 'atom_feed.js']) {
		vm.runInContext(fs.readFileSync(path.join(CHANGELOG_UI, file), 'utf8'), sandbox, {
			filename: file
		});
	}
	if (typeof sandbox.splitReleaseBody !== 'function')
		throw new Error('release_body.js exports no splitReleaseBody');
	return sandbox;
}

// ==========================================
// ==========================================
// ======= 2/ CI Release Body ==============
// ==========================================
// ==========================================

// Changelog shaped like tools/build/build_changelog.py output, including a
// commit body that mentions the structural tokens in prose.
const CHANGELOG_MD = [
	'## Changelog',
	'',
	'_Commits since [`v1.2.2`](https://github.com/adrienm7/ergopti/releases/tag/v1.2.2)._',
	'',
	'### Features',
	'',
	'- **Changelog: Show the changelog first**',
	'  The body explains why, and mentions <details> and ## Downloads in prose.',
	'### Fix',
	'',
	'- **Ci: Mark the release body sections**',
	'---',
	''
].join('\n');

/** Returns the `run: |` script of the release-body step, dedented. */
function releaseBodyScript() {
	const lines = fs.readFileSync(WORKFLOW, 'utf8').replace(/\r\n?/g, '\n').split('\n');
	const nameAt = lines.findIndex((line) => line.trim() === `- name: ${BODY_STEP}`);
	if (nameAt === -1) throw new Error(`the publication action has no "${BODY_STEP}" step`);
	const stepIndent = lines[nameAt].indexOf('-');
	let runAt = -1;
	for (let i = nameAt + 1; i < lines.length; i++) {
		if (lines[i].trim() !== '' && lines[i].search(/\S/) <= stepIndent) break;
		if (/^\s*run: \|\s*$/.test(lines[i])) {
			runAt = i;
			break;
		}
	}
	if (runAt === -1) throw new Error(`the "${BODY_STEP}" step has no run: | block`);
	const keyIndent = lines[runAt].search(/\S/);
	const block = [];
	for (let i = runAt + 1; i < lines.length; i++) {
		if (lines[i].trim() !== '' && lines[i].search(/\S/) <= keyIndent) break;
		block.push(lines[i]);
	}
	const indent = Math.min(...block.filter((l) => l.trim() !== '').map((l) => l.search(/\S/)));
	return block.map((l) => l.slice(indent));
}

/** Expands $VAR / ${VAR} and the backslash escapes of one bash context. */
function expand(text, env, escapable) {
	let out = '';
	for (let i = 0; i < text.length; i++) {
		const ch = text[i];
		if (ch === '\\' && i + 1 < text.length && escapable.includes(text[i + 1])) {
			out += text[++i];
			continue;
		}
		if (ch === '$') {
			if (text[i + 1] === '(') throw new Error(`command substitution is not modelled: ${text}`);
			const m = /^\$(?:\{([A-Za-z_][A-Za-z0-9_]*)\}|([A-Za-z_][A-Za-z0-9_]*))/.exec(text.slice(i));
			if (!m) throw new Error(`unsupported expansion in: ${text}`);
			const name = m[1] || m[2];
			if (!Object.prototype.hasOwnProperty.call(env, name))
				throw new Error(`unknown variable $${name}`);
			out += env[name];
			i += m[0].length - 1;
			continue;
		}
		if (ch === '`') throw new Error(`unescaped backtick substitution in: ${text}`);
		out += ch;
	}
	return out;
}

/**
 * Interprets the release-body step for one set of inputs and returns the
 * body file it writes.
 */
function buildCiBody(
	inputs,
	changelog,
	script = releaseBodyScript(),
	signingNow = new Date(),
	signingFixture = null
) {
	const env = { ...inputs };
	let body = '';
	let inGroup = false;
	// One entry per open `if`: whether its branch runs.
	const conditions = [];
	let firstSection = true;
	const platforms = String(env.PLATFORMS ?? '').split(',');
	for (let i = 0; i < script.length; i++) {
		const line = script[i];
		const trimmed = line.trim();
		const skipping = conditions.includes(false);
		if (trimmed === '' || trimmed.startsWith('#')) continue;
		// A heredoc is consumed whole, written only when its branch runs.
		const heredoc = /^(cat|plus_section) >> "\$body_file" << EOF$/.exec(trimmed);
		if (heredoc) {
			let text = '';
			for (i++; i < script.length && script[i] !== 'EOF'; i++) {
				text += expand(script[i], env, '$`\\') + '\n';
			}
			if (i >= script.length) throw new Error('unterminated heredoc in the release-body step');
			if (skipping) continue;
			if (heredoc[1] === 'plus_section') {
				body += firstSection ? '\n' : '\n---\n\n';
				firstSection = false;
			}
			body += text;
			continue;
		}
		// The platform and fast helpers: one-line definition, the input guard,
		// and the section separator function (modelled by plus_section above).
		if (trimmed === 'has() { [[ ",$PLATFORMS," == *",$1,"* ]]; }') continue;
		if (trimmed === 'case "$FAST" in') {
			if (!['true', 'false'].includes(env.FAST)) throw new Error(`fast is '${env.FAST}'`);
			for (i++; i < script.length && script[i].trim() !== 'esac'; i++);
			continue;
		}
		if (trimmed === 'first_section=true') continue;
		if (trimmed === 'plus_section() {') {
			for (i++; i < script.length && script[i] !== '}'; i++);
			if (i >= script.length) throw new Error('unterminated plus_section definition');
			continue;
		}
		const platform = /^if has (windows|macos|linux); then$/.exec(trimmed);
		if (platform) {
			conditions.push(platforms.includes(platform[1]));
			continue;
		}
		if (trimmed === 'if [ "$FAST" = true ]; then') {
			conditions.push(env.FAST === 'true');
			continue;
		}
		if (trimmed === 'if [ -n "$NOTES" ]; then') {
			conditions.push(Boolean(env.NOTES));
			continue;
		}
		if (
			trimmed === 'node tools/ci/release/windows-stable-signing.cjs --publication-admit >/dev/null'
		) {
			let notice = '';
			if (signingFixture) {
				signing.requireFreshUnsigned(env.ERGOPTI_WINDOWS_CREATE_RELEASE);
				signing.validateReceipt(
					signingFixture.receipt,
					signing.environmentContext(env),
					env.GITHUB_SHA,
					signingFixture.checkout,
					crypto.createHash('sha256').update(signingFixture.image).digest('hex'),
					signingNow,
					signing.EXCEPTION_RECORD
				);
				notice = signing.notice(env.GITHUB_SHA, env.ERGOPTI_DEV_RELEASE_TAG);
			} else if (env.ERGOPTI_DEV_RELEASE_CHANNEL === signing.STABLE_CHANNEL) {
				assert.equal(
					env.ERGOPTI_WINDOWS_SIGNING_CONFIGURED,
					'true',
					'a stable body without an unsigned receipt requires the full signing configuration'
				);
			}
			assert.equal(
				env.ERGOPTI_WINDOWS_SIGNING_QUALIFICATION_NOTE || '',
				notice,
				'the public Windows notice must be the actual admitted artifact-bound text'
			);
			continue;
		}
		if (trimmed === 'if [ -n "${ERGOPTI_WINDOWS_SIGNING_QUALIFICATION_NOTE:-}" ]; then') {
			conditions.push(Boolean(env.ERGOPTI_WINDOWS_SIGNING_QUALIFICATION_NOTE));
			continue;
		}
		if (
			trimmed ===
			'printf \'\\n## Windows signature qualification\\n\\n%s\\n\' "$ERGOPTI_WINDOWS_SIGNING_QUALIFICATION_NOTE" >> "$body_file"'
		) {
			if (skipping) continue;
			body +=
				'\n## Windows signature qualification\n\n' +
				env.ERGOPTI_WINDOWS_SIGNING_QUALIFICATION_NOTE +
				'\n';
			continue;
		}

		// The APK of the release is there only when its job signed one.
		if (trimmed === `if [ -s release-assets/${ANDROID_APK} ]; then`) {
			conditions.push(env.ANDROID_APK === true);
			continue;
		}
		if (trimmed === `if [ -s release-assets/${OFFLINE_APK} ]; then`) {
			conditions.push(env.OFFLINE_APK === true);
			continue;
		}
		if (trimmed === `if [ -s release-assets/${WORDS_NOTICE} ]; then`) {
			conditions.push(env.WORDS === true);
			continue;
		}
		if (trimmed === `if [ -s release-assets/${IOS_IPA} ]; then`) {
			conditions.push(env.IOS_IPA === true);
			continue;
		}
		if (trimmed === `if [ -s release-assets/${OFFLINE_IPA} ]; then`) {
			conditions.push(env.OFFLINE_IPA === true);
			continue;
		}
		// `[ -s file ]` is true for a non-empty changelog file only.
		if (trimmed === 'if [ -s "$RUNNER_TEMP/changelog.md" ]; then') {
			conditions.push(changelog !== '');
			continue;
		}
		if (trimmed === 'fi') {
			if (conditions.length === 0) throw new Error('fi closes no condition');
			conditions.pop();
			continue;
		}
		if (skipping) continue;
		// printf with a literal format and quoted variables, inside the group.
		const printf = /^printf '([^']*)'((?: "\$[A-Za-z_][A-Za-z0-9_]*")*)$/.exec(trimmed);
		if (printf && inGroup) {
			const args = [...printf[2].matchAll(/"\$([A-Za-z_][A-Za-z0-9_]*)"/g)].map((m) => {
				if (!Object.hasOwn(env, m[1])) throw new Error(`unknown variable $${m[1]}`);
				return env[m[1]];
			});
			const parts = printf[1].split('%s');
			if (parts.length - 1 !== args.length) throw new Error(`printf arity: ${trimmed}`);
			body += parts
				.map((part, index) => part + (index < args.length ? args[index] : ''))
				.join('')
				.replace(/\\n/g, '\n');
			continue;
		}
		if (trimmed === '{') {
			inGroup = true;
			continue;
		}
		if (trimmed === '} >> "$body_file"') {
			inGroup = false;
			continue;
		}
		const echo = /^echo "((?:[^"\\]|\\.)*)"$/.exec(trimmed);
		if (echo) {
			if (inGroup) body += expand(echo[1], env, '$`"\\') + '\n';
			continue;
		}
		const sed = /^sed '\/(.+)\/d' "\$RUNNER_TEMP\/changelog\.md"$/.exec(trimmed);
		if (sed) {
			if (!inGroup) throw new Error('the changelog sed writes outside the body group');
			const drop = new RegExp(sed[1].replace(/\[\[:space:\]\]/g, '[ \\t]'));
			body += changelog
				.split('\n')
				.filter((l) => !drop.test(l))
				.join('\n');
			continue;
		}
		// The minimum system comes from the real generator the step runs.
		const stage = /^([a-z]+)_stage="\$\(node \S+\/platform-stages\.cjs notice \1\)"$/.exec(trimmed);
		if (stage) {
			env[`${stage[1]}_stage`] = stageOf(stage[1]).notice;
			continue;
		}
		if (/^minimum_system="\$\(node \S+\/release-minimum-system\.cjs line\)"$/.test(trimmed)) {
			env.minimum_system = require('../build/release-minimum-system.cjs').line();
			continue;
		}
		// The cask token comes from the real generator the step runs.
		if (trimmed === 'cask="$(node tools/build/homebrew-cask.cjs --token "$CHANNEL")"') {
			env.cask = require(path.join(ROOT, 'tools', 'build', 'homebrew-cask.cjs')).tokenForChannel(
				env.CHANNEL
			);
			continue;
		}
		if (
			trimmed === 'set -euo pipefail' ||
			trimmed === 'body_file="$(mktemp)"' ||
			trimmed.startsWith('gh release edit ')
		) {
			continue;
		}
		throw new Error(`unmodelled statement in the release-body step: ${trimmed}`);
	}
	if (inGroup) throw new Error('the body group never closes');
	if (conditions.length !== 0) throw new Error('a condition never closes');
	return body;
}

function checkCiBody(modules) {
	const env = CI_ENV;
	const body = buildCiBody(env, CHANGELOG_MD);
	const parts = modules.splitReleaseBody(body);

	expect(
		parts.format === 'marked',
		`the CI body must carry valid section markers (format: ${parts.format})`
	);
	expect(
		parts.title === 'Ergopti 1.2.3',
		`the title must be the version heading (got "${parts.title}")`
	);
	expect(
		parts.changelog.startsWith('> Timestamps are in **Paris time**') &&
			parts.changelog.includes('### Features') &&
			parts.changelog.includes('- **Ci: Mark the release body sections**'),
		'the changelog section must hold the timestamp note and every changelog group'
	);
	for (const token of [
		'<details',
		'<summary',
		'</details>',
		'ergopti:section',
		'## Downloads',
		'Ergopti_windows.exe'
	]) {
		expect(
			!parts.changelog.split('\n').some((line) => line.startsWith(token)),
			`the changelog section must not start a line with ${token}`
		);
	}
	expect(
		parts.downloads.includes('### Ergopti — keyboard layout only') &&
			parts.downloads.includes('releases/download/v1.2.3/Ergoptia.exe') &&
			!/^## Downloads/m.test(parts.downloads),
		'the downloads section must hold every table, without its own heading'
	);
	expect(
		parts.intro.includes('**Ergopti — keyboard layout:**') && !parts.intro.includes('## Ergopti'),
		'the intro must keep its product lines and lose the version heading'
	);
	expect(
		parts.footer === '_Generated by [CI](https://github.com/adrienm7/ergopti/actions/runs/4242)_',
		`the footer must be the CI credit line alone (got "${parts.footer}")`
	);
	const markers = body.match(/^<!-- ergopti:section=[a-z]+ -->$/gm) || [];
	expect(
		JSON.stringify(markers.map((m) => /=([a-z]+)/.exec(m)[1])) ===
			JSON.stringify(modules.RELEASE_BODY_SECTIONS),
		`CI must emit every section the splitter knows, in order (got ${markers.join(', ')})`
	);

	// Without a changelog file the step still writes a marked, valid body.
	const bare = modules.splitReleaseBody(buildCiBody(env, ''));
	expect(
		bare.format === 'marked' && bare.changelog === '',
		'an empty changelog must still split as marked'
	);
}

/** The Android section is there with its APK alone, under the stage of its system. */
function checkAndroidSection(modules) {
	const heading = '#### Android — ';
	const without = modules.splitReleaseBody(buildCiBody(CI_ENV, CHANGELOG_MD)).downloads;
	expect(!without.includes(heading), 'a release without the APK must not link it');
	const env = { ...CI_ENV, ANDROID_APK: true };
	const { downloads } = modules.splitReleaseBody(buildCiBody(env, CHANGELOG_MD));
	expect(
		downloads.includes(`/releases/download/${CI_ENV.TAG}/${ANDROID_APK})`) &&
			downloads.includes(
				`${heading}${products.name('app', 'display')}\n\n${stageOf('android').notice}\n`
			),
		'the APK must come with its section and the stage of the app'
	);
	const rows = (text) => text.split('\n').filter((line) => line.startsWith(`| [${OFFLINE_APK}`));
	expect(rows(downloads).length === 0, 'a release without the offline APK must not link it');
	const both = modules.splitReleaseBody(
		buildCiBody({ ...env, OFFLINE_APK: true }, CHANGELOG_MD)
	).downloads;
	expect(rows(both).length === 2, 'the offline APK comes with its checksum');
	expect(
		both.includes(`${ANDROID_APK}.sha256) | Its SHA-256 checksum |\n| [${OFFLINE_APK}]`),
		'the four files stand in one table'
	);
}

/** The words of the computers name their licenses, whether or not a phone's application is there. */
function checkWords(modules) {
	const said = (more) =>
		modules.splitReleaseBody(buildCiBody({ ...CI_ENV, ...more }, CHANGELOG_MD)).downloads;
	const linked = (text) =>
		NOTICES.filter((name) =>
			text.includes(`/releases/download/${CI_ENV.TAG}/${noticeName(name)})`)
		);
	expect(linked(said({})).length === 0, 'a release without the words must not link their licenses');
	const text = said({ WORDS: true });
	expect(linked(text).length === NOTICES.length, 'the words come with each of their licenses');
	expect(text.includes('CC BY-SA 4.0'), 'and with the name of the license');
}

/**
 * The packages of iOS come without a signature: both languages say who signs them, and the
 * light one alone brings the section.
 */
function checkIosSection(modules) {
	const heading = `#### iOS — ${products.name('app', 'display')}`;
	const sectionOf = (more) =>
		modules
			.splitReleaseBody(buildCiBody({ ...CI_ENV, ...more }, CHANGELOG_MD))
			.downloads.split(/^(?=#### )/m)
			.find((part) => part.startsWith(heading)) ?? '';
	expect(sectionOf({}) === '', 'a release without the iOS package must not link it');
	const light = sectionOf({ IOS_IPA: true });
	const rows = (text) => text.split('\n').filter((line) => /^\| \[.*\.ipa/.test(line)).length;
	expect(rows(light) === 2, 'the light iOS package comes with its checksum');
	expect(rows(sectionOf({ IOS_IPA: true, OFFLINE_IPA: true })) === 4, 'and the offline one too');
	for (const said of [
		'It must be signed by the person who installs it.',
		'signs it with their own Apple account',
		'la personne qui l’installe qui doit le signer, avec son propre compte Apple',
		`(https://ergopti.fr${IOS_PAGE})`,
		`(https://ergopti.fr/fr${IOS_PAGE})`
	])
		expect(light.includes(said), `the iOS section must say « ${said} »`);
}

/** The shell model refuses a statement it does not know. */
function checkUnmodelledStatements() {
	for (const unknown of ['curl https://example.invalid', 'node arbitrary-script.cjs'])
		assert.throws(() => buildCiBody(CI_ENV, '', [unknown]), /unmodelled statement/);
}

// ==========================================
// ==========================================
// ======= 3/ Shared Vectors ===============
// ==========================================
// ==========================================

function checkVectors(modules) {
	const data = JSON.parse(fs.readFileSync(path.join(CORPUS, 'release_body_vectors.json'), 'utf8'));
	const vectors = data.vectors || [];
	expect(
		vectors.length >= MIN_VECTORS,
		`expected at least ${MIN_VECTORS} vectors, found ${vectors.length}`
	);
	for (const vector of vectors) {
		const parts = modules.splitReleaseBody(vector.body.join('\n'));
		const expected = vector.changelog.join('\n');
		expect(
			parts.format === vector.format,
			`[${vector.id}] format ${parts.format}, expected ${vector.format}`
		);
		expect(
			parts.changelog === expected,
			`[${vector.id}] changelog mismatch:\n--- got\n${parts.changelog}\n--- expected\n${expected}`
		);
		const all = [parts.intro, parts.changelog, parts.downloads, parts.footer].join('\n');
		expect(
			!/Skip to downloads/.test(all),
			`[${vector.id}] the github.com jump link must be dropped`
		);
		expect(!/^<a id=/m.test(all), `[${vector.id}] empty anchors must be dropped`);
	}
	const legacy = vectors.find((v) => v.id === 'changelog-first-with-jump-link');
	if (legacy) {
		const parts = modules.splitReleaseBody(legacy.body.join('\n'));
		expect(
			parts.downloads.startsWith('### Ergopti — keyboard layout only') &&
				!parts.intro.includes('Timestamps') &&
				parts.footer.startsWith('_Generated by'),
			'a legacy body must split into downloads, an intro without the moved note, and the footer'
		);
	} else {
		expect(false, 'the legacy jump-link vector is missing');
	}

	// A note after a legacy changelog fold that is not the CI credit line is
	// shown in the footer, never dropped with the fold's surroundings.
	const note = 'Full Changelog: https://github.com/adrienm7/ergopti/compare/v1.2.2...v1.2.3';
	const trailing = modules.splitReleaseBody(
		[
			'## Downloads',
			'',
			'Files.',
			'',
			'<details>',
			'<summary>Changelog</summary>',
			'',
			'- **Ci: Fold**',
			'',
			'</details>',
			'',
			note
		].join('\n')
	);
	expect(
		trailing.format === 'legacy' &&
			trailing.changelog === '- **Ci: Fold**' &&
			trailing.footer === note,
		`a note after the changelog fold must move to the footer (changelog "${trailing.changelog}", footer "${trailing.footer}")`
	);
}

// ==========================================
// ==========================================
// ======= 4/ Atom Feed Bodies =============
// ==========================================
// ==========================================

function checkAtomBodies(modules) {
	const xml = fs.readFileSync(path.join(CORPUS, 'release_body_feed.atom'), 'utf8');
	const releases = modules.parseReleasesAtom(xml, 'adrienm7', 'ergopti');
	expect(releases.length === 3, `the feed fixture must yield 3 releases (got ${releases.length})`);
	const expectations = {
		'v0.0.0-dev.133': 'Linux: Keep the daemon',
		'v0.0.0-dev.132': 'Macos: Make Disable All switch features off like pause',
		'v0.0.0-dev.128': 'Llm: Insert the chosen prediction on its validation chord'
	};
	for (const release of releases) {
		const parts = modules.splitReleaseBody(release.body);
		const entry = expectations[release.tag_name];
		expect(parts.format === 'legacy', `[${release.tag_name}] a feed body must split heuristically`);
		expect(
			Boolean(entry) && parts.changelog.includes(entry) && parts.changelog.includes('### Fix'),
			`[${release.tag_name}] the feed changelog must hold its entries`
		);
		expect(
			/^> Timestamps are in/.test(parts.changelog),
			`[${release.tag_name}] the timestamp note must open the feed changelog`
		);
		expect(
			!/<details|<summary|<\/details>|Downloads|keyboard layout only/.test(parts.changelog),
			`[${release.tag_name}] the feed changelog must not carry the fold or the downloads`
		);
		expect(
			parts.downloads.includes('keyboard layout only'),
			`[${release.tag_name}] the feed downloads must be their own section`
		);
		expect(
			/Generated by/.test(parts.footer),
			`[${release.tag_name}] the feed footer must be split off`
		);
		// The jump link only works on github.com. The feed renders older bodies'
		// in-page "#user-content-downloads" href, which must be dropped like the
		// API body's, not left behind as a dead bold label.
		const sections = [parts.intro, parts.changelog, parts.downloads, parts.footer].join('\n');
		expect(
			!/Skip to downloads/.test(sections),
			`[${release.tag_name}] the feed jump link must not survive the split`
		);
	}
}

// ==========================================
// ==========================================
// ======= 5/ Versions Page ================
// ==========================================
// ==========================================

// A text node that IS a structural line means the fold or anchor leaked as text.
const STRUCTURAL_TEXT =
	/^(?:<details( open)?>|<\/details>|<summary>.*|<a (?:id|name)=.*|<!-- \/?ergopti:section.*)$/;

/** Renders one release through the real page and returns its body element. */
function renderInPage(body) {
	const { sandbox, document } = runPage({ _i18n_strings: EN });
	sandbox.injectReleases(
		[
			{
				tag_name: 'v1.2.3',
				body,
				html_url: 'https://github.com/adrienm7/ergopti/releases/tag/v1.2.3',
				published_at: '2026-09-23T00:00:00Z',
				prerelease: true
			}
		],
		'dev'
	);
	return document.getElementById('release-body');
}

/** Section element of the rendered page carrying a class, or undefined. */
function section(root, className) {
	return root.children.find((child) => (child.className || '').split(/\s+/).includes(className));
}

function checkPageOrder(label, body, entry) {
	const root = renderInPage(body);
	const changelog = section(root, 'release-section-changelog');
	const downloads = section(root, 'release-section-downloads');
	expect(
		Boolean(changelog) && changelog.tagName === 'details',
		`[${label}] the changelog must be a page section`
	);
	expect(
		Boolean(downloads) && downloads.tagName === 'details',
		`[${label}] the downloads must be a page section`
	);
	if (!changelog || !downloads) return;
	expect(
		root.children.indexOf(changelog) === 0 && root.children.indexOf(downloads) > 0,
		`[${label}] the changelog must come first and the downloads after it`
	);
	expect(
		changelog.getAttribute('open') === '' && downloads.getAttribute('open') === null,
		`[${label}] the changelog must be expanded and the downloads collapsed`
	);
	expect(
		changelog.children[0].tagName === 'summary' &&
			changelog.children[0].textContent === EN['changelog_window.section_changelog'] &&
			downloads.children[0].textContent === EN['changelog_window.section_downloads'],
		`[${label}] each section must be titled from its locale key`
	);
	expect(
		changelog.textContent.includes(entry) &&
			!changelog.textContent.includes('keyboard layout only'),
		`[${label}] the changelog section must hold the entries and nothing of the downloads`
	);
	expect(
		downloads.textContent.includes('keyboard layout only') &&
			!downloads.textContent.includes(entry),
		`[${label}] the downloads section must hold the download tables`
	);
	const leaked = textNodes(root)
		.map((node) => node.textContent.trim())
		.filter((text) => STRUCTURAL_TEXT.test(text));
	expect(leaked.length === 0, `[${label}] structural lines leaked as text: ${leaked.join(' | ')}`);
}

function checkVersionsPage(modules) {
	const ciBody = buildCiBody(CI_ENV, CHANGELOG_MD);
	checkPageOrder('CI body', ciBody, 'Ci: Mark the release body sections');
	const vectors = JSON.parse(
		fs.readFileSync(path.join(CORPUS, 'release_body_vectors.json'), 'utf8')
	).vectors;
	const byId = (id) => vectors.find((v) => v.id === id).body.join('\n');
	checkPageOrder(
		'legacy body',
		byId('changelog-first-with-jump-link'),
		'Make Disable All switch features off'
	);
	checkPageOrder('folded body', byId('folded-after-downloads'), 'Keep the daemon');
	const feed = modules.parseReleasesAtom(
		fs.readFileSync(path.join(CORPUS, 'release_body_feed.atom'), 'utf8'),
		'adrienm7',
		'ergopti'
	);
	checkPageOrder('Atom folded body', feed[0].body, 'Keep the daemon');
	checkPageOrder('Atom legacy body', feed[1].body, 'Make Disable All switch features off');
	checkPageOrder('Atom in-page jump link body', feed[2].body, 'Insert the chosen prediction');
	expect(
		!renderInPage(feed[2].body).textContent.includes('Skip to downloads'),
		'the Versions page must not show a feed jump link that cannot jump'
	);

	// Without a changelog the section still leads, saying so.
	const bare = renderInPage(buildCiBody(CI_ENV, ''));
	const bareChangelog = section(bare, 'release-section-changelog');
	expect(
		Boolean(bareChangelog) && bareChangelog.textContent.includes(EN['changelog_window.no_notes']),
		'a release without a changelog must say so in the leading changelog section'
	);

	// A body with no recognisable section renders verbatim, without section chrome.
	const unknown = renderInPage(byId('unknown-body-is-its-own-changelog'));
	expect(
		!section(unknown, 'release-section-changelog') &&
			unknown.textContent.includes('Hand-written notes'),
		'an unrecognised body must render as written'
	);
}

// ==========================================
// ==========================================
// ======= 6/ Update Prompt Notes Pane =====
// ==========================================
// ==========================================

/** Runs the pane page with a seeded body. */
function renderPane(body) {
	const seed = { body, owner: 'adrienm7', repo: 'ergopti', session: 's1' };
	const page = runPage({ _i18n_strings: EN, __release_notes: seed }, 'release_notes');
	return {
		notes: page.document.getElementById('release-notes'),
		empty: page.document.getElementById('empty-notes'),
		posted: page.posted
	};
}

function checkNotesPane() {
	const { notes, empty, posted } = renderPane(buildCiBody(CI_ENV, CHANGELOG_MD));
	expect(
		notes.textContent.includes('Ci: Mark the release body sections') && empty.hidden === true,
		'the prompt pane must render the changelog entries'
	);
	expect(
		!notes.textContent.includes('keyboard layout only') &&
			!notes.textContent.includes('Generated by'),
		'the prompt pane must show the changelog only, not the downloads or the footer'
	);
	const leaked = textNodes(notes)
		.map((node) => node.textContent.trim())
		.filter((text) => STRUCTURAL_TEXT.test(text));
	expect(leaked.length === 0, `the prompt pane leaked structural lines: ${leaked.join(' | ')}`);
	const link = byTag(notes, 'a').find(
		(a) => a.getAttribute('data-url') === 'https://github.com/adrienm7/ergopti/releases/tag/v1.2.2'
	);
	expect(Boolean(link), 'a repository link in the changelog must be clickable in the pane');
	if (link) {
		link.dispatch('click', { preventDefault() {} });
		const message = posted[posted.length - 1];
		expect(
			message &&
				message.name === 'release_notes_bridge' &&
				message.payload.action === 'open_url' &&
				message.payload.url === 'https://github.com/adrienm7/ergopti/releases/tag/v1.2.2' &&
				message.payload.session === 's1',
			'a link click must post open_url with the seeded session on the pane bridge'
		);
	}

	const blank = renderPane('');
	expect(
		blank.empty.hidden === false && blank.notes.children.length === 0,
		'an empty body must show the empty-notes line'
	);

	let refused = false;
	try {
		runPage({ _i18n_strings: EN }, 'release_notes');
	} catch (error) {
		refused = /__release_notes/.test(error.message);
	}
	expect(refused, 'the pane must fail loudly when the host seeded no release body');
}

/** Runs the update-check page and returns its notes elements and a state sender. */
function updateCheckPage() {
	const page = runPage({ _i18n_strings: EN }, 'update_check');
	const send = (message) => page.sandbox.window.receiveUpdateCheck(message);
	return {
		send,
		notes: page.document.getElementById('release-notes'),
		pane: page.document.getElementById('notes'),
		empty: page.document.getElementById('empty-notes'),
		posted: page.posted
	};
}

function availableState(notes) {
	const state = {
		type: 'state',
		state: 'available',
		channel: 'dev',
		current: 'v0.0.0-dev.144',
		latest: 'v0.0.0-dev.150',
		others: []
	};
	if (notes !== undefined) state.notes = notes;
	return state;
}

function checkUpdateCheckNotes() {
	const seed = { body: buildCiBody(CI_ENV, CHANGELOG_MD), owner: 'adrienm7', repo: 'ergopti' };
	const page = updateCheckPage();
	expect(page.pane.hidden !== false, 'the notes pane shows before any host state');

	page.send(availableState(seed));
	expect(page.pane.hidden === false, 'an offered release with a seeded body shows the notes pane');
	expect(
		page.notes.textContent.includes('Ci: Mark the release body sections') &&
			page.empty.hidden === true,
		'the update-check window must render the changelog entries'
	);
	expect(
		!page.notes.textContent.includes('keyboard layout only') &&
			!page.notes.textContent.includes('Generated by'),
		'the update-check window must show the changelog only, not the downloads or the footer'
	);
	const leaked = textNodes(page.notes)
		.map((node) => node.textContent.trim())
		.filter((text) => STRUCTURAL_TEXT.test(text));
	expect(
		leaked.length === 0,
		`the update-check notes leaked structural lines: ${leaked.join(' | ')}`
	);
	const url = 'https://github.com/adrienm7/ergopti/releases/tag/v1.2.2';
	const link = byTag(page.notes, 'a').find((a) => a.getAttribute('data-url') === url);
	expect(Boolean(link), 'a repository link in the changelog must be clickable in the window');
	if (link) {
		link.dispatch('click', { preventDefault() {} });
		const message = page.posted[page.posted.length - 1];
		expect(
			message &&
				message.name === 'update_check_bridge' &&
				JSON.stringify(message.payload) === JSON.stringify({ action: 'open_url', url }),
			`a link click must post open_url with the URL only on the update-check bridge (got ${JSON.stringify(message)})`
		);
	}

	// The same body again keeps the drawn notes; another body replaces them.
	const before = page.notes.children.length;
	page.send(availableState(seed));
	expect(page.notes.children.length === before, 'a repeated state drew the notes twice');
	page.send(availableState({ ...seed, body: buildCiBody(CI_ENV, '- **Fix: Another entry**') }));
	expect(
		page.notes.textContent.includes('Another entry') &&
			!page.notes.textContent.includes('Ci: Mark the release body sections'),
		'a new release must replace the previous notes'
	);

	// Only an offered release carries notes: other phases and a host without a
	// seed (Windows today) show no pane.
	page.send({ ...availableState(seed), state: 'up_to_date' });
	expect(page.pane.hidden === true, 'an up-to-date answer must not show release notes');
	page.send(availableState());
	expect(page.pane.hidden === true, 'a host that seeds no notes must show no pane');

	// An offered release without a changelog says so.
	page.send(availableState({ ...seed, body: '' }));
	expect(
		page.pane.hidden === false &&
			page.empty.hidden === false &&
			page.empty.textContent === EN['changelog_window.no_notes'],
		'an offered release without a changelog must show the empty-notes line'
	);

	// A link outside the repository is text, never a clickable anchor.
	page.send(availableState({ ...seed, body: '- [x](https://example.com/page)' }));
	expect(
		!byTag(page.notes, 'a').some((a) => a.getAttribute('data-url') === 'https://example.com/page'),
		'a link outside the repository must not be clickable'
	);

	// An action result for a link leaves the status line alone.
	page.send(availableState({ ...seed, body: '' }));
	page.send({ type: 'action', action: 'open_url', ok: true });
}

function checkUnsignedQualificationBody(modules) {
	const now = new Date('2026-10-11T09:00:00Z');
	const env = {
		...CI_ENV,
		TAG: 'v1.0.1',
		VERSION: '1.0.1',
		GITHUB_ACTIONS: 'true',
		GITHUB_EVENT_NAME: 'push',
		GITHUB_REF: 'refs/heads/main',
		GITHUB_SHA: 'a'.repeat(40),
		ERGOPTI_DEV_RELEASE_RELEASE: 'true',
		ERGOPTI_DEV_RELEASE_PRERELEASE: 'false',
		ERGOPTI_DEV_RELEASE_CHANNEL: 'main',
		ERGOPTI_DEV_RELEASE_TAG: 'v1.0.1',
		ERGOPTI_DEV_RELEASE_VERSION: '1.0.1',
		ERGOPTI_WINDOWS_CREATE_RELEASE: 'true'
	};
	const image = Buffer.from('independent unsigned fixture bytes, not an executable');
	const hash = crypto.createHash('sha256').update(image).digest('hex');
	const fixture = {
		image,
		checkout: env.GITHUB_SHA,
		receipt: signing.receipt(
			signing.environmentContext(env),
			env.GITHUB_SHA,
			env.GITHUB_SHA,
			hash,
			now,
			signing.EXCEPTION_RECORD
		)
	};
	env.ERGOPTI_WINDOWS_SIGNING_QUALIFICATION_NOTE = signing.notice(
		env.GITHUB_SHA,
		env.ERGOPTI_DEV_RELEASE_TAG
	);
	const body = buildCiBody(env, CHANGELOG_MD, releaseBodyScript(), now, fixture);
	assert.ok(body.includes(env.ERGOPTI_WINDOWS_SIGNING_QUALIFICATION_NOTE));
	assert.ok(
		body.includes('qualified:false') && body.includes('windows-signing-qualification.json')
	);
	const sections = modules.splitReleaseBody(body);
	assert.ok(sections.changelog && sections.downloads && sections.intro && sections.footer);
	checkPageOrder('CI unsigned signature notes', body, 'Ci: Mark the release body sections');
	for (const bad of [
		{ ...fixture, image: Buffer.from('tampered bytes') },
		{ ...fixture, checkout: 'b'.repeat(40) },
		{ ...fixture, receipt: { ...fixture.receipt, qualified: true } }
	])
		assert.throws(
			() => buildCiBody(env, CHANGELOG_MD, releaseBodyScript(), now, bad),
			/not admitted/
		);
	assert.throws(
		() =>
			buildCiBody(
				{ ...env, ERGOPTI_WINDOWS_CREATE_RELEASE: 'false' },
				CHANGELOG_MD,
				releaseBodyScript(),
				now,
				fixture
			),
		/not admitted/
	);
	const laterBody = buildCiBody(
		env,
		CHANGELOG_MD,
		releaseBodyScript(),
		new Date('2027-10-11T07:00:00Z'),
		fixture
	);
	assert.equal(
		laterBody,
		body,
		'standing signature permission does not renew on an arbitrary clock'
	);
	assert.throws(
		() =>
			buildCiBody(
				{ ...env, ERGOPTI_WINDOWS_SIGNING_QUALIFICATION_NOTE: 'invented' },
				CHANGELOG_MD,
				releaseBodyScript(),
				now,
				fixture
			),
		/artifact-bound text/
	);
	assert.throws(
		() => buildCiBody(env, CHANGELOG_MD, releaseBodyScript(), now),
		/full signing configuration/
	);
}

/**
 * A fast prerelease carries only the OS it built: its body opens with the
 * notice and the maintainer's line, links no asset of another OS, and still
 * splits into the sections the Versions page reads. A full release names the
 * three OSes and never the notice.
 */
function checkFastBody(modules) {
	// Asset names from the product manifest, never spelled here: the Windows
	// and macOS assets still carry the former stem, the Linux ones the current.
	const current = products.name('app', 'asset_stem');
	const former = products.manifest.products.app.former[0].asset_stem;
	const [exe, app, deb] = [`${former}.exe`, `${former}.app.zip`, `${current}-linux-amd64.deb`];
	const full = buildCiBody(CI_ENV, CHANGELOG_MD);
	expect(!full.includes('Fast prerelease'), 'a full release body must not carry the fast notice');
	for (const asset of [exe, app, deb])
		expect(full.includes('/' + asset + ')'), `the full body must link ${asset}`);
	expect(
		full.split('\n---\n\n####').length === 3,
		'the full body keeps one rule between each two of its three install guides'
	);
	const fast = buildCiBody(
		{
			...CI_ENV,
			TAG: 'v1.2.3-dev.4.fast.1',
			VERSION: '1.2.3-dev.4.fast.1',
			CHANNEL: 'dev',
			PLATFORMS: 'windows',
			FAST: 'true',
			NOTES: 'Windows test prerelease'
		},
		CHANGELOG_MD
	);
	const parts = modules.splitReleaseBody(fast);
	expect(
		parts.format === 'marked',
		`the fast body must keep its section markers (${parts.format})`
	);
	expect(
		fast.includes(
			'> **Fast prerelease, not tested by the full CI.** Built from commit `' +
				CI_ENV.RELEASE_SHA +
				'`'
		) && fast.includes('>\n> Windows test prerelease\n'),
		'the fast body must open with the notice, the commit and the maintainer line'
	);
	expect(
		fast.indexOf('Fast prerelease') < fast.indexOf('## Downloads'),
		'the fast notice must precede the downloads'
	);
	for (const asset of [exe, 'Ergopti_windows.exe', 'Ergopti_windows_layout.zip'])
		expect(fast.includes('/' + asset + ')'), `the Windows fast body must link ${asset}`);
	for (const asset of [app, 'Ergopti_macOS.zip', 'Ergopti_xkb.zip', deb])
		expect(!fast.includes(asset), `the Windows fast body must not mention ${asset}`);
	expect(!fast.includes('\n---\n\n####'), 'a single install guide takes no rule');
	assert.throws(() => buildCiBody({ ...CI_ENV, FAST: 'yes' }, CHANGELOG_MD), /fast is 'yes'/);
}

for (const [name, check] of [
	['vectors', checkVectors],
	['fast prerelease body', checkFastBody],
	['CI body', checkCiBody],
	['artifact-bound unsigned qualification body', checkUnsignedQualificationBody],
	['Android section', checkAndroidSection],
	['iOS section', checkIosSection],
	['words of the computers', checkWords],
	['unmodelled statements', checkUnmodelledStatements],
	['Atom bodies', checkAtomBodies],
	['Versions page', checkVersionsPage],
	['prompt notes pane', checkNotesPane],
	['update-check notes', checkUpdateCheckNotes]
]) {
	try {
		check(loadModules());
	} catch (error) {
		expect(false, `the ${name} check raised: ${error.message}`);
	}
}

console.log(`1..${failures.length === 0 ? 1 : failures.length}`);
if (failures.length === 0) {
	console.log('ok 1 - release bodies split into changelog, downloads, intro and footer');
	process.exit(0);
}
failures.forEach((message, index) => console.log(`not ok ${index + 1} - ${message}`));
process.exit(1);
