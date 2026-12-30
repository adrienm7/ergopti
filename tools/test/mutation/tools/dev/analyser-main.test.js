// tools/test/mutation/tools/dev/analyser-main.test.js

/**
 * ==============================================================================
 * MODULE: Analyser Fidelity Check Entry and KLAnext Tests
 * DESCRIPTION:
 * The tool's scorer loading, the choice of analysers from the command line and
 * the KLAnext comparison: downloads, layout variants, gaps and failures.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { analyserWorld, digest, libraryLayout } from '../lib/analyser-world.js';

const REFERENCE = '/repo-tool-reference';
const SKIPPED = {
	oxeylyzer: 'Oxeylyzer: skipped (needs --oxeylyzer=<exe> --oxeylyzer-data=<dir>)',
	genkey: 'genkey: skipped (needs --genkey=<exe> --genkey-data=<its source folder>)',
	keygen: 'keygen: skipped (needs --keygen=<exe> --keygen-data=<its source folder>)',
	carpalx: 'carpalx: skipped (needs --perl=<exe> --carpalx-data=<its source folder>)',
	dariogoetz:
		'Keyboard Layout Optimizer: skipped (needs --klo=<evaluate exe> --klo-data=<its source folder>)',
	cyanophage:
		'Cyanophage optimiser: skipped (needs --cyanophage=<folder with its optimiser.js and worker.js>)',
	keycraft: 'keycraft: skipped (needs --keycraft=<exe> --keycraft-data=<its source folder>)',
	cmini: 'cmini: skipped (needs --python=<exe> --cmini-data=<its source folder>)',
	a200: 'a200: skipped (needs --python=<exe> --a200-data=<its app folder>)'
};

/** A response of the fake network. */
const respond =
	(statusCode, body, headers = {}) =>
	(done) => {
		const handlers = {};
		const response = {
			statusCode,
			headers,
			resumed: false,
			resume() {
				this.resumed = true;
			},
			on: (event, handler) => (handlers[event] = handler)
		};
		done(response);
		if (handlers.data) {
			const bytes = Buffer.from(body);
			handlers.data(bytes.subarray(0, 2));
			handlers.data(bytes.subarray(2));
			handlers.end();
		}
		return response;
	};

const reference = {
	columns: ['overall', 'a', 'b'],
	presets: { 'my preset': { qwerty: [10, 1, 2], dvorak: [20, 3, 4] }, two: { qwerty: [40, 5, 6] } },
	definitions: {
		qwerty: [
			['KeyA', 0, 'q'],
			['KeyB', 1, null]
		]
	}
};

/** A KLAnext world; `answers` are the responses in order. */
function klanext(argv, answers, extra = {}) {
	const responses = [];
	const world = analyserWorld({
		argv,
		score: ([, layout]) => (layout.rows.KeyA[0] === 'q' ? 12 : 11),
		parts: () => ({ a: 1.5, b: 2.25 }),
		files: {},
		get: (url, done) => {
			const request = {
				handlers: {},
				on: (event, handler) => (request.handlers[event] = handler),
				destroy: (error) => request.handlers.error(error)
			};
			const answer = answers.shift();
			if (answer === 'timeout') setImmediate(() => request.handlers.timeout());
			else if (answer === 'error') setImmediate(() => request.handlers.error(new Error('reset')));
			else setImmediate(() => responses.push(answer(done)));
			return request;
		},
		...extra
	});
	const path = repoPaths.abs('tools', 'dev', 'measure', 'klanext-reference.json');
	world.files.set(path, JSON.stringify(reference));
	world.responses = responses;
	world.referencePath = path;
	return world;
}

test('the engine scripts are loaded in order into one context', async () => {
	const world = analyserWorld({ argv: ['--analyser=none'] });
	await world.run();
	assert.deepEqual(
		world.of('script'),
		['_generated/analysis_data.js', 'analysis_engine.js', 'analyser_scores.js'].map((f) => [
			`text of /ui/layout_analysis/${f}`,
			f
		])
	);
	assert.deepEqual(world.out, []);
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.exits, []);
});

