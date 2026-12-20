// apps/site/src/web/routes/utilisation/+page.js

// Written as utilisation/index.html so that both /utilisation and /utilisation/ (the form the
// former header link used) reach the redirect on a static host.
export const trailingSlash = 'always';

// The page only forwards: with no client app, nothing boots while the inline script's
// location.replace is pending (SvelteKit's first history.replaceState cancelled it on WebKit,
// and the module loads it left behind failed as internal errors).
export const csr = false;
