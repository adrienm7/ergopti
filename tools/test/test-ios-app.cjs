// tools/test/test-ios-app.cjs

/**
 * ==============================================================================
 * MODULE: iOS Keyboard Pipeline Gate
 * DESCRIPTION:
 * Holds when the iOS keyboard is tested: for its own files, for the shared data it
 * reads, and again after a red, but for no change of the Android app itself.
 *
 * ROOT CAUSES:
 * 1. The keyboard was tested on its own branch alone: a change of the shared words or
 *    of the shared settings could break it on dev and no run would have said so.
 * 2. A setting added to the shared pages stopped the iOS build on dev, and the push had
 *    said nothing: a host without Swift skipped the whole build. The settings need none.
 * 3. The Swift engine and the Java one are held together by the replay of the words,
 *    which skips Swift where no toolchain is: only the job of this gate always has one.
 * 4. Android gave some layouts a last part (« ansi »), and the iOS build, which reads what
 *    Android writes, stopped: only the job with Swift had said so.
 * 5. An app Xcode did not sign says nothing of the folder it shares: the tools that sign it
 *    for a free account would ask for none, and the settings would never reach the keyboard.
 * 6. The opening, the keys and the memory were only in the log of a debug build, many times slower
 *    than the one people receive: nobody had a figure to compare.
 * 7. « Our keyboard did not appear » was all a run said of an opening that was lost, whether iOS had not
 *    asked for ours or had not waited for it. The log says it (ios-openings.cjs).
 * 8. One Intel Mac took three hours for all the UI tests: they are cut in parts, which must hold each one.
 * 9. A page used a name it had lost: Linux compiles no file with a screen, and no Mac was asked before dev.
 * 10. The keyboard asked for the globe key before the application was there to answer: iOS ended it, once in 41
 *    openings, which most runs on a simulator do not see.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const sharp = require('sharp');
const YAML = require('yaml');
const repoPaths = require('../lib/repo-paths.cjs');
const Ios = require('../lib/ios-app.cjs');
const { figuresOf, tableOf } = require('../lib/ios-figures.cjs');
const { CHOOSES, backupFaults } = require('../lib/ios-backups.cjs');
const { LANES } = require('../ci/scope/change-impact.cjs');
const { IOS_JOB } = require('../ci/scope/part-plan.cjs');
const { pushAfter } = require('./lib/phone-push.cjs');
const { list, pack, program } = require('./lib/ipa-fixture.cjs');
const {
	checkBuild,
	checkBusiest,
	checkEarly,
	checkHidden,
	checkLines,
	checkMemory,
	checkNames,
	checkOpenings,
	checkParts,
	checkQuiet,
	checkTouchTimes,
	checkTurned,
	checkXcode
} = require('./lib/ios-simulator-checks.cjs');

const app = (...parts) => repoPaths.rel('ergoptia.ios', ...parts);
const read = (...parts) => fs.readFileSync(repoPaths.abs('ergoptia.ios', ...parts), 'utf8');
const dictionary = (...parts) => repoPaths.rel('dictionary.package', ...parts);

/** What the keyboard reads runs its tests, the Android app's own files do not. */
function checkScope() {
	for (const file of [
		app('src', 'core', 'Board.swift'),
		app('data', 'settings.toml'),
		dictionary('src', 'ios', 'engine', 'WordEngine.swift'),
		dictionary('src', 'android', 'engine', 'WordEngine.java'),
		dictionary('catalog', 'languages', 'context.toml'),
		repoPaths.expand('{packages}/features/touch-keyboard/catalog/common/settings/pages.json'),
		repoPaths.rel('ergoptia.android', 'tools', 'make-assets.mjs')
	]) {
		assert.ok(fs.existsSync(path.join(repoPaths.REPO_ROOT, file)), `${file} exists`);
		assert.ok(Ios.reaches(file), `${file} runs the iOS tests`);
	}
	for (const file of [
		app('README.md'),
		repoPaths.rel('ergoptia.android', 'src', 'keyboard', 'Board.java'),
		repoPaths.rel('ergoptia.macos', 'init.lua')
	])
		assert.ok(!Ios.reaches(file), `${file} runs no iOS test`);
	for (const input of Ios.INPUTS)
		assert.ok(fs.existsSync(path.join(repoPaths.REPO_ROOT, input)), `${input} exists`);
}

