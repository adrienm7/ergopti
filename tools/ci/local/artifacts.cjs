// tools/ci/local/artifacts.cjs

/**
 * ==============================================================================
 * MODULE: Local Artifacts
 * DESCRIPTION:
 * What actions/upload-artifact and actions/download-artifact do, on a folder of
 * this host: one folder per artifact, shared by the jobs of a run.
 *
 * FEATURES & RATIONALE:
 * 1. The paths follow the action: one pattern per line, `!` leaves out, hidden
 *    files stay out unless asked, and the common folder of the patterns is cut.
 * 2. A file outside the job's folder (a home, /var) is copied out of the
 *    container first, since this host cannot see it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const GLOB = /[*?[\]]/;

/** The folder a pattern starts at, before its first wildcard. */
function fixedPart(pattern) {
	const parts = pattern.split('/');
	const first = parts.findIndex((part) => GLOB.test(part));
	return first === -1 ? pattern : parts.slice(0, first).join('/') || '/';
}

/** Every file of a folder, or the file itself; links are kept as the files they name. */
function filesUnder(start) {
	if (!fs.existsSync(start)) return [];
	if (!fs.statSync(start).isDirectory()) return [start];
	return fs
		.readdirSync(start)
		.sort()
		.flatMap((name) => filesUnder(path.join(start, name)));
}

/** The longest folder every one of the paths is under. */
function commonFolder(paths) {
	const [first, ...rest] = paths.map((entry) => entry.split('/'));
	let length = first.length;
	for (const parts of rest) {
		let same = 0;
		while (same < length && parts[same] === first[same]) same++;
		length = same;
	}
	return first.slice(0, length).join('/') || '/';
}

/**
 * The files an upload takes, and the folder their names are counted from.
 * @param {string} patterns The `path` of the action.
 * @param {{cwd: string, home: string, withHidden: boolean}} where
 * @param {(folder: string) => string} seen The place on this host of a path of the job.
 * @returns {{file: string, name: string}[]} Each file here, and its name in the artifact.
 */
function selectedFiles(patterns, { cwd, home, withHidden }, seen) {
	const lines = patterns
		.split('\n')
		.map((line) => line.trim())
		.filter(Boolean)
		.map((line) => {
			const isLeftOut = line.startsWith('!');
			const text = (isLeftOut ? line.slice(1) : line).replace(/^~(?=\/|$)/, home);
			return { isLeftOut, pattern: path.posix.resolve(cwd, text) };
		});
	const kept = new Map();
	const roots = [];
	for (const { isLeftOut, pattern } of lines) {
		if (isLeftOut) {
			for (const file of [...kept.keys()])
				if (path.matchesGlob(file, pattern) || file.startsWith(`${pattern}/`)) kept.delete(file);
			continue;
		}
		const root = fixedPart(pattern);
		const here = seen(root);
		if (here === null) continue;
		roots.push(root);
		for (const file of filesUnder(here)) {
			const inJob = path.posix.join(root, path.relative(here, file).split(path.sep).join('/'));
			const isHidden = inJob
				.slice(root.length)
				.split('/')
				.some((part) => part.startsWith('.'));
			if (isHidden && !withHidden) continue;
			// A folder of matches is uploaded whole.
			const isMatched =
				root === pattern ||
				path.matchesGlob(inJob, pattern) ||
				path.matchesGlob(inJob, `${pattern.replace(/\/$/, '')}/**`);
			if (isMatched) kept.set(inJob, file);
		}
	}
	if (kept.size === 0) return [];
	// One file named outright is stored by its own name; a search keeps its folder.
	const starts = roots.map((root) =>
		kept.has(root) ? path.posix.dirname(root) : root.replace(/\/$/, '')
	);
	const from = commonFolder(starts);
	return [...kept].map(([inJob, file]) => ({ file, name: path.posix.relative(from, inJob) }));
}

/**
 * Stores files as an artifact.
 * @param {string} store The folder of the run's artifacts.
 * @param {string} name The artifact's name.
 * @param {{file: string, name: string}[]} files
 * @param {{owner: string, mayReplace: boolean}} by The job that stores it, and the action's
 *   `overwrite`: a job that runs again replaces what it stored before.
 */
function storeArtifact(store, name, files, { owner, mayReplace }) {
	const folder = path.join(store, encodeURIComponent(name));
	const label = path.join(store, `.${encodeURIComponent(name)}.owner`);
	if (fs.existsSync(folder)) {
		if (!mayReplace && fs.readFileSync(label, 'utf8') !== owner)
			throw new Error(`An artifact named ${name} already exists.`);
		fs.rmSync(folder, { recursive: true });
	}
	for (const { file, name: relative } of files) {
		const target = path.join(folder, relative);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.copyFileSync(file, target);
		// The service keeps the content alone: a downloaded program is not executable.
		fs.chmodSync(target, 0o644);
	}
	fs.writeFileSync(label, owner);
}

/**
 * The artifacts a download takes, each with its folder here.
 * @param {string} store
 * @param {{name?: string, pattern?: string}} asked
 * @returns {{name: string, folder: string}[]}
 */
function storedArtifacts(store, { name, pattern }) {
	const all = fs.existsSync(store)
		? fs
				.readdirSync(store)
				.filter((entry) => !entry.startsWith('.'))
				.sort()
				.map(decodeURIComponent)
		: [];
	const chosen = name
		? all.filter((entry) => entry === name)
		: all.filter((entry) => !pattern || path.matchesGlob(entry, pattern));
	if (name && chosen.length === 0) throw new Error(`Artifact not found for name: ${name}`);
	return chosen.map((entry) => ({
		name: entry,
		folder: path.join(store, encodeURIComponent(entry))
	}));
}

module.exports = { selectedFiles, storeArtifact, storedArtifacts };
