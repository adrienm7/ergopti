// tools/test/test-lib-app-metadata.cjs

/**
 * ==============================================================================
 * MODULE: Application Metadata Rules Test
 * DESCRIPTION:
 * Renders the metadata files of a planted product exactly, refuses incomplete
 * sources, and runs every command of the command line.
 *
 * ROOT CAUSE ENCODED:
 * The packages are checked for some of these lines. A line lost, or an option read
 * as another, shipped in the menus and the software centres unseen.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const paths = require('../lib/paths.cjs');
const metadata = require('../lib/product/app-metadata.cjs');
const { stageOf } = require('../lib/platform-stages.cjs');
const { isolateProcessGitEnv } = require('./lib/isolated-git-env.cjs');

isolateProcessGitEnv();

const SOURCE = paths.shared('core', 'text', 'data', 'app_metadata.json');
const SCRIPT = require.resolve('../lib/product/app-metadata.cjs');
const meta = Object.freeze({
	productName: 'Planted & Co',
	holder: 'A <Name>',
	firstYear: 2024,
	license: 'MIT',
	licenseName: 'MIT License',
	summary: 'Types "fast".',
	description: ['First.', 'Second.'],
	freedesktopCategories: ['Utility', 'Office'],
	keywords: ['one', 'two'],
	metadataLicense: 'CC0-1.0',
	macosCategory: 'public.app-category.utilities',
	homepage: 'https://app.planted.example',
	repository: 'https://git.example/o/r',
	issues: 'https://git.example/o/r/issues'
});
const refused = (action, text) =>
	assert.throws(action, (error) => {
		assert.ok(error.message.startsWith('[app-metadata] '), error.message);
		assert.ok(error.message.includes(text), `${error.message} says ${text}`);
		return true;
	});

assert.equal(metadata.copyrightYears(2024, meta), '2024');
assert.equal(metadata.copyrightYears(2025, meta), '2024–2025');
for (const year of [2023, 2025.5, NaN, undefined, '2026'])
	refused(() => metadata.copyrightYears(year, meta), 'precedes the LICENSE year 2024');
assert.equal(metadata.copyrightNotice(2025, meta), 'Copyright © 2024–2025 A <Name>. MIT License.');

const entry = [
	'[Desktop Entry]',
	'Type=Application',
	'Name=Planted & Co',
	'Comment=Types "fast".',
	'Exec=run --tray',
	'Icon=icon',
	'Terminal=false',
	'Categories=Utility;Office;',
	'Keywords=one;two;'
];
const options = { exec: 'run --tray', icon: 'icon' };
assert.equal(metadata.desktopEntry(options, meta), `${entry.join('\n')}\n`);
assert.equal(
	metadata.desktopEntry({ ...options, autostart: true }, meta),
	`${[...entry, 'X-GNOME-Autostart-enabled=true'].join('\n')}\n`
);
refused(() => metadata.desktopEntry({ exec: 'x' }, meta), '--exec and --icon');
refused(() => metadata.desktopEntry({ icon: 'x' }, meta), '--exec and --icon');

const metainfo = (note) =>
	metadata.appstreamMetainfo({ id: 'a.b', desktopId: 'x.desktop', note }, meta);
assert.equal(
	metainfo('Third.'),
	[
		'<?xml version="1.0" encoding="UTF-8"?>',
		'<component type="desktop-application">',
		'  <id>a.b</id>',
		'  <name>Planted &amp; Co</name>',
		'  <summary>Types &quot;fast&quot;.</summary>',
		'  <metadata_license>CC0-1.0</metadata_license>',
		'  <project_license>MIT</project_license>',
		'  <developer id="example.planted.app">',
		'    <name>A &lt;Name&gt;</name>',
		'  </developer>',
		'  <developer_name>A &lt;Name&gt;</developer_name>',
		'  <url type="homepage">https://app.planted.example</url>',
		'  <url type="bugtracker">https://git.example/o/r/issues</url>',
		'  <url type="vcs-browser">https://git.example/o/r</url>',
		'  <url type="help">https://app.planted.example</url>',
		'  <url type="contact">https://git.example/o/r/issues</url>',
		'  <launchable type="desktop-id">x.desktop</launchable>',
		'  <categories>',
		'    <category>Utility</category>',
		'    <category>Office</category>',
		'  </categories>',
		'  <keywords>',
		'    <keyword>one</keyword>',
		'    <keyword>two</keyword>',
		'  </keywords>',
		'  <content_rating type="oars-1.1"/>',
		'  <description>',
		'    <p>First.</p>',
		'    <p>Second.</p>',
		'    <p>Third.</p>',
		'  </description>',
		'</component>',
		''
	].join('\n')
);
assert.equal(metainfo(), metainfo('Third.').replace('    <p>Third.</p>\n', ''));
refused(() => metadata.appstreamMetainfo({ id: 'a' }, meta), '--id and --desktop-id');
refused(() => metadata.appstreamMetainfo({ desktopId: 'a' }, meta), '--id and --desktop-id');

const debian = metadata.debianCopyright(2025, meta);
const [head, body] = debian.split('License: MIT\n');
assert.equal(
	head,
	[
		'Format: https://www.debian.org/doc/packaging-manuals/copyright-format/1.0/',
		'Upstream-Name: ergopti',
		'Upstream-Contact: https://git.example/o/r/issues',
		'Source: https://git.example/o/r',
		'',
		'Files: *',
		'Copyright: 2024–2025 A <Name>',
		''
	].join('\n')
);
const licence = fs.readFileSync(path.join(paths.REPO_ROOT, 'LICENSE'), 'utf8');
const written = body.replace(/\n$/, '').split('\n');
assert.ok(
	written.every((line) => /^ \S/.test(line)),
	'each line is folded, and an empty one is a dot'
);
assert.equal(
	written.map((line) => (line === ' .' ? '' : line.slice(1))).join('\n'),
	licence.split(/\r?\n/).slice(1).join('\n').trim(),
	'the whole licence below its title is in the file'
);
assert.ok(body.endsWith('\n') && !body.endsWith('\n\n'));

for (const [name, value] of [
	['copyright', 'Copyright © 2024–2025 A <Name>. MIT License.'],
	['copyright-years', '2024–2025'],
	['debian-description', ' First.\n .\n Second.'],
	['product-name', 'Planted & Co'],
	['macos-category', 'public.app-category.utilities'],
	['first-year', '2024']
])
	assert.equal(metadata.field(name, 2025, meta), value, name);
for (const name of ['nope', 'keywords', 'product_name'])
	refused(() => metadata.field(name, 2025, meta), `unknown field "${name}"`);

// The sources, refused one field at a time.
const real = fs.readFileSync;
const planted = new Map();
fs.readFileSync = (file, ...rest) => planted.get(file) ?? real(file, ...rest);
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-metadata-'));
try {
	const LICENSE = path.join(root, 'LICENSE');
	const CNAME = path.join(root, 'CNAME');
	const NOTICE = 'MIT License\n\nCopyright (c) 2020 Some Body \n';
	planted.set(LICENSE, NOTICE).set(CNAME, 'my.site-1.example\n');
	const data = JSON.parse(real(SOURCE, 'utf8'));
	const seen = metadata.readMetadata(root);
	const kept = metadata.readMetadata();
	for (const [name, value] of Object.entries({
		holder: 'Some Body',
		firstYear: 2020,
		license: 'MIT',
		licenseName: 'MIT License',
		maintainer: `Some Body <${data.maintainer_email}>`,
		homepage: 'https://my.site-1.example',
		publisher: data.publisher,
		summary: data.summary,
		macosCategory: data.macos_category,
		metadataLicense: data.metadata_license,
		releases: `${kept.repository}/releases`,
		issues: `${kept.repository}/issues`
	}))
		assert.equal(seen[name], value, name);
	const { notice } = stageOf('linux');
	assert.deepEqual(seen.description, [...data.description, ...(notice ? [notice] : [])]);
	assert.equal(seen.linuxStage, notice);
	assert.deepEqual(seen.freedesktopCategories, data.freedesktop_categories);
	assert.deepEqual(seen.keywords, data.keywords);
	for (const value of [seen, seen.description, seen.freedesktopCategories, seen.keywords])
		assert.ok(Object.isFrozen(value));

	for (const text of [
		'Apache License\nMIT License',
		'The MIT License',
		'MIT Licenses',
		`\n${NOTICE}`
	]) {
		planted.set(LICENSE, text);
		refused(() => metadata.readMetadata(root), 'open with "MIT License"');
	}
	for (const line of [
		'Copyright (c) 20 X Y',
		'Copyright 2020 X Y',
		' Copyright (c) 2020 X Y',
		'Copyright (c) 2020 '
	]) {
		planted.set(LICENSE, `MIT License\n${line}\n`);
		refused(() => metadata.readMetadata(root), 'name its holder');
	}
	planted.set(LICENSE, 'MIT License \r\nCopyright (c) 2021 X Y  \r\n');
	assert.equal(metadata.readMetadata(root).holder, 'X Y');
	planted.set(LICENSE, NOTICE);
	for (const domain of [
		'https://site.example',
		'site',
		'Site.example',
		'site.example/x',
		'site.ex4',
		''
	]) {
		planted.set(CNAME, domain);
		refused(() => metadata.readMetadata(root), `not a bare domain: "${domain}"`);
	}
	planted.set(CNAME, 'a.example');
	const { publisher } = data;
	assert.ok(publisher);
	for (const field of [
		'publisher',
		'maintainer_email',
		'summary',
		'macos_category',
		'metadata_license'
	])
		for (const value of [undefined, 5, '', '  ']) {
			planted.set(SOURCE, JSON.stringify({ ...data, [field]: value }));
			refused(() => metadata.readMetadata(root), `"${field}" must be a non-empty string`);
		}
	for (const field of ['description', 'freedesktop_categories', 'keywords'])
		for (const value of [undefined, 'text', [], ['a', 5], ['a', ' ']]) {
			planted.set(SOURCE, JSON.stringify({ ...data, [field]: value }));
			refused(() => metadata.readMetadata(root), `"${field}" must be a non-empty list of strings`);
		}

	planted.set(path.join(paths.REPO_ROOT, 'LICENSE'), 'MIT License\r\n\r\na\r\n  \r\n  b\r\n');
	assert.ok(metadata.debianCopyright(2025, meta).endsWith('License: MIT\n a\n .\n   b\n'));

	// The year of a commit, in Paris time.
	const git = (date, ...args) => {
		const run = spawnSync(
			'git',
			['-C', root, '-c', 'user.name=t', '-c', 'user.email=t@t', ...args],
			{
				encoding: 'utf8',
				env: { ...process.env, GIT_COMMITTER_DATE: date }
			}
		);
		assert.equal(run.status, 0, run.stderr);
		return run.stdout.trim();
	};
	git('', 'init', '-q');
	git('2019-06-01T00:00:00Z', 'commit', '-q', '--allow-empty', '--no-verify', '-m', 'a');
	const older = git('', 'rev-parse', 'HEAD');
	git('2021-12-31T23:30:00Z', 'commit', '-q', '--allow-empty', '--no-verify', '-m', 'b');
	assert.equal(metadata.buildYear(root, {}), 2022);
	assert.equal(metadata.buildYear(root, { ERGOPTI_BUILD_COMMIT: older }), 2019);
	// What Git says of a commit it lacks, below the command it was given.
	assert.throws(
		() => metadata.buildYear(root, { ERGOPTI_BUILD_COMMIT: 'absent-commit' }),
		/\n.*absent-commit/
	);
	assert.equal(metadata.buildYear(root, { SOURCE_DATE_EPOCH: '1' }), 1970);
	for (const SOURCE_DATE_EPOCH of ['0', '-1', '1.5', 'now'])
		refused(
			() => metadata.buildYear(root, { SOURCE_DATE_EPOCH }),
			'date of HEAD is not a positive epoch'
		);
} finally {
	fs.readFileSync = real;
	fs.rmSync(root, { recursive: true, force: true });
}

// A system whose stage has nothing to say adds no line to the description.
{
	const stages = require.resolve('../lib/platform-stages.cjs');
	const loaded = require.cache[SCRIPT];
	const { exports } = require.cache[stages];
	require.cache[stages].exports = { ...exports, stageOf: () => ({ notice: undefined }) };
	delete require.cache[SCRIPT];
	try {
		const { description } = JSON.parse(fs.readFileSync(SOURCE, 'utf8'));
		assert.deepEqual(require(SCRIPT).readMetadata().description, description);
	} finally {
		require.cache[stages].exports = exports;
		require.cache[SCRIPT] = loaded;
	}
}

// The command line: each command prints its library value, and nothing on a refusal.
const cli = (...args) =>
	spawnSync(process.execPath, [SCRIPT, ...args], {
		encoding: 'utf8',
		env: { ...process.env, SOURCE_DATE_EPOCH: '1900000000' }
	});
const shown = metadata.readMetadata();
{
	// A package built without a Git checkout still writes the fields that hold no year.
	const { SOURCE_DATE_EPOCH: _epoch, ...env } = process.env;
	const outside = { ...env, GIT_DIR: path.join(os.tmpdir(), 'ergopti-no-such-checkout') };
	const run = (name) =>
		spawnSync(process.execPath, [SCRIPT, 'field', name], { encoding: 'utf8', env: outside });
	assert.equal(run('summary').stdout, `${shown.summary}\n`);
	assert.notEqual(run('copyright').status, 0, 'the copyright needs the year');
}
for (const [args, expected] of [
	[['build-year'], '2030\n'],
	[['field', 'copyright'], `${metadata.copyrightNotice(2030, shown)}\n`],
	[['field', 'copyright-years', '--year', '2031'], `${metadata.copyrightYears(2031, shown)}\n`],
	[['field', 'summary'], `${shown.summary}\n`],
	[
		['desktop-entry', '--exec', '--x', '--icon', 'i', '--autostart'],
		metadata.desktopEntry({ exec: '--x', icon: 'i', autostart: true }, shown)
	],
	[
		['desktop-entry', '--autostart', '--exec', 'x', '--icon', 'i'],
		metadata.desktopEntry({ exec: 'x', icon: 'i', autostart: true }, shown)
	],
	[
		['metainfo', '--id', 'a.b', '--desktop-id', 'x', '--note', 'N'],
		metadata.appstreamMetainfo({ id: 'a.b', desktopId: 'x', note: 'N' }, shown)
	],
	[['debian-copyright', '--year', '2032'], metadata.debianCopyright(2032, shown)],
	[['debian-copyright'], metadata.debianCopyright(2030, shown)]
]) {
	const run = cli(...args);
	assert.equal(run.stderr, '', args.join(' '));
	assert.equal(run.status, 0);
	assert.equal(run.stdout, expected, args.join(' '));
}
for (const [args, said] of [
	[[], 'usage'],
	[['nope'], 'usage'],
	[['field'], 'unknown'],
	[['desktop-entry', 'x'], 'unexpected argument "x"'],
	[['desktop-entry', '--Exec', 'x'], 'unexpected argument "--Exec"'],
	[['desktop-entry', 'x--exec', 'x'], 'unexpected argument "x--exec"'],
	[['desktop-entry', '--exec=x', 'y'], 'unexpected argument "--exec=x"'],
	[['desktop-entry', '--exec'], '--exec needs a value']
]) {
	const run = cli(...args);
	assert.equal(run.status, 1, args.join(' '));
	assert.equal(run.stdout, '');
	assert.ok(run.stderr.includes(said) || said === 'unknown', run.stderr);
	assert.ok(run.stderr.length > 0);
}
console.log('[OK] application metadata: every rendered line, refusal and command.');
