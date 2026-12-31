// tools/test/shipped_shell/ai_network_routes.test.cjs

/**
 * ==============================================================================
 * MODULE: AI Installers Routes
 * DESCRIPTION:
 * Which proxy network-retry.sh gives to the downloads of the macOS AI installers: the
 * one of the settings of Ergopti, of the shell, or of the system, and what it
 * refuses to guess.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { NAMES, RELAY, both, plantPolicy } = require('./lib/network_world.cjs');
const { DISPLAY } = require('./lib/product_names.cjs');

linuxOnly('AI Installers Routes');

const cases = openCases('ai installers routes');
const { check, finish } = cases;
const LOOPBACK = 'localhost,127.0.0.1,::1';
const OTHER = 'http://other.example:80';
const plantNetwork = () => plantPolicy(cases);
const system = (...lines) => ({
	SCUTIL: `<dictionary> {\\n${lines.map((line) => `  ${line}\\n`).join('')}}\\n`
});
const plainly = (exclusions = LOOPBACK) => ({
	NO_PROXY: exclusions,
	no_proxy: exclusions,
	UV_SYSTEM_CERTS: '1'
});

/** What the user chose in the settings of the application. */
function overrides() {
	const everything = Object.fromEntries(NAMES.map((name) => [name, OTHER]));
	for (const mode of ['', ' opaque']) {
		check(`« direct » sends everything direct${mode}`, () => {
			const run = plantNetwork().child(`apply_system_network${mode}`, {
				...everything,
				ERGOPTI_PROXY_OVERRIDE: 'direct',
				...system('HTTPSEnable : 1', 'HTTPSProxy : corp')
			});
			assert.deepEqual([run.status, run.given], [0, plainly('*')]);
			assert.equal(
				run.said,
				`INFO Downloads go direct: the proxy override in the ${DISPLAY} settings says so.\n`
			);
		});
		for (const relay of [RELAY, 'https://r:1', 'socks5://r:1', 'socks5h://r:1'])
			check(`the relay ${relay} of the settings wins over every other${mode}`, () => {
				const run = plantNetwork().child(`apply_system_network${mode}`, {
					...everything,
					ERGOPTI_PROXY_OVERRIDE: relay
				});
				const route = { ...both(relay), HTTP_PROXY: relay, http_proxy: relay };
				assert.deepEqual([run.status, run.given], [0, { ...route, ...plainly() }]);
				assert.equal(
					run.said,
					`INFO Downloads use the relay the proxy override in the ${DISPLAY} settings names.\n`
				);
			});
		check(`another word is refused${mode}`, () => {
			const run = plantNetwork().policy(
				`apply_system_network${mode}; echo "$? $OPAQUE_NETWORK_FAILURE_PROVENANCE $OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS"`,
				{ ERGOPTI_PROXY_OVERRIDE: 'relay.example:3128' }
			);
			assert.equal(run.stdout, '78 verified unavailable\n');
			assert.equal(
				run.stderr,
				`ERROR The proxy override in the ${DISPLAY} settings is not valid. No download was started.\n`
			);
		});
	}
	check('a script started by the download finds the same choice', () => {
		for (const choice of ['direct', RELAY]) {
			const at = plantNetwork();
			const run = at.policy('unset -f env; printenv ERGOPTI_PROXY_OVERRIDE', {
				ERGOPTI_PROXY_OVERRIDE: choice
			});
			assert.equal(run.stdout, `${choice}\n`);
		}
	});
}

