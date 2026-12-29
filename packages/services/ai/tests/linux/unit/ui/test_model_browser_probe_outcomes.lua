--- tests/unit/ai/ui/test_model_browser_probe_outcomes.lua

--- ==============================================================================
--- MODULE: Model Selector Bridge Probe Outcomes
--- DESCRIPTION:
--- Drives ai/ui/model_browser/bridge.lua with a page, an engine or a model
--- source that is gone for one read only and back at the next one: nothing may
--- rest on a check that failed, even when a later check would pass.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.model_browser_world")
local with_world = World.with_world

--- A bound page whose first payload was delivered.
local function with_page(body, arrange)
	with_world(function(w)
		w.bind()
		if arrange then arrange(w) end
		assert(w.ready().pushed)
		body(w)
	end)
end

--- Runs body with the payload encoder replaced by a function of the real one.
local function with_encoder(stand_in, body)
	local held = World.Json.encode
	World.Json.encode = function(value) return stand_in(held, value) end
	local ok, failure = pcall(body)
	World.Json.encode = held
	if not ok then error(failure, 0) end
end

--- What one read of the model source answers instead of the installed models.
local FAULTS = {
	["raises"] = function() error("status") end,
	["does not know"] = function(w) return w.models, false, w.identity end,
	["lists nothing readable"] = function(w) return nil, true, w.identity end,
	["is another source"] = function(w) return w.models, true, {} end,
	["finds the page retired"] = function(w, status)
		w.owner_current = false
		w.on_owner_current = function() w.on_owner_current, w.owner_current = nil, true; error("gone") end
		return status()
	end,
}

