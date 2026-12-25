// apps/ergotype/tests/web/unit/page-sound.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page Sound Tests
 * DESCRIPTION:
 * The key sounds, synthesized over a recorded Web Audio context: what each
 * theme plays, when a right or a wrong key is heard, and the one context made
 * on the first sound.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { openPage, say } = require('./page-fixture.cjs');

const REPLACE_MS = 60;
const NOW = 7;

/** A Web Audio context that writes down each sound it is asked for. */
function audioClass(made, { state = 'running', sampleRate = 22050 } = {}) {
	/** A gain or frequency, with its changes. */
	const parameter = () => {
		const changes = [];
		return {
			value: undefined,
			changes,
			setValueAtTime: (value, at) => changes.push(['set', value, at]),
			exponentialRampToValueAtTime: (value, at) => changes.push(['ramp', value, at])
		};
	};
	return class {
		constructor() {
			Object.assign(this, {
				state,
				sampleRate,
				currentTime: NOW,
				destination: { name: 'speakers' },
				buffers: [],
				sources: [],
				resumed: 0
			});
			made.push(this);
		}

		resume() {
			this.resumed += 1;
			this.state = 'running';
		}

		createBuffer(channels, length, rate) {
			const samples = new Float32Array(length);
			this.buffers.push({ channels, length, rate, samples });
			return { getChannelData: (channel) => (channel === 0 ? samples : null), samples };
		}

		node(kind, extra) {
			const node = { kind, ...extra };
			node.connect = (target) => (node.to = target);
			return node;
		}

		source(kind, extra) {
			const node = this.node(kind, extra);
			node.start = () => (node.started = true);
			node.stop = (at) => (node.stopped = at);
			this.sources.push(node);
			return node;
		}

		createGain() {
			return this.node('gain', { gain: parameter() });
		}

		createBiquadFilter() {
			return this.node('filter', { frequency: parameter() });
		}

		createBufferSource() {
			return this.source('noise', {});
		}

		createOscillator() {
			return this.source('tone', { frequency: parameter() });
		}
	};
}

/** One played sound: its path to the speakers, its length and its loudness. */
function heard(audio, source) {
	const filter = source.kind === 'noise' ? source.to : null;
	const gain = filter ? filter.to : source.to;
	assert.equal(source.started, true);
	assert.equal(gain.to, audio.destination, 'the sound reaches the speakers');
	const [[set, peak, from], [ramp, floor, until]] = gain.gain.changes;
	assert.deepEqual([set, from, ramp, floor], ['set', NOW, 'ramp', 0.0001]);
	assert.equal(until, source.stopped, 'it fades until it stops');
	if (filter) assert.equal(source.buffer.samples, audio.buffers[0].samples);
	const shaped = filter ?? source;
	return [
		source.kind,
		shaped.type,
		shaped.frequency.value,
		Number((until - NOW).toFixed(6)),
		Number(peak.toFixed(6))
	];
}

/** Everything a context played since the last call. */
const played = (audio) => audio.sources.splice(0).map((source) => heard(audio, source));

const TYPEWRITER = [
	['noise', 'bandpass', 2200, 0.03, 0.225],
	['tone', 'sine', 120, 0.06, 0.15]
];
const MECHANICAL = [['noise', 'highpass', 3000, 0.018, 0.25]];
const SOFT = [['tone', 'sine', 660, 0.02, 0.1]];
const WRONG = [['tone', 'square', 160, 0.12, 0.0875]];

/** Opens a page with a recorded audio context. */
async function openSounding(prefs, how = {}) {
	const made = [];
	const page = await openPage({
		text: 'abes.',
		prefs,
		before: (window) => (window[how.name ?? 'AudioContext'] = audioClass(made, how))
	});
	page.random = () => 0.75;
	return { page, made };
}

test('choosing a theme plays it at once, the same context each time', async () => {
	const { page, made } = await openSounding();
	page.pick('tr-sound', 'typewriter');
	assert.equal(page.saved().sound, 'typewriter');
	assert.deepEqual(played(made[0]), TYPEWRITER);
	page.pick('tr-sound', 'mechanical');
	assert.deepEqual(played(made[0]), MECHANICAL);
	page.pick('tr-sound', 'soft');
	assert.deepEqual(played(made[0]), SOFT);
	page.pick('tr-sound', 'off');
	assert.equal(page.saved().sound, 'off');
	assert.deepEqual(played(made[0]), []);
	assert.equal(made.length, 1);
	assert.equal(made[0].resumed, 0, 'a running context is left alone');
	assert.throws(() => page.pick('tr-sound', 'bell'), {
		message: 'typing trainer: no sound theme '
	});
});

test('the noise is one channel of 50 ms, between -1 and 1', async () => {
	const { page, made } = await openSounding();
	page.pick('tr-sound', 'mechanical');
	const [{ channels, length, rate, samples }] = made[0].buffers;
	assert.deepEqual([channels, length, rate], [1, 1103, 22050]);
	assert.equal(made[0].buffers.length, 1);
	assert.ok(samples.every((sample) => sample === 0.5));
});

test("a context the browser holds is resumed, by the browser's own name for it", async () => {
	const { page, made } = await openSounding({}, { state: 'suspended', name: 'webkitAudioContext' });
	page.pick('tr-sound', 'soft');
	assert.equal(made[0].resumed, 1);
	assert.deepEqual(played(made[0]), SOFT);
});

test('a browser without Web Audio types in silence', async () => {
	const page = await openPage({ text: 'ab.', prefs: { sound: 'soft', errorSound: true } });
	page.press('KeyA');
	assert.equal(page.progress()[0], 'a');
	page.press('KeyA');
	page.clock.advance(REPLACE_MS);
	assert.equal(page.text('tr-announce'), say('.announce.error', { char: 'b' }));
});

test('a right key sounds its theme, a wrong one too unless it has its own sound', async () => {
	for (const [prefs, right, wrong] of [
		[{ sound: 'off', errorSound: false }, [], []],
		[{ sound: 'soft', errorSound: false }, SOFT, SOFT],
		[{ sound: 'soft', errorSound: true }, SOFT, WRONG],
		[{ sound: 'off', errorSound: true }, [], WRONG]
	]) {
		const { page, made } = await openSounding(prefs);
		const sounds = () => (made.length ? played(made[0]) : []);
		page.press('KeyA');
		assert.deepEqual(sounds(), right, `right: ${JSON.stringify(prefs)}`);
		page.press('KeyA');
		assert.deepEqual(sounds(), [], 'a wrong key waits for its replacement');
		page.clock.advance(REPLACE_MS);
		assert.deepEqual(sounds(), wrong, `wrong: ${JSON.stringify(prefs)}`);
	}
});