const HTTPS = ['HTTPSEnable : 1', 'HTTPSProxy : corp.example', 'HTTPSPort : 8443'];
const HTTP = ['HTTPEnable : 1', 'HTTPProxy : web.example', 'HTTPPort : 8080'];
const EXCEPTIONS = ['ExceptionsList : <array> {', '  0 : *.corp.example', '  1 : 10.0.0.1  ', '}'];
const SECURE = both('http://corp.example:8443');
const NAMED = 'INFO Downloads use the relay the system network settings name.\n';
const given = (
	name,
	settings,
	expected,
	{ env = {}, said = NAMED, modes = ['', ' opaque'] } = {}
) => {
	for (const mode of modes)
		check(`${name}${mode}`, () => {
			const run = plantNetwork().child(`apply_system_network${mode}`, {
				...system(...settings),
				...env
			});
			assert.deepEqual([run.status, run.given], [0, expected]);
			assert.equal(run.said, mode ? '' : said);
		});
};

/** What macOS says of the network. */
function systems() {
	const WEB = { HTTP_PROXY: 'http://web.example:8080', http_proxy: 'http://web.example:8080' };
	given('a plain network changes nothing', [], plainly(), { said: '' });
	given('the two relays are given to the downloads', [...HTTPS, ...HTTP], {
		...SECURE,
		...WEB,
		...plainly()
	});
	given('the relay for the web alone too', HTTP, { ...WEB, ...plainly() });
	given('a relay without a port keeps its name', ['HTTPSEnable : 1', 'HTTPSProxy : corp'], {
		...both('http://corp'),
		...plainly()
	});
	given('the web relay without a port too', ['HTTPEnable : 1', 'HTTPProxy : web'], {
		HTTP_PROXY: 'http://web',
		http_proxy: 'http://web',
		...plainly()
	});
	given(
		'a relay that is off is not used',
		['HTTPSEnable : 0', ...HTTPS.slice(1), 'HTTPEnable : 0', ...HTTP.slice(1)],
		plainly(),
		{ said: '' }
	);
	given('the exceptions are given with a relay', [...EXCEPTIONS, ...HTTPS], {
		...SECURE,
		...plainly(`.corp.example,10.0.0.1,${LOOPBACK}`)
	});
	given('the exceptions alone are nothing', EXCEPTIONS, plainly(), { said: '' });
	given(
		'a name of this machine is not excluded twice',
		['ExceptionsList : <array> {', '  0 : localhost', '}', ...HTTPS],
		{
			...SECURE,
			...plainly('localhost,127.0.0.1,::1')
		}
	);
	given(
		'the relay of the shell wins',
		HTTPS,
		{ ...both(RELAY), ...plainly('mine') },
		{
			env: { https_proxy: RELAY, NO_PROXY: 'mine' },
			modes: []
		}
	);
	const HOST =
		'INFO Inherited SSL_CERT_FILE ignored: downloads use the system and keychain trust.\nINFO Inherited SSL_CERT_DIR ignored: downloads use the system and keychain trust.\n';
	check('the certificates of the shell are left, and said once', () => {
		const run = plantNetwork().child('apply_system_network; apply_system_network opaque', {
			SSL_CERT_FILE: '/a',
			SSL_CERT_DIR: '/b'
		});
		assert.deepEqual([run.given, run.said], [plainly(), HOST]);
	});
	for (const [index, name] of NAMES.entries())
		check(`the relay ${name} of the shell keeps that of the system away`, () => {
			const run = plantNetwork().child('apply_system_network', {
				...system(...HTTPS),
				[name]: RELAY
			});
			assert.deepEqual(run.given, { [name]: RELAY, ...plainly() }, `${index}`);
			assert.equal(run.said, '');
		});
	check('a client of one relay gets the first of the shell, small letters first', () => {
		const order = ['https_proxy', 'HTTPS_PROXY', 'all_proxy', 'ALL_PROXY'];
		order.forEach((name, index) => {
			const env = Object.fromEntries(
				order.slice(index).map((other) => [other, `http://${other}:1`])
			);
			const run = plantNetwork().child('apply_system_network opaque', env);
			assert.equal(run.given.HTTPS_PROXY, `http://${name}:1`);
			assert.equal(run.given.https_proxy, `http://${name}:1`);
		});
	});
}

