// tools/test/lib/linux-former-names-upgrade.cjs

/**
 * ==============================================================================
 * MODULE: Linux Former Names Upgrade Case
 * DESCRIPTION:
 * One case of the install.sh sandbox (test-linux-install-sandbox.cjs): an
 * installation of 1.2.x, whose command, unit and login entry were named
 * ergopti-hotstrings, takes the application's name on a reinstall. Its start at
 * login is neither lost nor doubled, and the former command still starts it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../../lib/host/git-bash.cjs');
const { HANG_BOUND_MS } = require('./hang-bound.cjs');
const { bashPath } = require('./linux-install-sandbox-tools.cjs');
const COMMAND = require('../../lib/product/products.cjs').name('app', 'slug');

const FORMER = 'ergopti-hotstrings';

/** The public files of one sandboxed installation, under both names. */
function publicFiles(run) {
	const bin = path.join(run.home, '.local/bin');
	const units = path.join(run.configRoot, 'systemd/user');
	const entries = path.join(run.configRoot, 'autostart');
	return {
		command: path.join(bin, COMMAND),
		formerCommand: path.join(bin, FORMER),
		unit: path.join(units, `${COMMAND}.service`),
		formerUnit: path.join(units, `${FORMER}.service`),
		entry: path.join(entries, `${COMMAND}-standalone.desktop`),
		formerEntry: path.join(entries, `${FORMER}.desktop`),
		manifest: path.join(run.home, '.local/lib/ergopti/.ergopti-owned-files')
	};
}

const digest = (file) => createHash('sha256').update(fs.readFileSync(file)).digest('hex');

/** Gives the installed files the names and the receipt 1.2.x gave them. */
function giveFormerNames(at) {
	const rows = fs
		.readFileSync(at.manifest, 'utf8')
		.split('\n')
		.filter((row) => row && !/\t@(?:command|service|login)$/.test(row));
	for (const [from, to, record] of [
		[at.unit, at.formerUnit, '@unit'],
		[at.entry, at.formerEntry, '@autostart']
	]) {
		if (!fs.existsSync(from)) continue;
		const text = fs.readFileSync(from, 'utf8').replaceAll(`/bin/${COMMAND}`, `/bin/${FORMER}`);
		fs.rmSync(from);
		fs.writeFileSync(to, text);
		rows.push(`${digest(to)}\t${record}`);
	}
	fs.rmSync(at.command);
	fs.writeFileSync(at.manifest, `${rows.join('\n')}\n`);
}

/** Checks which files and receipt records the second install left. */
function checkRenamed(at, hadEntry, graphicalTarget) {
	const present = {
		command: true,
		formerCommand: true,
		unit: true,
		// It goes once its successor runs, and stays while a daemon may run in it.
		formerUnit: !graphicalTarget,
		entry: hadEntry,
		formerEntry: false
	};
	for (const [name, expected] of Object.entries(present))
		assert.equal(fs.existsSync(at[name]), expected, `${name} after the upgrade`);
	const rows = fs.readFileSync(at.manifest, 'utf8').trimEnd().split('\n');
	const recorded = Object.fromEntries(rows.map((row) => row.split('\t').reverse()));
	const records = {
		'@wrapper': at.formerCommand,
		'@command': at.command,
		'@service': at.unit,
		'@unit': at.formerUnit,
		'@login': at.entry,
		'@autostart': at.formerEntry
	};
	// Each file that is there is owned by its present bytes, and no other.
	for (const [record, file] of Object.entries(records))
		assert.equal(recorded[record], fs.existsSync(file) ? digest(file) : undefined, record);
}

/**
 * Installs, gives the files their former names, installs again and checks.
 * @param {{runInstaller: Function, installer: string, graphicalTarget: boolean}} options
 *   The sandbox's own runner, the installer, and whether the session starts graphical-session.target.
 */
function upgradesFormerNames({ runInstaller, installer, graphicalTarget }) {
	const run = runInstaller({ desktopProvided: true, userBus: true, graphicalTarget });
	const bash = (script, ...args) =>
		spawnSync(bashExecutable(), [bashPath(script), ...args], {
			env: run.env,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS
		});
	try {
		assert.equal(run.status, 0, run.output);
		const at = publicFiles(run);
		giveFormerNames(at);
		const hadEntry = fs.existsSync(at.formerEntry);
		assert.equal(hadEntry, !graphicalTarget, 'one owner of the start at login');
		const again = bash(installer);
		assert.equal(again.status, 0, again.stdout + again.stderr);
		checkRenamed(at, hadEntry, graphicalTarget);
		const removal = bash(path.join(path.dirname(installer), 'uninstall.sh'), '--check');
		assert.equal(removal.status, 0, removal.stderr);
	} finally {
		run.cleanup();
	}
}

module.exports = { upgradesFormerNames };
