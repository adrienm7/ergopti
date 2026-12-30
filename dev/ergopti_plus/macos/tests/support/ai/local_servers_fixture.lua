--- tests/support/ai/local_servers_fixture.lua

--- ==============================================================================
--- MODULE: Local Servers Fixture
--- DESCRIPTION:
--- Loads ai/engine/local_servers/local_servers.lua over a chosen catalogue
--- text, a controlled clock and a recording log. The shared policies (auth,
--- discovery, ports, fingerprint) stay the real ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local Fixture = {}

--- One valid catalogue row.
--- @param address string
--- @param extra table|nil Fields merged over the row.
function Fixture.row(address, extra)
	local row = { label = "Server", base_url = address, auth = "optional",
		discovery = { process_names = { "srv" } } }
	for key, value in pairs(extra or {}) do row[key] = value end
	return row
end

--- Two servers on their own addresses.
function Fixture.catalogue()
	return { server_order = { "alpha", "beta" }, servers = {
		alpha = Fixture.row("http://127.0.0.1:8001/v1"), beta = Fixture.row("http://127.0.0.1:8002/v1"),
	} }
end

--- Runs a scenario over a fresh module.
--- @param options table { raw, status, path, catalogue, decode }
--- @param scenario function Receives (Servers, world).
function Fixture.run(options, scenario)
	helpers.with_fresh_modules({ "ai.engine.local_servers.local_servers", "core.logger.engine.logger",
		"core.fs.engine.paths", "core.fs.adapters.file_system", "core.fs.adapters.json_codec",
		"core.events.timer_scheduler" }, function()
		local world = { logs = {}, now = 1000 }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "warn", "error" }) do
			logger[level] = function(tag, template, ...)
				world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(template, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		local raw = options.raw
		if raw == nil then raw = Json.encode(options.catalogue or Fixture.catalogue()) end
		local path = options.path
		if path == nil then path = "/shared/local_servers.json" end
		-- Only the catalogue's path is chosen: the timings keep the real tree
		package.loaded["core.fs.engine.paths"] = setmetatable({ shared_llm_path = function(name)
			assert(name == "local_servers.json", name)
			return path or nil
		end }, { __index = require("core.fs.engine.paths") })
		package.loaded["core.fs.adapters.file_system"] = { read_with_status = function(asked)
			assert(asked == path, asked)
			return raw, options.status or "ok"
		end }
		package.loaded["core.fs.adapters.json_codec"] = { decode = options.decode or Json.decode }
		package.loaded["core.events.timer_scheduler"] = { now = function() return world.now end }

		--- @return number count Log lines of this level holding the needle.
		function world.logged(level, needle)
			local count = 0
			for _, line in ipairs(world.logs) do
				if line.level == level and line.text:find(needle, 1, true) then count = count + 1 end
			end
			return count
		end

		scenario(require("ai.engine.local_servers.local_servers"), world)
	end)
end

--- Sweeps the given targets, answering each with its configured response.
--- @param Servers table
--- @param answers table Server id -> { url, response }.
function Fixture.sweep(Servers, answers)
	local targets = {}
	for _, id in ipairs(Servers.view_order()) do
		if answers[id] then targets[#targets + 1] = { id = id, base_url = answers[id][1] } end
	end
	return Servers.sweep(targets, function(target, settle)
		settle(answers[target.id][2])
		return true
	end)
end

--- An HTTP answer listing one model, as the adapter delivers it.
function Fixture.listing(model, extra)
	local entry = { id = model }
	for key, value in pairs(extra or {}) do entry[key] = value end
	return { ok = true, status = 200, body = Json.encode({ data = { entry } }) }
end

return Fixture
