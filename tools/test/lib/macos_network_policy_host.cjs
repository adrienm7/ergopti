// tools/test/lib/macos_network_policy_host.cjs

/**
 * ==============================================================================
 * MODULE: The macOS Network Policy On A Private Mac
 * DESCRIPTION:
 * The shipped network-retry.sh, sourced as an installer sources it, with a curl that
 * serves one content and a launcher that can too.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../../lib/host/git-bash.cjs');
const { quote } = require('./macos_script_host.cjs');
const { installerOn, launcherOn } = require('./macos_uv_host.cjs');

const ADDRESS = 'https://files.example/some/file.bin?part=1';
const CONTENT = 'the pinned content';
const DIGEST = crypto.createHash('sha256').update(CONTENT).digest('hex');
const RELAY = { HTTPS_PROXY: 'http://relay.example:3128' };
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
	const { launcher, native } = launcherOn(
		host,
		`echo $$ > ${quote(mac.at('launcher-pid'))}
cat > ${quote(mac.at('order.json'))}
[ ! -e ${quote(mac.at('launcher-status'))} ] || exit "$(cat ${quote(mac.at('launcher-status'))})"`
	);
	const output = path.join(host.root, 'got "it"');
	return {
		...mac,
		folder,
		launcher,
		output,
		native,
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

module.exports = { ADDRESS, CONTENT, DIGEST, prepare, RELAY };
