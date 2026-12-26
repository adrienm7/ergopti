--- tests/unit/hotstrings/engine/template/test_address_on_a_port.lua

--- ==============================================================================
--- MODULE: A Page Served on a Port
--- DESCRIPTION:
--- A browser that hides the scheme shows « localhost:8080/x ». The colon of the
--- port is no scheme: the address is then read from the page itself, or not
--- given at all, never without its scheme.
--- ==============================================================================

local helpers = require("tests.helpers")
local Providers = require("hotstrings.engine.template.providers")

--- A window holding an address bar and, unless `page` is false, the page.
local function search(bar, page)
	local nodes = {
		window = { role = "AXWindow", children = { "bar", "web" } },
		bar = { role = "AXTextField", value = bar },
		web = { role = page == false and "AXGroup" or "AXWebArea", url = page or nil },
	}
	return Providers.find_address("window", {
		children = function(name) return nodes[name].children end,
		role = function(name) return nodes[name].role end,
		value = function(name) return nodes[name].value end,
		url = function(name) return nodes[name].url end,
	})
end

helpers.describe("hotstring template {url}: a page on a port (url-on-a-port)", function()
	helpers.it("reads the page's own address", function()
		helpers.assert_eq(search("localhost:8080/x", "http://localhost:8080/x"), "http://localhost:8080/x")
		helpers.assert_eq(search("a.example:8443", "https://a.example:8443/"), "https://a.example:8443/")
		helpers.assert_eq(search("example.com/x", "https://example.com/x"), "https://example.com/x")
	end)

	helpers.it("gives none rather than a host and its port", function()
		helpers.assert_nil(search("localhost:8080/x", false))
		helpers.assert_nil(search("localhost:8080/x", "localhost:8080/x"))
		helpers.assert_nil(search("some words", nil))
	end)

	helpers.it("never takes a field of the page for the address bar", function()
		local nodes = {
			window = { role = "AXWindow", children = { "web" } },
			web = { role = "AXWebArea", url = "http://localhost:8080/", children = { "input" } },
			input = { role = "AXTextField", value = "https://typed.example/" },
		}
		local tree = {
			children = function(name) return nodes[name].children end,
			role = function(name) return nodes[name].role end,
			value = function(name) return nodes[name].value end,
			url = function(name) return nodes[name].url end,
		}
		helpers.assert_eq(Providers.find_address("window", tree), "http://localhost:8080/")
		nodes.web.url = "chrome://browser/content/browser.xhtml"
		helpers.assert_eq(Providers.find_address("window", tree), "https://typed.example/",
			"an interface drawn as a web area is still walked")
	end)

	helpers.it("keeps an address whose bar shows its scheme", function()
		for _, shown in ipairs({ "mailto:x", "about:blank", "view-source:https://a.example/",
			"https://a.example:8443/" }) do
			helpers.assert_eq(search(shown, "https://other.example/"), shown)
		end
	end)
end)
