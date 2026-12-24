// tools/test/test-editor-mutation-compiler-export.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (macOS export)
 * DESCRIPTION:
 * Exports the macOS artifacts of small structured sources, against the files
 * and refusals that {format}/schema/layout-source-format.md
 * defines (« macOS bundle »).
 *
 * FEATURES & RATIONALE:
 * 1. Package sources in this realm (lib/layout-editor-package.cjs), so a
 *    mutation run on the compiler reaches these assertions.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Compiler, Composer, TABLES, refuses } = require('./lib/editor-mutation-compiler.cjs');

// ===============================
// ======= 1/ macOS export =======
// ===============================

const PNG_HEADER = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13];
const word = (value) => [
	(value >>> 24) & 255,
	(value >>> 16) & 255,
	(value >>> 8) & 255,
	value & 255
];
const ascii = (text) => [...text].map((c) => c.charCodeAt(0));
const png = (width, height = width, rest = []) => [
	...PNG_HEADER,
	...ascii('IHDR'),
	...word(width),
	...word(height),
	...rest
];
const demo = (macos, extra = {}) => ({
	format: 'ergopti-layout',
	version: 1,
	layout: { id: 'demo', name: 'Demo' },
	physical: { base: 'iso' },
	layers: [
		{
			id: 'base',
			required: [],
			optional: [],
			keys: { Backquote: { text: '$' }, IntlBackslash: { text: 'ê' } }
		}
	],
	...(macos ? { exports: { macos } } : {}),
	...extra
});
const exported = (source, format, icons) => Compiler.exportMacos(source, TABLES, format, icons);
const compiledText = (source, variant) =>
	Compiler.compileKeylayout(source, TABLES, { variant }).text;
const NOT_CERTIFIED =
	'Native loading by macOS is not certified by this export; install and select it to check.';
const GENERIC_ICON = 'A variant without exports.macos.icon shows the generic layout icon.';

{
	// Declared names, both icons, a language and a version, with every escaped character.
	const source = demo(
		{
			format: 'bundle',
			internal_name: 'a&&<<>>',
			ansi_internal_name: 'b',
			ansi_display_name: '"A"\\\\N',
			keyboard_id: 0,
			ansi_keyboard_id: -7,
			input_source_id: 'org.demo.<x>',
			version: '2.0&',
			icon: 'one.png',
			ansi_icon: 'two.png'
		},
		{ layout: { id: 'demo', name: '<De&mo>', languages: ['fr&', 'en'] } }
	);
	const icons = { 'one.png': Uint8Array.from(png(16)), 'two.png': Uint8Array.from(png(32)) };
	const { files, report } = exported(source, undefined, icons);
	const entry = (name, id) => [
		`\t<key>KLInfo_${name}</key>`,
		'\t<dict>',
		'\t\t<key>TICapsLockLanguageSwitchCapable</key>',
		'\t\t<true/>',
		'\t\t<key>TISIconIsTemplate</key>',
		'\t\t<false/>',
		'\t\t<key>ICNS</key>',
		`\t\t<string>${name}.icns</string>`,
		'\t\t<key>TISInputSourceID</key>',
		`\t\t<string>${id}</string>`,
		'\t\t<key>TISIntendedLanguage</key>',
		'\t\t<string>fr&amp;</string>',
		'\t</dict>'
	];
	const header = [
		'<?xml version="1.0" encoding="UTF-8"?>',
		'<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">',
		'<plist version="1.0">',
		'<dict>'
	];
	const pair = (name, value) => [`\t<key>${name}</key>`, `\t<string>${value}</string>`];
	const end = ['</dict>', '</plist>', ''];
	const root = 'a&&<<>>.bundle/Contents';
	const strings = '\ufeff"a&&<<>>" = "<De&mo>";\n"b" = "\\"A\\"\\\\\\\\N";\n';
	const icon = (type, size) =>
		Uint8Array.from([...ascii('icns'), ...word(40), ...ascii(type), ...word(32), ...png(size)]);
	assert.deepEqual(files, [
		{
			path: `${root}/Info.plist`,
			text: [
				...header,
				...pair('CFBundleIdentifier', 'org.demo.&lt;x&gt;'),
				...pair('CFBundleName', '&lt;De&amp;mo&gt;'),
				...pair('CFBundleShortVersionString', '2.0&amp;'),
				...pair('CFBundleVersion', '2.0&amp;'),
				...entry('a&amp;&amp;&lt;&lt;&gt;&gt;', 'org.demo.&lt;x&gt;'),
				...entry('b', 'org.demo.&lt;x&gt;.ansi'),
				...end
			].join('\n'),
			encoding: 'utf8'
		},
		{
			path: `${root}/version.plist`,
			text: [
				...header,
				...pair('BuildVersion', '2.0&amp;'),
				...pair('ProjectName', '&lt;De&amp;mo&gt;'),
				...pair('SourceVersion', '2.0&amp;'),
				...end
			].join('\n'),
			encoding: 'utf8'
		},
		{
			path: `${root}/Resources/a&&<<>>.keylayout`,
			text: compiledText(source, 'iso'),
			encoding: 'utf8'
		},
		{ path: `${root}/Resources/a&&<<>>.icns`, bytes: icon('icp4', 16), encoding: 'binary' },
		{ path: `${root}/Resources/b.keylayout`, text: compiledText(source, 'ansi'), encoding: 'utf8' },
		{ path: `${root}/Resources/b.icns`, bytes: icon('icp5', 32), encoding: 'binary' },
		{ path: `${root}/Resources/en.lproj/InfoPlist.strings`, text: strings, encoding: 'utf16le' },
		{ path: `${root}/Resources/fr.lproj/InfoPlist.strings`, text: strings, encoding: 'utf16le' }
	]);
	assert.deepEqual(report, {
		target: 'macos',
		status: 'native',
		artifact: 'bundle',
		format: 'bundle',
		variants: [
			{
				variant: 'iso',
				internal: 'a&&<<>>',
				display: '<De&mo>',
				keyboardId: 0,
				inputSource: 'org.demo.<x>'
			},
			{
				variant: 'ansi',
				internal: 'b',
				display: '"A"\\\\N',
				keyboardId: -7,
				inputSource: 'org.demo.<x>.ansi'
			}
		],
		omitted: [],
		limitations: [NOT_CERTIFIED]
	});
}

