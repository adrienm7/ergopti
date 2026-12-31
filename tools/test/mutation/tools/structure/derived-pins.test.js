// tools/test/mutation/tools/structure/derived-pins.test.js

/**
 * ==============================================================================
 * MODULE: Pins Computed From Several Files
 * DESCRIPTION:
 * Six pins are the identity of sources, not the hash of one file. A step that
 * moves the sources must find the very value the builders write, and nothing at
 * all when the sources no longer have the shape the builders expect.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import { FOLDER_EDITS } from '../../../../audit/structure/edits.cjs';
import { deriveAll, followDerived } from '../../../../audit/structure/derive.cjs';
import {
	FILES,
	GO,
	MENU,
	OWNER,
	OWNER_FOLDER,
	PINS,
	RELAY,
	RELAY_FOLDER,
	REMAP,
	PROBES,
	ownerManifest,
	relayPin
} from '../lib/structure-pins.cjs';
import { plant } from '../lib/structure-tree.cjs';

const pinsOf = (repo) => deriveAll({ root: repo.root });

test('each derivation gives the value its builder writes', (t) => {
	const repo = plant(t, FILES);
	assert.deepEqual(deriveAll({ root: repo.root, pinned: true }), PINS);
});

test('sources that change places are listed again as their builder orders them', (t) => {
	const repo = plant(t, FILES);
	const moves = new Map(
		Object.keys(FILES)
			.filter((file) => file.startsWith(`${OWNER_FOLDER}/`))
			.map((file) => [file, `zz/${file}`])
	);
	const before = pinsOf(repo);
	for (const [from, to] of moves) repo.write(to, FILES[from]);
	fs.rmSync(repo.at(OWNER_FOLDER), { recursive: true });
	const text = (file) => FILES[file].replaceAll(OWNER_FOLDER, `zz/${OWNER_FOLDER}`);
	const builder = FILES[OWNER.source].replace('"native', '"zz\\native');
	repo.write(OWNER.source, builder);
	repo.write(OWNER.holder, text(OWNER.holder));
	const listed = () => JSON.parse(repo.read(OWNER.holder)).fingerprint_files;
	const [last] = listed().slice(-1);
	assert.equal(last, OWNER.source, 'the builder is the last file by its former order');
	assert.ok(followDerived(before, { root: repo.root, moves }).includes(OWNER.holder));
	assert.equal(listed()[0], OWNER.source, 'and the first one by the new order');
	const { pin } = JSON.parse(repo.read(OWNER.holder));
	assert.notEqual(pin, PINS[OWNER.holder]);
	assert.equal(pin, pinsOf(repo)[OWNER.holder]);
});

test('the relay identity follows its sources, not its tests nor its notes', (t) => {
	const repo = plant(t, FILES);
	repo.write(`${RELAY_FOLDER}/proxyrelay/a_test.go`, 'package changed\n');
	repo.write(`${RELAY_FOLDER}/proxyrelay/README.md`, 'changed\n');
	assert.equal(pinsOf(repo)[RELAY.holder], PINS[RELAY.holder]);
	const added = { ...GO, 'cmd/ergopti-proxy-relay/extra.go': 'package main // 2\n' };
	repo.write(`${RELAY_FOLDER}/cmd/ergopti-proxy-relay/extra.go`, 'package main // 2\n');
	assert.equal(pinsOf(repo)[RELAY.holder], relayPin(added));
});

test('a menu producer without the restored row gives no value', (t) => {
	for (const lost of ['local ready = group_enabled', 'target[#target + 1] = row']) {
		const repo = plant(t, FILES);
		repo.write(MENU.source, FILES[MENU.source].replace(lost, 'gone'));
		assert.throws(() => pinsOf(repo), /personal-section-owner-counterexamples.* cannot be derived/);
	}
	// The end of an earlier row is not the end of this one.
	const repo = plant(t, FILES);
	repo.write(MENU.source, `\n\t\t\t\ttarget[#target + 1] = row${FILES[MENU.source]}`);
	assert.notEqual(pinsOf(repo)[MENU.holder], PINS[MENU.holder]);
	assert.equal(pinsOf(repo)[OWNER.holder], PINS[OWNER.holder]);
});

test('the navigation owner is refused when its list or its builder says otherwise', (t) => {
	const refused = (change) => {
		const repo = plant(t, FILES);
		change(repo);
		assert.throws(() => pinsOf(repo), /ergopti_nav_owner\.manifest\.json cannot be derived/);
	};
	refused((repo) => repo.write(OWNER.holder, ownerManifest([], PINS[OWNER.holder])));
	refused((repo) => repo.write(`${OWNER_FOLDER}/new.c`, 'int n;\n'));
	refused((repo) => repo.write(OWNER.source, 'no source folder\n'));
	const repo = plant(t, FILES);
	repo.write(`${OWNER_FOLDER}/my.cpp`, 'int n;\n');
	fs.mkdirSync(repo.at(`${OWNER_FOLDER}/folder.c`));
	assert.equal(pinsOf(repo)[OWNER.holder], PINS[OWNER.holder], 'neither a source of the owner');
});

test('the earlier builder is refused when its test no longer builds it', (t) => {
	for (const [lost, now] of [
		['previous_protected_builder', 'another_builder'],
		['"queue.h":', 'no line'],
		[', b"', ', "']
	]) {
		const repo = plant(t, FILES);
		repo.write(REMAP.holder, FILES[REMAP.holder].replace(lost, now));
		assert.throws(() => pinsOf(repo), /remap_runtime_sdk_test\.py cannot be derived/, lost);
	}
});

test('a recipe whose function is gone, or there twice, gives no value', (t) => {
	const source = FILES[PROBES.source];
	for (const text of [source.replace('_build_appleevent_pair', '_other'), source + source]) {
		const repo = plant(t, FILES);
		repo.write(PROBES.source, text);
		assert.throws(() => pinsOf(repo), /homebrew-cask\.cjs cannot be derived/);
	}
});

test('an edit names its file by its real path, whatever anchor it was written with', () => {
	assert.ok(FOLDER_EDITS.some(({ file }) => file.endsWith('/layout_editor/standalone.js')));
	for (const { file } of FOLDER_EDITS) assert.doesNotMatch(file, /[{}]/);
});
