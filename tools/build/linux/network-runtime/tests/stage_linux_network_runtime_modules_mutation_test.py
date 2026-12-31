"""The AppImage network runtime stager: parsers, custody, closure and admission. Part: modules."""

import json
import re
import unittest
from pathlib import Path
from unittest import mock

from stage_linux_network_runtime_mutation_support import STAGER, Base


class Modules(Base):
    def lua_tree(self):
        files = {
            "luv": self.file("host/lib/luv.so"),
            "lfs": self.file("host/lib/lfs.so"),
            "posix.ctype": self.file("host/lib/posix/ctype.so"),
            "posix": self.file("host/share/posix/init.lua"),
            "lgi.corelgilua51": self.file("host/lib/lgi/corelgilua51.so"),
            "lgi": self.file("host/share/lgi.lua"),
        }
        self.file("host/lib/posix/sys/stat.so")
        self.file("host/share/posix/deep/a.lua")
        self.file("host/share/lgi/a.lua")
        self.file("host/share/lgi/sub/b.lua")
        self.calls, self.copies = [], []

        def run(arguments, **options):
            self.calls.append(arguments)
            if arguments[0] == "pkg-config":
                return f"{self.tmp / 'host/typelib'}\n"
            found = re.search(r'searchpath\("([^"]+)", package\.(\w+)\)', arguments[2])
            if not found:
                return ""
            self.assertEqual(
                found[2], "path" if found[1] in ("posix", "lgi") else "cpath", found[1]
            )
            return str(files[found[1]])

        self.patch("run", run)
        self.patch(
            "copy_unique",
            lambda source, destination, owners: self.copies.append((source, destination)),
        )
        return files

    def test_lua_modules_and_trees(self):
        files = self.lua_tree()
        prefix = self.tmp / "usr"
        sources = STAGER.stage_lua_modules("jit", prefix, {})
        host = self.tmp / "host"
        self.assertEqual(
            sources,
            [
                files["luv"],
                files["lfs"],
                host / "lib/posix/ctype.so",
                host / "lib/posix/sys/stat.so",
            ],
        )
        self.assertEqual(
            {str(d.relative_to(prefix)) for _, d in self.copies},
            {
                "lib/lua/5.1/luv.so",
                "lib/lua/5.1/lfs.so",
                "lib/lua/5.1/posix/ctype.so",
                "lib/lua/5.1/posix/sys/stat.so",
                "share/lua/5.1/posix/init.lua",
                "share/lua/5.1/posix/deep/a.lua",
            },
        )
        probes = [c[2] for c in self.calls[:4]]
        self.assertEqual([c[0] for c in self.calls[:4]], ["jit"] * 4)
        self.assertIn('require("luv")', probes[0])
        self.assertIn("uv.fs_opendir", probes[1])
        self.assertIn('require("lfs")', probes[2])
        self.assertIn('require("posix.sys.stat")', probes[3])
        (host / "share/posix/init.lua").unlink()
        (host / "share/posix/deep/a.lua").unlink()
        with mock.patch.object(
            STAGER,
            "lua_search",
            lambda luajit, name, path: files["posix" if name == "posix" else name],
        ):
            files["posix"] = self.file("host/share/posix/init.txt")
            self.refused(
                "Native luaposix tree absent from the build host.",
                STAGER.stage_lua_modules,
                "jit",
                prefix,
                {},
            )

    def test_lgi_and_fallback_typelibs(self):
        files = self.lua_tree()
        typelibs = [
            "GLib-2.0",
            "GObject-2.0",
            "GModule-2.0",
            "Gio-2.0",
            "GIRepository-2.0",
            "cairo-1.0",
            "fontconfig-2.0",
            "freetype2-2.0",
            "xfixes-4.0",
            "xft-2.0",
            "xlib-2.0",
            "xrandr-1.3",
        ]
        for name in typelibs:
            self.file(f"host/typelib/{name}.typelib")
        prefix = self.tmp / "usr"
        self.assertEqual(STAGER.stage_lgi("jit", prefix, {}), [files["lgi.corelgilua51"]])
        self.assertEqual(
            [str(d.relative_to(prefix)) for _, d in self.copies],
            [
                "lib/lua/5.1/lgi/corelgilua51.so",
                "share/lua/5.1/lgi.lua",
                "share/lua/5.1/lgi/a.lua",
                "share/lua/5.1/lgi/sub/b.lua",
            ]
            + [f"lib/girepository-1.0/{n}.typelib" for n in typelibs],
        )
        self.assertIn('require("lgi")', self.calls[0][2])
        self.assertIn(
            ["pkg-config", "--variable=typelibdir", "gobject-introspection-1.0"], self.calls
        )
        real = STAGER.run
        self.patch("run", lambda a: "relative\n" if a[0] == "pkg-config" else real(a))
        self.refused("Native typelib location refused.", STAGER.stage_lgi, "jit", prefix, {})
        for path in (self.tmp / "host/share/lgi").rglob("*.lua"):
            path.unlink()
        self.refused(
            "Native lgi tree absent from the build host.", STAGER.stage_lgi, "jit", prefix, {}
        )


