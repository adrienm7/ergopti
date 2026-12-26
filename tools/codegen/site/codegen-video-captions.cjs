// tools/codegen/site/codegen-video-captions.cjs

/**
 * ==============================================================================
 * MODULE: Promotional Film Captions Generator
 * DESCRIPTION:
 * Projects the film's captions (the video app's caption catalog of each
 * language, one caption per scene) onto the film's own timeline: the WebVTT
 * files the site's player loads (WCAG 1.2.2) and the transcript the page
 * shows beside it (WCAG 1.2.1). The
 * timing is the Promo composition's: the film scenes in order, each starting
 * one transition before the previous one ends.
 *
 * FEATURES & RATIONALE:
 * 1. One source: the captions are written once per language; the site never
 *    types them, and a retimed scene retimes its cue.
 * 2. Fail fast: a film scene without a caption, a caption for no film scene or
 *    a typed product name stops the run.
 * 3. Product names come from manifest/products.json ({@app}).
 * USAGE:  npm run gen, or node this file [--check]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const products = require('../../lib/product/products.cjs');

/** The caption languages: catalog folder and site language code. */
const LANGUAGES = Object.freeze([
	{ folder: 'english', code: 'en' },
	{ folder: 'french', code: 'fr' }
]);

/** The site folder of the film's same-origin files (poster, captions). */
const FILM_FOLDER = path.posix.join(repoPaths.rel('site_media'), 'film');
/** The film's transcript, among the site's generated data. */
const TRANSCRIPT_REL = path.posix.join(
	repoPaths.rel('site'),
	'content/data/_generated/film-captions.json'
);

/**
 * Reads a JSON file of the video app.
 * @param {...string} segments Path below the app.
 * @returns {any}
 */
function readVideo(...segments) {
	return JSON.parse(fs.readFileSync(repoPaths.abs('video', ...segments), 'utf8'));
}

/**
 * A frame count as a WebVTT timestamp.
 * @param {number} frame
 * @param {number} fps
 * @returns {string} HH:MM:SS.mmm
 */
function timestamp(frame, fps) {
	const ms = Math.round((frame / fps) * 1000);
	const pad = (n, width = 2) => String(n).padStart(width, '0');
	return `${pad(Math.floor(ms / 3600000))}:${pad(Math.floor(ms / 60000) % 60)}:${pad(Math.floor(ms / 1000) % 60)}.${pad(ms % 1000, 3)}`;
}

/**
 * The film's cues: each film scene from its start to the start of the next.
 * @param {{fps: number, transitionFrames: number, scenes: object[]}} timeline
 * @returns {{id: string, start: number, end: number}[]} Frames.
 */
function cues(timeline) {
	const film = timeline.scenes.filter((scene) => scene.film !== false);
	const out = [];
	let start = 0;
	film.forEach((scene, i) => {
		const frames = Math.round(scene.seconds * timeline.fps);
		const last = i === film.length - 1;
		out.push({ id: scene.id, start, end: start + frames - (last ? 0 : timeline.transitionFrames) });
		start += frames - timeline.transitionFrames;
	});
	return out;
}

/**
 * Builds every output: one WebVTT file per language and the transcript.
 * @returns {Record<string, string>} Repository-relative path to content.
 */
function render() {
	const timeline = readVideo('catalog', 'common', 'timeline.json');
	const film = cues(timeline);
	const transcript = {};
	const outputs = {};
	for (const { folder, code } of LANGUAGES) {
		const captions = readVideo('catalog', 'languages', folder, 'captions.json').captions;
		const ids = film.map((cue) => cue.id);
		const missing = ids.filter((id) => typeof captions[id] !== 'string' || !captions[id].trim());
		const extra = Object.keys(captions).filter((id) => !ids.includes(id));
		if (missing.length || extra.length)
			throw new Error(
				`${folder} captions: missing ${missing.join(', ') || 'none'}; for no film scene ${extra.join(', ') || 'none'}`
			);
		const lines = film.map((cue) => ({
			start: timestamp(cue.start, timeline.fps),
			end: timestamp(cue.end, timeline.fps),
			text: products.fillText(captions[cue.id])
		}));
		transcript[code] = lines.map((line) => line.text);
		const vtt = ['WEBVTT', ''];
		for (const line of lines) vtt.push(`${line.start} --> ${line.end}`, line.text, '');
		outputs[path.posix.join(FILM_FOLDER, `captions.${code}.vtt`)] = vtt.join('\n');
	}
	outputs[TRANSCRIPT_REL] = `${JSON.stringify(transcript, null, '\t')}\n`;
	return outputs;
}

if (require.main === module) {
	const outputs = render();
	if (process.argv.includes('--check')) {
		const stale = Object.entries(outputs).filter(([rel, text]) => {
			const file = path.join(repoPaths.REPO_ROOT, rel);
			return !fs.existsSync(file) || fs.readFileSync(file, 'utf8') !== text;
		});
		if (stale.length) {
			console.error(
				`Stale film captions: ${stale.map(([rel]) => rel).join(', ')}; run npm run gen.`
			);
			process.exit(1);
		}
		console.log('film captions: up to date');
	} else {
		for (const [rel, text] of Object.entries(outputs)) {
			const file = path.join(repoPaths.REPO_ROOT, rel);
			fs.mkdirSync(path.dirname(file), { recursive: true });
			fs.writeFileSync(file, text);
		}
		console.log(`film captions: wrote ${Object.keys(outputs).length} file(s)`);
	}
}

module.exports = { cues, timestamp };
