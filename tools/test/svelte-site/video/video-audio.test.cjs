// tools/test/svelte-site/video/video-audio.test.cjs

/**
 * ==============================================================================
 * MODULE: Video Audio Synthesis Test
 * DESCRIPTION:
 * make-audio.mjs on a short timeline: the WAV layout, the soundtrack's length
 * and, sample for sample, what it synthesizes.
 *
 * FEATURES & RATIONALE:
 * 1. The film must re-render identically, so each file's digest is pinned. A
 *    deliberate change of the sound updates the digests here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createHash } = require('node:crypto');
const h = require('../support/video-harness.cjs');

const RATE = 44100;
// Scenes on both sides of every intensity threshold, one kept out of the film.
const line = {
	fps: 30,
	transitionFrames: 15,
	scenes: [
		{ id: 'hook', seconds: 3 },
		{ id: 'menu', seconds: 2.5, film: false },
		{ id: 'ai-local', seconds: 4 },
		{ id: 'menu', seconds: 2 },
		{ id: 'real', seconds: 2 }
	]
};

/** Runs the script over a timeline and returns what it wrote. */
async function synthesise(timeline) {
	const files = new Map();
	const made = [];
	const out = [];
	await h.load('scripts/make-audio.mjs', {
		script: true,
		globals: { console: { log: (m) => out.push(m) } },
		stubs: {
			'./repo-paths.mjs': { repoPaths: { abs: (id) => `/r/${id}` } },
			'node:fs': {
				readFileSync: (file, encoding) => {
					assert.deepEqual([file, encoding], ['/r/video/catalog/common/timeline.json', 'utf-8']);
					return JSON.stringify(timeline);
				},
				mkdirSync: (dir, o) => made.push([dir, o.recursive]),
				writeFileSync: (file, buffer) => files.set(file, buffer)
			}
		}
	});
	return { files, made, out };
}

const DIGESTS = {
	key: 'c72ab249361932804eef9e543b5638aa318c359581e938954c00de3136cdab98',
	pop: '17a3cc69a8624e3c52f7293b0dd4683826484db8cee89ffec2d1f49550486d6a',
	whoosh: 'b0c9143b5e8beb7ecabbd472e30ccee29b0f4598a3c3765cbf7c370e9ecfdfd3',
	thock: 'c88a8c0c9f1da000433042b04b72617328a4db0427f6f3348a441f127a6bd6a3',
	chime: '92ad8742958f451ae7db74e65291ff0d04883bb3e7c458780045c181f335f26e',
	soundtrack: 'acb8443e67e4b9d667ad17a488cf04e3a79c35c975f4cbfbcf3f41e1b8907a4e'
};
// A film opening at full intensity: the drums play from the first sample.
const LOUD_OPENING = 'b1c6337b148206be1f35de0bfe426423cf35b460306368df050bd2870450dea9';
// Lengths in seconds of the interface sounds.
const LENGTHS = { key: 0.06, pop: 0.18, whoosh: 0.7, thock: 0.22, chime: 1.6 };

async function main() {
	const { files, made, out } = await synthesise(line);
	assert.deepEqual(made, [['/r/video/public/audio', true]]);
	assert.deepEqual(
		[...files.keys()],
		Object.keys(DIGESTS).map((name) => `/r/video/public/audio/${name}.wav`)
	);
	// Four film scenes, three transitions of half a second, two seconds of tail.
	const seconds = 3 + 4 + 2 + 2 - 3 * 0.5 + 2;
	assert.deepEqual(out, [
		`make-audio: soundtrack ${seconds.toFixed(1)} s and 5 interface sounds in public/audio/`
	]);
	const digests = {};
	for (const [file, buffer] of files) {
		const name = file.match(/(\w+)\.wav$/)[1];
		const frames = Math.ceil((LENGTHS[name] ?? seconds) * RATE);
		assert.equal(buffer.length, 44 + frames * 4, name);
		assert.equal(buffer.toString('latin1', 0, 4), 'RIFF');
		assert.equal(buffer.toString('latin1', 8, 16), 'WAVEfmt ');
		assert.equal(buffer.toString('latin1', 36, 40), 'data');
		assert.deepEqual(
			[4, 16, 24, 28, 40].map((at) => buffer.readUInt32LE(at)),
			[36 + frames * 4, 16, RATE, RATE * 4, frames * 4],
			name
		);
		assert.deepEqual(
			[20, 22, 32, 34].map((at) => buffer.readUInt16LE(at)),
			[1, 2, 4, 16]
		);
		digests[name] = createHash('sha256').update(buffer).digest('hex');
	}
	assert.deepEqual(digests, DIGESTS);

	const loud = await synthesise({ ...line, scenes: [{ id: 'ai-local', seconds: 1 }] });
	const soundtrack = loud.files.get('/r/video/public/audio/soundtrack.wav');
	assert.equal(createHash('sha256').update(soundtrack).digest('hex'), LOUD_OPENING);

	// A film with no scene has no soundtrack to write.
	await assert.rejects(synthesise({ ...line, scenes: [] }), TypeError);
	await assert.rejects(synthesise({ ...line, scenes: [{ id: 'nope', seconds: 1 }] }), {
		message: 'No soundtrack intensity for scene nope'
	});
}

let done = false;
process.on('exit', () => {
	if (!done) process.exitCode = 1;
});
main().then(
	() => {
		done = true;
		console.log('video audio synthesis: OK');
	},
	(error) => {
		console.error(error);
		process.exit(1);
	}
);
