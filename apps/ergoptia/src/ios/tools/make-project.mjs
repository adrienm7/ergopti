/**
 * ==============================================================================
 * MODULE: iOS Keyboard Project
 * DESCRIPTION:
 * Writes the Xcode project into out/ from project.yml with XcodeGen, so that
 * nobody opens Xcode to change it. The names come from the product manifest and
 * the version from data/release.json; the signing team, which is private, comes
 * from the environment and is empty for the simulator.
 *
 * USAGE: node make-project.mjs [xcodegen]
 * ==============================================================================
 */

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import repoPaths from '#paths';
import { APP_BUILD, APP_GROUP, APP_ID, APP_NAME, APP_VERSION } from './app-names.mjs';
import { ICON, writeIcon } from './make-icon.mjs';

const IOS = repoPaths.abs('ergoptia.ios');
const OUT = path.join(IOS, 'out');

const values = {
	APP_ID,
	APP_GROUP,
	APP_NAME,
	APP_VERSION,
	APP_BUILD,
	APP_ICON: ICON,
	APP_TEAM: process.env.APPLE_TEAM_ID ?? '',
	// From out/, where the project stands.
	APP_ROOT: '..'
};

fs.mkdirSync(OUT, { recursive: true });
await writeIcon(path.join(OUT, 'App.xcassets'));
const project = path.join(OUT, 'project.yml');
fs.writeFileSync(
	project,
	fs.readFileSync(path.join(IOS, 'project.yml'), 'utf8').replace(/\$\{(\w+)\}/g, (_, name) => {
		if (!(name in values)) throw new Error(`project.yml: ${name} has no value`);
		return values[name];
	})
);
fs.writeFileSync(path.join(OUT, 'app-id.txt'), `${APP_ID}\n`);
execFileSync(process.argv[2] ?? 'xcodegen', ['generate', '--spec', project, '--project', OUT], {
	stdio: 'inherit'
});