helpers.describe("model selector bridge: a model source wrong for one read", function()
	for name, fault in pairs(FAULTS) do
		for read = 1, name == "finds the page retired" and 1 or 2 do
			helpers.it("deletes and redraws nothing when read " .. read .. " " .. name, function()
				with_page(function(w)
					local reads, sent = 0, #w.evals
					w.fault = function(status)
						reads = reads + 1
						if reads == read then return fault(w, status) end
						return status()
					end
					helpers.assert_eq(w.send({ action = "delete_model", name = "Alpha" }), { deleted = false })
					helpers.assert_true(reads >= read, "the faulty read happened")
					helpers.assert_eq(#w.deleted, 0)
					helpers.assert_eq(#w.evals, sent)
				end, function(w)
					local status = w.llm.get_cached_models_status
					w.llm.get_cached_models_status = function()
						if w.fault then return w.fault(status) end
						return status()
					end
				end)
			end)
		end
	end
end)

helpers.describe("model selector bridge: an unknown model source", function()
	helpers.it("deletes nothing on a page drawn without it, though it is known since", function()
		with_page(function(w)
			w.known = true
			helpers.assert_eq(w.send({ action = "delete_model", name = "Alpha" }), { deleted = false })
			helpers.assert_eq(#w.deleted, 0)
		end, function(w) w.known = false end)
	end)

	helpers.it("builds the page once", function()
		with_page(function(w)
			helpers.assert_eq(#w.api_calls, 1)
			helpers.assert_eq(#w.evals, 1)
		end, function(w) w.known = false end)
	end)
end)

--- Lets the engine's port disappear for one read of it, then answer as before.
local function flickering(w)
	local port, reads = w.llm.get_cached_models, 0
	w.llm.get_cached_models = nil
	setmetatable(w.llm, { __index = function(_, name)
		if name ~= "get_cached_models" then return nil end
		reads = reads + 1
		if reads == w.gone_at or (w.gone_after and reads > w.gone_after) then return nil end
		return port
	end })
	return function(at) reads, w.gone_at = 0, at end, function() return reads end
end

helpers.describe("model selector bridge: an engine gone for one read", function()
	for _, case in ipairs({ { "delete_model", "Alpha", "deleted" }, { "download_model", "Beta", "downloads" } }) do
		helpers.it("does not " .. case[1] .. " whichever read it is", function()
			local needed
			with_world(function(w)
				w.bind({ delete_model = function(name) w.deleted[#w.deleted + 1] = name; return true end })
				local arm, count = flickering(w)
				w.ready()
				arm(nil)
				w.send({ action = case[1], name = case[2] })
				helpers.assert_eq(#w[case[3]], 1, "the action runs while the engine stays")
				needed = count()
			end)
			helpers.assert_true(needed > 0)
			for at = 1, needed do
				with_world(function(w)
					w.bind({ delete_model = function(name) w.deleted[#w.deleted + 1] = name; return true end })
					local arm = flickering(w)
					w.ready()
					arm(at)
					w.send({ action = case[1], name = case[2] })
					helpers.assert_eq(#w[case[3]], 0, "gone at read " .. at)
				end)
			end
		end)
	end

	helpers.it("does not download when it leaves right after the check of the listed models", function()
		with_world(function(w)
			local arm = flickering(w)
			w.ready()
			local listed = 0
			w.on_status = function()
				listed = listed + 1
				if listed == 2 then w.gone_after = 1; arm(nil) end
			end
			w.send({ action = "download_model", name = "Beta" })
			helpers.assert_eq(listed, 2)
			helpers.assert_eq(#w.downloads, 0)
		end)
	end)
end)

--- Lets a test act when the page's document or the current model is read.
local function observed(w)
	local current, held = w.llm.get_current_model, w.manager.document_owner_retained
	w.llm.get_current_model = function()
		if w.on_model then w.on_model() end
		return current()
	end
	w.manager.document_owner_retained = function(document)
		if w.on_retained then w.on_retained() end
		return held(document)
	end
end

helpers.describe("model selector bridge: a page gone for one check", function()
	helpers.it("selects nothing when it is back only once the models are read", function()
		with_page(function(w)
			w.options.ollama_state = function() w.owner_current = false; return true end
			w.on_status = function() w.owner_current = true end
			helpers.assert_eq(w.send({ action = "select_model", name = "Alpha" }), { selected = false })
			helpers.assert_eq(#w.selected, 0)
		end)
	end)

	helpers.it("receives nothing when it is back only once its payload is built", function()
		with_page(function(w)
			local sent, checks = #w.evals, 0
			-- The two checks of the request itself pass; the page is gone after them.
			w.on_retained = function()
				checks = checks + 1
				if checks == 2 then w.owner_current = false end
			end
			w.on_model = function() w.owner_current = true end
			helpers.assert_eq(w.bridge.reproject_current(), false)
			helpers.assert_true(checks >= 2)
			helpers.assert_eq(#w.evals, sent)
		end, observed)
	end)

	helpers.it("receives nothing when it is gone from the build to the encoding", function()
		with_page(function(w)
			local sent = #w.evals
			w.on_model = function() w.owner_current = false end
			with_encoder(function(encode, value) w.owner_current = true; return encode(value) end, function()
				helpers.assert_eq(w.bridge.reproject_current(), false)
			end)
			helpers.assert_eq(#w.evals, sent)
		end, observed)
	end)

	helpers.it("receives nothing when it is gone during the encoding", function()
		with_page(function(w)
			local sent = #w.evals
			with_encoder(function(encode, value) w.owner_current = false; return encode(value) end, function()
				helpers.assert_eq(w.bridge.reproject_current(), false)
			end)
			helpers.assert_eq(#w.evals, sent)
		end)
	end)

	helpers.it("asks no further provider after a listing it could not start", function()
		with_world(function(w)
			local asked = {}
			w.bind({ listing = { targets = function() return { { id = "a" }, { id = "b" } } end,
				list = function(entry)
					asked[#asked + 1] = entry.id
					w.on_owner_current = function() w.on_owner_current = nil; error("gone") end
					return false
				end } })
			w.ready()
			helpers.assert_eq(asked, { "a" })
		end)
	end)
end)
