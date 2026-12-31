// tools/test/mutation/tools/lib/analyser-world.js

/**
 * ==============================================================================
 * MODULE: Fake Analyser World
 * DESCRIPTION:
 * A host for verify-analyser-scores.cjs: an in-memory file system, fake
 * processes and network, and a fake scoring engine whose values derive from
 * everything it is given, so a changed layout, table or option changes the
 * printed gaps. Every command, file and score request is journaled.
 * ==============================================================================
 */

import crypto from 'node:crypto';
import path from 'node:path';
import vm from 'node:vm';

import textEscape from '../../../../lib/text/text-escape.cjs';
import { REPO, load, tool, fakeProcess, fakeConsole } from './load-source.js';

const TOOL = tool('dev', 'measure/verify-analyser-scores.cjs');
const TOOL_NAME = path.basename(TOOL);

/** A small stable number in [1, 100) from any JSON value. */
const seeded = (value) =>
	1 +
	(crypto.createHash('sha256').update(JSON.stringify(value)).digest().readUInt32BE(0) % 9900) / 100;

/** The SHA-256 of a value, short enough to sit in a test, whatever the checkout and the program are called. */
const digest = (value) =>
	crypto
		.createHash('sha256')
		.update(JSON.stringify(value).replaceAll(REPO, '<repo>').replaceAll(TOOL_NAME, '<tool>'))
		.digest('hex')
		.slice(0, 24);

/** A library layout whose few keys differ per id. */
const libraryLayout = (id) => ({
	id,
	name: id,
	fingering: 'standard',
	rows: {
		KeyQ: [id[0], id[0].toUpperCase()],
		KeyW: ['w', 'W'],
		KeyA: ['a', 'A'],
		KeyB: ['b', null],
		Space: [' ']
	}
});

const range = (n, make) => Array.from({ length: n }, (_, i) => make(i));
const MODELS = {
	genkey: {
		model: {
			rows_ansi: [
				['KeyQ', 'KeyW', 'KeyE'],
				['KeyA', 'KeyS', 'KeyD'],
				['KeyZ', 'KeyX', 'KeyC']
			],
			column_fingers: [0, 1],
			finger_ids: ['lp', 'lr']
		}
	},
	keygen: { model: { pos_to_code: range(34, (i) => (i === 33 ? null : `K${i}`)) } },
	carpalx: {
		model: {
			rows_to_code: [
				['KeyQ', 'KeyW'],
				['KeyA', 'KeyS']
			],
			finger: [
				[0, 1],
				[0, 1]
			]
		}
	},
	keycraft: {
		model: {
			whitespace: [32, 10],
			positions: {
				iso: range(
					42,
					(i) => ({ 0: 'KeyQ', 1: 'KeyW', 12: 'KeyA', 13: 'KeyB', 36: 'Space' })[i] || null
				)
			}
		}
	},
	cyanophage: {
		model: {
			grid: [
				{ row: 0, col: 0, code: 'KeyQ' },
				{ row: 0, col: 1, code: 'Space' },
				{ row: 0, col: 2, code: 'Missing' },
				{ row: 1, col: 0, code: 'KeyA' }
			]
		}
	}
};

/** The in-memory file system of the world: every mutation is journaled. */
function journalFs(files, note) {
	const under = (dir) => [...files.keys()].filter((f) => f.startsWith(`${dir}/`));
	let temps = 0;
	return {
		existsSync: (p) => files.has(p) || under(p).length > 0,
		readFileSync: (p, encoding) => {
			note('read', p, encoding);
			if (files.has(p)) return files.get(p);
			if (p.startsWith('/ui/') || p.startsWith('/repo/')) return `text of ${p}`;
			throw new Error(`ENOENT ${p}`);
		},
		writeFileSync: (p, data, encoding) => {
			note('write', p, data, encoding);
			files.set(p, data);
		},
		mkdirSync: (p, how) => note('mkdir', p, how),
		mkdtempSync: (prefix) => {
			note('mkdtemp', prefix);
			return `/tmp/t${++temps}`;
		},
		cpSync: (from, to, how) => note('cp', from, to, how),
		copyFileSync: (from, to) => {
			note('copy', from, to);
			files.set(to, files.has(from) ? files.get(from) : `text of ${from}`);
		},
		rmSync: (p, how) => note('rm', p, how),
		readdirSync: (p) =>
			under(p)
				.map((f) => f.slice(p.length + 1))
				.filter((f) => !f.includes('/'))
	};
}

