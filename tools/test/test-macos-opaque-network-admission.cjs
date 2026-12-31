// tools/test/test-macos-opaque-network-admission.cjs
/**
 * ============================================================================
 * MODULE: Opaque macOS Client Network Admission Receiving
 * DESCRIPTION:
 * Replays literal route expectations through the production shell and actual
 * Lua-emitted prelude. Missing Bash/Lua is a failure on every host. Native
 * configuration snapshots are receiver inputs, not a claim of PAC evaluation.
 * ============================================================================
 */
'use strict';
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const { plantPaths } = require('./lib/planted-paths.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { spawnSync } = require('node:child_process');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');
const root = path.resolve(__dirname, '../..');
const policy = path.join(root, 'apps/ergoptia/src/macos/ai/engine/network-retry.sh');
const shellPath = (value) => {
	const result = path.resolve(value).replace(/\\/g, '/');
	if (process.platform !== 'win32') return result;
	const match = result.match(/^([A-Za-z]):(\/.*)$/);
	assert.ok(match, `Git Bash cannot receive path ${result}`);
	return `/${match[1].toLowerCase()}${match[2]}`;
};
const quote = (value) => `'${String(value).replace(/'/g, `'\\''`)}'`;
const fixtureEnvironmentKeys = new Set([
	'HTTPS_PROXY',
	'HTTP_PROXY',
	'ALL_PROXY',
	'NO_PROXY',
	'UV_SYSTEM_CERTS',
	'SSL_CERT_FILE',
	'REQUESTS_CA_BUNDLE'
]);
function fixtureHostEnvironment(environment = process.env) {
	return Object.fromEntries(
		Object.entries(environment).filter(([key]) => !fixtureEnvironmentKeys.has(key.toUpperCase()))
	);
}
function fixturePosixEnvironment(script, environment = {}) {
	// Node's Windows spawn folds case variants before Bash sees them. Install the
	// exact receiver inputs inside the POSIX shell, before the policy captures them.
	const exports = Object.entries(environment).map(([key, value]) => {
		assert.match(key, /^[A-Za-z_][A-Za-z0-9_]*$/);
		assert.ok(fixtureEnvironmentKeys.has(key.toUpperCase()), 'receiver environment key');
		assert.equal(typeof value, 'string', 'receiver environment value');
		return `export ${key}=${quote(value)}; `;
	});
	return exports.join('') + script;
}
/** Encode UTF-8 bytes as a Lua quoted string, without JSON-only escapes. */
function luaString(value) {
	assert.equal(typeof value, 'string', 'Lua literal input requires a string');
	for (const character of value) {
		const code = character.codePointAt(0);
		assert.ok(code < 0xd800 || code > 0xdfff, 'Lua literal input requires well-formed Unicode');
	}
	const encoded = [...Buffer.from(value, 'utf8')].map((byte) => {
		if (byte === 34) return '\\"';
		if (byte === 92) return '\\\\';
		if (byte < 32 || byte > 126) return '\\' + String(byte).padStart(3, '0');
		return String.fromCharCode(byte);
	});
	return '"' + encoded.join('') + '"';
}

/** Encode only a dense array of strings; syntax never rewrites string data. */
function luaStringArray(values) {
	assert.ok(Array.isArray(values), 'Lua table input requires an array');
	return '{' + Array.from(values, luaString).join(', ') + '}';
}

/** Actual inert Lua parsing must retain every encoded string byte. */
function assertLuaLiteralEncoding(lua) {
	const values = [
		'',
		'fixture/[owner]/native[1].py',
		'quoted "value" and \\backslash',
		Array.from({ length: 32 }, (_, index) => String.fromCharCode(index)).join('') + '\u007f0129',
		'Unicode é Ω 中 😀',
		'-- not a comment; "][=[not syntax]=]"'
	];
	const expected =
		'{' +
		values.map((value) => '{' + [...Buffer.from(value, 'utf8')].join(',') + '}').join(',') +
		'}';
	const source = [
		`local actual = ${luaStringArray(values)}`,
		`local expected = ${expected}`,
		'assert(#actual == #expected, "literal table length")',
		'for index, bytes in ipairs(expected) do',
		'  local value = actual[index]',
		'  assert(type(value) == "string" and #value == #bytes, "literal byte length")',
		'  for offset, byte in ipairs(bytes) do assert(string.byte(value, offset) == byte, "literal byte mismatch") end',
		'end',
		'io.write("PASS Lua literal byte equality")'
	].join('\n');
	const result = spawnSync(lua, ['-'], { input: source, encoding: 'utf8', timeout: HANG_BOUND_MS });
	assert.ifError(result.error);
	assert.equal(result.status, 0, result.stderr || result.stdout);
	assert.equal(result.stderr, '');
	assert.equal(result.stdout, 'PASS Lua literal byte equality');
	assert.equal(luaStringArray([]), '{}', 'empty admission remains an empty table');
	assert.throws(() => luaString(1), /requires a string/);
	assert.throws(() => luaString('\ud800'), /well-formed Unicode/);
	assert.throws(() => luaString('\udfff'), /well-formed Unicode/);
	assert.throws(() => luaStringArray('not an array'), /requires an array/);
	assert.throws(() => luaStringArray([undefined]), /requires a string/);
	assert.throws(() => luaStringArray(new Array(1)), /requires a string/);
}

const vectors = [
	{
		id: 'pac-only',
		snapshot:
			'<dictionary> {\n ProxyAutoConfigEnable : 1\n ProxyAutoConfigURLString : https://config.invalid/private.pac\n}',
		code: 78,
		provenance: 'verified',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'wpad-only',
		snapshot: '<dictionary> {\n ProxyAutoDiscoveryEnable : 1\n}',
		code: 78,
		provenance: 'verified',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'pac-and-static',
		snapshot:
			'<dictionary> {\n ProxyAutoConfigEnable : 1\n HTTPSEnable : 1\n HTTPSProxy : static.invalid\n HTTPSPort : 3128\n}',
		code: 78,
		provenance: 'verified',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'static-https',
		snapshot:
			'<dictionary> {\n HTTPSEnable : 1\n HTTPSProxy : static.invalid\n HTTPSPort : 3128\n ProxyAutoConfigEnable : 0\n}',
		code: 0,
		provenance: '',
		resolution: '',
		relay: 'http://static.invalid:3128',
		child: true
	},
	{
		id: 'explicit-all-proxy',
		snapshot: '<dictionary> {\n ProxyAutoConfigEnable : 1\n}',
		env: { ALL_PROXY: 'http://chosen.invalid:3129' },
		code: 0,
		provenance: '',
		resolution: '',
		relay: 'http://chosen.invalid:3129',
		child: true
	},
	{
		id: 'failed-native-getter',
		snapshot: '',
		getterCode: 1,
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'malformed-native-getter',
		snapshot: 'not a native dictionary',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'verified-no-proxy',
		snapshot: '<dictionary> {\n}',
		code: 0,
		provenance: '',
		resolution: '',
		relay: '',
		child: true
	},
	{
		id: 'https-lowercase-precedence',
		snapshot: '',
		getterCode: 1,
		env: {
			https_proxy: 'http://lower.invalid:3128',
			HTTPS_PROXY: 'http://upper.invalid:3129',
			ALL_PROXY: 'http://all.invalid:3130'
		},
		code: 0,
		provenance: '',
		resolution: '',
		relay: 'http://lower.invalid:3128',
		child: true
	},
	{
		id: 'http-only-does-not-admit-https-pac',
		snapshot: '<dictionary> {\n ProxyAutoConfigEnable : 1\n}',
		env: { HTTP_PROXY: 'http://http-only.invalid:3128' },
		code: 78,
		provenance: 'verified',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'invalid-pac-flag',
		snapshot: '<dictionary> {\n ProxyAutoConfigEnable : invalid\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'invalid-wpad-flag',
		snapshot: '<dictionary> {\n ProxyAutoDiscoveryEnable : 2\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'empty-pac-flag',
		snapshot: '<dictionary> {\n ProxyAutoConfigEnable : \n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'duplicate-conflicting-pac-flags',
		snapshot: '<dictionary> {\n ProxyAutoConfigEnable : 1\n ProxyAutoConfigEnable : 0\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'duplicate-identical-wpad-flags',
		snapshot: '<dictionary> {\n ProxyAutoDiscoveryEnable : 0\n ProxyAutoDiscoveryEnable : 0\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'invalid-https-flag',
		snapshot: '<dictionary> {\n HTTPSEnable : invalid\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'invalid-http-flag',
		snapshot: '<dictionary> {\n HTTPEnable : 2\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'invalid-socks-flag',
		snapshot: '<dictionary> {\n SOCKSEnable : -1\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'container-pac-flag',
		snapshot: '<dictionary> {\n ProxyAutoConfigEnable : <array> {\n 0 : 0\n }\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'unclosed-native-container',
		snapshot: '<dictionary> {\n ExceptionsList : <array> {\n 0 : *.local\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'trailing-native-dictionary',
		snapshot: '<dictionary> {\n}\n<dictionary> {\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'invalid-exception-array',
		snapshot: '<dictionary> {\n ExceptionsList : <array> {\n 1 : *.local\n }\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'scoped-route-disagreement',
		snapshot:
			'<dictionary> {\n ProxyAutoConfigEnable : 0\n __SCOPED__ : <dictionary> {\n en0 : <dictionary> {\n ProxyAutoConfigEnable : 1\n }\n }\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'scoped-static-disagreement',
		snapshot:
			'<dictionary> {\n HTTPSEnable : 1\n HTTPSProxy : first.invalid\n HTTPSPort : 3128\n __SCOPED__ : <dictionary> {\n en0 : <dictionary> {\n HTTPSEnable : 1\n HTTPSProxy : second.invalid\n HTTPSPort : 3128\n }\n }\n}',
		code: 78,
		provenance: 'unavailable',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'scoped-identical-static',
		snapshot:
			'<dictionary> {\n HTTPSEnable : 1\n HTTPSProxy : static.invalid\n HTTPSPort : 3128\n __SCOPED__ : <dictionary> {\n en0 : <dictionary> {\n HTTPSEnable : 1\n HTTPSProxy : static.invalid\n HTTPSPort : 3128\n }\n }\n}',
		code: 0,
		provenance: '',
		resolution: '',
		relay: 'http://static.invalid:3128',
		child: true
	},
	{
		id: 'scoped-identical-direct',
		snapshot:
			'<dictionary> {\n FTPPassive : 1\n __SCOPED__ : <dictionary> {\n en0 : <dictionary> {\n FTPPassive : 1\n }\n }\n}',
		code: 0,
		provenance: '',
		resolution: '',
		relay: '',
		child: true
	},
	{
		id: 'compact-native-direct',
		snapshot: '<dictionary> {}',
		code: 0,
		provenance: '',
		resolution: '',
		relay: '',
		child: true
	},
	{
		id: 'unsupported-socks-static',
		snapshot: '<dictionary> {\n SOCKSEnable : 1\n SOCKSProxy : socks.invalid\n SOCKSPort : 1080\n}',
		code: 78,
		provenance: 'verified',
		resolution: 'unavailable',
		relay: '',
		child: false
	},
	{
		id: 'curl-default-preserved',
		snapshot: '<dictionary> {\n ProxyAutoConfigEnable : 1\n}',
		env: { HTTPS_PROXY: 'http://explicit.invalid:3128' },
		mode: '',
		code: 0,
		provenance: '',
		resolution: '',
		relay: 'http://explicit.invalid:3128',
		lowerRelay: '',
		child: true
	}
];
function receivingNetworkSource(fixturePolicy) {
	assert.ok(
		fs.lstatSync(managedReceiver).isFile(),
		'only the copied real native receiver is admitted'
	);
	const networkSource = readSpelled(
		path.join(root, 'apps/ergoptia/src/macos/ai/engine/api/network_env.lua')
	);
	return [
		// The shared origin inventory is read by its suffix: the copied driver root has no common sibling.
		// This exact existence port also keeps Git Bash paths independent of
		// the host Lua file-name convention. No NetworkEnv method is replaced.
		`package.loaded["core.fs.adapters.file_system"] = { exists = function(p) return p == ${luaString(shellPath(managedReceiver))} end,
			read_with_status = function(p) if p:match("/core/network/data/route_origins%.json$") then return ${luaString(fs.readFileSync(path.join(root, 'apps/ergoptia/src/common/core/network/data/route_origins.json'), 'utf8'))}, "ok" end return nil, "missing" end }`,
		`local Network = assert(load(${luaString(networkSource)}, ${luaString('@' + shellPath(managedRoot) + '/ai/engine/api/network_env.lua')}))()`,
		`Network.policy_path = function() return ${luaString(shellPath(fixturePolicy))} end`,
		`local receiver = { path = ${luaString(shellPath(managedReceiver))}, source = ${luaString(fs.readFileSync(managedReceiver, 'utf8'))} }`
	];
}
function emittedOwners(fixturePolicy, python, binary) {
	const macos = path.join(root, 'apps/ergoptia/src/macos').replace(/\\/g, '/');
	const shared = path.join(root, 'apps/ergoptia/src/common').replace(/\\/g, '/');
	const source = [
		`package.path = ${luaString(`${macos}/?.lua;${macos}/?/init.lua;${shared}/?.lua;${shared}/?/init.lua;`)} .. package.path`,
		'package.loaded["core.fs.adapters.storage"] = { get = function(_, default) return default end }', // no proxy override stored
		...receivingNetworkSource(fixturePolicy),
		`local packet = require("tests.support.opaque_network_owner_fixture").capture(Network, ${luaString(shellPath(python))}, ${luaString(shellPath(binary))}, receiver)`,
		'io.write(require("core.text.engine.json").encode(packet))'
	].join('; ');
	const generated = spawnSync(lua, ['-e', "assert(load(io.read('*a'), '=(command line)'))()"], {
		cwd: root,
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		input: source
	});
	assert.ifError(generated.error);
	assert.equal(generated.status, 0, generated.stderr || generated.stdout);
	return JSON.parse(generated.stdout);
}
function receiveOwners(fixturePolicy, bytes, code, mode, owner) {
	const macos = path.join(root, 'apps/ergoptia/src/macos').replace(/\\/g, '/');
	const shared = path.join(root, 'apps/ergoptia/src/common').replace(/\\/g, '/');
	const source = [
		`package.path = ${luaString(`${macos}/?.lua;${macos}/?/init.lua;${shared}/?.lua;${shared}/?/init.lua;`)} .. package.path`,
		'package.loaded["core.fs.adapters.storage"] = { get = function(_, default) return default end }', // no proxy override stored
		...receivingNetworkSource(fixturePolicy),
		`local bytes = require("core.text.engine.json").decode(${luaString(JSON.stringify(bytes))})`,
		`local result = require("tests.support.opaque_network_owner_fixture").receive(Network, bytes, ${code}, ${mode ? luaString(mode) : 'nil'}, receiver, ${owner ? luaString(owner) : 'nil'})`,
		'io.write(require("core.text.engine.json").encode(result))'
	].join('; ');
	const received = spawnSync(lua, ['-e', "assert(load(io.read('*a'), '=(command line)'))()"], {
		cwd: root,
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		input: source
	});
	assert.ifError(received.error);
	assert.equal(received.status, 0, received.stderr || received.stdout);
	return JSON.parse(received.stdout);
}
function receivePhase(chunks, code) {
	const macos = path.join(root, 'apps/ergoptia/src/macos').replace(/\\/g, '/');
	const shared = path.join(root, 'apps/ergoptia/src/common').replace(/\\/g, '/');
	const source = [
		`package.path = ${luaString(`${macos}/?.lua;${macos}/?/init.lua;${shared}/?.lua;${shared}/?/init.lua;`)} .. package.path`,
		'package.loaded["core.fs.adapters.storage"] = { get = function(_, default) return default end }', // no proxy override stored
		'local Json = require("core.text.engine.json")',
		`local chunks = Json.decode(${luaString(JSON.stringify(chunks))})`,
		'local phase = require("ai.engine.api.opaque_network_admission").new()',
		'for _, chunk in ipairs(chunks) do phase.push(chunk) end',
		`local receipt = phase.finish(${code})`,
		'io.write(Json.encode({ has_receipt = receipt ~= nil, receipt = receipt or {} }))'
	].join('; ');
	const received = spawnSync(lua, ['-e', "assert(load(io.read('*a'), '=(command line)'))()"], {
		cwd: root,
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		input: source
	});
	assert.ifError(received.error);
	assert.equal(received.status, 0, received.stderr || received.stdout);
	return JSON.parse(received.stdout);
}
const selectedVector = process.argv[2];
assert.ok(process.argv.length <= 3, 'receiving accepts at most one exact vector id');
const receivingVectors = selectedVector
	? vectors.filter((vector) => vector.id === selectedVector)
	: vectors;
assert.ok(
	receivingVectors.length > 0,
	'receiving vector id must belong to the independent inventory'
);
// The original macOS fixtures run on Hammerspoon's standard Lua 5.4 ABI.
// Preserve the configured interpreter exactly; an incompatible/missing one fails.
const lua = process.env.LUA || 'lua';
const luaAdmission = spawnSync(
	lua,
	[
		'-e',
		'assert(_VERSION == "Lua 5.4" and jit == nil and type(table.pack) == "function", "macOS opaque-owner receiving requires standard Lua 5.4; set LUA to that interpreter"); io.write(_VERSION)'
	],
	{ cwd: root, encoding: 'utf8', timeout: HANG_BOUND_MS }
);
assert.ifError(luaAdmission.error);
assert.equal(luaAdmission.status, 0, luaAdmission.stderr || luaAdmission.stdout);
assert.equal(luaAdmission.stdout, 'Lua 5.4', 'standard Lua 5.4 must acknowledge its receiving ABI');
assertLuaLiteralEncoding(lua);
const bash = bashExecutable();
function emittedBootstrapPrelude(fixturePolicy, ownerRoot, interpreter) {
	const macos = path.join(root, 'apps/ergoptia/src/macos').replace(/\\/g, '/');
	const shared = path.join(root, 'apps/ergoptia/src/common').replace(/\\/g, '/');
	const owner = shellPath(ownerRoot);
	const networkSource = fs.readFileSync(path.join(macos, 'ai/engine/api/network_env.lua'), 'utf8');
	const receiver = path.join(ownerRoot, 'core/network/adapters/native_http.py');
	const admitted = fs.existsSync(receiver) ? [owner + '/core/network/adapters/native_http.py'] : [];
	const source = [
		`package.path = ${luaString(`${macos}/?.lua;${macos}/?/init.lua;${shared}/?.lua;${shared}/?/init.lua;`)} .. package.path`,
		'package.loaded["core.fs.adapters.storage"] = { get = function(_, default) return default end }', // no proxy override stored
		`local admitted = ${luaStringArray(admitted)}`,
		'package.loaded["core.fs.adapters.file_system"] = { exists = function(p) for _, v in ipairs(admitted) do if p == v then return true end end return false end }',
		`local Network = assert(load(${luaString(networkSource)}, ${luaString('@' + owner + '/ai/engine/api/network_env.lua')}))()`,
		`Network.policy_path = function() return ${luaString(shellPath(fixturePolicy))} end`,
		`local prelude, detail = Network.bootstrap_prelude("BOOTSTRAP", ${luaString(shellPath(interpreter))})`,
		'assert(prelude, detail); io.write(prelude)'
	].join('; ');
	const generated = spawnSync(lua, ['-e', "assert(load(io.read('*a'), '=(command line)'))()"], {
		cwd: root,
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		input: source
	});
	assert.ifError(generated.error);
	assert.equal(generated.status, 0, generated.stderr || generated.stdout);
	return generated.stdout;
}
function emittedPrelude(fixturePolicy) {
	const macos = path.join(root, 'apps/ergoptia/src/macos').replace(/\\/g, '/');
	const shared = path.join(root, 'apps/ergoptia/src/common').replace(/\\/g, '/');
	const source = [
		`package.path = ${luaString(`${macos}/?.lua;${macos}/?/init.lua;${shared}/?.lua;${shared}/?/init.lua;`)} .. package.path`,
		'package.loaded["core.fs.adapters.storage"] = { get = function(_, default) return default end }', // no proxy override stored
		`local Network = assert(loadfile(${luaString(`${macos}/ai/engine/api/network_env.lua`)}))()`,
		`Network.policy_path = function() return ${luaString(shellPath(fixturePolicy))} end`,
		'local prelude, detail = Network.opaque_prelude("TEST")',
		'assert(prelude, detail); io.write(prelude)'
	].join('; ');
	const generated = spawnSync(lua, ['-e', "assert(load(io.read('*a'), '=(command line)'))()"], {
		cwd: root,
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		input: source
	});
	assert.ifError(generated.error);
	assert.equal(generated.status, 0, generated.stderr || generated.stdout);
	return generated.stdout;
}
function emittedManagedPrelude(fixturePolicy) {
	const macos = path.join(root, 'apps/ergoptia/src/macos').replace(/\\/g, '/');
	const shared = path.join(root, 'apps/ergoptia/src/common').replace(/\\/g, '/');
	const source = [
		`package.path = ${luaString(`${macos}/?.lua;${macos}/?/init.lua;${shared}/?.lua;${shared}/?/init.lua;`)} .. package.path`,
		'package.loaded["core.fs.adapters.storage"] = { get = function(_, default) return default end }', // no proxy override stored
		...receivingNetworkSource(fixturePolicy),
		'local prelude, detail = Network.managed_http_prelude("MLX")',
		'assert(prelude, detail); io.write(prelude)'
	].join('; ');
	const generated = spawnSync(lua, ['-e', "assert(load(io.read('*a'), '=(command line)'))()"], {
		cwd: root,
		encoding: 'utf8',
		timeout: HANG_BOUND_MS,
		input: source
	});
	assert.ifError(generated.error);
	assert.equal(generated.status, 0, generated.stderr || generated.stdout);
	return generated.stdout;
}
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-opaque-network-'));
const actualPolicy = fs.readFileSync(policy, 'utf8');
const fixturePolicy = path.join(temporary, 'policy.sh');
const receiverPython = path.join(temporary, 'receiver-python');
const receiverOllama = path.join(temporary, 'receiver-ollama');
const managedRoot = path.join(temporary, 'Managed.app/Contents/Resources/apps/ergoptia/src/macos');
const managedReceiver = path.join(managedRoot, 'core/network/adapters/native_http.py');
fs.mkdirSync(path.dirname(managedReceiver), { recursive: true });
fs.copyFileSync(
	path.join(root, 'apps/ergoptia/src/macos/core/network/adapters/native_http.py'),
	managedReceiver
);
// A shipped bundle carries the proxy override declaration every prelude reads.
fs.mkdirSync(path.join(managedRoot, '../common/core/network/data'), { recursive: true });
fs.copyFileSync(
	path.join(root, 'apps/ergoptia/src/common/core/network/data/proxy_override.json'),
	path.join(managedRoot, '../common/core/network/data/proxy_override.json')
);
const managedCalls = path.join(temporary, 'managed-receiver-calls');
const managedEnvironment = path.join(temporary, 'managed-receiver-environment');
const managedProbe =
	"import importlib.util,sys; s=importlib.util.spec_from_file_location('ergopti_native_admission',sys.argv[1]); m=importlib.util.module_from_spec(s); s.loader.exec_module(m); m._resolve_worker()";
// This is a closed recording interpreter, never native authentication. The
// dependency refusal stops the complete original launcher before nohup.
fs.writeFileSync(
	receiverPython,
	'#!/bin/bash\n[ "$1" = -c ] || exit 64\n' +
		`if [ "$2" = ${quote(managedProbe)} ]; then\n` +
		`  [ "$#" -eq 3 ] && [ "$3" = ${quote(shellPath(managedReceiver))} ] && [ -f "$3" ] || exit 64\n` +
		`  printf 'admission\\n' >> ${quote(shellPath(managedCalls))}\n` +
		`  printf '%s\\n' "\${https_proxy-}" "\${HTTPS_PROXY-}" "\${all_proxy-}" "\${ALL_PROXY-}" "\${no_proxy-}" "\${NO_PROXY-}" "\${UV_SYSTEM_CERTS-}" "\${SSL_CERT_FILE-}" "\${REQUESTS_CA_BUNDLE-}" > ${quote(shellPath(managedEnvironment))}\n` +
		'  exit "${MANAGED_RECEIVER_CODE:-1}"\nfi\n' +
		'if [ "$#" -eq 2 ] && [ "$2" = "import huggingface_hub, truststore" ]; then\n' +
		`  printf 'dependencies\\n' >> ${quote(shellPath(managedCalls))}\n  exit 1\nfi\nexit 64\n`
);
fs.writeFileSync(
	receiverOllama,
	'#!/bin/bash\n[ "$1" = pull ] && [ "$2" = org/model ] || exit 65\nprintf "__OLLAMA_FETCH_STARTED__\\n"\n'
);
const prepared = spawnSync(
	bash,
	['-c', `chmod +x ${quote(shellPath(receiverPython))} ${quote(shellPath(receiverOllama))}`],
	{ encoding: 'utf8', timeout: HANG_BOUND_MS }
);
assert.ifError(prepared.error);
assert.equal(prepared.status, 0, prepared.stderr || prepared.stdout);

try {
	const caseInputs = {
		https_proxy: "lower's literal $HOME ; $(printf must_not_execute)",
		HTTPS_PROXY: 'upper literal " `printf must_not_execute`',
		NO_PROXY: 'hostA,hostB',
		no_proxy: 'hostC,hostD'
	};
	const caseHost = fixtureHostEnvironment({
		...process.env,
		HtTpS_PrOxY: 'unowned-host-relay',
		nO_pRoXy: 'unowned-host-bypass'
	});
	assert.ok(
		!Object.keys(caseHost).some((key) => fixtureEnvironmentKeys.has(key.toUpperCase())),
		'host cleanup rejects every case variant of controlled inputs'
	);
	const caseReceived = spawnSync(
		bash,
		[
			'-c',
			fixturePosixEnvironment(
				'printf "%s\\n%s\\n%s\\n%s\\n" "$https_proxy" "$HTTPS_PROXY" "$NO_PROXY" "$no_proxy"',
				caseInputs
			)
		],
		{ env: caseHost, encoding: 'utf8', timeout: HANG_BOUND_MS }
	);
	assert.ifError(caseReceived.error);
	assert.equal(caseReceived.signal, null, 'case-sensitive POSIX receiver input');
	assert.equal(caseReceived.status, 0, 'case-sensitive POSIX receiver input');
	assert.equal(caseReceived.stdout, Object.values(caseInputs).join('\n') + '\n');
	assert.equal(caseReceived.stderr, '', 'literal input cannot execute shell substitutions');
	console.log('ok - case-sensitive POSIX fixture inputs survive the actual host launch');
	for (const vector of receivingVectors) {
		const env = fixtureHostEnvironment();
		const script = `log_info() { :; }; log_error() { printf '%s\\n' "$1" >&2; }; . ${quote(shellPath(policy))};
