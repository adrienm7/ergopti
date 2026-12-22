// tools/test/test-markdown-links.cjs

/**
 * ==============================================================================
 * MODULE: Intra-Repository Markdown Link Guard
 * DESCRIPTION:
 * Fails when a tracked Markdown file links to a repository path that does not
 * exist. The documentation cleanup of 2026-12-21 moved and retired hundreds of
 * documents and found 26 links that had already gone dead after earlier moves
 * (SPEC files naming the pre-reorganization driver tree, a schema linking its
 * design notes as siblings); test-doc-paths only rejects the obsolete driver
 * roots, so nothing caught them.
 *
 * ROOT CAUSE ENCODED:
 * Every relative link and image of a tracked .md file (inline or reference
 * definition) must resolve, from the file's folder, to a tracked file or to a
 * folder holding one. The target is compared with the Git index rather than
 * the disk, so the verdict is case-exact on Windows, macOS and Linux alike and
 * an ignored local file never makes a link pass. Code spans, fenced blocks and
 * HTML comments are not links; URLs with a scheme, site-absolute paths and
 * in-page anchors are out of scope. The matcher runs on a fixed sample first,
 * so a matcher that finds nothing fails instead of passing vacuously.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');

const ROOT = require('../lib/repo-paths.cjs').REPO_ROOT;

// ===============================================
// ======= 1/ Link extraction and resolution =====
// ===============================================

/** Inline links and images: `[text](target "title")`, `![alt](<target>)`. */
const INLINE_LINK = /!?\[(?:[^\]\n]|\][^(\n])*\]\(\s*<?([^)\s>]+)>?(?:\s+"[^"\n]*")?\s*\)/g;

/**
 * Reference definitions at the start of a line: `[id]: target`, the target on
 * that line or the next one. A footnote (`[^id]: text`) holds prose, and a
 * definition followed by a blank line defines nothing.
 */
const REFERENCE_DEFINITION = /^ {0,3}\[[^\]\n^][^\]\n]*\]:[ \t]*(?:\n[ \t]*)?<?([^\s>]+)>?/gm;

/**
 * Removes what Markdown never reads as a link, keeping line breaks so that
 * reported line numbers stay those of the source.
 * @param {string} text Markdown source.
 * @returns {string} The source with fenced blocks, code spans and HTML comments blanked.
 */
function stripNonLinks(text) {
	const blank = (match) => match.replace(/[^\n]/g, ' ');
	return text
		.replace(/^( {0,3})(`{3,}|~{3,})[^\n]*\n[\s\S]*?(?:^ {0,3}\2[^\n]*$|(?![\s\S]))/gm, blank)
		.replace(/<!--[\s\S]*?-->/g, blank)
		.replace(/(`+)(?:(?!\1)[^\n])+?\1/g, blank);
}

/**
 * Lists the dead intra-repository links of Markdown files.
 * @param {string[]} files Repository-relative POSIX paths of the Markdown files to read.
 * @param {(file: string) => string} read Returns a file's text.
 * @param {Set<string>} tracked Repository-relative POSIX paths of every tracked file.
 * @returns {string[]} One `file:line -> target` entry per dead link.
 */
function deadLinks(files, read, tracked) {
	const folders = new Set();
	for (const file of tracked)
		for (let dir = path.posix.dirname(file); dir !== '.'; dir = path.posix.dirname(dir)) {
			if (folders.has(dir)) break;
			folders.add(dir);
		}
	const dead = [];
	for (const file of files) {
		const text = stripNonLinks(read(file));
		for (const pattern of [INLINE_LINK, REFERENCE_DEFINITION]) {
			pattern.lastIndex = 0;
			let match;
			while ((match = pattern.exec(text))) {
				const target = match[1].split('#')[0].split('?')[0];
				if (!target || /^[a-z][a-z0-9+.-]*:/i.test(target) || target.startsWith('/')) continue;
				let decoded;
				try {
					decoded = decodeURIComponent(target);
				} catch {
					decoded = target;
				}
				const resolved = path.posix
					.normalize(path.posix.join(path.posix.dirname(file), decoded))
					.replace(/\/$/, '');
				if (resolved === '.' || tracked.has(resolved) || folders.has(resolved)) continue;
				const line = text.slice(0, match.index).split('\n').length;
				dead.push(`${file}:${line} -> ${match[1]}`);
			}
		}
	}
	return dead;
}

// ===============================================
// ======= 2/ Negative control of the matcher ====
// ===============================================

const SAMPLE = [
	'# Sample',
	'',
	'[kept](b.md), [folder](sub/), [anchor](#here), [web](https://example.org/x.md)',
	'![picture](sub/c.png "title") and [lost](missing.md#part)',
	'`[code span](gone-in-span.md)`',
	'```md',
	'[fenced](gone-in-fence.md)',
	'```',
	'<!-- [comment](gone-in-comment.md) -->',
	'[ref]: ../outside.md',
	'[^note]: Prose of a footnote.',
	'[7]:',
	'',
	'A paragraph after a bracketed label.'
].join('\n');
const sampleDead = deadLinks(
	['guide/a.md'],
	() => SAMPLE,
	new Set(['guide/a.md', 'guide/b.md', 'guide/sub/c.png'])
);
const expected = ['guide/a.md:4 -> missing.md#part', 'guide/a.md:10 -> ../outside.md'];
if (JSON.stringify(sampleDead) !== JSON.stringify(expected)) {
	console.error(
		`[ERROR] The link matcher is broken: on its sample it found ${JSON.stringify(sampleDead)}, expected ${JSON.stringify(expected)}.`
	);
	process.exit(1);
}

// ===============================================
// ======= 3/ Repository scan ====================
// ===============================================

const tracked = new Set(
	execFileSync('git', ['-C', ROOT, 'ls-files', '-z'], { encoding: 'utf8', maxBuffer: 1 << 28 })
		.split('\0')
		.filter(Boolean)
);
// A tracked file deleted in the working tree is no longer a valid target.
for (const file of tracked) if (!fs.existsSync(path.join(ROOT, file))) tracked.delete(file);
const markdown = [...tracked].filter((file) => file.endsWith('.md'));
const dead = deadLinks(markdown, (file) => fs.readFileSync(path.join(ROOT, file), 'utf8'), tracked);

if (dead.length > 0) {
	console.error(
		`\x1b[31m[ERROR] ${dead.length} Markdown link(s) name a path the repository does not hold:\x1b[0m`
	);
	for (const entry of dead) console.error(`  - ${entry}`);
	console.error(
		'Point each link at the file it means (git log --follow finds a moved one), or drop the link.'
	);
	process.exit(1);
}
console.log(
	`\x1b[32m[OK] Every intra-repository link of ${markdown.length} Markdown files resolves.\x1b[0m`
);
