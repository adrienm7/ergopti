// tools/test/run-linux-nix-native.cjs
/** Genuine Nix package admission through the existing physical command owner. */
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const crypto = require('node:crypto');
const ROOT = path.resolve(__dirname, '../..');
const PROBE = 'tools/test/fixtures/linux-nix-installed-runtime.lua';
const GIT_INVENTORY = 'tools/test/run-linux-nix-git-inventory.py';
// The nixpkgs metadata read reaches the GitHub API: three tries, 15 s then
// 30 s apart, each within the budget the single read had.
const NETWORK_PHASE_ATTEMPTS = 3;
const NETWORK_PHASE_PAUSE_MS = 15000;
const NETWORK_PHASE_BUDGET_MS = 180000;
const LABELS = Object.freeze([
	'installed shared root',
	'packaged LuaJIT and luv',
	'installed C backend ABI',
	'native GIO backend and compiled schema',
	'native OpenSSL NIST SHA256'
]);
const SUMMARY =
	'PASS native Nix installed runtime: 7 checks; 0 failed; 0 skipped; source and physical closure admitted.';
const sha = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
function refuse() {
	throw new Error('Nix native admission refused');
}
function bytes(filename, limit = 8 * 1024 * 1024) {
	const fact = fs.lstatSync(filename);
	if (!fact.isFile() || fact.isSymbolicLink() || fact.size > limit) refuse();
	return fs.readFileSync(filename);
}
/** Hash a pinned regular ELF in fixed chunks without inheriting source budgets. */
function nativeExecutableHash(filename) {
	const before = fs.lstatSync(filename, { bigint: true });
	const identity = (fact) => [
		fact.dev,
		fact.ino,
		fact.size,
		fact.mode,
		fact.nlink,
		fact.mtimeNs,
		fact.ctimeNs
	];
	const same = (fact) =>
		fact.isFile() &&
		!fact.isSymbolicLink() &&
		identity(fact).every((value, index) => value === identity(before)[index]);
	if (!same(before) || before.size < 4n || before.size > BigInt(Number.MAX_SAFE_INTEGER)) refuse();
	const descriptor = fs.openSync(
		filename,
		fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK
	);
	try {
		if (!same(fs.fstatSync(descriptor, { bigint: true }))) refuse();
		const hash = crypto.createHash('sha256');
		const chunk = Buffer.alloc(64 * 1024),
			magic = Buffer.alloc(4);
		let offset = 0;
		while (offset < Number(before.size)) {
			const count = fs.readSync(
				descriptor,
				chunk,
				0,
				Math.min(chunk.length, Number(before.size) - offset),
				offset
			);
			if (
				!Number.isSafeInteger(count) ||
				count <= 0 ||
				count > Math.min(chunk.length, Number(before.size) - offset)
			)
				refuse();
			if (offset < magic.length)
				chunk.copy(magic, offset, 0, Math.min(count, magic.length - offset));
			hash.update(chunk.subarray(0, count));
			offset += count;
		}
		if (
			!magic.equals(Buffer.from([127, 69, 76, 70])) ||
			!same(fs.fstatSync(descriptor, { bigint: true })) ||
			!same(fs.lstatSync(filename, { bigint: true }))
		)
			refuse();
		return hash.digest('hex');
	} finally {
		fs.closeSync(descriptor);
	}
}
const NODE_OWNER = 'tools/test/run-linux-managed-http-native.cjs';
const capturedNodeOwner = sha(bytes(path.join(ROOT, NODE_OWNER)));
const {
	ownPhase,
	requestActiveCancellation,
	hasRetainedPhases
} = require('./run-linux-managed-http-native.cjs');
if (sha(bytes(path.join(ROOT, NODE_OWNER))) !== capturedNodeOwner) refuse();
const HELP =
	'Usage: luajit ergopti_hotstrings.lua [OPTIONS]\n\n' +
	'  --config <path>     TOML file or directory of definitions.\n' +
	// The default names the application's XDG folder (manifest/products.json).
	`                      Default: ~/.config/${require('../lib/products.cjs').name('app', 'folder')}/hotstrings/\n` +
	'  --device <path>     evdev device (e.g. /dev/input/event3).\n' +
	'                      Default: auto-detected.\n' +
	'  --pointer <path>    Also watch this evdev pointer, even a virtual one.\n' +
	'  --layout <name>     Keyboard layout: qwerty | azerty.\n' +
	'                      Default: $XKBLAYOUT, else qwerty.\n' +
	'  --tray              Enable the system tray icon.\n' +
	'  --no-grab           Do NOT take an exclusive grab on the device.\n' +
	'                      Physical keys then reach the application while an\n' +
	'                      expansion is being typed, which can scramble it.\n' +
	'                      Use only if the grab misbehaves on your hardware.\n' +
	'  --dry-run           Log matches without injecting.\n' +
	'  --verbose           Log at debug level for this run.\n' +
	'  --help              Show this message.\n';
