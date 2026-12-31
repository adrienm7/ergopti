// tools/test/tools-codegen/t-z/update-channels.test.cjs

/**
 * ==============================================================================
 * MODULE: Update Channel Registry Projections
 * DESCRIPTION:
 * Feeds codegen-update-channels.cjs a fixture registry in a throwaway tree and
 * states the exact page script, AutoHotkey data function and Swift feed table
 * it emits, the registries it refuses, and what its command writes.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const PRODUCTS = require('../../../lib/product/products.cjs').manifest;
const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { makeTree } = require('../helpers/script-tree-catalogue.cjs');

// ==========================================
// ==========================================
// ======= 1/ Fixture =======================
// ==========================================
// ==========================================

const SCRIPT = `${repoPath('{tools.codegen}')}/network/codegen-update-channels.cjs`;
const SHARED = repoPath('{ergoptia.shared}');
const SOURCE = `${SHARED}/updater/data/channels.json`;
const MATCHER = `${SHARED}/ui/update_channels.js`;
const PAGE = `${SHARED}/ui/_generated/update_channel_registry.js`;
const AHK = `${repoPath('{ergoptia.windows}')}/_generated/update_channels.ahk`;
const SWIFT = `${repoPath('{ergoptia.macos}')}/launcher/Sources/${PRODUCTS.products.app.former[0].file_stem}/_generated/UpdateChannels.generated.swift`;

const channel = (id, extra) => ({
	id,
	label_key: `u.${id}`,
	menu_label_key: `u.${id}_menu`,
	aliases: [],
	github_prerelease: false,
	tag: { core: 'semver', prerelease: false },
	sparkle_feed: `appcast-${id}.xml`,
	...extra
});

function registry() {
	return {
		_comment: 'documentation only',
		schema_version: 1,
		unreleased_build_channel: 'dev',
		channels: [
			channel('main', { aliases: ['stable', 'prod'] }),
			channel('dev', {
				github_prerelease: true,
				tag: { core: 'semver', prerelease: { label: 'dev', counter: true } }
			}),
			channel('one', { tag: { core: '1.0.0', prerelease: { label: 'rc', counter: false } } })
		]
	};
}

/** A tree with the real matcher, or with one that accepts every registry. */
function load(t, { data = registry(), permissive = false } = {}) {
	const repo = makeTree(t, {
		copy: permissive ? [SCRIPT] : [SCRIPT, MATCHER],
		files: {
			[SOURCE]: JSON.stringify(data),
			...(permissive ? { [MATCHER]: 'window.createUpdateChannels = function () {};\n' } : {})
		}
	});
	return { repo, renderOutputs: require(repo.path(SCRIPT)).renderOutputs };
}

/** The rendered outputs keyed by their path inside the tree. */
function render(t, options = {}) {
	const { repo, renderOutputs } = load(t, options);
	return Object.fromEntries(
		renderOutputs(options.data || registry()).map((output) => [
			output.path.slice(repo.dir.length + 1),
			output.content
		])
	);
}

const BAR = '='.repeat(78);
const PAGE_HEADER = [
	'// common/ui/_generated/update_channel_registry.js',
	'',
	'// ==========================================',
	'// AUTO-GENERATED — do not edit manually',
	`// Source: ${SOURCE}`,
	'// Run: npm run codegen:update-channels',
	'// ==========================================',
	'',
	'// The shared update-channel registry as page data. A page cannot read the',
	'// JSON file, so it loads this script before ../update_channels.js, which',
	'// interprets it.',
	''
].join('\n');
const AHK_HEADER = [
	'\uFEFF; _generated/update_channels.ahk',
	'; AUTO-GENERATED from common/updater/data/channels.json.',
	'; DO NOT EDIT BY HAND — run `npm run codegen:update-channels` to refresh.',
	'#Requires AutoHotkey v2.0',
	'',
	`; ${BAR}`,
	'; MODULE: Update Channel Registry Data (Windows)',
	'; DESCRIPTION:',
	'; The shared update-channel registry, in channel order (the stability rank),',
	'; as the data updater/engine/channels.ahk interprets. A compiled build has no',
	'; JSON reader at include time, and a hand-maintained copy would drift.',
	`; ${BAR}`,
	'',
	'; A function rather than a global initializer so include ORDER cannot matter:',
	'; the matcher reads it on first use, after every #Include has been processed.',
	''
].join('\n');
const SWIFT_HEADER = [
	`// Sources/${PRODUCTS.products.app.former[0].file_stem}/_generated/UpdateChannels.generated.swift`,
	'// AUTO-GENERATED from common/updater/data/channels.json.',
	'// DO NOT EDIT BY HAND -- run `npm run codegen:update-channels` to refresh.',
	'',
	`// ${BAR}`,
	'// MODULE: Update Channel Feeds',
	'// DESCRIPTION:',
	'// The Sparkle appcast of every channel of the shared update-channel registry.',
	'// The launcher accepts a channel command only for these ids and serves Sparkle',
	"// the subscribed channel's appcast, so a new channel is a data edit.",
	`// ${BAR}`,
	'',
	''
].join('\n');

// ==========================================
// ==========================================
// ======= 2/ Outputs =======================
// ==========================================
// ==========================================

test('one output per consumer that cannot read the JSON file', (t) => {
	assert.deepEqual(Object.keys(render(t)), [PAGE, AHK, SWIFT]);
});

