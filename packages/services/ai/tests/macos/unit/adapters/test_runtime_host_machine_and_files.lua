--- tests/unit/ai/adapters/test_runtime_host_machine_and_files.lua

--- ==============================================================================
--- MODULE: Local Runtime Host Machine Facts And Files
--- DESCRIPTION:
--- Pins the processor, version, memory, free space, environment, clock and file
--- operations of the runtime host adapter, including every refused native answer.
--- ==============================================================================

local helpers = require("tests.helpers")

local SCOPE = { "ai.adapters.runtime_host", "core.logger.engine.logger", "core.fs.engine.paths",
	"core.fs.adapters.file_system" }

local function with_host(body)
	helpers.with_stub_scope(SCOPE, function()
		package.loaded["ai.adapters.runtime_host"] = nil
		body(helpers.load_with_stubs("ai.adapters.runtime_host"))
	end)
end

helpers.describe("runtime host machine facts", function()
	helpers.it("names the processor only from a non empty string", function()
		with_host(function(host)
			hs.processInfo = { arch = "arm64" }
			helpers.assert_eq(host.arch(), "arm64")
			hs.processInfo = { arch = "" }
			helpers.assert_nil(host.arch())
			hs.processInfo = { arch = 64 }
			helpers.assert_nil(host.arch())
			hs.processInfo = nil
			helpers.assert_nil(host.arch())
		end)
	end)

	helpers.it("reads the macOS major version and refuses every unusable answer", function()
		with_host(function(host)
			hs.host.operatingSystemVersion = function() return { major = "15", minor = 2 } end
			helpers.assert_eq(host.os_major(), 15)
			hs.host.operatingSystemVersion = function() return "15.2" end
			helpers.assert_nil(host.os_major())
			hs.host.operatingSystemVersion = function() return { major = "x" } end
			helpers.assert_nil(host.os_major())
			hs.host.operatingSystemVersion = function() error("refused") end
			helpers.assert_nil(host.os_major())
			hs.host.operatingSystemVersion = nil
			helpers.assert_nil(host.os_major())
			hs.host = nil
			helpers.assert_nil(host.os_major())
		end)
	end)

	helpers.it("reads the process id and environment variables", function()
		with_host(function(host)
			hs.processInfo = { processID = "4242" }
			helpers.assert_eq(host.pid(), 4242)
			hs.processInfo = nil
			helpers.assert_nil(host.pid())
			local native = os.getenv
			local ok, err = pcall(function()
				os.getenv = function(name)
					if name == "SET" then return "v" end
					if name == "EMPTY" then return "" end
					if name == "RAISE" then error("refused") end
				end
				helpers.assert_eq(host.getenv("SET"), "v")
				helpers.assert_nil(host.getenv("EMPTY"))
				helpers.assert_nil(host.getenv("ABSENT"))
				helpers.assert_nil(host.getenv("RAISE"))
			end)
			os.getenv = native
			assert(ok, err)
		end)
	end)

	helpers.it("reports physical memory in decimal gigabytes", function()
		with_host(function(host)
			hs.host.vmStat = function() return { memSize = 17e9 } end
			helpers.assert_eq(host.memory_gb(), 17)
			hs.host.vmStat = function() return {} end
			helpers.assert_nil(host.memory_gb())
			hs.host.vmStat = function() return "x" end
			helpers.assert_nil(host.memory_gb())
			hs.host.vmStat = function() error("refused") end
			helpers.assert_nil(host.memory_gb())
		end)
	end)
end)

