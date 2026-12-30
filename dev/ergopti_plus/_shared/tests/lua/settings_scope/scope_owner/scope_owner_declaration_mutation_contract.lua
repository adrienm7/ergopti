--- _shared/tests/lua/settings_scope/scope_owner/scope_owner_declaration_mutation_contract.lua

--- ==============================================================================
--- MODULE: Scope Owner Declaration Contract
--- DESCRIPTION:
--- Every declaration refusal of a scope owner with its text, and what it publishes.
--- ==============================================================================

local ScopeOwner = require("settings.engine.scope.owner")

	local function base()
		return { state = function() return {} end, published = { "value" }, accept = function() end, publish = function() end }
	end

local function installer(subject, change, name, module)
		return function()
			local spec = base()
			spec = change and change(spec) or spec
			ScopeOwner.new({ name = name or subject, module = module or {} }).install(spec)
		end
	end

local function register_refusal_cases(helpers, t)
	local SUBJECT = t.SUBJECT
	local refuses = t.refuses
	local function install(change, name, module) return installer(t.SUBJECT, change, name, module) end
		helpers.it("refuses malformed options", function()
			refuses("scope owner: options must be a plain table", function() ScopeOwner.new("options") end)
			refuses("scope owner: options must be a plain table",
				function() ScopeOwner.new(setmetatable({ name = SUBJECT, module = {} }, {})) end)
			for _, name in ipairs({ "", 3, false }) do
				refuses("scope owner: name must be the module's package.loaded key", function() ScopeOwner.new({ name = name, module = {} }) end)
			end
			refuses("scope owner: module must be the owning module table", function() ScopeOwner.new({ name = SUBJECT, module = "m" }) end)
			refuses("scope owner: unknown option extra", function() ScopeOwner.new({ name = SUBJECT, module = {}, extra = true }) end)
		end)

		helpers.it("refuses a malformed specification", function()
			refuses("scope owner: spec must be a plain table", function() ScopeOwner.new({ name = SUBJECT, module = {} }).install("spec") end)
			refuses("scope owner: spec must be a plain table", install(function(spec) return setmetatable(spec, {}) end))
			refuses("scope owner: unknown spec field extra", install(function(spec) spec.extra = true end))
			for _, field in ipairs({ "state", "accept", "publish" }) do
				refuses("scope owner: " .. field .. " must be a function", install(function(spec) spec[field] = "x" end), field)
				refuses("scope owner: " .. field .. " must be a function", install(function(spec) spec[field] = nil end), field)
			end
			for _, field in ipairs({ "ready", "live" }) do
				refuses("scope owner: " .. field .. " must be a function", install(function(spec) spec[field] = true end), field)
			end
			for _, field in ipairs({ "identity", "stable", "published" }) do
				refuses("scope owner: " .. field .. " must be a plain list", install(function(spec) spec[field] = "value" end), field)
				refuses("scope owner: " .. field .. " must be a plain list", install(function(spec) spec[field] = setmetatable({ "x" }, {}) end), field)
				for _, name in ipairs({ "", 3 }) do
					refuses("scope owner: " .. field .. " names must be non-empty strings", install(function(spec) spec[field] = { name } end), field)
				end
				refuses("scope owner: the module field is the protocol's own", install(function(spec) spec[field] = { "module" } end), field)
				refuses("scope owner: field declared twice: same", install(function(spec) spec[field] = { "same", "same" } end), field)
				refuses("scope owner: " .. field .. " must be a dense list", install(function(spec) spec[field] = { "one", [3] = "three" } end), field)
				refuses("scope owner: " .. field .. " must be a dense list", install(function(spec) spec[field] = { "one", named = "two" } end), field)
			end
			refuses("scope owner: field declared twice: value", install(function(spec) spec.identity = { "value" } end))
			refuses("scope owner: field declared twice: both", install(function(spec) spec.identity, spec.stable = { "both" }, { "both" } end))
			refuses("scope owner: published must be a plain list", install(function(spec) spec.published = nil end))
			refuses("scope owner: published must name at least one field", install(function(spec) spec.published = {} end))
		end)
end

local function register_publication_cases(helpers, t)
	local SUBJECT = t.SUBJECT
	local METHODS = t.METHODS
	local eq = t.eq
	local refuses = t.refuses
	local token = t.token
	local function install(change, name, module) return installer(t.SUBJECT, change, name, module) end
		helpers.it("publishes its six methods once and never over an existing one", function()
			local module = { kept = true }
			local scope = ScopeOwner.new({ name = SUBJECT, module = module })
			scope.install(base())
			local names = {}
			for name, method in pairs(module) do if type(method) == "function" then names[#names + 1] = name end end
			table.sort(names)
			local expected = { "scope_acquire", "scope_apply", "scope_capture", "scope_forget", "scope_release", "scope_restore" }
			eq(names, expected)
			refuses("scope owner: " .. SUBJECT .. " installed its scope methods twice", function() scope.install(base()) end)
			for _, method in ipairs(METHODS) do
				refuses("scope owner: " .. SUBJECT .. " already defines " .. method, install(nil, nil, { [method] = false }), method)
			end
		end)

		helpers.it("admits every step without the optional predicates", function()
			local previous, module, value = package.loaded[SUBJECT], {}, 1
			ScopeOwner.new({ name = SUBJECT, module = module }).install({ published = { "value" },
				state = function() return { value = value } end, accept = function(next_value) return { value = next_value } end,
				publish = function(target) value = target.value end })
			package.loaded[SUBJECT] = module
			local owner = token(false)
			local answers = { module.scope_acquire(owner) }
			local receipt = module.scope_capture(owner)
			answers[2], answers[3] = module.scope_apply(owner, receipt, 2), value
			answers[4], answers[5] = module.scope_restore(owner, receipt), value
			package.loaded[SUBJECT] = previous
			eq(answers, { true, true, 2, true, 1 })
		end)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local t = require("tests.lua.settings_scope.scope_owner.fixture")(helpers)
	helpers.describe("scope owner declaration (boundaries)", function()
		register_refusal_cases(helpers, t)
		register_publication_cases(helpers, t)
	end)
end
