// tools/maintainer/update-nixpkgs-pin.cjs

/**
 * ==============================================================================
 * MODULE: Nixpkgs Pin Updater
 * DESCRIPTION:
 * Moves nixpkgs-pin.json, the nixpkgs the native Nix gate builds against, to the
 * release the nixos-unstable channel points at now. The gate reads the pin and
 * never the channel, so a red names this repository's change. Needs the nix
 * command and takes no argument.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');

const CHANNEL = 'https://channels.nixos.org/nixos-unstable';
const PIN = path.join(__dirname, '..', 'build', 'nix', 'nixpkgs-pin.json');

async function main() {
	// The channel address answers with a redirect to its current release.
	const release = (await fetch(CHANNEL, { redirect: 'manual' })).headers.get('location');
	if (!release) throw new Error(`${CHANNEL} names no release`);
	const url = `${release}/nixexprs.tar.xz`;
	const metadata = execFileSync(
		'nix',
		[
			...['--extra-experimental-features', 'nix-command flakes'],
			...['flake', 'metadata', url, '--json', '--no-write-lock-file']
		],
		{ encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] }
	);
	const { narHash } = JSON.parse(metadata).locked;
	// A missing hash would be dropped from the JSON, leaving a pin without one.
	if (!narHash) throw new Error(`nix gave no narHash for ${url}; the pin is unchanged`);
	fs.writeFileSync(PIN, `${JSON.stringify({ url, narHash }, null, '\t')}\n`);
	console.log(`nixpkgs pin: ${url}`);
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
