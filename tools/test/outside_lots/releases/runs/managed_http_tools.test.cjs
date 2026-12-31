// tools/test/outside_lots/releases/runs/managed_http_tools.test.cjs

/**
 * ==============================================================================
 * MODULE: Managed HTTP Tools Admission Test
 * DESCRIPTION:
 * The proofs of the Linux updater run with two curl built or fetched for them.
 * This holds the admission of those tools, file by file, and the small command
 * the lane reads its counts, its paths and the cause of a failed setup from.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { ROOT, linux, pipe, program, repo, sha256 } = require('../../support/native_run_world.cjs');

const TOOL = require.resolve('../../../linux-managed-http-evidence.cjs');
const Evidence = require(TOOL);
const REFUSED = { message: 'Managed HTTP evidence refused.' };
const HEAD = 'a'.repeat(40);
const digestOf = (file) => sha256(fs.readFileSync(file));

/** Gives a case a folder of admitted tools, and the receipt that admits them. */
function withTools(act) {
	const parent = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'ergopti-tools-'));
	const root = path.join(parent, 'tools');
	fs.mkdirSync(root, { mode: 0o700 });
	const at = (...names) => path.join(root, ...names);
	try {
		const modern = program(at('modern/bin'), 'curl', 'modern');
		const legacy = program(at('legacy-root/usr/bin'), 'curl', 'legacy');
		const library = program(at('legacy-libraries'), 'libcurl.so.4', 'library');
		const pinsFile = path.join(parent, 'PINS.json');
		const pins = {
			legacy: {
				curl_file_sha256: digestOf(legacy),
				libraries: [{ soname: 'libcurl.so.4', file_sha256: digestOf(library) }]
			}
		};
		const tool = (file, version) => ({
			path: file,
			sha256: digestOf(file),
			actual_version: `curl ${version} (x86_64) libcurl/${version} OpenSSL/3.0.0`,
			actual_loader_closure: 'libssl.so.3 => /usr/lib/libssl.so.3'
		});
		const receipt = {
			schema_version: 1,
			state: 'tools_admitted',
			native_30_qualification: 'UNEXECUTED',
			openssl_sdk_prefix: '/usr',
			tools: { modern: tool(modern, '8.14.1'), legacy: tool(legacy, '7.88.1') },
			legacy_library_path: at('legacy-libraries'),
			inherited_library_suffix_preserved: true
		};
		const world = { parent, root, at, modern, legacy, library, pins, pinsFile, receipt };
		world.file = at('TOOLS-ADMISSION.json');
		/** Writes both files as they are now, and asks for the environment. */
		world.write = () => {
			fs.writeFileSync(pinsFile, world.pinsText ?? JSON.stringify(pins));
			const text = JSON.stringify({ ...receipt, pins_sha256: digestOf(pinsFile) });
			fs.writeFileSync(world.file, text.padEnd(world.size ?? 0), { mode: 0o600 });
		};
		world.admit = () => Evidence.toolsForCI(world.file, root, pinsFile);
		world.write();
		act(world);
	} finally {
		if (!fs.lstatSync(root).isSymbolicLink()) fs.chmodSync(root, 0o700);
		fs.rmSync(parent, { recursive: true, force: true });
	}
}

const wanted = ({ modern, legacy, at }) => ({
	ERGOPTI_MANAGED_NATIVE_MODERN_CURL: modern,
	ERGOPTI_MANAGED_NATIVE_MODERN_SHA256: digestOf(modern),
	ERGOPTI_MANAGED_NATIVE_LEGACY_CURL: legacy,
	ERGOPTI_MANAGED_NATIVE_LEGACY_SHA256: digestOf(legacy),
	ERGOPTI_MANAGED_NATIVE_LEGACY_LIBRARY_PATH: at('legacy-libraries')
});

linux('the admitted tools are named to the lane', () =>
	withTools((world) => {
		assert.deepEqual(world.admit(), wanted(world));
		// Padded to the size that is still read, then one byte more.
		for (const size of [131072, 131073]) {
			world.size = size;
			world.write();
			if (size === 131072) assert.deepEqual(world.admit(), wanted(world));
			else assert.throws(world.admit, REFUSED);
		}
		world.size = 0;
		for (const size of [32768, 32769]) {
			world.pinsText = JSON.stringify(world.pins).padEnd(size);
			world.write();
			if (size === 32768) assert.deepEqual(world.admit(), wanted(world));
			else assert.throws(world.admit, REFUSED);
		}
	})
);