/** A push runs them for its change and for an older red, and never a desktop lane. */
function checkPlan() {
	const changed = pushAfter(IOS_JOB, 'success', [app('src', 'core', 'Board.swift')]);
	assert.equal(changed.ios, 'true');
	assert.equal(changed.android, 'false');
	for (const lane of LANES) assert.equal(changed[`lane_${lane}`], 'false', lane);
	assert.equal(changed.common_site, 'false');
	assert.equal(pushAfter(IOS_JOB, 'success', ['TODO.md']).ios, 'false');
	const carried = pushAfter(IOS_JOB, 'failure', ['TODO.md']);
	assert.equal(carried.ios, 'true', 'An older red runs it again');
	assert.equal(carried.carried_reds, IOS_JOB);
}

/** The job runs the tests, may fail the run, and compares both engines where Swift is. */
function checkJob() {
	const read = (file) =>
		YAML.parse(fs.readFileSync(repoPaths.abs('github.workflows', file), 'utf8')).jobs;
	const job = read('ci.yml').ios;
	assert.equal(job.name, IOS_JOB, 'The change plan reads this job as the proof');
	assert.equal(job['continue-on-error'], undefined);
	const commands = job.steps.map(({ run }) => run).filter(Boolean);
	for (const command of ['npm run test:ios', 'npm run test:word-context'])
		assert.ok(commands.includes(command), `the job runs « ${command} »`);
	assert.ok(job.steps.every((step) => step['continue-on-error'] === undefined));
}

/** Each shared setting is used by the keyboard or left out with its reason, on any host. */
function checkSettings() {
	const tool = repoPaths.abs('ergoptia.ios', 'tools', 'make-resources.mjs');
	const said = execFileSync(process.execPath, [tool, 'settings'], { encoding: 'utf8' });
	assert.match(said, /^[1-9]\d* settings, checked\.$/m);
}

/** The iOS build reads each layout the Android build writes, and refuses what it does not know. */
async function checkLayouts() {
	const pack = repoPaths.abs('ergoptia.android', 'tools', 'layout-pack.mjs');
	const { DEAD, readLayout, writeLayout } = await import(pathToFileURL(pack));
	const layout = {
		name: 'One',
		language: 'fr',
		rows: { KeyQ: ['q', null, `${DEAD}circ`, null], KeyW: ['', null, null, null] },
		dead: { circ: { a: 'â', [`${DEAD}circ`]: '^' } }
	};
	const bare = { name: 'Two', language: '', rows: {}, dead: {} };
	for (const written of [layout, bare, { ...layout, ansi: true }, { ...bare, ansi: true }])
		assert.deepEqual(readLayout(writeLayout(written)), written);
	const [part] = writeLayout(bare).slice(-1);
	for (const text of [
		'Two',
		`${writeLayout(bare)}${part}other`,
		`${writeLayout({ ...bare, ansi: true })}${part}`
	])
		assert.throws(() => readLayout(text), /^Error: Two: these are not the parts of a layout$/);
}

/** A host without Swift says so, and where to find it. */
function checkHost() {
	assert.match(Ios.unavailable(''), /swift not installed/);
}

/** The package made for anyone to sign is built by hand, and alone. */
function checkPackageJob() {
	const { jobs, on } = YAML.parse(
		fs.readFileSync(repoPaths.abs('github.workflows', 'ios-keyboard.yml'), 'utf8')
	);
	assert.deepEqual(on.workflow_dispatch.inputs.what.options, [
		'simulator',
		'build',
		'figures',
		'ipa'
	]);
	assert.equal(jobs.ipa.if, "inputs.what == 'ipa'");
	assert.ok(jobs.simulator.if.startsWith("inputs.what == 'simulator' ||"));
	const { machine } = on.workflow_dispatch.inputs;
	assert.deepEqual([machine.default, machine.options], ['apple', ['apple', 'intel']]);
	assert.equal(
		jobs.simulator['runs-on'],
		"${{ inputs.machine == 'intel' && 'macos-26-intel' || 'macos-26' }}"
	);
	assert.ok(jobs.ipa.steps.some(({ run }) => run === 'npm run build:ios-ipa'));
	const kept = jobs.ipa.steps.filter(({ uses }) => uses?.startsWith('actions/upload-artifact@'));
	const [right, refused] = kept.map((step) => ({ name: step.with.name, if: step.if }));
	assert.deepEqual(right, { name: 'ios-ipa', if: undefined });
	assert.deepEqual(refused, { name: 'ios-ipa-REFUSED', if: 'failure()' });
}

