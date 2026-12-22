<!-- apps/site/src/web/routes/accessibilite/+layout.svelte -->

<script>
	import LegacyShell from '#lib/components/LegacyShell.svelte';

	let { children } = $props();
</script>

<LegacyShell>{@render children()}</LegacyShell>
