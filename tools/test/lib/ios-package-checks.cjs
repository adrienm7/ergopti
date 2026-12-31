// tools/test/lib/ios-package-checks.cjs

/**
 * ==============================================================================
 * MODULE: iOS Package Checks
 * DESCRIPTION:
 * Holds the check of the package made for anyone to sign (check-ipa.mjs): it
 * accepts a right one, with its keyboard and its widgets, and refuses each fault.
 *
 * FEATURES & RATIONALE:
 * 1. They run in test-ios-app.cjs, beside the other checks of the iOS job, on
 *    packages written here: no Mac is asked for one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../../lib/repo-paths.cjs');
const { list, pack, program } = require('./ipa-fixture.cjs');

const IPA_APP = 'Payload/App.app';
const IPA_KEYBOARD = `${IPA_APP}/PlugIns/Keyboard.appex`;
const WORDS = `${IPA_KEYBOARD}/carried/words/fr.words`;
/** What Apple's strip adds to a program that kept no local symbol. */
const STRIPPED = { name: 'radr://5614542', type: 0x3c };
const KEYBOARD_POINT = 'com.apple.keyboard-service';
const IPA_WIDGETS = `${IPA_APP}/PlugIns/Widgets.appex`;
const WIDGETS_POINT = 'com.apple.widgetkit-extension';

/** What the app says of its icon, and the keyboard of what it extends. */
const iconNamed = (name) => ({
	CFBundleIcons: { CFBundlePrimaryIcon: { CFBundleIconName: name } }
});
const extensionAt = (point) => ({ NSExtension: { NSExtensionPointIdentifier: point } });

/** The files of a right package, and the makers of those a fault replaces. */
function rightPackage(names, icon) {
	const entitlements = { 'com.apple.security.application-groups': [names.APP_GROUP] };
	const code = (over) => ({ data: program({ entitlements, ...over }), mode: 0o755 });
	const info = (id, executable, over) => ({
		data: Buffer.from(
			list({
				CFBundleIdentifier: id,
				CFBundleExecutable: executable,
				AppGroup: names.APP_GROUP,
				CFBundleShortVersionString: names.APP_VERSION,
				CFBundleVersion: names.APP_BUILD,
				...over
			})
		)
	});
	const files = {
		[`${IPA_APP}/App`]: code(),
		[`${IPA_APP}/Info.plist`]: info(names.APP_ID, 'App', iconNamed(icon)),
		[`${IPA_APP}/Assets.car`]: { data: Buffer.from('icon') },
		[`${IPA_APP}/_CodeSignature/CodeResources`]: { data: Buffer.from('sums') },
		[`${IPA_KEYBOARD}/Keyboard`]: code({
			symbols: [
				STRIPPED,
				{ name: '__mh_execute_header', type: 0x0f },
				{ name: '_malloc', type: 0x01 }
			]
		}),
		[`${IPA_KEYBOARD}/Info.plist`]: info(
			names.KEYBOARD_ID,
			'Keyboard',
			extensionAt(KEYBOARD_POINT)
		),
		[`${IPA_WIDGETS}/Widgets`]: code(),
		[`${IPA_WIDGETS}/Info.plist`]: info(
			`${names.APP_ID}.widgets`,
			'Widgets',
			extensionAt(WIDGETS_POINT)
		),
		[WORDS]: { data: Buffer.from('mots') }
	};
	return { files, code, info };
}