/** Each run of the workflow gives the app a number of its own, which the check then asks for. */
function checkBuildNumber() {
	const names = pathToFileURL(repoPaths.abs('ergoptia.ios', 'tools', 'app-names.mjs')).href;
	const code = `import { APP_BUILD } from ${JSON.stringify(names)}; process.stdout.write(APP_BUILD);`;
	const build = (run) =>
		execFileSync(process.execPath, ['--input-type=module', '-e', code], {
			cwd: repoPaths.REPO_ROOT,
			encoding: 'utf8',
			env: { ...process.env, GITHUB_RUN_NUMBER: run }
		});
	const alone = build('');
	assert.match(alone, /^[1-9]\d*$/);
	assert.equal(build('54'), `${alone}.54`);
	const project = read('project.yml');
	const { settings } = YAML.parse(project.replaceAll('${APP_BUILD}', '1.50'));
	assert.equal(settings.base.CURRENT_PROJECT_VERSION, '1.50', 'A text, or the last zero goes');
}

const IPA_APP = 'Payload/App.app';
const IPA_KEYBOARD = `${IPA_APP}/PlugIns/Keyboard.appex`;
const WORDS = `${IPA_KEYBOARD}/carried/words/fr.words`;
/** What Apple's strip adds to a program that kept no local symbol. */
const STRIPPED = { name: 'radr://5614542', type: 0x3c };
const KEYBOARD_POINT = 'com.apple.keyboard-service';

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
		[extension(KEYBOARD_ID, 'other'), /not a keyboard$/],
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
	const names = await tool('app-names.mjs');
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

