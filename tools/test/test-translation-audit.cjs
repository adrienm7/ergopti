// tools/test/test-translation-audit.cjs

/**
 * ==============================================================================
 * MODULE: Translation Key Audit
 * DESCRIPTION:
 * What the audit reads, reports and writes on a planted checkout.
 *
 * ROOT CAUSE ENCODED:
 * A driver folder that yielded no file was read as a driver without any
 * translation call, so the missing-key direction passed over it in silence.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const repoPaths = require('../lib/repo-paths.cjs');
const { shared, appPath } = require('../lib/paths.cjs');
const audit = require('../lint/audit-translations.cjs');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'translation-audit-'));
/** The planted copy of a file of this checkout. */
const at = (file) => path.join(root, path.relative(repoPaths.REPO_ROOT, file));
/** Writes a planted file, named by its place in this checkout. */
const plant = (file, text) => {
	fs.mkdirSync(path.dirname(at(file)), { recursive: true });
	fs.writeFileSync(at(file), text);
};
const json = (value) => JSON.stringify(value);
const lintFile = (name) => repoPaths.abs('tools.lint', name);
const BASELINE = lintFile('baselines/audit-translations-unused-baseline.json');
const app = (tree, file) => path.join(appPath(tree), file);
const tool = (file) => path.join(repoPaths.abs('tools'), file);

const manifestRows = Array.from(
	{ length: 150 },
	(_, row) => `Map("path", "feature.row_${row}", "description_key", "menu.row_${row}")`
).join('\n');

/** The keys each planted source names, and what else en.json holds. */
const CALLED = {
	windows: ['w.call', 'w.get', 'w.mod'],
	macos: ['m.call'],
	linux: ['l.tr', 'l.safe', 'l.i18n', 'l.mod', 'l.under'],
	common: ['s.lua', 's.js', 's.html', 's.title', 's.placeholder']
};
const NAMED = [
	'named.quoted',
	'named.back',
	// Named by the Lab's page in the phone applications alone.
	'phone.lab',
	'family.one',
	'built.day_2',
	'option.fast',
	'menu.about.frequency.daily',
	'manifest.key',
	// The first manifest row's label is read without its menu prefix.
	'row_0'
];

/** Plants a checkout where every key is defined and used. */
function plantCheckout(catalogueExtra = {}, baseline = []) {
	const keys = [...Object.values(CALLED).flat(), ...NAMED];
	const catalogue = Object.fromEntries(keys.map((key) => [key, 'text']));
	plant(
		shared('core/i18n/data/locales/en.json'),
		`\uFEFF${json({ ...catalogue, ...catalogueExtra })}`
	);
	plant(
		app('windows', 'a.ahk'),
		'\uFEFFt("w.call") i18n.get( "w.get" ) locale_mod.get(\'w.mod\')\n' +
			'; t("comment.ahk")\n/* t("comment.block") */\n' +
			't("category.computed") t("format.%s") tr("not.windows")\n'
	);
	plant(
		app('macos', 'deep/a.lua'),
		't("m.call")\n-- t("comment.lua")\n--[[\nt("comment.long")\n]]\n'
	);
	plant(
		app('linux', 'a.lua'),
		'tr("l.tr") i18n_safe("l.safe", x) I18n.get("l.i18n") locale_mod.get("l.mod") _t("l.under")\n' +
			't("prefix." .. name) obj.append("not.a.call") -- tr("comment.linux")\n'
	);
	plant(app('common', 'a.lua'), 't("s.lua")');
	plant(
		app('common', 'a.js'),
		't("s.js") // t("comment.js")\n/* t("comment.jsblock") */ x = "http://t"\n'
	);
	plant(
		app('common', 'a.html'),
		'<p data-i18n="s.html" data-i18n-title="s.title" data-i18n-placeholder="s.placeholder">'
	);
	plant(
		shared('menu/data/menu_manifest.json'),
		json({ rows: [null, 1, { i18n: 'manifest.key' }] })
	);
	plant(
		shared('updater/data/defaults.json'),
		json({ timing: { check_interval_presets: [{ code: 'daily' }] } })
	);
	plant(app('windows', '_generated/features_manifest.ahk'), manifestRows);
	plant(
		tool('names.py'),
		'"named.quoted" `named.back` \'family.\' "menu.about.frequency."\n`built.day_${name}`\n'
	);
	plant(path.join(repoPaths.abs('site'), 'a.svelte'), '<select data-i18n-option-prefix="option">');
	plant(path.join(repoPaths.abs('lab', 'src'), 'a.js'), "t('phone.lab')");
	plant(path.join(repoPaths.abs('packages'), 'a.json'), '{}');
	plant(BASELINE, json(baseline));
}