function partialSystems() {
	for (const [name, env, kept] of [
		['HTTP_PROXY', { HTTP_PROXY: OTHER }, { HTTP_PROXY: OTHER }],
		['http_proxy', { http_proxy: OTHER }, { http_proxy: OTHER }]
	])
		check(`a client of one relay keeps the ${name} of the shell`, () => {
			const run = plantNetwork().child('apply_system_network opaque', {
				...system(...HTTPS, ...HTTP),
				...env
			});
			assert.deepEqual(run.given, { ...SECURE, ...kept, ...plainly() });
		});
	for (const name of ['NO_PROXY', 'no_proxy'])
		check(`a client of one relay keeps the ${name} of the shell`, () => {
			const run = plantNetwork().child('apply_system_network opaque', {
				...system(...EXCEPTIONS, ...HTTPS),
				[name]: 'mine'
			});
			assert.deepEqual(run.given, { ...SECURE, ...plainly(`mine,${LOOPBACK}`) });
		});
	check('a system that does not answer is a plain network for the others', () => {
		const at = plantNetwork();
		at.stub('scutil', 'echo noise >&2; exit 1');
		const run = at.child('apply_system_network');
		assert.deepEqual([run.status, run.given, run.said], [0, plainly(), '']);
	});
}

/** A configuration only the launcher can evaluate. */
function automatic() {
	const PAC = system('ProxyAutoConfigEnable : 1', 'ProxyAutoConfigURLString : http://pac/x');
	const WPAD = system('ProxyAutoDiscoveryEnable : 1');
	const ORIGIN = { OPAQUE_NETWORK_PAC_PROBE_URL: 'https://a.invalid' };
	const ORIGINS = { OPAQUE_NETWORK_PAC_PROBE_URLS: 'https://a.invalid https://b.invalid' };
	const EVALUATED =
		'INFO Automatic network settings will be evaluated by the native download helper.\n';
	const told = (name, env, body, expected, said) =>
		check(name, () => {
			const at = plantNetwork();
			const run = at.child('apply_system_network', { ...(body ? at.launcher(body) : {}), ...env });
			assert.deepEqual([run.status, run.given, run.said], [0, expected, said]);
		});
	told(
		'without the application an automatic configuration needs a relay',
		PAC,
		null,
		plainly(),
		'INFO Automatic network settings require the native download helper or an explicit relay.\n'
	);
	told('the application evaluates it for each download', PAC, 'exit 0', plainly(), EVALUATED);
	told('a discovered configuration too', WPAD, 'exit 0', plainly(), EVALUATED);
	const USED = 'INFO Model downloads use the relay the automatic network settings name.\n';
	const RELAYED = 'INFO Downloads use the relay the system network settings name.\n';
	told(
		'the relay it names for one address is used',
		{ ...PAC, ...ORIGIN },
		`echo "ROUTE ${RELAY}"`,
		{ ...both(RELAY), ...plainly() },
		USED + RELAYED
	);
	told(
		'an address it sends direct is excluded',
		{ ...PAC, ...ORIGINS },
		`case "$2" in *a.invalid) echo "ROUTE ${RELAY}" ;; *) echo 'ROUTE direct' ;; esac`,
		{ ...both(RELAY), ...plainly(`b.invalid,${LOOPBACK}`) },
		USED + RELAYED
	);
	told(
		'an unusable configuration sends the downloads direct',
		{ ...PAC, ...ORIGIN },
		'echo "STAGE native_pac_download"; echo "STAGE native_proxy_lookup"; exit 1',
		plainly(),
		'INFO The automatic network settings named no route (native_pac_download).\n' +
			'__ERGOPTI_PAC_DIRECT_FALLBACK_V1__:native_pac_download\n' +
			'INFO WARNING: The automatic network configuration could not be used (native_pac_download). Trying a direct connection.\n'
	);
	told(
		'a launcher that fails without a reason leaves the download to try',
		{ ...PAC, ...ORIGIN },
		'exit 1',
		plainly(),
		`INFO The automatic network settings named no route (unknown step).\n${EVALUATED}`
	);
	const refused = (name, settings, words) =>
		check(name, () => {
			const run = plantNetwork().policy(
				'apply_system_network opaque; echo "$? $OPAQUE_NETWORK_FAILURE_PROVENANCE $OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS"',
				settings
			);
			assert.equal(run.stdout, '78 verified unavailable\n');
			assert.equal(
				run.stderr,
				`ERROR The system proxy configuration (${words}) cannot be used by this client. No download was started.\n`
			);
		});
	refused('a client of one relay refuses it', PAC, 'an automatic proxy configuration file (PAC)');
	refused('a client of one relay refuses the discovery', WPAD, 'automatic proxy discovery (WPAD)');
	refused(
		'a client of one relay refuses a SOCKS relay',
		system('SOCKSEnable : 1', 'SOCKSProxy : s', 'SOCKSPort : 1'),
		'a SOCKS proxy without an HTTPS proxy'
	);
}