function helpReceipt(result) {
	if (!success(result) || result.stderr !== '' || typeof result.stdout !== 'string') return false;
	const header = 'Usage: luajit ergopti_hotstrings.lua [OPTIONS]';
	const lines = result.stdout.split('\n');
	if (lines.filter((line) => line === header).length !== 1) return false;
	const offset = lines.indexOf(header);
	return lines.slice(offset).join('\n') === HELP;
}
function success(result) {
	return !!result && result.status === 0 && result.signal == null && !result.error;
}
function receipt(text, head) {
	return /^[0-9a-f]{40}$/.test(head) && text === `Nix native source: ${head}\n${SUMMARY}\n`;
}
function runtimeReceipt(text) {
	return text === LABELS.map((x) => `PASS ${x}\n`).join('');
}
function cleanEnvironment(original, home, config, tmp) {
	const env = {
		PATH: '/usr/bin:/bin',
		HOME: home,
		// Identity of this isolated fixture profile, never the host account.
		USER: 'ergopti-nix-native',
		XDG_CONFIG_HOME: path.join(home, '.config'),
		XDG_CACHE_HOME: path.join(home, '.cache'),
		NIX_CONF_DIR: config,
		TMPDIR: tmp,
		LC_ALL: 'C.UTF-8',
		PYTHONDONTWRITEBYTECODE: '1'
	};
	// No proxy credentials, ambient Nix config, host Lua/LD or PKG_CONFIG fallbacks.
	if (original.SSL_CERT_FILE) {
		if (!path.isAbsolute(original.SSL_CERT_FILE)) refuse();
		bytes(original.SSL_CERT_FILE);
		env.SSL_CERT_FILE = original.SSL_CERT_FILE;
	}
	return env;
}
function inspectSource(root, paths) {
	const result = {};
	for (const relative of paths) {
		if (
			!relative ||
			path.isAbsolute(relative) ||
			relative.split('/').some((x) => x === '..' || x === '.')
		)
			refuse();
		const filename = path.join(root, relative),
			fact = fs.lstatSync(filename);
		if (fact.isSymbolicLink())
			result[relative] = { kind: 'link', target: fs.readlinkSync(filename) };
		else if (fact.isFile())
			result[relative] = {
				kind: 'file',
				sha256: sha(fs.readFileSync(filename)),
				mode: fact.mode & 511
			};
		else refuse();
	}
	return result;
}
/** Admit only the helper's exact small creation receipt, never arbitrary output. */
function gitInventoryReceipt(result) {
	if (
		!success(result) ||
		result.stderr !== '' ||
		typeof result.stdout !== 'string' ||
		result.stdout.length > 1024
	)
		refuse();
	const value = JSON.parse(result.stdout);
	if (
		!value ||
		Object.keys(value).sort().join(',') !== 'dev,ino,mode,nlink,schema,uid' ||
		value.schema !== 1 ||
		value.mode !== 0o600 ||
		value.nlink !== 1 ||
		value.uid !== String(process.getuid()) ||
		!['dev', 'ino', 'uid'].every(
			(key) => typeof value[key] === 'string' && /^(?:0|[1-9][0-9]*)$/.test(value[key])
		) ||
		result.stdout !== JSON.stringify(value) + '\n'
	)
		refuse();
	return value;
}
/** Read the original completed spool without borrowing the phase capture budget. */
function readGitInventory(filename, receipt, current) {
	const expected = { dev: BigInt(receipt.dev), ino: BigInt(receipt.ino), uid: BigInt(receipt.uid) };
	current();
	const before = fs.lstatSync(filename, { bigint: true });
	const identity = (fact) => [
		fact.dev,
		fact.ino,
		fact.uid,
		fact.mode,
		fact.nlink,
		fact.size,
		fact.mtimeNs,
		fact.ctimeNs
	];
	const same = (fact) =>
		fact.isFile() &&
		!fact.isSymbolicLink() &&
		fact.dev === expected.dev &&
		fact.ino === expected.ino &&
		fact.uid === expected.uid &&
		(fact.mode & 511n) === 384n &&
		fact.nlink === 1n &&
		identity(fact).every((value, index) => value === identity(before)[index]);
	if (!same(before) || before.size <= 0n || before.size > BigInt(Number.MAX_SAFE_INTEGER)) refuse();
	const descriptor = fs.openSync(
		filename,
		fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW | fs.constants.O_NONBLOCK
	);
	let raw;
	try {
		if (!same(fs.fstatSync(descriptor, { bigint: true }))) refuse();
		const chunks = [],
			chunk = Buffer.alloc(64 * 1024);
		let offset = 0;
		while (offset < Number(before.size)) {
			current();
			const remaining = Math.min(chunk.length, Number(before.size) - offset);
			const count = fs.readSync(descriptor, chunk, 0, remaining, offset);
			if (!Number.isSafeInteger(count) || count <= 0 || count > remaining) refuse();
			chunks.push(Buffer.from(chunk.subarray(0, count)));
			offset += count;
		}
		if (
			!same(fs.fstatSync(descriptor, { bigint: true })) ||
			!same(fs.lstatSync(filename, { bigint: true }))
		)
			refuse();
		raw = Buffer.concat(chunks);
	} finally {
		fs.closeSync(descriptor);
	}
	current();
	if (!same(fs.lstatSync(filename, { bigint: true }))) refuse();
	const tracked = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true })
		.decode(raw)
		.split('\0');
	if (
		tracked.pop() !== '' ||
		new Set(tracked).size !== tracked.length ||
		tracked.some(
			(relative) =>
				!relative ||
				path.isAbsolute(relative) ||
				relative.split('/').some((part) => !part || part === '..' || part === '.')
		)
	)
		refuse();
	current();
	return tracked;
}
/** Keep Git execution under the unchanged physical owner, then read its exact file. */
async function gitInventory(phase, root, helper, filename, current) {
	current();
	const result = await phase('/usr/bin/python3', ['-B', helper, root, filename], {
		GIT_OPTIONAL_LOCKS: '0'
	});
	if (hasRetainedPhases()) refuse();
	const receipt = gitInventoryReceipt(result);
	return readGitInventory(filename, receipt, current);
}
function unchanged(before, after) {
	if (JSON.stringify(before) !== JSON.stringify(after)) refuse();
}
function lockReceipt(value) {
	const lock = value && value.locked;
	if (
		!lock ||
		lock.type !== 'github' ||
		lock.owner !== 'NixOS' ||
		lock.repo !== 'nixpkgs' ||
		!/^[0-9a-f]{40}$/.test(lock.rev) ||
		!/^sha256-[A-Za-z0-9+/]{43}=$/.test(lock.narHash)
	)
		refuse();
	return { revision: lock.rev, narHash: lock.narHash };
}
function outputReceipt(value) {
	if (
		!Array.isArray(value) ||
		value.length !== 1 ||
		typeof value[0].drvPath !== 'string' ||
		!/^\/nix\/store\/[a-z0-9]{32}-[^/]+\.drv$/.test(value[0].drvPath)
	)
		refuse();
	const outputs = value[0].outputs;
	if (
		!outputs ||
		Object.keys(outputs).join(',') !== 'out' ||
		typeof outputs.out !== 'string' ||
		!/^\/nix\/store\/[a-z0-9]{32}-[^/]*ergopti[^/]*$/.test(outputs.out)
	)
		refuse();
	return outputs.out;
}
async function run({
	root = ROOT,
	environment = process.env,
	log = console.log,
	error = console.error
} = {}) {
	if (process.platform !== 'linux') {
		error('[FAIL] Genuine Nix native admission requires Linux; no credit.');
		return 1;
	}
	let cancelled = false;
	const cancel = () => {
		cancelled = true;
		requestActiveCancellation();
	};
	process.on('SIGTERM', cancel);
	process.on('SIGINT', cancel);
	const deadline = process.hrtime.bigint() + 1800000000000n;
	const current = () => {
		if (cancelled || process.hrtime.bigint() >= deadline) refuse();
	};
	let work;
	// Public diagnostics use only lexical checkpoint literals; no private input.
	let checkpoint = 'source-admission';
	let phaseObservation; // Fixed passive facts only; no owner/deadline action.
	function emitPhaseObservation() {
		if (!phaseObservation) return;
		const result = phaseObservation.result;
		const ownValue = (name) => {
			if (!result || typeof result !== 'object') return undefined;
			const field = Object.getOwnPropertyDescriptor(result, name);
			return field && Object.hasOwn(field, 'value') ? field.value : undefined;
		};
		const rawStatus = ownValue('status'),
			rawSignal = ownValue('signal'),
			rawError = ownValue('error');
		const status =
			Number.isSafeInteger(rawStatus) && rawStatus >= 0 && rawStatus <= 255 ? rawStatus : 'unknown';
		const signal =
			rawSignal === null
				? 'none'
				: rawSignal === undefined
					? 'unknown'
					: ['SIGTERM', 'SIGKILL', 'SIGINT', 'SIGABRT', 'SIGSEGV'].includes(rawSignal)
						? rawSignal
						: 'other';
		const knownErrors = [
			'owned_cleanup_pending',
			'deadline',
			'caller_cancelled',
			'cancel_refused',
			'capture_bound',
			'capture_observation_refused',
			'spawn_refused',
			'acquisition_refused',
			'native_closure_unknown',
			'sink_closure_unknown'
		];
		const ownerError =
			rawError === null
				? 'none'
				: rawError === undefined
					? 'unknown'
					: knownErrors.includes(rawError)
						? rawError
						: 'other';
		const retained = hasRetainedPhases() === true ? 'true' : 'false';
		const observation =
			'NIX_OWNED_PHASE_OBSERVATION checkpoint=' +
			phaseObservation.checkpoint +
			' boundary=' +
			phaseObservation.boundary +
			' status=' +
			status +
			' signal=' +
			signal +
			' owner_error=' +
			ownerError +
			' retained=' +
			retained;
		error(observation);
		error('::error title=Nix native owned phase::' + observation);

		// Classify only the original closed build capture; every published value
		// is a fixed literal. These lexical hints never qualify a native case.
		if (
			phaseObservation.checkpoint !== 'native-build' ||
			phaseObservation.boundary !== 'result_or_physical_debt_gate' ||
			!Number.isSafeInteger(rawStatus) ||
			rawStatus < 1 ||
			rawStatus > 255 ||
			rawSignal !== null ||
			rawError !== null ||
			retained !== 'false'
		)
			return;
		const stderr = ownValue('stderr');
		let kinds = 'unavailable';
		if (
			typeof stderr === 'string' &&
			stderr.length <= 1024 * 1024 &&
			!/[\u0000\u001b\ufffd\r]/.test(stderr)
		) {
			const rules = [
				[
					'evaluation',
					/^[ \t]*error: (?:attribute '[^'\n]{1,128}' missing|undefined variable '[^'\n]{1,128}'|cannot coerce [^\n]{1,256} to a string)(?:[;\n]|$)/m
				],
				[
					'nixpkgs-requirements',
					/^[ \t]*This version of Nixpkgs requires an implementation of Nix with the following features:/m
				],
				['fetch', /^[ \t]*error: (?:unable|failed) to (?:download|fetch) '[^'\n]{1,4096}'/m],
				[
					'builder',
					/^[ \t]*error: builder for '[^'\n]{1,4096}\.drv' failed with exit code [1-9][0-9]{0,2}(?:[;\n]|$)/m
				],
				[
					'dependency',
					/^[ \t]*error: [1-9][0-9]{0,5} dependencies of derivation '[^'\n]{1,4096}\.drv' failed to build(?:[;\n]|$)/m
				],
				['disk-space', /^[ \t]*error: [^\n]{0,4096}No space left on device(?:[;\n]|$)/m]
			];
			kinds =
				rules
					.filter(([, pattern]) => pattern.test(stderr))
					.map(([kind]) => kind)
					.join(',') || 'unknown';
		}
		const buildHint = 'NIX_NATIVE_BUILD_ERROR_KINDS kinds=' + kinds;
		error(buildHint);
		error('::error title=Nix native build classification::' + buildHint);
	}
	try {
		current();
		const head = environment.ERGOPTI_NIX_EXPECTED_HEAD || environment.GITHUB_SHA;
		if (!/^[0-9a-f]{40}$/.test(head || '')) refuse();
		checkpoint = 'workspace';
		const temp = environment.TMPDIR || os.tmpdir();
		if (!path.isAbsolute(temp)) refuse();
		work = fs.mkdtempSync(path.join(temp, 'ergopti-nix-native-'));
		fs.chmodSync(work, 0o700);
		const home = path.join(work, 'home'),
			config = path.join(work, 'config'),
			tmp = path.join(work, 'tmp');
		for (const directory of [home, config, tmp]) fs.mkdirSync(directory, { mode: 0o700 });
		fs.writeFileSync(
			path.join(config, 'nix.conf'),
			'experimental-features = nix-command flakes\nbuild-users-group =\nsandbox = false\nrequire-sigs = true\naccept-flake-config = false\n',
			{ flag: 'wx', mode: 0o600 }
		);
		checkpoint = 'local-store';
		// CI prepares a standard single-user LOCAL store; this runner never adopts a daemon.
		for (const directory of ['/nix/store', '/nix/var/nix']) {
			const fact = fs.lstatSync(directory);
			if (
				!fact.isDirectory() ||
				fact.isSymbolicLink() ||
				fact.uid !== process.getuid() ||
				fact.mode & 2
			)
				refuse();
			fs.accessSync(directory, fs.constants.W_OK | fs.constants.X_OK);
		}
		checkpoint = 'native-cli';
		const nix = fs.realpathSync('/usr/bin/nix'),
			nixHash = nativeExecutableHash(nix);
		fs.accessSync(nix, fs.constants.X_OK);
		if (
			path.resolve(root) !== ROOT ||
			sha(bytes(path.join(root, NODE_OWNER))) !== capturedNodeOwner
		)
			refuse();
		checkpoint = 'execution-source';
		const snapshot = path.join(work, 'execution-source');
		fs.mkdirSync(snapshot, { mode: 0o700 });
		const inputs = [
			'tools/test/run-linux-managed-http-phase.py',
			'tools/build/stage-linux-network-runtime.py',
			'tools/lib/git_bash.py',
			'tools/__init__.py',
			PROBE,
			GIT_INVENTORY
		];
		const inputHashes = {};
		for (const relative of inputs) {
			const raw = bytes(path.join(root, relative)),
				copied = path.join(snapshot, relative);
			inputHashes[relative] = sha(raw);
			fs.mkdirSync(path.dirname(copied), { recursive: true, mode: 0o700 });
			fs.writeFileSync(copied, raw, { flag: 'wx', mode: 0o600 });
			if (
				sha(bytes(copied)) !== inputHashes[relative] ||
				sha(bytes(path.join(root, relative))) !== inputHashes[relative]
			)
				refuse();
		}
		function executionCurrent() {
			if (phaseObservation) phaseObservation.boundary = 'clock_or_cancel_fence';
			current();
			if (phaseObservation) phaseObservation.boundary = 'execution_source_fence';
			if (sha(bytes(path.join(root, NODE_OWNER))) !== capturedNodeOwner) refuse();
			for (const relative of inputs) {
				if (
					sha(bytes(path.join(root, relative))) !== inputHashes[relative] ||
					sha(bytes(path.join(snapshot, relative))) !== inputHashes[relative]
				)
					refuse();
			}
		}
		const identities = {
			nix: nixHash,
			worker: inputHashes[inputs[0]],
			owner: inputHashes[inputs[1]],
			probe: inputHashes[PROBE]
		};
		const env = cleanEnvironment(environment, home, config, tmp);
		let serial = 0;
		/**
		 * The nixpkgs metadata read is the run's one call to the GitHub API; a
		 * server error there (run 46870059477, attempt 4) is not a Nix fault. A
		 * plain non-zero exit that retained no phase is read again, at most
		 * NETWORK_PHASE_ATTEMPTS times; a signal, an owner error or retained debt
		 * refuses at once, and the last refusal stands.
		 */
		async function networkPhase(command, args) {
			for (let attempt = 1; ; attempt++) {
				try {
					return await phase(command, args, {}, NETWORK_PHASE_BUDGET_MS);
				} catch (failure) {
					const result = phaseObservation.result;
					const transient =
						phaseObservation.boundary === 'result_or_physical_debt_gate' &&
						!!result &&
						Number.isSafeInteger(result.status) &&
						result.status > 0 &&
						result.signal == null &&
						!result.error &&
						hasRetainedPhases() !== true;
					if (!transient || attempt >= NETWORK_PHASE_ATTEMPTS) throw failure;
					error(
						`nixpkgs metadata read failed with status ${result.status}; attempt ${attempt + 1} of ${NETWORK_PHASE_ATTEMPTS}`
					);
					await new Promise((resolve) => setTimeout(resolve, NETWORK_PHASE_PAUSE_MS * attempt));
				}
			}
		}
		async function phase(command, args, extra = {}, budgetMs = 60000) {
			phaseObservation = { checkpoint, boundary: 'entry', result: undefined };
			executionCurrent();
			phaseObservation.boundary = 'owned_phase';
			const result = await ownPhase({
				command,
				args,
				env: { ...env, ...extra },
				cwd: work,
				work,
				label: String(++serial).padStart(2, '0'),
				worker: path.join(snapshot, 'tools/test/run-linux-managed-http-phase.py'),
				owner: path.join(snapshot, 'tools/build/stage-linux-network-runtime.py'),
				ownerSha: identities.owner,
				kind: 'command',
				budgetMs,
				gateDeadline: deadline
			});
			phaseObservation.result = result;
			executionCurrent();
			phaseObservation.boundary = 'result_or_physical_debt_gate';
			if (!success(result) || hasRetainedPhases()) refuse();
			phaseObservation.boundary = 'native_identity_fence';
			if (
				nativeExecutableHash(nix) !== identities.nix ||
				sha(bytes(path.join(root, 'tools/test/run-linux-managed-http-phase.py'))) !==
					identities.worker ||
				sha(bytes(path.join(root, 'tools/build/stage-linux-network-runtime.py'))) !==
					identities.owner
			)
				refuse();
			phaseObservation.boundary = 'accepted';
			return result;
		}
		async function git(args) {
			return (await phase('/usr/bin/git', ['-C', root, ...args], { GIT_OPTIONAL_LOCKS: '0' }))
				.stdout;
		}
		checkpoint = 'checkout';
		if (
			(await git(['rev-parse', 'HEAD'])) !== head + '\n' ||
			(await git(['status', '--porcelain=v1', '--untracked-files=all'])) !== ''
		)
			refuse();
		const tracked = await gitInventory(
			phase,
			root,
			path.join(snapshot, GIT_INVENTORY),
			path.join(work, 'git-inventory.nul'),
			executionCurrent
		);
		if (!tracked.includes(PROBE)) refuse();
		const source = inspectSource(root, tracked);
		if (!source[NODE_OWNER] || source[NODE_OWNER].sha256 !== capturedNodeOwner) refuse();
		for (const relative of inputs)
			if (!source[relative] || source[relative].sha256 !== inputHashes[relative]) refuse();
		fs.writeFileSync(path.join(work, 'SOURCE.json'), JSON.stringify({ head, files: source }), {
			flag: 'wx',
			mode: 0o600
		});
		checkpoint = 'cli-version';
		const version = await phase(nix, ['--version']);
		if (
			version.stderr !== '' ||
			!/^nix \(Nix\) (2\.(?:[4-9]|[1-9][0-9]+)|[3-9]\.\d+)(?:\.[0-9]+)?\n$/.test(version.stdout)
		)
			refuse();
		const prefix = ['--store', 'local'];
		checkpoint = 'nixpkgs-metadata';
		const metadata = await networkPhase(nix, [
			...prefix,
			'flake',
			'metadata',
			'github:NixOS/nixpkgs/nixos-unstable',
			'--json',
			'--no-write-lock-file'
		]);
		const pinned = lockReceipt(JSON.parse(metadata.stdout));
		const flake = `git+file://${root}?dir=tools/build/nix&rev=${head}&shallow=1`;
		const override = [
			'--override-input',
			'nixpkgs',
			`github:NixOS/nixpkgs/${pinned.revision}`,
			'--no-write-lock-file'
		];
		checkpoint = 'pinned-source-metadata';
		const pinnedMetadata = await phase(
			nix,
			[...prefix, 'flake', 'metadata', flake, ...override, '--json'],
			{},
			180000
		);
		checkpoint = 'pinned-source-json';
		const resolved = JSON.parse(pinnedMetadata.stdout);
		checkpoint = 'pinned-source-routing';
		const nodes = resolved.locks && resolved.locks.nodes,
			rootNode = nodes && nodes[resolved.locks.root];
		const reference = rootNode && rootNode.inputs && rootNode.inputs.nixpkgs;
		if (typeof reference !== 'string' || !nodes[reference]) refuse();
		checkpoint = 'pinned-source-input-lock';
		const actual = lockReceipt({ locked: nodes[reference].locked });
		checkpoint = 'pinned-source-pin-agreement';
		if (
			actual.revision !== pinned.revision ||
			actual.narHash !== pinned.narHash ||
			!resolved.locked ||
			resolved.locked.rev !== head
		)
			refuse();
		checkpoint = 'native-build';
		const build = await phase(
			nix,
			[
				...prefix,
				'build',
				`${flake}#packages.x86_64-linux.ergopti`,
				...override,
				'--json',
				'--out-link',
				path.join(work, 'result')
			],
			{},
			1200000
		);
		const out = outputReceipt(JSON.parse(build.stdout)),
			wrapper = path.join(out, 'bin/ergopti-hotstrings');
		const wrapperHash = sha(bytes(wrapper));
		fs.accessSync(wrapper, fs.constants.X_OK);
		checkpoint = 'installed-help';
		const help = await phase(wrapper, ['--help']);
		if (!helpReceipt(help)) refuse();
		// Read-only qualification startup runs under the unchanged generated wrapper.
		checkpoint = 'installed-runtime';
		const probe = await phase(wrapper, ['--help'], {
			LUA_INIT: '@' + path.join(snapshot, PROBE),
			ERGOPTI_NIX_PACKAGE_ROOT: out
		});
		if (probe.stderr !== '' || !runtimeReceipt(probe.stdout)) refuse();
		checkpoint = 'final-source-and-closure';
		unchanged(source, inspectSource(root, tracked));
		if (
			(await git(['status', '--porcelain=v1', '--untracked-files=all'])) !== '' ||
			(await git(['rev-parse', 'HEAD'])) !== head + '\n' ||
			sha(bytes(wrapper)) !== wrapperHash ||
			sha(bytes(path.join(root, PROBE))) !== identities.probe
		)
			refuse();
		if (hasRetainedPhases()) refuse();
		current();
		checkpoint = 'receipt-publication';
		fs.writeFileSync(
			path.join(work, 'ADMISSION.json'),
			JSON.stringify({
				schema: 1,
				head,
				nix_sha256: identities.nix,
				nix_version: version.stdout.trim(),
				nixpkgs: pinned,
				out,
				wrapper_sha256: wrapperHash,
				probe_sha256: identities.probe,
				checks: 7,
				skipped: 0,
				physical_closed: true
			}) + '\n',
			{ flag: 'wx', mode: 0o600 }
		);
		executionCurrent();
		if (hasRetainedPhases()) refuse();
		log(`Nix native source: ${head}`);
		log(SUMMARY);
		return 0;
	} catch {
		// Optional diagnostics cannot replace the original fixed refusal or its cleanup.
		try {
			emitPhaseObservation();
		} catch {}
		error(
			'[FAIL] Nix native source/build/runtime or physical closure refused; private inputs retained.'
		);
		// The fixed GitHub annotation is readable even when private phase logs
		// are unavailable. It cannot publish raw stderr, paths or environment.
		error(`::error::Nix native admission failed at checkpoint=${checkpoint}; no native credit.`);
		return 1;
	} finally {
		if (!hasRetainedPhases()) {
			process.removeListener('SIGTERM', cancel);
			process.removeListener('SIGINT', cancel);
		}
	}
}
if (require.main === module) {
	if (process.argv[2] === '--evidence' && process.argv.length === 5) {
		try {
			if (!receipt(bytes(process.argv[3], 4096).toString('utf8'), process.argv[4])) refuse();
			process.stdout.write('7\n');
		} catch {
			process.stderr.write('[FAIL] Nix native evidence refused.\n');
			process.exitCode = 1;
		}
	} else if (process.argv.length !== 2) {
		process.stderr.write('[FAIL] Nix native arguments refused.\n');
		process.exitCode = 1;
	} else
		run().then((status) => {
			process.exitCode = status;
		});
}
module.exports = {
	nativeExecutableHash,
	run,
	receipt,
	runtimeReceipt,
	cleanEnvironment,
	lockReceipt,
	outputReceipt,
	inspectSource,
	gitInventory,
	gitInventoryReceipt,
	readGitInventory,
	unchanged,
	helpReceipt,
	HELP,
	LABELS,
	SUMMARY
};
