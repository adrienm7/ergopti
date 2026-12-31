// tools/test/test-mutation-android-tools-resources.cjs

/**
 * ==============================================================================
 * MODULE: Android APK Resources Test
 * DESCRIPTION:
 * Runs build-apk.cjs on stand-in tools and reads what it gave them: the manifest
 * with the product's names, the copied resources and the launcher icon made from
 * the logo, then the logos and manifests it refuses.
 *
 * ROOT CAUSE ENCODED:
 * A logo whose shape changed must stop the build: an icon drawn from half of it
 * would be published as the application's own.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
	apkSandbox,
	APP,
	LOGO,
	LOGO_PARTS,
	segment
} = require('./lib/mutation-android-tools-apk.cjs');

const box = apkSandbox();
const out = (file) => box.read(`${APP}/out/${file}`);
const before = box.snapshot();
// The resources are those of both applications: the light one needs no font.
const built = box.build([], { PHONE_DATA: 'light' });
assert.equal(built.status, 0, built.stderr);

// =================================
// ======= 1/ The resources ========
// =================================

assert.equal(
	out('AndroidManifest.xml'),
	'<manifest package="org.example.clavier" code="45" name="1.2.3" label="Shown App"/>\n'
);
assert.equal(out('res/values/colors.xml'), '<colors/>\n');

const XMLNS = 'xmlns:android="http://schemas.android.com/apk/res/android"';
const vector = (scale, inside) =>
	`<vector ${XMLNS} android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">` +
	'<group android:translateX="54" android:translateY="54">' +
	`<group android:scaleX="${scale}" android:scaleY="${scale}">${inside}</group></group></vector>\n`;
const shape = (color, data) => `<path android:fillColor="${color}" android:pathData="${data}"/>`;
const first =
	'<group android:translateX="3" android:translateY="4"><group android:scaleX="2" android:scaleY="2">' +
	`${shape('#111111', 'S1')}</group></group>`;
const inner =
	'<group android:rotation="45"><group android:translateX="7" android:translateY="0">' +
	`<group android:scaleX="1.5" android:scaleY="0.5">${shape('#222222', 'S2')}</group></group></group>`;
const around = (inside) => `<group android:rotation="12">${inside}</group>`;

assert.equal(
	out('res/drawable/icon_back.xml'),
	vector(
		'0.4',
		[
			shape('#aabbcc', 'M0 0 L1 1'),
			shape('#123456', 'M2'),
			shape('#DDeeFF', 'M3'),
			shape('#000000', 'M4'),
			shape('#ffffff', 'M5')
		].join('')
	)
);
assert.equal(out('res/drawable/icon_star.xml'), vector('0.118', around(first + inner)));
assert.equal(out('res/drawable/icon_plain.xml'), vector('0.118', around(inner)));
const layer = (name, drawable) => `<${name} android:drawable="@drawable/${drawable}"/>`;
assert.equal(
	out('res/mipmap-anydpi-v26/icon.xml'),
	`<adaptive-icon ${XMLNS}>${layer('background', 'icon_back')}` +
		`${layer('foreground', 'icon_star')}${layer('monochrome', 'icon_plain')}</adaptive-icon>\n`
);

// Nothing but out/ and the log of the stand-ins was written.
const after = box.snapshot();
for (const [file, text] of Object.entries(before))
	assert.equal(after[file], text, `${file} must be left as it was`);
assert.deepEqual(
	Object.keys(after).filter(
		(file) => !(file in before) && !file.startsWith(`${APP}/out/`) && file !== 'calls.log'
	),
	[]
);

// ===============================
// ======= 2/ The refusals =======
// ===============================

const refusedLogo = (parts, message) => {
	box.plant(LOGO, parts.join('\n'));
	const child = box.build();
	assert.equal(child.status, 1, message);
	assert.equal(child.stderr.trim(), `${box.at(LOGO)}: ${message}`);
	assert.ok(!child.calls.some(({ name }) => name === 'aapt'), 'nothing is packed');
};
const SHAPE = 'five segments and two stars were expected';
const without = (text) => LOGO_PARTS.filter((part) => !part.includes(text));
refusedLogo(without('M4'), SHAPE);
refusedLogo([...LOGO_PARTS, segment('#000', 'M6')], SHAPE);
refusedLogo(without('S1'), SHAPE);
refusedLogo([...LOGO_PARTS, '<path fill="#000" transform="scale(1)" d="S3"/>'], SHAPE);
refusedLogo(without('<g '), SHAPE);
refusedLogo(
	LOGO_PARTS.map((part) => part.replace('scale(2)', 'skewX(2)')),
	'unknown transform skewX'
);

box.plant(LOGO, LOGO_PARTS.join('\n'));
box.plant(`${APP}/AndroidManifest.xml`, '<manifest package="{application_id}" x="{nope}"/>');
const unknown = box.build();
assert.equal(unknown.status, 1);
assert.equal(unknown.stderr.trim(), 'AndroidManifest.xml: unknown {nope}');
assert.ok(!fs.existsSync(box.at(APP, 'out', 'res')), 'the build stops before the resources');

console.log('android tools resources: ok');
