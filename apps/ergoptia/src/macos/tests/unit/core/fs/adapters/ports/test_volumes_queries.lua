--- tests/unit/core/fs/adapters/ports/test_volumes_queries.lua

--- ==============================================================================
--- MODULE: Volume Queries
--- DESCRIPTION:
--- The volume table and the resolved path decide whether a folder is on a local
--- disk. A native refusal must come back as "unknown", never raise in a watcher.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.fs.memory_world")

local returns = World.assert_returns
local pack = table.pack

--- Loads the adapter over one hs.fs table.
local function with_volumes(fs, scenario)
	helpers.with_stub_scope({ "core.fs.adapters.volumes" }, function()
		scenario(helpers.load_with_stubs("core.fs.adapters.volumes", { fs = fs }))
	end)
end


helpers.describe("Volumes.all_volumes", function()
	helpers.it("returns the native table itself", function()
		local mounted = { ["/"] = { NSURLVolumeIsLocalKey = true } }
		with_volumes({ volume = { allVolumes = function(...)
			helpers.assert_eq(select("#", ...), 0)
			return mounted
		end } }, function(Volumes)
			local result = pack(Volumes.all_volumes())
			helpers.assert_eq({ result.n, rawequal(result[1], mounted) }, { 1, true })
		end)
	end)

	helpers.it("reports a refused or missing volume table", function()
		with_volumes({ volume = { allVolumes = function() error("boom", 0) end } }, function(Volumes)
			returns(pack(Volumes.all_volumes()), nil, "boom")
		end)
		for _, answer in ipairs({ false, "volumes" }) do
			with_volumes({ volume = { allVolumes = function() return answer end } }, function(Volumes)
				returns(pack(Volumes.all_volumes()), nil, "volume table unavailable")
			end)
		end
		with_volumes({}, function(Volumes)
			local volumes, detail = Volumes.all_volumes()
			helpers.assert_eq({ volumes, type(detail) }, { nil, "string" })
		end)
	end)
end)


helpers.describe("Volumes.resolve", function()
	helpers.it("returns only a native path", function()
		local answers = { ["/link"] = "/real", ["/odd"] = 5 }
		with_volumes({ pathToAbsolute = function(path)
			if path == "/raise" then error("/raised", 0) end
			return answers[path]
		end }, function(Volumes)
			returns(pack(Volumes.resolve("/link")), "/real")
			for _, path in ipairs({ "/odd", "/none", "/raise" }) do returns(pack(Volumes.resolve(path)), nil) end
		end)
	end)
end)

return true
