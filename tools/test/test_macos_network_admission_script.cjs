// tools/test/test_macos_network_admission_script.cjs

/**
 * ==============================================================================
 * MODULE: What A Child Of The macOS Installers Receives
 * DESCRIPTION:
 * Sources the shipped network-retry.sh and activates it over the settings of a Mac:
 * named relays, an automatic configuration, a sign-in relay, or none of them.
 *
 * FEATURES & RATIONALE:
 * 1. The admission and route contract checks prove which route is chosen. This one
 *    reads what the child then holds, exceptions included, and the sentence a user
 *    finds in the log when there is no route.
 * 2. The settings command and the launcher are doubles that note each question.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { ADDRESS, DIGEST, prepare } = require('./lib/macos_network_policy_host.cjs');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { quote, runScenarios } = require('./lib/macos_script_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The network policy is a macOS shell script; not run on Windows.');
	process.exit(0);
}

const SETTINGS = `<dictionary> {
  ExceptionsList : <array> {
    0 : *.local
    1 : intranet.example
  }
  HTTPEnable : 1
  HTTPPort : 3128
  HTTPProxy : plain.example
  HTTPSEnable : 1
  HTTPSPort : 3129
  HTTPSProxy : secure.example
}
`;
const AUTOMATIC =
	'<dictionary> {\n  ProxyAutoConfigEnable : 1\n  ProxyAutoConfigURLString : http://a.example/p\n}\n';
const DISCOVERY = '<dictionary> {\n  ProxyAutoDiscoveryEnable : 1\n}\n';
/** The sign-in relay beside the launcher, and a daemon started through it. */
function signInRelay(host, mac) {
	const relay = path.join(path.dirname(mac.launcher), 'ergopti-proxy-relay');
	const install = (answer) =>
		host.write(
			relay,
			`#!/bin/sh
line=relay; for word in "$@"; do line="$line|$word"; done; printf '%s\\n' "$line" >> ${quote(host.log)}
[ "$1" != probe ] || { printf '%s' ${quote(answer)}; exit 0; }
while [ "$1" != -- ]; do shift; done; shift; exec "$@"
`,
			0o755
		);
	const settings = {
		...mac.native,
		HTTPS_PROXY: 'http://relay.example:3128/',
		ERGOPTI_PROXY_RELAY_DIAL_MS: '10',
		ERGOPTI_PROXY_RELAY_HANDSHAKE_MS: '20',
		ERGOPTI_PROXY_RELAY_IDLE_MS: '30',
		OPAQUE_NETWORK_PAC_PROBE_URLS: 'https://one.example https://two.example'
	};
	const start = (extra) =>
		mac.call(`run_with_proxy_sign_in_relay sh -c 'echo "started \${HTTPS_PROXY:-none}"'`, {
			...settings,
			...extra
		});
	return { install, relay, settings, start };
}