/** Replaces a file or a folder by a link to it. */
function linked(place) {
	fs.renameSync(place, `${place}-real`);
	fs.symlinkSync(`${place}-real`, place);
}

linux('a tool that is not the admitted file is not named', () => {
	for (const [name, spoil, refusal] of [
		[
			'the receipt is elsewhere',
			(world) => (world.file = path.join(world.parent, 'TOOLS-ADMISSION.json'))
		],
		['the folder is a link', ({ root }) => linked(root)],
		['the folder is open to a group', ({ root }) => fs.chmodSync(root, 0o750)],
		['the folder is closed to us', ({ root }) => fs.chmodSync(root, 0o500)],
		['the receipt is open to a group', ({ file }) => fs.chmodSync(file, 0o640)],
		[
			'the receipt has two names',
			({ file, parent }) => fs.linkSync(file, path.join(parent, 'other'))
		],
		['the receipt is a link', ({ file }) => linked(file)],
		['the pins are a link', ({ pinsFile }) => linked(pinsFile)],
		['the new curl is a link', ({ modern }) => linked(modern)],
		['the new curl changed', ({ modern }) => fs.appendFileSync(modern, 'more')],
		['the old curl changed', ({ legacy }) => fs.appendFileSync(legacy, 'more')],
		['the new curl does not start', ({ modern }) => fs.chmodSync(modern, 0o644), /^Error: EACCES/],
		['the libraries are a link', ({ at }) => linked(at('legacy-libraries'))],
		['a library changed', ({ library }) => fs.appendFileSync(library, 'more')],
		['a library is a link', ({ library }) => linked(library)]
	])
		withTools((world) => {
			spoil(world);
			const { file } = world;
			assert.throws(
				() => Evidence.toolsForCI(file, world.root, world.pinsFile),
				refusal ?? REFUSED,
				name
			);
		});
	// These are told by a receipt that agrees with them.
	const text = (file, tool) => {
		fs.writeFileSync(file, 'text', { mode: 0o755 });
		tool.sha256 = digestOf(file);
	};
	for (const [name, spoil] of [
		['the new curl is no program', ({ modern, receipt }) => text(modern, receipt.tools.modern)],
		['a pin is no digest', ({ pins }) => (pins.legacy.libraries[0].file_sha256 = 'x')],
		[
			'a library is named by a path',
			({ pins, at, library }) => {
				fs.mkdirSync(at('legacy-libraries/more'));
				fs.copyFileSync(library, at('legacy-libraries/more/libcurl.so.4'));
				pins.legacy.libraries[0].soname = 'more/libcurl.so.4';
			}
		]
	])
		withTools((world) => {
			spoil(world);
			world.write();
			assert.throws(world.admit, REFUSED, name);
		});
	withTools((world) => {
		const { getuid } = process;
		process.getuid = () => getuid.call(process) + 1;
		try {
			assert.throws(world.admit, REFUSED, 'the folder is of somebody else');
		} finally {
			process.getuid = getuid;
		}
	});
	withTools(({ parent, root, pinsFile }) => {
		const through = path.join(parent, 'through');
		fs.symlinkSync(parent, through);
		const other = path.join(through, 'tools');
		assert.throws(
			() => Evidence.toolsForCI(path.join(other, 'TOOLS-ADMISSION.json'), other, pinsFile),
			REFUSED,
			`only ${root} is the folder`
		);
	});
});

linux('a file is no folder of tools, nor one of libraries, even asked for nothing', () => {
	withTools((world) => {
		fs.rmSync(world.root, { recursive: true });
		fs.writeFileSync(world.root, '', { mode: 0o700 });
		assert.throws(world.admit, REFUSED);
	});
	withTools((world) => {
		const libraries = world.at('legacy-libraries');
		fs.rmSync(libraries, { recursive: true });
		fs.writeFileSync(libraries, '');
		world.pins.legacy.libraries = [];
		world.write();
		assert.throws(world.admit, REFUSED);
	});
});

