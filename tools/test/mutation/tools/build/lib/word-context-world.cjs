// tools/test/mutation/tools/build/lib/word-context-world.cjs

/**
 * ==============================================================================
 * MODULE: Word Context Builder World
 * DESCRIPTION:
 * A temporary folder that stands for the data of build-word-context.cjs: its
 * records, its constants, one dictionary and its inputs. The builder runs for
 * real; only its file accesses are redirected there, and any other write inside
 * the repository is refused. Preloaded with WORD_CONTEXT_WORLD set, it does the
 * same in a child process that runs the script.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const zlib = require('node:zlib');
const { stringify } = require('smol-toml');

const repoPaths = require('../../../../../lib/repo-paths.cjs');

const SCRIPT = repoPaths.abs('tools.build', 'build-word-context.cjs');
const languagesFile = (name) => repoPaths.abs('dictionary.package', `catalog/languages/${name}`);

/** The files the builder reads at fixed places, and the name each has in a world. */
const FIXED = new Map([
	[languagesFile('context_sources.json'), 'context_sources.json'],
	[languagesFile('context.toml'), 'context.toml'],
	[repoPaths.abs('dictionary.package', 'catalog/common/dictionaries/sources.json'), 'common.json'],
	[languagesFile('words_sources.json'), 'words.json']
]);

/** The folder of the templates a world's records name. */
const VIRTUAL = 'word-context-world';
const VIRTUAL_ROOT = path.join(repoPaths.REPO_ROOT, VIRTUAL);

const sha256 = (data) => crypto.createHash('sha256').update(data).digest('hex');

/**
 * Redirects the file accesses of the builder into a world.
 * @param {string} dir The world.
 * @returns {() => void} Restores the real functions.
 */
function redirect(dir) {
	const real = {};
	const place = (file) => {
		if (typeof file !== 'string') return file;
		if (FIXED.has(file)) return path.join(dir, FIXED.get(file));
		if (file.startsWith(VIRTUAL_ROOT + path.sep)) {
			return path.join(dir, path.relative(VIRTUAL_ROOT, file));
		}
		return file;
	};
	for (const name of ['readFileSync', 'writeFileSync', 'mkdirSync', 'existsSync']) {
		real[name] = fs[name];
		fs[name] = (file, ...rest) => {
			const target = place(file);
			const writes = name === 'writeFileSync' || name === 'mkdirSync';
			if (writes && target.startsWith(repoPaths.REPO_ROOT + path.sep)) {
				throw new Error(`the test would write in the repository: ${target}`);
			}
			return real[name].call(fs, target, ...rest);
		};
	}
	return () => Object.assign(fs, real);
}

const DEFAULTS = {
	ranking: { fallback_cost: 4 },
	vocabulary: {
		max_words: 1000,
		min_count: 1,
		min_count_unlisted: 3,
		capital_share: 0.7,
		message_share: 0.5,
		message_coverage: 0.8
	},
	chatty: { max_words: 6, weight: 3 },
	pairs: { max_words: 40, min_context: 1, min_count: 1, min_gain: 0, discount: 0.5, doubt: 0 },
	triples: { max_words: 6, min_context: 1, min_count: 1, min_gain: 0, discount: 0.5, doubt: 0 },
	held_out: { one_in: 1e9, sentences: 100, key_word_min_length: 4 },
	// The kinds of words have tests of their own (word-grammar.cjs): the four marks and one kind here.
	grammar: {
		classes: 5,
		alone: 0,
		landmarks: 1,
		dimensions: 1,
		ending_weight: 0.5,
		rare: 1,
		rounds: 1,
		rivals: 1,
		ending_letters: 1,
		longest: 1,
		passes: 1,
		rate: 0.1,
		alone_share: 0.5,
		reading: 1,
		least: 1
	}
};

const LANGUAGE = { elisions: ['l', 'qu'], ligature: false, stock_names: [], chatty: [] };

/**
 * The constants of a run: the defaults, each table overridden key by key.
 * @param {object} tables Overrides; `language` is the [languages.xx] table.
 * @returns {object} The constants.
 */
function constantsOf({ language = {}, ...tables }) {
	const constants = { languages: { xx: { ...LANGUAGE, ...language } } };
	for (const [name, table] of Object.entries(DEFAULTS)) {
		constants[name] = { ...table, ...tables[name] };
	}
	return constants;
}

/**
 * The text of a dictionary.
 * @param {Object<string,string[]>} frequent zipf10 → words.
 * @param {string[]} lexicon Words.
 * @returns {string} The file.
 */
function dictionaryOf(frequent, lexicon) {
	return [
		'# a dictionary',
		'@frequent',
		...Object.entries(frequent).map(([zipf, words]) => `${zipf}\t${words.join(' ')}`),
		'@lexicon',
		`k\t${lexicon.join(' ')}`,
		''
	].join('\n');
}

/**
 * Reads a built context file.
 * @param {string} text The file.
 * @returns {{words: Object<string,number>, order: string[], pairs: object, triples: object}}
 *   The score of each word as shown, and per context the score of each word as shown.
 */
