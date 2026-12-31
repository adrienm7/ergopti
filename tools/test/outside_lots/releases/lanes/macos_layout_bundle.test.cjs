// tools/test/outside_lots/releases/lanes/macos_layout_bundle.test.cjs

/**
 * ==============================================================================
 * MODULE: Native macOS Layout Bundle Test
 * DESCRIPTION:
 * The native check installs a generated layout on a Mac and types on it. This
 * goes through it with a home folder of its own and doubles for the compiler and
 * the probe: nothing a user installed is replaced, the layout of the check never
 * stays behind, and the icon and the vectors are the ones macOS is asked for.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const zlib = require('node:zlib');

const TOOL = require.resolve('../../../macos-layout-bundle-native.cjs');
const { build, iconPng, plan, MODIFIER_BITS } = require(TOOL);

/** Calls the command in this process, on what it takes for a Mac. */
function native(answer, prepare = () => {}, platform = 'darwin') {
	const home = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-layout-home-'));
	const { spawnSync } = childProcess;
	const real = { argv: process.argv, main: process.mainModule, platform: process.platform };
	const world = {
		home,
		work: path.join(home, 'work/inner'),
		folder: path.join(home, 'Library/Keyboard Layouts'),
		started: []
	};
	const [out, error] = [process.stdout.write, process.stderr.write];
	const { homedir } = os;
	os.homedir = () => home;
	childProcess.spawnSync = (command, args, options) => {
		world.started.push({ command, args, options });
		world.installed = fs.existsSync(world.folder) ? fs.readdirSync(world.folder) : [];
		return answer(command, world);
	};
	world.written = [];
	Object.defineProperty(process, 'platform', { value: platform });
	try {
		prepare(world);
		const Module = require('node:module');
		process.argv = [process.execPath, TOOL, '--native', world.work];
		process.stdout.write = (text) => world.written.push(['out', text]);
		process.stderr.write = (text) => world.written.push(['error', text]);
		const kept = require.cache[TOOL];
		delete require.cache[TOOL];
		try {
			// Loaded as the main module, so that its command runs here.
			Module._load(TOOL, null, true);
		} catch (reason) {
			world.reason = reason;
		} finally {
			process.stdout.write = out;
			process.stderr.write = error;
			require.cache[TOOL] = kept;
		}
		world.left = fs.existsSync(world.folder) ? fs.readdirSync(world.folder) : [];
		const read = (name) => fs.readFileSync(path.join(world.work, name), 'utf8');
		for (const name of ['plan.json', 'receipt.json'])
			if (fs.existsSync(path.join(world.work, name))) world[name] = read(name);
		return world;
	} finally {
		Object.defineProperty(process, 'platform', { value: real.platform });
		process.argv = real.argv;
		process.mainModule = real.main;
		os.homedir = homedir;
		childProcess.spawnSync = spawnSync;
		fs.rmSync(home, { recursive: true, force: true });
	}
}

const passes = (command) =>
	command === 'swiftc' ? { status: 0 } : { status: 0, stdout: '{"ok":1}', stderr: 'note' };

test('the layout is installed, typed on, then removed', () => {
	const { compiled, plan: wanted } = build();
	const seen = {};
	const world = native((command, { folder }) => {
		if (command === 'swiftc')
			seen.files = compiled.files.map((file) => fs.readFileSync(path.join(folder, file.path)));
		return passes(command);
	});
	assert.equal(world.reason, undefined);
	const name = compiled.files[0].path.split('/')[0];
	assert.deepEqual([world.installed, world.left], [[name], []]);
	const probe = path.join(world.work, 'layout-bundle-probe');
	assert.deepEqual(world.started, [
		{
			command: 'swiftc',
			args: ['-O', '-o', probe, TOOL.replace(/\.cjs$/, '.swift')],
			options: { stdio: 'inherit' }
		},
		{ command: probe, args: [path.join(world.work, 'plan.json')], options: { encoding: 'utf8' } }
	]);
	assert.equal(
		world['plan.json'],
		JSON.stringify({ bundle: path.join(world.folder, name), ...wanted }, null, 2)
	);
	assert.equal(world['receipt.json'], '{"ok":1}');
	assert.deepEqual(world.written, [
		['out', '{"ok":1}'],
		['error', 'note']
	]);
	compiled.files.forEach((file, index) => {
		const bytes =
			file.encoding === 'binary'
				? Buffer.from(file.bytes)
				: Buffer.from(file.text, file.encoding === 'utf16le' ? 'utf16le' : 'utf8');
		assert.deepEqual(seen.files[index], bytes, file.path);
	});
	const encodings = new Set(compiled.files.map((file) => file.encoding));
	assert.ok(encodings.has('binary') && encodings.size > 1);
});

