// tools/test/tools-codegen/m-s/migrate.test.cjs

/**
 * ==============================================================================
 * MODULE: Migrate Command Line Behaviour Tests
 * DESCRIPTION:
 * Drives the command over small fixture sources and a personal file in a
 * temporary folder: option refusals, preview, write, conflicts, undo, report,
 * remap files and tool detection.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO } = require('../helpers/script-tree.cjs');

const SCRIPT = require('#paths').abs('tools', 'migrate', 'migrate.cjs');
const { main, parseArguments } = require(SCRIPT);

const KNOWN = [
	'detect',
	'formats',
	'write',
	'undo',
	'format',
	'on-conflict',
	'category',
	'target',
	'report',
	'help'
];

const ESPANSO = 'matches:\n  - trigger: ":sig"\n    replace: "Regards"\n';
const KARABINER = JSON.stringify({
	profiles: [
		{
			name: 'Default',
			simple_modifications: [{ from: { key_code: 'caps_lock' }, to: [{ key_code: 'escape' }] }]
		}
	]
});

/** Runs a body with a private folder, removed afterwards. */
function sandbox(body) {
	const dir = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-g10-migrate-')));
	const put = (name, content) => {
		const file = path.join(dir, name);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, content);
		return file;
	};
	try {
		body(dir, put);
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
}

/** Calls main and returns its exit code and printed text. */
function call(argv) {
	const lines = [];
	const code = main(argv, (line) => lines.push(line));
	return { code, lines, text: lines.join('\n') };
}

/** Runs the script as a process whose home is a private folder. */
function cli(home, argv) {
	return spawnSync(process.execPath, [SCRIPT, ...argv], {
		encoding: 'utf8',
		cwd: home,
		env: {
			...process.env,
			HOME: home,
			USERPROFILE: home,
			XDG_CONFIG_HOME: path.join(home, '.config'),
			XDG_DATA_HOME: path.join(home, '.local/share')
		}
	});
}

// ==========================================
// ==========================================
// ======= 1/ Arguments ====================
// ==========================================
// ==========================================

test('arguments split into paths, flags and valued options', () => {
	assert.deepEqual(
		parseArguments(['a', '--write', '--category=My = one', 'b c', '--on-conflict=rename', '-x']),
		{
			options: { write: true, category: 'My = one', 'on-conflict': 'rename' },
			paths: ['a', 'b c', '-x']
		}
	);
	assert.deepEqual(parseArguments(['--target=']), { options: { target: '' }, paths: [] });
	// An option must be the whole argument.
	assert.deepEqual(parseArguments(['a--write', 'x=--y']).paths, ['a--write', 'x=--y']);
});

test('every documented option is accepted and any other one refused', () => {
	for (const name of KNOWN.filter((name) => name !== 'on-conflict'))
		assert.equal(parseArguments([`--${name}`]).options[name], true, name);
	assert.throws(() => parseArguments(['--wirte']), { message: 'migrate: unknown option --wirte' });
});

test('--on-conflict takes keep, replace or rename only', () => {
	for (const value of ['keep', 'replace', 'rename'])
		assert.equal(parseArguments([`--on-conflict=${value}`]).options['on-conflict'], value);
	for (const bad of ['--on-conflict=merge', '--on-conflict=', '--on-conflict'])
		assert.throws(() => parseArguments([bad]), {
			message: 'migrate: --on-conflict takes keep, replace, rename'
		});
});

// ==========================================
// ==========================================
// ======= 2/ Help and lists ===============
// ==========================================
// ==========================================

