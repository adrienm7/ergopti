// tools/maintainer/windows-live-checks-use.cjs

/**
 * ==============================================================================
 * MODULE: Windows Live Checks, everyday use
 * DESCRIPTION:
 * What a person meets on the first day, on a real driver with real keys: French
 * typography while typing, keys that are themselves when held, and the logs sent
 * with a report.
 *
 * FEATURES & RATIONALE:
 * 1. The typography is judged by the shared vectors, which the three engines replay
 *    from memory: here the same text goes through the hook, the injection and an
 *    edit control.
 * 2. The archive is opened: its row can succeed and still leave a typed text in it.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const { sleep } = require('./windows-live-checks-session.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { shippedRule, waitForLog } = require('./windows-live-checks-steps.cjs');
const { typing } = require('./windows-live-checks-typing.cjs');

const VECTORS = repoPaths.abs(
	'ergoptia.shared',
	'tests',
	'corpus',
	'hotstrings',
	'typography_vectors.json'
);
// The vectors a person would notice first; the engines replay the others.
const TYPED = [
	'the maintainer’s example',
	'quotes inside quotes',
	'signs glued to the word',
	'a quotation that ends with a sign',
	'smileys'
];
// Left out of the archive by _shared/core/logger/data/log_export.toml.
const WITHHELD = /(?:Auto-expand|Terminator-expand): '/;

/** The names of the archives in a folder. */
const archivesOf = (folder) =>
	fs.existsSync(folder) ? fs.readdirSync(folder).filter((name) => name.endsWith('.zip')) : [];

/**
 * Extracts an archive and returns its files, the text of each by its name.
 * @param {string} archive Path of the archive.
 * @param {string} folder A new folder to extract into.
 * @returns {Map<string, string>}
 */
function filesOf(archive, folder) {
	fs.mkdirSync(folder);
	const out = spawnSync('tar.exe', ['-xf', archive, '-C', folder], { encoding: 'utf8' });
	if (out.status !== 0) throw new Error(`tar: ${out.stderr}`);
	return new Map(
		fs
			.readdirSync(folder, { recursive: true, withFileTypes: true })
			.filter((entry) => entry.isFile())
			.map((entry) => [
				path.relative(folder, path.join(entry.parentPath, entry.name)).replaceAll('\\', '/'),
				fs.readFileSync(path.join(entry.parentPath, entry.name), 'utf8')
			])
	);
}

const ASA = shippedRule('autocorrection.toml', 'asa');
const SPACE = ['key', '{Blind}{SC039}'];

/** @type {{id: string, title: string, run: (context: object) => Promise<object>}[]} */
const CHECKS = [
	{
		id: 'typography-while-typing',
		title: 'French typography while typing: the shared vectors through real keys, and its undo',
		run: typing(
			'typography',
			'[category_enabled]\nhotstrings = true\n[hotstrings.typography]\nactive = true\nlanguage = "fr"\n',
			async (tray) => {
				const { vectors } = JSON.parse(fs.readFileSync(VECTORS, 'utf8'));
				for (const name of TYPED) {
					const vector = vectors.find((one) => one.name === name);
					if (!vector) throw new Error(`the vectors no longer hold « ${name} »`);
					await tray.types(name, [['text', vector.typed]], vector.screen);
				}
				await tray.types(
					'an apostrophe taken back',
					[
						['text', "l'"],
						['key', '{Blind}{SC00E}'],
						['text', 'eau']
					],
					"l'eau"
				);
			}
		)
	},
	{
		id: 'held-keys-stay-themselves',
		title: 'Right Ctrl and Left Alt with a tap action: held they are themselves, tapped they act',
		async run(context) {
			const keys = [
				'[tap_hold.keys.right_ctrl]',
				'tap_action = "delete"',
				'hold_modifier = "ctrl"',
				'[tap_hold.keys.left_alt]',
				'tap_action = "backspace"',
				'hold_modifier = "alt"',
				''
			].join('\n');
			const seeded = {
				...context,
				newSession(name) {
					const session = context.newSession(name);
					session.seed('autohotkey/tap_hold.toml', keys);
					return session;
				}
			};
			return typing('held', '[category_enabled]\ntap_holds = true\n', async (tray) => {
				const hold = (code, key) => [
					['key', `{Blind}{${code} down}`],
					['wait', '450'],
					['key', `{Blind}${key}`],
					['key', `{Blind}{${code} up}`],
					['wait', '300']
				];
				// SC11D is the right Ctrl, SC14B the left arrow, SC038 the left Alt.
				await tray.types(
					'Right Ctrl held over the left arrow',
					[['text', 'one two'], ...hold('SC11D', '{SC14B}'), ['text', '|']],
					'one |two'
				);
				await tray.types(
					'Right Ctrl tapped before a letter',
					[
						['text', 'ab'],
						['key', '{Blind}{SC14B}'],
						['key', '{Blind}{SC11D}'],
						['wait', '500'],
						['text', '|']
					],
					'a|'
				);
				await tray.types(
					'Left Alt tapped, then a letter',
					[
						['text', 'ab'],
						['key', '{Blind}{SC038}'],
						['wait', '500'],
						['text', 'c']
					],
					'ac'
				);
			})(seeded);
		}
	},
	{
		id: 'logs-export',
		title: 'Debug > Export the logs: one archive in Downloads, with no typed text',
		run: typing(
			'export',
			[
				"log_level = 'DEBUG'",
				'[category_enabled]',
				'hotstrings = true',
				'autocorrection = true',
				`[hotstrings.autocorrection.${ASA.section}]`,
				'enabled = true',
				'time_activation_seconds = 0',
				''
			].join('\n'),
			async (tray) => {
				const { session, problems, seen } = tray;
				await tray.types('an expansion', [['text', 'asa'], SPACE], 'ASA ');
				const downloads = path.join(os.homedir(), 'Downloads');
				const before = new Set(archivesOf(downloads));
				const logged = new Set(session.logLines(''));
				await session.run('click', ['re:Debug$', 're:Export the logs']);
				await waitForLog(session, 'Exporting the logs as one archive', logged, 15000);
				let fresh = [];
				for (let tries = 0; tries < 60 && fresh.length === 0; tries += 1) {
					await sleep(500);
					fresh = archivesOf(downloads).filter((name) => !before.has(name));
				}
				if (fresh.length !== 1) {
					problems.push(`${fresh.length} archives in the Downloads folder`);
					return;
				}
				const archive = path.join(downloads, fresh[0]);
				try {
					const files = filesOf(archive, path.join(session.root, 'archive'));
					seen.push(`${fresh[0]} holds ${[...files.keys()].join(', ')}`);
					if (![...files.keys()].some((name) => /_\d{4}-\d{2}-\d{2}\.log$/.test(name)))
						problems.push('the archive holds no day log');
					for (const [name, text] of files) {
						if (!/(?:\.log|\.json)$/.test(name)) problems.push(`the archive holds ${name}`);
						if (WITHHELD.test(text)) problems.push(`${name} holds a typed text`);
					}
				} finally {
					fs.rmSync(archive, { force: true });
				}
			}
		)
	}
];

module.exports = { CHECKS };
