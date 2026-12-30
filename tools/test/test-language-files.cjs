// tools/test/test-language-files.cjs

/**
 * ==============================================================================
 * MODULE: Language Files Of The Phone Keyboards
 * DESCRIPTION:
 * Holds the reference of the language files (language-file-*.cjs) to the
 * cases both phone keyboards replay, and the generator to what a publication must
 * be: only what changed, under a name no earlier release has, readable by a phone,
 * and never started but by the owner.
 *
 * ROOT CAUSE ENCODED:
 * The size and the digest of the words were written in the application: a new word
 * reached nobody before a new application, and one format could never follow another.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const YAML = require('yaml');
const Build = require('../build/build-language-files.cjs');
const Signature = require('../build/update-asset-signature.cjs');
const Catalog = require('../lib/language-file-catalog.cjs');
const Contents = require('../lib/language-file-contents.cjs');
const Keep = require('../lib/language-file-keeper.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const Words = require('../lib/published-words.cjs');

const TOUCH = repoPaths.abs('packages', 'features', 'touch-keyboard');
const policy = Catalog.loadPolicy();
const cases = JSON.parse(
	fs.readFileSync(path.join(TOUCH, 'tests', 'common', 'unit', 'language_files.cases.json'), 'utf8')
);

/** Every list of cases is there, and no name serves twice. */
function checkLists() {
	for (const [list, least] of Object.entries({
		catalogs: 35,
		plans: 14,
		looks: 12,
		networks: 6,
		stories: 23
	})) {
		const ids = cases[list].map(({ id }) => id);
		assert.ok(ids.length >= least, `${list}: only ${ids.length} cases`);
		assert.equal(new Set(ids).size, ids.length, `${list}: a name serves twice`);
	}
	assert.notEqual(cases.public_key, Signature.loadPolicy().public_key_spki_base64);
}

function checkCatalogs() {
	for (const { id, text, known, verdict, sequence, pad_to: size } of cases.catalogs) {
		const bytes = Buffer.from(size ? text.padEnd(size) : text);
		const answer = Catalog.open(policy, bytes, cases.public_key, known);
		assert.equal(answer.verdict, verdict, id);
		assert.equal(answer.catalog?.sequence, sequence, id);
	}
}

function checkPlans() {
	for (const { id, catalog, held, languages, inside, ...expected } of cases.plans) {
		const { take, fetch, ...rest } = Keep.plan(policy, catalog, held, languages, inside);
		const names = (entries) => entries.map(({ file }) => file);
		assert.deepEqual({ take: names(take), fetch: names(fetch), ...rest }, expected, id);
	}
}

function checkTimes() {
	for (const { id, wait, ...state } of cases.looks)
		assert.equal(Keep.waitBeforeLook(policy, state), wait, id);
	for (const { id, may, ...state } of cases.networks)
		assert.equal(Keep.mayTransfer(state), may, id);
}

/** What a step does; its answer is compared. */
function done(keeper, { begin, network, end, fails, choose, restart, install, inside }) {
	if (inside) return keeper.install(install && Buffer.from(install), inside);
	if (begin) return keeper.begin(begin, network);
	if (choose) return keeper.choose(choose);
	if (restart) return keeper.restart();
	return keeper.end(fails ?? Buffer.from(end, 'base64'));
}

function checkStories() {
	for (const { id, languages, steps } of cases.stories) {
		const keeper = new Keep.Keeper(policy, cases.public_key, languages);
		steps.forEach((step, i) => {
			const at = `${id}, step ${i + 1}`;
			assert.equal(done(keeper, step), step.answer, at);
			if (!step.held) return;
			assert.deepEqual(keeper.held, step.held, at);
			assert.deepEqual(
				keeper.plan().fetch.map(({ file }) => file),
				step.missing,
				at
			);
		});
	}
}

/** The parts of a content come back as they were, and a content that lost a byte is refused. */
function checkParts() {
	const parts = ['a\nb', 'é', ''].map((part) => Buffer.from(part));
	const content = Catalog.join(parts);
	assert.deepEqual(Catalog.split(content), parts);
	for (const wrong of [
		content.subarray(0, -1),
		Buffer.concat([content, parts[0]]),
		Buffer.from('x')
	])
		assert.throws(() => Catalog.split(wrong), /language file/);
	assert.deepEqual(Catalog.unpack(Catalog.pack(content), content.length), content);
	assert.throws(() => Catalog.unpack(Catalog.pack(content), content.length - 1), RangeError);
}

const made = (text, format = 1) => ({
	kind: 'words',
	language: 'fr',
	format,
	content: Catalog.join([text, 'context', 'refused'])
});
const NOW = '2027-01-02T03:04:05Z';

