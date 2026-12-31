// tools/test/mutation/tools/lib/structure-drivers.cjs

/**
 * ==============================================================================
 * MODULE: A Planted Driver Tree For The Step Applier
 * DESCRIPTION:
 * Two drivers in today's layer-first shape, with one reference of each kind a
 * step meets, and the three files the plan reads to tell a module name from a
 * setting, a text or a numbered step.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../../../../lib/repo-paths.cjs');
const { TREES_REL } = require('../../../../lib/paths.cjs');
const { STRUCTURE, plantTools } = require('./structure-tree.cjs');

const at = (treePath) => `${TREES_REL}/${treePath}`;

// A page that names a file of a step.
const NOTES = rel('docs', 'notes.md');
const KEYS = at('linux/_generated/config_keys.lua');
// The real list of paths, less what the site publishes: those lines name folders
// the planted steps move, so each new page would change what a step rewrites.
const PATHS = 'manifest/paths.json';
const paths = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, PATHS), 'utf8'));

const FILES = {
	[PATHS]: `${JSON.stringify({ ...paths, public: [] })}\n`,
	[rel('tools.codegen', 'settings', 'codegen-config-keys.cjs')]: `const LUA_OUTPUT = '${KEYS}';\n`,
	[KEYS]: 'return { A = "llm.profile" }\n',
	[at('common/core/i18n/data/locales/en.json')]: '{ "menu.title": "x" }\n',
	[at('common/core/i18n/data/locales/fr.json')]: '{ "menu.title": "x" }\n',
	[rel('docs', 'design', 'structure-plan', 'move-map.tsv')]: 'old\tnew\tstep\n',
	[at('linux/infra/logger.lua')]: 'return {}\n',
	[at('linux/infra/log_sink.lua')]: 'local L = require("infra.logger")\n',
	[at('linux/infra/crypto.lua')]: 'return {}\n',
	[at('linux/main.lua')]: 'require("infra.logger")\nrequire("infra.log_sink")\n',
	[at('windows/infra/logger.ahk')]: [
		'#Include ../vendor/lib.ahk',
		'#Include *i ../build/made.ahk',
		'#Include %A_LineFile%\\..\\log_sink.ahk',
		'#Include <Std>',
		'#Include nowhere.ahk',
		''
	].join('\n'),
	[at('windows/infra/log_sink.ahk')]: 'x := 1\n',
	[at('windows/vendor/lib.ahk')]: 'y := 1\n',
	[at('windows/Main.ahk')]: '#Include infra/logger.ahk\n#Include infra/log_sink.ahk\n',
	[NOTES]: `See ${at('linux/infra/logger.lua')}.\n`,
	'.gitignore': 'build/\n'
};

/** Plants the tree; `more` adds or replaces files, null removes one. */
function plantDrivers(context, more = {}) {
	const files = Object.entries({ ...FILES, ...more }).filter(([, text]) => text !== null);
	const repo = plantTools(context, Object.fromEntries(files));
	const apply = (args, phase = '2') =>
		repo.run('apply-step.cjs', args, { ERGOPTI_STRUCTURE_PHASE: phase });
	/** Calls one exported function of the applier on the planted tree. */
	const call = (name, args, env = {}) => {
		const script = `const [args, env] = JSON.parse(process.argv[1]);
			const { ${name} } = require('./${STRUCTURE}/apply-step.cjs');
			Object.assign(process.env, env);
			const list = args.map((a) => (Array.isArray(a?.map) ? new Map(a.map) : a));
			process.stdout.write(JSON.stringify({ value: ${name}(...list) }));`;
		const input = JSON.stringify([args, env]);
		const run = spawnSync(process.execPath, ['-e', script, input], {
			cwd: repo.root,
			encoding: 'utf8'
		});
		if (run.status !== 0) throw new Error(run.stderr);
		return JSON.parse(run.stdout).value;
	};
	return { ...repo, apply, call };
}

module.exports = { NOTES, at, plantDrivers };