/** The fake engine and scorer, behind the `vm` module that hands them out. */
function journalVm(options, note) {
	const E = {
		ngramsFromText: (text) => ({ text }),
		prepareNgrams: (tables) => ({ prepared: tables }),
		libraryLayouts: () => (options.layouts || defaultLayouts)(),
		keyboard: (name) => (name === 'ansi' ? options.board : undefined)
	};
	const S = {
		textTables: (text) => ({ skip: text }),
		score: (analyser, layout, tables, how) => {
			const request = JSON.parse(JSON.stringify([analyser, layout, tables, how]));
			note('score', ...request);
			const value = options.score ? options.score(request) : seeded(request);
			const parts = options.parts ? options.parts(analyser, value, layout) : {};
			return { value, parts };
		}
	};
	const corpora = {};
	const fakeVm = {
		createContext: (sandbox) => vm.createContext(sandbox),
		runInContext: (code, sandbox, how) => {
			if (how && how.filename === 'cyanophage') return vm.runInContext(code, sandbox, how);
			if (how) {
				note('script', code, how.filename);
				return undefined;
			}
			if (code === 'LAYOUT_ANALYSIS') return E;
			if (code === 'LAYOUT_ANALYSER_SCORES') return S;
			if (code === 'LAYOUT_ANALYSIS_DATA') return { analysers: MODELS };
			note('vm', code);
			if (/^LAYOUT_ANALYSIS_CORPORA\[/.test(code)) return corpora[code] || options.corpus?.(code);
			return undefined;
		}
	};
	return fakeVm;
}

/**
 * Builds the world.
 * @param {{argv?: string[], files?: Record<string, string>, spawnSync?: function,
 *   spawn?: function, get?: function, parts?: function, score?: function,
 *   env?: object, setTimeout?: function, layouts?: function, requires?: object}} [options]
 */
function analyserWorld(options = {}) {
	const journal = [];
	const note = (...entry) => journal.push(entry);
	const files = new Map(Object.entries(options.files || {}));
	const fs = journalFs(files, note);
	const fakeVm = journalVm(options, note);
	const console_ = fakeConsole();
	const exits = [];
	const process_ = fakeProcess({
		argv: ['node', 'tool', ...(options.argv || [])],
		env: options.env || { HOME: '/h' },
		exit: (code) => exits.push(code)
	});
	const spawnSync = (command, args, how) => {
		note('run', command, args, how);
		return options.spawnSync(command, args, how);
	};
	const spawn = (command, args) => {
		note('spawn', command, args);
		return options.spawn(command, args);
	};
	const globals = {};
	if (options.setTimeout) {
		globals.setTimeout = options.setTimeout;
		globals.clearTimeout = (id) => note('cleared', id);
	}
	const run = async () => {
		load(TOOL, {
			console: console_,
			process: process_,
			globals,
			fakes: {
				fs,
				os: { tmpdir: () => '/tmp' },
				path,
				vm: fakeVm,
				https: { get: (url, how, done) => (note('get', url, how), options.get(url, done)) },
				child_process: { spawn, spawnSync },
				'../../lib/paths.cjs': {
					REPO_ROOT: '/repo',
					shared: (...parts) => `/${parts.join('/')}`
				},
				'../../lib/repo-paths.cjs': {
					rel: (...parts) => parts.join('/'),
					abs: (...parts) => `/abs/${parts.join('/')}`
				},
				'../../lib/text/text-escape.cjs': textEscape,
				...options.requires
			}
		});
		for (let i = 0; i < 300; i++) await new Promise((resolve) => setImmediate(resolve));
	};
	return {
		run,
		journal,
		files,
		exits,
		/** Journal entries of one kind, without the kind. */
		of: (kind) => journal.filter((e) => e[0] === kind).map((e) => e.slice(1)),
		get out() {
			return console_.out;
		},
		get err() {
			return console_.err;
		}
	};
}

/** Every layout id the tool asks its library for. */
function defaultLayouts() {
	return [
		'qwerty',
		'azerty',
		'qwertz',
		'dvorak',
		'colemak',
		'colemak_dh',
		'colemak_dh_angle',
		'workman',
		'mtgap30',
		'canary',
		'semimak',
		'engram',
		'norman',
		'qgmlwy',
		'sturdy',
		'isrt',
		'hands_down',
		'boo',
		'recurva',
		'whorf',
		'noctum',
		'bepo',
		'ergopti',
		'xpert',
		'ergol',
		'halmak',
		'graphite'
	].map(libraryLayout);
}

export { analyserWorld, digest, libraryLayout, defaultLayouts };
