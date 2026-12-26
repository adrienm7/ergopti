--- tests/support/ai/models_mutation/selector_kit.lua

--- ==============================================================================
--- MODULE: Model Selector Page Suite Kit
--- DESCRIPTION:
--- The assertions and drivers the model selector page suites share.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.selector_fixture")

local eq = helpers.assert_eq

local function same(a, b) helpers.assert_true(a == b, tostring(a) .. " ~= " .. tostring(b)) end

local function availability(f, backend)
	return { f.Page.backend_availability(backend, f.probes) }
end

local function state(f, backend, available, blocked, paused)
	return f.Page.install_state(backend, available, f.probes, blocked, paused)
end

local function click(f, backend)
	return Fixture.act(f, { action = "group_action", backend = backend, id = "install" })
end

local function ollama_missing(f) f.deps_state.ollama.available = false end

local function install(f, backend)
	return f.Page.handle_action(f.ctx, { action = "group_action", backend = backend, id = "install" }, nil,
		f.collected)
end

local function download(f, backend, name)
	return Fixture.act(f, { action = "download_model", backend = backend, name = name })
end

local function ids(list)
	local out = {}
	for _, item in ipairs(list or {}) do out[#out + 1] = item.id end
	return out
end

local function api_rows(payload)
	local out = {}
	for _, row in ipairs(payload.models) do if row.backend == "api" then out[#out + 1] = row end end
	return out
end

local function names(rows)
	local out = {}
	for _, row in ipairs(rows) do out[#out + 1] = row.name end
	return out
end

local function entry(id, model, extra)
	local e = { id = id, name = "Prov/" .. model, provider = "p", model = model }
	for k, v in pairs(extra or {}) do e[k] = v end
	return e
end

local function checking(f)
	f.deps_state.ollama.available, f.deps_state.ollama.pending = false, true
end

local act, count, calls, lines = Fixture.act, Fixture.count, Fixture.calls, Fixture.lines

local function with(body, opts) Fixture.with(opts, body) end

local function select_row(f, backend, name) return act(f, { action = "select_model", backend = backend, name = name }) end

local function group(f, backend, id) return act(f, { action = "group_action", backend = backend, id = id }) end

local function row_action(f, name, id, backend)
	return act(f, { action = "row_action", backend = backend or "api", name = name, id = id })
end

local function all_installed(f)
	f.installed = { ollama = { A = true, B = true }, mlx = { A = true, B = true } }
	f.mtp.packs[Fixture.MTP_REPO] = true
	f.switch_answer = true
end

local function add(f, backend, name) return act(f, { action = "add_model", backend = backend, name = name }) end

local function delete(f, backend, name) return act(f, { action = "delete_model", backend = backend, name = name }) end

local function api_setup(f)
	f.entries[1] = { id = "e0", name = "Q/z", provider = "q", model = "z" }
	f.entries[2] = { id = "e1", name = "P/m", provider = "p", model = "m" }
	f.plans.m = { models = { { model = "m" }, { model = "n" } } }
	f.views = { { id = "up", display_name = "Up", status = "up", models = { "lm" } } }
	f.collected.api_select.e1 = function() f.log("api_select"); return f.entry_answer end
end

local function mtplx_catalogue(f)
	f.catalogue = { { families = { { models = {
		{ name = "A", urls = { mtplx = "https://huggingface.co/org/A", ollama = "https://ollama.com/library/a" } },
		{ name = "B", urls = { mtplx = "https://huggingface.co/org/B" } },
	} } } } }
	f.mtp.packs = { ["org/A"] = true, ["org/B"] = true }
	f.installed = { ollama = { A = true } }
	f.switch_answer = true
end

local function ready(f, index, model_id)
	f.mtp.starts[index].on_ready(true, nil, { model_id = model_id })
end

local function keyed(f, extra)
	local e = { id = "e1", name = "P/m", provider = "p", model = "m" }
	for k, v in pairs(extra or {}) do e[k] = v end
	f.entries[1] = e
end

local UNBOUND = { bind = false }

local function local_rows(f)
	f.backend_build = function(panel) panel.local_server_rows(function() end) end
end

return {
	eq = eq, same = same, availability = availability, state = state, click = click,
	ollama_missing = ollama_missing, install = install, download = download, ids = ids,
	api_rows = api_rows, names = names, entry = entry, checking = checking, act = act, count = count,
	calls = calls, lines = lines, with = with, select_row = select_row, group = group,
	row_action = row_action, all_installed = all_installed, add = add, delete = delete,
	api_setup = api_setup, mtplx_catalogue = mtplx_catalogue, ready = ready, keyed = keyed,
	UNBOUND = UNBOUND, local_rows = local_rows,
}
