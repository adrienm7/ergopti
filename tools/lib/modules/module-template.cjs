// tools/lib/modules/module-template.cjs

/**
 * ==============================================================================
 * MODULE: Module Template Rules
 * DESCRIPTION:
 * What the universal module template (restructure plan section 9.9) asks of a
 * module's content, as pure checks; its folders are checked by
 * module-structure.cjs. Each rule returns the places that break it, as stable
 * keys.
 *
 * RULES:
 * 1. purity: the common code makes no OS or browser call. The platform side hands
 *    in its file reader, clock and page, so one common file runs everywhere. A
 *    window of the application is a page, so it may call the browser only.
 *    A script module.json lists under `programs` is a process of its own, which
 *    has no caller to hand it anything: rules 1 and 3 leave it out.
 * 2. parity: a platform that module.json excuses with a reason has no folder
 *    of code, and a supported one has code or data to run.
 * 3. entry: each code folder has an index file, the one
 *    file another module may name, or the entry module.json gives. A folder a module mount serves needs none
 *    yet: its readers name each file at the old path until the mount goes.
 * 4. generated: every generated file sits in a _generated/ folder, which
 *    holds nothing a generator does not write. A public file of the site is the
 *    exception: its folder is its URL.
 * ==============================================================================
 */

'use strict';

const repoPaths = require('../repo-paths.cjs');
const { PLATFORMS } = require('./modules.cjs');

/** The name of a folder that holds generated files. */
const GENERATED_DIR = '_generated';
/** A module's code folder. */
const SRC = 'src';
/** The folder every platform shares, and the one a page runs from. */
const COMMON = 'common';
const WEB = 'web';
/** A source file: what an entry file can lead to, unlike a data table. */
const CODE_FILE = /\.(ahk|c|cjs|js|lua|mjs|py|sh|swift|ts|tsx|ps1)$/;

/**
 * The application's windows. Each is a page the three systems load, so its scripts may call the
 * browser, unlike other common code; a call to Node or to the system is still refused there.
 */
const PAGES = `${repoPaths.rel('ergoptia.shared')}/ui/`;
/** The call a page may make. */
const PAGE_CALL = 'browser page call';

/** What declares the Swift targets of a module. */
const SWIFT_PACKAGE = 'Package.swift';
/** The manifest of a module's Rust crate, which names its library's root file. */
const RUST_CRATE = 'Cargo.toml';

