// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/phone/+page.server.js

import { phone as SHOWN } from '../../../../../content/data/catalog/shown_features.json';
import { translator } from '#lib/i18n/index.js';
import { REPOSITORY, ROUTES } from '#lib/navigation.js';
import { androidDownload, libraryHundreds } from '#lib/server/android.server.js';
import { repoPaths } from '#lib/server/driver-files.server.js';
import { shownFeatures } from '#lib/server/features.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { phonePictures } from '#lib/server/phone-pictures.server.js';

/** The pictures of the page, by the names Pictures.java gives them. */
const SCENES = [
	...['star', 'azerty', 'bepo', 'altgr', 'hands'],
	...['side', 'floating', 'accents', 'glued', 'themes', 'list', 'computer', 'thumbs'],
	...['sum', 'physical', 'drawn', 'start']
];

/** The keyboard for phones: its pictures, its features, its file and the size of the library, read at build time. */
export function load({ params }) {
	const { t } = translator(params.lang);
	const count = libraryHundreds();
	return {
		head: pageHead({
			language: params.lang,
			path: ROUTES.phone,
			title: t('phone.title'),
			description: t('phone.description', { count })
		}),
		count,
		code: `${REPOSITORY}/tree/dev/${repoPaths.rel('ergoptia.android')}`,
		pictures: phonePictures(SCENES),
		features: Object.fromEntries(
			Object.entries(SHOWN).map(([section, ids]) => [
				section,
				shownFeatures(ids, 'android', params.lang)
			])
		),
		...androidDownload(params.lang)
	};
}
