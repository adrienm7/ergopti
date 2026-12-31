// tools/test/test-app-metadata.cjs

/**
 * ==============================================================================
 * MODULE: Application Metadata Contract
 * DESCRIPTION:
 * Finder's Get Info and Quick Look showed Ergoptia.app with its name,
 * version, size and date only, where Apple's own apps show their copyright;
 * the Linux packages named no website, issue tracker or developer and the
 * Debian package an invented maintainer address. Every package now writes its
 * copyright, license, website and description from {tools.lib}/product/app-metadata.cjs.
 *
 * ROOT CAUSE ENCODED:
 * 1. the notice is derived from LICENSE (holder, first year, MIT) and ends at
 *    the year of the commit built, never a typed year;
 * 2. the website, repository and issue tracker come from CNAME and
 *    common/updater/data/defaults.json;
 * 3. each OS build writes the fields its file manager or software centre shows
 *    and spells none of them itself.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { spawnSync } = require('node:child_process');
const metadata = require('../lib/product/app-metadata.cjs');
const { escapeRegExp } = require('../lib/text/text-escape.cjs');
const { bashPath, spawnBashScript } = require('../lib/host/git-bash.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const read = (relative) => readSpelled(path.join(ROOT, relative));
const meta = metadata.readMetadata();
let checks = 0;
const check = (fn) => {
	fn();
	checks += 1;
};

// 1. The notice is the LICENSE holder under MIT, ending at the build year
check(() => {
	const license = /^Copyright \(c\) (\d{4}) (.+)$/m.exec(read('LICENSE'));
	assert.equal(meta.holder, license[2]);
	assert.equal(meta.firstYear, Number(license[1]));
	assert.equal(meta.license, 'MIT');
	assert.equal(
		metadata.copyrightNotice(2026, meta),
		`Copyright © ${license[1]}–2026 ${license[2]}. MIT License.`
	);
	assert.equal(
		metadata.copyrightNotice(meta.firstYear, meta),
		`Copyright © ${license[1]} ${license[2]}. MIT License.`
	);
	assert.throws(() => metadata.copyrightNotice(meta.firstYear - 1, meta), /precedes/);
});

// 2. The build year is the commit's, so a rebuild of one commit is identical
check(() => {
	const seconds = Number(
		spawnSync('git', ['-C', ROOT, 'show', '-s', '--format=%ct', 'HEAD'], {
			encoding: 'utf8'
		}).stdout.trim()
	);
	const expected = Number(
		new Intl.DateTimeFormat('en', { year: 'numeric', timeZone: 'Europe/Paris' }).format(
			seconds * 1000
		)
	);
	assert.equal(metadata.buildYear(ROOT, {}), expected);
	// 2025-12-31T23:00Z is already 2026 in Paris.
	assert.equal(metadata.buildYear(ROOT, { SOURCE_DATE_EPOCH: '1767222000' }), 2026);
	assert.throws(() => metadata.buildYear(ROOT, { SOURCE_DATE_EPOCH: '' }), /positive epoch/);
	assert.throws(() => metadata.buildYear(ROOT, { ERGOPTI_BUILD_COMMIT: '0'.repeat(40) }));
});

// 3. The links come from CNAME and the updater's repository
check(() => {
	const { github } = JSON.parse(read(repoPaths.rel('updater', 'data/defaults.json')));
	assert.equal(meta.homepage, `https://${read('CNAME').trim()}`);
	assert.equal(meta.repository, `https://github.com/${github.owner}/${github.repo}`);
	assert.equal(meta.issues, `${meta.repository}/issues`);
});

// 4. The command line serves the shell builds the same values
check(() => {
	const run = spawnSync(
		'node',
		[
			repoPaths.expand('{tools.lib}/product/app-metadata.cjs'),
			'field',
			'copyright',
			'--year',
			'2030'
		],
		{ cwd: ROOT, encoding: 'utf8' }
	);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, `${metadata.copyrightNotice(2030, meta)}\n`);
	const bad = spawnSync(
		'node',
		[repoPaths.expand('{tools.lib}/product/app-metadata.cjs'), 'field', 'nope'],
		{
			cwd: ROOT,
			encoding: 'utf8'
		}
	);
	assert.notEqual(bad.status, 0, 'an unknown field must fail, not print an empty value');
});

// 5. macOS: Finder and Quick Look read the launcher's copyright and category
check(() => {
	const script = read(repoPaths.expand('{tools.build}/macos/build_macos_app.sh'));
	const start = script.indexOf('generate_info_plist() {');
	const generator = script.slice(start, script.indexOf('\n}\n', start));
	assert.ok(start > 0, 'build_macos_app.sh has no generate_info_plist');
	assert.match(
		generator,
		/plutil -replace NSHumanReadableCopyright -string "\$APP_COPYRIGHT" "\$plist"/,
		'the launcher Info.plist must carry the copyright Finder shows'
	);
	assert.match(
		generator,
		/plutil -replace LSApplicationCategoryType -string "\$APP_CATEGORY" "\$plist"/
	);
	assert.ok(
		generator.indexOf('NSHumanReadableCopyright') < generator.indexOf('plutil -lint'),
		'the keys are written before the plist is linted, and so before codesign seals it'
	);
	assert.match(meta.macosCategory, /^public\.app-category\.[a-z-]+$/);
	// The assignments the build runs yield the library's values.
	const assignments = script.split('\n').filter((line) => /^APP_(COPYRIGHT|CATEGORY)=/.test(line));
	assert.equal(assignments.length, 2, 'the build resolves the copyright and the category once');
	const shell = `set -eu; REPO_ROOT="$1"; ${assignments.join('; ')}; printf '%s|%s' "$APP_COPYRIGHT" "$APP_CATEGORY"`;
	const run = spawnBashScript(shell, [bashPath(ROOT)], { encoding: 'utf8' });
	assert.equal(run.status, 0, run.stderr);
	assert.equal(
		run.stdout,
		`${metadata.copyrightNotice(metadata.buildYear(), meta)}|${meta.macosCategory}`
	);
	assert.ok(
		script.indexOf('APP_COPYRIGHT=') < start,
		'the copyright is resolved before the plist is generated'
	);
	// The embedded engine shows under the application's name: it carries the
	// application's copyright and keeps Hammerspoon's own.
	const assemble = script.slice(script.indexOf('assemble_app() {'));
	assert.match(
		assemble,
		/plutil -replace NSHumanReadableCopyright -string "\$APP_COPYRIGHT Includes Hammerspoon: \$hs_copyright" "\$hs_plist"/
	);
	assert.ok(!/Copyright ©|Copyright \(c\)/.test(script), 'the build must not type a notice');
});

// 6. Linux: the menus and software centres read the entry and the metainfo
check(() => {
	const entry = metadata.desktopEntry({ exec: 'ergopti --tray', icon: 'ergopti' }, meta);
	assert.match(entry, /^\[Desktop Entry\]\n/);
	assert.match(
		entry,
		new RegExp(`^Name=${meta.productName}$`, 'm'),
		'the menus name the application'
	);
	assert.match(entry, new RegExp(`^Comment=${meta.summary}$`, 'm'));
	assert.match(entry, /^Categories=Utility;$/m);
	assert.match(entry, /^Keywords=(?:[a-z]+;)+$/m);
	assert.doesNotMatch(entry, /X-GNOME-Autostart/, 'only an autostart entry says so');
	const xml = metadata.appstreamMetainfo(
		{ id: 'fr.ergopti.Ergoptia', desktopId: 'x.desktop' },
		meta
	);
	for (const element of [
		'<project_license>MIT</project_license>',
		`<metadata_license>${meta.metadataLicense}</metadata_license>`,
		`<url type="homepage">${meta.homepage}</url>`,
		`<url type="bugtracker">${meta.issues}</url>`,
		`<url type="vcs-browser">${meta.repository}</url>`,
		`<url type="contact">${meta.issues}</url>`,
		`<developer_name>${meta.holder}</developer_name>`,
		'<content_rating type="oars-1.1"/>',
		'<category>Utility</category>',
		`<name>${meta.productName}</name>`,
		'<launchable type="desktop-id">x.desktop</launchable>'
	])
		assert.ok(xml.includes(element), `the metainfo must carry ${element}`);
	const lint = spawnSync('xmllint', ['--noout', '-'], { input: xml, encoding: 'utf8' });
	if (!lint.error) assert.equal(lint.status, 0, lint.stderr);
	// The one escaper also fills double-quoted attributes: a quote cannot end one.
	const quoted = metadata.appstreamMetainfo(
		{ id: 'fr.ergopti.Ergoptia', desktopId: 'x.desktop' },
		{ ...meta, summary: 'a "b" <c> & d' }
	);
	assert.ok(
		quoted.includes('<summary>a &quot;b&quot; &lt;c&gt; &amp; d</summary>'),
		'a double quote is escaped like the other markup characters'
	);
	const copyright = metadata.debianCopyright(2026, meta);
	assert.match(
		copyright,
		/^Format: https:\/\/www\.debian\.org\/doc\/packaging-manuals\/copyright-format\/1\.0\/$/m
	);
	assert.match(copyright, new RegExp(`^Copyright: ${meta.firstYear}–2026 ${meta.holder}$`, 'm'));
	assert.match(copyright, /^License: MIT\n Copyright \(c\)/m);
	// Each packager writes the shared values and types none of them.
	for (const rel of [
		repoPaths.expand('{tools.build}/linux/build-linux-deb.sh'),
		repoPaths.expand('{tools.build}/linux/build-linux-rpm.sh'),
		repoPaths.expand('{tools.build}/linux/appimage/build-linux-appimage.sh'),
		repoPaths.expand('{tools.build}/linux/build-linux-flatpak.sh'),
		repoPaths.expand('{tools.build}/linux/PKGBUILD')
	]) {
		const source = read(rel);
		assert.doesNotMatch(source, /example\.com|Ergopti Contributors/, `${rel} invents a maintainer`);
		assert.doesNotMatch(
			source,
			/^Comment=|^Summary: +[A-Z]|<project_license>/m,
			`${rel} types a field`
		);
	}
	const deb = read(repoPaths.expand('{tools.build}/linux/build-linux-deb.sh'));
	for (const line of [
		'Maintainer: $(node "$APP_METADATA" field maintainer)',
		'Homepage: $(node "$APP_METADATA" field homepage)',
		'Bugs: $(node "$APP_METADATA" field issues)',
		'Description: $(node "$APP_METADATA" field summary)'
	])
		assert.ok(deb.includes(line), `the Debian control must write ${line}`);
	assert.ok(deb.includes('debian-copyright > "$DEB_ROOT/usr/share/doc/$PACKAGE_NAME/copyright"'));
	assert.ok(deb.includes('metainfo --id fr.ergopti.Ergoptia --desktop-id ergoptia.desktop'));
	const rpm = read(repoPaths.expand('{tools.build}/linux/build-linux-rpm.sh'));
	for (const tag of ['Summary', 'License', 'URL', 'Vendor', 'Packager'])
		assert.match(rpm, new RegExp(`^${tag}: +\\$\\(node "\\$APP_METADATA" field [a-z]+\\)$`, 'm'));
	assert.ok(
		read(repoPaths.expand('{tools.build}/linux/build-linux-flatpak.sh')).includes(
			'metainfo --id "$APP_ID"'
		)
	);
	const { render } = require('../build/linux/render-arch-pkgbuild.cjs');
	const pkgbuild = render(read(repoPaths.expand('{tools.build}/linux/PKGBUILD')), {
		version: '1.2.3',
		sha256: 'a'.repeat(64)
	});
	assert.match(pkgbuild, new RegExp(`^# Maintainer: ${escapeRegExp(meta.maintainer)}$`, 'm'));
	assert.match(pkgbuild, new RegExp(`^pkgdesc="${meta.summary}"$`, 'm'));
	assert.match(pkgbuild, new RegExp(`^url="${meta.homepage}"$`, 'm'));
	assert.match(pkgbuild, new RegExp(`^Comment=${meta.summary}$`, 'm'));
});

console.log(`[OK] application metadata: ${checks} check(s).`);
