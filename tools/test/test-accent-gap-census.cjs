// tools/test/test-accent-gap-census.cjs

/**
 * ==============================================================================
 * MODULE: Accent Gap Census Test
 * DESCRIPTION:
 * Plants autocorrection rules and frequency lists, then states which accented
 * words the census proposes, which it skips and why. The words are typed
 * through the real hotstring engine.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const { main } = require('../audit/hotstring-accent-gaps.cjs');
const { rel } = require('../lib/repo-paths.cjs');

const CATALOGUE = `${rel('ergoptia.shared')}/hotstrings/data/catalogue`;

const rule = (trigger, output, flags = '') =>
	`[[words]]\n"${trigger}" = { output = "${output}"${flags} }\n`;

const counts = (words) =>
	Object.entries(words)
		.map(([w, n]) => `${w} ${n}\n`)
		.join('');

/** Runs the census on a planted checkout; the lines it printed. */
async function census({ french, english = {}, neutral = '', own = '' }, argv = []) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'accent-census-'));
	const write = (file, text) => {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), text);
	};
	const printed = [];
	const { log } = console;
	try {
		// A separator and a section the file never declares hold no rule.
		const meta = '[_meta]\nsections_order = ["words", "-", "absent"]\n';
		write(
			`${CATALOGUE}/autocorrection.toml`,
			`${meta}${neutral}[["-"]]\n"cote" = { output = "côte" }\n`
		);
		write(`${CATALOGUE}/french/autocorrection.toml`, `${meta}${own}`);
		const lists = `${rel('corpus.languages')}`;
		write(`${lists}/french/frequency/opensubtitles_2018/fr_50k.txt`, french);
		write(`${lists}/english/frequency/opensubtitles_2018/en_50k.txt`, counts(english));
		console.log = (line) => printed.push(line);
		await main(argv, { root });
	} finally {
		console.log = log;
		fs.rmSync(root, { recursive: true, force: true });
	}
	return printed;
}

/** What is proposed: a frequent accented word no rule corrects. */
async function candidates() {
	const french = counts({
		bête: 900,
		fête: 300,
		tête: 299,
		âne: 800,
		où: 5000,
		côte: 700,
		'peut-être': 9000,
		ête2: 9000,
		'2ête': 9000,
		maison: 9000,
		île: 600,
		chaîne: 500,
		goût: 400,
		maïs: 450
	});
	const printed = await census({
		french: `${french}\n  \nlonely\n  août   350  \n`,
		neutral: rule('ile', 'île', ', is_word = true'),
		own: rule('chaine', 'chaîne', ', auto_expand = true') + rule('gout', 'goût')
	});
	// In the order of the frequency list.
	assert.deepEqual(printed, [
		'# 6 candidate(s), French count >= 300',
		'add\tbete\tbête\t900',
		'add\tfete\tfête\t300',
		'add\tane\tâne\t800',
		'add\tcote\tcôte\t700',
		'add\tmais\tmaïs\t450',
		'add\taout\taoût\t350',
		'# 0 skipped'
	]);
}

/** What is left out, each with its reason. */
async function skipped() {
	const reviewed = ['pêché', 'pêchés', 'mûre', 'mûres', 'tâchez', 'ailô', 'câlisse'];
	const french = {
		...Object.fromEntries(reviewed.map((word) => [word, 1000])),
		// A fifth of the accented count, and never below a hundred.
		crête: 1000,
		crete: 200,
		prêt: 1000,
		pret: 199,
		rôle: 300,
		role: 100,
		dôme: 300,
		dome: 99,
		// An English word is one the English corpus counts two thousand times.
		hôtel: 800,
		pâte: 800,
		bûche: 800
	};
	const printed = await census({
		french: counts(french),
		english: { hotel: 2000, pate: 1999 },
		own: rule('buche', 'bouche')
	});
	assert.deepEqual(printed.slice(0, 5), [
		'# 3 candidate(s), French count >= 300',
		'add\tpret\tprêt\t1000',
		'add\tdome\tdôme\t300',
		'add\tpate\tpâte\t800',
		'# 11 skipped'
	]);
	const reasons = Object.fromEntries(
		printed.filter((l) => l.startsWith('skip')).map((l) => [l.split('\t')[2], l.split('\t')[3]])
	);
	assert.deepEqual(reasons, {
		pêché: '« peché » is « péché » (sin) typed without its accent',
		pêchés: '« pechés » is « péchés » (sins) typed without its accent',
		mûre: '« mure » is a form of « murer »',
		mûres: '« mures » is a form of « murer »',
		tâchez: '« tachez » is a form of « tacher » (to stain)',
		ailô: 'subtitle noise, no French word',
		câlisse: 'Quebec swear word, not a catalogue rule',
		crête: '« crete » is a French word too (200)',
		rôle: '« role » is a French word too (100)',
		hôtel: '« hotel » is an English word (2000)',
		bûche: 'a rule of that trigger writes something else'
	});
}

