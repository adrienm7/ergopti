// tools/test/test-module-template.cjs

/**
 * ==============================================================================
 * MODULE: Module Template Gate
 * DESCRIPTION:
 * Holds every module to what the universal template (restructure plan section
 * 9.9) asks of its content: pure common code, a written and true OS parity, an
 * index file per code folder, and generated files in _generated/ only. The
 * rules are in the module-template.cjs library. No breach is tolerated: a script
 * that runs as a process of its own is declared in its module.json, and a
 * declaration no rule needs is refused. Each rule first refuses a counterexample
 * and accepts the sound form beside it, so none of them can pass by finding nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadModules, repositoryFiles } = require('../lib/modules/modules.cjs');
const { mountFiles } = require('../build/mounts/build-module-mounts.cjs');
const { allOutputs } = require('../build/generators/generators.cjs');
const template = require('../lib/modules/module-template.cjs');

/** A module's code folder. */
const SRC = 'src';
/** The folder the site serves as it is: the place of a file there is its URL. */
const PUBLIC = `${repoPaths.rel('site.assets')}/`;

/**
 * The breaches of every rule in the repository.
 * @returns {Record<string, {key: string, detail: string}[]>} Rule name to breaches.
 */
function breaches() {
	const files = repositoryFiles();
	const outputs = new Set(allOutputs());
	const mounted = new Set(mountFiles().map(({ source }) => source));
	const read = (file) => fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
	const modules = loadModules();
	const isPublic = (file) => file.startsWith(PUBLIC);
	const found = { purity: [], parity: [], entry: [], generated: [], programs: [] };
	for (const module of modules) {
		const nested = modules.filter((other) => other.dir.startsWith(`${module.dir}/`));
		const own = files.filter(
			(file) =>
				file.startsWith(`${module.dir}/`) && !nested.some((m) => file.startsWith(`${m.dir}/`))
		);
		found.purity.push(...template.purity(module, own, read));
		found.parity.push(...template.parity(module, own));
		found.entry.push(...template.entry(module, own, mounted));
		found.generated.push(...template.generated(own, outputs, isPublic));
		found.programs.push(...template.programs(module, own, read, mounted));
	}
	return found;
}

/** The keys of a rule's breaches. */
const keys = (found) => found.map(({ key }) => key);

/** One source of each language that makes a call, and one that only looks like it. */
const CALLS = [
	['a.lua', 'local f = io.open(p, "r")', '-- io.open reads the file\nlocal f = reader(p)'],
	['a.lua', 'pcall(os.date, "%Y")', 'local pos = date.year'],
	['a.lua', 'hs.timer.doAfter(1, f)', 'local ths = self.hs.timer'],
	['a.lua', 'local ffi = require("ffi")', 'local M = require("ffi_free.parser")'],
	['a.lua', "require('core.fs.engine.paths')", 'require("core.fs.engine.native_path")'],
	['a.lua', 'local s = "--" .. os.date("%Y")', 'M.EXAMPLE = [[\nreturn os.date("%H:%M")\n]]'],
	['a.js', "const fs = require('node:fs');", "const path = require('node:path');"],
	['a.mjs', "import { open } from 'fs';", "import { open } from './fs_port.js';"],
	['a.js', 'const home = process.env.HOME;', "// process.env is the caller's\nchild.process.x;"],
	['a.js', "document.title = 'x';", "const url = 'https://a.b'; const document = null;"],
	['a.js', 'await fetch(url)', 'await ports.fetch(url)'],
	['a.py', 'import subprocess', 'import json  # not subprocess'],
	['a.py', 'text = open(path).read()', 'reopen(path)']
];