test('a check that fails still leaves nothing installed', () => {
	const compiler = native(() => ({ status: 1 }));
	assert.match(compiler.reason.message, /the probe does not compile/);
	assert.deepEqual([compiler.started.length, compiler.left], [1, []]);
	const refused = native((command) => ({
		...passes(command),
		status: command === 'swiftc' ? 0 : 3
	}));
	assert.match(refused.reason.message, /macOS did not load or type the generated bundle/);
	assert.deepEqual([refused['receipt.json'], refused.left], ['{"ok":1}', []]);
});

test('a layout already installed is never replaced nor removed', () => {
	const name = build().compiled.files[0].path.split('/')[0];
	const world = native(passes, ({ folder }) =>
		fs.mkdirSync(path.join(folder, name), { recursive: true })
	);
	assert.match(world.reason.message, /^refusing to replace an installed /);
	assert.deepEqual([world.started, world.left], [[], [name]]);
	const elsewhere = native(passes, () => {}, 'linux');
	assert.match(elsewhere.reason.message, /the native check runs on macOS only/);
	assert.deepEqual([elsewhere.started, elsewhere.left], [[], []]);
});

test('a file that appears as the layout is written is kept, and nothing is typed', () => {
	const [first] = build().compiled.files;
	const { mkdirSync } = fs;
	const seen = {};
	fs.mkdirSync = (place, ...rest) => {
		const made = mkdirSync(place, ...rest);
		if (seen.file || !seen.folder || !String(place).startsWith(seen.folder)) return made;
		seen.file = path.join(seen.folder, first.path);
		fs.writeFileSync(seen.file, 'theirs');
		return made;
	};
	try {
		const world = native(
			(command) => passes(command),
			({ folder }) => (seen.folder = folder)
		);
		assert.deepEqual([world.reason.code, world.started], ['EEXIST', []]);
	} finally {
		fs.mkdirSync = mkdirSync;
	}
});

test('a layout the probe took away itself is no failure', () => {
	const name = build().compiled.files[0].path.split('/')[0];
	const world = native((command, { folder }) => {
		if (command !== 'swiftc') fs.rmSync(path.join(folder, name), { recursive: true });
		return passes(command);
	});
	assert.deepEqual([world.reason, world.left], [undefined, []]);
});

test('the icon is a plain square image macOS can read', () => {
	for (const [size, bytes] of [
		[32, Buffer.from(iconPng())],
		[3, Buffer.from(iconPng(3))]
	]) {
		assert.deepEqual([...bytes.subarray(0, 8)], [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10]);
		const chunks = [];
		for (let at = 8; at < bytes.length; ) {
			const length = bytes.readUInt32BE(at);
			const body = bytes.subarray(at + 4, at + 8 + length);
			assert.equal(bytes.readUInt32BE(at + 8 + length), zlib.crc32(body));
			chunks.push([body.subarray(0, 4).toString('latin1'), body.subarray(4)]);
			at += 12 + length;
		}
		assert.deepEqual(
			chunks.map(([type]) => type),
			['IHDR', 'IDAT', 'IEND']
		);
		assert.deepEqual([...chunks[0][1]], [0, 0, 0, size, 0, 0, 0, size, 8, 6, 0, 0, 0]);
		const row = Buffer.concat([Buffer.from([0]), Buffer.alloc(size * 4, 0xc0)]);
		assert.deepEqual(zlib.inflateSync(chunks[1][1]), Buffer.concat(Array(size).fill(row)));
		assert.equal(chunks[2][1].length, 0);
	}
});

/** A layout of one's own, to see how each key becomes a vector. */
const layout = (change = {}) => ({
	physical: {},
	remap: { KeyQ: 'KeyA', KeyX: 'KeyN' },
	layers: [
		{
			id: 'base',
			keys: {
				KeyA: { text: 'a' },
				KeyQ: { text: 'q' },
				KeyN: { dead: 'x' },
				KeyB: { text: 'bb' },
				KeyC: { text: '\u{1f600}' },
				IntlBackslash: { text: '<' },
				Backquote: { text: '@' }
			}
		},
		{ id: 'shift', keys: { KeyA: { text: 'A' } } },
		{ id: 'option', keys: { KeyA: { text: 'æ' } } }
	],
	dead_keys: [
		{ id: 'circumflex', rules: [{ input: 'e', text: 'ê' }] },
		{ id: 'circumflex_diaeresis', rules: [{ input: 'o', text: 'ỗ' }] },
		{ id: 'greek', rules: [{ input: 'a', text: 'α' }] }
	],
	...change
});
const report = {
	variants: ['iso', 'ansi'].map((variant) => ({
		variant,
		inputSource: `source.${variant}`,
		display: `Layout ${variant}`
	}))
};

