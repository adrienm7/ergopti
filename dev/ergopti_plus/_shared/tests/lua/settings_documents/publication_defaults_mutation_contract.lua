--- _shared/tests/lua/settings_documents/publication_defaults_mutation_contract.lua

--- ==============================================================================
--- MODULE: Configuration Defaults Boundary Contract
--- DESCRIPTION:
--- Projects one small hand-written manifest, so each expected row is readable
--- here instead of being derived from the generated manifest: neutral and
--- recommended values, sparse operations, scope plans, dynamic leaves, binding
--- parameters and every refusal of an incomplete declaration.
--- ==============================================================================

local Defaults = require("settings.engine.publication.defaults")

-- The canonical identity of a personal file named "a.toml".
local PERSONAL = "personal-file:612e746f6d6c"

--- Builds a fresh manifest: a test may break it without reaching another one.
--- @return table manifest
local function manifest()
	return {
		features = {
			{ path = "alpha.on", type = "boolean", default = false, recommended = true },
			{ path = "alpha.feat", type = "feature",
				default = { enabled = false, delay = 1, list = { 1, 2 } }, recommended = { enabled = true, delay = 1, list = { 1 } } },
			{ path = "alpha.keep", type = "string", default = "x", recommended = "y" },
			{ path = "alpha.active", type = "boolean", default = true, recommended = true, cleared = false },
			{ path = "alphabet.on", type = "boolean", default = false, recommended = true },
			{ path = "beta.one", type = "number", default = 1, recommended = 2 },
			{ path = "beta.magic_key", type = "feature", default = { enabled = true }, recommended = { enabled = false } },
			{ path = "beta.plain_row", type = "boolean", default = true, recommended = false },
			{ path = "beta.text_row", type = "string", default = "a", recommended = "b" },
			{ path = "gamma.two", type = "number", default = 1, recommended = 1 },
		},
		scopes = {
			alpha = { prefixes = { "alpha" }, restore_exclude = { "alpha.keep", "alpha.feat.list" },
				clear_exclude = { "alpha.on", "alpha.feat.delay" }, preset = "alpha_file" },
			beta = { prefixes = { "beta.one", "beta" }, preset = "beta_file",
				dynamic_defaults = {
					{ prefix = "beta.items", depth = 1, default = false, recommended = true },
					{ prefix = "beta.items", depth = 2, suffix = "delay", default = 0, recommended = 3 },
					{ prefix = "beta.lists", depth = 1, default = { 1 }, recommended = { 2 } },
					{ prefix = "beta.sections", depth = 1, recommended_from = "beta", default = true, recommended = true },
				},
				action_parameters = { restore = "remove", domains = { "gesture", "tap" } } },
			gamma = { prefixes = { "gamma" }, action_parameters = { restore = "remove", domains = { "script" } } },
			whole = { includes = { "beta", "alpha" }, prefixes = { "alphabet" }, preset = "whole_file" },
			diamond = { includes = { "whole", "alpha" } },
			empty = {},
		},
	}
end

--- Validates a binding parameter as a host does: `parameters.<domain>__<id>`.
local OWNERS = { action_parameter_domain = function(path) return path:match("^parameters%.([a-z]+)__") end }

--- Builds the two assertions every section shares.
--- @param helpers table Driver test API.
--- @return function eq
--- @return function refuses Asserts the refusal text without the source position.
local function assertions(helpers)
	local eq = helpers.assert_eq
	--- The refusal text without the source position the runtime puts before it.
	local function reason(failure) return (tostring(failure):gsub("^.-%.lua:%d+: ", "", 1)) end
	local function refuses(message, call, label)
		eq(reason(helpers.assert_throws(call, label)), message, label)
	end
	return eq, refuses
end

--- The operation writing a value at a dotted path, and the one deleting it.
local function set(path, value)
	local section, key = path:match("^(.*)%.([^%.]+)$")
	return { section = section, key = key, value = value }
end
local function delete(path)
	local section, key = path:match("^(.*)%.([^%.]+)$")
	return { section = section, key = key, delete = true }
end

