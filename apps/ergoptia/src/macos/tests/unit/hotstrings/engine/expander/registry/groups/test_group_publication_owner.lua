--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_publication_owner.lua

--- ==============================================================================
--- MODULE: Registry publication owner
--- DESCRIPTION:
--- The single owner of a registry publication: when it admits a mutation, when
--- it restores, and which foreign change takes its authority away.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.hotstrings.worlds.registry_groups_world")

local function case(name, body)
	helpers.it(name, function()
		world.with(nil, function(w)
			w.groups.register_lua_group("owner", "Owner", {})
			w.groups.set_group_context("owner")
			w.registry.add("original", "Original", { is_case_sensitive = true })
			w.groups.set_group_context(nil)
			w.registry.sort_mappings()
			body(w, w.groups)
		end)
	end)
end

--- Stages a description change, optionally followed by a publisher.
local function stage(w, owner, publisher)
	return owner.run(function()
		return w.registry.registry_transaction("candidate", function()
			w.state.groups.owner.meta_description = "Candidate"
			if owner.capture_current() ~= true then return false end
			if publisher then return publisher() end
			return true
		end)
	end)
end

helpers.describe("publication owner: admission", function()
	case("one owner at a time, released once", function(w, G)
		local owner = G.capture_publication_owner()
		helpers.assert_eq(owner.current(), false)
		helpers.assert_eq(owner.capture_current(), false)
		helpers.assert_eq(owner.retry_inverse(), true)
		helpers.assert_eq(owner.release(), true)
		helpers.assert_eq(owner.release(), false)
		helpers.assert_eq(owner.retry_inverse(), false)
		helpers.assert_eq(owner.run(function() return true end), false)
	end)

	case("a committed publication holds the registry until released", function(w, G)
		local owner = G.capture_publication_owner()
		helpers.assert_eq(stage(w, owner), true)
		helpers.assert_eq(w.state.groups.owner.meta_description, "Candidate")
		helpers.assert_eq(owner.current(), true)
		helpers.assert_eq(owner.capture_current(), false)
		helpers.assert_nil(G.capture_publication_owner())
		helpers.assert_eq(stage(w, owner), false)
		local token = G.publication_token()
		helpers.assert_eq(owner.release(), true)
		helpers.assert_eq(G.publication_token(), token + 1)
		helpers.assert_eq(owner.current(), true == false)
		helpers.assert_not_nil(G.capture_publication_owner())
	end)

	case("a run needs a function, an untouched registry and no other owner", function(w, G)
		local owner, other = G.capture_publication_owner(), G.capture_publication_owner()
		helpers.assert_eq(owner.run("mutation"), false)
		helpers.assert_eq(stage(w, owner), true)
		local ran = false
		helpers.assert_eq(other.run(function() ran = true return true end), false)
		helpers.assert_eq(ran, false)
		owner.release()
		local stale = G.capture_publication_owner()
		w.state.groups.owner.meta_description = "Foreign"
		helpers.assert_eq(stale.run(function() ran = true return true end), false)
		helpers.assert_eq(ran, false)
		helpers.assert_eq(stale.release(), true)
	end)
end)

helpers.describe("publication owner: restoring", function()
	for _, outcome in ipairs({ "false", "nil", "throw" }) do
		case("a " .. outcome .. " outcome restores the registry at once", function(w, G)
			local owner = G.capture_publication_owner()
			helpers.assert_eq(stage(w, owner, function()
				if outcome == "throw" then error("publisher") end
				if outcome == "false" then return false end
			end), false)
			helpers.assert_eq(w.state.groups.owner.meta_description, "Owner")
			helpers.assert_eq(owner.current(), true)
			local token = G.publication_token()
			helpers.assert_eq(owner.retry_inverse(), true)
			helpers.assert_eq(G.publication_token(), token)
			helpers.assert_eq(owner.release(), true)
		end)
	end

	case("a refused inner transaction keeps the whole run from committing", function(w, G)
		local owner = G.capture_publication_owner()
		helpers.assert_eq(owner.run(function()
			helpers.assert_eq(G.transaction("inner", function() return false end), false)
			helpers.assert_eq(G.transaction("inner", function() error("x") end), false)
			w.state.groups.owner.meta_description = "Candidate"
			return true
		end), false)
		helpers.assert_eq(w.state.groups.owner.meta_description, "Owner")
	end)

	case("a run that does not capture captures its own result", function(w, G)
		local owner = G.capture_publication_owner()
		helpers.assert_eq(owner.run(function()
			helpers.assert_eq(G.transaction("inner", function() return true end), true)
			w.state.groups.owner.meta_description = "Candidate"
			return true
		end), true)
		helpers.assert_eq(owner.current(), true)
		helpers.assert_eq(owner.retry_inverse(), true)
		helpers.assert_eq(w.state.groups.owner.meta_description, "Owner")
		helpers.assert_eq(owner.release(), true)
	end)

	case("a delay projection inside a run keeps the owner current", function(w, G)
		local owner = G.capture_publication_owner()
		helpers.assert_eq(owner.run(function()
			return G.with_hotstring_delays(function() return 1 end, function()
				return owner.capture_current()
			end)
		end), true)
		helpers.assert_eq(owner.current(), true)
		helpers.assert_eq(owner.release(), true)
	end)

end)

helpers.describe("publication owner: foreign changes", function()
	local foreign = {
		token = function(w, G) G.note_registry_mutation() end,
		mapping = function(w) w.state.mappings[1].repl = "Foreign" end,
		extra_mapping = function(w) w.state.mappings[#w.state.mappings + 1] = { trigger = "x" } end,
		same_mapping_copy = function(w)
			local copy = {}
			for key, value in pairs(w.state.mappings[1]) do copy[key] = value end
			w.state.mappings[1] = copy
		end,
		mappings_table = function(w) w.state.mappings = { table.unpack(w.state.mappings) } end,
		groups_table = function(w) w.state.groups = { owner = w.state.groups.owner } end,
		group_object = function(w) w.state.groups.owner = { enabled = true, meta_description = "Candidate" } end,
		new_group = function(w) w.state.groups.other = {} end,
		magic_key = function(w) w.state.magic_key = "$" end,
		lifecycle = function(w) w.state.lifecycle_generation = 99 end,
		lookup = function(w) w.state.mappings_lookup = {} end,
		tail = function(w) w.state.mappings_by_tail_char = {} end,
		star = function(w) w.state.mappings_by_star_tail_char = {} end,
		first = function(w) w.state.mappings_by_first_char = {} end,
		literal = function(w) w.state.mappings_by_literal_magic_tail = {} end,
		counter = function(w) w.state.seq_counter = tostring(w.state.seq_counter) end,
		hook = function(w) w.state.group_post_load_hooks.owner = print end,
	}
	for name, change in pairs(foreign) do
		case("a foreign change revokes the inverse: " .. name, function(w, G)
			local owner = G.capture_publication_owner()
			helpers.assert_eq(stage(w, owner), true)
			change(w, G)
			helpers.assert_eq(owner.current(), false)
			helpers.assert_eq(owner.retry_inverse(), false)
			helpers.assert_eq(owner.release(), false)
		end)
	end
end)
