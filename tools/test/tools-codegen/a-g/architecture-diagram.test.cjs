// tools/test/tools-codegen/a-g/architecture-diagram.test.cjs

/**
 * ==============================================================================
 * MODULE: Architecture Diagram Generator Behaviour Tests
 * DESCRIPTION:
 * A copy of the generator runs over a fictional source tree, so driver
 * discovery, filtering, ordering and the Mermaid text are pinned independently
 * of the ports and adapters the repository happens to hold today.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/repository/gen-architecture-diagram.cjs`;
const SRC = `${repoPath('{ergoptia}')}/src`;
const PORTS = `${SRC}/common/core/ports`;
const DOMAIN = `${SRC}/common/core/text/data/domain`;

// ============================
// ============================
// ======= 1/ Fixtures ========
// ============================
// ============================

const FILES = [
	`${PORTS}/TextSender.spec.js`,
	`${PORTS}/Clock.spec.js`,
	`${PORTS}/README.md`,
	`${PORTS}/Not.spec.js.bak`,
	`${DOMAIN}/Registry.spec.js`,
	`${DOMAIN}/Expander.spec.js`,
	`${DOMAIN}/Terminators.spec.js`,
	`${DOMAIN}/HotstringMatcher.spec.js`,
	`${DOMAIN}/note.js`,
	// windows: adapters at several depths, one name in two folders.
	`${SRC}/windows/adapters/clock.ahk`,
	`${SRC}/windows/keyboard/adapters/text_sender.ahk`,
	`${SRC}/windows/keyboard/adapters/clock.ahk`,
	`${SRC}/windows/keyboard/adapters/notes.txt`,
	`${SRC}/windows/keyboard/adapters/x.ahk.bak`,
	// macos: nested adapters only.
	`${SRC}/macos/a/b/adapters/key_hook.lua`,
	// a driver with no display name of its own.
	`${SRC}/extensions/adapters/clock.lua`,
	// Never drivers, never adapter folders.
	`${SRC}/common/adapters/shared_thing.lua`,
	`${SRC}/linux/tests/adapters/t.lua`,
	`${SRC}/linux/vendor/adapters/v.lua`,
	`${SRC}/linux/_generated/adapters/g.lua`,
	`${SRC}/linux/node_modules/adapters/n.lua`,
	`${SRC}/linux/build/adapters/b.lua`,
	`${SRC}/linux/.cache/adapters/c.lua`,
	`${SRC}/stray.lua`
];

/** Builds the tree and loads the copied generator, whose paths are all local to it. */
function setup(t, files = FILES) {
	const tree = makeTree(t, [SCRIPT]);
	for (const file of files) tree.write(file, '');
	return { tree, gen: require(path.join(tree.root, SCRIPT)) };
}

const BODY = `graph TD

    subgraph Ports["Ports — shared contracts"]
        P_Clock["Clock"]
        P_TextSender["TextSender"]
    end

    subgraph EXTENSIONS_Adapters["Extensions Adapters — extensions/adapters/"]
        EXTENSIONS_clock["Clock.lua"]
    end

    subgraph MACOS_Adapters["macOS (Hammerspoon) Adapters — macos/adapters/"]
        MACOS_key_hook["KeyHook.lua"]
    end

    subgraph WINDOWS_Adapters["Windows (AutoHotkey) Adapters — windows/adapters/"]
        WINDOWS_clock["Clock.ahk"]
        WINDOWS_text_sender["TextSender.ahk"]
    end

    subgraph Domain["Domain — shared business logic"]
        D_Expander["Expander"]
        D_HotstringMatcher["HotstringMatcher"]
        D_Registry["Registry"]
        D_Terminators["Terminators"]
    end

    %% Port implementations: Extensions
    P_Clock -->|implements| EXTENSIONS_clock

    %% Port implementations: macOS (Hammerspoon)

    %% Port implementations: Windows (AutoHotkey)
    P_Clock -->|implements| WINDOWS_clock
    P_TextSender -->|implements| WINDOWS_text_sender

    %% Key domain relationships
    D_Expander -->|uses| D_Registry
    D_HotstringMatcher -->|uses| D_Registry
    D_Expander -->|uses| D_Terminators
    D_HotstringMatcher -->|uses| D_Terminators`;

const document = (mermaid) =>
	[
		`<!-- ${repoPath('{ergoptia.docs}')}/_generated/architecture.md -->`,
		'<!-- AUTO-GENERATED — do not edit by hand. Run: npm run gen:diagram -->',
		'',
		'# Architecture Overview',
		'',
		'> Generated from port specs, domain specs, and adapter file listings.',
		'',
		'The diagram below shows the three-layer hexagonal architecture:',
		'**Ports** (shared contracts) → **Adapters** (driver-specific implementations) → **Domain** (pure business logic).',
		'',
		'```mermaid',
		mermaid,
		'```',
		''
	].join('\n');

