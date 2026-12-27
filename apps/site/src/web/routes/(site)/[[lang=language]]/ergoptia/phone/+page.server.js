// apps/site/src/web/routes/(site)/[[lang=language]]/ergoptia/phone/+page.server.js

import { translator } from '#lib/i18n/index.js';
import { ROUTES } from '#lib/navigation.js';
import { androidDownload, libraryHundreds } from '#lib/server/android.server.js';
import { pageHead } from '#lib/server/head.server.js';
import { phonePictures } from '#lib/server/phone-pictures.server.js';

/** The pictures of the page, by the names Pictures.java gives them. */
const SCENES = [
	...['star', 'azerty', 'bepo', 'altgr', 'hands'],
	...['side', 'accents', 'glued', 'themes', 'list', 'computer', 'thumbs'],
	...['sum', 'physical', 'drawn', 'start']
];

/** The keyboard for phones: its pictures, its file and the size of the library, read at build time. */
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
		pictures: phonePictures(SCENES),
		...androidDownload(params.lang)
	};
}
