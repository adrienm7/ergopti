// apps/site/src/web/routes/ergoptia/installation/+page.server.js

/** Ergoptia Installation: only the summaries its sections show (site-data.server.js). */
import { installationData } from '../site-data.server.js';

export function load() {
	return installationData();
}
