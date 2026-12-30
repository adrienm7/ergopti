// tools/test/test-android-app.cjs

/**
 * ==============================================================================
 * MODULE: Android App Pipeline Gate
 * DESCRIPTION:
 * Holds how the Android keyboard is tested and published: which changes run it,
 * what happens without its tools, its network or its key, and that a signing key
 * reaches the two steps that need it alone.
 *
 * ROOT CAUSES:
 * 1. A change to the app was a « shared application tree »: it ran the three
 *    desktop lanes and never built the app.
 * 2. EngineCheck printed its differences and ended with success, so no run of it
 *    could fail.
 * 3. JaCoCo watched the keyboard's package alone: every line of the word engine
 *    counted as untested, whatever ran it.
 * 4. A run cut by a full disk left a record JaCoCo then added to: every later report stopped
 *    on it, until someone deleted the file by hand.
 * 5. The probe of the phones finds two parts of the keyboard by their name, which nothing
 *    in the app shows: what packs the classes takes them for useless. Android does the same
 *    with the values of an enumeration: the packed keyboard stopped as it opened.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const YAML = require('yaml');
const repoPaths = require('../lib/repo-paths.cjs');
const Android = require('../lib/android-app.cjs');
const Impact = require('../ci/scope/change-impact.cjs');
const { ANDROID_JOB } = require('../ci/scope/part-plan.cjs');
const { pushAfter } = require('./lib/phone-push.cjs');
const products = require('../lib/product/products.cjs');

const TOOLS = repoPaths.abs('ergoptia.android', 'tools');
const { LOCK } = require(path.join(TOOLS, 'libraries.cjs'));
const { byClass, dropRecords, ending, fallen, measured, raised, readQueue } = require(
	path.join(TOOLS, 'run-tests.cjs')
);
const Lint = require(path.join(TOOLS, 'lint-app.cjs'));
const { APK: ANDROID_APK } = require(path.join(TOOLS, 'build-apk.cjs'));
const Bench = require(path.join(TOOLS, 'bench.cjs'));
const app = (...parts) => repoPaths.rel('ergoptia.android', ...parts);

/** A budget refuses what costs more, takes a small move of the bytes alone, and never rises. */
function checkBudgets() {
	const budgets = { slack: 10, most: { memory: 1000, questions: 3 } };
	const rows = (memory, questions) => [
		{ name: 'memory', unit: 'B', median: memory },
		{ name: 'questions', unit: '', median: questions }
	];
	assert.deepEqual(Bench.over(rows(1100, 3), budgets), []);
	assert.equal(Bench.over(rows(1101, 3), budgets).length, 1, 'more than the slack');
	assert.equal(Bench.over(rows(1000, 4), budgets).length, 1, 'one question more');
	assert.equal(Bench.over(rows(1000, 3).slice(1), budgets).length, 1, 'nothing measured it');
	assert.deepEqual(Bench.tightened(rows(1050, 2), budgets).most, { memory: 1000, questions: 2 });
}

/**
 * The budgets are held with the Java they were counted with. Each job took Java 17 and the
 * budgets came from Java 21: the same drawn word made 3.4 KiB for one and 3.0 for the other.
 */
function checkJava() {
	const said = (version) => `Picked up _JAVA_OPTIONS: -Xmx1g\nopenjdk version "${version}" 2026\n`;
	assert.equal(Bench.javaOf(said('21.0.13.1')), 21);
	assert.equal(Bench.javaOf(said('17')), 17);
	assert.throws(() => Bench.javaOf('java: not found'), /no version of Java/);
	assert.doesNotThrow(() => Bench.refuseOtherJava({ java: 21 }, 21));
	assert.throws(() => Bench.refuseOtherJava({ java: 21 }, 17), /with Java 21; this one is 17/);
	const { java } = JSON.parse(fs.readFileSync(Bench.BUDGETS, 'utf8'));
	const pinned = [
		['actions', 'build-android', 'action.yml'],
		['workflows', 'android-emulator.yml']
	].flatMap((parts) =>
		[
			...fs
				.readFileSync(path.join(repoPaths.abs('github'), ...parts), 'utf8')
				.matchAll(/java-version: '(\d+)'/g)
		].map((found) => Number(found[1]))
	);
	assert.deepEqual(pinned, [java, java], 'the jobs take the Java of the budgets');
	assert.ok(Android.unavailable('/none').includes(`openjdk-${java}-`), 'and so does a computer');
}