/** Proves each rule on a planted module. */
function selfTest() {
	const { impureCalls } = template;
	for (const [file, bad, good] of CALLS) {
		assert.ok(impureCalls(file, bad).length, `${file}: refused: ${bad}`);
		assert.deepEqual(impureCalls(file, good), [], `${file}: accepted: ${good}`);
	}

	pagesTest();

	const module = {
		dir: 'm',
		platforms: {
			windows: 'The Windows side stays in the app.',
			macos: true,
			linux: true,
			web: true
		}
	};
	const sound = ['m/src/common/index.lua', 'm/src/macos/index.lua', 'm/_generated/t.lua'];
	const read = (file) => (file.endsWith('bad.lua') ? 'os.exit()' : 'return {}');
	assert.deepEqual(keys(template.purity(module, [...sound, 'm/src/common/bad.lua'], read)), [
		'm/src/common/bad.lua'
	]);
	assert.deepEqual(
		template.purity(module, ['m/src/macos/bad.lua'], read),
		[],
		'an OS side calls the OS'
	);
	assert.deepEqual(template.parity(module, sound), []);
	assert.deepEqual(
		keys(template.parity(module, [...sound, 'm/src/windows/index.ahk'])),
		['m/src/windows'],
		'an excused platform that has code'
	);
	assert.deepEqual(
		keys(template.parity(module, ['m/src/macos/index.lua'])),
		['m/src/linux', 'm/src/web'],
		'a supported platform with nothing to run'
	);
	assert.deepEqual(
		template.entry(module, [...sound, 'm/src/linux/data/table.json'], new Set()),
		[]
	);
	const engine = ['m/src/linux/engine/index.lua', 'm/src/linux/engine/core.lua'];
	assert.deepEqual(keys(template.entry(module, engine, new Set())), ['m/src/linux']);
	assert.deepEqual(template.entry(module, engine, new Set(engine)), [], 'served by a mount');
	assert.deepEqual(
		keys(template.entry(module, engine, new Set(engine.slice(1)))),
		['m/src/linux'],
		'one file outside the mount'
	);
	const swift = ['m/src/ios/engine/Core.swift'];
	assert.deepEqual(keys(template.entry(module, swift, new Set())), ['m/src/ios']);
	const mixed = [...swift, 'm/Package.swift', 'm/src/web/page.js'];
	assert.deepEqual(keys(template.entry(module, mixed, new Set())), ['m/src/web']);
	assert.deepEqual(
		template.entry(module, [...swift, 'm/Package.swift'], new Set()),
		[],
		'declared by the Swift package'
	);
	const never = () => false;
	const outputs = new Set(['m/_generated/t.lua', 'm/src/web/_generated/u.js', 'm/src/web/v.js']);
	assert.deepEqual(
		keys(template.generated([...sound, 'm/src/web/_generated/u.js'], outputs, never)),
		[]
	);
	assert.deepEqual(
		keys(template.generated(['m/src/web/v.js', 'm/_generated/by_hand.lua'], outputs, never)),
		['m/src/web/v.js', 'm/_generated/by_hand.lua']
	);

	const always = () => true;
	assert.deepEqual(
		keys(template.generated(['m/src/web/v.js', 'm/_generated/by_hand.lua'], outputs, always)),
		['m/_generated/by_hand.lua'],
		'a public file keeps its URL, and nothing else is forgiven'
	);
	programsTest(module, { sound, read, engine });
}

/** Proves that a window of the application may call the browser, and nothing else. */
function pagesTest() {
	const { impureCalls } = template;
	const [pages, elsewhere] = ['ui/x/page.js', 'menu/x/page.js'].map((at) =>
		repoPaths.rel('ergoptia.shared', at)
	);
	const [call] = impureCalls(elsewhere, "document.title = 'x';");
	assert.equal(call, 'browser page call', 'common code outside the windows');
	assert.deepEqual(impureCalls(pages, "document.title = 'x';"), [], 'a window is a page');
	assert.deepEqual(impureCalls(pages, "require('node:fs'); document.title = 'x';"), [
		'Node system module'
	]);
}

/**
 * Proves the rules on the scripts a module declares as programs.
 * @param {object} module The planted module.
 * @param {{sound: string[], read: Function, engine: string[]}} planted Its files.
 */
function programsTest(module, { sound, read, engine }) {
	// A program: declared, it calls the system and has no index; declared for nothing, refused.
	const tools = ['m/src/common/tool/bad.lua', 'm/src/linux/run/go.lua'];
	const declared = { ...module, programs: [`${SRC}/common/tool`, `${SRC}/linux/run/go.lua`] };
	assert.deepEqual(keys(template.purity(module, tools, read)), ['m/src/common/tool/bad.lua']);
	assert.deepEqual(template.purity(declared, tools, read), []);
	assert.deepEqual(keys(template.entry(module, tools, new Set())), ['m/src/common', 'm/src/linux']);
	assert.deepEqual(template.entry(declared, tools, new Set()), []);
	assert.deepEqual(template.programs(declared, tools, read, new Set()), []);
	const idle = { ...module, programs: [`${SRC}/macos/quiet`] };
	assert.deepEqual(
		keys(template.programs(idle, [...sound, 'm/src/macos/quiet/a.lua'], read, new Set())),
		['m/src/macos/quiet']
	);
	const named = { ...module, entry: `${SRC}/linux/engine/core.lua` };
	assert.deepEqual(template.entry(named, engine.slice(1), new Set()), [], 'the entry it names');
}

/** Runs the self-tests, then judges the repository. */
function main() {
	selfTest();
	const problems = Object.entries(breaches()).flatMap(([rule, found]) =>
		found.map(({ key, detail }) => `${rule}: ${key}: ${detail}`)
	);
	if (!problems.length) return console.log('module-template: OK');
	console.error('module template (restructure plan section 9.9):');
	for (const problem of problems) console.error(`  - ${problem}`);
	process.exitCode = 1;
}

if (require.main === module) main();

module.exports = { breaches };
