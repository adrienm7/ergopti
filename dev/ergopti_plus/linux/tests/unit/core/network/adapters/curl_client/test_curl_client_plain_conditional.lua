--- tests/unit/core/network/adapters/curl_client/test_curl_client_plain_conditional.lua

--- ==============================================================================
--- MODULE: Plain Conditional GET
--- DESCRIPTION:
--- A prepared conditional request sent through the plain client always failed once
--- curl was running: closing a handle answered nothing for a request that owns no
--- operation, and that silence read as a refused close of the header writer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.network.curl_client_ports")

helpers.describe("curl client: plain conditional GET", function()
	helpers.it("curl-plain-conditional: a prepared conditional request is dispatched", function()
		local url = "https://api.example/index"
		local client = Ports.client({ files = { ["/c/in"] = '"old"\n' } })
		local options = { method = "GET", buffered = true, timeout_ms = 1000, etag_compare = "/c/in", etag_save = "/c/out" }
		local _, _, token, view = client.preflight(url, {}, nil, options)
		options.prepared_headers = token
		local answer
		local started = client.get(url, view, options, function(result) answer = result end)
		helpers.assert_eq({ started, answer }, { true, nil })
	end)
end)
