// tools/test/lib/ahk-startup-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Private AutoHotkey Startup Code Fixture
 * DESCRIPTION:
 * Isolates generated includes as well as configuration. A wrapper beside the
 * production entry still shares its generated personal-shortcuts forwarder,
 * causing the next real reload to repair a test path and restart a second time.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');

// The Windows driver's anchor, found by its role so its product name stays out.
const WINDOWS_ID = Object.keys(repoPaths.manifest.anchors).find((id) => id.endsWith('.windows'));
// Its shared tree: the sibling anchor of the same product.
const SHARED_ID = WINDOWS_ID.replace(/\.windows$/, '.shared');

/**
 * Bounds the removal of a fixture tree. The booted driver has exited, but a
 * hosted runner's scanner still opens the freshly written sources for a
 * moment, so an immediate rmdir reports EBUSY; linear backoff waits up to
 * 7.8 s, then the error surfaces.
 */
const STARTUP_SCRATCH_REMOVAL = Object.freeze({
	recursive: true,
	force: true,
	maxRetries: 12,
	retryDelay: 100
});

/**
 * Copies executable source while sharing the bundle dependencies.
 * @param {string} container An empty folder the caller owns.
 * @param {string} sourceWindows The driver to copy.
 * @param {{ownShared?: boolean}} [options] Whether the shared tree is copied too: a
 *   driver that boots more than once keeps its compiled hotstrings in it.
 * @returns {{windows: string, close: () => void}}
 */
function createStartupCodeFixture(container, sourceWindows, { ownShared = false } = {}) {
	const windows = path.join(container, repoPaths.rel(WINDOWS_ID));
	fs.cpSync(sourceWindows, windows, {
		recursive: true,
		filter: (file) => {
			const relative = path.relative(sourceWindows, file);
			return !/^tests([\\/]|$)/.test(relative) && !/^\.ergopti_/.test(relative);
		}
	});
	// The container keeps the repository layout of the manifest, so each tree
	// the driver reads sits where it sits beside the source driver.
	const ids = [SHARED_ID, 'layouts', 'layouts.registry', 'site_img'];
	// A tree inside another linked tree is reached through that link: creating its
	// parent folder first would put a real folder where the outer link goes.
	const outermost = ids.filter(
		(id) => !ids.some((other) => repoPaths.rel(id).startsWith(`${repoPaths.rel(other)}/`))
	);
	const links = outermost.map((id) => [
		path.join(container, repoPaths.rel(id)),
		path.resolve(sourceWindows, path.posix.relative(repoPaths.rel(WINDOWS_ID), repoPaths.rel(id)))
	]);
	// A source run finds the image folder from the checkout root, which the
	// paths manifest marks (RepoPaths.RepoRoot in the entry point).
	const manifest = path.join(container, repoPaths.MANIFEST_REL);
	fs.mkdirSync(path.dirname(manifest), { recursive: true });
	fs.copyFileSync(path.join(repoPaths.REPO_ROOT, repoPaths.MANIFEST_REL), manifest);
	for (const [destination] of links) fs.mkdirSync(path.dirname(destination), { recursive: true });
	const installed = [];
	try {
		for (const [destination, source] of links) {
			if (ownShared && destination === path.join(container, repoPaths.rel(SHARED_ID))) {
				fs.cpSync(source, destination, { recursive: true });
				continue;
			}
			fs.symlinkSync(source, destination, 'junction');
			installed.push(destination);
		}
	} catch (error) {
		for (const destination of installed) fs.unlinkSync(destination);
		throw error;
	}
	return {
		windows,
		close() {
			// Detach junctions before the caller recursively deletes its private tree.
			for (const destination of installed) {
				if (!fs.lstatSync(destination).isSymbolicLink())
					throw new Error('The private dependency junction changed identity.');
				fs.unlinkSync(destination);
			}
		}
	};
}

/** Binds the parse-time include to the same personal file that boot will own. */
function prepareStartupPersonalInclude(windows, config) {
	const personal = path.join(config, 'autohotkey/personal_shortcuts.ahk');
	fs.writeFileSync(
		path.join(windows, '_generated/personal_shortcuts.ahk'),
		`\uFEFF; Private startup fixture forwarding include.\n#Include *i ${personal}\n`
	);
}

/**
 * One personal hotstrings file shaped like a long-lived user file: _meta,
 * section descriptions and several sections of inline-table entries.
 * @param {number} file Index used to keep triggers distinct across files.
 * @returns {string} TOML source of about 35 KB.
 */
function realisticPersonalHotstrings(file) {
	const sections = ['autocorrection', 'code', 'email', 'vocabulary', 'test'];
	let toml = `[_meta]\ndescription = "Personal ${file}"\nsections_order = [${sections.map((s) => `"${s}"`).join(', ')}]\n\n[_meta.sections]\n`;
	for (const section of sections) toml += `${section} = "Section ${section}"\n`;
	for (const section of sections) {
		toml += `\n[[${section}]]\n`;
		for (let entry = 0; entry < 53; entry += 1)
			toml += `"p${file}${section.slice(0, 3)}${entry}" = { output = "Personal output ${file} ${section} ${entry}", is_word = true, auto_expand = false, is_case_sensitive = true, final_result = false }\n`;
	}
	return toml;
}

module.exports = {
	createStartupCodeFixture,
	prepareStartupPersonalInclude,
	realisticPersonalHotstrings,
	STARTUP_SCRATCH_REMOVAL
};
