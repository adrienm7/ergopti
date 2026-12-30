<!-- apps/site/src/web/lib/components/site/SubjectLinks.svelte -->

<!-- The parts of a long list, to jump to: its subjects, then what follows them. -->

<script>
	import { pageTranslator } from '#lib/i18n/page.js';

	/** @type {{subjects: {id: string}[], label: string, more?: {id: string, name: string}[]}}
	 *   `label` names the links; `more` are the sections of the page after the subjects. */
	let { subjects, label, more = [] } = $props();
	const { t } = pageTranslator();
</script>

<nav class="wrap" aria-label={label}>
	<ul>
		{#each subjects as { id } (id)}
			<li><a href="#category-{id}">{t(`learn.category.${id}`)}</a></li>
		{/each}
		{#each more as { id, name } (id)}
			<li><a href="#{id}">{name}</a></li>
		{/each}
	</ul>
</nav>

<style>
	@layer page {
		ul {
			display: flex;
			flex-wrap: wrap;
			gap: 0 1.5rem;
		}

		a {
			align-items: center;
			display: flex;
			min-block-size: var(--target);
			/* At the largest text a subject's name is wider than a narrow phone. */
			overflow-wrap: anywhere;
		}
	}
</style>
