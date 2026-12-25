--- tests/unit/core/network/engine/policy/test_malformed_declaration_reason.lua

--- ==============================================================================
--- MODULE: Malformed Proxy Declarations Name Their Refusal
--- DESCRIPTION:
--- A truncated declaration refused every download with no reason at all: the JSON
--- decoder answers nil for malformed text and never raises, so the refusal that
--- waited for a raise was never given.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Loads the proxy policy over two malformed installed files.
--- @return table binding
local function malformed()
	local restore = helpers.keep_loaded({ "core.fs.engine.paths", "core.fs.engine.regular_file_reader" })
	package.loaded["core.fs.engine.paths"] = { shared = function(relative) return relative end }
	package.loaded["core.fs.engine.regular_file_reader"] = { open_source = function()
		return { read = function() return "{" end, close = function() return true end }
	end }
	local ok, binding = pcall(helpers.fresh_module, "core.network.engine.proxy_policy")
	restore()
	assert(ok, binding)
	return binding
end

helpers.describe("proxy policy: a malformed declaration", function()
	helpers.it("a malformed proxy_policy.json is refused as proxy-policy-invalid", function()
		local policy, reason = malformed().load()
		helpers.assert_eq(policy, nil)
		helpers.assert_eq(reason, "proxy-policy-invalid")
	end)
	helpers.it("a malformed proxy_override.json is refused as proxy-override-declaration-invalid", function()
		local setting, reason = malformed().override_setting()
		helpers.assert_eq(setting, nil)
		helpers.assert_eq(reason, "proxy-override-declaration-invalid")
	end)
end)
