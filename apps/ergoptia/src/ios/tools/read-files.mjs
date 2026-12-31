// apps/ergoptia/src/ios/tools/read-files.mjs

/**
 * ==============================================================================
 * MODULE: iOS Reading Of The Files Of A Release
 * DESCRIPTION:
 * Writes what PublishedFilesTests needs to read the files of PHONE_FILES_FOLDER as
 * the application of PHONE_FILES_RELEASE will: where their list is, the key that
 * signs it, and the letters of the words. « ios.cjs read » runs the test after it.
 *
 * FEATURES & RATIONALE:
 * 1. Nothing else of the application is made: a prerelease waits for this answer.
 * 2. Its folder is its own, so the application a build prepared stays as it is.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import repoPaths from '#paths';
import { policyOf } from './language-files.mjs';

if (!process.env.PHONE_FILES_FOLDER)
	throw new Error('PHONE_FILES_FOLDER is not set, so there is nothing to read');

const READ = path.join(repoPaths.abs('ergoptia.ios'), 'out', 'read');
fs.rmSync(READ, { recursive: true, force: true });
fs.mkdirSync(path.join(READ, 'words'), { recursive: true });
fs.writeFileSync(path.join(READ, 'language_files.json'), JSON.stringify(policyOf()));
fs.copyFileSync(
	path.join(repoPaths.abs('dictionary.package'), 'catalog', 'common', 'charset.txt'),
	path.join(READ, 'words', 'charset.txt')
);