/** A publication holds what changed, under the next number, and lists the rest where it already is. */
function checkNext() {
	const emojis = { kind: 'emoji-names', language: 'all', format: 1, content: Catalog.join(['a']) };
	const first = Build.next(policy, null, ['v1.0.0', 'emoji-fonts-9'], [made('one'), emojis], NOW);
	assert.equal(first.catalog.sequence, 1);
	assert.equal(first.catalog.published, NOW);
	assert.equal(first.files.size, 2);
	assert.equal(Build.next(policy, first.catalog, [], [made('one'), emojis], NOW), null);

	const later = '2027-02-01T00:00:00Z';
	const tags = ['language-files-1', 'language-files-4'];
	const second = Build.next(policy, first.catalog, tags, [made('two'), emojis], later);
	assert.equal(second.catalog.sequence, 5, 'a publication cut half-way took the number 4');
	const [words, names] = second.catalog.files;
	assert.deepEqual([...second.files.keys()], [words.file]);
	assert.deepEqual([words.release, words.date], ['language-files-5', '2027-02-01']);
	assert.deepEqual(names, first.catalog.files[1], 'what did not change stays where it is');

	// Packed otherwise, as another version of Node may: the words are the same, so nothing comes again.
	const repacked = structuredClone(first.catalog);
	repacked.files[0].sha256 = 'f'.repeat(64);
	assert.equal(Build.next(policy, repacked, [], [made('one'), emojis], NOW), null);

	const third = Build.next(policy, first.catalog, [], [made('one', 2), emojis], later);
	assert.deepEqual(
		third.catalog.files.map(({ kind, format }) => `${kind} ${format}`),
		['words 2', 'emoji-names 1', 'words 1'],
		'an application of last year keeps its format'
	);
}

/** An offline application carries the files of the catalog, whole, of the languages asked for, and never a model. */
async function checkCarried() {
	const keys = Signature.generateKeyPair();
	const slot = (kind, language) => ({
		kind,
		language,
		format: 1,
		content: Catalog.join(policy.kinds[kind].parts)
	});
	const all = [slot('words', 'fr'), slot('words', 'en'), slot('hotstrings', 'fr')];
	const shared = [slot('emoji-names', 'all'), slot('layouts', 'all')];
	const { catalog, files } = Build.next(policy, null, [], [...all, ...shared], NOW);
	catalog.files.push({ kind: 'model', language: 'fr', format: 1, file: 'model.gguf' });
	let text = Catalog.seal(policy, catalog, keys.privateKeyPem);
	const asked = [];
	const download = async (address) => {
		asked.push(address);
		return address === Catalog.addressOf(policy) ? text : files.get(address.split('/').at(-1));
	};
	const carry = (...languages) =>
		Build.carried(policy, keys.publicKeySpkiBase64, languages, download);
	assert.deepEqual([...(await carry()).keys()], [policy.catalog.file, ...files.keys()]);
	assert.ok(asked.every((address) => !address.includes('model')));
	assert.ok(asked[1].includes('/language-files-1/'));
	const english = [...(await carry('en')).keys()].map((name) => name.split('.', 2).join('.'));
	assert.deepEqual(english, ['language-files.txt', 'words.en', 'emoji-names.all', 'layouts.all']);
	await assert.rejects(carry('sv'), /no file is published for the language/);
	await assert.rejects(carry('all'), /no file is published for the language/);
	const [name] = files.keys();
	files.set(name, files.get(name).subarray(1));
	await assert.rejects(carry(), /cut/);
	const partial = Build.next(policy, null, [], all, NOW).catalog;
	text = Catalog.seal(policy, partial, keys.privateKeyPem);
	await assert.rejects(carry(), /emoji-names/);
	assert.ok(!Object.hasOwn(policy.kinds, 'model'), 'a model is always a download of its own');
}

/** The folder of a publication is refused as soon as a phone would refuse it. */
function checkFolder() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'language-files-'));
	const keys = Signature.generateKeyPair();
	const key = keys.publicKeySpkiBase64;
	try {
		const { catalog, files } = Build.next(policy, null, [], [made('one')], NOW);
		const [[name, bytes]] = files;
		const file = path.join(folder, name);
		const signed = path.join(folder, policy.catalog.file);
		fs.writeFileSync(file, bytes);
		fs.writeFileSync(signed, Catalog.seal(policy, catalog, keys.privateKeyPem));
		assert.deepEqual(Build.check(policy, key, folder), {
			release: 'language-files-1',
			files: [name]
		});
		assert.throws(() => Build.check(policy, cases.public_key, folder), /refused: unsigned/);

		fs.writeFileSync(file, bytes.subarray(1));
		assert.throws(() => Build.check(policy, key, folder), /is not the one of the catalog/);
		fs.writeFileSync(file, bytes);
		catalog.files[0].unpacked++;
		fs.writeFileSync(signed, Catalog.seal(policy, catalog, keys.privateKeyPem));
		assert.throws(() => Build.check(policy, key, folder), /length once unpacked/);
		catalog.sequence++;
		fs.writeFileSync(signed, Catalog.seal(policy, catalog, keys.privateKeyPem));
		assert.throws(() => Build.check(policy, key, folder), /brings no file/);
	} finally {
		fs.rmSync(folder, { recursive: true });
	}
}