local function register_declaration(helpers, eq, refuses)
	helpers.describe("configuration defaults declaration (boundaries)", function()
		helpers.it("refuses an incomplete manifest", function()
			local message = "configuration manifest is incomplete"
			refuses(message, function() Defaults.new("manifest") end)
			refuses(message, function() Defaults.new({ scopes = {} }) end)
			refuses(message, function() Defaults.new({ features = {} }) end)
			refuses(message, function() Defaults.new({ features = "x", scopes = {} }) end)
			eq(Defaults.new({ features = {}, scopes = {} }).document_defaults(), {})
		end)

		helpers.it("refuses a feature without path, default or recommendation, and a duplicate one", function()
			local message = "configuration entry needs a path, neutral default and recommendation"
			for label, entry in pairs({
				pathless = { default = 1, recommended = 1 }, numbered = { path = 3, default = 1, recommended = 1 },
				defaultless = { path = "a.b", recommended = 1 }, unrecommended = { path = "a.b", default = 1 },
			}) do refuses(message, function() Defaults.new({ features = { entry }, scopes = {} }) end, label) end
			local entry = { path = "a.b", default = false, recommended = false }
			refuses("duplicate configuration path: a.b", function() Defaults.new({ features = { entry, entry }, scopes = {} }) end)
			eq(Defaults.new({ features = { entry }, scopes = {} }).default_for("a.b"), false)
		end)

		helpers.it("refuses a malformed action parameter declaration", function()
			local message = "action parameter scopes require domains and explicit remove restoration"
			local function declare(parameters)
				return function() Defaults.new({ features = {}, scopes = { a = { action_parameters = parameters } } }) end
			end
			for label, parameters in pairs({
				scalar = "gesture", refused = false, silent = { domains = { "gesture" } }, kept = { restore = "keep", domains = { "gesture" } },
				domainless = { restore = "remove" }, text = { restore = "remove", domains = "gesture" }, empty = { restore = "remove", domains = {} },
			}) do refuses(message, declare(parameters), label) end
			refuses("invalid action parameter scope domain", declare({ restore = "remove", domains = { "" } }))
			refuses("invalid action parameter scope domain", declare({ restore = "remove", domains = { "gesture", 3 } }))
		end)
	end)
end

