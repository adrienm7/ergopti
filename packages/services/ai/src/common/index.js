// packages/services/ai/src/common/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/ai (catalogue, the installed entry)
 * DESCRIPTION:
 * What an app needs to let its user choose a language model: the remote
 * providers with their address and dialect, the local servers with theirs, and
 * the open models with the memory each needs. The request engines are the
 * drivers' own and stay in the app.
 *
 * FEATURES & RATIONALE:
 * 1. The catalogue is the one the drivers read (catalog/common/), cut to what
 *    describes a choice: how the app finds, installs or tests a server is left out.
 * ==============================================================================
 */

'use strict';

const providers = require('../../catalog/common/api_providers.json');
const servers = require('../../catalog/common/local_servers.json');
const makers = require('../../catalog/common/models.json');

/**
 * @typedef {object} Provider
 * @property {string} id
 * @property {string} label Its name.
 * @property {string|null} baseUrl Where its API answers; « {region} » and the like are the
 *   user's to fill, and null is an address the user types whole.
 * @property {string|null} defaultModel A cheap and fast model of it, when one is advised.
 * @property {string} format The dialect of its API: « openai » for most, « anthropic », « gemini »…
 */

/**
 * @typedef {object} LocalServer
 * @property {string} id
 * @property {string} label Its name.
 * @property {string} baseUrl Where it listens by default; each speaks the OpenAI dialect.
 */

/**
 * @typedef {object} Memory
 * @property {number} downloadGb Its weight on disk.
 * @property {number} ramGb The memory it needs to run.
 */

/**
 * @typedef {object} Model
 * @property {string} name
 * @property {string} maker Who trained it.
 * @property {string} family
 * @property {string} type « chat » or « completion ».
 * @property {{ollama?: Memory, mlx?: Memory}} memory By engine.
 * @property {Record<string, string>} urls Its pages, by site.
 */

/**
 * The remote providers, the most common first.
 * @returns {Provider[]}
 */
function listProviders() {
	return providers.provider_order.map((id) => {
		const { label, base_url, default_model, format } = providers.providers[id];
		return { id, label, baseUrl: base_url || null, defaultModel: default_model || null, format };
	});
}

/**
 * The programs that serve a model on the user's own computer.
 * @returns {LocalServer[]}
 */
function listLocalServers() {
	return servers.server_order.map((id) => {
		const { label, base_url } = servers.servers[id];
		return { id, label, baseUrl: base_url };
	});
}

/**
 * The open models a computer can run, by maker and family.
 * @param {{engine?: 'ollama'|'mlx', maxRamGb?: number}} [filter] engine: only what it runs;
 *   maxRamGb: only what fits in that much memory, on that engine or on any.
 * @returns {Model[]}
 */
function listModels({ engine, maxRamGb = Infinity } = {}) {
	const memoryOf = (needs) => ({ downloadGb: needs.download_gb, ramGb: needs.ram_gb });
	return makers
		.flatMap((maker) => maker.families.map((family) => ({ maker, family })))
		.flatMap(({ maker, family }) =>
			family.models.map(({ name, type, hardware_requirements, urls }) => ({
				name,
				maker: maker.label,
				family: family.label,
				type,
				memory: Object.fromEntries(
					Object.entries(hardware_requirements ?? {}).map(([id, needs]) => [id, memoryOf(needs)])
				),
				urls
			}))
		)
		.filter(({ memory }) =>
			(engine ? [memory[engine]] : Object.values(memory)).some(
				(needs) => needs && needs.ramGb <= maxRamGb
			)
		);
}

module.exports = { listProviders, listLocalServers, listModels };
