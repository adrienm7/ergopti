// tools/test/test-structure-python-sibling-imports.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan Python Sibling Imports
 * DESCRIPTION:
 * Python finds a bare `import x11_window_manager` only in the script's own
 * folder. S37 moved run_secure_focus_watch.py into tests/hardware/core while
 * x11_window_manager.py stayed in tests/hardware, so the Linux desktop-webview
 * E2E job died on ModuleNotFoundError; the two container proofs that import
 * container_session.py moved the same way. Every Linux hardware script now
 * resolves each repository module it imports from its own folder or from a
 * folder it inserts into sys.path from its own location.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const TREE = repoPath('{ergoptia.linux}/tests/hardware');

/** Every .py file under `dir`, as repository-relative POSIX paths. */
function pythonFiles(dir) {
	const out = [];
	for (const entry of fs.readdirSync(path.join(ROOT, dir), { withFileTypes: true })) {
		const rel = dir + '/' + entry.name;
		if (entry.isDirectory()) out.push(...pythonFiles(rel));
		else if (entry.name.endsWith('.py')) out.push(rel);
	}
	return out;
}

/** Folders a script inserts into sys.path, climbed from its own folder. */
function insertedFolders(file, text) {
	const folders = [];
	const insert =
		/sys\.path\.(?:insert\(\s*0\s*,|append\()\s*str\(\s*(?:pathlib\.)?Path\(__file__\)\.resolve\(\)((?:\.parent)+|\.parents\[(\d+)\])\s*\)/g;
	for (const match of text.matchAll(insert)) {
		const climb =
			match[2] === undefined ? match[1].split('.parent').length - 1 : Number(match[2]) + 1;
		folders.push(path.posix.join(path.posix.dirname(file), ...Array(climb - 1).fill('..')));
	}
	return folders;
}

/**
 * Imports of a repository module `modules` holds that `file` cannot resolve.
 * @param {string} file Repository-relative path of the script.
 * @param {string} text Its source.
 * @param {Map<string, string[]>} modules Module name to the folders holding it.
 * @returns {string[]}
 */
function unresolved(file, text, modules) {
	const searched = [path.posix.dirname(file), ...insertedFolders(file, text)];
	const missing = [];
	for (const match of text.matchAll(/^\s*(?:import|from)\s+([A-Za-z_]\w*)/gm)) {
		const folders = modules.get(match[1]);
		if (folders && !folders.some((folder) => searched.includes(folder))) missing.push(match[1]);
	}
	return missing;
}

function run() {
	const files = pythonFiles(TREE);
	const modules = new Map();
	for (const file of files) {
		const name = path.posix.basename(file, '.py');
		modules.set(name, [...(modules.get(name) || []), path.posix.dirname(file)]);
	}

	// The probe: the S37 move without the sys.path line fails; with it, passes.
	{
		const probe = new Map([['x11_window_manager', [TREE]]]);
		const moved = TREE + '/core/run_secure_focus_watch.py';
		assert.deepEqual(unresolved(moved, 'import sys\nimport x11_window_manager\n', probe), [
			'x11_window_manager'
		]);
		const fixed =
			'sys.path.insert(0, str(Path(__file__).resolve().parents[1]))\nimport x11_window_manager\n';
		assert.deepEqual(unresolved(moved, fixed, probe), []);
		assert.deepEqual(unresolved(TREE + '/a.py', 'import x11_window_manager\n', probe), []);
	}

	const broken = [];
	for (const file of files) {
		const text = fs.readFileSync(path.join(ROOT, file), 'utf8');
		for (const name of unresolved(file, text, modules)) broken.push(`${file} imports ${name}`);
	}
	assert.deepEqual(broken, [], 'every hardware script resolves its repository imports');
	console.log(
		`[OK] ${files.length} Linux hardware scripts resolve every repository module they import.`
	);
}

run();
