// tools/lib/americanize/moves.cjs

/**
 * ==============================================================================
 * MODULE: American English Codemod, File Names
 * DESCRIPTION:
 * The files and folders that take an American name, and what follows them: the
 * paths of the code, the ratchet baselines, the record of what each check reads.
 *
 * FEATURES & RATIONALE:
 * 1. A one-word folder is changed only beside its parent: « analysers » alone is a
 *    word like another.
 * 2. The counts and the records by path move with their file: a move is no new debt.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { americanName, britishNames, isOneWord } = require('../english-names.cjs');
const { BASELINES } = require('../quality/literal-ratchet.cjs');
const repoPaths = require('../repo-paths.cjs');
const { FILES_KEPT, HISTORY, matches } = require('./surfaces.cjs');

/** The new path of each file whose own name or folder is British. */
function planMoves(files) {
	const moves = new Map();
	for (const file of files) {
		if (matches(FILES_KEPT, file) || matches(HISTORY, file)) continue;
		const stems = [];
		const to = file
			.split('/')
			.map((segment) => {
				const [, stem, rest] = /^(.[^.]*)(.*)$/.exec(segment);
				const american = americanName(stem);
				if (american !== stem) stems.push({ from: stem, to: american });
				return american + rest;
			})
			.join('/');
		if (to !== file) moves.set(file, { to, stems });
	}
	return moves;
}

/** The edits of the paths that hold a one-word folder or file: only beside its parent. */
function folderEdits(text, folders) {
	const edits = [];
	for (const { parent, from, to } of folders)
		for (const match of text.matchAll(
			new RegExp(`(?<=${parent}[/\\\\.])${from}(?=[/\\\\."'\`]|$)`, 'gm')
		))
			edits.push({ index: match.index, from, to, class: 'files' });
	return edits;
}

/** The one-word folders and files that move, each with the folder around it. */
function oneWordFolders(moves) {
	const folders = new Map();
	for (const file of moves.keys()) {
		const segments = file.split('/');
		for (const [i, segment] of segments.entries()) {
			const stem = segment.replace(/\..*$/, '');
			const to = americanName(stem);
			if (to !== stem && isOneWord(stem))
				folders.set(`${segments[i - 1]}/${stem}`, { parent: segments[i - 1], from: stem, to });
		}
	}
	return [...folders.values()];
}

/** The names of the files that move, without their extension. */
const stemsOf = (moves) =>
	new Set([...moves].flatMap(([, { stems }]) => stems.map(({ from }) => from)));

/** The British names of the files that keep theirs, each with its file. */
function stayingStems(files, moves, stems) {
	const staying = new Map();
	for (const file of files) {
		if (moves.has(file)) continue;
		for (const { name } of britishNames(file)) if (!stems.has(name)) staying.set(name, file);
	}
	return staying;
}

/** The ratchet baselines count by path: the counts of a moved file move with it. */
function movedBaselines(moves) {
	for (const file of BASELINES) {
		const target = path.join(repoPaths.REPO_ROOT, file);
		const text = fs.readFileSync(target, 'utf8');
		const moved = text.replace(/"([^"\n]+)"(?=:)/g, (key, name) =>
			moves.has(name) ? `"${moves.get(name).to}"` : key
		);
		if (moved !== text) fs.writeFileSync(target, moved);
	}
}

/** What each check reads is recorded by path: the paths of a moved file move with it. */
function movedCheckReads(moves) {
	const places = new Map();
	for (const [file, { to }] of moves) {
		const before = file.split('/');
		const after = to.split('/');
		for (let depth = 1; depth <= before.length; depth++) {
			const place = before.slice(0, depth).join('/');
			const moved = after.slice(0, depth).join('/');
			if (place !== moved) places.set(place, moved);
		}
	}
	const target = repoPaths.abs('tools', 'data', 'check-scans.json');
	const text = fs.readFileSync(target, 'utf8');
	const moved = text.replace(/"([^"\n]*\/)([^"\n/]+)"/g, (whole, folder, name) => {
		if (britishNames(whole).length === 0) return whole;
		const pattern = name.startsWith('*.');
		const template = pattern ? folder.slice(0, -1) : folder + name;
		const to = places.get(repoPaths.expand(template));
		if (to === undefined) return whole;
		// The last segments change; the manifest place in front of them does not.
		const segments = template.split('/');
		const ends = to.split('/').slice(-(segments.length - 1));
		return `"${[segments[0], ...ends].join('/')}${pattern ? `/${name}` : ''}"`;
	});
	if (moved !== text) fs.writeFileSync(target, moved);
}

module.exports = {
	folderEdits,
	movedBaselines,
	movedCheckReads,
	oneWordFolders,
	planMoves,
	stayingStems,
	stemsOf
};