test('the page script defines the registry without its documentation field', (t) => {
	const page = render(t)[PAGE];
	const window = {};
	vm.runInNewContext(page, { window });
	const { _comment, ...expected } = registry();
	assert.deepEqual(JSON.parse(JSON.stringify(window.UPDATE_CHANNEL_REGISTRY)), expected);
	assert.ok(page.startsWith(`${PAGE_HEADER}(function (global) {\n`), page);
	assert.ok(page.includes("(function (global) {\n\t'use strict';\n\n"));
	// The literal is indented inside the wrapper.
	assert.ok(page.includes('\tglobal.UPDATE_CHANNEL_REGISTRY = {\n\t\t"schema_version": 1,\n'));
	assert.ok(page.endsWith('\n\t};\n})(window);\n'));
});

const ahkChannel = (id, { aliases = '', pre = 'false', core = 'semver', rule = '0' } = {}) =>
	[
		'\t\t\tMap(',
		`\t\t\t\t"id", "${id}",`,
		`\t\t\t\t"label_key", "u.${id}",`,
		`\t\t\t\t"menu_label_key", "u.${id}_menu",`,
		`\t\t\t\t"aliases", [${aliases}],`,
		`\t\t\t\t"github_prerelease", ${pre},`,
		`\t\t\t\t"tag_core", "${core}",`,
		`\t\t\t\t"tag_prerelease", ${rule},`,
		`\t\t\t\t"sparkle_feed", "appcast-${id}.xml")`
	].join('\n');

test('Windows receives a data function listing the channels in rank order', (t) => {
	const ahk = render(t)[AHK];
	assert.ok(ahk.startsWith(`${AHK_HEADER}UpdateChannelRegistryData() {\n`), ahk);
	assert.equal(
		ahk.slice(ahk.indexOf('UpdateChannelRegistryData() {')),
		[
			'UpdateChannelRegistryData() {',
			'\treturn Map(',
			'\t\t"schema_version", 1,',
			'\t\t"unreleased_build_channel", "dev",',
			'\t\t"channels", [',
			[
				ahkChannel('main', { aliases: '"stable", "prod"' }),
				ahkChannel('dev', { pre: 'true', rule: 'Map("label", "dev", "counter", true)' }),
				ahkChannel('one', { core: '1.0.0', rule: 'Map("label", "rc", "counter", false)' })
			].join(',\n'),
			'\t\t])',
			'}',
			''
		].join('\n')
	);
});

test('the launcher receives the appcast of every channel id', (t) => {
	const swift = render(t)[SWIFT];
	assert.equal(
		swift,
		SWIFT_HEADER +
			'let kUpdateChannelFeeds: [String: String] = [\n' +
			'\t"main": "appcast-main.xml",\n' +
			'\t"dev": "appcast-dev.xml",\n' +
			'\t"one": "appcast-one.xml",\n' +
			']\n'
	);
});

test('quotes and escape characters cannot end a generated literal early', (t) => {
	const data = registry();
	data.channels = [channel('x', { id: 'a"b\\c`d', sparkle_feed: 'f"\\`' })];
	const outputs = render(t, { data, permissive: true });
	assert.ok(outputs[AHK].includes('"id", "a`"b\\c``d",'));
	assert.ok(outputs[AHK].includes('"sparkle_feed", "f`"\\``")'));
	assert.ok(outputs[SWIFT].includes('\t"a\\"b\\\\c`d": "f\\"\\\\`",\n'));
});

test('a registry the shared matcher refuses renders nothing', (t) => {
	const { renderOutputs } = load(t);
	const overlapping = registry();
	overlapping.channels.push(channel('copycat'));
	assert.throws(() => renderOutputs(overlapping), /channels main and copycat claim the same tags/);
	const unknown = registry();
	unknown.unreleased_build_channel = 'nightly';
	assert.throws(() => renderOutputs(unknown), /unreleased_build_channel names no channel/);
});

// ==========================================
// ==========================================
// ======= 3/ Command =======================
// ==========================================
// ==========================================

test('the command creates the folders and writes the three files', (t) => {
	const { repo, renderOutputs } = load(t);
	const run = repo.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	for (const output of renderOutputs(registry()))
		assert.equal(repo.read(output.path.slice(repo.dir.length + 1)), output.content);
	assert.equal(
		run.stdout,
		`  wrote ${PAGE}\n  wrote ${AHK}\n  wrote ${SWIFT}\n` +
			'[OK] update channel registry generated: 3 channel(s).\n'
	);
});

test('the command writes LF even for a CRLF value', (t) => {
	const data = registry();
	data.channels = [channel('x', { sparkle_feed: 'a\r\nb' })];
	const { repo } = load(t, { data, permissive: true });
	assert.equal(repo.run(SCRIPT).status, 0);
	assert.ok(repo.read(SWIFT).includes('"a\nb"'));
	assert.ok(!repo.read(SWIFT).includes('\r'));
});

test('the command writes nothing from a refused registry', (t) => {
	const data = registry();
	data.schema_version = 2;
	const { repo } = load(t, { data });
	const run = repo.run(SCRIPT);
	assert.equal(run.status, 1);
	assert.match(run.stderr, /unsupported schema_version/);
	for (const file of [PAGE, AHK, SWIFT]) assert.ok(!repo.exists(file), file);
});