test('each analyser without its tool says what it needs', async () => {
	for (const [id, message] of Object.entries(SKIPPED)) {
		const world = analyserWorld({ argv: [`--analyser=${id}`] });
		await world.run();
		assert.deepEqual(world.out, [message], id);
		assert.deepEqual(world.err, [], id);
	}
});

test('without --analyser every comparison is attempted, in order', async () => {
	const world = klanext(
		[],
		[1, 2].map(() => respond(200, 'some text'))
	);
	await world.run();
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.out.slice(-9), Object.values(SKIPPED));
	assert.match(world.out[0], /^KLAnext: 3 points/);
});

test('one missing option of a pair is enough to skip', async () => {
	const pairs = {
		oxeylyzer: ['--oxeylyzer=x', '--oxeylyzer-data=y'],
		genkey: ['--genkey=x', '--genkey-data=y'],
		keygen: ['--keygen=x', '--keygen-data=y'],
		carpalx: ['--perl=x', '--carpalx-data=y'],
		dariogoetz: ['--klo=x', '--klo-data=y'],
		keycraft: ['--keycraft=x', '--keycraft-data=y'],
		cmini: ['--python=x', '--cmini-data=y'],
		a200: ['--python=x', '--a200-data=y']
	};
	for (const [id, pair] of Object.entries(pairs))
		for (const one of pair) {
			const world = analyserWorld({ argv: [`--analyser=${id}`, one] });
			await world.run();
			assert.deepEqual(world.out, [SKIPPED[id]], one);
			assert.deepEqual(world.err, [], one);
		}
});

const VERBOSE = [
	'  my preset              qwerty           KLAnext 10 1 2 | library 11.00 1.50 2.25 | defined 12.00 1.50 2.25',
	'  my preset              dvorak           KLAnext 20 3 4 | library 11.00 1.50 2.25 | defined 11.00 1.50 2.25',
	'  two                    qwerty           KLAnext 40 5 6 | library 11.00 1.50 2.25 | defined 12.00 1.50 2.25'
];
const REPORT = [
	'KLAnext: 3 points (2 presets)',
	'  library layouts, overall: mean |gap| 42.500 %, max 72.500 %',
	'  library layouts, every column: mean |gap| 5.583, max 29.000',
	"  KLAnext's layout definitions, every column: mean |gap| 5.5833, max 28.0000",
	"KLAnext, its layout definitions, per metric (ours − theirs, in the tool's unit):",
	'  overall                  3 points, mean |gap| 13.0000, max 28.0000',
	'  a                        3 points, mean |gap| 1.8333, max 3.5000',
	'  b                        3 points, mean |gap| 1.9167, max 3.7500',
	"KLAnext, our library layouts, per metric (ours − theirs, in the tool's unit):",
	'  overall                  3 points, mean |gap| 13.000, max 29.000',
	'  a                        3 points, mean |gap| 1.833, max 3.500',
	'  b                        3 points, mean |gap| 1.917, max 3.750'
];

test('KLAnext downloads each preset and prints the gaps of both variants', async () => {
	const world = klanext(
		['--analyser=klanext'],
		[1, 2].map(() => respond(200, 'some text'))
	);
	await world.run();
	assert.deepEqual(world.err, []);
	assert.deepEqual(world.out, REPORT);
	assert.deepEqual(world.of('get'), [
		['https://klanext.keyboard-design.com/corpus/my%20preset.txt', { timeout: 30000 }],
		['https://klanext.keyboard-design.com/corpus/two.txt', { timeout: 30000 }]
	]);
	assert.deepEqual(world.of('read').at(-1), [world.referencePath, 'utf8']);
	const scores = world.of('score');
	assert.equal(scores.length, 6);
	assert.deepEqual(scores[0], [
		'klanext',
		libraryLayout('qwerty'),
		{ prepared: { text: 'some text' } },
		{ keyboard: 'ansi' }
	]);
	// The definitions move « q » to KeyA, clearing where it was, and empty KeyB's Shift.
	assert.deepEqual(scores[1][1].rows, {
		KeyQ: [null, 'Q'],
		KeyW: ['w', 'W'],
		KeyA: ['q', 'A'],
		KeyB: ['b', null],
		Space: [' ']
	});
});