/** Every kind is made with its parts, from a small copy of what the Android build prepares. */
function checkContents() {
	const assets = fs.mkdtempSync(path.join(os.tmpdir(), 'language-assets-'));
	const write = (name, text) => {
		fs.mkdirSync(path.dirname(path.join(assets, name)), { recursive: true });
		fs.writeFileSync(path.join(assets, name), text);
	};
	try {
		write('emoji-list.txt', '😀\n');
		write('emoji-names.bin', 'smile');
		write('layouts.txt', 'a\tA\nb\tB\n');
		write('index.json', '[]');
		write('scores.tsv', 'a\tfr');
		write('hotstrings/french_magickey.tsv', 'bjr\tbonjour\t0\t10\n');
		write('hotstrings/french_autocorrection.tsv', 'etait\tétait\t1\t10\nca\tça\t1\t10\n');
		write('hotstrings/rolls.tsv', 'hc\twh\t2\t10\n');
		const all = Contents.contents(policy, assets);
		const parts = (kind, language) =>
			Catalog.split(all.find((one) => one.kind === kind && one.language === language).content).map(
				String
			);
		assert.deepEqual(parts('layouts', 'all'), ['[]', 'a\tfr', 'a\tA\nb\tB\n']);
		assert.deepEqual(parts('emoji-names', 'all'), ['😀\n', 'smile']);
		assert.deepEqual(
			parts('hotstrings', 'fr')[0].split('\n').sort(),
			[
				'',
				'french_autocorrection\tca\tça\t1\t10',
				'french_autocorrection\tetait\tétait\t1\t10',
				'french_magickey\tbjr\tbonjour\t0\t10'
			],
			'those of no language stay in the application'
		);
		assert.deepEqual(
			all.filter(({ kind }) => kind === 'words').map(({ language }) => language),
			Object.keys(Words.LANGUAGES)
		);
		const [list, context, refused] = parts('words', 'fr');
		const { list: same } = Words.wordsOf('fr');
		assert.equal(list, String(same));
		assert.match(context, /^# Words in context/);
		assert.ok(refused.split('\n').length > 5);
		write('emoji-names.bin', '');
		assert.throws(() => Contents.contents(policy, assets), /emoji-names\.all: its parts/);
	} finally {
		fs.rmSync(assets, { recursive: true });
	}
}

/** The publication is the owner's alone, names every file by content, and moves the catalog last. */
function checkWorkflow() {
	const text = fs.readFileSync(
		repoPaths.abs('github.workflows', 'publish-language-files.yml'),
		'utf8'
	);
	const { on, jobs } = YAML.parse(text);
	assert.deepEqual(Object.keys(on), ['workflow_dispatch']);
	const [job] = Object.values(jobs);
	assert.match(job.if, /github\.actor == github\.repository_owner/);
	const order = [
		'build-language-files.cjs make',
		'build-language-files.cjs sign',
		'build-language-files.cjs check',
		'gh release create',
		'gh release download',
		'git -C "$RUNNER_TEMP/branch" push'
	].map((step) => text.indexOf(step));
	assert.ok(
		order.every((at, i) => at > (order[i - 1] ?? 0)),
		`order of the steps: ${order}`
	);
	for (const told of ['--prerelease', '--latest=false']) assert.ok(text.includes(told), told);
	assert.doesNotMatch(
		text,
		/push[^\n]*(--force|-f\b|"\+)/,
		'two publications: the later one stops'
	);
	// Its releases stand beside those of the app: no program may take one for a version.
	assert.doesNotMatch(policy.release, /^v?\d/);
	const { LASTING } = require('../ci/runner/finished-branches.cjs');
	assert.ok(
		LASTING.includes(policy.catalog.branch),
		'the cleaning of branches would delete the catalog'
	);
	assert.ok(text.includes(`branch=${policy.catalog.branch}\n`));
	assert.match(Catalog.addressOf(policy), /^https:\/\/raw\.githubusercontent\.com\/[^{}]+\.txt$/);
}

checkLists();
checkCatalogs();
checkPlans();
checkTimes();
checkStories();
checkParts();
checkNext();
checkFolder();
checkContents();
checkWorkflow();
checkCarried().then(() =>
	console.log('[PASS] language files: catalog, rules of a phone, publication, offline application')
);
