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
import productNames from '#products';

const IOS = repoPaths.abs('ergoptia.ios');
const OUT = path.join(IOS, 'out');

const json = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));
const release = json(path.join(IOS, 'data', 'release.json'));
const { manifest: products } = productNames;
const id = `${products.reverse_dns.current}.clavier`;

const values = {
	APP_ID: id,
	APP_GROUP: `group.${id}`,
	APP_NAME: products.products.app.current.display,
	APP_VERSION: release.name,
	APP_BUILD: String(release.code),
	APP_TEAM: process.env.APPLE_TEAM_ID ?? '',
	// From out/, where the project stands.
	APP_ROOT: '..'
};

fs.mkdirSync(OUT, { recursive: true });
const project = path.join(OUT, 'project.yml');
fs.writeFileSync(
	project,
	fs.readFileSync(path.join(IOS, 'project.yml'), 'utf8').replace(/\$\{(\w+)\}/g, (_, name) => {
		if (!(name in values)) throw new Error(`project.yml: ${name} has no value`);
		return values[name];
	})
);
fs.writeFileSync(path.join(OUT, 'app-id.txt'), `${id}\n`);
execFileSync(process.argv[2] ?? 'xcodegen', ['generate', '--spec', project, '--project', OUT], {
	stdio: 'inherit'
});