/** Every accented letter is typed without its accent. */
async function letters() {
	const words = ['noël', 'maïs', 'croûte', 'capharnaüm', 'aÿe', 'sœur', 'âge', 'dû'];
	const french = `${counts(Object.fromEntries(words.map((word) => [word, 900])))}âne\n`;
	const printed = await census({ french });
	assert.deepEqual(
		printed.filter((line) => line.startsWith('add')).map((line) => line.split('\t')[1]),
		['noel', 'mais', 'croute', 'capharnaum', 'aye', 'soeur', 'age']
	);
}

/** How a rule is read: what it matches, where and when. */
async function flags() {
	const words = ['gâteau', 'bâteau', 'noël', 'pâte', 'traîne', 'côte', 'hâte'];
	const strict = ', is_case_sensitive_strict = true';
	const printed = await census({
		french: counts(Object.fromEntries(words.map((word) => [word, 900]))),
		own: [
			// Expands as soon as typed, inside a word; without the flag, at its end.
			rule('gat', 'gât', ', auto_expand = true'),
			rule('bat', 'bât'),
			// A strict trigger matches its own case only; any other rule, every case.
			rule('Noel', 'noël', strict),
			rule('Cote', 'côte'),
			// A word rule does not fire inside a longer word.
			rule('ate', 'âte', ', is_word = true'),
			rule('aine', 'aîne', ', auto_expand = true'),
			rule('hate', 'hâte', strict)
		].join('')
	});
	assert.deepEqual(printed, [
		'# 2 candidate(s), French count >= 300',
		'add\tbateau\tbâteau\t900',
		'add\tpate\tpâte\t900',
		'# 1 skipped',
		'skip\tnoel\tnoël\ta rule of that trigger writes something else'
	]);
}

/** `--min` moves the floor, and takes a positive integer only. */
async function floor() {
	const french = counts({ bête: 5, fête: 4 });
	assert.deepEqual(await census({ french }, ['x', '--min=5']), [
		'# 1 candidate(s), French count >= 5',
		'add\tbete\tbête\t5',
		'# 0 skipped'
	]);
	for (const bad of ['--min=0', '--min=1.5', '--min=a', '--min='])
		await assert.rejects(census({ french }, [bad]), { message: '--min needs a positive integer' });
	assert.equal((await census({ french }, ['--min=1']))[0], '# 2 candidate(s), French count >= 1');
}

/** The command reads this repository, and fails loudly. */
function command() {
	const script = require.resolve('../audit/hotstring-accent-gaps.cjs');
	const run = (args) => execFileSync(process.execPath, args, { encoding: 'utf8', stdio: 'pipe' });
	assert.equal(run(['-e', `require(${JSON.stringify(script)})`]), '');
	assert.match(run([script]), /^# \d+ candidate\(s\), French count >= 300\n/);
	assert.throws(
		() => run([script, '--min=no']),
		(error) => {
			assert.equal(error.status, 1);
			assert.match(error.stderr, /--min needs a positive integer/);
			return true;
		}
	);
}

(async () => {
	await candidates();
	await skipped();
	await letters();
	await flags();
	await floor();
	command();
	console.log('accent gap census: ok');
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
