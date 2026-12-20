// apps/site/src/web/routes/ergoptia/configuration/+page.server.js

/** Ergoptia Configuration: only the summaries its sections show (site-data.server.js). */
import { configurationData } from '../site-data.server.js';

export function load() {
	return configurationData();
}