/** What the probe asks by its name stays in the packed app: shrink.pro names each part. */
function checkProbeNames() {
	const probe = fs.readFileSync(
		repoPaths.abs('ergoptia.android', 'tests', 'device', 'Probe.java'),
		'utf8'
	);
	const rules = fs.readFileSync(repoPaths.abs('ergoptia.android', 'data', 'shrink.pro'), 'utf8');
	const asked = [
		...probe.matchAll(/forName\("(keyboard\.\w+)"\)\s*\.getDeclared(?:Field|Method)\("(\w+)"/g)
	].map(([, owner, part]) => ({ owner, part }));
	assert.equal(asked.length, probe.split('forName("keyboard.').length - 1, 'each name is read');
	assert.ok(asked.length > 0, 'the probe asks something by its name');
	const kept = ({ owner, part }) =>
		new RegExp(`^-keep\\w* class ${owner.replace('.', '\\.')} \\{[^}]*\\b${part}\\b`, 'm').test(
			rules
		);
	assert.deepEqual(
		asked.filter((name) => !kept(name)),
		[],
		'data/shrink.pro keeps what the probe reads'
	);
	assert.match(rules, /^-keepclassmembers enum \* \{[^}]*\bvalues\(\);[^}]*\bvalueOf\(/m);
	assert.ok(
		!kept({ owner: 'keyboard.Clavier', part: 'gone' }),
		'and the check sees one that is not'
	);
}

/** The app's files run its job and no desktop lane; the data it reads runs its job too. */
function checkScope() {
	const ports = {
		domains: [],
		closure: Object.fromEntries(Impact.LANES.map((lane) => [lane, new Set()])),
		named: () => false,
		siteClosure: new Set(),
		siteRead: () => false
	};
	const source = app('src', 'keyboard', 'Board.java');
	const plan = Impact.planImpact([source], ports);
	assert.equal(plan.android, source);
	assert.deepEqual(plan.lanes, { windows: false, macos: false, linux: false });
	assert.equal(plan.site, false);
	for (const file of [
		repoPaths.rel('layouts.registry', 'ergopti', 'ergopti.keylayout'),
		repoPaths.expand('{packages}/features/hotstrings/_generated/web/catalogue/index.json')
	])
		assert.equal(Impact.planImpact([file], ports).android, file, 'Shared data reaches the app');
	for (const file of [app('README.md'), repoPaths.rel('ergoptia.macos', 'init.lua')])
		assert.equal(Impact.planImpact([file], ports).android, '', `${file} runs no Android job`);
	for (const input of Android.INPUTS)
		assert.ok(fs.existsSync(path.join(repoPaths.REPO_ROOT, input)), `${input} exists`);
}

/** The plan runs the app for its change and for an older red, and never a desktop lane. */
function checkPlan() {
	const source = app('src', 'keyboard', 'Act.java');
	const changed = pushAfter(ANDROID_JOB, 'success', [source]);
	assert.equal(changed.android, 'true');
	for (const lane of Impact.LANES) assert.equal(changed[`lane_${lane}`], 'false', lane);
	assert.equal(changed.common_site, 'false');
	assert.equal(pushAfter(ANDROID_JOB, 'success', ['TODO.md']).android, 'false');
	const carried = pushAfter(ANDROID_JOB, 'failure', ['TODO.md']);
	assert.equal(carried.android, 'true', 'An older red runs it again');
	assert.equal(carried.carried_reds, ANDROID_JOB);
}

/** Runs a part of libraries.cjs with a curl of ours, and an empty folder of libraries. */
function fetchWith(curl) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-android-app-'));
	try {
		const bin = path.join(folder, 'bin');
		fs.mkdirSync(bin);
		fs.writeFileSync(path.join(bin, 'curl'), `#!/bin/sh\n${curl}\n`, { mode: 0o755 });
		const kept = path.join(folder, 'libraries');
		const { status, stderr } = spawnSync(
			process.execPath,
			[
				'-e',
				`const l = require(${JSON.stringify(path.join(TOOLS, 'libraries.cjs'))}); l.runTool(() => l.files('api'));`
			],
			{
				encoding: 'utf8',
				env: {
					...process.env,
					ANDROID_LIBRARIES: kept,
					PATH: `${bin}${path.delimiter}${process.env.PATH}`
				}
			}
		);
		return { status, stderr, kept: fs.readdirSync(kept) };
	} finally {
		fs.rmSync(folder, { recursive: true });
	}
}