{
	// Without any macOS preference: a bundle named after the layout id, version 1.0.
	const variants = [
		{
			variant: 'iso',
			internal: 'demo',
			display: 'Demo',
			keyboardId: Composer.keyboardId('demo'),
			inputSource: 'com.apple.keyboardlayout.demo'
		},
		{
			variant: 'ansi',
			internal: 'demo_ansi',
			display: 'Demo ANSI',
			keyboardId: Composer.keyboardId('demo_ansi'),
			inputSource: 'com.apple.keyboardlayout.demo.ansi'
		}
	];
	for (const source of [demo(), demo(null, { exports: {} }), demo({ format: 'bundle' })]) {
		const { files, report } = exported(source);
		assert.deepEqual(
			files.map(({ path, encoding }) => [path, encoding]),
			[
				['demo.bundle/Contents/Info.plist', 'utf8'],
				['demo.bundle/Contents/version.plist', 'utf8'],
				['demo.bundle/Contents/Resources/demo.keylayout', 'utf8'],
				['demo.bundle/Contents/Resources/demo_ansi.keylayout', 'utf8'],
				['demo.bundle/Contents/Resources/en.lproj/InfoPlist.strings', 'utf16le'],
				['demo.bundle/Contents/Resources/fr.lproj/InfoPlist.strings', 'utf16le']
			]
		);
		const [info, version, , , strings] = files;
		assert.match(version.text, /<key>BuildVersion<\/key>\n\t<string>1\.0<\/string>/);
		assert.equal(
			info.text.slice(
				info.text.indexOf('\t<key>KLInfo_demo<'),
				info.text.indexOf('\t<key>KLInfo_demo_ansi<')
			),
			[
				'\t<key>KLInfo_demo</key>',
				'\t<dict>',
				'\t\t<key>TICapsLockLanguageSwitchCapable</key>',
				'\t\t<true/>',
				'\t\t<key>TISInputSourceID</key>',
				'\t\t<string>com.apple.keyboardlayout.demo</string>',
				'\t</dict>',
				''
			].join('\n')
		);
		assert.equal(strings.text, '\ufeff"demo" = "Demo";\n"demo_ansi" = "Demo ANSI";\n');
		assert.deepEqual(report, {
			target: 'macos',
			status: 'native',
			artifact: 'bundle',
			format: 'bundle',
			variants,
			omitted: [],
			limitations: [GENERIC_ICON, NOT_CERTIFIED]
		});
	}
	// One loose .keylayout, from the declared format or the asked one, which wins.
	for (const [index, format] of ['iso', 'ansi'].entries())
		for (const [declared, asked] of [
			[format, undefined],
			['bundle', format]
		]) {
			const source = demo({ format: declared });
			const { files, report } = exported(source, asked);
			assert.deepEqual(files, [
				{
					path: `${variants[index].internal}.keylayout`,
					text: compiledText(source, format),
					encoding: 'utf8'
				}
			]);
			assert.deepEqual(report, {
				target: 'macos',
				status: 'native',
				artifact: 'keylayout',
				format,
				variants: [variants[index]],
				omitted: [],
				limitations: [GENERIC_ICON, NOT_CERTIFIED]
			});
		}
	assert.notEqual(compiledText(demo(), 'iso'), compiledText(demo(), 'ansi'));
	// What the .keylayout leaves out makes the export partial.
	const partial = exported(demo(null, { windows: { flags: ['altgr'] } })).report;
	assert.equal(partial.status, 'partial');
	assert.deepEqual(partial.omitted, [{ path: 'windows', reason: 'windows_only_flags' }]);

	refuses(() => exported(demo(), 'dmg'), 'source_invalid', 'exports.macos.format');
	refuses(() => exported({ ...demo(), version: 2 }), 'source_version', 'version');
	refuses(
		() => exported(demo({ format: 'bundle', ansi_internal_name: 'demo' })),
		'source_duplicate',
		'exports.macos.ansi_internal_name'
	);
}

