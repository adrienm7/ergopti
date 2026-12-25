// tools/test/lib/parity-census-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Parity Census Fixture
 * DESCRIPTION:
 * A scratch repository with two campaigns pinned to a first commit, a source
 * tree that drifts in the second, and the two censuses that describe them.
 * ==============================================================================
 */

'use strict';

const { TREES_REL } = require('../../lib/paths.cjs');
const { rel } = require('../../lib/repo-paths.cjs');

const CAMPAIGNS = `${rel('docs.audits')}/platform-parity`;
const at = (file) => `${TREES_REL}/${file}`;
/** The application folder, a prefix a report may spell. */
const APP = TREES_REL.slice(0, TREES_REL.lastIndexOf('/'));

/** Lines of code, numbered so each file's content is its own. */
const code = (name, count) =>
	Array.from({ length: count }, (_, i) => `${name} ${i}`).join('\n') + '\n';

/** The sources as the campaigns saw them. */
const PINNED = {
	'windows/modules/llm/a.ahk': code('a', 4),
	'windows/modules/llm/b.ahk': code('b', 4),
	'windows/modules/llm/deep/c.ahk': code('c', 4),
	'macos/ui/tooltip/t.lua': code('t', 3),
	'macos/ui/wpm/w.lua': code('w', 3),
	'linux/modules/moved.lua': `require("linux.modules.old.name")\n${code('m', 20)}`,
	'linux/modules/gone.lua': code('g', 3),
	'linux/modules/changed.lua': code('h', 3),
	'linux/core/init.lua': code('i0', 2),
	'macos/core/init.lua': code('i1', 2),
	'macos/a/init.lua': code('i2', 2),
	'macos/b/init.lua': code('i3', 2),
	'windows/c/init.lua': code('i4', 2),
	'linux/x/one.lua': code('o', 2),
	'macos/x/one.lua': code('p', 2),
	'linux/x/four.lua': code('q', 2),
	'macos/x/four.lua': code('r', 2),
	'linux/y/four.lua': code('s', 2),
	'macos/y/four.lua': code('u', 2),
	// One character and no newline is still one line.
	'_shared/ui/prompt_editor/index.html': 'e',
	'macos/ui/wpm_widget.lua': code('v', 2),
	// A blank last line is a line too.
	'macos/ui/wpm_surface.lua': `${code('f', 2)}\n`,
	'linux/dot.ted/d.lua': code('d', 2),
	'linux/never/seen.lua': 'no final newline',
	'linux/never/empty.lua': '',
	'linux/modules/tests/test_x.lua': code('x', 2)
};

const REPORT_ONE = (sha) => `# One

Audited source: \`${sha.slice(0, 12)}\`

Read \`windows/modules/llm/\`, ./moved.lua, ${APP}/linux/modules/changed.{lua,sh} and
linux/modules/gone.lua. init.lua is everywhere, four.lua in four places.
Not taken: \`modules/never/\`, only \`linux\`, and \`linux/neve./\` is no folder of it.
But \`linux/dot.ted/\` is.
`;

const censusOf = (repo, sha, groups) => ({
	audited_sha: sha,
	areas: Object.entries(groups).map(([key, files]) => {
		const [os, ...area] = key.split('/');
		return {
			os,
			area: area.join('/'),
			members: files.map((file) => ({
				path: at(file),
				git_blob: repo.git('rev-parse', `${sha}:${at(file)}`),
				kind: file.endsWith('.html') ? 'asset' : 'code'
			}))
		};
	})
});

/**
 * Builds the repository; returns the two commits and writes both censuses.
 * @param {object} repo A scratch repository.
 */