test('--verbose adds one line per point', async () => {
	const world = klanext(
		['--analyser=klanext', '--verbose'],
		[1, 2].map(() => respond(200, 'some text'))
	);
	await world.run();
	assert.deepEqual(world.out, [...VERBOSE, ...REPORT]);
});

test('redirects are followed, relative ones against the first address', async () => {
	const moved = respond(302, '', { location: '/elsewhere/x.txt' });
	const world = klanext(
		['--analyser=klanext'],
		[moved, respond(200, 'some text'), respond(200, 'other')]
	);
	await world.run();
	assert.deepEqual(world.out, REPORT);
	assert.equal(world.of('get')[1][0], 'https://klanext.keyboard-design.com/elsewhere/x.txt');
	assert.equal(world.responses[0].resumed, true);
});

test('a failed download exits 1 with its reason', async () => {
	const url = 'https://klanext.keyboard-design.com/corpus/my%20preset.txt';
	for (const [answer, reason] of [
		[respond(404, ''), `${url}: HTTP 404`],
		[respond(302, ''), `${url}: HTTP 302`],
		[respond(299, '', { location: '/x' }), `${url}: HTTP 299`],
		[respond(400, '', { location: '/x' }), `${url}: HTTP 400`],
		['timeout', `${url}: timed out`],
		['error', 'reset']
	]) {
		const world = klanext(['--analyser=klanext'], [answer]);
		await world.run();
		assert.deepEqual(world.err, [`verify-analyser-scores: ${reason}`]);
		assert.deepEqual(world.exits, [1]);
		assert.deepEqual(world.out, []);
		if (typeof answer === 'function') assert.equal(world.responses[0].resumed, true);
	}
});

test('a layout the library lacks and a gap that is no number fail', async () => {
	const lacking = klanext(['--analyser=klanext'], [respond(200, 'text')], { layouts: () => [] });
	await lacking.run();
	assert.deepEqual(lacking.err, ['verify-analyser-scores: no library layout qwerty']);
	const nan = klanext(['--analyser=klanext'], [respond(200, 'text')], { parts: () => ({ a: 1 }) });
	await nan.run();
	assert.deepEqual(nan.err, ['verify-analyser-scores: b: not a number (ours undefined, theirs 2)']);
	const text = klanext(['--analyser=klanext'], [respond(200, 'text')], {
		score: () => Number.NaN
	});
	await text.run();
	assert.deepEqual(text.err, [
		'verify-analyser-scores: overall: not a number (ours NaN, theirs 10)'
	]);
});

test('the first redirect status is followed too', async () => {
	const moved = respond(300, '', { location: '/elsewhere/x.txt' });
	const world = klanext(
		['--analyser=klanext'],
		[moved, respond(200, 'some text'), respond(200, 'other')]
	);
	await world.run();
	assert.deepEqual(world.out, REPORT);
});

test('a KLAnext move that names no character only empties its own key', async () => {
	const world = klanext(
		['--analyser=klanext'],
		[1, 2].map(() => respond(200, 'text'))
	);
	const definitions = {
		qwerty: [
			['KeyA', 0, 'q'],
			['KeyB', 1]
		]
	};
	world.files.set(world.referencePath, JSON.stringify({ ...reference, definitions }));
	await world.run();
	assert.deepEqual(world.err, []);
	assert.match(world.out[0], /^KLAnext: 3 points/);
});