// =================================
// =================================
// ======= 2/ Source Reading =======
// =================================
// =================================

test('spec and adapter listings keep their own extensions only, sorted', (t) => {
	const { tree, gen } = setup(t);
	assert.deepEqual(gen.readSpecNames(gen.PORTS_DIR), ['Clock', 'TextSender']);
	assert.deepEqual(gen.readAdapterNames(path.join(tree.root, SRC, 'windows/keyboard/adapters')), [
		'clock',
		'text_sender'
	]);
	tree.write('d/b.lua', '');
	tree.write('d/a.ahk', '');
	assert.deepEqual(gen.readAdapterNames(path.join(tree.root, 'd')), ['a', 'b']);
});

test('a missing folder lists nothing instead of throwing', (t) => {
	const { tree, gen } = setup(t);
	const missing = path.join(tree.root, 'nowhere');
	assert.deepEqual(gen.readSpecNames(missing), []);
	assert.deepEqual(gen.readAdapterNames(missing), []);
	assert.deepEqual(gen.readAdapterNames(undefined), []);
	assert.equal(gen.adapterExtension(missing), '');
	assert.equal(gen.adapterExtension(undefined), '');
});

test('the adapter extension is read from disk', (t) => {
	const { tree, gen } = setup(t);
	const at = (rel) => path.join(tree.root, SRC, rel);
	assert.equal(gen.adapterExtension(at('windows/adapters')), '.ahk');
	assert.equal(gen.adapterExtension(at('extensions/adapters')), '.lua');
	tree.write('docs-only/readme.md', '');
	assert.equal(gen.adapterExtension(path.join(tree.root, 'docs-only')), '');
});

test('drivers are the folders holding adapters at any depth, sorted by name', (t) => {
	const { tree, gen } = setup(t);
	const at = (rel) => path.join(tree.root, SRC, rel);
	assert.deepEqual(
		gen.DRIVERS.map((d) => [d.name, d.prefix, d.title, d.dir]),
		[
			['extensions', 'EXTENSIONS_', 'Extensions', at('extensions/adapters')],
			['macos', 'MACOS_', 'macOS (Hammerspoon)', at('macos/a/b/adapters')],
			['windows', 'WINDOWS_', 'Windows (AutoHotkey)', at('windows/adapters')]
		]
	);
	assert.equal(gen.AHK_DIR, at('windows/adapters'));
	assert.equal(gen.HS_DIR, at('macos/a/b/adapters'));
});

test('the Linux driver gets its display name, and absent drivers leave no folder', (t) => {
	const { gen } = setup(t, [`${SRC}/linux/x/adapters/a.lua`]);
	assert.deepEqual(
		gen.DRIVERS.map((d) => d.title),
		['Linux (Lua)']
	);
	assert.equal(gen.AHK_DIR, undefined);
	assert.equal(gen.HS_DIR, undefined);
});

test('adapterDirs skips tests, vendored, generated, build and hidden folders', (t) => {
	const { tree, gen } = setup(t);
	assert.deepEqual(gen.adapterDirs(path.join(tree.root, SRC, 'linux')), []);
	tree.write(`${SRC}/linux/z/adapters/inner/adapters/a.lua`, '');
	tree.write(`${SRC}/linux/adapters/a.lua`, '');
	assert.deepEqual(
		gen
			.adapterDirs(path.join(tree.root, SRC, 'linux'))
			.map((dir) => path.relative(path.join(tree.root, SRC, 'linux'), dir)),
		['adapters', 'z/adapters', 'z/adapters/inner/adapters']
	);
});

test('each driver lists the adapters of all its folders once', (t) => {
	const { gen } = setup(t);
	assert.deepEqual(
		gen.collectDriverData().map((d) => [d.driver.name, d.adapters, d.ext]),
		[
			['extensions', ['clock'], '.lua'],
			['macos', ['key_hook'], '.lua'],
			['windows', ['clock', 'text_sender'], '.ahk']
		]
	);
});

test('names are cut at their final extension and sorted as names', (t) => {
	const { tree, gen } = setup(t);
	const at = (rel) => path.join(tree.root, rel);
	// As file names "a-x.lua" sorts before "a.lua"; as names "a" comes first.
	for (const file of ['n/a-x.lua', 'n/a.lua', 'n/b.lua.ahk']) tree.write(file, '');
	assert.deepEqual(gen.readAdapterNames(at('n')), ['a', 'a-x', 'b.lua']);
	for (const file of ['s/A-x.spec.js', 's/A.spec.js', 's/B.spec.json.spec.js'])
		tree.write(file, '');
	assert.deepEqual(gen.readSpecNames(at('s')), ['A', 'A-x', 'B.spec.json']);
	tree.write('e/a.ahk.bak', '');
	tree.write('e/b.lua', '');
	assert.equal(gen.adapterExtension(at('e')), '.lua');
});

