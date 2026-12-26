--- tests/unit/hotstrings/engine/expander/registry/groups/test_group_evidence.lua

--- ==============================================================================
--- MODULE: Registry Publication Evidence
--- DESCRIPTION:
--- What a publication owner still vouches for: the changes that revoke it, the
--- nested values its inverse gives back, and the tokens and log lines left by a
--- delay projection.
--- ==============================================================================

local helpers = require("tests.helpers")
local world = require("tests.support.hotstrings.worlds.registry_groups_world")

--- A programmatic group with one rule, prepared before any owner exists.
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

--- Runs a publication that changes nothing and commits.
local function committed(G)
	local owner = G.capture_publication_owner()
	helpers.assert_eq(owner.run(function() return true end), true)
	helpers.assert_eq(owner.current(), true)
	return owner
end

local function shallow(source)
	local copy = {}
	for key, value in pairs(source) do copy[key] = value end
	return copy
end

helpers.describe("publication owner: what revokes it", function()
	case("a rule field turned into a table", function(w, G)
		local owner = committed(G)
		w.state.mappings[1].repl = {}
		helpers.assert_eq(owner.current(), false)
		helpers.assert_eq(owner.release(), false)
	end)

	case("a group record replaced by an identical one", function(w, G)
		local owner = committed(G)
		w.state.groups.owner = shallow(w.state.groups.owner)
		helpers.assert_eq(owner.current(), false)
	end)

	case("two identical rules trading places", function(w, G)
		w.state.mappings[2] = shallow(w.state.mappings[1])
		local owner = committed(G)
		w.state.mappings[1], w.state.mappings[2] = w.state.mappings[2], w.state.mappings[1]
		helpers.assert_eq(owner.current(), false)
	end)

	case("an index replaced after a delay projection", function(w, G)
		local owner = G.capture_publication_owner()
		helpers.assert_eq(owner.run(function()
			return G.with_hotstring_delays(function() return 1 end, function() return owner.capture_current() end)
		end), true)
		w.state.mappings_lookup = {}
		helpers.assert_eq(owner.current(), false)
	end)
end)

helpers.describe("publication owner: the preimage", function()
	case("a refused run gives back a nested value edited in place", function(w, G)
		w.state.mappings[1].extra = { kept = "before" }
		local owner = G.capture_publication_owner()
		helpers.assert_eq(owner.run(function()
			w.state.mappings[1].extra.kept = "after"
			return false
		end), false)
		helpers.assert_eq(w.state.mappings[1].extra.kept, "before")
	end)
end)

helpers.describe("delay projection: what it leaves behind", function()
	case("a token read while the delays were published is stale once they commit", function(w, G)
		local during
		helpers.assert_eq(G.with_hotstring_delays(function() return 1 end, function()
			during = G.publication_token()
			return true
		end), true)
		helpers.assert_true(G.publication_token() > during, "the committed resolver is a new corpus")
	end)

	case("a refused projection is named in the log", function(w, G)
		helpers.assert_eq(G.with_hotstring_delays(function() return 1 end, function() return false end), false)
		helpers.assert_eq(w.logged("Registry mutation 'hotstring delay projection' rolled back"), 1)
	end)
end)