local function register_projected_leaves(helpers, eq, refuses)
		helpers.it("projects scalars, feature leaves and dynamic leaves", function()
			local contract = Defaults.new(manifest())
			for path, expected in pairs({
				["alpha.on"] = { false, true }, ["alpha.feat"] = { { enabled = false, delay = 1, list = { 1, 2 } },
					{ enabled = true, delay = 1, list = { 1 } } },
				["alpha.feat.enabled"] = { false, true }, ["alpha.feat.list"] = { { 1, 2 }, { 1 } },
				["beta.items.a"] = { false, true }, ["beta.items.a.delay"] = { 0, 3 }, ["beta.lists.a"] = { { 1 }, { 2 } },
				["hotstrings.groups." .. PERSONAL] = { true, true },
			}) do
				eq({ contract.default_for(path), contract.recommended_for(path) }, expected, path)
				eq(contract.has_default(path), true, path)
			end
		end)

		helpers.it("answers for no undeclared path", function()
			local contract = Defaults.new(manifest())
			for _, path in ipairs({ "alpha", "alphabet", "nope", "nope.leaf", "alpha.feat.nope", "alpha.feat.enabled.deep", "alpha.on.deep",
				"beta.items", "beta.items.a.other", "beta.items.a.b.delay", "beta.items..a", "beta.items.a..delay", "beta.items.a.",
				"beta.items.a.delay.", "beta.items..a.delay", "beta.itemsx.a", "beta.lists.a.b" }) do
				eq(contract.has_default(path), false, path)
				refuses("unknown configuration path: " .. path, function() contract.default_for(path) end)
				refuses("unknown configuration path: " .. path, function() contract.recommended_for(path) end)
			end
			refuses("configuration path must be a string", function() contract.default_for(3) end)
			refuses("configuration path must be a string", function() contract.recommended_for(nil) end)
		end)

		helpers.it("lets a declared row win over the dynamic definition around it", function()
			local source = manifest()
			source.features[#source.features + 1] = { path = "beta.items.fixed", default = 7, recommended = 8 }
			source.features[#source.features + 1] = { path = "beta.items.deep", type = "feature",
				default = { delay = 4, nested = { leaf = 5 } }, recommended = { delay = 6, nested = { leaf = 5 } } }
			local contract = Defaults.new(source)
			eq({ contract.default_for("beta.items.fixed"), contract.recommended_for("beta.items.fixed") }, { 7, 8 })
			eq({ contract.default_for("beta.items.deep.delay"), contract.recommended_for("beta.items.deep.delay") }, { 4, 6 })
			eq(contract.default_for("beta.items.deep.nested.leaf"), 5)
			eq(contract.has_default("beta.items.deep.nested.leaf"), true)
			eq(contract.has_default("beta.items.deep.nested.delay"), false)
		end)
end

local function register_projected_documents(helpers, eq, refuses)
		helpers.it("hands out detached values and scopes", function()
			local source = manifest()
			local contract = Defaults.new(source)
			contract.default_for("alpha.feat").list[1] = 9
			contract.default_for("alpha.feat.list")[1] = 9
			contract.recommended_for("beta.lists.a")[1] = 9
			contract.default_for("beta.lists.a")[1] = 9
			contract.scopes().alpha.prefixes[1] = "changed"
			contract.document_defaults().alpha.feat.list[1] = 9
			eq(source, manifest())
			eq(contract.scopes(), manifest().scopes)
		end)

		helpers.it("builds the nested document of every neutral default", function()
			eq(Defaults.new(manifest()).document_defaults(), {
				alpha = { on = false, feat = { enabled = false, delay = 1, list = { 1, 2 } }, keep = "x", active = true },
				alphabet = { on = false }, beta = { one = 1, magic_key = { enabled = true }, plain_row = true, text_row = "a" },
				gamma = { two = 1 },
			})
			local overlapping = { features = { { path = "a", default = 1, recommended = 1 },
				{ path = "a.b", default = 1, recommended = 1 } }, scopes = {} }
			refuses("configuration path overlaps a scalar: a.b", function() Defaults.new(overlapping).document_defaults() end)
			local deep = { features = { { path = "a.b.c", default = 1, recommended = 1 }, { path = "a.b.d", default = 2, recommended = 1 } },
				scopes = {} }
			eq(Defaults.new(deep).document_defaults(), { a = { b = { c = 1, d = 2 } } })
		end)

		helpers.it("recommends what the declared row of a dynamic leaf recommends", function()
			local contract = Defaults.new(manifest())
			eq(contract.recommended_for("beta.sections.magickey"), false, "group ids compare without underscores")
			eq(contract.recommended_for("beta.sections.magic_key"), false)
			eq(contract.recommended_for("beta.sections.plainrow"), false, "a scalar row recommends its own value")
			eq(contract.recommended_for("beta.sections.unknown"), true, "without a row the definition decides")
			eq(contract.default_for("beta.sections.magickey"), true, "the neutral value stays the definition's")
			local other = manifest()
			other.features[7].recommended = { enabled = true }
			eq(Defaults.new(other).recommended_for("beta.sections.magickey"), true, "each contract reads its own manifest")
			refuses("a row recommendation has the dynamic leaf type: beta.sections.textrow",
				function() contract.recommended_for("beta.sections.textrow") end)
		end)
end

local function register_sparse_operations(helpers, eq, refuses)
	helpers.describe("sparse configuration operations (boundaries)", function()
		helpers.it("deletes a neutral value and writes any other", function()
			local contract = Defaults.new(manifest())
			eq(contract.operation("alpha.on", false), delete("alpha.on"))
			eq(contract.operation("alpha.on", true), set("alpha.on", true))
			eq(contract.operation("beta.one", "1"), set("beta.one", "1"), "a value of another type is never neutral")
			eq(contract.operation("alpha.feat", { enabled = false, delay = 1, list = { 1, 2 } }), delete("alpha.feat"))
			for label, value in pairs({
				changed = { enabled = true, delay = 1, list = { 1, 2 } }, shorter = { enabled = false, delay = 1, list = { 1 } },
				longer = { enabled = false, delay = 1, list = { 1, 2, 3 } }, extra = { enabled = false, delay = 1, list = { 1, 2 }, more = 1 },
				missing = { delay = 1, list = { 1, 2 } },
			}) do eq(contract.operation("alpha.feat", value), set("alpha.feat", value), label) end
			eq(contract.operation("alpha.on", { 1 }), set("alpha.on", { 1 }))
			eq(contract.operation("alpha.feat", 5), set("alpha.feat", 5))
			local value = { 5 }
			eq(rawequal(contract.operation("alpha.feat.list", value).value, value), false, "the row owns its value")
			refuses("use a neutral value to delete configuration: alpha.on", function() contract.operation("alpha.on", nil) end)
			refuses("unknown configuration path: nope.leaf", function() contract.operation("nope.leaf", 1) end)
		end)

		helpers.it("keeps the literal key of a dotted personal section and of nothing else", function()
			local source = manifest()
			source.features[#source.features + 1] = { path = 'delta."x.y"', default = 1, recommended = 1 }
			source.features[#source.features + 1] = { path = "solo", default = 1, recommended = 1 }
			source.features[#source.features + 1] = { path = "delta..z", default = 1, recommended = 1 }
			local contract = Defaults.new(source)
			local personal = "hotstrings.modules." .. PERSONAL .. '."x.y"'
			local section = 'hotstrings.modules."' .. PERSONAL .. '"'
			eq(contract.operation(personal, false), { section = section, key = "x.y", value = false, literal_key = true })
			eq(contract.operation(personal, true), { section = section, key = "x.y", delete = true, literal_key = true })
			eq(contract.operation("hotstrings.modules." .. PERSONAL .. '.".x"', false),
				{ section = section, key = ".x", value = false, literal_key = true })
			eq(contract.operation("hotstrings.modules." .. PERSONAL .. ".xy", false), { section = section, key = "xy", value = false })
			eq(contract.operation('delta."x.y"', 2), { section = "delta", key = "x.y", value = 2 })
			refuses("configuration paths require a section and key", function() contract.operation("solo", 2) end)
			refuses("configuration paths require a section and key", function() contract.operation("delta..z", 2) end)
		end)
	end)
end

local function register_scope_operations(helpers, eq, refuses)
	helpers.describe("scope operations (boundaries)", function()
		local RESTORED_ALPHA = { set("alpha.on", true), delete("alpha.feat.delay"), set("alpha.feat.enabled", true), delete("alpha.active") }
		local CLEARED_ALPHA = { delete("alpha.feat.enabled"), delete("alpha.feat.list"), delete("alpha.keep"), set("alpha.active", false) }
		local RESTORED_BETA = { set("beta.one", 2), set("beta.magic_key.enabled", false), set("beta.plain_row", false), set("beta.text_row", "b") }
		local CLEARED_BETA = { delete("beta.one"), delete("beta.magic_key.enabled"), delete("beta.plain_row"), delete("beta.text_row") }
		local function joined(...)
			local rows = {}
			for _, list in ipairs({ ... }) do for _, row in ipairs(list) do rows[#rows + 1] = row end end
			return rows
		end

		helpers.it("restores and clears the declared rows, leaving each mode's exclusions alone", function()
			local contract = Defaults.new(manifest())
			eq(contract.scope_operations("alpha", "recommended"), RESTORED_ALPHA)
			eq(contract.scope_operations("alpha", "clear"), CLEARED_ALPHA)
			eq(contract.scope_operations("beta", "recommended"), RESTORED_BETA)
			eq(contract.scope_operations("beta", "clear"), CLEARED_BETA)
			eq(contract.scope_operations("empty", "clear"), {})
			local kept = manifest()
			kept.scopes.alpha.clear_exclude = { "alpha.active", "alpha.feat" }
			eq(Defaults.new(kept).scope_operations("alpha", "clear"), { delete("alpha.on"), delete("alpha.keep") },
				"a clear exclusion also keeps an entry whose off value would be written")
			refuses("unknown configuration scope operation", function() contract.scope_operations("alpha", "edit") end)
			refuses("unknown configuration scope operation", function() contract.direct_scope_operations("alpha", nil) end)
			refuses("unknown configuration scope: nope", function() contract.scope_operations("nope", "clear") end)
		end)

		helpers.it("reaches included scopes unless the plan is direct", function()
			local contract = Defaults.new(manifest())
			eq(contract.scope_operations("whole", "recommended"), joined(RESTORED_ALPHA, { set("alphabet.on", true) }, RESTORED_BETA))
			eq(contract.scope_operations("diamond", "clear"), joined(CLEARED_ALPHA, { delete("alphabet.on") }, CLEARED_BETA),
				"a scope reached twice is no cycle")
			eq(contract.direct_scope_operations("whole", "recommended"), { set("alphabet.on", true) })
			eq(contract.direct_scope_operations("whole", "clear"), { delete("alphabet.on") })
			local cyclic = manifest()
			cyclic.scopes.alpha.includes = { "whole" }
			local broken = Defaults.new(cyclic)
			refuses("cyclic configuration scopes: whole", function() broken.scope_operations("whole", "clear") end)
			eq(broken.direct_scope_operations("alpha", "clear"), CLEARED_ALPHA)
			cyclic = manifest()
			cyclic.scopes.alpha.includes = { "nope" }
			refuses("unknown configuration scope: nope", function() Defaults.new(cyclic).scope_operations("whole", "clear") end)
		end)

		helpers.it("plans each owned dynamic leaf and parameter once, in the owner's order", function()
			local contract = Defaults.new(manifest())
			local owned = { "beta.items.b.delay", "parameters.tap__one", "beta.items.a", "beta.items.a", "parameters.tap__one",
				"beta.sections.magickey", "parameters.script__two", "hotstrings.groups." .. PERSONAL }
			eq(contract.scope_operations("beta", "recommended", owned, OWNERS), joined(RESTORED_BETA, {
				set("beta.items.b.delay", 3), delete("parameters.tap__one"), set("beta.items.a", true), set("beta.sections.magickey", false) }))
			eq(contract.scope_operations("beta", "clear", owned, OWNERS), joined(CLEARED_BETA, {
				delete("beta.items.b.delay"), delete("parameters.tap__one"), delete("beta.items.a"), delete("beta.sections.magickey") }))
			eq(contract.direct_scope_operations("gamma", "clear", owned, OWNERS), { delete("gamma.two"), delete("parameters.script__two") })
			eq(contract.direct_scope_operations("empty", "clear", owned, OWNERS), {}, "another scope's leaves stay")
			local excluding = manifest()
			excluding.scopes.beta.restore_exclude = { "beta.items" }
			eq(Defaults.new(excluding).scope_operations("beta", "recommended", { "beta.items.a", "beta.lists.a" }),
				joined(RESTORED_BETA, { set("beta.lists.a", { 2 }) }))
		end)

		helpers.it("refuses an owned path nobody declares or validates", function()
			local contract = Defaults.new(manifest())
			local function plan(path, owners) return function() contract.scope_operations("beta", "clear", { path }, owners) end end
			refuses("owned configuration paths must be strings", plan(3))
			refuses("dynamic scope path is not declared: alpha.on", plan("alpha.on"), "a static row is no dynamic leaf")
			refuses("dynamic scope path is not declared: parameters.tap__one", plan("parameters.tap__one"))
			refuses("dynamic scope path is not declared: other.path", plan("other.path", OWNERS))
			refuses("action parameter owner returned an undeclared domain", plan("parameters.keyboard__one", OWNERS))
			local message = "scope parameter ownership requires an exact host validator"
			refuses(message, plan("parameters.tap__one", "owners"))
			refuses(message, plan("parameters.tap__one", {}))
		end)
	end)
end

local function register_scope_inventory(helpers, eq, refuses)
	helpers.describe("scope inventory (boundaries)", function()
		local function inventory(scope, providers, owners)
			return Defaults.new(manifest()).scope_inventory(scope, providers, owners)
		end
		local function list(...)
			local paths = { ... }
			return function() return paths end
		end

		helpers.it("collects the sorted leaves its scope owns, once each", function()
			eq(inventory("beta", { one = list("beta.items.b", "beta.items.a", "alpha.on", "parameters.tap__x", "parameters.script__x"),
				two = list("beta.items.a", "beta.sections.c", "hotstrings.groups." .. PERSONAL) }, OWNERS),
				{ "beta.items.a", "beta.items.b", "beta.sections.c", "parameters.tap__x" })
			eq(inventory("diamond", { one = list("beta.items.b") }), { "beta.items.b" }, "an included scope's leaves belong to it")
			eq(inventory("gamma", { one = list("beta.items.b", "parameters.script__x") }, OWNERS), { "parameters.script__x" })
			eq(inventory("beta", {}), {})
			eq(inventory("beta", { one = list("alpha.on") }, "no validator is asked about a static row"), {})
		end)

		helpers.it("refuses an unavailable, sparse or foreign inventory", function()
			refuses("scope inventory requires runtime owners", function() inventory("beta", "providers") end)
			refuses("unknown configuration scope: nope", function() inventory("nope", {}) end)
			for label, providers in pairs({ listed = { list("beta.items.a") }, blank = { [""] = list("beta.items.a") }, scalar = { one = "x" } }) do
				refuses("invalid scope inventory owner", function() inventory("beta", providers) end, label)
			end
			refuses("runtime inventory is unavailable: one", function() inventory("beta", { one = function() end }) end)
			for label, paths in pairs({
				named = { a = "beta.items.a" }, zero = { [0] = "beta.items.a" }, fraction = { [1.5] = "beta.items.a" }, number = { 3 },
			}) do
				refuses("runtime inventory must contain an array of paths: one",
					function() inventory("beta", { one = function() return paths end }) end, label)
			end
			refuses("runtime inventory must be dense: one",
				function() inventory("beta", { one = function() return { [1] = "beta.items.a", [3] = "beta.items.b" } end }) end)
			refuses("runtime inventory path is not declared: other.path",
				function() inventory("beta", { one = list("other.path") }, OWNERS) end)
			refuses("runtime inventory path is not declared: parameters.tap__x", function() inventory("beta", { one = list("parameters.tap__x") }) end)
		end)
	end)
end

local function register_scope_plan(helpers, eq, refuses)
	helpers.describe("scope plan (boundaries)", function()
		helpers.it("separates the rows from the preset files, ordered by scope", function()
			local contract = Defaults.new(manifest())
			local plan = contract.scope_plan("whole", "recommended", { "beta.items.a" }, OWNERS)
			eq({ plan.scope, plan.mode }, { "whole", "recommended" })
			eq(plan.operations, contract.scope_operations("whole", "recommended", { "beta.items.a" }, OWNERS))
			eq(plan.presets, {
				{ scope = "alpha", preset = "alpha_file", mode = "recommended" }, { scope = "beta", preset = "beta_file", mode = "recommended" },
				{ scope = "whole", preset = "whole_file", mode = "recommended" },
			})
			eq(contract.direct_scope_plan("whole", "clear"), { scope = "whole", mode = "clear", operations = { delete("alphabet.on") },
				presets = { { scope = "whole", preset = "whole_file", mode = "clear" } } })
			eq(contract.direct_scope_plan("gamma", "clear", { "parameters.script__x" }, OWNERS).operations,
				{ delete("gamma.two"), delete("parameters.script__x") })
			eq(contract.scope_plan("gamma", "clear").presets, {})
		end)

		helpers.it("refuses an invalid preset owner", function()
			for _, preset in ipairs({ "", 3, false }) do
				local broken = manifest()
				broken.scopes.alpha.preset = preset
				refuses("invalid configuration preset owner", function() Defaults.new(broken).scope_plan("alpha", "clear") end)
			end
		end)
	end)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local eq, refuses = assertions(helpers)
	register_declaration(helpers, eq, refuses)
	helpers.describe("configuration defaults projection (boundaries)", function()
		register_projected_leaves(helpers, eq, refuses)
		register_projected_documents(helpers, eq, refuses)
	end)
	register_sparse_operations(helpers, eq, refuses)
	register_scope_operations(helpers, eq, refuses)
	register_scope_inventory(helpers, eq, refuses)
	register_scope_plan(helpers, eq, refuses)
end
