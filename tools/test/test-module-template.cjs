// tools/test/test-module-template.cjs

/**
 * ==============================================================================
 * MODULE: Module Template Gate
 * DESCRIPTION:
 * Holds every module to what the universal template (restructure plan section
 * 9.9) asks of its content: pure common code, a written and true OS parity, an
 * index file per code folder, and generated files in _generated/ only. The
 * rules are in the module-template.cjs library; the breaches the restructure has not
 * reached yet are in module-template-ledger.json, each with its reason, and
 * that list only shrinks. Each rule first refuses a counterexample and accepts
 * the sound form beside it, so none of them can pass by finding nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadModules, repositoryFiles } = require('../lib/modules/modules.cjs');
const products = require('../lib/product/products.cjs');
const { mountFiles } = require('../build/build-module-mounts.cjs');
const { served } = require('../build/phone-pages.cjs');
const { allOutputs } = require('../build/generators.cjs');
const template = require('../lib/modules/module-template.cjs');

const LEDGER = require('./module-template-ledger.json');

/** The product's slug, a route folder of the site, and how the ledger writes it. */
const SLUG = products.name('app', 'slug');
const SLUG_TEMPLATE = '{app.slug}';

/**
 * The breaches of every rule in the repository.
 * @returns {Record<string, {key: string, detail: string}[]>} Rule name to breaches.
 */
function breaches() {
	const files = repositoryFiles();
	const outputs = new Set(allOutputs());
	// What a phone page carries is served too, straight from where it lives.
	const pages = served().map((file) =>
		path.relative(repoPaths.REPO_ROOT, file).split(path.sep).join('/')
	);
	const mounted = new Set([...mountFiles().map(({ source }) => source), ...pages]);
	const read = (file) => fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
	const modules = loadModules();
	const found = { purity: [], parity: [], entry: [], generated: [] };
	for (const module of modules) {
		const nested = modules.filter((other) => other.dir.startsWith(`${module.dir}/`));
		const own = files.filter(
			(file) =>
				file.startsWith(`${module.dir}/`) && !nested.some((m) => file.startsWith(`${m.dir}/`))
		);
		const add = (rule, places) =>
			found[rule].push(
				...places.map(({ key, detail }) => ({
					key: template.ledgerKey(module, key).replaceAll(SLUG, SLUG_TEMPLATE),
					detail
				}))
			);
		add('purity', template.purity(module, own, read));
		add('parity', template.parity(module, own));
		add('entry', template.entry(module, own, mounted));
		add('generated', template.generated(own, outputs));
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
	const outputs = new Set(['m/_generated/t.lua', 'm/src/web/_generated/u.js', 'm/src/web/v.js']);
	assert.deepEqual(keys(template.generated([...sound, 'm/src/web/_generated/u.js'], outputs)), []);
	assert.deepEqual(
		keys(template.generated(['m/src/web/v.js', 'm/_generated/by_hand.lua'], outputs)),
		['m/src/web/v.js', 'm/_generated/by_hand.lua']
	);

	const { judge, ledgerKey } = template;
	const named = { name: 'zz', dir: 'm/zz' };
	assert.equal(ledgerKey(named, 'm/zz/src/common/a.lua'), 'zz:common/a.lua');
	assert.equal(ledgerKey(named, 'm/zz/_generated/a.lua'), 'zz:_generated/a.lua');
	const reason = 'Moves with the next batch of the driver.';
	const found = [{ key: 'm/a', detail: 'no index file' }];
	assert.deepEqual(judge('entry', found, { 'm/a': reason }), []);
	assert.match(judge('entry', found, {}).join(), /m\/a: no index file/);
	assert.match(judge('entry', [], { 'm/a': reason }).join(), /remove it from the ledger/);
	assert.match(judge('entry', found, { 'm/a': 'later' }).join(), /no written reason/);
}

/** Runs the self-tests, then judges the repository. */
function main() {
	selfTest();
	const problems = Object.entries(breaches()).flatMap(([rule, found]) =>
		template.judge(rule, found, LEDGER[rule])
	);
	if (!problems.length) return console.log('module-template: OK');
	console.error('module template (restructure plan section 9.9):');
	for (const problem of problems) console.error(`  - ${problem}`);
	process.exitCode = 1;
}

if (require.main === module) main();

module.exports = { breaches };
