// tools/test/test-app-layout-vectors.cjs

/**
 * ==============================================================================
 * MODULE: Phone Layout Corpus Gate
 * DESCRIPTION:
 * Checks the cases of the layouts the phone keyboards read,
 * _shared/tests/corpus/layouts/app_layout_vectors.json, and that the Android
 * and iPhone suites replay them.
 *
 * WHY:
 * Android Layout.java and iOS Layout.swift each read the library's rows and
 * dead keys, and each decides what Shift gives, how a key is drawn, what a
 * dead key does to the next key and which dead key is a layer. Nothing held
 * the two together. The corpus states one behavior, every copy replays it,
 * and this gate fails when a case names a key the fixture lacks or a suite
 * stops reading the corpus, since a corpus nobody reads pins nothing.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('#paths');

const ROOT = repoPaths.REPO_ROOT;
const CORPUS = repoPaths.abs(
	'ergoptia.shared',
	'tests',
	'corpus',
	'layouts',
	'app_layout_vectors.json'
);
const DEAD = '\u0001';
const LEVELS = 4;
const SECTIONS = ['values', 'drawn', 'combined', 'after', 'layers', 'wanted'];
const RULES = ['level', 'drawn', 'combined', 'layer', 'has_altgr', 'wanted'];
const CONSUMERS = [
	{
		file: repoPaths.abs('ergoptia.android', 'tests', 'unit', 'AppLayoutTest.java'),
		path: '"layouts", "app_layout_vectors.json"'
	},
	{
		file: repoPaths.abs('ergoptia.ios', 'tests', 'unit', 'AppLayoutTests.swift'),
		path: '"layouts/app_layout_vectors.json"'
	}
];

const errors = [];
let checks = 0;
const check = (ok, message) => {
	checks += 1;
	if (!ok) errors.push(message);
};

const corpus = JSON.parse(fs.readFileSync(CORPUS, 'utf8'));
for (const rule of RULES)
	check(
		typeof corpus.rules?.[rule] === 'string' && corpus.rules[rule].length > 40,
		`the corpus must document its ${rule} rule`
	);

const { rows = {}, dead = {} } = corpus.layout || {};
for (const [code, levels] of Object.entries(rows)) {
	check(Array.isArray(levels) && levels.length === LEVELS, `${code}: a key holds ${LEVELS} levels`);
	for (const value of levels || [])
		if (typeof value === 'string' && value.startsWith(DEAD))
			check(value.slice(1) in dead, `${code}: the dead key ${value.slice(1)} has no table`);
}
for (const section of SECTIONS)
	check(
		Array.isArray(corpus[section]) && corpus[section].length > 0,
		`the corpus must hold ${section} cases`
	);
check(typeof corpus.has_altgr === 'boolean', 'the corpus must say whether its layout uses AltGr');

// A case on an unknown key or dead key is allowed once, as the case of a name the layout lacks.
const unknownKeys = (corpus.values || []).filter((c) => !(c.code in rows));
check(unknownKeys.length <= 1, `values name ${unknownKeys.length} keys the layout lacks`);
for (const c of corpus.values || [])
	check(
		Number.isInteger(c.level) && c.level >= 0 && c.level < LEVELS,
		`value ${c.code}: level ${c.level}`
	);
for (const c of corpus.wanted || [])
	check(c.code in rows, `wanted ${c.code}: the layout lacks the key`);
for (const section of ['combined', 'after', 'layers'])
	check(
		(corpus[section] || []).filter((c) => !(c.dead in dead)).length <= 1,
		`${section} name several dead keys the layout lacks`
	);
check(
	(corpus.layers || []).some((c) => c.expected === true),
	'layers must hold a dead key that opens a layer'
);

for (const consumer of CONSUMERS) {
	const source = fs.existsSync(consumer.file) ? fs.readFileSync(consumer.file, 'utf8') : '';
	const name = path.relative(ROOT, consumer.file);
	check(source.includes(consumer.path), `${name} must read the phone layout corpus`);
	for (const section of [...SECTIONS, 'has_altgr'])
		check(source.includes(`"${section}"`), `${name} must replay the ${section} cases`);
}

if (errors.length > 0) {
	for (const error of errors) console.error(`[FAIL] ${error}`);
	process.exit(1);
}
console.log(`\x1b[32m[OK] phone layout corpus: ${checks} check(s) passed.\x1b[0m`);
