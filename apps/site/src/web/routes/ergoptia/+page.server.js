// apps/site/src/web/routes/ergoptia/+page.server.js

/** Ergoptia overview: only the key figures of its KPI strip (site-data.server.js). */
import { overviewData } from './site-data.server.js';

export function load() {
	return overviewData();
}
