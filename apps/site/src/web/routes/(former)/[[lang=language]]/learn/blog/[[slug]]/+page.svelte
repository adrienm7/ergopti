<!-- apps/site/src/web/routes/(former)/[[lang=language]]/learn/blog/[[slug]]/+page.svelte -->

<!-- Former addresses of the blog, whose texts are articles like the others. -->

<script>
	import { page } from '$app/state';
	import LegacyRedirect from '#lib/components/LegacyRedirect.svelte';
	import { blogAddress } from '#lib/js/siteNavigation.js';
</script>

<LegacyRedirect from={blogAddress(page.params)} />
