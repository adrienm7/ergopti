// apps/site/src/web/routes/(site)/ergoptia/settings/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { content } from '#lib/server/data.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { configurationData } from '#lib/server/app.server.js';

const { t, number } = translator();
const SYSTEMS = ['windows', 'macos', 'linux'];
const AREAS = ['script', 'hotstrings', 'llm', 'metrics', 'shortcuts', 'layout', 'gestures'];
const OTHER = 'other';

/** How many settings each area of the menu has, per system. */
function areas() {
	const rows = new Map([...AREAS, OTHER].map((id) => [id, { id, windows: 0, macos: 0, linux: 0 }]));
	for (const { path, settings } of content.modules) {
		const area = path.split('.')[0];
		const row = rows.get(AREAS.includes(area) ? area : OTHER);
		for (const setting of settings)
			for (const system of SYSTEMS) if (setting.platforms[system].available) row[system] += 1;
	}
	return [...rows.values()];
}

/** The settings page's figures, counted from the app's own manifest. */
export function load() {
	const { locales } = configurationData();
	const { settings } = content.counts;
	return {
		head: pageHead({
			path: ROUTES.settings,
			title: t('settings.title'),
			description: t('settings.description', {
				count: number(settings),
				languages: locales.length
			})
		}),
		count: settings,
		systems: SYSTEMS,
		areas: areas(),
		languages: locales.map(({ code, name }) => ({ code, name }))
	};
}