test('no path and no action prints the usage and exits 2; --help exits 0', () => {
	const bare = call([]);
	assert.equal(bare.code, 2);
	assert.match(bare.text, /npm run migrate -- --detect/);
	assert.match(bare.text, /--on-conflict=keep\|replace\|rename/);
	assert.doesNotMatch(bare.text, /^ \*|====|MODULE|'use strict'/m);
	assert.equal(call(['--write']).code, 2);
	const help = call(['--help']);
	assert.equal(help.code, 0);
	assert.equal(help.text, bare.text);
	sandbox((dir, put) => {
		const source = put('base.yml', ESPANSO);
		const target = path.join(dir, 'personal.toml');
		const run = call(['--help', source, '--write', `--target=${target}`]);
		assert.equal(run.code, 0);
		assert.equal(run.text, bare.text);
		assert.ok(!fs.existsSync(target), 'help imports nothing');
	});
});

test('--formats lists the hotstring readers and marks the remap readers', () => {
	const { code, lines } = call(['--formats']);
	assert.equal(code, 0);
	assert.ok(
		lines.some((line) => /^espanso {20}Espanso$/.test(line)),
		lines.join('\n')
	);
	const remaps = lines.filter((line) => line.endsWith(' (remaps)'));
	assert.ok(
		remaps.some((line) => /^karabiner\S* +.*Karabiner/.test(line)),
		lines.join('\n')
	);
	assert.ok(remaps.length < lines.length);
	for (const line of lines) assert.match(line.slice(0, 27), /^\S+ +$/, line);
});

test('--detect names the tools whose folder exists, or says none does', () => {
	sandbox((home) => {
		const none = cli(home, ['--detect']);
		assert.equal(none.status, 0, none.stderr);
		assert.equal(
			none.stdout,
			'No supported tool keeps its data in its default folder here; export from the tool instead.\n'
		);
	});
	if (process.platform !== 'linux') return;
	sandbox((home, put) => {
		put('.config/espanso/match/base.yml', ESPANSO);
		const found = cli(home, ['--detect']);
		assert.equal(found.status, 0, found.stderr);
		assert.ok(
			found.stdout.includes(`Espanso: ${path.join(home, '.config', 'espanso')}`),
			found.stdout
		);
		assert.doesNotMatch(found.stdout, /No supported tool/);
	});
});

test('the process reports a refusal on stderr with exit code 1 and usage with 2', () => {
	sandbox((home) => {
		const bad = cli(home, ['--nope']);
		assert.equal(bad.status, 1);
		assert.equal(bad.stderr, 'migrate: unknown option --nope\n');
		assert.equal(bad.stdout, '');
		const bare = cli(home, []);
		assert.equal(bare.status, 2);
		assert.match(bare.stdout, /--undo/);
	});
});

// ==========================================
// ==========================================
// ======= 3/ Import =======================
// ==========================================
// ==========================================