opaque_system_proxy_snapshot() { printf '%s\\n' ${quote(vector.snapshot)}; return ${vector.getterCode || 0}; }
apply_system_network ${vector.mode === '' ? '' : 'opaque'}; received=$?;
printf '__FACT__:%s|%s|%s|%s|%s|%s\\n' "\${OPAQUE_NETWORK_FAILURE_PROVENANCE:-}" "\${OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS:-}" "\${HTTPS_PROXY:-}" "\${https_proxy:-}" "\${UV_SYSTEM_CERTS:-}" "\${NO_PROXY:-}";
if [ "$received" -eq 0 ]; then printf '__CHILD_STARTED__\\n'; fi;
exit "$received"`;
		const result = spawnSync(bash, ['-c', fixturePosixEnvironment(script, vector.env)], {
			env,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
		assert.ifError(result.error);
		assert.equal(result.signal, null, vector.id);
		assert.equal(result.status, vector.code, vector.id);
		const expected = `__FACT__:${vector.provenance}|${vector.resolution}|${vector.relay}|${vector.lowerRelay === undefined ? vector.relay : vector.lowerRelay}|${vector.child ? '1' : ''}|${vector.child ? 'localhost,127.0.0.1,::1' : ''}\n`;
		assert.equal(result.stdout, expected + (vector.child ? '__CHILD_STARTED__\n' : ''), vector.id);
		assert.ok(
			!result.stderr.includes('https://config.invalid/private.pac'),
			`${vector.id}: no PAC URL in failure`
		);
		if (vector.mode !== '') {
			fs.writeFileSync(
				fixturePolicy,
				`${actualPolicy}\nopaque_system_proxy_snapshot() { printf '%s\\n' ${quote(vector.snapshot)}; return ${vector.getterCode || 0}; }\n`
			);
			const prelude = emittedPrelude(fixturePolicy);
			const launched = spawnSync(
				bash,
				[
					'-c',
					fixturePosixEnvironment(
						`${prelude}printf '__CHILD_STARTED__:%s|%s|%s\\n' "\${HTTPS_PROXY:-}" "\${UV_SYSTEM_CERTS:-}" "\${NO_PROXY:-}"`,
						vector.env
					)
				],
				{ env, encoding: 'utf8', timeout: HANG_BOUND_MS }
			);
			assert.ifError(launched.error);
			assert.equal(launched.status, vector.code, `${vector.id}: actual Lua-emitted prelude`);
			assert.equal(
				launched.stdout,
				vector.child ? `__CHILD_STARTED__:${vector.relay}|1|localhost,127.0.0.1,::1\n` : '',
				`${vector.id}: no next command after refusal`
			);
			const packet = emittedOwners(fixturePolicy, receiverPython, receiverOllama);
			assert.equal(packet.ollama.executable, '/bin/bash', `${vector.id}: original Mac pull slot`);
			assert.equal(packet.ollama.args.length, 2);
			assert.equal(packet.ollama.args[0], '-c');
			const actualPull = spawnSync(
				bash,
				['-c', fixturePosixEnvironment(packet.ollama.args[1], vector.env)],
				{
					env,
					encoding: 'utf8',
					timeout: HANG_BOUND_MS
				}
			);
			assert.ifError(actualPull.error);
			assert.equal(
				actualPull.status,
				vector.code,
				`${vector.id}: actual owner-emitted Ollama wrapper`
			);
			assert.equal(
				actualPull.stdout,
				vector.child ? '__OLLAMA_FETCH_STARTED__\n' : '',
				`${vector.id}: no outgoing CLI exec after refusal`
			);
			// The same literal receipt enters both classifiers; only Ollama's
			// actual opaque wrapper produced it. MLX's own bytes are checked below.
			const received = receiveOwners(fixturePolicy, actualPull.stderr, actualPull.status);
			const messages = vector.child
				? []
				: [`network.failure.${vector.provenance === 'verified' ? 'proxy' : 'unknown'}`];
			assert.deepEqual(
				received,
				{ ollama_messages: messages, mlx_messages: messages, report_calls: vector.child ? 0 : 2 },
				`${vector.id}: original authorized owner message reception`
			);
			if (!vector.child) {
				// These bytes exercise the two original callback classifiers only.
				// Ollama's opaque receipt is not evidence of MLX's managed routing.
				assert.deepEqual(
					receiveOwners(fixturePolicy, actualPull.stderr, actualPull.status, 'terminal_only'),
					received,
					`${vector.id}: buffered terminal stderr`
				);
				for (const mode of ['stale', 'start_refused'])
					assert.deepEqual(
						receiveOwners(fixturePolicy, actualPull.stderr, actualPull.status, mode),
						{ ollama_messages: [], mlx_messages: [], report_calls: 0 },
						`${vector.id}: ${mode} cannot publish a cause`
					);
				assert.deepEqual(
					receiveOwners(fixturePolicy, actualPull.stderr, actualPull.status, 'stale_during_report'),
					{ ollama_messages: [], mlx_messages: [], report_calls: 2 },
					`${vector.id}: reentrant report cannot publish a stale cause`
				);
			}

			if (!vector.child) {
				assert.equal(typeof packet.mlx.path, 'string');
				fs.writeFileSync(managedCalls, '');
				const actualLauncher = spawnSync(
					bash,
					['-c', fixturePosixEnvironment(packet.mlx.source, vector.env)],
					{
						env: { ...env, MANAGED_RECEIVER_CODE: '1' },
						encoding: 'utf8',
						timeout: HANG_BOUND_MS
					}
				);
				assert.ifError(actualLauncher.error);
				assert.equal(
					actualLauncher.status,
					78,
					`${vector.id}: independent managed receiver refusal, not snapshot refusal`
				);
				assert.equal(
					actualLauncher.stdout,
					`Python utilisé: ${shellPath(receiverPython)}\n`,
					`${vector.id}: no downloader execution after receiver refusal`
				);
				assert.ok(
					!actualLauncher.stdout.includes('__DLPID__'),
					`${vector.id}: no detached PID publication`
				);
				assert.equal(
					fs.readFileSync(managedCalls, 'utf8'),
					'admission\n',
					`${vector.id}: exactly one managed probe, no opaque fallback or dependency probe`
				);
				assert.ok(
					actualLauncher.stderr.includes(
						'__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:unavailable:unavailable\n'
					),
					`${vector.id}: own managed refusal receipt`
				);
				assert.deepEqual(
					receiveOwners(
						fixturePolicy,
						actualLauncher.stderr,
						actualLauncher.status,
						undefined,
						'mlx'
					),
					{ ollama_messages: [], mlx_messages: ['network.failure.unknown'], report_calls: 1 },
					`${vector.id}: MLX consumes its own unavailable receipt`
				);
				assert.deepEqual(
					receiveOwners(fixturePolicy, actualLauncher.stderr, 78, 'terminal_only', 'mlx'),
					{ ollama_messages: [], mlx_messages: ['network.failure.unknown'], report_calls: 1 },
					`${vector.id}: actual managed refusal in buffered terminal stderr`
				);
				for (const mode of ['stale', 'start_refused']) {
					assert.deepEqual(
						receiveOwners(fixturePolicy, actualLauncher.stderr, 78, mode, 'mlx'),
						{ ollama_messages: [], mlx_messages: [], report_calls: 0 },
						`${vector.id}: actual managed refusal ${mode} cannot publish`
					);
				}
				assert.deepEqual(
					receiveOwners(fixturePolicy, actualLauncher.stderr, 78, 'stale_during_report', 'mlx'),
					{ ollama_messages: [], mlx_messages: [], report_calls: 1 },
					`${vector.id}: actual managed refusal cannot publish after reentrant report`
				);
			}
		}
		console.log(`ok - ${vector.id}`);
	}
	// Independent managed-receiver expectations. The recorder authenticates no
	// native identity, performs no request and cannot reach the detached worker.
	const managedCases = [
		{
			id: 'managed-receiver-admitted-explicit-inputs',
			nativeCode: 0,
			code: 0,
			calls: 'admission\n',
			child: true
		},
		{
			id: 'managed-pac-receiver-admitted-empty-env',
			nativeCode: 0,
			code: 0,
			calls: 'admission\n',
			child: true,
			empty: true
		},
		{ id: 'managed-native-refused', nativeCode: 1, code: 78, calls: 'admission\n', child: false },
		{ id: 'managed-identity-refused', nativeCode: 64, code: 78, calls: 'admission\n', child: false }
	];
	const managedEnv = {
		https_proxy: 'http://lower.invalid:3129',
		HTTPS_PROXY: 'http://upper.invalid:3130',
		all_proxy: 'http://all-lower.invalid:3131',
		ALL_PROXY: 'http://all-upper.invalid:3132',
		no_proxy: 'lower.local',
		NO_PROXY: 'upper.local',
		UV_SYSTEM_CERTS: 'original',
		SSL_CERT_FILE: '/literal/original-ca',
		REQUESTS_CA_BUNDLE: '/literal/original-bundle'
	};
	const expectedManagedEnvironment =
		'http://lower.invalid:3129\nhttp://upper.invalid:3130\nhttp://all-lower.invalid:3131\nhttp://all-upper.invalid:3132\nlower.local\nupper.local\noriginal\n/literal/original-ca\n/literal/original-bundle\n';
	const postManagedEnvironment = path.join(temporary, 'post-managed-environment');
	fs.writeFileSync(
		fixturePolicy,
		actualPolicy +
			"\nopaque_system_proxy_snapshot() { printf '%s\\n' '<dictionary> {' ' ProxyAutoConfigEnable : 1' '}'; }\n"
	);
	for (const vector of managedCases) {
		fs.writeFileSync(managedCalls, '');
		const prelude = emittedManagedPrelude(fixturePolicy);
		const expectedEnvironment = vector.empty ? '\n\n\n\n\n\n\n\n\n' : expectedManagedEnvironment;
		const received = spawnSync(
			bash,
			[
				'-c',
				fixturePosixEnvironment(
					`PYTHON_BIN=${quote(shellPath(receiverPython))}; ` +
						prelude +
						`printf '%s\\n' "\${https_proxy-}" "\${HTTPS_PROXY-}" "\${all_proxy-}" "\${ALL_PROXY-}" "\${no_proxy-}" "\${NO_PROXY-}" "\${UV_SYSTEM_CERTS-}" "\${SSL_CERT_FILE-}" "\${REQUESTS_CA_BUNDLE-}" > ${quote(shellPath(postManagedEnvironment))}; ` +
						"printf '__MANAGED_CHILD_STARTED__\\n'",
					vector.empty ? {} : managedEnv
				)
			],
			{
				env: { ...fixtureHostEnvironment(), MANAGED_RECEIVER_CODE: String(vector.nativeCode) },
				encoding: 'utf8',
				timeout: HANG_BOUND_MS
			}
		);
		assert.ifError(received.error);
		assert.equal(received.status, vector.code, vector.id);
		assert.equal(fs.readFileSync(managedCalls, 'utf8'), vector.calls, vector.id);
		assert.equal(
			fs.readFileSync(managedEnvironment, 'utf8'),
			expectedEnvironment,
			`${vector.id}: inherited selectors, bypass and trust inputs remain untouched`
		);
		if (vector.child)
			assert.equal(
				fs.readFileSync(postManagedEnvironment, 'utf8'),
				expectedEnvironment,
				`${vector.id}: managed prelude does not rewrite inherited inputs after admission`
			);
		assert.equal(received.stdout, vector.child ? '__MANAGED_CHILD_STARTED__\n' : '', vector.id);
		assert.ok(
			received.stderr.includes(
				vector.child
					? '__ERGOPTI_OPAQUE_ADMISSION_V1__:accepted\n'
					: '__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:unavailable:unavailable\n'
			),
			vector.id
		);
		assert.ok(!received.stderr.includes('refused:verified:'), `${vector.id}: no opaque fallback`);
		console.log(`ok - ${vector.id}`);
	}
	const managedPacket = emittedOwners(fixturePolicy, receiverPython, receiverOllama);
	fs.writeFileSync(managedCalls, '');
	const admittedLauncher = spawnSync(
		bash,
		['-c', fixturePosixEnvironment(managedPacket.mlx.source, managedEnv)],
		{
			env: { ...fixtureHostEnvironment(), MANAGED_RECEIVER_CODE: '0' },
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		}
	);
	assert.ifError(admittedLauncher.error);
	// The dependency refusal has its own exit (11, since the 2026-11-15 field
	// report's bare exit 1 could not name the step) and states itself on stdout.
	assert.equal(
		admittedLauncher.status,
		11,
		'original dependency refusal stops the admitted full MLX launcher'
	);
	assert.ok(
		admittedLauncher.stdout.includes('huggingface_hub/truststore manquants (import status 1)'),
		'the dependency refusal names the import status on stdout'
	);
	assert.equal(
		fs.readFileSync(managedCalls, 'utf8'),
		'admission\ndependencies\n',
		'actual full launcher admits native receiver before original dependency probe'
	);
	assert.ok(admittedLauncher.stderr.includes('__ERGOPTI_OPAQUE_ADMISSION_V1__:accepted\n'));
	assert.ok(
		!admittedLauncher.stdout.includes('__DLPID__'),
		'no detached downloader from recording interpreter'
	);
	assert.deepEqual(
		receiveOwners(
			fixturePolicy,
			admittedLauncher.stderr,
			admittedLauncher.status,
			undefined,
			'mlx'
		),
		{ ollama_messages: [], mlx_messages: [], report_calls: 0 },
		'admitted actual MLX stderr does not publish a proxy cause'
	);
	for (const mode of ['terminal_only', 'stale', 'start_refused', 'stale_during_report']) {
		assert.deepEqual(
			receiveOwners(fixturePolicy, admittedLauncher.stderr, admittedLauncher.status, mode, 'mlx'),
			{ ollama_messages: [], mlx_messages: [], report_calls: 0 },
			`admitted actual MLX stderr: ${mode} cannot invent a proxy cause`
		);
	}
	console.log('ok - managed full MLX launcher admission and original dependency refusal');
	// Literal repeated-activation expectations: no duplicate bypass or trust export.
	const activationSequences = [
		{ id: 'default-default', modes: ['', ''] },
		{ id: 'default-opaque', modes: ['', 'opaque'] },
		{ id: 'opaque-default', modes: ['opaque', ''] },
		{ id: 'opaque-opaque', modes: ['opaque', 'opaque'] }
	];
	for (const sequence of activationSequences) {
		const env = fixtureHostEnvironment();
		env.HTTPS_PROXY = 'http://chosen.invalid:3128';
		env.NO_PROXY = 'intranet.corp,127.0.0.1';
		const script = `log_info() { :; }; log_error() { :; }; . ${quote(shellPath(policy))};