helpers.describe("runtime host disk, logs and root", function()
	helpers.it("takes the free space of the longest mount holding the folder", function()
		with_host(function(host)
			local function volume(gb) return { NSURLVolumeAvailableCapacityKey = gb * 1e9 } end
			local volumes = { ["/"] = volume(1), ["/Volumes/Data/"] = volume(2), ["/Volumes/Data/nest"] = volume(3) }
			hs.fs.volume = { allVolumes = function() return volumes end }
			helpers.assert_eq(host.free_disk_gb("/Users/me"), 1)
			helpers.assert_eq(host.free_disk_gb("/Volumes/Data"), 2)
			helpers.assert_eq(host.free_disk_gb("/Volumes/Data/models"), 2)
			helpers.assert_eq(host.free_disk_gb("/Volumes/Data/nest/x"), 3)
			helpers.assert_eq(host.free_disk_gb("/Volumes/DataX"), 1)
			volumes = { ["/Volumes/Data"] = volume(2) }
			helpers.assert_nil(host.free_disk_gb("/Users/me"))
			volumes = { ["/"] = {} }
			helpers.assert_nil(host.free_disk_gb("/Users/me"))
			hs.fs.volume = { allVolumes = function() return nil end }
			helpers.assert_nil(host.free_disk_gb("/Users/me"))
			hs.fs.volume = { allVolumes = function() error("refused") end }
			helpers.assert_nil(host.free_disk_gb("/Users/me"))
		end)
	end)

	helpers.it("answers the logs folder of the logger and a millisecond clock", function()
		with_host(function(host)
			package.loaded["core.logger.engine.logger"].logs_dir = function() return "/logs/here/" end
			helpers.assert_eq(host.logs_dir(), "/logs/here/")
			hs.timer.absoluteTime = function() return 5000000 end
			helpers.assert_eq(host.now_ms(), 5)
		end)
	end)

	helpers.it("derives the driver root from its own file", function()
		with_host(function(host)
			local root = host.driver_root()
			helpers.assert_true(root ~= nil)
			local own = assert(package.searchpath("ai.adapters.runtime_host", package.path))
			helpers.assert_eq(own:sub(1, #root + 1), root .. "/", "the root holds the driver: " .. root)
			helpers.assert_true(root:sub(-1) ~= "/")
		end)
	end)
end)

helpers.describe("runtime host files", function()
	helpers.it("reads a path kind and swallows a native refusal", function()
		with_host(function(host)
			hs.fs.attributes = function(path, name)
				if path == "/raise" then error("refused") end
				helpers.assert_eq(name, "mode")
				return "directory"
			end
			helpers.assert_eq(host.mode("/d"), "directory")
			helpers.assert_nil(host.mode("/raise"))
		end)
	end)

	helpers.it("creates each missing parent and reports only a real directory", function()
		with_host(function(host)
			local modes, made = { ["/a"] = "directory" }, {}
			hs.fs.attributes = function(path) return modes[path] end
			hs.fs.mkdir = function(path) made[#made + 1] = path; modes[path] = "directory"; return true end
			helpers.assert_eq(host.make_dir("/a/b/c"), true)
			helpers.assert_eq(made, { "/a/b", "/a/b/c" })
			modes["/f"] = "file"
			made = {}
			helpers.assert_eq(host.make_dir("/f"), false)
			helpers.assert_eq(made, {})
			hs.fs.mkdir = function() error("refused") end
			helpers.assert_eq(host.make_dir("/z"), false)
		end)
	end)

	helpers.it("writes a whole file and refuses an unwritable path", function()
		with_host(function(host)
			local path = helpers.temp_dir() .. "/runtime-host-" .. tostring(math.random(1, 1e9))
			helpers.assert_eq(host.write_file(path, "a\0b"), true)
			local file = assert(io.open(path, "rb"))
			helpers.assert_eq(file:read("a"), "a\0b")
			file:close()
			os.remove(path)
			helpers.assert_eq(host.write_file("/nonexistent-dir/x", "a"), false)
		end)
	end)

	helpers.it("delegates reading and shared paths to their owners", function()
		with_host(function(host)
			package.loaded["core.fs.adapters.file_system"] = { read = function(path) return "content of " .. path end }
			package.loaded["core.fs.engine.paths"] = { shared = function(relative) return "/shared/" .. relative end }
			helpers.assert_eq(host.read_file("/p"), "content of /p")
			helpers.assert_eq(host.shared_path("ai/data"), "/shared/ai/data")
		end)
	end)
end)

return true
