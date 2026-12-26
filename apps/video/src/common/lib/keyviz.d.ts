// apps/video/src/common/lib/keyviz.d.ts
//
// The part of @ergopti/keyviz the film draws with (its JavaScript sources
// carry JSDoc, not declarations); src/node/scripts/keyviz-webpack.mjs resolves the package.

declare module '@ergopti/keyviz' {
	export function getGeometry(id: string): { keys: Array<{ id: string; code?: string }> };
	export function buildViewModel(model: object, geometry: object, options?: object): object;
	export function renderSvg(view: object, options?: { id?: string; look?: string }): string;
}