/** The network's refusals and a wrong file are two different answers, and neither is kept. */
function checkDownloads() {
	const refused = fetchWith('echo "could not resolve host" >&2; exit 6');
	assert.equal(refused.status, Android.NETWORK_EXIT);
	assert.match(refused.stderr, /^Network: https:.*could not resolve host/m);
	assert.deepEqual(refused.kept, []);
	// Maven Central refused our machines for hours; its mirror holds the same files, which the lock checks.
	const mirror = new URL(LOCK.mirrors.central).host;
	const busy = fetchWith(
		`case "$*" in *${mirror}*) echo mirror >&2;; *) echo "error: 429" >&2; exit 22;; esac; exit 6`
	);
	assert.match(busy.stderr, /429[\s\S]*mirror/, 'The mirror is asked after a refusal');
	const wrong = fetchWith('while [ "$1" != -o ]; do shift; done; echo other > "$2"');
	assert.equal(wrong.status, 1);
	assert.match(wrong.stderr, /not the locked/);
	assert.deepEqual(wrong.kept, []);
	// A server that answers and then sends nothing held a push for nine minutes.
	const bounded = fetchWith(
		'case " $* " in *" --connect-timeout "*" --speed-time "*" --max-time "*" --retry-max-time "*) echo bounded >&2;; esac; exit 28'
	);
	// Another one asked for a wait that lasted fourteen minutes.
	assert.match(bounded.stderr, /bounded/, 'A download that stands still is given up');
	const kept = new Map(LOCK.libraries.map((library) => [library.path, library.sha256]));
	const names = [...kept.keys()].map((file) => path.posix.basename(file));
	assert.equal(new Set(names).size, names.length, 'Each library has a file name of its own');
	for (const { sha256, repository, path: file } of LOCK.libraries) {
		assert.match(sha256, /^[0-9a-f]{64}$/, file);
		assert.ok(Object.hasOwn(LOCK.repositories, repository), file);
	}
}

/** A host without the tools says what to install. */
function checkHost() {
	assert.match(Android.unavailable('/nowhere'), /aapt.*apt-get install aapt /);
}

function checkAction() {
	const text = fs.readFileSync(repoPaths.abs('github', 'actions/build-android/action.yml'), 'utf8');
	assert.ok(text.includes(`node ${repoPaths.rel('tools.lib', 'android-app.cjs')} packages`));
	const { steps } = YAML.parse(text).runs;
	const keyed = steps.filter((step) => JSON.stringify(step).includes('inputs.keystore'));
	assert.deepEqual(
		keyed.map(({ name }) => name),
		['Require the signing key of a release', 'Sign the APK of the release'],
		'The key reaches no test and no package'
	);
	const upload = steps.find((step) => step.with?.name === 'assets-android');
	assert.equal(upload.if, "inputs.release == 'true'");
	const suffix = ANDROID_APK.slice(products.name('app', 'asset_stem').length);
	assert.deepEqual(upload.with.path.trim().split('\n'), [
		`\${{ runner.temp }}/android-apk/*${suffix}`,
		`\${{ runner.temp }}/android-apk/*${suffix}.sha256`,
		// The languages the app downloads: the publication attaches every file it receives.
		`\${{ runner.temp }}/android-apk/*${suffix.replace('.apk', '-words-*.gz')}`
	]);
}