linux('a file or a folder that changes while it is read is refused', () => {
	const { lstatSync } = fs;
	const changed = (place, change, time) =>
		withTools((world) => {
			const file = place(world);
			let seen = 0;
			fs.lstatSync = (name, ...rest) => {
				const fact = lstatSync(name, ...rest);
				if (name !== file || ++seen !== time) return fact;
				return Object.assign(Object.create(Object.getPrototypeOf(fact)), fact, change(fact));
			};
			try {
				assert.throws(world.admit, REFUSED);
			} finally {
				fs.lstatSync = lstatSync;
			}
		});
	const S_IFREG = 0o100000n;
	const facts = [
		({ dev }) => ({ dev: dev + 1n }),
		({ ino }) => ({ ino: ino + 1n }),
		({ mode }) => ({ mode: mode ^ 0o100n }),
		({ uid }) => ({ uid: uid + 1n })
	];
	for (const change of [
		...facts,
		({ size }) => ({ size: size + 1n }),
		({ nlink }) => ({ nlink: nlink + 1n }),
		({ mode }) => ({ mode: mode - S_IFREG + 0o040000n })
	])
		changed(({ pinsFile }) => pinsFile, change, 2);
	// Its size when it was opened is the number of bytes read.
	changed(
		({ pinsFile }) => pinsFile,
		({ size }) => ({ size: size - 1n }),
		1
	);
	for (const change of [...facts, ({ mode }) => ({ mode: mode - 0o040000n + S_IFREG })])
		changed(({ root }) => root, change, 2);
});

test('the receipt of the tools says all of it, and nothing else', () =>
	withTools(({ receipt, root, modern }) => {
		const pins = '6'.repeat(64);
		const legacy = receipt.tools.legacy.sha256;
		const base = { ...receipt, pins_sha256: pins };
		const read = (value, ...more) => {
			const [where = root, digest = pins, old = legacy] = more;
			return Evidence.readToolEnvironment(
				typeof value === 'string' ? value : JSON.stringify(value),
				where,
				digest,
				old
			);
		};
		assert.equal(read(base).ERGOPTI_MANAGED_NATIVE_MODERN_CURL, modern);
		const tool = (name, change) => ({
			...base,
			tools: { ...base.tools, [name]: { ...base.tools[name], ...change } }
		});
		const version = (text) => tool('modern', { actual_version: text });
		const full = 'x'.repeat(65536);
		assert.ok(read(tool('modern', { actual_loader_closure: full })));
		assert.ok(read(version('curl 8.14.1 a\tlibcurl/8.14.1  OpenSSL/3')));
		for (const value of [
			{ ...base, schema_version: 2 },
			{ ...base, state: 'other' },
			{ ...base, native_30_qualification: 'EXECUTED' },
			{ ...base, openssl_sdk_prefix: '/opt' },
			{ ...base, inherited_library_suffix_preserved: false },
			{ ...base, legacy_library_path: '/other' },
			{ ...base, more: 1 },
			{ ...base, tools: { modern: base.tools.modern } },
			{ ...base, tools: [base.tools.modern, base.tools.legacy] },
			'text',
			'null',
			'7',
			tool('modern', { path: '/other/curl' }),
			tool('modern', { more: 1 }),
			tool('modern', { sha256: 'x' }),
			tool('modern', { sha256: `${legacy}1` }),
			tool('modern', { sha256: `x${legacy}` }),
			tool('modern', { sha256: [legacy] }),
			tool('legacy', { sha256: '1'.repeat(64) }),
			tool('modern', { actual_version: 7 }),
			version('curl 8.14.1 a libcurl/8.14.1\nOpenSSL/3'),
			version('curl 8.14.1 a libcurl/8.14.1\rOpenSSL/3'),
			version('curl 8.14.1 a libcurl/8.14.1 OpenSSL/3 \0'),
			version('curl 8.14.10 a libcurl/8.14.1 OpenSSL/3'),
			version('curl 8.14.1 a libcurl/8.14.10 OpenSSL/3'),
			version('curl 8.14.1 a libcurl/8.14.1 LibreSSL/3'),
			version('curl 8.14.1 a libcurl/8.14.1 xOpenSSL/3'),
			tool('modern', { actual_loader_closure: 7 }),
			tool('modern', { actual_loader_closure: '' }),
			tool('modern', { actual_loader_closure: `${full}x` }),
			tool('modern', { actual_loader_closure: 'libssl.so.3 => not found' })
		])
			assert.throws(() => read(value), REFUSED, JSON.stringify(value).slice(0, 400));
		for (const where of ['relative', 7, `${root}\n`, `${root}\r`, `${root}\0`, `${root}:x`]) {
			const moved = JSON.stringify(base).replaceAll(root, JSON.stringify(where).slice(1, -1));
			assert.throws(() => read(moved, where), REFUSED, JSON.stringify(where));
		}
		assert.throws(() => read(base, root, 'x'), REFUSED);
		assert.throws(() => read(tool('legacy', { sha256: 'x' }), root, pins, 'x'), REFUSED);
		assert.throws(() => Evidence.readToolEnvironment(7, root, pins, legacy), REFUSED);
		const text = JSON.stringify(base);
		assert.ok(read(text.padEnd(131072)));
		assert.throws(() => read(text.padEnd(131073)), REFUSED);
	}));

