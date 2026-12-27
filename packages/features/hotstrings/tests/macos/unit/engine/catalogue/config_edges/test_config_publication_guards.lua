--- tests/unit/hotstrings/engine/catalogue/config_edges/test_config_publication_guards.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, Admission During A Publication
--- DESCRIPTION:
--- What the configuration refuses while its own write is under way, while the
--- override path moved under it, and once a controlled quit holds admission.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.override_config_world")

local eq = helpers.assert_eq
local FILE = "[rolls]\ncolor = \"#000000\"\n"
local REFUSED = "error 'set_override' refused: native override publication recovery retains admission."

local function color(w) return (w.config.get_user_override("rolls") or {}).color end

helpers.describe("hotstrings config: during its own publication", function()
	helpers.it("holds every other change and reports the gate closed", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			local during
			w.write = function(path, content, expected)
				w.write = nil
				during = {
					nested = w.config.set_override("rolls", nil, "color", "#222222"),
					admitted = w.config.common_autocorrection_admitted(),
					snapshot = w.config.scope_snapshot(),
					pending = w.config.publication_pending(),
				}
				return require("tests.support.file_system_write_stub").write_if_unchanged(path, content, expected)
			end
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
			eq(during, { nested = false, admitted = false, pending = true })
			eq(w.logged(REFUSED), 1)
			eq(w.logged("error Override save refused"), 0)
			eq(w.writes, 1)
			eq(w.config.common_autocorrection_admitted(), true)
			eq(color(w), "#111111")
		end)
	end)

	helpers.it("reports the native refusal the adapter announces", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			w.write = function(_, _, _, on_error)
				on_error()
				return false
			end
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("error Conditional override publication reported a native refusal."), 1)
		end)
	end)
end)

helpers.describe("hotstrings config: a publication it cannot settle", function()
	--- A writer that changes the file and then reports failure leaves a debt no
	--- native receipt can release.
	local function write_then_refuse(w)
		w.write = function(path, content)
			local handle = assert(io.open(path, "w"))
			handle:write(content)
			handle:close()
			return false
		end
	end

	helpers.it("keeps refusing changes and reads nothing until it is settled", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			write_then_refuse(w)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.config.has_pending_publication(), true)
			local reads = 0
			w.read = function(path)
				reads = reads + 1
				return require("tests.support.file_system_write_stub").read_with_status(path)
			end
			eq(w.config.set_override("rolls", nil, "color", "#222222"), false)
			eq(w.logged(REFUSED), 1)
			eq(w.writes, 1)
			eq(w.config.reload(), false)
			eq(reads, 0)
			eq(color(w), "#000000")
			eq(w.config.acquire({}), false)
			eq(w.config.capture_terminal_admission(), nil)
		end)
	end)
end)

helpers.describe("hotstrings config: the override path moved", function()
	helpers.it("publishes nothing, keeps its values and writes again once back", function()
		World.with(FILE, function(w)
			local current = w.path
			eq(w.init({ current_override_path = function() return current end }), true)
			current = w.path .. ".elsewhere"
			local reads = 0
			w.read = function(path)
				reads = reads + 1
				return require("tests.support.file_system_write_stub").read_with_status(path)
			end
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.config.reload(), false)
			eq(reads, 0)
			eq(w.writes, 0)
			eq(color(w), "#000000")
			eq(w.config.publication_pending(), false)
			current = w.path
			w.read = nil
			eq(w.config.reload(), true)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
		end)
	end)
end)

helpers.describe("hotstrings config: a controlled quit holds admission", function()
	helpers.it("stops being current once it is aborted", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			local token = w.config.capture_terminal_admission()
			eq(token.current(), true)
			eq(token.abort(), true)
			eq(token.current(), false)
			eq(token.abort(), false)
		end)
	end)
end)
