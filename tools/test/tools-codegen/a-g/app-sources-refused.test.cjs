// tools/test/tools-codegen/a-g/app-sources-refused.test.cjs

/**
 * ==============================================================================
 * MODULE: Application Data From A Bad Source
 * DESCRIPTION:
 * Runs the generators of the masking limits and of the macOS icon on a source they
 * must refuse: one line says why, and no file is written.
 *
 * ROOT CAUSE ENCODED:
 * Both write a file the application trusts without reading it again. A mask of no
 * length, or an icon of another size, would only be seen on a user's computer.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');

const repoPaths = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');

test('limits that would switch the masking off stop the command', () => {
	const source = repoPaths.abs('ergoptia.shared', 'diagnostics', 'data', 'redaction.json');
	const run = load('app/codegen-sent-secret-limits.cjs', {
		main: true,
		files: {
			[source]: JSON.stringify({
				secret_placeholder: '<gone>',
				sent_secrets: { min_piece: 0, long_piece: 17, min_whole: 3, max_text: 400 }
			})
		}
	});
	assert.equal(run.exit, 1);
	assert.deepEqual(run.errors, [
		'[ERROR] redaction.json: sent_secrets.min_piece must be a positive whole number'
	]);
	assert.deepEqual([run.logs, run.writes.size], [[], 0]);
});

test('an icon drawn at another size is not written', async () => {
	for (const [width, height] of [
		[1024, 512],
		[512, 1024]
	]) {
		const picture = {
			ensureAlpha: () => picture,
			png: () => picture,
			raw: () => picture,
			toBuffer: async (options) =>
				options?.resolveWithObject
					? { data: Buffer.alloc(0), info: { width, height } }
					: Buffer.alloc(0)
		};
		const run = load('app/codegen-macos-app-icon.cjs', {
			modules: { sharp: () => picture },
			expose: ['main']
		});
		await assert.rejects(run.internals.main(), {
			message: `rendered ${width}x${height}, expected 1024`
		});
		assert.equal(run.writes.size, 0);
	}
});

test('more characters than chords a hand can make are refused, never given one twice', () => {
	const { table } = require(repoPaths.abs('tools.codegen', 'touch-keyboard', 'chords.cjs'));
	const refused = { message: 'more characters than chords' };
	const characters = (many) =>
		Array.from({ length: many }, (_, i) => String.fromCodePoint(0x4e00 + i));
	// Eight fingers make 255 chords, and no hand makes them all.
	assert.throws(() => table(characters(2 ** 8 - 1)), refused);
	const accepts = (many) => {
		try {
			return table(characters(many)).length === many;
		} catch (error) {
			assert.equal(error.message, refused.message);
			return false;
		}
	};
	let most = 1;
	while (accepts(most + 1)) most++;
	const given = table(characters(most)).map(({ fingers }) => fingers);
	assert.equal(new Set(given).size, most);
});
