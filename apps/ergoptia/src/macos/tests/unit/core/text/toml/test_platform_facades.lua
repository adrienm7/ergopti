--- tests/unit/core/text/toml/test_platform_facades.lua

--- ==============================================================================
--- MODULE: macOS TOML Reader and Writer Facades
--- DESCRIPTION:
--- The reader times each parse and returns the shared reader's two results; the
--- writer passes each entry point's publication rules (create only, expected
--- source, preserved source) to the shared writer. A wrong flag overwrites a
--- file the user changed.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "core.text.engine.toml.reader", "core.text.engine.toml.writer",
	"core.text.engine.toml_codec.reader", "core.text.engine.toml_codec.writer",
	"core.fs.adapters.file_system", "metrics.engine.perf.phase_stats" }

helpers.describe("toml reader facade", function()
	helpers.it("times one parse and returns both results", function()
		helpers.with_fresh_modules(MODULES, function()
			local log, document = {}, {}
			local shared = {
				parse = function(path) log[#log + 1] = { "parse", path }; return document, "committed" end,
				other = function() end,
			}
			package.loaded["core.text.engine.toml_codec.reader"] = shared
			package.loaded["metrics.engine.perf.phase_stats"] = {
				now = function() log[#log + 1] = { "now" }; return 5 end,
				stop = function(phase, started) log[#log + 1] = { "stop", phase, started } end,
			}
			local reader = require("core.text.engine.toml.reader")
			local parsed, committed = reader.parse("/a.toml")
			helpers.assert_true(rawequal(parsed, document))
			helpers.assert_eq(committed, "committed")
			helpers.assert_eq(log, { { "now" }, { "parse", "/a.toml" }, { "stop", "toml.parse", 5 } })
			helpers.assert_true(rawequal(reader.other, shared.other))
		end)
	end)
end)

helpers.describe("toml writer facade", function()
	helpers.it("passes each entry point's rules and results through", function()
		helpers.with_fresh_modules(MODULES, function()
			local got
			local file_system, data, updates = {}, {}, {}
			package.loaded["core.fs.adapters.file_system"] = file_system
			package.loaded["core.text.engine.toml_codec.writer"] = {
				write = function(...) got = table.pack(...); return false, "why" end,
				batch_write = function(...) got = table.pack(...); return true, "receipt" end,
			}
			local writer = require("core.text.engine.toml.writer")
			local function expect(want, results, ...)
				local returned = table.pack(...)
				helpers.assert_eq(returned, { n = 2, results[1], results[2] })
				helpers.assert_eq(got.n, want.n)
				for index = 1, want.n do
					helpers.assert_true(rawequal(got[index], want[index]), "argument " .. index)
				end
			end
			expect(table.pack("p", data, file_system), { false, "why" }, writer.write("p", data))
			expect(table.pack("p", data, file_system, false, "old", true), { false, "why" },
				writer.write_if_unchanged("p", data, "old"))
			expect(table.pack("p", data, file_system, true), { false, "why" }, writer.create_if_absent("p", data))
			expect(table.pack("p", updates, file_system, "old"), { true, "receipt" },
				writer.batch_write("p", updates, "old"))
		end)
	end)
end)

return true
