// tools/test/lib/mutation-android-tools-apk.cjs

/**
 * ==============================================================================
 * MODULE: Android APK Sandbox
 * DESCRIPTION:
 * The sandbox of build-apk.cjs: a small app with its logo, and stand-ins of every
 * tool on PATH that note the command, the folder and the key password they got.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const products = require('#products');
const { TOUCH, plantSharedData } = require('./mutation-android-tools-data.cjs');
const { sandbox, toolSource } = require('./mutation-android-tools-sandbox.cjs');

const TOOLS = ['keytool', 'node', 'aapt', 'javac', 'jar', 'java', 'zipalign', 'apksigner'];
/** Those only the complete app needs. */
const PACKERS = ['zip', 'unzip'];
const APP = 'ergoptia.android';
// The sandbox names its folders by path id.
const SHARED_ID = `${products.name('app', 'slug')}.shared`;
const LOGO = 'site_img/logo/logo_simple_square.svg';
const MANIFEST =
	'<manifest package="{application_id}" code="{version_code}" name="{version_name}" label="{app_label}"/>\n';

/** A layout Android lacks, the only one of the list, and the place of its key. */
const SYSTEM_LAYOUT = {
	...{ id: 'mine', name: 'A & "B"', language: 'en' },
	rows: { KeyQ: ['a', 'A', null, null] }
};

const segment = (color, data) => `<path fill="${color}" d="${data}"/>`;
const LOGO_PARTS = [
	'<svg>',
	segment('#abc', 'M0 0\n\t L1 1'),
	segment('#123456', 'M2'),
	'<path style="fill: #DeF" d="M3"/>',
	segment('#000', 'M4'),
	segment('#fff', 'M5'),
	'<g transform="rotate(12)">',
	'<path fill="#111111" transform="translate(3, 4) scale(2)" d="S1"/>',
	'<path fill="#222" transform="rotate(45) translate(7) scale(1.5 0.5)" d="S2"/>',
	'</g>',
	'</svg>'
];

/** Each tool is one script: it logs its call, and fails as FAIL_TOOL or KILL_TOOL asks. */
const fakeTool = (name) => `#!${process.execPath}
const fs = require('node:fs');
const path = require('node:path');
const name = ${JSON.stringify(name)};
const argv = process.argv.slice(2);
const at = argv.indexOf('-keystore');
fs.appendFileSync(process.env.TOOL_LOG, JSON.stringify({
	name, argv, cwd: process.cwd(), pass: process.env.ANDROID_KEYSTORE_PASS ?? null,
	...(at < 0 ? {} : { keyExisted: fs.existsSync(argv[at + 1]) })
}) + '\\n');
// keytool writes its file, so it needs the folder, and a tool's words reach the user.
if (at >= 0) fs.writeFileSync(argv[at + 1], 'key');
if (process.env.SAY === name) console.log(name + ' speaks');
// aapt writes R.java of the resources it packs, in the folder of the package.
if (name === 'aapt' && argv.includes('-J')) {
	const gen = path.join(argv[argv.indexOf('-J') + 1], argv[argv.indexOf('--custom-package') + 1]);
	fs.mkdirSync(gen, { recursive: true });
	fs.writeFileSync(path.join(gen, 'R.java'), '');
}
if (name === 'node') fs.mkdirSync(path.join(process.env.ANDROID_SANDBOX, '${APP}', 'out', 'assets'), { recursive: true });
// javac leaves the class of Java a lambda needs in the constants of the file that holds it.
if (name === 'javac' && process.env.LAMBDA_IN) {
	const file = path.join(argv[argv.indexOf('-d') + 1], process.env.LAMBDA_IN);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, 'constants java/lang/invoke/LambdaMetafactory end');
}
// An APK is a list of its files here, each with its content.
const listed = (apk) => JSON.parse(fs.readFileSync(apk, 'latin1'));
const kept = (apk, files) => fs.writeFileSync(apk, JSON.stringify(files), 'latin1');
if (name === 'aapt' && argv.includes('-F')) kept(argv[argv.indexOf('-F') + 1], { manifest: 'light' });
if (name === 'aapt' && argv[0] === 'add') kept(argv[1], { ...listed(argv[1]), [argv[2]]: 'code' });
// make-assets.mjs leaves there what only the complete app has.
if (name === 'node' && process.env.ONLY_COMPLETE) {
	const file = path.join('out', 'complete-only', process.env.ONLY_COMPLETE);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, 'drawn');
}
if (name === 'zip') {
	const [apk, folder] = argv.slice(-2);
	const added = fs.readdirSync(folder, { recursive: true, withFileTypes: true })
		.filter((entry) => entry.isFile())
		.map((entry) => path.join(entry.parentPath, entry.name))
		.map((file) => [file, fs.readFileSync(file, 'latin1')]);
	if (process.env.SLIP) added.push([process.env.SLIP, 'slipped in']);
	kept(apk, { ...listed(apk), ...Object.fromEntries(added) });
}
if (name === 'unzip' && argv[0] === '-Z1') console.log(Object.keys(listed(argv[1])).join('\\n'));
// The column of the ways to pack, where « Stored » is as it is.
if (name === 'unzip' && argv[0] === '-v')
	for (const place of Object.keys(listed(argv[1])))
		console.log('       5  Stored        5   0% 2026-01-01 00:00 00000000  ' + place);
if (name === 'unzip' && argv[0] === '-p') process.stdout.write(listed(argv[1])[argv[2]], 'latin1');
if (process.env.KILL_TOOL === name) process.kill(process.pid, 'SIGKILL');
if (process.env.FAIL_TOOL === name) process.exit(3);
`;

