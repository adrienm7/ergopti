// apps/site/src/web/lib/server/documents.server.js

/**
 * ==============================================================================
 * MODULE: Documents to Read
 * DESCRIPTION:
 * The PDF files of the Learn section: guides by others and our working notes.
 * Their weight is read from the file, so a reader on a phone knows it first.
 * ==============================================================================
 */

import { statSync } from 'node:fs';
import documents from '../../content/learn/documents.json' with { type: 'json' };
import { repoPaths } from './driver-files.server.js';

const FOLDER = 'documents';
const BYTES_PER_MEGABYTE = 1e6;

/**
 * The documents, in the order the page shows them.
 * @returns {{id: string, path: string, language: string, megabytes: number}[]} `path`: the
 *   file's address on the site; a file that is gone stops the build.
 */
export const learnDocuments = () =>
	documents.map(({ id, file, language }) => ({
		id,
		path: `${FOLDER}/${file.split('/').map(encodeURIComponent).join('/')}`,
		language,
		megabytes: statSync(repoPaths.abs('site_documents', file)).size / BYTES_PER_MEGABYTE
	}));