function plantCensus(repo) {
	for (const [file, text] of Object.entries(PINNED)) repo.write(at(file), text);
	const pin = repo.commit('sources');
	repo.write(`${CAMPAIGNS}/2026-11-05-one/report.md`, REPORT_ONE(pin));
	// Its report names one file, in a folder below the campaign, and no pin.
	repo.write(`${CAMPAIGNS}/2026-11-06-two/notes/more.md`, 'Also `windows/*/llm/deep`.\n');
	repo.write(`${CAMPAIGNS}/2026-11-06-two/report.md`, 'Seen x/one.lua and y/four.{lua}.\n');
	repo.write(`${CAMPAIGNS}/2026-11-06-two/skipped.txt`, 'linux/never/seen.lua\n');
	repo.write(`${CAMPAIGNS}/2026-11-13-tooltips-wpm/report.md`, `Revision inspected: \`${pin}\`\n`);
	repo.write(`${CAMPAIGNS}/2026-11-12-editors/report.md`, `Reviewed them all at \`${pin}\`\n`);
	repo.write(`${CAMPAIGNS}/not-a-campaign/report.md`, 'linux/never/seen.lua\n');
	repo.write(`${CAMPAIGNS}/2026-11-30-own/report.md`, 'linux/never/seen.lua\n');
	const added = repo.commit('reports');
	const between = (repo.write('note.txt', 'x\n'), repo.commit('nothing campaigned here'));
	// Renamed with only its require rewritten, deleted, edited, and new.
	repo.git('mv', at('linux/modules/moved.lua'), at('linux/modules/renamed.lua'));
	repo.write(
		at('linux/modules/renamed.lua'),
		`require("linux.features.new.name")\n${code('m', 20)}`
	);
	repo.remove(at('linux/modules/gone.lua'));
	repo.write(at('linux/modules/changed.lua'), `${code('h', 2)}local edited = 1\nmore\n`);
	repo.write(at('windows/modules/llm/new.ahk'), code('n', 5));
	// A pure rename, and one line of behaviour.
	repo.git('mv', at('macos/ui/tooltip/t.lua'), at('macos/ui/tooltip/u.lua'));
	repo.write(at('macos/ui/wpm/w.lua'), `${code('w', 3)}extra\n`);
	repo.write(at('linux/modules/tests/test_x.lua'), 'rewritten\n');
	const head = repo.commit('drift');
	const census = censusOf(repo, head, {
		'windows/modules/llm': [
			'windows/modules/llm/a.ahk',
			'windows/modules/llm/b.ahk',
			'windows/modules/llm/new.ahk',
			'windows/modules/llm/deep/c.ahk'
		],
		'macos/ui': [
			'macos/ui/tooltip/u.lua',
			'macos/ui/wpm/w.lua',
			'macos/ui/wpm_widget.lua',
			'macos/ui/wpm_surface.lua'
		],
		'linux/dot.ted': ['linux/dot.ted/d.lua'],
		'linux/modules': ['linux/modules/renamed.lua', 'linux/modules/changed.lua'],
		'linux/never': ['linux/never/seen.lua', 'linux/never/empty.lua'],
		'_shared/ui': ['_shared/ui/prompt_editor/index.html'],
		'macos/x': ['macos/x/one.lua', 'linux/x/one.lua', 'linux/y/four.lua', 'macos/y/four.lua'],
		'linux/x': ['linux/x/four.lua', 'linux/core/init.lua']
	});
	// Taken at a commit of its own, which no campaign pins.
	const previous = censusOf(repo, between, {
		'linux/old': ['linux/modules/moved.lua', 'linux/modules/changed.lua', 'linux/modules/gone.lua'],
		'linux/mixed': ['linux/never/seen.lua', 'linux/x/four.lua', 'linux/core/init.lua'],
		'linux/tied': ['linux/never/empty.lua', 'linux/modules/changed.lua']
	});
	repo.write(`${CAMPAIGNS}/2026-11-30-own/census.json`, JSON.stringify(census));
	repo.write('previous.json', JSON.stringify(previous));
	return { pin, added, between, head, census: `${CAMPAIGNS}/2026-11-30-own/census.json` };
}

module.exports = { plantCensus, CAMPAIGNS, at };
