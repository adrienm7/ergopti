// apps/site/src/web/lib/server/documents.server.js

/**
 * ==============================================================================
 * MODULE: Documents to Read
 * DESCRIPTION:
 * The documents of the Learn section: guides by others, linked where their
 * authors publish them, and our working notes, PDF files of the site. A file's
 * weight is read from it, so a reader on a phone knows it first.
 * ==============================================================================
 */

import { statSync } from 'node:fs';
import documents from '../../content/learn/documents.json' with { type: 'json' };
import { repoPaths } from './driver-files.server.js';

const FOLDER = 'documents';
const BYTES_PER_MEGABYTE = 1e6;

/**
 * The documents, in the order the page shows them.
 * @returns {{id: string, language: string, url: (string|undefined), path: (string|undefined),
 *   megabytes: (number|undefined)}[]} `url`: the page of its author; else `path`, the file's
 *   address on the site, and its weight. A file that is gone stops the build.
 */
export const learnDocuments = () =>
	documents.map(({ id, url, file, language }) =>
		url
			? { id, language, url }
			: {
					id,
					language,
					path: `${FOLDER}/${file.split('/').map(encodeURIComponent).join('/')}`,
					megabytes: statSync(repoPaths.abs('site_documents', file)).size / BYTES_PER_MEGABYTE
				}
	);