/** What replaces a file of the right package, null taking it away, and what the check then says. */
function brokenPackages({ APP_ID, KEYBOARD_ID }, { files, code, info }) {
	const app = (file) => ({ [`${IPA_APP}/App`]: file });
	const { data } = files[`${IPA_APP}/App`];
	const extension = (id, point) => ({
		[`${IPA_KEYBOARD}/Info.plist`]: info(id, 'Keyboard', extensionAt(point))
	});
	const leftovers = ['embedded.mobileprovision', 'PlugIns/Tests.xctest/Tests', 'App.dSYM/App'];
	return [
		[{ [`${IPA_KEYBOARD}/Keyboard`]: null }, /no Keyboard$/],
		[{ [`${IPA_APP}/Info.plist`]: null }, /no Info\.plist$/],
		[app(code({ entitlements: undefined })), /its signature asks null$/],
		[app(code({ entitlements: {} })), /its signature asks \{\}$/],
		[app(code({ platform: 7 })), /not for a real device$/],
		[app({ data }), /not executable$/],
		[
			app(code({ symbols: [{ name: '_$s8Keyboard', type: 0x0f }] })),
			/1 symbols left: _\$s8Keyboard$/
		],
		[app(code({ symbols: [{ name: 'a.swift', type: 0x64 }] })), /1 symbols left: a\.swift$/],
		[app(code({ symbols: [{ name: '', type: 0x4e }] })), /1 symbols left: $/],
		// Neither its kind nor its name alone is that symbol.
		[app(code({ symbols: [{ ...STRIPPED, name: 'gcc2_compiled.' }] })), /left: gcc2_compiled\.$/],
		[app(code({ symbols: [{ ...STRIPPED, type: 0x64 }] })), /1 symbols left: radr:/],
		[extension('other', KEYBOARD_POINT), /CFBundleIdentifier is other/],
		[
			{ [`${IPA_KEYBOARD}/Info.plist`]: info(KEYBOARD_ID, 'Keyboard', { CFBundleVersion: 'old' }) },
			/CFBundleVersion is old, not /
		],
		[
			extension(KEYBOARD_ID, 'other'),
			/Keyboard\.appex\/: does not extend com\.apple\.keyboard-service$/
		],
		[{ [`${IPA_WIDGETS}/Widgets`]: null }, /no Widgets$/],
		[
			{ [`${IPA_WIDGETS}/Info.plist`]: info(`${APP_ID}.widgets`, 'Widgets', extensionAt('other')) },
			/Widgets\.appex\/: does not extend com\.apple\.widgetkit-extension$/
		],
		[
			{ [`${IPA_WIDGETS}/Widgets`]: code({ entitlements: {} }) },
			/Widgets: its signature asks \{\}$/
		],
		[{ [`${IPA_APP}/Info.plist`]: info(APP_ID, 'App') }, /no icon$/],
		[{ [`${IPA_APP}/Assets.car`]: null }, /no icon$/],
		[{ [WORDS]: null }, /fr\.words: missing$/],
		[{ [WORDS]: { data: Buffer.from('old') } }, /: changed$/],
		...leftovers.map((name) => [{ [`${IPA_APP}/${name}`]: { data } }, /has no place here$/])
	];
}

/** The check of the package accepts a right one and refuses each fault. */
async function checkPackage() {
	const tool = (name) => import(pathToFileURL(repoPaths.abs('ergoptia.ios', 'tools', name)));
	const all = await tool('app-names.mjs');
	const names = { ...all, KEYBOARD_ID: all.EXTENSIONS[0].id };
	const { faultsOf } = await tool('check-ipa.mjs');
	const { ICON } = await tool('make-icon.mjs');
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ios-package-'));
	try {
		const carried = path.join(folder, 'carried');
		fs.mkdirSync(path.join(carried, 'words'), { recursive: true });
		fs.writeFileSync(path.join(carried, 'words', 'fr.words'), 'mots');
		const right = rightPackage(names, ICON);
		const faults = (change) => {
			const files = Object.entries({ ...right.files, ...change }).filter(([, file]) => file);
			const file = path.join(folder, 'App.ipa');
			fs.writeFileSync(file, pack(new Map(files)));
			return faultsOf(file, carried);
		};
		assert.deepEqual(await faults({}), []);
		for (const [change, fault] of brokenPackages(names, right)) {
			const said = await faults(change);
			const isSaid = said.some((line) => fault.test(line));
			assert.ok(isSaid, `${Object.keys(change)}: ${fault}, not « ${said.join(', ')} »`);
		}
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

module.exports = Object.freeze({ checkPackage });
