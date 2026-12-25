<!-- apps/site/src/web/lib/components/site/LabTool.svelte -->

<!--
One tool of the Lab, on the whole workspace: the page the app shows too, served
as it is. It reads what the visited address asks for, so js/lab.js writes its
address; without a script the tools do not run, and the page says so.
-->

<script>
	import { asset } from '$app/paths';
	import { pageTranslator } from '#lib/i18n/page.js';
	import { publicRoot } from '#lib/publicRoot.js';
	import paths from '#manifest/paths.json' with { type: 'json' };

	/** @type {{tool: string, folder: string}} Its name among the Lab's words, and the folder of its page. */
	let { tool, folder } = $props();
	const { t } = pageTranslator();
	const src = asset(`${publicRoot(paths, 'lab.ui')}/${folder}/index.html`);
</script>

<h1 class="spoken">{t(`lab.pages.${tool}.heading`)}</h1>
<iframe class="lab-tool" title={t(`lab.pages.${tool}.heading`)} data-tool={tool} data-src={src}
></iframe>
<noscript><p class="note">{t('lab.noscript')}</p></noscript>

<style>
	@layer page {
		.lab-tool {
			background: var(--bg);
			border: 0;
			flex: 1;
			inline-size: 100%;
			/* In a very small window the page scrolls rather than leave the tool a slit. */
			min-block-size: 15rem;
		}

		:where(:root:not([data-script])) .lab-tool {
			display: none;
		}

		.note {
			margin: var(--gap-large) auto;
		}
	}
</style>
