// tools/test/tools-codegen/h-l/layout-source-format.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source CLI Output Format Tests
 * DESCRIPTION:
 * Runs {tools}/layout-source.cjs on the shared emulation corpus source and
 * states the exact JSON layout of what it prints and writes (reports indented
 * by two spaces, emulation tables by tabs), and that a report already in the
 * export folder is never replaced.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO } = require('../helpers/script-tree.cjs');

const SCRIPT = `${REPO}/${repoPath('{tools}')}/layout-source.cjs`;
const SOURCE = `${REPO}/${repoPath('{ergoptia.shared}')}/tests/corpus/layouts/source/emulation_source.toml`;

/** An empty folder removed after the test. */
function scratch(t) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'layout-format-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	return (...parts) => path.join(root, ...parts);
}

const run = (...args) => {
	const result = spawnSync(process.execPath, [SCRIPT, ...args], { encoding: 'utf8' });
	assert.equal(result.status, 0, result.stderr);
	return result.stdout;
};

/** The text is exactly its value serialised with this indent and one newline. */
function assertLayout(text, indent, label) {
	assert.equal(text, `${JSON.stringify(JSON.parse(text), null, indent)}\n`, label);
}

test('export-all indents reports by two spaces and tables by tabs', (t) => {
	const at = scratch(t);
	assertLayout(run('export-all', SOURCE, at('out')), 2, 'stdout');
	const reports = ['macos', 'emulation', 'web'].map((target) => `${target}/export.json`);
	for (const file of [...reports, 'report.json'])
		assertLayout(fs.readFileSync(at('out', file), 'utf8'), 2, file);
	const tables = ['macos', 'linux', 'windows'].map((os_) => `emulation/emulation.${os_}.json`);
	for (const file of [...tables, 'web/emulation.json'])
		assertLayout(fs.readFileSync(at('out', file), 'utf8'), '\t', file);
});

test('export-emulation indents by tabs', (t) => {
	const at = scratch(t);
	run('export-emulation', SOURCE, at('tables.json'));
	assertLayout(fs.readFileSync(at('tables.json'), 'utf8'), '\t', 'tables');
});

test('the printed reports are indented by two spaces', (t) => {
	const at = scratch(t);
	assertLayout(run('validate', SOURCE), 2, 'validate');
	assertLayout(run('export-xkb', SOURCE, at('xkb')), 2, 'export-xkb');
});

test('a report that appeared in the new export folder is not replaced', (t) => {
	const at = scratch(t);
	const output = at('out');
	const { main } = require(SCRIPT);
	const real = fs.mkdirSync;
	t.mock.method(fs, 'mkdirSync', (directory, options) => {
		const made = real(directory, options);
		if (directory === output) fs.writeFileSync(path.join(output, 'report.json'), 'theirs');
		return made;
	});
	assert.throws(() => main(['export-all', SOURCE, output]), { code: 'EEXIST' });
	assert.equal(fs.readFileSync(path.join(output, 'report.json'), 'utf8'), 'theirs');
});
