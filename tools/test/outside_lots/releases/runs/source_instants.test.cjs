// tools/test/outside_lots/releases/runs/source_instants.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Sources Instants Test
 * DESCRIPTION:
 * The build of the Lua modules and the run of the Nix package, when something moves
 * between two of their steps: the next program is not started on it, and what is read
 * is read by pieces that never go past what was announced.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {
	altered,
	changingOnce,
	linux,
	moving,
	planting,
	program,
	whenTouched
} = require('../../support/native_run_world.cjs');
const lua = require('../../support/lua_provider_world.cjs');
const nix = require('../../support/nix_package_world.cjs');

const REFUSAL = { message: 'Nix native admission refused' };
const PIECE = 64 * 1024;

/** Runs a case in a folder of its own. */
async function inFolder(act) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-instants-'));
	try {
		await act(folder);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

/** Runs a case with another answer for each piece read, given the length asked for. */
function readingPieces(answer, act) {
	const { readSync } = fs;
	fs.readSync = (descriptor, chunk, start, length, offset) =>
		answer(length, readSync(descriptor, chunk, start, length, offset));
	try {
		return act();
	} finally {
		fs.readSync = readSync;
	}
}

lua.linux('modules asked for too late make no folder', async () => {
	let made = 0;
	const late = () => {
		throw new Error('late');
	};
	await whenTouched(
		'mkdirSync',
		(place) => place.endsWith('lua54-native-provider'),
		() => (made += 1),
		() => lua.refuses({ options: { current: late } }, undefined, 'late')
	);
	assert.equal(made, 0);
});

lua.linux('a tool that moves once all are known clones nothing', async () => {
	const seen = {};
	await whenTouched(
		'readFileSync',
		(place) => place.endsWith('/tools/lua5.4'),
		(time) => time === 1 && fs.appendFileSync(path.join(seen.world.tools, 'git'), 'more'),
		() => lua.refuses({ before: (world) => void (seen.world = world) })
	);
	assert.deepEqual(seen.world.started, []);
});

linux('a source that moves between two programs stops the Nix run before the second', () => {
	const seen = {};
	return moving(nix.INPUTS[0], (other) =>
		whenTouched(
			'writeFileSync',
			(place) => place.endsWith('/SOURCE.json'),
			() => (other.file = altered(nix.INPUTS[0], seen.world)),
			() =>
				nix.refuses(
					'cli-version',
					{
						prepare: (world) => void (seen.world = world),
						act: ({ started }) => assert.equal(nix.stepOf(started.at(-1)), 'inventory')
					},
					nix.observed('cli-version', 'execution_source_fence', {
						status: 'unknown',
						signal: 'unknown',
						owner: 'unknown'
					})
				)
		)
	);
});

linux('a file planted where the Nix run writes is not taken for its own', async () => {
	const nothing = { act: ({ started }) => assert.deepEqual(started, []) };
	await planting(
		(place) => place.endsWith(`/execution-source/${nix.INPUTS[0]}`),
		() => nix.refuses('execution-source', nothing)
	);
	await planting(
		(place) => /ergopti-nix-native-/.test(place) && place.endsWith('nix.conf'),
		() => nix.refuses('workspace', nothing)
	);
});

linux('a list read as the time ends is not given', () =>
	inFolder((folder) => {
		const { readGitInventory } = require(nix.RUNNER);
		const spooled = path.join(folder, 'spool');
		fs.writeFileSync(spooled, 'one\0', { mode: 0o600 });
		const { dev, ino, uid } = fs.lstatSync(spooled, { bigint: true });
		const receipt = { dev: String(dev), ino: String(ino), uid: String(uid) };
		let looks = 0;
		const late = () => {
			looks += 1;
			if (looks === 2) throw new Error('late');
		};
		assert.throws(() => readGitInventory(spooled, receipt, late), { message: 'late' });
		assert.equal(looks, 2);
	})
);

linux('an owner of programs that moves as it is loaded is refused', () =>
	changingOnce(nix.NODE_OWNER, () => {
		const kept = require.cache[nix.RUNNER];
		delete require.cache[nix.RUNNER];
		try {
			assert.throws(() => require(nix.RUNNER), REFUSAL);
		} finally {
			require.cache[nix.RUNNER] = kept;
		}
	})
);

linux('a program is read by pieces, and none is longer than what is left of it', () =>
	inFolder((folder) => {
		const { nativeExecutableHash } = require(nix.RUNNER);
		const file = program(folder, 'nix');
		fs.truncateSync(file, PIECE + 1);
		const more = (length, count) => (length === 1 ? 2 : count);
		assert.throws(() => readingPieces(more, () => nativeExecutableHash(file)), REFUSAL);
	})
);

linux('a list is asked for exactly what is left of it', () =>
	inFolder((folder) => {
		const { readGitInventory } = require(nix.RUNNER);
		const spooled = path.join(folder, 'spool');
		fs.writeFileSync(spooled, `${'x'.repeat(PIECE)}\0`, { mode: 0o600 });
		const { dev, ino, uid } = fs.lstatSync(spooled, { bigint: true });
		const receipt = { dev: String(dev), ino: String(ino), uid: String(uid) };
		const asked = [];
		const note = (length, count) => {
			asked.push(length);
			return count;
		};
		const names = readingPieces(note, () => readGitInventory(spooled, receipt, () => {}));
		assert.deepEqual([names, asked], [['x'.repeat(PIECE)], [PIECE, 1]]);
	})
);
