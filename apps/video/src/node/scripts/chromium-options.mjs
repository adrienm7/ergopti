// apps/video/src/node/scripts/chromium-options.mjs
//
// How every script opens the browser that draws the film: with the GPU backend
// that renders the same picture on every system, and on the dark theme of the
// site's design tokens (remotion.config.ts sets the same for the studio).

export const CHROMIUM_OPTIONS = Object.freeze({ gl: 'angle', darkMode: true });
