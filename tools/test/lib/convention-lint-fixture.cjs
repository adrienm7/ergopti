// tools/test/lib/convention-lint-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Convention Lint Fixture
 * DESCRIPTION:
 * A planted checkout that follows every convention, the banners it is written
 * with, and a run of the lint that keeps what it prints. Each test passes the
 * lint in: a fixture that loaded it would hide it from the read recorder.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./isolated-git-env.cjs').isolateProcessGitEnv();

const { rel } = require('../../lib/repo-paths.cjs');

const SHARED = rel('ergoptia.shared');
const SMALL = { ahk: ['win'], lua: ['lua'], toml: ['{ergoptia.shared}'] };
const AHK = 'win/a.ahk';
const LUA = 'lua/b.lua';
const rule = (marker, title, equals) => `${marker} ${'='.repeat(equals * 2 + 2 + title.length)}`;
/** A banner as the conventions want it, after its blank lines. */
const banner = (marker, title, equals) => {
	const line = `${marker} ${'='.repeat(equals)} ${title} ${'='.repeat(equals)}`;
	const rules = Array(equals === 7 ? 2 : 1).fill(rule(marker, title, equals));
	return [...Array(equals === 7 ? 5 : 3).fill(''), ...rules, line, ...rules].join('\n');
};

/** Runs the lint on the planted checkout; returns its status, output and warnings. */
const runner =
	(main) =>
	(root, ...argv) => {
		const given = typeof argv[0] === 'object' ? argv.shift() : {};
		const printed = [];
		const warned = [];
		const { log, warn } = console;
		console.log = (line) => printed.push(line);
		console.warn = (line) => warned.push(line.replace(/^ {2}WARN {2}/, ''));
		try {
			return { status: main(argv, { root, trees: SMALL, mounts: [], ...given }), printed, warned };
		} finally {
			Object.assign(console, { log, warn });
		}
	};

/** A checkout that follows every convention. */
function plant({ write, git }) {
	write(AHK, `; win/a.ahk\n${banner(';', 'One', 7)}\n${banner(';', 'Two', 5)}\nx := 1\n`);
	write(LUA, `--- lua/b.lua\n${banner('--', 'One', 7)}\n${banner('---', 'Two', 5)}\n`);
	write(`${SHARED}/data.toml`, '# Comment = 1\n[Section]\nsnake_case = 1\n');
	write(`${SHARED}/ui/changelog/script.js`, "btnGh.style.display = 'none';\n");
	write(`${SHARED}/ui/changelog/style.css`, '.btn-github {\n\tdisplay: none;\n}\n');
	write(rel('tools.lint') + '/baselines/hex-literal-baseline.json', '{}\n');
	git('add', '-A');
	git('commit', '-q', '-m', 'planted');
}

const OK = 'lint-conventions: OK — no violations found.';

module.exports = { AHK, LUA, OK, SHARED, SMALL, banner, plant, rule, runner };