/** The step of a job that runs the action. */
function call(file, job) {
	const body = YAML.parse(fs.readFileSync(repoPaths.abs('github.workflows', file), 'utf8')).jobs[
		job
	];
	const step = body.steps.find(
		({ uses }) => uses === `./${repoPaths.rel('github', 'actions/build-android')}`
	);
	assert.ok(step, `${file}: ${job} builds the app`);
	return { body, step };
}

/** A change's red is fatal; a release goes on without the app, and says it. */
function checkCallers() {
	const tests = call('ci.yml', 'android');
	assert.equal(tests.body.name, ANDROID_JOB, 'The change plan reads this job as the proof');
	assert.equal(tests.step['continue-on-error'], undefined);
	assert.deepEqual(tests.step.with, { release: 'false' });
	for (const [file, job, publisher, plan] of [
		['ci-release.yml', 'android-apk', 'release', 'publication-plan'],
		['prerelease-fast.yml', 'android', 'publish', 'plan']
	]) {
		const { step } = call(file, job);
		assert.equal(step['continue-on-error'], true, `${file}: the release goes on`);
		assert.equal(step.with.release, 'true');
		assert.equal(
			step.with.tag,
			`\${{ needs.${plan}.outputs.tag }}`,
			'The app downloads from there'
		);
		const { jobs } = YAML.parse(fs.readFileSync(repoPaths.abs('github.workflows', file), 'utf8'));
		assert.ok(jobs[publisher].needs.includes(job), `${file}: the release waits for the APK`);
	}
}

/** An app built by hand may carry its words; no release, no test and no measure takes that one. */
function checkCarriedWords() {
	const words = require(path.join(TOOLS, 'word-files.cjs'));
	const releases = 'https://example.org/{tag}/{asset}';
	const carried = { ANDROID_CARRY_WORDS: '1' };
	const released = { ANDROID_RELEASE_TAG: 'v2.0.0' };
	assert.equal(words.placeOf(releases, {}), 'none');
	assert.equal(words.placeOf(releases, released), 'https://example.org/v2.0.0/');
	assert.equal(words.placeOf(releases, carried), words.CARRIED);
	assert.throws(() => words.placeOf(releases, { ...carried, ...released }), /a release downloads/);
	assert.throws(() => words.carries({ ANDROID_CARRY_WORDS: 'yes' }), /is 1, or not set/);
	assert.ok(!words.carriedName('words-fr.gz').endsWith('.gz'), 'aapt unpacks a .gz');
	assert.throws(() => words.refuse(carried), /without it/);
	for (const tool of ['run-tests.cjs', 'bench.cjs'])
		assert.match(fs.readFileSync(path.join(TOOLS, tool), 'utf8'), /wordFiles\.refuse\(\)/, tool);
	// The emulated phones type with an app of their own, which no release takes: that workflow publishes nothing.
	const typed = path.join('workflows', 'android-emulator.yml');
	const github = repoPaths.abs('github');
	const phones = YAML.parse(fs.readFileSync(path.join(github, typed), 'utf8'));
	assert.deepEqual(phones.permissions, { contents: 'read' }, 'It cannot write a release');
	assert.deepEqual(Object.keys(phones.on), ['workflow_dispatch'], 'Only a person starts it');
	for (const file of fs.readdirSync(github, { recursive: true }))
		if (/\.ya?ml$/.test(file) && file !== typed)
			assert.doesNotMatch(
				fs.readFileSync(path.join(github, file), 'utf8'),
				/ANDROID_CARRY_WORDS/,
				file
			);
}