${sequence.modes.map((mode) => `apply_system_network ${mode} || exit $?;`).join('\n')}
printf '%s|%s|%s|%s|%s\\n' "$NO_PROXY" "$no_proxy" "$UV_SYSTEM_CERTS" "\${SSL_CERT_FILE:-}" "\${REQUESTS_CA_BUNDLE:-}"`;
		const received = spawnSync(bash, ['-c', script], {
			env,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
		assert.ifError(received.error);
		assert.equal(received.status, 0, sequence.id);
		assert.equal(
			received.stdout,
			'intranet.corp,127.0.0.1,localhost,::1|intranet.corp,127.0.0.1,localhost,::1|1||\n',
			sequence.id
		);
		console.log(`ok - ${sequence.id}`);
	}
	// Field run 2026-10-27 19:47 (ledger L41): an inherited CA file stopped every
	// download. Every activation drops both names, with one INFO line per name.
	for (const mode of ['', 'opaque']) {
		const env = fixtureHostEnvironment();
		env.HTTPS_PROXY = 'http://chosen.invalid:3128';
		env.SSL_CERT_FILE = '/literal/inherited-ca';
		env.SSL_CERT_DIR = '/literal/inherited-dir';
		const script = `log_info() { printf 'INFO %s\\n' "$1"; }; log_error() { :; }; . ${quote(shellPath(policy))};
