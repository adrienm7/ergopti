// apps/site/src/web/routes/(site)/[[lang=language]]/lab/essayer/+page.server.js

import { labPage } from '#lib/server/lab.server.js';

/** The head of this tool's page. */
export const load = labPage('labTry');