/** The styles of emojis the app names are those the pinned sources make, written as their tool writes them. */
function checkEmojiStyles() {
	const { SETS } = require(path.join(TOOLS, 'emoji-font-sources.mjs'));
	const file = repoPaths.abs(
		'packages',
		'features/touch-keyboard/catalog/common/emoji/styles.json'
	);
	const text = fs.readFileSync(file, 'utf8');
	const styles = JSON.parse(text);
	assert.equal(text, `${JSON.stringify(styles, null, '\t')}\n`, 'its tool compares every byte');
	// Its release stands beside those of the app: no program may take it for a version (channel_vectors.json).
	assert.doesNotMatch(styles.release, /^v?\d/);
	const release = fs.readFileSync(
		repoPaths.abs('github.workflows', 'publish-emoji-fonts.yml'),
		'utf8'
	);
	for (const told of ['--prerelease', '--latest=false', '--check', 'github.repository_owner'])
		assert.ok(release.includes(told), told);
	assert.deepEqual(Object.keys(YAML.parse(release).on), ['workflow_dispatch']);
	const named = ({ id, name, credit, license }) => ({ id, name, credit, license });
	assert.deepEqual(styles.sets.map(named), SETS.map(named), 'make-emoji-fonts.mjs was not run');
	for (const { published, fonts, archive } of SETS)
		for (const { url, hash } of [published, archive, ...(fonts ?? [])].filter(Boolean)) {
			assert.match(url, /^https:/);
			assert.match(hash, /^sha512-/);
		}
}

/** An error of the lint is refused, and so is one warning more than a rule has left. */
function checkLint() {
	const issue = (id, severity, file) =>
		`<issue\n id="${id}"\n severity="${severity}"\n message="Why">\n<location\n file="/a/${file}"/></issue>`;
	const found = Lint.findings(
		`<issues>${issue('Slow', 'Warning', 'A.java')}${issue('Slow', 'Warning', 'B.java')}${issue('Broken', 'Error', 'C.java')}</issues>`
	);
	assert.equal(found.length, 3);
	assert.deepEqual(Lint.refused(found, { Slow: 2, Broken: 9 }), ['C.java: Why [Broken]']);
	assert.deepEqual(Lint.refused(found.slice(0, 2), { Slow: 1 }), [
		'A.java: Why [Slow]',
		'B.java: Why [Slow]'
	]);
	assert.deepEqual(Lint.refused(found.slice(0, 1), {}), ['A.java: Why [Slow]']);
}

/** EngineCheck can fail: each of its findings is counted, and a count ends it in error. */
function checkEngineCheck() {
	const java = fs.readFileSync(
		repoPaths.abs('ergoptia.android', 'tests', 'unit', 'EngineCheck.java'),
		'utf8'
	);
	for (const word of ['DIFF', 'LOST', 'OUT', 'OVERLAP', 'MISSING', 'STAR', 'NOTHING'])
		assert.match(java, new RegExp(`problem\\(\\s*"${word}`), `${word} is counted`);
	assert.match(java, /if \(problems > 0\) \{[^}]*System\.exit\(1\);/);
}

checkBudgets();
checkJava();
/** The figures of the coverage: an inner class counts with its file, and R is not ours. */
function checkCoverage() {
	const csv = [
		'GROUP,PACKAGE,CLASS,BRANCH_MISSED,BRANCH_COVERED,LINE_MISSED,LINE_COVERED',
		'g,keyboard,Page,1,3,0,10',
		'g,keyboard,Page.Row,1,0,5,5',
		'g,ergopti.dictionary,Rules,0,0,0,20',
		'g,keyboard,R.color,0,0,9,0',
		''
	].join('\n');
	assert.deepEqual(measured(csv), { lines: 87.5, branches: 60 });
	assert.deepEqual(byClass(csv), [
		{
			name: 'Page',
			lines: { covered: 15, all: 20, share: 75 },
			branches: { covered: 3, all: 5, share: 60 }
		},
		{
			name: 'Rules',
			lines: { covered: 20, all: 20, share: 100 },
			branches: { covered: 0, all: 0, share: 100 }
		}
	]);
	checkFloor(csv);
	const runner = fs.readFileSync(path.join(TOOLS, 'run-tests.cjs'), 'utf8');
	const watched = /OURS =\s*'([^']+)'/.exec(runner)[1].split(':');
	const engines = ['dictionary.package', 'tap_hold.package', 'shortcuts', 'workflows'].map((id) =>
		repoPaths.abs(id, 'src', 'android', 'engine')
	);
	for (const folder of [repoPaths.abs('ergoptia.android', 'src', 'keyboard'), ...engines])
		for (const file of fs.readdirSync(folder)) {
			const [, name] = /^package ([\w.]+);/m.exec(fs.readFileSync(path.join(folder, file), 'utf8'));
			assert.ok(watched.includes(`${name}.*`), `${file}: JaCoCo watches ${name}`);
		}
}