/** Runs the command on the planted checkout. */
function said(...argv) {
	const lines = [];
	const { log, error } = console;
	console.log = console.error = (line) => lines.push(line.replace(/\x1b\[\d+m/g, ''));
	try {
		return { status: audit.main(argv, root), lines };
	} finally {
		Object.assign(console, { log, error });
	}
}
const ok = (baselined) => ({
	status: 0,
	lines: [
		'[OK] All static translation keys are present in en.json.',
		`[OK] ${baselined} unused key(s) are baselined; none is new.`
	]
});
const UNUSED = '[ERROR] Translation keys no source uses (delete them from all 21 locales):';
const STALE =
	'[ERROR] Baseline keys that are used again or no longer exist (remove them from the baseline):';

try {
	plantCheckout();
	assert.deepEqual(said(), ok(0));

	// A comment between an accessor and its key hides nothing.
	for (const [text, extension] of [
		['t( ; note\n"k")', '.ahk'],
		['t(/* note */"k")', '.ahk'],
		['t(--[[ note ]]"k")', '.lua'],
		['t( -- note\n"k")', '.lua'],
		['t(/* note */"k")', '.js'],
		['t( // note\n"k")', '.js']
	])
		assert.deepEqual(audit.extractKeys(text, extension, false), ['k'], `${extension} ${text}`);
	// Only a script has `//` comments.
	assert.deepEqual(audit.extractKeys(' // <p data-i18n="k">', '.html', true), ['k']);

	// Every kind of source may name a key; a folder that is not one may not.
	const kinds = 'ahk lua js cjs mjs html toml json py applescript sh swift plist ps1 svelte';
	const named = kinds.split(' ').map((kind) => [`kind.${kind}`, tool(`named.${kind}`)]);
	const ignored = 'node_modules .git locales video build .claude .tmp docs tests'
		.split(' ')
		.map((folder) => [`ignored.${folder}`, tool(`${folder}/a.py`)]);
	// The application's other folders are not driver sources.
	ignored.push([
		'ignored.beside',
		path.join(path.dirname(path.dirname(appPath('common'))), 'aside', 'a.py')
	]);
	const planted = [...named, ...ignored];
	plantCheckout(Object.fromEntries(planted.map(([key]) => [key, 'text'])));
	for (const [key, file] of planted) plant(file, `"${key}"`);
	// A driver walk leaves installed, repository, generated and vendored files.
	const skipped = ['node_modules', '.git', '_generated', 'vendor'].map((folder) =>
		app('windows', `${folder}/call.ahk`)
	);
	for (const file of skipped) plant(file, 't("absent.skipped")');
	assert.deepEqual(said(), {
		status: 1,
		lines: [
			UNUSED,
			...ignored
				.map(([key]) => key)
				.sort()
				.map((key) => `  - ${key}`)
		]
	});
	for (const file of [...planted.map(([, file]) => file), ...skipped]) fs.rmSync(at(file));

	// Names that no source holds, wherever the audit must not look for them.
	const dead = ['dead.a', 'dead.b', 'dead.c', 'dead.d', 'dead.e', 'dead.f'];
	const extra = Object.fromEntries(dead.map((key) => [key, 'text']));
	plantCheckout(extra, ['dead.a']);
	plant(lintFile('baselines/locale-identical-to-english-allowlist.json'), '["dead.b"]');
	plant(repoPaths.abs('tools.ci', 'security/windows-exe-av-sites.json'), '["dead.c"]');
	plant(tool('big.json'), `"dead.d"${' '.repeat(3e6)}`);
	plant(tool('tests/a.py'), '"dead.e"');
	plant(tool('notes.md'), '"dead.f"');
	plant(app('windows', 'tests/a.ahk'), 't("comment.tests")');
	// A link to nothing is not a source. Creating one needs a privilege on Windows.
	if (process.platform !== 'win32') fs.symlinkSync('nowhere', at(tool('broken.py')));
	const fresh = ['dead.b', 'dead.c', 'dead.d', 'dead.e', 'dead.f'];
	assert.deepEqual(said(), { status: 1, lines: [UNUSED, ...fresh.map((key) => `  - ${key}`)] });
	plant(tool('big.json'), `"dead.d"${' '.repeat(3e6 - 7)}`);
	assert.ok(said().lines.includes('  - dead.d'), 'one byte over the limit is skipped');
	// A file of exactly the limit is still read.
	plant(tool('big.json'), `"dead.d"${' '.repeat(3e6 - 8)}`);
	assert.deepEqual(said().lines, [UNUSED, ...['b', 'c', 'e', 'f'].map((k) => `  - dead.${k}`)]);

	plantCheckout({}, ['gone.key']);
	assert.deepEqual(said(), { status: 1, lines: [STALE, '  - gone.key'] });
	plantCheckout({}, ['named.quoted', 'gone.key']);
	assert.deepEqual(said(), {
		status: 1,
		lines: [STALE, '  - named.quoted', '  - gone.key']
	});

	// A key each side names and en.json lacks, each file listed once.
	plantCheckout();
	const missing = [
		[app('windows', 'b.ahk'), 't("absent.win") t("absent.win")'],
		[app('linux', 'b.lua'), 'tr("absent.win")']
	];
	const others = [
		[app('common', 'b.html'), '<p data-i18n="absent.html">'],
		[app('windows', 'c.ahk'), 't("menu.about.frequency.weekly")'],
		// The other drivers have the one accessor shape.
		[app('macos', 'b.lua'), 'tr("absent.mac")']
	];
	for (const [file, text] of [...missing, ...others]) plant(file, text);
	plant(shared('menu/data/menu_manifest.json'), json([{ deep: { i18n: 'absent.menu' } }]));
	plant(
		shared('updater/data/defaults.json'),
		json({
			timing: {
				check_interval_presets: [{ code: 'daily' }, { code: 'weekly' }, { code: 'monthly' }]
			}
		})
	);
	const relative = (file) => path.relative(root, at(file));
	assert.deepEqual(said(), {
		status: 1,
		lines: [
			'[ERROR] Missing translation keys detected:',
			'  - absent.win referenced in:',
			...missing.map(([file]) => `      ${relative(file)}`),
			'  - menu.about.frequency.weekly referenced in:',
			`      ${relative(others[1][0])}`,
			'      Dynamic key check',
			'  - absent.html referenced in:',
			`      ${relative(others[0][0])}`,
			'  - absent.menu referenced in:',
			`      ${relative(shared('menu/data/menu_manifest.json')).split(path.sep).join('/')}`,
			'  - menu.about.frequency.monthly referenced in:',
			'      Dynamic key check',
			// The manifest no longer names its key, so it has become unused.
			UNUSED,
			'  - manifest.key'
		]
	});

	plant(shared('updater/data/defaults.json'), json({ timing: { check_interval_presets: [] } }));
	assert.throws(() => said(), { message: 'defaults.json declares no check_interval_presets.' });

	// Written baseline: the unused keys, sorted.
	for (const [file] of [...missing, ...others]) fs.rmSync(at(file));
	plantCheckout({ 'zz.dead': 'text', 'aa.dead': 'text' });
	assert.deepEqual(said('--write-baseline'), {
		status: 0,
		lines: [`wrote ${relative(BASELINE)} (2 key(s))`]
	});
	assert.equal(fs.readFileSync(at(BASELINE), 'utf8'), '[\n\t"aa.dead",\n\t"zz.dead"\n]\n');
	assert.deepEqual(said(), ok(2));
	// Writing the baseline does not forgive a missing key.
	plant(app('linux', 'b.lua'), 'tr("absent.key")');
	assert.equal(said('--write-baseline').status, 1);
	fs.rmSync(at(app('linux', 'b.lua')));

	// A driver that yields no file is a moved folder, not a driver without keys.
	for (const [tree, file] of [
		['windows', 'a.ahk'],
		['macos', 'deep/a.lua']
	]) {
		plantCheckout();
		fs.rmSync(at(app(tree, file)));
		if (tree === 'windows') fs.rmSync(at(app(tree, '_generated')), { recursive: true });
		assert.throws(() => audit.scanPlan(root), {
			message: `audit-translations: no source file under ${relative(appPath(tree))}.`
		});
	}
	fs.rmSync(at(appPath('linux')), { recursive: true });
	plantCheckout();
	fs.rmSync(at(appPath('linux')), { recursive: true });
	assert.throws(() => said(), /ENOENT/);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}

// The committed checkout, from the command line.
const run = spawnSync(process.execPath, [require.resolve('../lint/audit-translations.cjs')], {
	encoding: 'utf8'
});
assert.equal(run.status, 0, run.stderr);
assert.match(run.stdout, /none is new\./);
// Loading the module for its functions audits nothing.
const loaded = spawnSync(
	process.execPath,
	['-e', `require(${JSON.stringify(require.resolve('../lint/audit-translations.cjs'))})`],
	{ encoding: 'utf8' }
);
assert.deepEqual([loaded.status, loaded.stdout], [0, '']);
console.log('translation key audit: ok');
