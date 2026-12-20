// tools/test/test-video-captions.cjs

/**
 * ==============================================================================
 * MODULE: Promotional Film Captions Gate
 * DESCRIPTION:
 * Holds the film's captions to what the site's player needs: one caption per
 * film scene in every language, cues that follow the Promo composition's
 * timing, French that is impersonal (no « vous » or « tu ») with its spaced
 * high punctuation, and generated WebVTT files and transcript that match their
 * catalogs. The timing and parsing helpers are checked on fixed inputs, so a
 * wrong cue fails here and not in a viewer's player.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');
const { frenchPunctuationDefect } = require('./lib/menu-row-text.cjs');
const { secondPersonWord: secondPerson } = require('./lib/french-impersonal.cjs');

const GENERATOR = repoPaths.abs('tools.codegen', 'codegen-video-captions.cjs');

// The detectors catch what they exist for, and pass clean text.
assert.equal(secondPerson('Tapez vos raccourcis'), 'tapez');
assert.equal(secondPerson('Ouvrir vos raccourcis'), 'vos');
assert.equal(secondPerson('Tu écris moins'), 'tu');
assert.equal(secondPerson('Réessayez.'), 'réessayez');
assert.equal(secondPerson('Taper moins, écrire plus.'), '');
assert.equal(secondPerson('Une touche, toute la ligne.'), '');
assert.ok(frenchPunctuationDefect('Raccourcis: un seul'));

// The cue timing is the Promo composition's: TransitionSeries overlaps each
// scene with the next by one transition, the last scene ends the film.
const { cues, timestamp } = require(GENERATOR);
assert.deepEqual(
	cues({
		fps: 30,
		transitionFrames: 15,
		scenes: [
			{ id: 'a', seconds: 2 },
			{ id: 'b', seconds: 1, film: false },
			{ id: 'c', seconds: 3 }
		]
	}),
	[
		{ id: 'a', start: 0, end: 45 },
		{ id: 'c', start: 45, end: 135 }
	]
);
assert.equal(timestamp(135, 30), '00:00:04.500');
assert.equal(timestamp(30 * 3725, 30), '01:02:05.000');

// The generated files match their catalogs (the generator also refuses a film
// scene without a caption and a caption for no film scene).
const check = spawnSync(process.execPath, [GENERATOR, '--check'], {
	cwd: repoPaths.REPO_ROOT,
	encoding: 'utf8'
});
assert.equal(check.status, 0, `${check.stderr}${check.stdout}`);

// Every language reads the same scenes, filled with the current names.
const transcript = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('site.routes', products.name('app', 'route'), 'film-captions.json'),
		'utf8'
	)
);
assert.deepEqual(Object.keys(transcript).sort(), ['en', 'fr']);
assert.equal(transcript.en.length, transcript.fr.length);
const app = products.name('app', 'display');
for (const [code, lines] of Object.entries(transcript)) {
	assert.ok(lines[0].includes(app), `${code}: the first caption names ${app}`);
	for (const line of lines) assert.doesNotMatch(line, /\{@?\w+\}/, `${code}: unfilled ${line}`);
}
for (const line of transcript.fr) {
	assert.equal(secondPerson(line), '', `French caption addresses the viewer: ${line}`);
	assert.equal(frenchPunctuationDefect(line), '', `French caption punctuation: ${line}`);
}
for (const code of Object.keys(transcript)) {
	const vtt = fs.readFileSync(repoPaths.abs('site_media', 'film', `captions.${code}.vtt`), 'utf8');
	assert.match(vtt, /^WEBVTT\n/);
	assert.equal((vtt.match(/ --> /g) || []).length, transcript[code].length);
}
console.log(`film captions: ok (${transcript.en.length} cues, en and fr)`);