/** The floor of the coverage: it holds each class, and only rises. */
function checkFloor(csv) {
	const floor = { lines: 80, branches: 60, classes: { Page: { lines: 85, branches: 60 } } };
	assert.deepEqual(fallen(csv, floor), [], 'Two lines of a small class are no fall');
	floor.classes.Page.lines = 86;
	assert.deepEqual(fallen(csv, floor), ['Page lines: 75 %, at least 86 % before']);
	assert.deepEqual(fallen(csv, { ...floor, classes: {}, branches: 61 }), [
		'branches: 60 %, at least 61 % before'
	]);
	floor.classes.Gone = { lines: 1, branches: 1 };
	assert.deepEqual(raised(csv, floor), {
		lines: 87.5,
		branches: 60,
		classes: { Page: { lines: 86, branches: 60 }, Rules: { lines: 100, branches: 100 } }
	});
}

/** A suite that was lost, is empty, leaves a test out or fails is a red, whatever its worker said. */
function checkQueue() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-android-queue-'));
	try {
		const left = {
			Good: '3 0 0 1500',
			Lost: '',
			Empty: '0 0 0 5',
			Skips: '3 0 1 5',
			Red: '3 2 0 5'
		};
		for (const [name, text] of Object.entries(left))
			fs.writeFileSync(path.join(folder, name), text);
		const { lines, problems } = readQueue(folder, [...Object.keys(left), 'Never']);
		assert.equal(lines[0], 'Good: 3 tests in 1.5 s');
		assert.deepEqual(problems, [
			'Lost did not finish',
			'Empty has no test',
			'Skips leaves 1 out',
			'Red: 2 of 3 failed',
			'Never did not finish'
		]);
		assert.equal(ending('Worker 1', 0, null), '');
		assert.equal(ending('Worker 1', 1, null), 'Worker 1 failed (1)');
		assert.match(ending('Worker 3', null, 'SIGKILL'), /^Worker 3 was killed .* no memory left/);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

/** A run reads its own records alone, and deletes nothing else. */
function checkRecords() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-android-records-'));
	try {
		const kept = ['coverage.csv', 'coverage-notes.exec', 'raw.apk'];
		const records = ['coverage-engine.exec', 'coverage-suites-1.exec', 'coverage-suites-12.exec'];
		for (const name of [...kept, ...records]) fs.writeFileSync(path.join(folder, name), 'cut');
		dropRecords(folder);
		assert.deepEqual(fs.readdirSync(folder).sort(), kept.sort());
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
	const runner = fs.readFileSync(path.join(TOOLS, 'run-tests.cjs'), 'utf8');
	const body = runner.slice(runner.indexOf('async function runSuites('));
	const dropped = body.indexOf('dropRecords(OUT)');
	assert.ok(dropped > 0 && dropped < body.indexOf('beside('), 'dropped before a suite writes one');
}

checkCoverage();
checkRecords();
checkQueue();
checkProbeNames();
checkScope();
checkPlan();
checkDownloads();
checkHost();
checkAction();
checkCallers();
checkCarriedWords();
checkEmojiStyles();
checkLint();
checkEngineCheck();
console.log(`Android app: ${Android.INPUTS.length} inputs, ${LOCK.libraries.length} libraries OK`);