test('adapter folders and adapters are sorted across folders', (t) => {
	const { tree, gen } = setup(t, [
		`${SRC}/linux/a/adapters/zeta.lua`,
		`${SRC}/linux/a-b/adapters/beta.lua`,
		`${SRC}/linux/c/adapters/alpha.lua`
	]);
	const root = path.join(tree.root, SRC, 'linux');
	assert.deepEqual(
		gen.adapterDirs(root).map((dir) => path.relative(root, dir)),
		['a-b/adapters', 'a/adapters', 'c/adapters']
	);
	assert.deepEqual(gen.collectDriverData()[0].adapters, ['alpha', 'beta', 'zeta']);
});

test('every separator of a name is folded in node ids and port matching', (t) => {
	const { gen } = setup(t);
	const driver = { name: 'x', prefix: 'X_', title: 'X' };
	const diagram = gen.buildDiagram(
		['ABC', 'D_E_F'],
		[],
		[{ driver, adapters: ['a_b_c', 'def', 'g-h-i'], ext: '.lua' }]
	);
	assert.match(diagram, /^ {4}P_ABC -->\|implements\| X_a_b_c$/m);
	assert.match(diagram, /^ {4}P_D_E_F -->\|implements\| X_def$/m);
	assert.match(diagram, /^ {8}X_g_h_i\["G-h-i\.lua"\]$/m);
});

// ==========================
// ==========================
// ======= 3/ Output ========
// ==========================
// ==========================

test('the diagram draws ports, one subgraph per driver, domain and edges', (t) => {
	const { gen } = setup(t);
	const diagram = gen.buildDiagram(
		gen.readSpecNames(gen.PORTS_DIR),
		gen.readSpecNames(gen.DOMAIN_DIR),
		gen.collectDriverData()
	);
	assert.equal(diagram, BODY);
});

test('ports match adapters whatever their casing and underscores', (t) => {
	const { gen } = setup(t);
	const driver = { name: 'x', prefix: 'X_', title: 'X' };
	const diagram = gen.buildDiagram(
		['Text_Sender', 'HTTPClient'],
		[],
		[{ driver, adapters: ['text_sender', 'http_client', 'other', 'http-client'], ext: '' }]
	);
	assert.deepEqual(
		diagram.split('\n').filter((line) => line.includes('implements')),
		[
			'    P_Text_Sender -->|implements| X_text_sender',
			'    P_HTTPClient -->|implements| X_http_client'
		]
	);
	assert.match(diagram, /^ {8}X_http_client\["Http-client"\]$/m);
});

test('a domain relationship is drawn only when both ends exist', (t) => {
	const { gen } = setup(t);
	const uses = (domain) =>
		gen
			.buildDiagram([], domain, [])
			.split('\n')
			.filter((line) => line.includes('|uses|'));
	assert.deepEqual(uses(['Expander']), []);
	assert.deepEqual(uses(['Registry', 'Terminators']), []);
	assert.deepEqual(uses(['HotstringMatcher', 'Terminators']), [
		'    D_HotstringMatcher -->|uses| D_Terminators'
	]);
});

test('the Markdown wrapper carries no date, only the diagram and its provenance', (t) => {
	const { gen } = setup(t);
	assert.equal(gen.wrapMarkdown('graph TD'), document('graph TD'));
});

// ==============================
// ==============================
// ======= 4/ Entry Point =======
// ==============================
// ==============================

test('running the script writes the document and reports the counts', (t) => {
	const { tree, gen } = setup(t);
	assert.ok(
		!tree.exists(`${repoPath('{ergoptia.docs}')}/_generated/architecture.md`),
		'requiring must not write'
	);
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(tree.run(SCRIPT).status, 0, 'a second run finds its folder already there');
	assert.equal(
		tree.read(`${repoPath('{ergoptia.docs}')}/_generated/architecture.md`),
		document(BODY)
	);
	assert.equal(
		run.stdout,
		[
			'[gen:diagram] Reading specs and adapter listings…',
			'[gen:diagram]   Ports   : 2',
			'[gen:diagram]   Domain  : 4',
			'[gen:diagram]   extensions: 1',
			'[gen:diagram]   macos   : 1',
			'[gen:diagram]   windows : 2',
			`[gen:diagram] Written → ${gen.OUT_FILE}`,
			''
		].join('\n')
	);
});
