// tools/test/tools-codegen/helpers/analysis-data-corpora-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Data Codegen, Corpora
 * DESCRIPTION:
 * The corpus side of codegen-layout-analysis-data-js.cjs: word lists and count
 * tables, the licence register, the catalogue the Comparer lists, and the
 * generated file of one corpus's tables.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const crypto = require('node:crypto');
const path = require('node:path');
const vm = require('node:vm');
const { load } = require('./memory-sandbox.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { shared } = require('../../../lib/paths.cjs');

const SCRIPT = 'layouts/codegen-layout-analysis-data-js.cjs';

const EXPOSED = [
	'wordListCounts',
	'wordListWords',
	'countTableCounts',
	'corpusText',
	'restoreDeadKeyPairs',
	'corpusRegister',
	'countCorpus',
	'countedTables',
	'buildCorpora',
	'fileDigest',
	'scannerPatterns',
	'analyserText',
	'corpusSource'
];

const CORPUS = repoPaths.abs('corpus');

const LANGUAGES = repoPaths.abs('corpus.languages');

const CODE = repoPaths.abs('corpus.common', 'code');

const REGISTER = repoPaths.abs('corpus.common', 'register.json');

const MANIFEST = repoPaths.abs('analyzer', 'catalog', 'common', 'corpora.json');

const DEFAULTS = shared('layouts', 'data', 'defaults.json');

/** The repository-relative path of a fixture corpus file. */
const rel = (name) => repoPaths.rel('corpus.languages', name);

const abs = (name) => path.join(repoPaths.REPO_ROOT, rel(name));

function codegen(options = {}) {
	return load(SCRIPT, { ...options, expose: EXPOSED }).internals;
}

/** Values built inside a sandbox, as plain objects of this realm. */
const plain = (value) => JSON.parse(JSON.stringify(value));

// ================================
// ================================
// ======= 1/ Count Tables ========
// ================================
// ================================

const countTable = () => ({
	format: 'ergopti-count-table',
	version: 2,
	counted_as: 'word_list',
	pruned_below: { chars: 1, bigrams: 2, trigrams: 3 },
	prune_check: { layouts: ['qwerty'], max_metric_change: 0, at: '2026-01-01' },
	chars: { a: 5, '𝔸': 1 },
	bigrams: { ab: 2 },
	trigrams: { abc: 3 },
	words: { ab: 4, été: 4, cd: 1 }
});

const read = (table) => codegen().countTableCounts(JSON.stringify(table), 'big');

// ===============================
// ===============================
// ======= 2/ Corpus Files =======
// ===============================
// ===============================

const corpus = (more = {}) => ({
	id: 'c',
	kind: 'news',
	language: 'fr',
	file: `{corpus.languages}/fr/c.txt`,
	...more
});

const registerEntry = (more = {}) => ({
	status: 'ship',
	licence: 'CC0',
	attribution: 'Someone',
	source: 'Somewhere',
	...more
});

/** The register check over a virtual corpus folder. */
function register(entries, onDisk) {
	const files = { [REGISTER]: JSON.stringify({ files: entries }) };
	for (const name of onDisk) files[path.join(CORPUS, name)] = 'x';
	return codegen({ files, roots: [LANGUAGES, CODE] }).corpusRegister();
}

const inCorpus = (dir, name) =>
	path.relative(CORPUS, path.join(dir, name)).split(path.sep).join('/');

const TEXT = inCorpus(LANGUAGES, path.join('fr', 'original', 'a.txt'));

const SNIPPET = inCorpus(CODE, 'b.txt');

// ===============================
// ===============================
// ======= 3/ Counted Tables =====
// ===============================
// ===============================

const FILES = {
	[abs('fr/c.txt')]: 'the text',
	[abs('fr/list.txt')]: 'ab 2\n'
};

const fakeScores = () => ({
	textTables: (text) => ({
		genkey: { skipgrams: { [text.slice(0, 2)]: 1, zz: 4 } },
		oxeylyzer: {
			chars: 8,
			totals: { bigrams: 2 },
			bigrams: { b: 1, a: 2 },
			skipgrams: [{ y: 1, x: 1 }]
		}
	}),
	referenceTables: (counts) => ({ seen: Object.keys(counts.chars).length })
});

const fakeEngine = (breaks) => ({
	ngramsFromText: (text) => ({
		chars: { b: 1, c: 3, a: 1 },
		bigrams: { [text]: 1 },
		trigrams: {},
		...(breaks ? { breaks: { chars: { '\n': 1, a: 2 }, bigrams: {}, trigrams: {} } } : {})
	}),
	wordsFromText: (text) => ({ [text]: 1 }),
	wordTable: (counts) => ({ table: counts }),
	countWords: (word, n, into) => {
		into[word] = n;
	}
});

// =============================
// =============================
// ======= 4/ Catalogue ========
// =============================
// =============================

const sha = (text) => crypto.createHash('sha256').update(text).digest('hex');

const tableOf = (more) => ({
	tables: { chars: { a: 3, b: 4 }, ...more },
	countedAs: undefined
});

/** Builds the catalogue of fixture entries whose counts are given. */
function catalogue(entries, results, status = 'ship') {
	const files = { [MANIFEST]: JSON.stringify({ corpora: entries }) };
	// The register walks both corpus folders, so the code one holds a file too.
	const registered = { [SNIPPET]: { status: 'hold' } };
	files[path.join(CORPUS, SNIPPET)] = 'x';
	for (const entry of entries) {
		const file = repoPaths.expand(entry.file);
		files[path.join(repoPaths.REPO_ROOT, file)] = `text of ${entry.id}`;
		registered[path.posix.relative(repoPaths.rel('corpus'), file)] = registerEntry({
			status,
			...(entry.id === 'w' ? { url: 'https://x' } : {})
		});
	}
	files[REGISTER] = JSON.stringify({ files: registered });
	files[DEFAULTS] = JSON.stringify({ studio: { max_corpus_text_bytes: 100 } });
	const api = codegen({
		files,
		roots: [LANGUAGES, CODE],
		modules: {
			'../../lib/host/derived-cache.cjs': {
				derived: (name, inputs) => results[JSON.parse(inputs[1]).id]
			},
			'../../build/site/build-site-static.cjs': { publicUrl: (file) => `public:${file}` }
		}
	});
	return plain(api.buildCorpora({}, {}));
}

const entry = (id, more = {}) =>
	corpus({ id, title: `T ${id}`, file: `{corpus.languages}/fr/${id}.txt`, ...more });

// ===================================
// ===================================
// ======= 5/ Generated Corpus =======
// ===================================
// ===================================

const POLICY = repoPaths.abs('tools.ci', 'security/windows-exe-av-surface.json');

const PURITY = path.join(
	repoPaths.REPO_ROOT,
	`${repoPath('{ergoptia.windows}')}/tests/meta/platform/system/test_port_adapter_coverage.ahk`
);

const scanners = (purityLine) => ({
	[POLICY]: JSON.stringify({
		bundle: {
			forbidden: { uac: '\\bUAC\\b' },
			ceilings: { shell: { pattern: 'powershell', max: 1 } },
			ledgered: { run: 'ZzRun' }
		}
	}),
	[PURITY]: purityLine
});

const PURITY_LINE =
	'\t\tForbiddenPatterns := ["hs\\.[a-z]", "DllCall", "ComObj", "FileOpen", "[Rr]egRead"]  \n';

/** Runs a generated corpus file as the page does. */
function evaluate(source) {
	const sandbox = {};
	vm.createContext(sandbox);
	vm.runInContext(source, sandbox);
	return plain(vm.runInContext('LAYOUT_ANALYSIS_CORPORA', sandbox));
}

module.exports = {
	CORPUS,
	DEFAULTS,
	rel,
	abs,
	codegen,
	plain,
	countTable,
	read,
	corpus,
	registerEntry,
	register,
	TEXT,
	SNIPPET,
	FILES,
	fakeScores,
	fakeEngine,
	sha,
	tableOf,
	catalogue,
	entry,
	scanners,
	PURITY_LINE,
	evaluate
};