function unreadable() {
	check('settings that cannot be read stop a client of one relay', () => {
		const run = plantNetwork().policy(
			'apply_system_network opaque; echo "$? $OPAQUE_NETWORK_FAILURE_PROVENANCE $OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS"',
			{ SCUTIL: 'nonsense\\n' }
		);
		assert.equal(run.stdout, '78 unavailable unavailable\n');
		assert.equal(
			run.stderr,
			'ERROR The system network configuration could not be read. No download was started.\n'
		);
	});
}

/** The list of the addresses each client contacts. */
function origins() {
	const LIST =
		'{\n"one": ["https://a", "https://b"],\n"two" : [\n"https://c",\n"https://d" ],\n"none": [] }\n';
	const listed = (name, words, status, expected) =>
		check(name, () => {
			const at = plantNetwork();
			fs.writeFileSync(path.join(at.base, 'list.json'), LIST);
			const run = at.policy(`route_origins_for_client ${words}`);
			assert.deepEqual([run.status, run.stdout], [status, expected]);
		});
	listed(
		'the addresses of a client are those of its list',
		'two list.json',
		0,
		'https://c\nhttps://d\n'
	);
	listed('an unknown client has none', 'three list.json', 1, '');
	listed('a client without a name has none', '"" list.json', 1, '');
	listed('a list that is not there is told by the status', 'two absent.json', 1, '');
	check('the list of the bundle is the one beside the scripts, unless another is named', () => {
		const at = plantNetwork();
		fs.writeFileSync(path.join(at.base, 'list.json'), LIST);
		const own = at.policy(
			'route_origins_for_client uv; echo "$ROUTE_ORIGINS_FILE ${ROUTE_ORIGINS_DIR-gone}"'
		);
		assert.match(own.stdout, /^https:\/\//);
		assert.ok(
			own.stdout.endsWith(`${at.base}/bundle/common/core/network/data/route_origins.json gone\n`)
		);
		const other = at.policy('route_origins_for_client two', { ROUTE_ORIGINS_FILE: 'list.json' });
		assert.equal(other.stdout, 'https://c\nhttps://d\n');
	});
	check('a bundle without its list is told only when it is asked', () => {
		const at = plantNetwork();
		fs.rmSync(path.join(at.base, 'bundle', 'common', 'core', 'network'), { recursive: true });
		const run = at.policy('set -e; . "$SCRIPT_DIR/network-retry.sh"; echo "$ROUTE_ORIGINS_FILE"');
		assert.deepEqual([run.status, run.stderr], [0, '']);
		assert.match(run.stdout, /(\/\.\.){3}\/common\/core\/network\/data\/route_origins\.json\n$/);
		assert.equal(at.policy('route_origins_for_client uv').status, 1);
	});
}

try {
	overrides();
	systems();
	partialSystems();
	automatic();
	unreadable();
	origins();
} finally {
	finish();
}
