// tools/test/test-insertion-policy-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Insertion Policy Single-Source Guard
 * DESCRIPTION:
 * The three drivers type, pace or paste an expansion from one list of
 * applications: insertion_policy.json of the hotstrings catalogue.
 * Before it, Windows, macOS and Linux each had their own terminal list and
 * threshold, and none knew an application where Enter sends a message.
 *
 * WHAT THIS PINS:
 *   1. The source is well formed and its two projections are current; a malformed
 *      one (an unknown chord, a duplicate identity, a host without evidence) is
 *      refused by the generator.
 *   2. The maintainer's applications stay covered on every system where they
 *      exist, and none of them presses a bare Enter for a line break.
 *   3. Every host is exercised by a shared vector, and every driver installs the
 *      policy on its output path instead of a list of its own.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const {
	render,
	select,
	SOURCE,
	LUA_OUTPUT,
	AHK_OUTPUT
} = require('../codegen/hotstrings/codegen-insertion-policy.cjs');

const ROOT = repoPaths.REPO_ROOT;
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
const driver = (tree, rel) => read(repoPaths.rel(tree, rel));

const source = JSON.parse(read(SOURCE));
const data = select(source);
const outputs = render(source);
assert.equal(read(LUA_OUTPUT), outputs.lua, 'the Lua projection is stale: npm run gen');
assert.equal(
	read(AHK_OUTPUT),
	'\ufeff' + outputs.ahk,
	'the AutoHotkey projection is stale: npm run gen'
);

// 1. A malformed source never reaches a driver.
const broken = (change) => {
	const copy = structuredClone(source);
	change(copy);
	return () => select(copy);
};
const host = (copy, id) => copy.hosts.find((entry) => entry.id === id);
assert.throws(
	broken((c) => (host(c, 'whatsapp').typed_break = 'return')),
	/whatsapp: invalid typed_break "return"/
);
assert.throws(
	broken((c) => (host(c, 'slack').line_breaks = 'send')),
	/slack: invalid line_breaks "send"/
);
assert.throws(
	broken((c) => host(c, 'slack').windows.push('WHATSAPP.EXE')),
	/declared twice/
);
assert.throws(
	broken((c) => (host(c, 'messages').evidence = [])),
	/names no evidence/
);
assert.throws(
	broken((c) => (c.key_delay_ms = 0)),
	/key_delay_ms/
);
assert.throws(
	broken((c) => (host(c, 'things').paste_above.macos = -1)),
	/things: invalid paste_above/
);

// 2. What the maintainer asked for.
const REQUIRED = {
	whatsapp: { windows: 'whatsapp.root.exe', macos: 'net.whatsapp.whatsapp', linux: 'zapzap' },
	messages: { macos: 'com.apple.mobilesms' },
	things: { macos: 'com.culturedcode.thingsmac' }
};
for (const [id, identities] of Object.entries(REQUIRED)) {
	const entry = data.hosts.find((item) => item.id === id);
	assert.ok(entry, `insertion_policy.json lost ${id}`);
	assert.equal(entry.paced, true, `${id} loses fast keys`);
	for (const [platform, identity] of Object.entries(identities))
		assert.ok(entry[platform].includes(identity), `${id} lost its ${platform} identity`);
}
for (const entry of data.hosts.filter((item) => item.line_breaks === 'soft')) {
	const chord = entry.typed_break ?? data.default.typed_break;
	for (const value of typeof chord === 'string' ? [chord] : Object.values(chord))
		assert.notEqual(value, 'enter', `${entry.id}: Enter sends the message there`);
}

// 3. The vectors and the drivers.
const vectors = JSON.parse(
	read(repoPaths.rel('hotstrings', 'tests/common/unit/insertion_policy_vectors.json'))
).vectors;
for (const platform of ['windows', 'macos', 'linux']) {
	const apps = vectors.filter((v) => v.platform === platform).map((v) => v.app.toLowerCase());
	for (const entry of data.hosts) {
		if (['discord', 'teams', 'signal'].includes(entry.id) || entry[platform].length === 0) continue;
		assert.ok(
			entry[platform].some((identity) => apps.some((app) => app.includes(identity))),
			`no ${platform} vector exercises ${entry.id}`
		);
	}
}
assert.match(driver('ergoptia.linux', 'ergopti_hotstrings.lua'), /injector\.set_insertion_rule\(/);
assert.match(
	driver('ergoptia.linux', 'hotstrings/engine/word_reset.lua'),
	/InsertionPolicy\.shipped\("linux"\)/
);
assert.match(
	driver('ergoptia.macos', 'platform/input/text_sender.lua'),
	/InsertionPolicy\.shipped\("macos"\)/
);
assert.match(
	driver('ergoptia.windows', 'hotstrings/engine/matcher/dispatch.ahk'),
	/HSE_TERMINAL_INPUT_EXES := InsertionPolicyProcesses\("terminal"\)/
);
assert.match(
	driver('ergoptia.windows', 'hotstrings/engine/matcher/dispatch.ahk'),
	/HSE_InsertionSteps\(/
);
assert.match(
	driver('ergoptia.windows', 'platform/input/text_sender.ahk'),
	/InsertionPolicyPlanText\(/
);

console.log(`[OK] insertion policy: ${data.hosts.length} hosts, one source for the three drivers.`);