runScenarios('network admission', [
	[
		'the relays and exceptions of the system settings reach every child, once',
		(host) => {
			const mac = prepare(host);
			host.write('proxy', SETTINGS);
			const shown =
				'echo "$HTTPS_PROXY $https_proxy ${HTTP_PROXY:-} ${http_proxy:-} $NO_PROXY $no_proxy"';
			const local = '.local,intranet.example,localhost,127.0.0.1,::1';
			for (const [mode, said] of [
				['', 'INFO Downloads use the relay the system network settings name.\n'],
				['opaque', '']
			]) {
				const run = mac.call(`apply_system_network ${mode}\n${shown}`);
				assert.equal(run.status, 0, run.stderr);
				assert.equal(
					run.stdout,
					`${'http://secure.example:3129 '.repeat(2)}${'http://plain.example:3128 '.repeat(2)}${local} ${local}\n`
				);
				assert.equal(run.stderr, said);
			}
			// What the user already chose for plain addresses and exceptions stays.
			const kept = mac.call(`apply_system_network opaque\n${shown}`, {
				HTTP_PROXY: 'http://mine.example:1',
				NO_PROXY: 'mine.example'
			});
			const own = 'mine.example,localhost,127.0.0.1,::1';
			assert.equal(
				kept.stdout,
				`${'http://secure.example:3129 '.repeat(2)}http://mine.example:1  ${own} ${own}\n`
			);
		}
	],
	[
		'an activation that refuses says the setting, and a later one starts afresh',
		(host) => {
			const mac = prepare(host);
			const facts = '"$OPAQUE_NETWORK_FAILURE_PROVENANCE,$OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS"';
			const admit = (extra, mode = 'opaque') =>
				mac.call(
					`OPAQUE_NETWORK_FAILURE_PROVENANCE=old OPAQUE_NETWORK_PROXY_RESOLUTION_STATUS=old
apply_system_network ${mode} && echo admitted ${facts} || echo $? ${facts}`,
					extra
				);
			assert.equal(admit({}).stdout, 'admitted ,\n');
			const cannot = (setting) =>
				`ERROR The system proxy configuration (${setting}) cannot be used by this client. No download was started.\n`;
			for (const [settings, word, said] of [
				[AUTOMATIC, 'verified', cannot('an automatic proxy configuration file (PAC)')],
				[DISCOVERY, 'verified', cannot('automatic proxy discovery (WPAD)')],
				[
					'<dictionary> {\n  SOCKSEnable : 1\n  SOCKSProxy : socks.example\n}\n',
					'verified',
					cannot('a SOCKS proxy without an HTTPS proxy')
				],
				[
					'not a dictionary\n',
					'unavailable',
					'ERROR The system network configuration could not be read. No download was started.\n'
				]
			]) {
				host.write('proxy', settings);
				const run = admit({});
				assert.equal(run.stdout, `78 ${word},unavailable\n`);
				assert.equal(run.stderr, said);
			}
			for (const mode of ['', 'opaque']) {
				const run = admit({ ERGOPTI_PROXY_OVERRIDE: 'ftp://odd' }, mode);
				assert.equal(run.stdout, '78 verified,unavailable\n');
			}
			const direct = admit({ ERGOPTI_PROXY_OVERRIDE: 'direct' }, '');
			const trusted = mac.call(
				'apply_system_network\necho "$UV_SYSTEM_CERTS ${SSL_CERT_FILE:-none} $NO_PROXY"',
				{
					ERGOPTI_PROXY_OVERRIDE: 'direct',
					SSL_CERT_FILE: '/a/bundle.pem'
				}
			);
			assert.equal(trusted.stdout, '1 none *\n', 'a direct route keeps the system trust');
			assert.match(direct.stdout, /^admitted /);
			host.write('scutil-refuses', '');
			const closed = mac.call(
				`managed_bootstrap_download ${quote(ADDRESS)} ${quote(mac.output)} ${DIGEST} || echo "refused $?"`
			);
			assert.equal(closed.stdout, 'refused 78\n');
			assert.deepEqual(host.calls('curl'), [], 'a refused network is not tried all the same');
		}
	],
	[
		'where the settings command does not exist, a download goes on and an admission refuses',
		(host) => {
			const mac = prepare(host);
			fs.renameSync(path.join(host.bin, 'scutil'), mac.at('scutil-away'));
			const run = mac.download('"" resilient', {});
			assert.equal(run.status, 0, run.stderr);
			const admission = mac.call('apply_system_network opaque');
			assert.equal(admission.status, 78);
			assert.equal(
				admission.stderr,
				'ERROR The system network configuration is unavailable. No download was started.\n'
			);
		}
	],
	[
		'an automatic configuration is asked of the launcher, for each address of the download',
		(host) => {
			const mac = prepare(host);
			const answer = (text, status = 0) =>
				fs.writeFileSync(
					mac.launcher,
					`#!/bin/sh\nprintf 'launcher|%s|%s|%s\\n' "$@" >> ${quote(host.log)}\necho ${quote(text)}\nexit ${status}\n`
				);
			const ask = (extra) =>
				mac.call(
					`OPAQUE_NETWORK_ROUTE_LOOKUP_STAGE=native_old
resolve_system_route_for_probe && echo "found \${HTTPS_PROXY:-none} \${NO_PROXY:-none}" || echo "none $OPAQUE_NETWORK_ROUTE_LOOKUP_STAGE"`,
					{ ...mac.native, ...extra }
				);
			const urls = { OPAQUE_NETWORK_PAC_PROBE_URLS: 'https://a.example\nhttps://b.example' };
			answer('ROUTE http://relay.example:3128');
			const found = ask(urls);
			assert.equal(found.stdout, 'found http://relay.example:3128 none\n');
			assert.equal(
				found.stderr,
				'INFO Model downloads use the relay the automatic network settings name.\n'
			);
			assert.deepEqual(host.calls('launcher'), [
				['--managed-proxy-route', 'https://a.example', '20'],
				['--managed-proxy-route', 'https://b.example', '20']
			]);
			answer('ROUTE direct');
			const direct = ask(urls);
			assert.equal(direct.stdout, 'found none none\n');
			assert.equal(
				direct.stderr,
				'INFO The automatic network settings send model downloads directly.\n'
			);
			for (const settings of [AUTOMATIC, DISCOVERY]) {
				host.write('proxy', settings);
				const run = mac.call('apply_system_network opaque', { ...mac.native, ...urls });
				assert.equal(run.status, 0, run.stderr);
			}
			host.forget();
			host.write('proxy', SETTINGS);
			assert.equal(mac.call('apply_system_network opaque', { ...mac.native, ...urls }).status, 0);
			assert.deepEqual(host.calls('launcher'), [], 'named relays need no question');
			for (const extra of [{}, { OPAQUE_NETWORK_PAC_PROBE_URL: 'http://a.example' }]) {
				const run = ask(extra);
				assert.deepEqual([run.stdout, run.stderr], ['none \n', '']);
			}
			assert.deepEqual(host.calls('launcher'), []);
			answer('nothing useful', 3);
			const failed = ask(urls);
			assert.equal(failed.stdout, 'none \n');
			assert.equal(
				failed.stderr,
				'INFO The automatic network settings named no route (unknown step).\n'
			);
			answer('STAGE native_pac_download', 3);
			assert.equal(ask(urls).stdout, 'none native_pac_download\n');
			answer('ROUTE direct');
			host.refusing('awk')('-F*');
			assert.equal(ask(urls).stdout, 'none \n', 'a plan nothing computes is no plan');
		}
	],
	[
		'the address list is found from any folder, and keeps its name where it is missing',
		(host) => {
			const mac = prepare(host);
			const lines =
				'set -eu; cd "$1"; . ./network-retry.sh; cd /; route_origins_for_client uv | head -n 1; echo "$ROUTE_ORIGINS_FILE ${ROUTE_ORIGINS_DIR-}"';
			const from = (folder) => host.run(bashExecutable(), ['-c', lines, 'relative', folder]);
			const found = from(mac.folder);
			assert.match(found.stdout, /^https:\/\/.*\n\/.*\/route_origins\.json \n$/, found.stderr);
			const alone = host.folder('alone');
			fs.copyFileSync(
				path.join(mac.folder, 'network-retry.sh'),
				path.join(alone, 'network-retry.sh')
			);
			assert.match(from(alone).stdout, /^.*\/route_origins\.json \n$/);
		}
	],
	[
		'an address list that is missing answers no, in silence',
		(host) => {
			const mac = prepare(host);
			const run = mac.call('route_origins_for_client uv /nowhere/list.json || echo "no $?"');
			assert.deepEqual([run.stdout, run.stderr], ['no 1\n', '']);
			assert.match(mac.call('route_origins_for_client uv').stdout, /^https:\/\//);
		}
	],
	[
		'the daemon starts under the sign-in relay only where one is installed and needed',
		(host) => {
			const mac = prepare(host);
			const { install, start } = signInRelay(host, mac);
			install('{"schema":1,"status":"required","scheme":"ntlm"}');
			const signed = start();
			assert.equal(signed.stdout, 'started http://relay.example:3128/\n');
			assert.equal(
				signed.stderr,
				'INFO The proxy demands a network sign-in: model downloads go through the local relay.\n'
			);
			const limits = ['--dial-timeout-ms', '10', '--handshake-timeout-ms', '20'];
			const upstream = ['--upstream', 'http://relay.example:3128'];
			assert.deepEqual(host.calls('relay'), [
				['probe', ...upstream, '--authority', 'one.example:443', ...limits],
				[
					'run',
					...upstream,
					'--variable',
					'HTTPS_PROXY',
					'--variable',
					'https_proxy',
					...limits,
					'--idle-timeout-ms',
					'30',
					'--',
					'sh',
					'-c',
					'echo "started ${HTTPS_PROXY:-none}"'
				]
			]);
		}
	],
	[
		'without a usable sign-in relay the daemon still starts, and the reason is said',
		(host) => {
			const mac = prepare(host);
			const { install, relay, settings, start } = signInRelay(host, mac);
			install('');
			const odd = start({ OPAQUE_NETWORK_PAC_PROBE_URLS: 'https://bad_host' });
			assert.equal(odd.stdout, 'started none\n');
			assert.match(odd.stderr, /its inputs are incomplete \(relay_unavailable\)/);
			// A refusal nobody can write down does not keep the daemon from starting.
			const receipt = host.write('a-file', '');
			const unwritten = start({
				OPAQUE_NETWORK_PAC_PROBE_URLS: 'https://bad_host',
				ERGOPTI_PROXY_RELAY_REFUSAL_FILE: path.join(receipt, 'refusal')
			});
			assert.equal(unwritten.stdout, 'started none\n');
			assert.match(
				unwritten.stderr,
				/could not be recorded for the model pull \(relay_unavailable\)/
			);
			const absent = (extra) => {
				const run = start(extra);
				assert.equal(run.stdout, 'started http://relay.example:3128/\n', run.stderr);
				assert.match(
					run.stderr,
					/^INFO The proxy sign-in relay is not installed: .*\(not_installed\)/
				);
			};
			absent({ ERGOPTI_LAUNCHER_INODE: '1' });
			fs.chmodSync(relay, 0o644);
			absent();
			fs.renameSync(relay, mac.at('relay-away'));
			absent();
			fs.chmodSync(mac.at('relay-away'), 0o755);
			fs.symlinkSync(mac.at('relay-away'), relay);
			absent();
			fs.renameSync(relay, mac.at('link-away'));
			fs.mkdirSync(relay);
			absent();
			assert.deepEqual(host.calls('relay'), []);
			assert.equal(
				mac.call('run_with_proxy_sign_in_relay || echo "no $?"', settings).stdout,
				'no 2\n'
			);
		}
	]
]);