const line = (group, count) =>
	`[OK] Linux managed HTTP ${group}: ${count} actual native controls passed; 0 skipped.`;
/** What the native run prints when it passed, for this client. */
const counts = (native, head = HEAD) =>
	`${[
		line('retained output', 18),
		line('public transport', 31),
		`Linux managed HTTP source: ${head}; inventory ${'2'.repeat(64)}; native ${native}.`
	].join('\n')}\n`;

test('the counts are the ones of this commit and of this client', () => {
	const native = '3'.repeat(64);
	const good = counts(native);
	const { readNativeCounts } = Evidence;
	assert.deepEqual(readNativeCounts(good, HEAD, native), { output: 18, public: 31 });
	for (const text of [
		...good
			.split('\n')
			.slice(0, 3)
			.flatMap((row) => [good.replace(row, `x${row}`), good.replace(row, `${row}x`)]),
		`${good}\n`,
		good.replace('18 actual', '8 actual')
	])
		assert.throws(() => readNativeCounts(text, HEAD, native), REFUSED, text);
	for (const [text, head, digest] of [
		[7, HEAD, native],
		[good, [HEAD], native],
		[good, undefined, native],
		[counts(native, `${HEAD}a`), `${HEAD}a`, native],
		[good, `x${HEAD}`, native],
		[good, Object.create(null), native],
		[good, HEAD, 'x'],
		[good, HEAD, [native]]
	])
		assert.throws(() => readNativeCounts(text, head, digest), REFUSED);
});

test('a failed setup is told by its stage and its kind, in fixed words', () => {
	const stages = [
		...['arguments', 'pins-owner-admission', 'private-destination', 'bootstrap-client'],
		...['modern-source-fetch', 'modern-source-extract', 'openssl-sdk', 'modern-configure'],
		...['modern-build', 'modern-install', 'legacy-release-fetch', 'legacy-signature'],
		...['legacy-release-policy', 'legacy-index-fetch', 'legacy-index-parse'],
		...['legacy-package-identity', 'legacy-package-fetch', 'legacy-package-extract'],
		...['legacy-library-admission', 'modern-runtime-admission', 'legacy-runtime-admission'],
		...['receipt-publication', 'completion']
	];
	const kinds = [
		...['RuntimeError', 'FileNotFoundError', 'PermissionError', 'ValueError', 'TypeError'],
		...['KeyError', 'OSError', 'JSONDecodeError', 'LZMAError', 'TarReadError', 'SystemExit'],
		...['KeyboardInterrupt', 'NativeRefused', 'Other']
	];
	const told = (stage, kind) =>
		`{"schema_version":1,"state":"setup_failed","stage":"${stage}","error_class":"${kind}"}\n`;
	for (const [stage, kind] of [
		...stages.map((stage) => [stage, 'Other']),
		...kinds.map((kind) => ['arguments', kind])
	])
		assert.equal(
			Evidence.readSetupFailure(told(stage, kind)),
			`::error::Authenticated managed HTTP validation setup failed: stage=${stage}; kind=${kind}. Private diagnostics retained.\n`
		);
	for (const text of [
		told('', 'Other'),
		told('arguments', ''),
		told('arguments', 'Other').replace('1', '2'),
		told('arguments', 'Other').replace('setup_failed', 'x'),
		told('arguments', 'Other').replace('}', ',"more":1}'),
		told('arguments', 'Other').trimEnd(),
		'text',
		7
	])
		assert.throws(() => Evidence.readSetupFailure(text), REFUSED);
});

