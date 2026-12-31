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
const { CHOOSES, backupFaults } = require('../lib/ios-backups.cjs');
const { LANES } = require('../ci/scope/change-impact.cjs');
const { IOS_JOB } = require('../ci/scope/part-plan.cjs');
const { pushAfter } = require('./lib/phone-push.cjs');
const { PACKAGE_RULES } = require('./lib/ci-release-jobs.cjs');
const { checkFigures, checkMeasured } = require('./lib/ios-figure-checks.cjs');
const { list, pack, program } = require('./lib/ipa-fixture.cjs');
const {
	checkBuild,
	checkBusiest,
	checkEarly,
	checkHidden,
	checkLines,
	checkMemory,
	checkOpenings,
	checkParts,
	checkQuiet,
	checkTouchTimes,
	checkTurned,
	checkXcode
} = require('./lib/ios-simulator-checks.cjs');
const { checkNames } = require('./lib/ios-screen-checks.cjs');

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
	const trial = jobs.simulator.steps.find(({ run }) => run?.startsWith('npm run build:ios'));
	assert.equal(trial.run, 'npm run build:ios -- --test-key');
	assert.equal(trial.env, undefined, 'the application everybody gets: its tests type words');
	assert.deepEqual(callOf(jobs.ipa).with, { required: 'false' });
	const { machine } = on.workflow_dispatch.inputs;
	assert.deepEqual([machine.default, machine.options], ['apple', ['apple', 'intel']]);
	assert.equal(
		jobs.simulator['runs-on'],
		"${{ inputs.machine == 'intel' && 'macos-26-intel' || 'macos-26' }}"
	);
}

/** The step of a job that builds the packages. */
function callOf(job) {
	const uses = `./${repoPaths.rel('github', 'actions/build-ios')}`;
	const [step, ...more] = job.steps.filter((one) => one.uses === uses);
	assert.ok(step && more.length === 0, 'one step builds the packages');
	return step;
}

/** One action builds, checks and keeps both packages, and no light one goes out without the complete one. */
function checkPackageAction() {
	const text = fs.readFileSync(repoPaths.abs('github', 'actions/build-ios/action.yml'), 'utf8');
	assert.doesNotMatch(text, /secrets\.|keystore|certificate_|P12/i, 'no account signs them');
	const { steps } = YAML.parse(text).runs;
	const at = (test) => {
		const found = steps.findIndex(test);
		assert.notEqual(found, -1);
		return found;
	};
	const kept = (artifact, ending) => {
		const place = at((step) => step.with?.name === artifact);
		assert.equal(steps[place].if, undefined);
		assert.equal(steps[place].with['if-no-files-found'], 'error');
		assert.deepEqual(
			steps[place].with.path.trim().split('\n'),
			['', '.sha256'].map((more) => `\${{ runner.temp }}/ios-ipa/*${ending}${more}`)
		);
		return place;
	};
	const places = [
		at(({ run }) => /^npm run build:ios-ipa$/m.test(run)),
		kept('assets-ios', '-ios.ipa'),
		at(({ run }) => /^npm run build:ios-ipa -- light$/m.test(run)),
		kept('assets-ios-light', '-ios-light.ipa')
	];
	assert.deepEqual(
		places,
		[...places].sort((a, b) => a - b),
		'the complete one comes first'
	);
	assert.ok(
		steps.every((step) => step['continue-on-error'] === undefined),
		'a failure is seen'
	);
	const refused = steps.find(({ with: given }) => given?.path?.includes('REFUSED-'));
	assert.equal(refused.if, 'failure()');
	assert.doesNotMatch(refused.with.name, /^assets-/, 'the publication would attach it');
}