/** A sandbox with a buildable app. */
function apkSandbox() {
	const box = sandbox();
	const { plant, at } = box;
	plant(
		'fake-libraries.cjs',
		`module.exports = {
	files: (use) => ['/libraries/' + use + '.jar', '/libraries/unused.jar'],
	runTool: async (main) => { try { await main(); } catch (error) { console.error(error.message); process.exitCode = 1; } }
};
`
	);
	plant(
		'tools.lib/platform-stages.cjs',
		`module.exports = { stageOf: (os) => ({ shown: os === 'android' ? process.env.STAGE || '' : 'other' }) };\n`
	);
	plant(`${APP}/data/release.json`, '{"name":"1.2.3","code":45}\n');
	plant(`${APP}/AndroidManifest.xml`, MANIFEST);
	plant(`${APP}/res/values/colors.xml`, '<colors/>\n');
	plant(`${APP}/src/keyboard/A.java`, '');
	plant('dictionary.package/src/android/engine/B.java', '');
	plant('dictionary.package/_generated/android/engine/C.java', '');
	plant('tap_hold.package/src/android/engine/D.java', '');
	plant('tap_hold.package/_generated/android/engine/E.java', '');
	plantSharedData(plant);
	plant(`${TOUCH}/emoji/styles.json`, JSON.stringify({ sets: [{ file: 'one.ttf' }] }));
	plant(`${APP}/tests/data/squares.ttf`, 'squares');
	plant(`${APP}/data/system-layouts.json`, JSON.stringify({ layouts: [SYSTEM_LAYOUT.id] }));
	plant(
		`${SHARED_ID}/ui/layout_analysis/_generated/analysis_data.js`,
		`const LAYOUT_ANALYSIS_DATA = ${JSON.stringify({ layouts: [SYSTEM_LAYOUT] })};\n`
	);
	plant(
		`${SHARED_ID}/layouts/data/keycodes/physical_keys.json`,
		JSON.stringify({ keys: { KeyQ: { evdev: 16 } } })
	);
	plant(
		'tools.lib/android-app.cjs',
		`module.exports = require(${JSON.stringify(require.resolve('../../lib/android-app.cjs'))});\n`
	);
	plant(
		'tools.lib/app-logo.cjs',
		"module.exports = { LOGO: require('path').join(__dirname, '../site_img/logo/logo_simple_square.svg') };\n"
	);
	plant(LOGO, LOGO_PARTS.join('\n'));
	for (const name of [...TOOLS, ...PACKERS]) plant(`bin/${name}`, fakeTool(name), 0o755);

	/** Runs the build; answers the child and the calls of the tools. */
	const build = (args = [], env = {}) => {
		fs.rmSync(at('calls.log'), { force: true });
		const child = box.node([toolSource('build-apk.cjs'), ...args], {
			PATH: at('bin'),
			TOOL_LOG: at('calls.log'),
			ANDROID_KEYSTORE: 'keys/release.jks',
			ANDROID_KEYSTORE_PASS: 'secret',
			PHONE_DATA: '',
			PHONE_LANGUAGES: '',
			PHONE_FONTS_FOLDER: '',
			ANDROID_JAR: '',
			STAGE: '',
			...env
		});
		const calls = fs.existsSync(at('calls.log'))
			? box.read('calls.log').trim().split('\n').map(JSON.parse)
			: [];
		return { ...child, calls };
	};

	return { ...box, build };
}

module.exports = { apkSandbox, TOOLS, APP, LOGO, LOGO_PARTS, segment };
