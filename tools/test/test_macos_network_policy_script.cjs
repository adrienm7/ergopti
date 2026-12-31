// tools/test/test_macos_network_policy_script.cjs

/**
 * ==============================================================================
 * MODULE: The Downloads And Retries Of The macOS Network Policy
 * DESCRIPTION:
 * Sources the shipped network-retry.sh as an installer does and calls what every
 * installer calls: one download by each of its three ways, and the retry loop.
 *
 * FEATURES & RATIONALE:
 * 1. The admission, route contract and sign-in relay checks prove which route a
 *    Mac's settings lead to. This one adds what a child then receives, and what
 *    the user reads when no route is found.
 * 2. The commands are doubles that note their arguments: a limit that is lost
 *    leaves a user in front of a download that never ends.
 *
 * ROOT CAUSE ENCODED (bootstrap-curl-digest): the digest was given to the native
 * worker and dropped on the way to curl, so a file from a relay was accepted
 * whatever it held.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { folderName } = require('./lib/app-dirs.cjs');
const { quote, runScenarios } = require('./lib/macos_script_host.cjs');
const { installerOn } = require('./lib/macos_uv_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The network policy is a macOS shell script; not run on Windows.');
	process.exit(0);
}

const ADDRESS = 'https://files.example/some/file.bin?part=1';
const CONTENT = 'the pinned content';
const DIGEST = crypto.createHash('sha256').update(CONTENT).digest('hex');
const RELAY = { HTTPS_PROXY: 'http://relay.example:3128' };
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
const LIMITS = ['--connect-timeout', '30'];
const RETRIES = ['--retry', '5', '--retry-delay', '5', '--retry-max-time', '300'];

/** The policy, a curl that serves one content, and a launcher that can too. */
function prepare(host) {
	const mac = installerOn(host, 'uv-release.sh');
	const folder = path.dirname(mac.file);
	const policy = path.join(folder, 'network-retry.sh');
	host.write('content', CONTENT);
	host.double(
		'curl',
		`status=$(cat ${quote(mac.at('curl-status'))} 2>/dev/null || echo 0)
while [ "$#" -gt 2 ]; do [ "$1" != -o ] || cp ${quote(mac.at('content'))} "$2"; shift; done
exit "$status"`
	);
	const name = folderName('macos');
	const launcher = host.write(
		`${name}.app/Contents/MacOS/${name}`,
		`#!/bin/sh
printf 'launcher|%s|%s\\n' "$1" "$2" >> ${quote(host.log)}
echo $$ > ${quote(mac.at('launcher-pid'))}
cat > ${quote(mac.at('order.json'))}
[ ! -e ${quote(mac.at('launcher-status'))} ] || exit "$(cat ${quote(mac.at('launcher-status'))})"`,
		0o755
	);
	const { dev, ino } = fs.statSync(launcher);
	const output = path.join(host.root, 'got "it"');
	return {
		...mac,
		folder,
		launcher,
		output,
		native: {
			ERGOPTI_LAUNCHER_EXECUTABLE: launcher,
			ERGOPTI_LAUNCHER_DEVICE: String(dev),
			ERGOPTI_LAUNCHER_INODE: String(ino)
		},
		/** Runs lines of an installer that sourced the policy. */
		call: (lines, extra) =>
			host.run(
				bashExecutable(),
				[
					'-c',
					`set -eu
SCRIPT_DIR=${quote(folder)}
log_info() { printf 'INFO %s\\n' "$1" >&2; }
log_error() { printf 'ERROR %s\\n' "$1" >&2; }
. ${quote(policy)}
${lines}`
				],
				extra
			),
		/** One download, with what follows the digest. */
		download(more = '', extra = RELAY, digest = DIGEST) {
			return this.call(
				`managed_bootstrap_download ${quote(ADDRESS)} ${quote(output)} ${digest} ${more}`,
				extra
			);
		},
		order: () => JSON.parse(fs.readFileSync(mac.at('order.json'), 'utf8'))
	};
}