class Policy(Base):
    def test_reviewed_recipient_list(self):
        data = json.loads(STAGER.RECIPIENT_LIBRARIES.read_text())
        directories, sonames, prefixes, patterns = STAGER.recipient_stack_policy()
        self.assertEqual(directories, tuple(data["never_bundled"]["directories"]))
        self.assertEqual(sonames, {n for g in data["groups"] for n in g.get("sonames", [])})
        self.assertEqual(prefixes, tuple(p for g in data["groups"] for p in g.get("prefixes", [])))
        self.assertEqual([p.pattern for p in patterns], data["never_bundled"]["file_patterns"])
        self.assertTrue(sonames and patterns)

    def test_forbidden_paths(self):
        policy = (("lib/gio",), {"libx.so"}, ("libGL",), [re.compile(r"\.gschema")])
        for path in ("lib/gio", "lib/gio/a", "lib/libx.so", "lib/libGLX.so", "s/a.gschema.xml"):
            self.assertTrue(STAGER.forbidden_staged_path(Path(path), policy), path)
        for path in ("lib/giox", "lib/libx.so.1", "lib/mylibGL"):
            self.assertFalse(STAGER.forbidden_staged_path(Path(path), policy), path)

    def test_refusal_looks_only_inside_the_prefix(self):
        self.patch("recipient_stack_policy", lambda: ((), {"libx.so"}, (), []))
        prefix = self.tmp / "usr"
        STAGER.refuse_recipient_stack(prefix, [self.tmp / "libx.so", prefix / "lib/y.so"])
        self.refused(
            "Recipient GLib stack file staged into the private runtime.",
            STAGER.refuse_recipient_stack,
            prefix,
            [prefix / "lib/libx.so"],
        )


class Identities(Base):
    def test_build_id_note(self):
        identifier = "0123456789abcdef"
        calls = []

        def answer(text):
            def run(arguments, **options):
                calls.append((arguments, options["env"]["LC_ALL"]))
                return text

            self.patch("run", run)
            return STAGER.gnu_build_id(Path("/x"))

        self.assertEqual(answer(f"    Build ID: {identifier}\n"), identifier)
        self.assertEqual(calls[0], (["readelf", "--notes", "--", "/x"], "C"))
        self.assertIsNone(answer("Build ID: 0123456789abcde\n"))
        self.assertIsNone(answer(""))
        self.refused(
            "Native ELF build identity refused.",
            answer,
            f"Build ID: {identifier}\nBuild ID: {identifier}\n",
        )

    def dpkg(self, info, status):
        real = Path

        def fake(path):
            if path == "/var/lib/dpkg/info":
                return real(info)
            if path == "/var/lib/dpkg/status":
                return real(status)
            return real(path)

        with mock.patch.object(STAGER, "Path", fake):
            return STAGER.dpkg_owners()

    def test_dpkg_database(self):
        self.file("info/bash.list", b"/bin/bash\n/usr/share/x\n")
        self.file("info/libz:amd64.list", b"/usr/lib/libz.so\n")
        self.file("info/ghost.list", b"/g\n")
        self.file("info/bash.md5sums", b"/nope\n")
        status = self.file(
            "status",
            b"Package: bash\nVersion: 5\n\nPackage: libz\nArchitecture: amd64\nVersion: 1.3\n\n"
            b"Package: nover\n",
        )
        self.assertEqual(
            self.dpkg(self.tmp / "info", status),
            {
                "/bin/bash": ("bash", "5"),
                "/usr/share/x": ("bash", "5"),
                "/usr/lib/libz.so": ("libz:amd64", "1.3"),
                "/g": ("ghost", None),
            },
        )
        self.assertEqual(self.dpkg(self.tmp / "absent", status), {})
        self.assertEqual(self.dpkg(self.tmp / "info", self.tmp / "absent"), {})

    def test_merged_usr_spellings(self):
        self.assertEqual(
            STAGER.dpkg_spellings(Path("/usr/bin/nothing-here")),
            ["/usr/bin/nothing-here", "/bin/nothing-here"] * 2,
        )
        target = self.file("t")
        link = self.tmp / "l"
        link.symlink_to(target)
        self.assertEqual(
            STAGER.dpkg_spellings(link),
            [str(link), "/usr" + str(link), str(target), "/usr" + str(target)],
        )

    def records(self, luajit_id="ab" * 8, extra=()):
        prefix = self.tmp / "usr"
        owners = {}
        for name, data in (
            ("bin/luajit", b"\x7fELFj"),
            ("lib/z.so", b"\x7fELFz"),
            ("share/a.lua", b"text"),
            *extra,
        ):
            path = self.file("usr/" + name, data)
            owners[path] = {"source": Path("/usr/bin/x-" + path.name)}
        owners[self.file("outside", b"\x7fELF")] = {"source": Path("/o")}
        owners[prefix / "lib/gone.so"] = {"source": Path("/g")}
        self.patch("dpkg_owners", lambda: {"/bin/x-z.so": ("zlib", "1")})
        self.patch("gnu_build_id", lambda path: luajit_id if path.name == "luajit" else None)
        written = []
        self.patch(
            "copy_unique",
            lambda source, destination, o: written.append((source.read_text(), destination)),
        )
        STAGER.write_build_identities(prefix, owners)
        return written

    def test_record_of_every_staged_elf(self):
        ((text, destination),) = self.records()
        self.assertEqual(destination, self.tmp / "usr/share/ergopti/native-build-ids.json")
        record = json.loads(text)
        self.assertEqual(
            record,
            {
                "version": 1,
                "description": "GNU build-id and build-host package of every ELF file of the"
                " private runtime, to symbolise a core dump (debuginfod or the pinned source).",
                "files": [
                    {"path": "bin/luajit", "build_id": "ab" * 8, "package": None, "version": None},
                    {"path": "lib/z.so", "build_id": None, "package": "zlib", "version": "1"},
                ],
            },
        )
        self.assertEqual(text, json.dumps(record, indent=1) + "\n")

    def test_luajit_must_be_identified(self):
        reason = "Bundled luajit carries no GNU build-id."
        self.refused(reason, self.records, None)
        (self.tmp / "usr/bin/luajit").unlink()
        self.patch("dpkg_owners", dict)
        self.refused(reason, STAGER.write_build_identities, self.tmp / "usr", {})


if __name__ == "__main__":
    unittest.main()
