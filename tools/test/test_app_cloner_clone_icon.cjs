// tools/test/test_app_cloner_clone_icon.cjs

/**
 * ==============================================================================
 * MODULE: The Icon App Cloner Gives A Clone
 * DESCRIPTION:
 * Runs the shipped clone_app.sh, under zsh as on a Mac, over applications whose
 * icon is named, unnamed, missing or unreadable, and over chosen pictures.
 *
 * ROOT CAUSE ENCODED (app-cloner-tint-fallback): the script had a line for an icon
 * that cannot be tinted, and errexit ended it one line before. An application with
 * a palette picture could not be cloned.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const {
	chunk,
	CLONE_ID,
	leavesNothing,
	plist,
	prepare,
	SHADES,
	ZSH
} = require('./lib/app_cloner_host.cjs');
const { runScenarios } = require('./lib/macos_script_host.cjs');

if (!ZSH) {
	console.log('[SKIP] clone_app.sh is a zsh script and this host has no zsh; macOS has one.');
	process.exit(0);
}

runScenarios('app cloner icon', [
	[
		'the icon comes from the best picture the application has',
		(host) => {
			const cases = [
				// name in Info.plist, its .icns, another .icns, what is drawn
				['icon.icns', 'icon_256x256 small\nicon_512x512 source\n', null, 'source'],
				['icon', 'icon_256x256 small\nicon_512x512@2x source\n', null, 'source'],
				['icon', 'icon_256x256@2x source\nicon_256x256 small\n', null, 'source'],
				['icon', 'icon_512x512@2x source\nicon_512x512 small\n', null, 'source'],
				['icon', 'icon_256x256 source\n', 'icon_512x512 small\n', 'source'],
				['absent', 'icon_256x256 source\n', null, 'source'],
				[null, 'icon_256x256 source\n', null, 'source'],
				['icon', 'icon_16x16 small\n', null, 'finder'],
				['icon', null, null, 'finder']
			];
			for (const [icon, pictures, other, shade] of cases) {
				const mac = prepare(host, { icon, pictures });
				if (other) host.write('Source.app/Contents/Resources/zz_other.icns', other);
				host.double('find', 'exec /usr/bin/find "$@"');
				host.forget();
				const run = mac.clone({ mode: 'custom' });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				const named = icon && icon !== 'absent' && pictures;
				assert.equal(host.calls('find').length, named ? 0 : 1, 'a named icon is not searched');
				assert.deepEqual(mac.final(), SHADES[shade], `${icon} with ${pictures}`);
				const said = /^No \.icns found/m.test(fs.readFileSync(mac.log, 'utf8'));
				assert.equal(said, shade === 'finder');
				fs.rmSync(mac.source, { recursive: true });
			}
		}
	],
	[
		'an application whose icon nothing can read gets one drawn from its name',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({ mode: 'custom' }, { ICONUTIL_REFUSES: '1', FINDER_REFUSES: '1' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
			assert.deepEqual(mac.final(), SHADES.drawn);
			const drawn = fs.readFileSync(path.join(host.root, 'seen/drawn.svg'), 'utf8');
			assert.match(drawn, />So<\/text>/, 'the first two letters of the application');
			assert.match(fs.readFileSync(mac.log, 'utf8'), /^Fallback generic icon$/m);
			fs.rmSync(path.join(mac.applications, 'My Notes.app'), { recursive: true });
			plist(host, mac.dock, { 'persistent-apps': [{}] });
			const blind = mac.clone(
				{},
				{ ICONUTIL_REFUSES: '1', FINDER_REFUSES: '1', QUICKLOOK_REFUSES: '1' }
			);
			assert.notEqual(blind.status, 0, 'a clone without any icon is refused');
			assert.match(fs.readFileSync(mac.log, 'utf8'), /^Tint failed — using base PNG$/m);
			leavesNothing(host, mac);
		}
	],
	[
		'a chosen picture is used as it is, and a wrong one gives the source icon back',
		(host) => {
			const mac = prepare(host);
			const said = () => fs.readFileSync(mac.log, 'utf8');
			const cases = [
				['chosen.png', 'a picture', 'chosen'],
				['chosen.ICNS', 'icon_16x16 small\nicon_256x256 small\nicon_512x512 chosen\n', 'chosen'],
				['wrong.png', 'wrong bytes', 'source'],
				['wrong.icns', 'icon_16x16 small\n', 'source']
			];
			for (const [name, content, shade] of cases) {
				const picture = host.write(`pictures/${name}`, content);
				fs.writeFileSync(mac.log, '');
				const run = mac.clone({ mode: 'custom', picture });
				assert.equal(run.status, 0, run.stdout + run.stderr);
				assert.deepEqual(mac.final(), SHADES[shade], name);
				assert.doesNotMatch(run.stdout, /No such file/);
				assert.doesNotMatch(said(), /^Tint failed/m);
				assert.equal(said().includes(`Custom icon source: ${picture}\n`), shade === 'chosen');
				assert.equal(/^Custom icon conversion failed/m.test(said()), shade === 'source');
				assert.match(said(), /^Icon mode: custom \(no processing\)$/m);
				assert.doesNotMatch(run.stdout, /icon OK/);
			}
			// iconutil refusing the chosen one is no reason to stop either.
			const picture = host.write('pictures/refused.icns', 'icon_512x512 chosen\n');
			const refused = mac.clone({ mode: 'custom', picture }, { ICONUTIL_REFUSES: '1' });
			assert.equal(refused.status, 0, refused.stdout + refused.stderr);
			assert.deepEqual(mac.final(), SHADES.finder);
			// No picture, or one that is gone.
			for (const missing of ['', '/nowhere/picture.png']) {
				fs.writeFileSync(mac.log, '');
				assert.equal(mac.clone({ mode: 'custom', picture: missing }).status, 0);
				assert.deepEqual(mac.final(), SHADES.source);
				assert.doesNotMatch(said(), /^Custom icon/m);
			}
			// A picture without the custom mode is not the one that counts.
			const chosen = host.write('pictures/chosen.png', 'a picture');
			assert.equal(mac.clone({ mode: 'bw', picture: chosen }).status, 0);
			assert.deepEqual(mac.final(), Array(3).fill(Math.round(0.2126 * 200 + 0.7874 * 40)));
		}
	],
	[
		'(app-cloner-tint-fallback) an icon that cannot be tinted is kept as it is',
		(host) => {
			const mac = prepare(host);
			// A picture with a palette: valid, but its rows are not the tint's.
			const header = Buffer.from([0, 0, 0, 1, 0, 0, 0, 1, 8, 3, 0, 0, 0]);
			const palette = Buffer.concat([
				Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
				chunk('IHDR', header),
				chunk('PLTE', Buffer.from(SHADES.source)),
				chunk('IDAT', zlib.deflateSync(Buffer.from([0, 0]))),
				chunk('IEND', Buffer.alloc(0))
			]);
			host.write('shades/source.png', palette);
			const run = mac.clone();
			assert.equal(run.status, 0, run.stdout + run.stderr);
			assert.match(fs.readFileSync(mac.log, 'utf8'), /^Tint failed — using base PNG$/m);
			assert.deepEqual(fs.readFileSync(path.join(host.root, 'seen/final.png')), palette);
		}
	],
	[
		'a picture sips cannot resize, a signature or a registration refused do not stop the clone',
		(host) => {
			const mac = prepare(host);
			const run = mac.clone({}, { SIPS_REFUSES: '1', SIGN_REFUSES: '1', REGISTER_REFUSES: '1' });
			assert.equal(run.status, 0, run.stdout + run.stderr);
			const icon = path.join(mac.applications, 'My Notes.app/Contents/Resources/AppIcon.icns');
			assert.equal(fs.readFileSync(icon, 'utf8'), 'icon_512x512@2x.png picture\n');
			const log = fs.readFileSync(mac.log, 'utf8');
			assert.match(log, /^stub signed$/m);
			assert.match(log, /^=== End of diagnostic ===$/m);
			assert.ok(log.includes(`identifier: ${CLONE_ID}`));
		}
	]
]);
