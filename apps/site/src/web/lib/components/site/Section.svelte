<!-- apps/site/src/web/lib/components/site/Section.svelte -->

<!-- One idea of a page: a label, a short title, one sentence, then what shows it. -->

<script>
	/** @type {{kicker: string, title: string, lead?: string, tone?: string, id?: string, children?: Function}} */
	let { kicker, title, lead, tone = '', id, children } = $props();
</script>

<section class="band {tone}" {id}>
	<div class="wrap">
		<header class="intro">
			<p class="kicker">{kicker}</p>
			<h2>{title}</h2>
			{#if lead}<p class="lead">{lead}</p>{/if}
		</header>
		{@render children?.()}
	</div>
</section>