/** The icon is the logo, at the size Xcode asks for, and nothing shows through it. */
async function checkIcon() {
	const tool = repoPaths.abs('ergoptia.ios', 'tools', 'make-icon.mjs');
	const { ICON_SIZE, writeIcon } = await import(pathToFileURL(tool));
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ios-icon-'));
	try {
		const picture = await writeIcon(path.join(folder, 'App.xcassets'));
		const { data, info } = await sharp(picture).raw().toBuffer({ resolveWithObject: true });
		assert.deepEqual([info.width, info.height, info.channels], [ICON_SIZE, ICON_SIZE, 3]);
		const [listed] = JSON.parse(
			fs.readFileSync(path.join(path.dirname(picture), 'Contents.json'), 'utf8')
		).images;
		assert.equal(listed.filename, path.basename(picture));
		// The yellow and the green of the logo reach the corners: iOS cuts them itself.
		const pixel = (at) => data.subarray(at * 3, at * 3 + 3).toString('hex');
		assert.deepEqual([pixel(0), pixel(ICON_SIZE - 1)], ['f4c025', '14b830']);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

/** What a keyboard says of one opening, its memory first, as iOS stamps each line of its log. */
const opened = (which, ground, milliseconds, [rest, most]) =>
	[
		'memory at start: 9000 KB, at most 9000 KB',
		`memory shown: 12000 KB, at most ${most} KB`,
		`opening ${which} over ${ground}: ${milliseconds} ms`,
		`memory two seconds later: ${rest} KB, at most 12000 KB`
	].map((line) => `2026-12-30 12:00:00.000 Df Keyboard[1:2] [app.keyboard:keyboard] ${line}`);
const typed = (key, drawing) => [
	`pace of key: ${key} ms, at most 9.5 ms, 5 times`,
	`pace of drawing: ${drawing} ms, at most 4.0 ms, 12 times`
];

/** The figures of a run are read from the log of the keyboard, each with what was behind the keys. */
function checkFigures() {
	const alone = [
		...['a line of iOS', ...opened('first', 'color', 400, [20480, 30720])],
		...opened('again', 'color', 90, [20480, 20480]),
		...opened('again', 'color', 70, [20480, 20480]),
		...opened('again', 'color', 80, [21504, 20480]),
		...opened('first', 'picture', 600, [40960, 51200]),
		...opened('again', 'picture', 120, [40960, 40960])
	];
	// The UI tests load the accessibility of iOS in the keyboard: neither its openings nor its memory count.
	const tested = [
		...[...opened('first', 'color', 900, [71680, 81920]), ...typed('2.0', '1.0')],
		...[
			...opened('again', 'color', 900, [71680, 81920]),
			...typed('3.0', '1.5'),
			...typed('8.0', '1.2')
		],
		...[...opened('again', 'picture', 900, [71680, 81920]), ...typed('2.5', '3.0')]
	];
	const { mac, grounds } = figuresOf(alone.join('\n'), tested.join('\n'), 'Intel');
	assert.equal(mac, 'Intel');
	assert.deepEqual(grounds.color, {
		first: { median: 400, slowest: 400, times: 1 },
		again: { median: 80, slowest: 90, times: 3 },
		key: { median: 3, slowest: 9.5, times: 15 },
		drawing: { median: 1.2, slowest: 4, times: 36 },
		memory: { rest: 20, last: 21, most: 30 }
	});
	// What a keyboard says before it is drawn goes with its own opening, not with the one before.
	assert.deepEqual(grounds.picture.memory, { rest: 40, last: 40, most: 50 });
	assert.match(tableOf({ mac, grounds }), /^## iOS keyboard, .*, Intel Mac$/m);
	assert.match(
		tableOf({ mac, grounds }),
		/^\| Later openings \| 80 ms, at most 90 ms \(3\) \| 120 ms, /m
	);
	for (const [word, missing] of [
		['opening first over picture', /over a picture for: first$/],
		['pace of drawing', /over a color for: drawing$/],
		['two seconds later', /over a color for: rest$/]
	]) {
		const without = [alone, tested].map((log) =>
			log.filter((line) => !line.includes(word)).join('\n')
		);
		assert.throws(() => figuresOf(...without, mac), missing, word);
	}
	// A test that could not type takes its own figures away, not those of the openings before it.
	const untyped = figuresOf(alone.join('\n'), null, mac);
	assert.equal(untyped.grounds.color.key, null);
	assert.deepEqual(untyped.grounds.color.again, grounds.color.again);
	assert.match(tableOf(untyped), /^\| Drawing \| not measured \| not measured \|$/m);
	assert.throws(() => figuresOf('', null, mac), /no figure over a color for: first, /);
	assert.throws(() => figuresOf('', '', mac), /no figure over a color/);
	assert.throws(() => figuresOf('opening first over sand: 3 ms', '', mac), /unknown ground: sand/);
	assert.throws(() => figuresOf('', ''), /name no Mac/, 'two kinds of Mac do not compare');
}

/** What the keyboard asks of the application, which iOS answers only once the keyboard is in its window. */
const ASKED = ['textDocumentProxy', 'needsInputModeSwitchKey', 'hasFullAccess'];

/** The lines that ask the application without having looked whether it is there. */
function unguardedLines(files) {
	const asks = new RegExp(`\\b(?:${ASKED.join('|')})\\b`);
	return Object.entries(files).flatMap(([name, text]) =>
		text
			.split('\n')
			.filter(
				(line) => asks.test(line.replace(/\/\/.*/, '')) && !/\bisConnected (?:\?|&&) /.test(line)
			)
			.map((line) => `${name}: ${line.trim()}`)
	);
}

/** Nothing is asked of the application before it is connected, wherever the call comes from. */
function checkConnection() {
	const folder = repoPaths.abs('ergoptia.ios', 'src', 'keyboard');
	const files = Object.fromEntries(
		fs.readdirSync(folder).map((name) => [name, read('src', 'keyboard', name)])
	);
	assert.deepEqual(unguardedLines(files), [], 'read proxy, isAllowed or needsGlobe instead');
	const controller = files['KeyboardViewController.swift'];
	for (const name of ASKED)
		assert.equal(controller.split(name).length, 2, `${name} has one reader`);
	// Connected at one place, which waits for the window or for the end of the appearance.
	assert.equal(controller.split('(isCalled, isConnected) = (false, true)').length, 2);
	assert.doesNotMatch(controller, /isConnected = true/);
	const starts = controller.split('\n').filter((line) => /\bbegin\(\)/.test(line));
	assert.deepEqual(
		starts.map((line) => line.trim()),
		[
			'private func begin() {',
			'if isCalled { begin() }',
			'if isCalled, view.window != nil { begin() } else { followGlobe() }'
		]
	);
	const planted = {
		'A.swift': '\t\tmodel.setNeedsGlobe(needsInputModeSwitchKey)\n// textDocumentProxy, said only',
		'B.swift': 'private var isAllowed: Bool { isConnected && hasFullAccess }'
	};
	assert.deepEqual(unguardedLines(planted), [
		'A.swift: model.setNeedsGlobe(needsInputModeSwitchKey)'
	]);
}

/** iOS backs up what was asked of each folder, or the run on the simulators fails. */
function checkBackups() {
	const said = (folder, is, asked = is) =>
		`Keyboard: [app:keyboard] backup.${folder}.${is}.${asked}`;
	const whole = [
		...[said('own', true), said('group', true), said('apart', false), 'a line of iOS'],
		...[said('own', false), said('group', false), said('apart', false)]
	];
	const faults = (...lines) => backupFaults(lines.join('\n'));
	assert.deepEqual(faults(...whole), []);
	assert.equal(faults('').length, 5, 'a silent log proves nothing');
	assert.deepEqual(faults(...whole.slice(0, 5), whole[6]), ['group: never asked false']);
	assert.deepEqual(faults(...whole, said('apart', true, false)), [
		'apart: taken is true, asked false'
	]);
	// A part of the tests that makes no choice proves none, and still refuses a wrong answer.
	assert.deepEqual(backupFaults('', ['testOther']), []);
	assert.deepEqual(backupFaults(said('own', false, true), ['testOther']), [
		'own: taken is false, asked true'
	]);
	assert.ok(read('tests', 'ui', 'KeyboardUITests.swift').includes(`func ${CHOOSES}()`), CHOOSES);
	assert.match(
		read('src', 'shared', 'Store.swift'),
		/#if DEBUG\n[^#]*"backup\.\\\(folder\.rawValue, privacy: \.public\)\.\\\(taken, [^)]*\)\.\\\(asked, /
	);
	assert.match(
		read('src', 'core', 'SystemBackup.swift'),
		/case own\n[^}]*case group\n[^}]*case apart\n/
	);
}

/** The keyboard says what those figures read, and the package people receive says nothing. */
function checkMeasured() {
	const [opening, pace, memory] = [
		['src', 'keyboard', 'Opening.swift'],
		['src', 'shared', 'Pace.swift'],
		['src', 'keyboard', 'Memory.swift']
	].map((parts) => read(...parts));
	assert.match(opening, /"opening \\\(which, privacy: \.public\) over \\\(ground, .*\)\) ms"/);
	assert.match(pace, /"pace of .* ms, at most .* ms, .* times"/);
	assert.match(memory, /"memory .* KB, at most .* KB"/);
	assert.match(
		read('src', 'keyboard', 'KeyboardViewController.swift'),
		/log\("two seconds later"\)/
	);
	for (const swift of [opening, pace, memory]) {
		const free = swift.replace(/^\t*#if DEBUG \|\| MEASURED\n[^]*?^\t*#endif$/gm, '');
		assert.doesNotMatch(free, /Store\.log/, 'only a build made for it writes in the log');
	}
	assert.match(read('tools', 'run-simulator.mjs'), /CONDITIONS=\$\(inherited\) MEASURED/);
	// What the typing leaves is kept before its fault is thrown: it is all that says why no keyboard came.
	const typing = read('tools', 'run-simulator.mjs').split("'figures-typing',")[1];
	const thrown = typing.indexOf('throw fault');
	for (const kept of [
		"keyboardLog('figures-typed'",
		'pictures(',
		"diagnose('figures'",
		'figures.json'
	]) {
		const at = typing.indexOf(kept);
		assert.ok(at >= 0 && at < thrown, `${kept} is kept when the typing fails`);
	}
	const diagnosed = /^function diagnose\([^]*?^}$/m.exec(read('tools', 'run-simulator.mjs'))[0];
	for (const kept of ['crashes(name)', '`${name}-keyboard`', '`${name}-lost-${i + 1}.log`'])
		assert.ok(diagnosed.includes(kept), `${kept} is kept of a keyboard that did not come`);
	for (const given of [['project.yml'], ['tools', 'make-ipa.mjs'], ['tools', 'make-project.mjs']])
		assert.doesNotMatch(read(...given), /MEASURED/, given.join('/'));
}

checkFigures();
checkBackups();
checkConnection();
checkMeasured();
checkLines();
checkOpenings();
checkHidden();
checkTurned();
checkMemory();
checkXcode();
checkBusiest();
checkEarly();
checkQuiet();
checkTouchTimes();
checkParts();
checkBuild();
checkNames();
checkScope();
checkPlan();
checkJob();
checkPackageJob();
checkBuildNumber();
checkSettings();
checkHost();
checkLayouts()
	.then(checkPackage)
	.then(checkIcon)
	.then(() => console.log(`iOS keyboard: ${Ios.INPUTS.length} inputs of its own OK`));
