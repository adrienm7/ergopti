// apps/site/src/web/routes/ergoptia/ia/+page.server.js

/** Ergoptia IA: only the summaries its sections show (site-data.server.js). */
import { aiData } from '../site-data.server.js';

export function load() {
	return aiData();
}
