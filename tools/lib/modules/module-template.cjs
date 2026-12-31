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
 *    The application's core calls the system for the others, and only as CORE_CALLS lists.
 *    The menu of an extension pack is run by a driver, so it may call Hammerspoon.
 * 2. parity: a platform that module.json excuses with a reason has no folder
 *    of code, and a supported one has code or data to run.
 * 3. entry: each code folder has an index file, the one
 *    file another module may name, or the entry module.json gives, or the file it says the
 *    system starts when the module is an application. A folder a module mount serves needs none
 *    yet: its readers name each file at the old path until the mount goes.
 * 4. generated: every generated file sits in a _generated/ folder, which
 *    holds nothing a generator does not write. A public file of the site is the
 *    exception: its folder is its URL. In the application, a file written by hand around a
 *    generated block stays in place, and so does a file a Go package embeds: the built
 *    program is published with the hash of its sources and of what they name.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const path = require('node:path');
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
/**
 * The shared tests of the application, which call the system as every test may. Temporary:
 * this line goes with the move of the drivers' tests to tests/<side>/ (TODO.md, « Move the
 * tests of the drivers »), where the rule does not look.
 */
const TESTS_TO_MOVE = `${repoPaths.rel('ergoptia.shared')}/tests/`;
/** The call a page may make. */
const PAGE_CALL = 'browser page call';

/**
 * The application's core: the logger, the files, the clock and the network every module goes
 * through (plan section 9.13). It is the common code that calls the system for the others.
 */
const CORE = `${repoPaths.rel('ergoptia.shared')}/core/`;
/**
 * The calls the core may make, and what each reaches. A call missing here is refused in the core
 * as elsewhere, so a new way to reach the system is always seen.
 */