runScenarios('network policy', [
	[
		'curl gets every limit, for a file taken again from its start or from where it stopped',
		(host) => {
			const mac = prepare(host);
			assert.equal(mac.download('"" resilient').status, 0);
			assert.deepEqual(host.calls('curl')[0], [
				'-LsSf',
				...LIMITS,
				'--max-time',
				'600',
				...RETRIES,
				'--retry-all-errors',
				'-o',
				mac.output,
				ADDRESS
			]);
			assert.equal(fs.readFileSync(mac.output, 'utf8'), CONTENT);
			host.forget();
			for (const more of ['', '"" resumable']) assert.equal(mac.download(more).status, 0);
			for (const call of host.calls('curl'))
				assert.deepEqual(call, [
					'-LsSf',
					...LIMITS,
					'--speed-limit',
					'1024',
					'--speed-time',
					'60',
					...RETRIES,
					'--retry-all-errors',
					'--continue-at',
					'-',
					'-o',
					mac.output,
					ADDRESS
				]);
			host.forget();
			assert.equal(mac.download('"" sideways').status, 64, 'another way of taking it is an error');
			assert.deepEqual(host.calls('curl'), []);
		}
	],
	[
		'(bootstrap-curl-digest) what curl brings is kept only when it is the pinned file',
		(host) => {
			const mac = prepare(host);
			for (const more of ['"" resilient', '"" resumable']) {
				const run = mac.download(more, RELAY, '0'.repeat(64));
				assert.equal(run.status, 1);
				assert.equal(
					run.stderr,
					`ERROR The file ${ADDRESS} served does not match its pinned SHA-256. It was removed.\n`
				);
				assert.equal(fs.existsSync(mac.output), false);
				host.write('curl-status', '28');
				assert.equal(mac.download(more).status, 28, 'the status of curl is kept');
				host.write('curl-status', '0');
			}
			assert.equal(mac.download('"" resilient').status, 0);
			host.write('shasum-fails', '');
			const blind = mac.download('"" resilient');
			assert.equal(blind.status, 1, 'a digest nothing can compute is no match');
			assert.equal(fs.existsSync(mac.output), false);
		}
	],
	[
		'the launcher gets its order on its input, whole and once',
		(host) => {
			const mac = prepare(host);
			const run = mac.download('18 resilient', mac.native);
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(host.calls('launcher'), [['--managed-bootstrap-download', '600000']]);
			assert.deepEqual(host.calls('curl'), []);
			assert.deepEqual(mac.order(), {
				version: 1,
				url: ADDRESS,
				sha256: DIGEST,
				output: mac.output,
				timeout_ms: 600000,
				size: 18
			});
			assert.equal(mac.download('"" resilient', mac.native).status, 0);
			assert.equal('size' in mac.order(), false);
			host.forget();
			for (const size of ['0', '12x', 'x'])
				assert.equal(mac.download(`${size} resilient`, mac.native).status, 64, size);
			assert.deepEqual(host.calls('launcher'), []);
			host.write('launcher-status', '7');
			const refused = mac.call(
				`managed_bootstrap_download ${quote(ADDRESS)} ${quote(mac.output)} ${DIGEST} || echo "after $?"`,
				mac.native
			);
			assert.equal(refused.stdout, 'after 7\n', 'the caller goes on with its status');
		}
	],
	[
		'asked to take the place of the caller, the download is the caller',
		(host) => {
			const mac = prepare(host);
			const lines = `echo $$; managed_bootstrap_download ${quote(ADDRESS)} ${quote(mac.output)} ${DIGEST} "" resumable --replace-owner; echo after`;
			const run = mac.call(lines, mac.native);
			assert.equal(run.status, 0);
			assert.equal(run.stdout, fs.readFileSync(mac.at('launcher-pid'), 'utf8'));
		}
	],
	[
		'a launcher that is not the one the application named is never started',
		(host) => {
			const mac = prepare(host);
			const other = host.write('other/launcher', '#!/bin/sh\n', 0o755);
			const link = path.join(host.root, 'linked/Contents/MacOS', path.basename(mac.launcher));
			fs.mkdirSync(path.dirname(link), { recursive: true });
			fs.symlinkSync(mac.launcher, link);
			const closed = host.write(
				path.join('closed/Contents/MacOS', path.basename(mac.launcher)),
				'#!/bin/sh\n'
			);
			/** The variables that name a file, with the identity it really has. */
			const naming = (file, ask = fs.lstatSync) => ({
				ERGOPTI_LAUNCHER_EXECUTABLE: file,
				ERGOPTI_LAUNCHER_DEVICE: String(ask(file).dev),
				ERGOPTI_LAUNCHER_INODE: String(ask(file).ino)
			});
			for (const extra of [
				naming(other),
				naming(link),
				naming(closed),
				naming(host.folder('folder/Contents/MacOS', path.basename(mac.launcher))),
				{ ...mac.native, ERGOPTI_LAUNCHER_INODE: '1' },
				{ ...mac.native, ERGOPTI_LAUNCHER_DEVICE: undefined, ERGOPTI_LAUNCHER_INODE: undefined },
				{ ...mac.native, ERGOPTI_LAUNCHER_EXECUTABLE: `${mac.launcher}.gone` }
			]) {
				const run = mac.download('"" resilient', extra);
				assert.equal(run.status, 78, JSON.stringify(extra));
				assert.equal(
					run.stderr,
					'ERROR The native download input owner is unavailable. No download was started.\n'
				);
			}
			host.write('stat-refuses', '*');
			assert.equal(mac.download('"" resilient', mac.native).status, 78, 'nor an unknown one');
			assert.deepEqual(host.calls('launcher'), []);
			assert.deepEqual(host.calls('curl'), []);
		}
	],
	[
		'with a managed Python the helper downloads, and its absence is said',
		(host) => {
			const mac = prepare(host);
			const python = host.write(
				'managed-python',
				`#!/bin/sh\nline=python; for word in "$@"; do line="$line|$word"; done; printf '%s\\n' "$line" >> ${quote(host.log)}\nexit "$(cat ${quote(mac.at('python-status'))} 2>/dev/null || echo 0)"\n`,
				0o755
			);
			const native = { ...mac.native, ERGOPTI_BOOTSTRAP_PYTHON: python };
			const missing = mac.download('"" resilient', native);
			assert.equal(missing.status, 78);
			assert.equal(
				missing.stderr,
				'ERROR The native download input helper is missing. No download was started.\n'
			);
			const helper = host.write(path.join(mac.folder, 'managed_bootstrap_http.py'), '');
			const common = [helper, '--timeout', '600', '--idle-timeout', '60', 'download'];
			const named = ['--url', ADDRESS, '--output', mac.output, '--sha256', DIGEST];
			assert.equal(mac.download('"" resilient', native).status, 0);
			assert.equal(mac.download('18 resilient', native).status, 0);
			assert.deepEqual(host.calls('python'), [
				[...common, ...named],
				[...common, ...named, '--size', '18']
			]);
			host.write('python-status', '75');
			const lines = (more) =>
				`managed_bootstrap_download ${quote(ADDRESS)} ${quote(mac.output)} ${DIGEST} "" resilient ${more} || echo "after $?"`;
			assert.equal(mac.call(lines(''), native).stdout, 'after 75\n');
			const replaced = mac.call(lines('--replace-owner'), native);
			assert.deepEqual([replaced.status, replaced.stdout], [75, '']);
		}
	],
	[
		'a relay of the environment or of the settings is used in place of the launcher',
		(host) => {
			const mac = prepare(host);
			const chosen = 'http://chosen.example:8080';
			for (const [extra, said] of [
				[RELAY, ''],
				[
					{ ERGOPTI_PROXY_OVERRIDE: chosen },
					'INFO Downloads use the relay the proxy override in the Ergopti settings names.\n'
				],
				[
					{ ERGOPTI_PROXY_OVERRIDE: 'direct' },
					'INFO Downloads go direct: the proxy override in the Ergopti settings says so.\n'
				]
			]) {
				host.forget();
				const run = mac.download('"" resilient', { ...mac.native, ...extra });
				assert.equal(run.status, 0, run.stderr);
				assert.equal(run.stderr, said);
				assert.deepEqual(host.calls('launcher'), []);
				assert.equal(host.calls('curl').length, 1);
			}
			const alone = mac.call('echo "${all_proxy:-none} ${ALL_PROXY:-none} $HTTP_PROXY"', {
				ERGOPTI_PROXY_OVERRIDE: chosen,
				all_proxy: 'http://a.example:1',
				ALL_PROXY: 'http://b.example:1'
			});
			assert.equal(alone.stdout, `none none ${chosen}\n`, 'the choice replaces every relay');
			host.forget();
			const refused = mac.download('"" resilient', { ERGOPTI_PROXY_OVERRIDE: 'ftp://odd' });
			assert.equal(refused.status, 78);
			assert.match(refused.stderr, /The proxy override in the Ergopti settings is not valid\./);
			assert.deepEqual(host.calls('curl'), []);
		}
	],
	[
		'a step is tried six times, further and further apart, and each time is said',
		(host) => {
			const mac = prepare(host);
			const step = (statuses) =>
				mac.call(
					`left=(${statuses.join(' ')})
step() { local status="\${left[0]}"; left=("\${left[@]:1}"); echo "step $1"; return "$status"; }
retry_network step given && echo done || echo "gave up $?"`
				);
			const never = step([9, 9, 9, 9, 9, 28]);
			assert.equal(never.stdout, `${'step given\n'.repeat(6)}gave up 28\n`);
			assert.deepEqual(host.calls('sleep'), [['5'], ['10'], ['20'], ['40'], ['80']]);
			assert.deepEqual(never.stderr.split('\n'), [
				...[5, 10, 20, 40, 80].map(
					(wait, index) =>
						`INFO Network attempt ${index + 1}/6 failed (code 9) -- retrying in ${wait}s.`
				),
				'ERROR Network attempt 6/6 failed (code 28) -- giving up.',
				''
			]);
			host.forget();
			const third = step([1, 1, 0]);
			assert.equal(third.stdout, `${'step given\n'.repeat(3)}done\n`);
			assert.equal(host.calls('sleep').length, 2);
			host.forget();
			const closed = step([1, 78, 0]);
			assert.equal(closed.stdout, `${'step given\n'.repeat(2)}gave up 78\n`);
			assert.match(
				closed.stderr,
				/^ERROR Network attempt 2\/6 refused by the configured network route \(code 78\) -- not retrying\.$/m
			);
			assert.equal(host.calls('sleep').length, 1);
		}
	],
	[
		'after an unusable automatic configuration the outcome of the direct attempt is said once',
		(host) => {
			const mac = prepare(host);
			const after = (step) =>
				mac.call(
					`apply_pac_direct_fallback native_pac_download
retry_network ${step} || true
retry_network ${step} || true`,
					{ HTTPS_PROXY: 'http://former.example:1' }
				).stderr;
			const worked = after('true');
			assert.equal(
				worked,
				`__ERGOPTI_PAC_DIRECT_FALLBACK_V1__:native_pac_download
INFO WARNING: The automatic network configuration could not be used (native_pac_download). Trying a direct connection.
INFO The direct connection worked after the automatic network configuration failed (native_pac_download).
`
			);
			const both = (code) =>
				`ERROR The automatic network configuration was unreachable (native_pac_download) and the direct connection failed (code ${code}).`;
			for (const [step, code] of [
				['false', 1],
				['eval "(exit 78)"', 78]
			]) {
				const lines = after(step).split('\n');
				assert.equal(lines.filter((line) => line === both(code)).length, 1, lines.join('\n'));
			}
			const warned = mac.call(
				`log_warn() { printf 'WARN %s\\n' "$1" >&2; }
apply_pac_direct_fallback native_wpad_discovery
echo "\${HTTPS_PROXY:-none} \${https_proxy:-none}"`,
				{ HTTPS_PROXY: 'http://a.example:1', https_proxy: 'http://b.example:1' }
			);
			assert.equal(warned.stdout, 'none none\n', 'the relay that was named is dropped');
			assert.match(
				warned.stderr,
				/^WARN The automatic network configuration could not be used \(native_wpad_discovery\)\. Trying a direct connection\.$/m
			);
			const quiet = mac.call('retry_network true\necho on');
			assert.deepEqual([quiet.stdout, quiet.stderr], ['on\n', ''], 'nothing to say otherwise');
		}
	],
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
			host.forget();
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