// ========================
// ======= 2/ Icons =======
// ========================

{
	const iconic = demo({ format: 'iso', icon: 'one.png' });
	const icnsOf = (bytes) => exported(iconic, undefined, { 'one.png': bytes }).files[1];
	for (const [size, type] of [
		[16, 'icp4'],
		[32, 'icp5'],
		[64, 'icp6'],
		[128, 'ic07'],
		[256, 'ic08'],
		[512, 'ic09'],
		[1024, 'ic10']
	]) {
		// Bytes read from inside a larger buffer are the picture's own.
		const picture = png(size, size, [1, 2, 3]);
		const inside = Uint8Array.from([9, 9, 9, ...picture, 9]).subarray(3, 3 + picture.length);
		assert.deepEqual(icnsOf(inside), {
			path: 'demo.icns',
			bytes: Uint8Array.from([
				...ascii('icns'),
				...word(picture.length + 16),
				...ascii(type),
				...word(picture.length + 8),
				...picture
			]),
			encoding: 'binary'
		});
	}
	const path = 'exports.macos.icon';
	for (const size of [0, 48, 2048])
		refuses(() => icnsOf(Uint8Array.from(png(size))), 'source_icon_size', path);
	refuses(() => icnsOf(Uint8Array.from(png(16, 32))), 'source_icon_size', path);
	refuses(() => icnsOf(Uint8Array.from(png(16)).subarray(0, 23)), 'source_icon_png', path);
	refuses(() => icnsOf(new Uint8Array(0)), 'source_icon_png', path);
	refuses(() => icnsOf(png(16)), 'source_icon_png', path);
	refuses(() => icnsOf(null), 'source_icon_png', path);
	refuses(() => icnsOf(Uint16Array.from(png(16))), 'source_icon_png', path);
	for (const index of [0, 1, 2, 3, 4, 5, 6, 7, 12, 13, 14, 15]) {
		const damaged = Uint8Array.from(png(16));
		damaged[index] ^= 1;
		refuses(() => icnsOf(damaged), 'source_icon_png', path);
	}
	refuses(() => exported(iconic), 'source_icon_missing', path);
	refuses(() => exported(iconic, undefined, { 'other.png': null }), 'source_icon_missing', path);
	const inherited = demo({ format: 'iso', icon: 'one.png' });
	refuses(
		() => exported(inherited, undefined, Object.create({ 'one.png': Uint8Array.from(png(16)) })),
		'source_icon_missing',
		path
	);

	// The ANSI variant takes its own icon, else the ISO one; alone, it leaves ISO without.
	const icons = { 'one.png': Uint8Array.from(png(16)), 'two.png': Uint8Array.from(png(32)) };
	const drawn = (macos) => {
		const { files, report } = exported(demo({ format: 'bundle', ...macos }), undefined, icons);
		return {
			icons: files
				.filter((file) => file.encoding === 'binary')
				.map((file) => [
					file.path.split('/').pop(),
					String.fromCharCode(...file.bytes.slice(8, 12))
				]),
			generic: report.limitations.includes(GENERIC_ICON)
		};
	};
	assert.deepEqual(drawn({ icon: 'one.png' }), {
		icons: [
			['demo.icns', 'icp4'],
			['demo_ansi.icns', 'icp4']
		],
		generic: false
	});
	assert.deepEqual(drawn({ ansi_icon: 'two.png' }), {
		icons: [['demo_ansi.icns', 'icp5']],
		generic: true
	});
	refuses(
		() =>
			exported(demo({ format: 'ansi', icon: 'one.png', ansi_icon: 'no.png' }), undefined, icons),
		'source_icon_missing',
		'exports.macos.ansi_icon'
	);
	refuses(
		() =>
			exported(demo({ format: 'ansi', ansi_icon: 'one.png' }), undefined, {
				'one.png': new Uint8Array(30)
			}),
		'source_icon_png',
		'exports.macos.ansi_icon'
	);
}

console.log('layout source compiler macOS export: ok');
