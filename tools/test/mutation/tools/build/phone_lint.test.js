// tools/test/mutation/tools/build/phone_lint.test.js

/**
 * ==============================================================================
 * MODULE: Android Lint Tests
 * DESCRIPTION:
 * Runs lint-app.cjs ({ergoptia.android}/tools) with a scripted lint: what it is given
 * to read, which findings stop the build, and which warnings may stay.
 *
 * ROOT CAUSE ENCODED:
 * The lint finds what crashes on an Android nobody of the project owns. One that reads
 * another folder, or compiles against another Android, finds nothing and passes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { fakeProcess, load } from '../lib/load-source.js';
import { sandbox, toolOf } from './lib/phone-tools.js';

const ANDROID = 'ergoptia.android';
const LEFT = `${ANDROID}/tests/lint.json`;
const issue = (id, severity, file = 'a/Key.java') =>
	`<issue\n id="${id}"\n severity="${severity}"\n message="Why ${id}"><location file="${file}"/></issue>`;

/** The tool, whose lint writes this report. */
function tool(t, { issues = [issue('Old', 'Warning')], left = { Old: 1 }, main = false } = {}) {
	const box = sandbox(t);
	box.plant(`${ANDROID}/src/keyboard/Key.java`);
	box.plant(`${ANDROID}/src/keyboard/Board.java`);
	box.plant('out/gen/keyboard/R.java');
	box.plant(LEFT, { why: 'x', warnings: left });
	box.plant('out/lint.xml', `<issues>${issue('Former', 'Error')}</issues>`);
	const calls = [];
	const run = (program, args) => {
		calls.push([program, ...args]);
		if (issues) fs.writeFileSync(args.at(-1), `<issues>${issues.join('')}</issues>`);
	};
	const loaded = load(toolOf('android', 'lint-app.cjs'), {
		main,
		process: fakeProcess({ argv: ['node', 'lint-app.cjs'] }),
		fakes: {
			...{ fs, '#paths': box.paths },
			'./libraries.cjs': {
				files: (use) => [`/lib/${use}-1.jar`, `/lib/${use}-2.jar`],
				runTool: (start) => start()
			},
			'./build-apk.cjs': { UBUNTU_SDK: '/sdk' },
			'./run-tool.cjs': { OUT: box.at('out'), run }
		}
	});
	return { ...loaded, box, calls };
}

test('the lint reads this build, against the Android the manifest aims at', (t) => {
	const { exports, box, calls } = tool(t);
	assert.deepEqual(calls, [], 'read by the suites, it starts nothing');
	exports.lint();
	const app = (...parts) => box.at(ANDROID, ...parts);
	const out = (...parts) => box.at('out', ...parts);
	assert.deepEqual(calls, [
		[
			...['java', '-cp', ['/lib/lint-1.jar', '/lib/lint-2.jar'].join(path.delimiter)],
			...['com.android.tools.lint.Main', '--quiet', '--disable'],
			'ViewConstructor,UseRequiresApi,GestureBackNavigation',
			...['--project', out('lint-project.xml'), '--xml', out('lint.xml')]
		]
	]);
	assert.equal(
		box.read('out/lint-project.xml'),
		[
			`<project><sdk dir="/sdk"/><root dir="${app()}"/>`,
			'<module name="app" android="true" library="false" compile-sdk-version="34">',
			`<manifest file="${out('AndroidManifest.xml')}"/>`,
			`<resource file="${out('res')}"/>`,
			`<src file="${app('src', 'keyboard', 'Board.java')}"/>`,
			`<src file="${app('src', 'keyboard', 'Key.java')}"/>`,
			`<src file="${out('gen', 'keyboard', 'R.java')}"/>`,
			`<classes dir="${out('classes')}"/><classpath jar="/lib/api-1.jar"/>`,
			'</module></project>'
		].join('\n')
	);
});

test('a lint that wrote nothing is no success of the build before', (t) => {
	const { exports } = tool(t, { issues: null });
	assert.throws(() => exports.lint(), { code: 'ENOENT' });
});

test('a finding says its rule, its reason and its file, and an unknown one is empty', (t) => {
	const { findings } = tool(t).exports;
	assert.deepEqual(findings(`<issues>${issue('Old', 'Warning')}<issue\n more="1"/></issues>`), [
		{ id: 'Old', severity: 'Warning', message: 'Why Old', file: 'a/Key.java' },
		{ id: '', severity: '', message: '', file: '' }
	]);
	assert.deepEqual(findings('<issues></issues>'), []);
});

test('an error is refused whatever was left, and a warning beyond what was', (t) => {
	const { refused } = tool(t).exports;
	const found = (id, severity) => ({ id, severity, message: `Why ${id}`, file: 'a/Key.java' });
	for (const severity of ['Error', 'Fatal'])
		assert.deepEqual(refused([found('Bad', severity)], { Bad: 9 }), ['Key.java: Why Bad [Bad]']);
	const [one, two] = [found('Old', 'Warning'), found('New', 'Warning')];
	assert.deepEqual(refused([one, one], { Old: 2 }), []);
	assert.deepEqual(refused([one, two], { Old: 1 }), ['Key.java: Why New [New]']);
});

test('a run that only lints leaves the list of the warnings as it was', (t) => {
	const { exports, box } = tool(t, { left: { Old: 1, Gone: 2 } });
	const before = box.read(LEFT);
	exports.lint();
	assert.equal(box.read(LEFT), before);
	const { box: other } = tool(t, { main: true, left: { Old: 1, Gone: 2 } });
	assert.equal(other.read(LEFT), before);
	exports.lint(true);
	assert.equal(box.read(LEFT), '{\n\t"why": "x",\n\t"warnings": {\n\t\t"Old": 1\n\t}\n}\n');
});
