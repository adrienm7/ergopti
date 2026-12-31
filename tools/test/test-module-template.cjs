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
const { CORE_HOLDER, copyTest } = require('../lib/modules/module-structure.cjs');
const template = require('../lib/modules/module-template.cjs');

/** A module's code folder. */
const SRC = 'src';
/** The folder the site serves as it is: the place of a file there is its URL. */
const PUBLIC = `${repoPaths.rel('site.assets')}/`;
/** The third-party scripts of the application's windows. */
const VENDORED = repoPaths.rel('ergoptia.shared', 'ui/vendor/vendor-manifest.json');

/**
 * The breaches of every rule in the repository.
 * @returns {Record<string, {key: string, detail: string}[]>} Rule name to breaches.
 */
function breaches() {
	const files = repositoryFiles();
	const outputs = new Set(allOutputs());
	const mounts = mountFiles();
	const mounted = new Set(mounts.map(({ source }) => source));
	const isCopy = copyTest(mounts);
	const read = (file) => fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
	const pinned = template.pinnedFiles(VENDORED, read);
	const modules = loadModules();
	const isPublic = (file) => file.startsWith(PUBLIC);
	const found = { purity: [], parity: [], entry: [], generated: [], programs: [] };
	for (const module of modules) {
		const inApplication = module.dir === CORE_HOLDER;
		const nested = modules.filter((other) => other.dir.startsWith(`${module.dir}/`));
		const own = files.filter(
			(file) =>
				file.startsWith(`${module.dir}/`) &&
				!isCopy(file) &&
				!pinned.has(file) &&
				!nested.some((m) => file.startsWith(`${m.dir}/`))
		);
		found.purity.push(...template.purity(module, own, read));
		found.parity.push(...template.parity(module, own));
		found.entry.push(...template.entry(module, own, mounted));
		const embedded = inApplication ? template.goEmbeds(own, read) : new Set();
		const isPlaced = (file) =>
			isPublic(file) || embedded.has(file) || (inApplication && template.hasSpan(read(file)));
		found.generated.push(...template.generated(own, outputs, isPlaced));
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

/** Proves that the menu of an extension pack may call Hammerspoon, and nothing else. */
function packTest() {
	const pack = `${repoPaths.rel('ergoptia.extensions')}/demo`;
	const seen = (file, text) => template.impureCalls(`${pack}/${file}`, text);
	assert.deepEqual(seen('shortcuts/menu.lua', 'hs.dialog.alert("x")'), []);
	assert.deepEqual(seen('shortcuts/menu.lua', 'io.open("x")'), ['file or process I/O']);
	assert.deepEqual(seen('menu.lua', 'hs.dialog.alert("x")'), ['Hammerspoon call']);
	assert.deepEqual(seen('shortcuts/more/menu.lua', 'hs.reload()'), ['Hammerspoon call']);
}

/** Proves that the core of the application calls the system as listed, and no other way. */
function coreTest() {
	const { CORE, CORE_CALLS, impureCalls } = template;
	const samples = [
		['x.lua', 'io.open(p)'],
		['x.lua', 'os.rename(a, b)'],
		['x.lua', 'os.time()'],
		['x.lua', "require('core.fs.adapters.storage')"],
		['x.py', 'text = path.read_text()'],
		['x.py', 'from urllib.parse import urlsplit']
	];
	assert.equal(samples.length, CORE_CALLS.length, 'one sample per call the core may make');
	for (const [file, text] of samples) {
		assert.deepEqual(impureCalls(`${CORE}${file}`, text), [], text);
		const beside = `${CORE.slice(0, -1)}_more/${file}`;
		assert.equal(impureCalls(beside, text).length, 1, `${text}, outside the core`);
	}
	for (const [file, text] of [
		['x.lua', 'io.open(p); io.popen(c)'],
		['x.lua', 'os.execute(c)'],
		['x.lua', 'hs.timer.new()'],
		['x.py', 'from urllib.parse import urlsplit\nimport subprocess'],
		['x.js', "require('node:fs')"]
	])
		assert.equal(impureCalls(`${CORE}${file}`, text).length, 1, `${text}, in the core`);
	// A call the core stopped making leaves the list.
	const read = (file) => fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
	const texts = repositoryFiles()
		.filter((file) => file.startsWith(CORE) && /\.(lua|py)$/.test(file))
		.map((file) => ({ file, calls: template.systemCalls(file, read(file)) }));
	for (const { reaches, call } of CORE_CALLS)
		assert.ok(
			texts.some(({ calls }) => calls.some((made) => call.test(made.call))),
			`the core no longer makes the call ${call} (${reaches}): remove it`
		);
}

/** Proves that the shared tests may call the system until they move, and nothing beside them. */
function testsToMoveTest() {
	const dir = CORE_HOLDER;
	const [test, beside] = ['tests/a.lua', 'testing/a.lua'].map((at) =>
		repoPaths.rel('ergoptia.shared', at)
	);
	assert.deepEqual(keys(template.purity({ dir }, [test, beside], () => 'io.open(p)')), [beside]);
}

/** Proves that a generated block is told from a file generated whole. */
function spanTest() {
	const span = ['# BEGIN GENERATED TABLE', 'x', '# END GENERATED TABLE'];
	assert.ok(template.hasSpan(['by hand', ...span, 'by hand'].join('\n')));
	assert.ok(!template.hasSpan(span.join('\n')), 'a block alone is the whole file');
	const page = ['<!-- list:begin (npm run x) -->', 'x', '<!-- list:end -->'];
	assert.ok(template.hasSpan(['by hand', ...page].join('\n')), 'a block of a page');
	assert.ok(!template.hasSpan(['by hand', ...page.slice(0, 2), '<!-- other:end -->'].join('\n')));
	assert.ok(!template.hasSpan('# GENERATED by a tool, do not edit\nx'));
	assert.ok(!template.hasSpan(['by hand', span[0], 'x'].join('\n')), 'a block that never ends');
}

/** Proves that only what a Go source embeds stays beside it. */
function embedTest() {
	const files = {
		'm/go/a.go': 'package a\n\n//go:embed policy.json\nvar policy []byte\n// go:embed no.json\n',
		'm/go/policy.json': '{}',
		'm/policy.json': '//go:embed other.json\n'
	};
	const found = template.goEmbeds(Object.keys(files), (file) => files[file]);
	assert.deepEqual([...found], ['m/go/policy.json']);
}

/** Proves that a third-party file is left out only while its bytes are the pinned ones. */
function pinnedTest() {
	const files = {
		'v/m.json': JSON.stringify({
			assets: [
				{
					file: 'a.js',
					sha256: 'ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb'
				}
			]
		}),
		'v/a.js': 'a'
	};
	const pinned = () => [...template.pinnedFiles('v/m.json', (file) => files[file])];
	assert.deepEqual(pinned(), ['v/a.js']);
	files['v/a.js'] = 'b';
	assert.deepEqual(pinned(), [], 'an edited file is ours');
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
	const started = { ...module, starts: { linux: `${SRC}/linux/engine/core.lua` } };
	assert.deepEqual(template.entry(started, engine.slice(1), new Set()), [], 'the file it starts');
}

/** Runs the self-tests, then judges the repository. */
function main() {
	selfTest();
	coreTest();
	packTest();
	testsToMoveTest();
	pinnedTest();
	spanTest();
	embedTest();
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