linux('the command answers one question at a time', () =>
	withTools((world) => {
		const command = (...words) => {
			const answer = spawnSync(process.execPath, [TOOL, ...words], { encoding: 'utf8' });
			return [answer.status, answer.stdout, answer.stderr];
		};
		const refused = [1, '', '[FAIL] Managed HTTP evidence admission refused.\n'];
		const client = repo('{ergoptia.linux}/core/network/adapters/curl_http_client.lua');
		const log = world.at('native.log');
		fs.writeFileSync(log, counts(digestOf(path.join(ROOT, client))));
		assert.deepEqual(command('--count', 'output', log, HEAD), [0, '18\n', '']);
		assert.deepEqual(command('--count', 'public', log, HEAD), [0, '31\n', '']);
		const failed = world.at('failed.json');
		const told =
			'{"schema_version":1,"state":"setup_failed","stage":"completion","error_class":"Other"}\n';
		fs.writeFileSync(failed, told, { mode: 0o600 });
		assert.deepEqual(command('--setup-diagnostic', failed), [
			0,
			Evidence.readSetupFailure(told),
			''
		]);
		const tools = ['--tools-env', world.file, world.root, world.pinsFile];
		assert.deepEqual(command(...tools), [
			0,
			Object.entries(wanted(world))
				.map(([name, value]) => `${name}=${value}\n`)
				.join(''),
			''
		]);
		const open = world.at('open.json');
		fs.writeFileSync(open, told, { mode: 0o644 });
		const big = world.at('big.log');
		fs.writeFileSync(big, `${fs.readFileSync(log, 'utf8')}${'x'.repeat(4097)}`);
		for (const words of [
			['--setup-diagnostic', open],
			['--count', 'other', log, HEAD],
			['--count', 'output', log, HEAD, 'more'],
			['--count', 'output', log],
			['--count', 'output', big, HEAD],
			['--setup-diagnostic', failed, 'more'],
			[...tools, 'more'],
			['--other', 'output', log, HEAD],
			['--other', failed],
			['--other', ...tools.slice(1)],
			[]
		])
			assert.deepEqual(command(...words), refused, words.join(' '));
	})
);

linux('the client of the count is read whole up to its bound', () =>
	withTools((world) => {
		const client = path.join(
			ROOT,
			repo('{ergoptia.linux}/core/network/adapters/curl_http_client.lua')
		);
		const [big, preload, log] = ['client.lua', 'preload.cjs', 'native.log'].map((name) =>
			world.at(name)
		);
		const support = require.resolve('../../support/native_run_world.cjs');
		fs.writeFileSync(
			preload,
			`require(${JSON.stringify(support)}).movedPlaces((name) =>
				name === ${JSON.stringify(client)} ? ${JSON.stringify(big)} : name);\n`
		);
		const bound = 8 * 1024 * 1024;
		for (const size of [bound, bound + 1]) {
			fs.writeFileSync(big, '');
			fs.truncateSync(big, size);
			fs.writeFileSync(log, counts(digestOf(big)));
			const { status, stdout } = spawnSync(
				process.execPath,
				['--require', preload, TOOL, '--count', 'output', log, HEAD],
				{ encoding: 'utf8' }
			);
			assert.deepEqual([status, stdout], size === bound ? [0, '18\n'] : [1, '']);
		}
	})
);

linux('a tool and a library are read whole up to their bound', () => {
	const bound = 32 * 1024 * 1024;
	for (const [name, agree] of [
		['modern', ({ modern, receipt }) => (receipt.tools.modern.sha256 = digestOf(modern))],
		['library', ({ library, pins }) => (pins.legacy.libraries[0].file_sha256 = digestOf(library))]
	])
		for (const size of [bound, bound + 1])
			withTools((world) => {
				fs.truncateSync(world[name], size);
				agree(world);
				world.write();
				if (size === bound) assert.ok(world.admit());
				else assert.throws(world.admit, REFUSED, name);
			});
	// A pin that is no digest is none, even when the receipt says the same.
	withTools(({ receipt, root }) => {
		const text = JSON.stringify({ ...receipt, pins_sha256: 'x' });
		const legacy = receipt.tools.legacy.sha256;
		assert.throws(() => Evidence.readToolEnvironment(text, root, 'x', legacy), REFUSED);
	});
	withTools((world) => {
		fs.rmSync(world.pinsFile);
		pipe(world.pinsFile);
		assert.throws(world.admit, REFUSED, 'the pins are a pipe');
	});
	// A folder of somebody else is refused, whenever it is looked at.
	withTools((world) => {
		const { lstatSync } = fs;
		fs.lstatSync = (name, ...rest) => {
			const fact = lstatSync(name, ...rest);
			if (name === world.root) fact.uid += 1n;
			return fact;
		};
		try {
			assert.throws(world.admit, REFUSED);
		} finally {
			fs.lstatSync = lstatSync;
		}
	});
});