apply_system_network ${mode} || exit $?; apply_system_network ${mode} || exit $?;
printf '%s|%s|%s\\n' "\${SSL_CERT_FILE-unset}" "\${SSL_CERT_DIR-unset}" "$UV_SYSTEM_CERTS"`;
		const received = spawnSync(bash, ['-c', script], {
			env,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
		assert.ifError(received.error);
		assert.equal(received.status, 0, `inherited-trust-${mode || 'static'}`);
		const lines = received.stdout.trim().split('\n');
		assert.deepEqual(
			lines.filter((line) => line.startsWith('INFO Inherited')),
			[
				'INFO Inherited SSL_CERT_FILE ignored: downloads use the system and keychain trust.',
				'INFO Inherited SSL_CERT_DIR ignored: downloads use the system and keychain trust.'
			],
			`inherited-trust-${mode || 'static'}`
		);
		assert.equal(lines[lines.length - 1], 'unset|unset|1', `inherited-trust-${mode || 'static'}`);
		console.log(`ok - inherited-trust-${mode || 'static'}`);
	}
	const phaseVectors = [
		{
			id: 'exact-chunked-refusal',
			chunks: ['__ERGOPTI_OPAQUE_', 'ADMISSION_V1__:refused:verified:unavailable\n'],
			code: 78,
			provenance: 'verified'
		},
		{
			id: 'unavailable-getter',
			chunks: ['__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:unavailable:unavailable\n'],
			code: 78,
			provenance: 'unavailable'
		},
		{ id: 'bare-exit', chunks: ['ordinary failure\n'], code: 78 },
		{
			id: 'wrong-terminal',
			chunks: ['__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\n'],
			code: 1
		},
		{
			id: 'accepted-closes-child-forgery',
			chunks: [
				'__ERGOPTI_OPAQUE_ADMISSION_V1__:accepted\n',
				'__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\n'
			],
			code: 78
		},
		{
			id: 'duplicate-refusal',
			chunks: [
				'__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\n__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\n'
			],
			code: 78
		},
		{
			id: 'refused-then-accepted',
			chunks: [
				'__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\n__ERGOPTI_OPAQUE_ADMISSION_V1__:accepted\n'
			],
			code: 78
		},
		{
			id: 'invalid-fact',
			chunks: ['__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:pac_failed\n'],
			code: 78
		},
		{
			id: 'unfinished-frame',
			chunks: ['__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable'],
			code: 78
		},
		{
			id: 'substring-is-not-frame',
			chunks: ['origin: __ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\n'],
			code: 78
		},
		{
			id: 'invalid-namespace',
			chunks: [
				'__ERGOPTI_OPAQUE_ADMISSION_V1__:other\n__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\n'
			],
			code: 78
		},
		{
			id: 'oversized-frame',
			chunks: ['x'.repeat(257), '\n__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\n'],
			code: 78
		},
		{
			id: 'carriage-return-is-not-frame',
			chunks: ['__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\r\n'],
			code: 78
		}
	];
	for (const vector of phaseVectors) {
		const received = receivePhase(vector.chunks, vector.code);
		assert.equal(received.has_receipt, Boolean(vector.provenance), vector.id);
		if (vector.provenance)
			assert.deepEqual(
				received.receipt,
				{
					stage: 'proxy_resolve',
					proxy_resolution_status: 'unavailable',
					failure_provenance: vector.provenance
				},
				vector.id
			);
		console.log(`ok - ${vector.id}`);
	}
	const forged =
		'__ERGOPTI_OPAQUE_ADMISSION_V1__:accepted\n__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:verified:unavailable\n';
	assert.deepEqual(
		receiveOwners(fixturePolicy, forged, 78),
		{ ollama_messages: [], mlx_messages: [], report_calls: 0 },
		'accepted child cannot forge a model-pull proxy cause'
	);
	const masquerade = spawnSync(
		bash,
		[
			'-c',
			`log_info() { :; }; log_error() { :; }; . ${quote(shellPath(policy))};