const CORE_CALLS = Object.freeze([
	{ reaches: 'files, and the random source, which is one', call: /^io\.open$/ },
	{ reaches: 'files', call: /^os\.(remove|rename)$/ },
	{ reaches: 'the clock and the time zone', call: /^os\.(date|time)$/ },
	{ reaches: 'the files of the driver', call: /^require\W+core\.fs\.(engine\.paths|adapters\.)$/ },
	{ reaches: 'files, in Python', call: /^\.read_text\($/ },
	{ reaches: 'nothing: urllib.parse splits an address', call: /^from urllib$/ }
]);

/**
 * The menu an extension pack adds. A driver runs it with the names it gives a pack, so a pack
 * may call Hammerspoon there, as its author would; files and processes stay refused.
 */
const PACK_MENU = new RegExp(
	`^${repoPaths.rel('ergoptia.extensions')}/[^/]+/shortcuts/menu\\.lua$`
);
const HAMMERSPOON_CALL = 'Hammerspoon call';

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
			{ kind: HAMMERSPOON_CALL, pattern: /(?<![\w.])hs\.\w+/ },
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
 * What the core may reach with a call.
 * @param {string} call The call as it is written.
 * @returns {{reaches: string, call: RegExp} | undefined} Undefined for a call it may not make.
 */
const coreCall = (call) => CORE_CALLS.find((allowed) => allowed.call.test(call));

/**
 * Every call of one common source that a rule could refuse, comments left out.
 * @param {string} file Its path, which gives the language.
 * @param {string} text Its text.
 * @returns {{kind: string, call: string}[]} Each call as it is written, and its kind.
 */
function systemCalls(file, text) {
	const language = IMPURE.find(({ files }) => files.test(file));
	if (!language) return [];
	const code = text.replace(language.comment, (_, quoted) =>
		typeof quoted === 'string' ? quoted : ''
	);
	return language.calls.flatMap(({ kind, pattern }) =>
		[...code.matchAll(new RegExp(pattern, `${pattern.flags}g`))].map(([call]) => ({
			kind,
			call: call.trim()
		}))
	);
}

/**
 * The impure calls of one common source, comments left out.
 * @param {string} file Its path, which gives the language.
 * @param {string} text Its text.
 * @returns {string[]} The kinds of call found.
 */
function impureCalls(file, text) {
	const refused = systemCalls(file, text).filter(
		({ kind, call }) =>
			!(kind === PAGE_CALL && isPage(file)) &&
			!(kind === HAMMERSPOON_CALL && PACK_MENU.test(file)) &&
			!(file.startsWith(CORE) && coreCall(call))
	);
	return [...new Set(refused.map(({ kind }) => kind))];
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
 * The third-party files whose bytes are the ones their manifest pins. Nobody wrote them here, so
 * no rule on our code applies; an edited one is ours, and is judged.
 * @param {string} manifestFile The vendor manifest, repository-relative.
 * @param {(file: string) => string} read Reads one file.
 * @returns {Set<string>} Their paths.
 */
function pinnedFiles(manifestFile, read) {
	const folder = path.posix.dirname(manifestFile);
	const hash = (text) => crypto.createHash('sha256').update(text).digest('hex');
	return new Set(
		JSON.parse(read(manifestFile))
			.assets.map(({ file, sha256 }) => ({ file: `${folder}/${file}`, sha256 }))
			.filter(({ file, sha256 }) => hash(read(file)) === sha256)
			.map(({ file }) => file)
	);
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
		.filter((file) => !isProgram(module, file) && !file.startsWith(TESTS_TO_MOVE))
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
 * @param {{dir: string, entry?: string, starts?: Record<string, string>, programs?: string[]}} module
 *   The module.
 * @param {string[]} files Its own files.
 * @param {Set<string>} mounted Every file a module mount copies.
 * @returns {{key: string, detail: string}[]} The breaches.
 */
function entry(module, files, mounted) {
	const { dir } = module;
	const isPackaged = files.includes(`${dir}/${SWIFT_PACKAGE}`);
	const isCrate = files.includes(`${dir}/${RUST_CRATE}`);
	const entries = [module.entry, ...Object.values(module.starts || {})].map((at) => `${dir}/${at}`);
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
		.filter((folder) => !entries.some((file) => file.startsWith(`${folder}/`)))
		.map((folder) => ({ key: folder, detail: 'no index file' }));
}

/** A block a generator writes inside a file, between its two marks: those of code, or of a page. */
const SPAN =
	/^.*\bBEGIN GENERATED\b[\s\S]*?\bEND GENERATED\b.*$|^<!-- (\w+):begin\b.*-->$[\s\S]*?^<!-- \1:end -->$/gm;

/**
 * Whether a file is written by hand around a generated block, so it stays where a person looks
 * for it.
 * @param {string} text Its text.
 * @returns {boolean} False for a file that is nothing but blocks, or has none.
 */
function hasSpan(text) {
	const rest = text.replace(SPAN, '');
	return rest !== text && rest.trim() !== '';
}

/**
 * The files the Go packages embed: the compiler reads each beside the source that names it.
 * @param {string[]} files The module's own files.
 * @param {(file: string) => string} read The text of a file.
 * @returns {Set<string>}
 */
function goEmbeds(files, read) {
	return new Set(
		files
			.filter((file) => file.endsWith('.go'))
			.flatMap((file) =>
				Array.from(read(file).matchAll(/^\/\/go:embed (\S+)$/gm), ([, name]) =>
					path.posix.join(path.posix.dirname(file), name)
				)
			)
	);
}

/**
 * Generated files outside _generated/, and other files inside it.
 * @param {string[]} files The module's own files.
 * @param {Set<string>} outputs Every declared generator output.
 * @param {(file: string) => boolean} isPublic True for a file with a reason to stay in place.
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

module.exports = {
	CORE,
	CORE_CALLS,
	hasSpan,
	systemCalls,
	impureCalls,
	pinnedFiles,
	purity,
	parity,
	entry,
	generated,
	goEmbeds,
	programs
};