test('a preview prints the planned rows and writes nothing', () => {
	sandbox((dir, put) => {
		const source = put('base.yml', ESPANSO);
		const target = path.join(dir, 'personal.toml');
		const run = call([source, `--target=${target}`]);
		assert.equal(run.code, 0);
		assert.match(run.text, /base\.yml — Espanso/);
		assert.match(run.text, /^ {2}\+ :sig → "Regards" {2}#Imported \(new category\)$/m);
		assert.match(
			run.text,
			/\n1 new, 0 replaced, 0 renamed, 0 kept as they are, 1 new categories\./
		);
		assert.equal(run.lines.at(-1), `Preview only: add --write to import into ${target}.`);
		assert.ok(!fs.existsSync(target));
		assert.deepEqual(fs.readdirSync(dir), ['base.yml']);
	});
});

test('--write imports into the default category, then --undo removes the new file', () => {
	sandbox((dir, put) => {
		const source = put('base.yml', ESPANSO);
		const target = path.join(dir, 'out', 'personal.toml');
		const run = call([source, `--target=${target}`, '--write']);
		assert.equal(run.code, 0);
		assert.equal(run.lines.at(-1), `Imported into ${target}. Undo with: npm run migrate -- --undo`);
		const written = fs.readFileSync(target, 'utf8');
		assert.match(written, /^imported = "Imported"$/m);
		assert.match(written, /":sig" = \{ output = "Regards"/);
		const again = call([source, `--target=${target}`, '--write']);
		assert.match(again.text, /^ {2}= :sig → "Regards" {2}#imported$/m);
		assert.equal(again.lines.at(-1), 'Nothing to write.');
		assert.equal(fs.readFileSync(target, 'utf8'), written);
		const undone = call(['--undo', `--target=${target}`]);
		assert.equal(undone.code, 0);
		assert.equal(undone.text, 'removed the file the import created');
		assert.ok(!fs.existsSync(target));
	});
});

test('--category names the category, and a bare --category keeps the default', () => {
	sandbox((dir, put) => {
		const source = put('base.yml', ESPANSO);
		const named = call([source, `--target=${path.join(dir, 'a.toml')}`, '--category=Mails']);
		assert.match(named.text, /#Mails \(new category\)$/m);
		const bare = call([source, `--target=${path.join(dir, 'b.toml')}`, '--category']);
		assert.match(bare.text, /#Imported \(new category\)$/m);
	});
});

test('a conflicting trigger is kept by default, replaced or renamed on request', () => {
	sandbox((dir, put) => {
		const source = put('base.yml', ESPANSO);
		const other = put('other.yml', ESPANSO.replace('Regards', 'Cheers'));
		const target = path.join(dir, 'personal.toml');
		call([source, `--target=${target}`, '--write']);
		const original = fs.readFileSync(target, 'utf8');

		const kept = call([other, `--target=${target}`, '--write']);
		assert.match(kept.text, /^ {2}! :sig → "Cheers" {2}#.+ {2}\[keep\]$/m);
		assert.match(kept.text, /0 new, 0 replaced, 0 renamed, 1 kept/);
		assert.equal(fs.readFileSync(target, 'utf8'), original);

		const renamed = call([other, `--target=${target}`, '--on-conflict=rename']);
		assert.match(renamed.text, /\[rename\]$/m);
		assert.match(renamed.text, /0 new, 0 replaced, 1 renamed, 0 kept/);

		const replaced = call([other, `--target=${target}`, '--on-conflict=replace', '--write']);
		assert.match(replaced.text, /0 new, 1 replaced, 0 renamed, 0 kept/);
		const after = fs.readFileSync(target, 'utf8');
		assert.match(after, /Cheers/);
		assert.doesNotMatch(after, /Regards/);
		const backup = /Imported into .+ \(backup: (.+)\)\. Undo/.exec(replaced.lines.at(-1));
		assert.ok(backup, replaced.lines.at(-1));
		assert.equal(fs.readFileSync(backup[1], 'utf8'), original);

		assert.equal(call(['--undo', `--target=${target}`]).text, `restored ${backup[1]}`);
		assert.equal(fs.readFileSync(target, 'utf8'), original);
	});
});

test('--report writes the plan and its counts as JSON', () => {
	sandbox((dir, put) => {
		const source = put('base.yml', ESPANSO);
		const target = path.join(dir, 'personal.toml');
		const report = path.join(dir, 'report.json');
		call([source, `--target=${target}`, `--report=${report}`]);
		const text = fs.readFileSync(report, 'utf8');
		const data = JSON.parse(text);
		assert.equal(text, JSON.stringify(data, null, '\t') + '\n');
		assert.equal(data.target, target);
		assert.equal(data.summary.added, 1);
		assert.equal(data.groups[0].rows[0].item.trigger, ':sig');
		assert.ok(!fs.existsSync(target));
	});
});

test('--format forces a reader and an unrecognised file prints its structure only', () => {
	sandbox((dir, put) => {
		const target = `--target=${path.join(dir, 'personal.toml')}`;
		const unknown = put('mystery.zzz', 'secret-value-1234\n');
		const run = call([unknown, target]);
		assert.equal(run.code, 0);
		assert.match(run.text, /mystery\.zzz: format not recognized\. Structure only \(no values\):/);
		assert.doesNotMatch(run.text, /secret-value-1234/);
		assert.doesNotMatch(run.text, /remaps/);
		const script = put('a.ahk', '::btw::by the way\n');
		assert.match(call([script, target]).text, /a\.ahk — AutoHotkey\n {2}\+ btw/);
		const forced = call([script, target, '--format=espanso']);
		assert.match(forced.text, /a\.ahk — Espanso/);
		assert.match(forced.text, /\n0 new/);
	});
});

test('a path given relative to the working folder is read', () => {
	sandbox((dir, put) => {
		put('base.yml', ESPANSO);
		const run = cli(dir, ['base.yml', '--target=personal.toml', '--write']);
		assert.equal(run.status, 0, run.stderr);
		assert.ok(run.stdout.includes(`Imported into ${path.join(dir, 'personal.toml')}.`));
	});
});

test('a remap file gets its tap-hold report and imports no hotstring', () => {
	for (const extra of [[], ['--format=karabiner']]) {
		sandbox((dir, put) => {
			const source = put('karabiner.json', KARABINER);
			const target = path.join(dir, 'personal.toml');
			const run = call([source, `--target=${target}`, '--write', ...extra]);
			assert.equal(run.code, 0);
			assert.match(
				run.text,
				/karabiner\.json — remaps \(karabiner\): nothing is written; tap_hold\.toml belongs/
			);
			assert.match(run.text, /^ {2}✓ caps_lock \(\S+\) → \{.*\} {2}\S/m);
			assert.match(run.text, /Settings to copy into tap_hold\.toml .*:\n\n\S/);
			assert.doesNotMatch(run.text, /no equivalent|new categories|not recognized/);
			assert.ok(!fs.existsSync(target));
		});
	}
});

test('remaps without an equivalent are listed with their reason', () => {
	sandbox((dir, put) => {
		const source = put(
			'karabiner.json',
			KARABINER.replace('"escape"', '"application_launcher_xyz"')
		);
		const run = call([source, `--target=${path.join(dir, 'p.toml')}`]);
		assert.match(run.text, /^ {2}✗ \S+ \(\S+\) → cannot: \S+ {2}\S/m);
		assert.match(run.text, /\nThe application has no equivalent for these remaps\./);
		assert.doesNotMatch(run.text, /Settings to copy/);
	});
});

test('skipped snippets are listed with their code, label and place', () => {
	sandbox((dir, put) => {
		const source = put('a.ahk', '::btw::by the way\n::run::\n{\n\tRun "notepad"\n}\n');
		const run = call([source, `--target=${path.join(dir, 'p.toml')}`]);
		assert.match(run.text, /^ {2}- skipped \([a-z_]+\): \S+ {2}\S/m, run.text);
	});
});

test('a script holding remaps and hotstrings gets both reports', () => {
	sandbox((dir, put) => {
		const source = put('both.ahk', 'CapsLock::Esc\n::btw::by the way\n');
		const run = call([source, `--target=${path.join(dir, 'p.toml')}`]);
		assert.match(run.text, /both\.ahk — remaps \(autohotkey_remaps\)/);
		assert.match(run.text, /both\.ahk — AutoHotkey\n {2}\+ btw → "by the way"/);
	});
});

test('warnings and approximated translations are flagged', () => {
	sandbox((dir, put) => {
		const target = `--target=${path.join(dir, 'p.toml')}`;
		const bytes = put('enc.ahk', Buffer.from([0x3a, 0x3a, 0x61, 0x3a, 0x3a, 0xff, 0x0a]));
		assert.match(call([bytes, target]).text, /^ {2}\? encoding_replaced: enc\.ahk$/m);
		const dated = put(
			'l.yml',
			'matches:\n  - trigger: ":d"\n    replace: "{{v}}"\n    vars:\n' +
				'      - name: v\n        type: date\n        params: {format: "%e %Z"}\n'
		);
		assert.match(
			call([dated, target]).text,
			/ \(check: date_token_approximated, date_token_dropped\)$/m
		);
		const plain = put('base.yml', ESPANSO);
		assert.doesNotMatch(call([plain, target]).text, /check:|^ {2}[?-] /m);
	});
});
