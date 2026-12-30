// tools/test/test-package-python.cjs

/**
 * ==============================================================================
 * MODULE: Python Package Gate
 * DESCRIPTION:
 * Uses the « ergopti » Python distribution as a stranger would: from its staged
 * source tree, in an empty folder, with no repository on the path.
 *
 * FEATURES & RATIONALE:
 * 1. The README's example runs and prints what the README says.
 * 2. The command converts a real layout to the bytes the repository's own
 *    converter writes, dead keys included.
 * 3. No file imports the repository, and none holds the address of a person.
 * 4. A name that is no layout is refused with a message, not a traceback.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { pythonExecutable } = require('../lib/host/python.cjs');
const { readExample } = require('../lib/modules/package-example.cjs');
const { stagePython } = require('../ci/publishing/pack-python.cjs');

const MODULE = repoPaths.abs('generator');
const CONVERTER = path.join(MODULE, 'src', 'linux', 'xkb_generation', 'keylayout_to_xkb.py');
const KEYCODES = repoPaths.abs('ergoptia.shared', 'layouts', 'data', 'mac_keycodes.json');
const REPOSITORY_IMPORT = /^\s*(from|import) tools[.\s]|sys\.path/m;
const ADDRESS = /[\w.+-]+@[a-z0-9-]+\.[a-z]{2,}/i;

/** A key that types and enters a dead state at once, which Linux types without holding the state. */
const TYPES_AND_HOLDS = `<keyboard name="Sample"><layout first="0" mapSet="s" modifiers="m"/>
<modifierMap id="m" defaultIndex="0"/>
<keyMapSet id="s"><keyMap index="0"><key code="0" action="two"/><key code="1" action="a"/></keyMap></keyMapSet>
<actions><action id="two"><when state="none" next="s2"/></action>
<action id="a"><when state="none" output="a"/><when state="s2" output="2" next="s2"/></action></actions>
<terminators><when state="s2" output="~"/></terminators></keyboard>`;

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-python-'));
const stage = path.join(work, 'stage');
const project = path.join(work, 'project');

/**
 * Runs Python in the empty project, with the package on its path alone.
 * @param {string[]} args Its arguments.
 * @returns {{status: number, stdout: string, stderr: string}} The run.
 */
function python(args) {
	const env = { ...process.env, PYTHONPATH: stage, PYTHONDONTWRITEBYTECODE: '1', PYTHONUTF8: '1' };
	return spawnSync(pythonExecutable(), args, { cwd: project, env, encoding: 'utf8' });
}

try {
	fs.mkdirSync(project);
	const { name, files } = stagePython(MODULE, stage);
	assert.equal(name, 'ergopti');
	assert.ok(files.includes('LICENSE'), 'PyPI receives the licence inside the package');
	assert.throws(() => stagePython(MODULE, stage), /is not empty/);
	for (const file of files) {
		const text = fs.readFileSync(path.join(stage, file), 'utf8');
		if (file.endsWith('.py')) assert.doesNotMatch(text, REPOSITORY_IMPORT, file);
		assert.doesNotMatch(text, ADDRESS, file);
	}

	const example = readExample(fs.readFileSync(path.join(stage, 'README.md'), 'utf8'), 'python');
	const ran = python(['-c', example.code]);
	assert.equal(ran.status, 0, ran.stderr);
	assert.equal(ran.stdout, example.output, 'the README example prints something else');

	const layout = repoPaths.abs('layouts.registry', 'bepo', 'bepo.keylayout');
	const run = 'import sys; from ergopti.xkb import main; sys.exit(main())';
	const command = python(['-c', run, layout, '--id', 'bepo', '--name', 'Bepo', '--out', 'ours']);
	assert.equal(command.status, 0, command.stderr);
	const own = ['--keylayout', layout, '--keycodes', KEYCODES, '--convention', 'iso'];
	const reference = python([
		CONVERTER,
		...own,
		'--layout-id',
		'bepo',
		'--display-name',
		'Bepo',
		'--out',
		'theirs'
	]);
	assert.equal(reference.status, 0, reference.stderr);
	const written = fs.readdirSync(path.join(project, 'ours')).sort();
	assert.deepEqual(written, ['bepo.XCompose', 'bepo.xkb', 'xkb_types.txt']);
	for (const file of written)
		assert.deepEqual(
			fs.readFileSync(path.join(project, 'ours', file)),
			fs.readFileSync(path.join(project, 'theirs', file)),
			`${file} differs from the repository's converter`
		);

	// The command the publication workflow runs.
	const script = repoPaths.abs('tools.ci', 'publishing/pack-python.cjs');
	const pack = (...args) => spawnSync(process.execPath, [script, ...args], { encoding: 'utf8' });
	const second = path.join(work, 'second');
	const packed = pack(MODULE, second);
	assert.equal(packed.status, 0, packed.stderr);
	assert.match(packed.stdout, new RegExp(`^${name} \\S+ staged in `));
	assert.ok(packed.stdout.endsWith(`staged in ${second}\n`), packed.stdout);
	for (const args of [[], [MODULE], [MODULE, 'x', 'y']]) {
		const usage = pack(...args);
		assert.equal(usage.status, 2, args.join(' '));
		assert.equal(usage.stderr, 'usage: pack-python.cjs <module folder> <empty output folder>\n');
	}
	const imported = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(script)})`], {
		encoding: 'utf8'
	});
	assert.deepEqual([imported.status, imported.stdout, imported.stderr], [0, '', '']);
	const bare = path.join(work, 'bare');
	fs.mkdirSync(bare);
	fs.writeFileSync(path.join(bare, 'pyproject.toml'), '[project]\nname = "a"\nversion = "1"\n');
	assert.throws(
		() => stagePython(bare, path.join(work, 'none')),
		/pyproject\.toml has no \[tool\.ergopti\.files\]$/
	);
	assert.ok(!fs.existsSync(path.join(work, 'none')), 'a refused project stages nothing');

	// Without options, the files are named after the layout's own and written here.
	fs.writeFileSync(path.join(project, 'My Layout.keylayout'), TYPES_AND_HOLDS);
	const warned = python(['-c', run, 'My Layout.keylayout']);
	assert.equal(warned.status, 0, warned.stderr);
	assert.equal(warned.stderr.trim(), 'ergopti-xkb: Linux types these dead keys once: s2');
	for (const file of ['my_layout.xkb', 'my_layout.XCompose', 'xkb_types.txt'])
		assert.ok(fs.existsSync(path.join(project, file)), file);

	const refused = python(['-c', run, 'absent.keylayout']);
	assert.equal(refused.status, 1);
	assert.match(refused.stderr, /^ergopti-xkb: /);
	console.log(
		`\u001b[32m[OK] the ${name} Python package runs on its own and converts as the repository does.\u001b[0m`
	);
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
