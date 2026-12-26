--- tests/unit/ai/engine/local_servers/test_policy_files_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Policy Files
--- DESCRIPTION:
--- What the inference policy and the local catalogue report and refuse when a
--- packaged file is damaged, collides with a cloud id or fails to close.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.ai.engine.module_doubles")

local INFERENCE = "ai.engine.local_servers.inference"
local CATALOGUE = "ai.engine.local_servers.catalogue"

--- A logger double keeping the level, tag and formatted text of every line.
local function logger(lines)
	return setmetatable({}, { __index = function(_, level)
		return function(tag, message, ...)
			lines[#lines + 1] = { level = level, tag = tag,
				text = select("#", ...) > 0 and message:format(...) or message }
		end
	end })
end

--- Loads one subject over doubles, runs the scenario and restores.
local function over(subject, replaced, scenario)
	local doubles = Doubles.new(subject)
	for name, value in pairs(replaced) do doubles.replace(name, value) end
	local previous = package.loaded[subject]
	package.loaded[subject] = nil
	local ok, failure = pcall(function() scenario(require(subject)) end)
	doubles.restore()
	package.loaded[subject] = previous
	if not ok then error(failure, 0) end
end





-- =====================================
-- =====================================
-- ======= 1/ Inference policy =========
-- =====================================
-- =====================================

--- Runs a scenario over an inference.json holding `text`.
local function policy(text, scenario)
	local lines = {}
	over(INFERENCE, {
		["core.logger.engine.shim"] = logger(lines),
		["core.text.engine.toml_codec.writer"] = { read_classified = function() return text, "ok" end },
	}, function(Inference) scenario(Inference, lines) end)
end

helpers.describe("inference policy refusals", function()
	helpers.it("names a damaged file without a source position", function()
		policy("[]", function(Inference)
			local failure = helpers.assert_throws(function() Inference.candidates() end)
			helpers.assert_eq(tostring(failure):find("inference.json is missing or malformed: ", 1, true), 1)
		end)
	end)

	helpers.it("names the missing number", function()
		policy('{"diversity_temperature":{},"retry":{"max_multiplier":"many"}}', function(Inference)
			local failure = helpers.assert_throws(function() Inference.max_attempts(2) end)
			helpers.assert_eq(tostring(failure), "inference.json retry.max_multiplier is not a number")
		end)
	end)

	helpers.it("reports a forgotten cache under its own name", function()
		policy("{}", function(Inference, lines)
			Inference._reset_for_test()
			helpers.assert_eq(lines, { { level = "debug", tag = INFERENCE, text = "Inference policy cache cleared." } })
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Local catalogue ==========
-- =====================================
-- =====================================

local function row(port)
	return { label = "Row", auth = "optional", base_url = "http://127.0.0.1:" .. port .. "/v1" }
end

--- Runs a scenario over a local and a cloud catalogue served by doubles.
--- @param close function The answer of each source's close.
local function catalogue(root, cloud, close, scenario)
	local lines, decoded = {}, { ["local"] = root, cloud = cloud }
	over(CATALOGUE, {
		["core.logger.engine.shim"] = logger(lines),
		["core.text.engine.json"] = { decode_shared = function(_, raw) return decoded[raw] end },
		["core.fs.engine.regular_file_reader"] = { open_source = function(path)
			local name = path:find("local_servers.json", 1, true) and "local" or "cloud"
			return { read = function() return name end, close = close }
		end },
	}, function(Catalogue) scenario(Catalogue, lines) end)
end

local function closes() return true end

helpers.describe("local catalogue identities", function()
	helpers.it("admits no local server under a cloud or an occupied id", function()
		local root = { server_order = { "cloudy", "taken", "free" },
			servers = { cloudy = row(1), taken = row(2), free = row(3) } }
		catalogue(root, { providers = { cloudy = {} } }, closes, function(Catalogue)
			local order, servers = Catalogue.load({ taken = {} })
			helpers.assert_eq(order, { "free" })
			helpers.assert_eq(servers.cloudy, nil)
			helpers.assert_eq(servers.taken, nil)
		end)
	end)

	helpers.it("reports a fingerprint that decides nothing", function()
		local root = { server_order = { "alone" }, servers = { alone = row(1) } }
		root.servers.alone.fingerprint = { model_field = "owned_by", equals = "x" }
		catalogue(root, { providers = {} }, closes, function(Catalogue, lines)
			helpers.assert_eq(Catalogue.load({}), { "alone" })
			local reported = 0
			for _, line in ipairs(lines) do
				if line.text:find("that row is not fingerprinted", 1, true) then
					helpers.assert_eq(line.level, "error")
					helpers.assert_contains(line.text, "alone.fingerprint is declared on an address no other row shares")
					reported = reported + 1
				end
			end
			helpers.assert_eq(reported, 1)
		end)
	end)

	helpers.it("refuses a source whose close raises, whatever it raises", function()
		local root = { server_order = { "free" }, servers = { free = row(1) } }
		catalogue(root, { providers = {} }, function() error(true) end, function(Catalogue)
			local order, _, published = Catalogue.load({})
			helpers.assert_eq(order, {})
			helpers.assert_eq(published, false)
		end)
	end)
end)