function parseContext(text) {
	const result = { words: {}, order: [], pairs: {}, triples: {} };
	let section = '';
	for (const line of text.split('\n')) {
		if (line.startsWith('@')) section = line.slice(1).split(' ')[0];
		else if (section === 'words' && line) {
			const [value, list] = line.split(':');
			for (const word of list.split(' ')) {
				result.words[word] = Number(value);
				result.order.push(word);
			}
		} else if ((section === 'pairs' || section === 'triples') && line) {
			const [context, groups] = line.split('\t');
			const followers = {};
			for (const group of groups.split(';')) {
				const [value, list] = group.split(':');
				for (const index of list.split(' ')) {
					followers[result.order[Number.parseInt(index, 36)]] = Number(value);
				}
			}
			result[section][context] = followers;
		}
	}
	return result;
}

/**
 * One input of a world: its file in the inputs folder, and its record.
 * @param {string} folder The inputs folder.
 * @param {object} input `lines`, plus record keys; `text` replaces the joined lines.
 * @param {number} i Its place.
 * @returns {object} The record.
 */
function writeInput(folder, { lines = [], text, ...record }, i) {
	const file = record.file ?? `input${i}.txt`;
	const body = text ?? `${lines.join('\n')}\n`;
	const bytes = file.endsWith('.gz') ? zlib.gzipSync(body) : Buffer.from(body);
	fs.writeFileSync(path.join(folder, file), bytes);
	return {
		file,
		url: `https://inputs.invalid/${file}`,
		bytes: bytes.length,
		sha256: sha256(bytes),
		weight: 1,
		...record
	};
}

/**
 * Creates a world and redirects the builder to it until the test ends.
 * @param {object} t The test.
 * @param {object} [setup]
 * @param {object[]} [setup.inputs] The inputs, see writeInput.
 * @param {object} [setup.constants] Overrides of the constants.
 * @param {Object<string,string[]>} [setup.frequent] The frequent words.
 * @param {string[]} [setup.lexicon] The other words.
 * @param {string[]} [setup.never] The words never suggested.
 * @param {Object<string,number>} [setup.messages] The counts of message words.
 * @param {{lines: string[]}} [setup.spoken] A transcript to keep.
 * @returns {object} The world.
 */
function world(t, setup = {}) {
	const { inputs = [{ lines: [] }], constants = {}, frequent = {}, lexicon = [] } = setup;
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'word-context-'));
	const folder = path.join(dir, 'inputs');
	fs.mkdirSync(folder);
	const put = (name, data) => fs.writeFileSync(path.join(dir, name), data);
	const output = (name) => ({ path: `${VIRTUAL}/out/${name}` });
	const record = {
		language: 'xx',
		spdx: 'S-1',
		attribution: 'By A',
		inputs: inputs.map((input, i) => writeInput(folder, input, i)),
		never_suggested: `${VIRTUAL}/never.txt`,
		context: output('context.txt'),
		held_out: output('held_out.txt')
	};
	if (setup.messages) {
		record.message_words = `${VIRTUAL}/messages.json`;
		put('messages.json', JSON.stringify({ words: setup.messages }));
	}
	if (setup.spoken) {
		const spokenInput = writeInput(folder, { file: 'spoken.txt', ...setup.spoken }, 0);
		record.spoken = { ...output('spoken.txt'), input: spokenInput };
	}
	put('context_sources.json', JSON.stringify({ description: 'd', languages: [record] }));
	put('context.toml', stringify(constantsOf(constants)));
	put('never.txt', `# never\n\n${(setup.never ?? []).join('\n')}\n`);
	put('dict.txt', dictionaryOf(frequent, lexicon));
	const dictionaries = [{ language: 'xx', path: `${VIRTUAL}/dict.txt` }];
	put('common.json', JSON.stringify({ dictionaries }));
	put('words.json', JSON.stringify({ dictionaries: [] }));
	const restore = redirect(dir);
	t.after(() => {
		restore();
		fs.rmSync(dir, { recursive: true, force: true });
	});
	return handle(dir, folder);
}

/**
 * What a test does with a world.
 * @param {string} dir The world.
 * @param {string} folder Its inputs folder.
 * @returns {object} The handle.
 */
function handle(dir, folder) {
	const file = (name) => path.join(dir, name);
	const read = (name) => fs.readFileSync(file(name), 'utf8');
	const sources = () => JSON.parse(read('context_sources.json'));
	const main = (argv) => require(SCRIPT).main(argv);
	const build = async (...argv) => {
		const problems = await main(['--inputs', folder, ...argv]);
		if (problems.length) throw new Error(problems.join('\n'));
		const context = read('out/context.txt');
		return { context, heldOut: read('out/held_out.txt'), ...parseContext(context) };
	};
	return { dir, folder, file, read, sources, main, build };
}

/** Builds over one input of these lines. */
const build = (t, lines, setup = {}) => world(t, { inputs: [{ lines }], ...setup }).build();

/** As many distinct sentences of the same words. */
const times = (count, line) =>
	Array.from({ length: count }, (_, i) => `${line} ${'!'.repeat(i + 1)}`);

if (process.env.WORD_CONTEXT_WORLD) redirect(process.env.WORD_CONTEXT_WORLD);

module.exports = { SCRIPT, VIRTUAL, build, sha256, times, world };
