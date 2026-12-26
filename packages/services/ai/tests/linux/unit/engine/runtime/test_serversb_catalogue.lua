--- tests/unit/ai/engine/runtime/test_serversb_catalogue.lua

--- ==============================================================================
--- MODULE: Local API Catalogue Admission Tests
--- DESCRIPTION:
--- Serves scripted shared files to the catalogue port: unreadable sources,
--- claimed identities, refused rows and an invalid reasoning dialect.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.local_servers.catalogue"
local Doubles = require("tests.support.ai.engine.module_doubles").new(MODULE)
local replace, restore = Doubles.replace, Doubles.restore
local serial = 0

local LOCAL = '{"server_order":["mine","cloudy","taken"],"servers":{'
	.. '"mine":{"label":"Mine","base_url":"http://127.0.0.1:8000/v1","auth":"optional",'
	.. '"discovery":{"process_names":["mine"]}},'
	.. '"cloudy":{"label":"Cloudy","base_url":"http://127.0.0.1:8001/v1","auth":"optional"},'
	.. '"taken":{"label":"Taken","base_url":"http://127.0.0.1:8002/v1","auth":"optional"}},'
	.. '"request_fields":{"think":false}}'
local CLOUD = '{"providers":{"cloudy":{}}}'
local UNAVAILABLE = "The local API catalogue is unavailable; optional authentication is refused."
local NO_CLOUD = "The cloud API catalogue is unavailable; local server identities cannot be admitted."

--- Runs one scenario over scripted shared files.
--- @param files table Basename -> text.
--- @param fault table Scripted reader fault of one basename.
--- @param scenario function Receives (Catalogue, errors).
local function run(files, fault, scenario)
	local errors = {}
	serial = serial + 1
	local root = "/serversb-catalogue/" .. serial .. "/"
	replace("core.logger.engine.shim", {
		error = function(_, message) errors[#errors + 1] = message end,
		warn = function() end, info = function() end, debug = function() end,
	})
	replace("core.fs.engine.paths", { shared = function(name) return root .. name:match("[^/]+$") end })
	replace("core.fs.engine.regular_file_reader", { open_source = function(path)
		local name = path:match("[^/]+$")
		local broken = fault.name == name and fault or {}
		if broken.open == "raise" then error("refused") end
		if broken.open == "nil" or files[name] == nil then return nil end
		return {
			read = function()
				if broken.read then error(files[name], 0) end
				return files[name]
			end,
			close = function()
				if broken.close == "raise" then error("io") end
				return broken.close ~= "refused"
			end,
		}
	end })
	package.loaded[MODULE] = nil
	local ok, err = xpcall(function() scenario(require(MODULE), errors) end, debug.traceback)
	restore()
	if not ok then error(err, 0) end
end

--- Every projection of a refused load is empty.
local function refused(Catalogue, errors, message)
	local order, servers, published, discovery, fields, dialect, identities = Catalogue.load({})
	helpers.assert_eq({ order, servers, published, discovery, fields, dialect, identities },
		{ {}, {}, false, {}, {}, {}, {} })
	helpers.assert_eq(errors, { message })
end

local function files(extra)
	local out = { ["local_servers.json"] = LOCAL, ["api_providers.json"] = CLOUD }
	for name, text in pairs(extra or {}) do out[name] = text end
	return out
end

helpers.describe("Local catalogue: unreadable sources", function()
	for _, name in ipairs({ "local_servers.json", "api_providers.json" }) do
		for _, case in ipairs({ { "a refused open", "open", "nil" }, { "a raising open", "open", "raise" },
			{ "a failed read", "read", true }, { "a raising close", "close", "raise" },
			{ "an unacknowledged close", "close", "refused" } }) do
			helpers.it("serversb-catalogue: " .. case[1] .. " of " .. name .. " publishes nothing", function()
				run(files(), { name = name, [case[2]] = case[3] }, function(Catalogue, errors)
					refused(Catalogue, errors, name == "local_servers.json" and UNAVAILABLE or NO_CLOUD)
				end)
			end)
		end
	end

	helpers.it("serversb-catalogue: a cloud file without providers admits no local identity", function()
		for _, text in ipairs({ "{}", '{"providers":3}', "7" }) do
			run(files({ ["api_providers.json"] = text }), {}, function(Catalogue, errors)
				refused(Catalogue, errors, NO_CLOUD)
			end)
		end
	end)
end)

helpers.describe("Local catalogue: admitted rows", function()
	helpers.it("serversb-catalogue: a cloud or registered identity cannot be shadowed", function()
		run(files(), {}, function(Catalogue)
			local order, servers, published = Catalogue.load({ taken = {} })
			helpers.assert_eq(order, { "mine" })
			helpers.assert_eq(servers.taken, nil)
			helpers.assert_eq(servers.cloudy, nil)
			helpers.assert_eq(published, true)
			helpers.assert_eq(Catalogue.load(nil), { "mine", "taken" })
		end)
	end)

	helpers.it("serversb-catalogue: an empty inventory is not published", function()
		run(files({ ["local_servers.json"] = '{"server_order":[],"servers":{}}' }), {}, function(Catalogue)
			local order, _, published = Catalogue.load({})
			helpers.assert_eq(order, {})
			helpers.assert_eq(published, false)
		end)
	end)

	helpers.it("serversb-catalogue: a row without discovery is listed but never probed", function()
		run(files(), {}, function(Catalogue, errors)
			local order, _, _, discovery, fields = Catalogue.load({})
			helpers.assert_eq(order, { "mine", "taken" })
			helpers.assert_not_nil(discovery.mine)
			helpers.assert_eq(discovery.taken, nil)
			helpers.assert_contains(table.concat(errors, "\n"), "that server is never probed")
			helpers.assert_eq(fields, { think = false })
		end)
	end)

	helpers.it("serversb-catalogue: an invalid reasoning dialect leaves an empty one and is reported", function()
		local text = LOCAL:sub(1, -2) .. ',"thinking_dialect":5}'
		run(files({ ["local_servers.json"] = text }), {}, function(Catalogue, errors)
			local _, _, _, _, _, dialect = Catalogue.load({})
			helpers.assert_eq(dialect, {})
			helpers.assert_contains(table.concat(errors, "\n"), "thinking_dialect is invalid")
		end)
	end)
end)