export HTTPS_PROXY=http://system-export.invalid:3128 https_proxy=http://system-export.invalid:3128;
opaque_system_proxy_snapshot() { printf '%s\\n' '<dictionary> {' ' ProxyAutoConfigEnable : 1' '}'; }
apply_system_network opaque; received=$?; if [ "$received" -eq 0 ]; then printf '__CHILD_STARTED__\\n'; fi; exit "$received"`
		],
		{
			env: fixtureHostEnvironment(),
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		}
	);
	assert.ifError(masquerade.error);
	assert.equal(
		masquerade.status,
		78,
		'system-exported static relay cannot bypass automatic-route admission'
	);
	assert.equal(masquerade.stdout, '', 'no child after system-export masquerade refusal');
	console.log('ok - original environment override provenance');
	const bootstrap = readSpelled(
		path.join(root, 'apps/ergoptia/src/macos/ai/engine/ensure-mlx-deps.sh')
	);
	assert.equal(
		(bootstrap.match(/apply_system_network opaque \|\| exit \$\?/g) || []).length,
		3,
		'Python download, repair rebuild and slow venv/sync each propagate refusal'
	);
	assert.ok(
		bootstrap.indexOf('apply_system_network opaque || exit $?') <
			bootstrap.indexOf('emit_marker "PYTHON_INSTALLING"'),
		'Python admission precedes download marker'
	);
	assert.ok(
		bootstrap.includes('\napply_system_network\n'),
		'native curl uv wheel and cached probes retain default activation'
	);
	const localServer = readSpelled(
		path.join(root, 'apps/ergoptia/src/macos/ai/engine/ollama/server_command.lua')
	);
	assert.ok(
		localServer.includes('NetworkEnv.prelude("OLLAMA-SERVER", M.NETWORK_OPTIONS)') &&
			!localServer.includes('opaque_prelude'),
		'local serving retains default static policy'
	);
	const hfPull = readSpelled(
		path.join(root, 'apps/ergoptia/src/macos/ai/ui/menu/models/manager_mlx_download.lua')
	);
	assert.ok(
		hfPull.includes('NetworkEnv.managed_http_prelude("MLX")'),
		'actual HF pull owns managed receiver admission'
	);
	const ollamaPull = readSpelled(
		path.join(root, 'apps/ergoptia/src/macos/ai/ui/menu/models/manager_ollama.lua')
	);
	assert.ok(
		/NetworkEnv\.opaque_prelude\("OLLAMA-PULL",\s*\{ pac_probe_client = "ollama" \}\)/.test(
			ollamaPull
		),
		'actual Ollama pull owns opaque admission'
	);
	assert.ok(
		ollamaPull.includes('TaskLifecycle.native("Ollama model pull", BASH_BIN'),
		'original owned task runs the admission wrapper'
	);
	assert.ok(
		ollamaPull.includes('end, {"-c", pull_command})'),
		'exec wrapper remains in original physical slot'
	);
	console.log('ok - actual script boundary ownership');
	// The interpreter is a closed recording boundary, not native authentication.
	// The emitted production prelude still calls the existing _resolve_worker
	// owner; its native identity tests independently cover that admission.
	const bootstrapRoot = path.join(
		temporary,
		'Bootstrap.app/Contents/Resources/apps/ergoptia/src/macos'
	);
	fs.mkdirSync(path.join(bootstrapRoot, 'core/network/adapters'), { recursive: true });
	fs.mkdirSync(path.join(bootstrapRoot, 'ai/engine'), { recursive: true });
	// A shipped bundle carries the shared proxy policy the guard's precedence is built from.
	const bundledPolicy = path.join(bootstrapRoot, '../common/core/network/data');
	fs.mkdirSync(bundledPolicy, { recursive: true });
	fs.copyFileSync(
		path.join(root, 'apps/ergoptia/src/common/core/network/data/proxy_policy.json'),
		path.join(bundledPolicy, 'proxy_policy.json')
	);
	fs.copyFileSync(
		path.join(root, 'apps/ergoptia/src/common/core/network/data/proxy_override.json'),
		path.join(bundledPolicy, 'proxy_override.json')
	);
	fs.copyFileSync(
		path.join(root, 'apps/ergoptia/src/macos/core/network/adapters/native_http.py'),
		path.join(bootstrapRoot, 'core/network/adapters/native_http.py')
	);
	fs.writeFileSync(
		path.join(bootstrapRoot, 'ai/engine/managed_bootstrap_http.py'),
		'# receiver-owned presence control\n'
	);
	const nativeCalls = path.join(temporary, 'native-admission-calls');
	const nativeInterpreter = path.join(temporary, 'native-admission-interpreter');
	fs.writeFileSync(
		nativeInterpreter,
		`#!/bin/bash\n[ "$1" = -c ] || exit 64\n` +
			`case "$2" in *'s.loader.exec_module(m); m._resolve_worker()'*) ;; *) exit 64 ;; esac\n` +
			`[ "$3" = ${quote(shellPath(path.join(bootstrapRoot, 'core/network/adapters/native_http.py')))} ] || exit 64\n` +
			`printf 'called\n' >> ${quote(shellPath(nativeCalls))}\n[ -f "$3" ] || exit 78\nexit "\${NATIVE_ADMISSION_CODE:-0}"\n`
	);
	const executable = spawnSync(bash, ['-c', `chmod +x ${quote(shellPath(nativeInterpreter))}`], {
		encoding: 'utf8',
		timeout: HANG_BOUND_MS
	});
	assert.ifError(executable.error);
	assert.equal(executable.status, 0, executable.stderr || executable.stdout);

	const bootstrapCases = [
		{
			id: 'missing-receiver-explicit-retained',
			missing: true,
			launcher: '/owned/ErgoptiPlus',
			env: { HTTPS_PROXY: 'http://chosen.invalid:3129' },
			code: 0,
			calls: 0,
			child: true
		},
		{
			id: 'missing-receiver-native-refusal',
			missing: true,
			launcher: '/owned/ErgoptiPlus',
			code: 78,
			calls: 1,
			child: false
		},
		{ id: 'native-pac-admission', launcher: '/owned/ErgoptiPlus', code: 0, calls: 1, child: true },
		{
			id: 'native-identity-refusal-no-fallback',
			launcher: '/owned/ErgoptiPlus',
			nativeCode: 1,
			code: 78,
			calls: 1,
			child: false
		},
		{ id: 'manual-pac-refusal', launcher: '', code: 78, calls: 0, child: false },
		{
			id: 'explicit-route-retained',
			launcher: '/owned/ErgoptiPlus',
			env: { HTTPS_PROXY: 'http://chosen.invalid:3129' },
			code: 0,
			calls: 0,
			child: true
		},
		{
			id: 'lowercase-route-retained',
			launcher: '/owned/ErgoptiPlus',
			env: { https_proxy: 'http://lower.invalid:3129', HTTPS_PROXY: 'http://upper.invalid:3129' },
			code: 0,
			calls: 0,
			child: true
		}
	];
	fs.writeFileSync(
		fixturePolicy,
		actualPolicy +
			"\nopaque_system_proxy_snapshot() { printf '%s\\n' '<dictionary> {' ' ProxyAutoConfigEnable : 1' '}'; }\n"
	);
	for (const vector of bootstrapCases) {
		fs.writeFileSync(nativeCalls, '');
		const receiver = path.join(bootstrapRoot, 'core/network/adapters/native_http.py');
		if (vector.missing) fs.renameSync(receiver, receiver + '.held');
		const bootstrapPrelude = emittedBootstrapPrelude(
			fixturePolicy,
			bootstrapRoot,
			nativeInterpreter
		);
		const received = spawnSync(
			bash,
			[
				'-c',
				`export ERGOPTI_LAUNCHER_EXECUTABLE=${quote(vector.launcher)} NATIVE_ADMISSION_CODE=${vector.nativeCode || 0}; ` +
					fixturePosixEnvironment(
						bootstrapPrelude + "printf '__BOOTSTRAP_CHILD_STARTED__\\n'",
						vector.env
					)
			],
			{ env: fixtureHostEnvironment(), encoding: 'utf8', timeout: HANG_BOUND_MS }
		);
		if (vector.missing) fs.renameSync(receiver + '.held', receiver);
		assert.ifError(received.error);
		assert.equal(
			received.status,
			vector.code,
			`${vector.id}: exact terminal status: ${received.stderr}`
		);
		assert.equal(
			fs.readFileSync(nativeCalls, 'utf8'),
			'called\n'.repeat(vector.calls),
			`${vector.id}: interpreter admission calls`
		);
		assert.equal(
			received.stdout,
			vector.child ? '__BOOTSTRAP_CHILD_STARTED__\n' : '',
			`${vector.id}: downstream child admission`
		);
		assert.ok(
			received.stderr.includes(
				vector.child
					? '__ERGOPTI_OPAQUE_ADMISSION_V1__:accepted\n'
					: `__ERGOPTI_OPAQUE_ADMISSION_V1__:refused:${vector.calls ? 'unavailable' : 'verified'}:unavailable\n`
			),
			vector.id
		);
		console.log(`ok - ${vector.id}`);
	}
} finally {
	fs.rmSync(temporary, { recursive: true, force: true });
}