test('each key types what the source says, where the rule puts it', () => {
	const { vectors, sources, names } = plan(layout(), report);
	assert.deepEqual(
		[sources, names],
		[
			['source.iso', 'source.ansi'],
			['Layout iso', 'Layout ansi']
		]
	);
	const { shift, caps_lock: caps, alt_right: option } = MODIFIER_BITS;
	assert.deepEqual([shift, caps, option], [2, 4, 64]);
	const told = (variant) =>
		vectors
			.filter((one) => one.variant === variant)
			.map(({ name, keys, expected, input_source: source }) => {
				assert.equal(source, `source.${variant}`);
				return [name, keys.map(({ code, modifiers }) => [code, modifiers]), expected];
			});
	const codes = Object.fromEntries(
		told('iso')
			.filter(([, keys]) => keys.length === 1)
			.map(([name, [[code]]]) => [name.split(':').at(-1), code])
	);
	assert.deepEqual(
		told('iso').map(([name, keys, expected]) => [name, keys.map(([, bits]) => bits), expected]),
		[
			['base:none:KeyA', [0], 'a'],
			['base:none:KeyC', [0], '\u{1f600}'],
			['base:none:IntlBackslash', [0], '<'],
			['base:none:Backquote', [0], '@'],
			['shift:shift:KeyA', [shift], 'A'],
			['shift:caps_lock:KeyA', [caps], 'A'],
			['option:alt_right:KeyA', [option], 'æ'],
			['remap:KeyQ', [0], 'a'],
			['dead:circumflex+e', [0, 0], 'ê'],
			['dead:circumflex+diaeresis+o', [0, 0, 0], 'ỗ'],
			['dead:option-greek+a', [option, 0], 'α']
		]
	);
	const place = (variant, name) => told(variant).find(([one]) => one === name)[1][0][0];
	// On ANSI hardware, the extra ISO key trades places with the one named.
	const [extra, back] = ['base:none:IntlBackslash', 'base:none:Backquote'];
	assert.deepEqual(
		[place('ansi', extra), place('ansi', back)],
		[place('iso', back), place('iso', extra)]
	);
	assert.notEqual(place('iso', extra), place('iso', back));
	assert.equal(place('ansi', 'base:none:KeyA'), place('iso', 'base:none:KeyA'));
	// A sequence presses the key that types the letter once the keys are moved.
	const last = told('iso').at(-1)[1];
	assert.equal(last[1][0], codes.KeyQ);
	const moved = plan(
		layout({
			remap: undefined,
			physical: { ansi_extra_key: 'KeyC', ansi_swaps: [['KeyC', 'KeyA']] }
		}),
		report
	).vectors;
	const at = (variant, name) =>
		moved.find((one) => one.variant === variant && one.name === name).keys[0].code;
	assert.equal(at('ansi', extra), at('iso', 'base:none:KeyA'));
	assert.equal(at('ansi', 'base:none:KeyA'), at('iso', 'base:none:KeyC'));
	assert.equal(at('ansi', back), at('iso', back));
	const unknown = layout();
	unknown.layers[0].keys.KeyNone = { text: 'x' };
	assert.throws(() => plan(unknown, report), /no macOS code for KeyNone/);
});

test('the command writes its plan, or says how it is used', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-layout-plan-'));
	const command = (...words) => {
		const { status, stdout, stderr } = childProcess.spawnSync(process.execPath, [TOOL, ...words], {
			encoding: 'utf8'
		});
		return [status, stdout, stderr];
	};
	const out = path.join(folder, 'plan.json');
	try {
		assert.deepEqual(command('--plan', out), [0, '', '']);
		assert.equal(fs.readFileSync(out, 'utf8'), `${JSON.stringify(build().plan, null, 2)}\n`);
		const usage = 'Usage: macos-layout-bundle-native.cjs --plan <out.json> | --native <work-dir>\n';
		for (const words of [[], ['--plan'], ['--native'], ['--other', out]])
			assert.deepEqual(command(...words), [2, '', usage]);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
