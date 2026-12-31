// tools/test/mutation/tools/build/gen-tap-hold-android-data.test.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Android Data Generator Tests
 * DESCRIPTION:
 * Runs gen-tap-hold-android-data.cjs ({tools.build}) on the shared files with other
 * layers: the file it writes, what each kind of layer key becomes, and the layers it
 * refuses to write.
 *
 * ROOT CAUSE ENCODED:
 * The keyboard of the phone reads this file and nothing else. A layer key it cannot
 * send, or a layer file with errors, must stop the generation, not reach the phone.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import Layers from '../../../../lib/layouts/keymap-layers.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { load } from '../lib/load-source.js';

const SCRIPT = repoPaths.rel('tools.build', 'generators/gen-tap-hold-android-data.cjs');

/** Loads the generator; `resolved` answers the reading of the recommended layers. */
function generator({ resolved, main = false, preset } = {}) {
	const written = [];
	const asked = [];
	const real = load(repoPaths.rel('tools.build', 'site/gen-tap-hold-web-data.cjs'), {
		fakes: { fs }
	});
	const { exports } = load(SCRIPT, {
		main,
		fakes: {
			fs: {
				...fs,
				mkdirSync: (folder, options) => written.push([folder, options.recursive]),
				writeFileSync: (file, text) => written.push([file, text])
			},
			'../../lib/layouts/keymap-layers.cjs': {
				...Layers,
				loadLayers: (text, platform, context) => {
					asked.push(platform);
					return resolved ?? Layers.loadLayers(text, platform, context);
				}
			},
			'../site/gen-tap-hold-web-data.cjs': {
				...real.exports,
				collect: () => ({ ...real.exports.collect(), ...(preset && { preset }) })
			}
		}
	});
	return { ...exports, written, asked };
}

const layer = (bindings) => ({ ok: true, layers: { nav: bindings } });
const send = (chords, more) => ({ kind: 'keystroke', chords, ...more });
/** The entries of one table of the Java class. */
const table = (java, name) =>
	java
		.split(`String[] ${name} = {\n`)[1]
		.split('\n\t};')[0]
		.split('\n')
		.map((line) => JSON.parse(line.trim().replace(/,$/, '')));

test('the command writes the class whole, in the folder it creates', () => {
	const { OUT, render, written, asked } = generator({ main: true });
	assert.deepEqual(written, [
		[path.dirname(OUT), true],
		[OUT, render()]
	]);
	assert.equal(fs.readFileSync(OUT, 'utf8'), render(), 'the committed file is the generated one');
	assert.deepEqual([...new Set(asked)], ['linux'], 'Android shares the shortcuts of Linux');
	assert.deepEqual(generator().written, [], 'reading the module writes nothing');
});

test('each layer key says what to send, a count, or nothing', () => {
	const resolved = layer({
		KeyA: send([{ mods: ['ctrl', 'shift'], key: 'Left' }], { repeatable: true }),
		KeyB: send([
			{ mods: [], key: 'Home' },
			{ mods: ['shift'], key: 'End' }
		]),
		KeyC: send([{ mods: ['meta'], key: 'Up' }]),
		KeyD: { kind: 'repeat_count', count: 4 },
		WheelUp: { kind: 'other' }
	});
	assert.deepEqual(table(generator({ resolved }).render(), 'LAYERS'), [
		'nav KeyA ctrl+shift+Left*',
		'nav KeyB Home,shift+End',
		'nav KeyC -',
		'nav KeyD #4'
	]);
});

test('a layer key the phone cannot send, or a layer with errors, stops the generation', () => {
	const other = layer({ KeyA: { kind: 'text', text: 'a' } });
	assert.throws(() => generator({ resolved: other }).render(), {
		message: 'layer key KeyA: text is not sent'
	});
	const errors = Layers.loadLayers('[nav]\nKeyA = 5\n', 'linux', Layers.loadContext());
	assert.equal(errors.ok, false);
	assert.throws(() => generator({ resolved: errors }).render(), {
		message: errors.errors.map(Layers.errorSignature).join(', ')
	});
});

test('a missing role of a preset key keeps its place', () => {
	const preset = { a: { tap: 't' }, b: { hold: 'h' }, c: { hold_layer: 'nav' } };
	assert.deepEqual(table(generator({ preset }).render(), 'PRESET'), ['a t  ', 'b  h ', 'c   nav']);
});