/** Per language, how a comment starts and the calls common code may not make. */
const IMPURE = Object.freeze([
	{
		files: /\.lua$/,
		// A long string is text, such as the example file a driver writes for the user.
		comment: /("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|\[(=*)\[[\s\S]*?\]\2\]|--.*$/gm,
		calls: [
			{ kind: 'file or process I/O', pattern: /\bio\.\w+/ },
			{ kind: 'operating system call', pattern: /\bos\.\w+/ },
			{ kind: 'Hammerspoon call', pattern: /(?<![\w.])hs\.\w+/ },
			{
				kind: 'native library',
				pattern: /require\(?\s*["'](ffi|jit|lfs|lgi|luv|posix|socket)\b/
			},
			{
				kind: 'driver file-system module',
				pattern: /require\(?\s*["']core\.fs\.(engine\.paths|adapters\.)/
			}
		]
	},
	{
		files: /\.(cjs|js|mjs|ts|tsx)$/,
		comment: /\/\*[\s\S]*?\*\/|(?<!:)\/\/.*$/gm,
		calls: [
			{
				kind: 'Node system module',
				pattern:
					/(?:require\(|from )\s*['"](?:node:)?(child_process|dns|fs|http|https|net|os|worker_threads)\b/
			},
			{ kind: 'process state', pattern: /(?<![\w.])process\.\w+/ },
			{
				kind: PAGE_CALL,
				pattern: /(?<![\w.])(document\.|localStorage\b|navigator\.|fetch\()/
			}
		]
	},
	{
		files: /\.py$/,
		comment: /#.*$/gm,
		calls: [
			{
				kind: 'operating system module',
				pattern:
					/^\s*(?:import|from)\s+(ctypes|fcntl|os|pwd|shutil|signal|socket|subprocess|tempfile|urllib)\b/m
			},
			{ kind: 'file I/O', pattern: /(?<![\w.])open\(|\.(read|write)_(text|bytes)\(/ }
		]
	}
]);

/**
 * Whether a common source belongs to a window of the application.
 * @param {string} file Its repository-relative path.
 * @returns {boolean}
 */
const isPage = (file) => file.startsWith(PAGES);

/**
 * The impure calls of one common source, comments left out.
 * @param {string} file Its path, which gives the language.
 * @param {string} text Its text.
 * @returns {string[]} The kinds of call found.
 */
function impureCalls(file, text) {
	const language = IMPURE.find(({ files }) => files.test(file));
	if (!language) return [];
	const code = text.replace(language.comment, (_, quoted) =>
		typeof quoted === 'string' ? quoted : ''
	);
	return language.calls
		.filter(({ kind, pattern }) => pattern.test(code) && !(kind === PAGE_CALL && isPage(file)))
		.map(({ kind }) => kind);
}

/**
 * Whether a file belongs to a program the module declares.
 * @param {{dir: string, programs?: string[]}} module The module.
 * @param {string} file Its repository-relative path.
 * @returns {boolean} True for a declared script, or one below a declared folder.
 */
function isProgram({ dir, programs = [] }, file) {
	return programs.some((at) => file === `${dir}/${at}` || file.startsWith(`${dir}/${at}/`));
}

/**
 * The declared programs the rules would accept without the declaration.
 * @param {{dir: string, programs?: string[]}} module The module.
 * @param {string[]} files Its own files.
 * @param {(file: string) => string} read Reads one file.
 * @param {Set<string>} mounted Every file a module mount copies.
 * @returns {{key: string, detail: string}[]} The declarations to remove.
 */
function programs(module, files, read, mounted) {
	const bare = { ...module, programs: [] };
	const places = [...purity(bare, files, read), ...entry(bare, files, mounted)];
	const needed = ({ key }, at) =>
		key === at || key.startsWith(`${at}/`) || at.startsWith(`${key}/`);
	return (module.programs || [])
		.map((at) => `${module.dir}/${at}`)
		.filter((at) => !places.some((place) => needed(place, at)))
		.map((key) => ({ key, detail: 'no rule needs it declared as a program' }));
}

/**
 * Common files that make an OS or browser call.
 * @param {{dir: string, programs?: string[]}} module The module.
 * @param {string[]} files Its own files, repository-relative.
 * @param {(file: string) => string} read Reads one file.
 * @returns {{key: string, detail: string}[]} The breaches.
 */
function purity(module, files, read) {
	return files
		.filter((file) => file.startsWith(`${module.dir}/${SRC}/${COMMON}/`))
		.filter((file) => !isProgram(module, file))
		.map((file) => ({ key: file, detail: impureCalls(file, read(file)).join(', ') }))
		.filter(({ detail }) => detail);
}

/**
 * Platforms whose module.json entry and folders disagree.
 * @param {{dir: string, platforms: Record<string, true | string>}} module The module.
 * @param {string[]} files Its own files.
 * @returns {{key: string, detail: string}[]} The breaches.
 */
function parity({ dir, platforms }, files) {
	const has = (folder) => files.some((file) => file.startsWith(`${dir}/${folder}/`));
	// Common code, a page or plain data serves every platform that needs no folder.
	const shared = [`${SRC}/${COMMON}`, `${SRC}/${WEB}`, 'catalog', COMMON, 'languages', 'platforms'];
	const found = [];
	for (const platform of PLATFORMS) {
		const support = platforms[platform];
		const own = has(`${SRC}/${platform}`);
		if (support !== true && own)
			found.push({ key: `${dir}/${SRC}/${platform}`, detail: `module.json excuses ${platform}` });
		if (support === true && !own && !shared.some(has))
			found.push({ key: `${dir}/${SRC}/${platform}`, detail: `nothing runs on ${platform}` });
	}
	return found;
}

/**
 * Source folders that hold code no mount serves, and no index file. The entry of Swift code is
 * the module's Package.swift, which names its targets: a Swift target has no file to import.
 * Rust code is entered the same way, through the Cargo.toml that names its library.
 * @param {{dir: string, entry?: string, programs?: string[]}} module The module.
 * @param {string[]} files Its own files.
 * @param {Set<string>} mounted Every file a module mount copies.
 * @returns {{key: string, detail: string}[]} The breaches.
 */
function entry(module, files, mounted) {
	const { dir } = module;
	const isPackaged = files.includes(`${dir}/${SWIFT_PACKAGE}`);
	const isCrate = files.includes(`${dir}/${RUST_CRATE}`);
	const read = (file) =>
		CODE_FILE.test(file) &&
		!mounted.has(file) &&
		!isProgram(module, file) &&
		!(isPackaged && file.endsWith('.swift')) &&
		!(isCrate && file.endsWith('.rs'));
	return [COMMON, ...PLATFORMS]
		.map((side) => `${dir}/${SRC}/${side}`)
		.filter((folder) => files.some((f) => f.startsWith(`${folder}/`) && read(f)))
		.filter((folder) => !files.some((f) => f.startsWith(`${folder}/index.`)))
		.filter((folder) => !`${dir}/${module.entry}`.startsWith(`${folder}/`))
		.map((folder) => ({ key: folder, detail: 'no index file' }));
}

/**
 * Generated files outside _generated/, and other files inside it.
 * @param {string[]} files The module's own files.
 * @param {Set<string>} outputs Every declared generator output.
 * @param {(file: string) => boolean} isPublic True for a file whose folder is its URL.
 * @returns {{key: string, detail: string}[]} The breaches.
 */
function generated(files, outputs, isPublic) {
	return files
		.map((file) => ({ file, inside: file.includes(`/${GENERATED_DIR}/`) }))
		.filter(({ file, inside }) => outputs.has(file) !== inside && !(isPublic(file) && !inside))
		.map(({ file, inside }) => ({
			key: file,
			detail: inside ? 'no generator writes it' : `generated outside ${GENERATED_DIR}/`
		}));
}

module.exports = { impureCalls, purity, parity, entry, generated, programs };