// The actual POSIX corpus uses existing native owners. Portable shell cases do
// not grant real macOS network, package, image or device acceptance.
async function receiveSelectedReleaseCorpus() {
	if (process.platform === 'win32') {
		console.log(
			'UNEXECUTED - macOS release-stage shell corpus requires Linux/Darwin POSIX cohort ownership; Windows updater is outside this corpus; no native credit'
		);
		return;
	}
	assert.ok(['linux', 'darwin'].includes(process.platform), 'supported POSIX cohort owner');
	const { pythonExecutable } = require('../lib/host/python.cjs');
	const { createHash } = require('node:crypto');
	const { spawn } = require('node:child_process');
	const hash = (bytes) => createHash('sha256').update(bytes).digest('hex');
	const sources = new Map();
	function captureSource(relative) {
		const filename = path.join(root, relative);
		const fact = fs.lstatSync(filename, { bigint: true });
		assert.ok(fact.isFile() && !fact.isSymbolicLink() && fact.size <= 1024 * 1024);
		const bytes = fs.readFileSync(filename);
		if (sources.has(relative)) {
			const held = sources.get(relative);
			assert.equal(fact.dev, held.fact.dev);
			assert.equal(fact.ino, held.fact.ino);
			assert.equal(hash(bytes), held.sha256);
			return held.bytes;
		}
		sources.set(relative, { filename, fact, bytes, sha256: hash(bytes) });
		return bytes;
	}
	function revalidateSources() {
		for (const source of sources.values()) {
			const fact = fs.lstatSync(source.filename, { bigint: true });
			assert.ok(fact.isFile() && !fact.isSymbolicLink());
			assert.equal(fact.dev, source.fact.dev);
			assert.equal(fact.ino, source.fact.ino);
			assert.equal(hash(fs.readFileSync(source.filename)), source.sha256);
		}
	}
	const diagnosticRelative =
		'tools/diagnostics/macos/launch/tests/macos_release_stage_route_test.py';
	const stageRelative = 'apps/ergoptia/src/macos/updater/adapters/release_stage.sh';
	captureSource(diagnosticRelative);
	captureSource(stageRelative);
	captureSource('tools/lib/host/python.cjs');
	const interpreter = pythonExecutable();
	const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-release-owned-ci-'));
	fs.chmodSync(directory, 0o700);
	fs.mkdirSync(path.join(directory, 'cases'), { mode: 0o700 });
	const receiptPath = path.join(directory, 'corpus.json');
	const snapshot = path.join(directory, 'source');
	function snapshotSource(relative) {
		const bytes = captureSource(relative);
		const filename = path.join(snapshot, relative);
		fs.mkdirSync(path.dirname(filename), { recursive: true, mode: 0o700 });
		fs.writeFileSync(filename, bytes, { flag: 'wx', mode: 0o600 });
		return filename;
	}
	const diagnostic = snapshotSource(diagnosticRelative);
	const stage = path.join(root, stageRelative);
	let cancelled = false;
	let guardian = null;
	let phase = null;
	let admitted = false;
	const descriptors = [];
	const cancel = () => {
		cancelled = true;
		if (phase) phase.requestActiveCancellation();
		if (guardian && guardian.exitCode === null && guardian.signalCode === null) {
			try {
				guardian.kill('SIGTERM');
			} catch {
				// Cancellation remains failure; native closure is still mandatory.
			}
		}
	};
	process.on('SIGTERM', cancel);
	process.on('SIGINT', cancel);
	try {
		if (process.platform === 'linux') {
			plantPaths(snapshot);
			phase = require(snapshotSource('tools/test/run-linux-managed-http-native.cjs'));
			const ownerRelative = 'tools/build/linux/network-runtime/stage-linux-network-runtime.py';
			const owner = snapshotSource(ownerRelative);
			const worker = snapshotSource('tools/test/run-linux-managed-http-phase.py');
			snapshotSource('tools/lib/host/git_bash.py');
			snapshotSource('tools/__init__.py');
			const deadline = process.hrtime.bigint() + 120000000000n;
			const received = await phase.ownPhase({
				command: interpreter,
				args: ['-B', diagnostic, stage, receiptPath],
				env: process.env,
				cwd: root,
				work: directory,
				label: 'corpus',
				worker,
				owner,
				ownerSha: sources.get(ownerRelative).sha256,
				kind: 'command',
				budgetMs: 120000,
				gateDeadline: deadline,
				spawnChild: (_command, args, options) => spawn(interpreter, args, options)
			});
			assert.equal(received.error, null);
			assert.equal(received.status, 0);
			assert.equal(received.signal, null);
			assert.equal(phase.hasRetainedPhases(), false);
		} else {
			const owner = snapshotSource('tools/diagnostics/macos/processes/macos_owned_process.py');
			const closedPath = path.join(directory, 'native-closed.json');
			for (const name of ['guardian.stdout', 'guardian.stderr']) {
				descriptors.push({
					fd: fs.openSync(path.join(directory, name), 'wx', 0o600),
					state: 'open'
				});
			}
			const received = await new Promise((resolve) => {
				let refused = false;
				guardian = spawn(
					interpreter,
					[
						'-B',
						owner,
						'run',
						closedPath,
						'120',
						'--',
						interpreter,
						'-B',
						diagnostic,
						stage,
						receiptPath
					],
					{ cwd: root, env: process.env, stdio: ['ignore', descriptors[0].fd, descriptors[1].fd] }
				);
				guardian.once('spawn', () => {
					if (cancelled) cancel();
				});
				guardian.once('error', () => {
					refused = true;
				});
				guardian.once('close', (status, signal) => resolve({ status, signal, refused }));
			});
			for (const descriptor of descriptors) {
				descriptor.state = 'closing';
				fs.closeSync(descriptor.fd);
				descriptor.state = 'closed';
			}
			assert.equal(received.refused, false);
			assert.equal(received.status, 0);
			assert.equal(received.signal, null);
			const fact = fs.lstatSync(closedPath);
			assert.ok(fact.isFile() && !fact.isSymbolicLink() && fact.size <= 1024);
			assert.equal(fact.uid, process.getuid());
			assert.equal(fact.mode & 0o777, 0o600);
			assert.equal(fact.nlink, 1);
			const closed = JSON.parse(fs.readFileSync(closedPath, 'utf8'));
			assert.deepEqual(Object.keys(closed).sort(), [
				'closed',
				'exit_status',
				'group_id',
				'guardian_pid',
				'schema',
				'worker_pid'
			]);
			assert.equal(closed.schema, 1);
			assert.equal(closed.guardian_pid, guardian.pid);
			assert.ok(Number.isInteger(closed.worker_pid) && closed.worker_pid > 0);
			assert.equal(closed.group_id, closed.worker_pid);
			assert.equal(closed.closed, true);
			assert.equal(closed.exit_status, 0);
		}
		assert.equal(cancelled, false);
		revalidateSources();
		for (const [relative, source] of sources) {
			const filename = path.join(snapshot, relative);
			if (fs.existsSync(filename)) assert.equal(hash(fs.readFileSync(filename)), source.sha256);
		}
		const fact = fs.lstatSync(receiptPath);
		assert.ok(fact.isFile() && !fact.isSymbolicLink() && fact.size <= 1024 * 1024);
		const receipt = JSON.parse(fs.readFileSync(receiptPath, 'utf8'));
		assert.deepEqual(Object.keys(receipt).sort(), [
			'failures',
			'kind',
			'no_genuine_native_qualification',
			'observations',
			'script',
			'script_sha256',
			'version'
		]);
		assert.equal(receipt.version, 1);
		assert.equal(receipt.kind, 'portable-authored-shell-only');
		assert.equal(receipt.no_genuine_native_qualification, true);
		assert.equal(receipt.script, fs.realpathSync(stage));
		assert.equal(receipt.script_sha256, sources.get(stageRelative).sha256);
		assert.deepEqual(receipt.failures, []);
		assert.ok(Array.isArray(receipt.observations));
		assert.equal(receipt.observations.length, 50);
		assert.equal(new Set(receipt.observations.map((entry) => entry.name)).size, 50);
		for (const observation of receipt.observations) {
			assert.deepEqual(Object.keys(observation).sort(), [
				'actual_calls',
				'actual_rows',
				'actual_status',
				'errors',
				'expected_calls',
				'expected_status',
				'name',
				'stderr_hex',
				'stdout_hex'
			]);
			assert.equal(typeof observation.name, 'string');
			assert.ok(observation.name.length > 0);
			assert.ok([0, 10, 21, 22, 25, 26, 27].includes(observation.expected_status));
			assert.equal(observation.actual_status, observation.expected_status);
			assert.deepEqual(observation.actual_calls, observation.expected_calls);
			assert.deepEqual(observation.errors, []);
		}
		admitted = true;
		for (const observation of receipt.observations) {
			console.log(`ok - selected-release receipt ${observation.name} (portable shell only)`);
		}
	} finally {
		for (const descriptor of descriptors) {
			if (descriptor.state !== 'open') continue;
			descriptor.state = 'closing';
			try {
				fs.closeSync(descriptor.fd);
				descriptor.state = 'closed';
			} catch {
				descriptor.state = 'uncertain-close';
				admitted = false;
			}
		}
		if (descriptors.some((descriptor) => descriptor.state !== 'closed')) {
			admitted = false;
			throw new Error('Owned capture retirement refused');
		}
		if (admitted && !cancelled) fs.rmSync(directory, { recursive: true, force: true });
		// Failure preserves all case inputs/captures. A live Linux phase keeps
		// its original watcher, child and cancellation admission referenced.
		if (!phase || !phase.hasRetainedPhases()) {
			process.removeListener('SIGTERM', cancel);
			process.removeListener('SIGINT', cancel);
		}
	}
}

(async () => {
	await receiveSelectedReleaseCorpus();
})().catch(() => {
	console.error(
		'FAIL - selected-release cohort capability, source, receipt or retirement refused; owned inputs retained'
	);
	process.exitCode = 1;
});