/** A red package stops a stable release; a prerelease goes on without it. */
function checkReleases() {
	for (const [file, job, publisher, { goesOn, required }] of [
		['ci-release.yml', 'ios-packages', 'release', PACKAGE_RULES],
		// Never a stable release (test-prerelease-fast-workflow.cjs).
		['prerelease-fast.yml', 'ios', 'publish', { goesOn: true, required: 'false' }]
	]) {
		const { jobs } = YAML.parse(fs.readFileSync(repoPaths.abs('github.workflows', file), 'utf8'));
		const step = callOf(jobs[job]);
		assert.equal(jobs[job]['continue-on-error'], undefined, `${file}: a red job stops Publish`);
		assert.equal(step['continue-on-error'], goesOn, `${file}: only a prerelease goes on`);
		const { tag, prerelease, ...told } = step.with;
		assert.deepEqual(told, { required });
		assert.match(tag, /outputs\.tag/, `${file}: its applications read the files of their release`);
		assert.match(prerelease, /^true$|outputs\.prerelease/, file);
		assert.equal(jobs[job]['runs-on'], 'macos-26');
		assert.ok(jobs[publisher].needs.includes(job), `${file}: the release waits for them`);
	}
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
/** A file of the data of every application, and one of the languages of a complete one. */
const DATA = 'carried/words/charset.txt';
const WORDS = 'language-files/words.fr.1.0123456789abcdef.gz.1/words';
/** What nobody may slip in: a model is always a download of its own. */
const MODELS = ['language-files/model.gguf', 'carried/model.task', 'model.mlmodelc/weights'];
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
		[`${IPA_KEYBOARD}/${DATA}`]: { data: Buffer.from('abc') }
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
		[{ [`${IPA_KEYBOARD}/${DATA}`]: null }, /charset\.txt: missing$/],
		[{ [`${IPA_KEYBOARD}/${DATA}`]: { data: Buffer.from('old') } }, /altered$/],
		...MODELS.map((name) => [{ [`${IPA_KEYBOARD}/${name}`]: { data } }, /has no place here$/]),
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
		const out = path.join(folder, 'out');
		const write = (name, text) => {
			fs.mkdirSync(path.dirname(path.join(out, name)), { recursive: true });
			fs.writeFileSync(path.join(out, name), text);
		};
		write(DATA, 'abc');
		fs.mkdirSync(path.join(out, path.dirname(path.dirname(WORDS))));
		const right = rightPackage(names, ICON);
		const faults = (change, most) => {
			const files = Object.entries({ ...right.files, ...change }).filter(([, file]) => file);
			const file = path.join(folder, 'App.ipa');
			fs.writeFileSync(file, pack(new Map(files)));
			return faultsOf(file, out, most);
		};
		assert.deepEqual(await faults({}), []);
		for (const [change, fault] of brokenPackages(names, right)) {
			const said = await faults(change);
			const isSaid = said.some((line) => fault.test(line));
			assert.ok(isSaid, `${Object.keys(change)}: ${fault}, not « ${said.join(', ')} »`);
		}
		const complete = (text) => ({ [`${IPA_KEYBOARD}/${WORDS}`]: { data: Buffer.from(text) } });
		assert.match(String(await faults(complete('mots'))), /has no place here$/, 'a light one');
		write(WORDS, 'mots');
		assert.deepEqual(await faults(complete('mots')), [], 'a complete one');
		assert.match(String(await faults({})), /: missing$/);
		assert.match(String(await faults(complete('maux'))), /altered$/);
		const most = { carried: 1000, 'language-files': 1000 };
		assert.deepEqual(await faults(complete('mots'), most), []);
		for (const heavy of Object.keys(most))
			assert.match(
				String(await faults(complete('mots'), { ...most, [heavy]: 1 })),
				new RegExp(`${heavy}: \\d+ bytes once packed, more than 1$`)
			);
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

/** iOS backs up what was asked of each folder, or the run on the simulators fails. */
function checkBackups() {
	const said = (folder, is, asked = is) =>
		`Keyboard: [app:keyboard] backup.${folder}.${is}.${asked}`;
	const whole = [
		...[
			said('own', true),
			said('group', true),
			said('apart', false),
			said('again', false),
			'a line'
		],
		...[said('own', false), said('group', false), said('apart', false), said('again', false)]
	];
	const faults = (...lines) => backupFaults(lines.join('\n'));
	assert.deepEqual(faults(...whole), []);
	assert.equal(faults('').length, 6, 'a silent log proves nothing');
	assert.deepEqual(faults(...whole.filter((line) => line !== said('group', false))), [
		'group: never asked false'
	]);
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
}

checkFigures();
checkBackups();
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
checkPackageAction();
checkReleases();
checkBuildNumber();
checkSettings();
checkHost();
checkLayouts()
	.then(checkPackage)
	.then(checkIcon)
	.then(() => console.log(`iOS keyboard: ${Ios.INPUTS.length} inputs of its own OK`));
