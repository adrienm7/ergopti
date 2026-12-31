// tools/test/tools-codegen/a-g/embedded-paths.test.cjs

/**
 * ==============================================================================
 * MODULE: Repository Paths For Compiled Languages, Behavior
 * DESCRIPTION:
 * Compiles and runs what codegen-embedded-paths.cjs writes for Java and Go, and
 * reads every constant of the three languages back. The Swift file is compiled
 * and run by its own test in the launcher's suite, on macOS.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const repoPaths = require('#paths');
const { TARGETS, render } = require(
	repoPaths.abs('tools.codegen', 'repository/codegen-embedded-paths.cjs')
);

const target = (language) => TARGETS.find((each) => each.language === language);
const IDS = { app: 'zz/app', 'app.shared-data': 'zz/app/shared data', 'kit.x_y': 'zz/kit' };

/** A folder that stands for a checkout, with a file two folders below its manifest. */
function checkout(t) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'embedded-paths-')));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	fs.mkdirSync(path.join(root, 'a', 'b'), { recursive: true });
	fs.mkdirSync(path.join(root, path.dirname(repoPaths.MANIFEST_REL)));
	fs.writeFileSync(path.join(root, repoPaths.MANIFEST_REL), '{}');
	return root;
}

const PATTERNS = {
	swift: /^\tstatic let (\w+) = "([^"]*)"$/gm,
	java: /^\tstatic final String (\w+) = "([^"]*)";$/gm,
	go: /^\t(path\w+) += "([^"]*)"$/gm
};

for (const language of Object.keys(PATTERNS))
	test(`${language} holds every id of the manifest, each under its own name`, () => {
		const rows = [...render(target(language)).matchAll(PATTERNS[language])];
		const folders = rows.filter(([, name]) => !/^manifest$/i.test(name));
		assert.deepEqual(
			folders.map(([, , folder]) => folder),
			Object.values(repoPaths.ids)
		);
		assert.equal(new Set(rows.map(([, name]) => name)).size, rows.length);
	});

test('each language spells an id its own way', () => {
	const names = (language) =>
		[...render(target(language), IDS).matchAll(PATTERNS[language])].map(([, name]) => name);
	assert.deepEqual(names('swift'), ['manifest', 'app', 'appSharedData', 'kitXY']);
	assert.deepEqual(names('java'), ['MANIFEST', 'APP', 'APP_SHARED_DATA', 'KIT_X_Y']);
	assert.deepEqual(names('go'), ['pathApp', 'pathAppSharedData', 'pathKitXY']);
});

test('two ids that take one name are refused, and a path that needs an escape', () => {
	// A link leads to another source: it holds no table of ids.
	for (const { language } of TARGETS.filter((each) => !each.target)) {
		const clash = { 'a.b': 'x', a_b: 'y' };
		assert.throws(() => render(target(language), clash), /"a\.b" and "a_b" would both be named/);
		assert.throws(() => render(target(language), { a: 'x"y' }), /Unquotable path: x"y/);
	}
});

test('the walk of the Swift file is compiled in debug builds only', () => {
	const text = render(target('swift'));
	const outside = text.replace(/^\s*#if DEBUG\n[^]*?^\s*#endif\n/gm, '');
	assert.match(text, /static func root\(/);
	assert.doesNotMatch(outside, /func |import /);
});

test('the Java class compiles, reads a constant and finds the repository', (t) => {
	const root = checkout(t);
	const folder = path.join(root, 'keyboard');
	fs.mkdirSync(folder);
	fs.writeFileSync(path.join(folder, 'RepoPaths.java'), render(target('java'), IDS));
	fs.writeFileSync(
		path.join(folder, 'Probe.java'),
		'package keyboard;\nclass Probe {\n\tpublic static void main(String[] a) {\n' +
			'\t\tSystem.out.println(RepoPaths.APP_SHARED_DATA);\n\t\tSystem.out.println(RepoPaths.root());\n' +
			'\t\tSystem.out.println(RepoPaths.root(java.nio.file.Paths.get("/")));\n\t}\n}\n'
	);
	execFileSync('javac', ['-Xlint:all', '-Werror', '-d', root, 'RepoPaths.java', 'Probe.java'], {
		cwd: folder,
		stdio: ['ignore', 'pipe', 'pipe']
	});
	const run = spawnSync('java', ['-cp', root, 'keyboard.Probe'], {
		cwd: path.join(root, 'a', 'b'),
		encoding: 'utf8'
	});
	assert.deepEqual(run.stdout.trimEnd().split(/\r?\n/), ['zz/app/shared data', root]);
	assert.match(run.stderr, /no manifest\/paths\.json above/);
});

test('the Go file compiles, reads a constant and finds the repository', (t) => {
	const root = checkout(t);
	fs.writeFileSync(path.join(root, 'go.mod'), 'module probe\n\ngo 1.22\n');
	fs.writeFileSync(path.join(root, 'repo_paths.go'), render(target('go'), IDS));
	fs.writeFileSync(
		path.join(root, 'main.go'),
		'package main\n\nfunc main() {\n\troot, err := repositoryRoot("a/b")\n' +
			'\tprintln(pathAppSharedData, root, err == nil)\n' +
			'\t_, err = repositoryRoot("/")\n\tprintln(err.Error())\n}\n'
	);
	execFileSync('go', ['vet', '.'], { cwd: root, stdio: ['ignore', 'pipe', 'pipe'] });
	const run = spawnSync('go', ['run', '.'], { cwd: root, encoding: 'utf8' });
	assert.deepEqual(run.stderr.trimEnd().split('\n'), [
		`zz/app/shared data ${root} true`,
		'no manifest/paths.json above /'
	]);
});
