"""The AppImage network runtime stager: parsers, custody, closure and admission. Part: closure."""

import os
import unittest
from pathlib import Path
from unittest import mock

from stage_linux_network_runtime_mutation_support import LDD, STAGER, TRAY, Base


class Dependencies(Base):
    def test_ldd_mappings(self):
        self.assertEqual(STAGER.dependency_paths(LDD), [("libfoo.so.1", "/usr/lib/libfoo.so.1")])

    def test_ldd_refusals(self):
        for line, reason in (
            ("libx.so => not found", "Unresolved native packaging dependency."),
            (
                "x: /lib/libc.so.6: version `GLIBC_2.99' not found (required by x)",
                "Native packaging dependency needs a newer C library than the build host's.",
            ),
            ("statically linked", "Native packaging seed is not dynamically linked."),
            ("not a dynamic executable", "Native packaging seed is not dynamically linked."),
            ("liby => ??", "Unknown native packaging dependency mapping shape."),
            ("garbage", "Unknown native packaging dependency observation."),
        ):
            self.refused(reason, STAGER.dependency_paths, line)

    def test_glibc_and_recipient_names(self):
        for name in (
            "libc.so.6",
            "libm.so.6",
            "libdl.so.2",
            "libpthread.so.0",
            "librt.so.1",
            "libresolv.so.2",
            "libutil.so.1",
            "ld-linux-x86-64.so.2",
        ):
            self.assertTrue(STAGER.external_glibc(name), name)
            self.assertFalse(STAGER.recipient_base(name), name)
        for name in (
            "libglib-2.0.so.0",
            "libgobject-2.0.so.0",
            "libgio-2.0.so.0",
            "libgmodule-2.0.so.0",
            "libstdc++.so.6",
            "libgcc_s.so.1",
        ):
            self.assertTrue(STAGER.recipient_base(name), name)
            self.assertFalse(STAGER.external_glibc(name), name)
        self.assertFalse(STAGER.external_glibc("libz.so.1"))

    def graph(self, edges):
        calls = []

        def run(arguments, **options):
            calls.append(arguments)
            name = Path(arguments[1]).name
            return "".join(f"{dep} => {self.tmp / dep} (0x1)\n" for dep in edges.get(name, []))

        self.patch("run", run)
        for name in set(edges) | {d for deps in edges.values() for d in deps}:
            self.file(name, name.encode())
        return calls

    def test_recipient_closure_of_glib(self):
        calls = self.graph(
            {
                "seed": ["libgio-2.0.so.0", "libz.so.1", "libc.so.6"],
                "seed2": ["libgio-2.0.so.0"],
                "libgio-2.0.so.0": ["libmount.so.1", "libc.so.6"],
            }
        )
        names = STAGER.recipient_dependencies([self.tmp / "seed", self.tmp / "seed2"])
        self.assertEqual(names, {"libgio-2.0.so.0", "libmount.so.1"})
        self.assertEqual(sum(Path(c[1]).name == "libgio-2.0.so.0" for c in calls), 1)
        self.assertEqual(calls[0][0], "ldd")

    def test_elf_closure_skips_recipient_and_separates_sqlite(self):
        self.graph(
            {
                "seed": ["liba.so", "libc.so.6", "libreadline.so.8", "libshared.so", "libsys.so"],
                "liba.so": ["libb.so", "liba.so"],
                "libb.so": [],
            }
        )
        self.patch("recipient_dependencies", lambda seeds: {"libshared.so"})
        self.patch("recipient_stack_policy", lambda: (None, {"libsys.so"}, None, None))
        copied = []
        self.patch("copy_unique", lambda source, destination, owners: copied.append(destination))
        library = self.tmp / "usr/lib"
        STAGER.copy_elf_closure([self.tmp / "seed"], library, {})
        self.assertEqual(
            sorted(copied),
            sorted(
                [
                    library / "liba.so",
                    library / "liba.so",
                    library / "libb.so",
                    self.tmp / "usr/lib/sqlite3/libreadline.so.8",
                ]
            ),
        )

    def test_elf_closure_bound(self):
        chain = {f"n{i}": [f"n{i + 1}"] for i in range(255)}
        chain["n255"] = []
        self.graph(chain)
        self.patch("recipient_dependencies", lambda seeds: set())
        self.patch("recipient_stack_policy", lambda: (None, set(), None, None))
        self.patch("copy_unique", lambda *a: None)
        STAGER.copy_elf_closure([self.tmp / "n0"], self.tmp / "lib", {})
        self.file("n256")
        self.graph({**chain, "n255": ["n256"]})
        self.refused(
            "Native packaging dependency bound exceeded.",
            STAGER.copy_elf_closure,
            [self.tmp / "n0"],
            self.tmp / "lib",
            {},
        )

    def test_runpaths(self):
        prefix = Path("/p/usr")
        self.assertEqual(STAGER.private_runpath(prefix / "lib/a.so", prefix / "lib"), "$ORIGIN")
        self.assertEqual(STAGER.private_runpath(prefix / "bin/a", prefix / "lib"), "$ORIGIN/../lib")
        calls = []
        self.patch("run", lambda arguments: calls.append(arguments))
        owners = [
            prefix / "bin/sqlite3",
            prefix / "bin/curl",
            prefix / "lib/lua/5.1/luv.so",
            prefix / "lib/tray/libt.so.1",
            prefix / "lib/sqlite3/libreadline.so.8",
            prefix / "share/a.lua",
            prefix / "share/a.sorted",
        ]
        STAGER.set_private_runpaths(prefix, dict.fromkeys(owners))
        self.assertEqual(
            {arguments[3]: arguments[2] for arguments in calls},
            {
                str(prefix / "bin/sqlite3"): "$ORIGIN/../lib/sqlite3:$ORIGIN/../lib",
                str(prefix / "bin/curl"): "$ORIGIN/../lib",
                str(prefix / "lib/lua/5.1/luv.so"): "$ORIGIN/../..",
                str(prefix / "lib/tray/libt.so.1"): "$ORIGIN",
                str(prefix / "lib/sqlite3/libreadline.so.8"): "$ORIGIN/..",
            },
        )
        self.assertEqual(calls[0][:2], ["patchelf", "--set-rpath"])
        self.assertEqual(len(calls), 5)


class Sources(Base):
    def test_tray_libraries_come_from_the_dynamic_linker(self):
        for name in TRAY:
            self.file(name)
        root = self.tmp / TRAY[0]
        listing = f"\t{TRAY[0]} (libc6,x86-64) => {root}\n\t{TRAY[0]} (libc6) => /lib32/x\n"
        ldd = "".join(f"{n} => {self.tmp / n} (0x1)\n" for n in TRAY[1:]) + (
            "libgtk-3.so.0 => /usr/lib/gtk (0x2)\n"
        )
        calls = []

        def run(arguments, **options):
            calls.append((arguments, options))
            return listing if arguments[0] == "ldconfig" else ldd

        self.patch("run", run)
        self.assertEqual(STAGER.tray_sources(), {n: self.tmp / n for n in TRAY})
        self.assertEqual(calls[0][0], ["ldconfig", "-p"])
        self.assertEqual(calls[0][1]["env"]["LC_ALL"], "C")
        self.assertEqual(calls[0][1]["env"].get("PATH"), os.environ.get("PATH"))
        self.assertEqual(calls[1][0], ["ldd", str(root)])
        for bad in ("", listing + listing):
            self.patch("run", lambda arguments, bad=bad, **o: bad)
            self.refused("Tray library absent from the build host.", STAGER.tray_sources)
        ldd = ""
        self.patch("run", run)
        self.refused("Tray library closure differs from the reviewed list.", STAGER.tray_sources)

    def catalogue(self, **changes):
        descriptor = {"soname": "libcrypto.so.3", "portable_dlopen_roots": ["libcrypto.so.3"]}
        descriptor.update(changes)
        return {"archive_digest_runtime": descriptor}

    def test_openssl_root_from_build_metadata(self):
        library = self.file("libcrypto.so.3")
        calls = []
        answers = {
            "pkg-config": f" {self.tmp}\n",
            "readelf": " 0x0e (SONAME)  Library soname: [libcrypto.so.3]\n",
        }

        def run(arguments, **options):
            calls.append((arguments, options.get("env", {}).get("LC_ALL")))
            return answers[arguments[0]]

        self.patch("run", run)
        self.assertEqual(STAGER.explicit_digest_sources(self.catalogue()), [library])
        self.assertEqual(
            calls,
            [
                (["pkg-config", "--variable=libdir", "libcrypto"], None),
                (["readelf", "--dynamic", "--", str(library)], "C"),
            ],
        )
        for observed in ("", answers["readelf"] * 2, "(SONAME) Library soname: [libcrypto.so.1]"):
            answers["readelf"] = observed
            self.refused(
                "Actual OpenSSL ELF SONAME refused.",
                STAGER.explicit_digest_sources,
                self.catalogue(),
            )
        answers["pkg-config"] = "lib\n"
        self.refused(
            "Actual OpenSSL build library directory unavailable.",
            STAGER.explicit_digest_sources,
            self.catalogue(),
        )

    def test_openssl_descriptor(self):
        self.patch("run", mock.Mock(side_effect=AssertionError("not reached")))
        for catalogue in (
            {},
            {"archive_digest_runtime": []},
            self.catalogue(soname="libcrypto.so.1"),
            self.catalogue(portable_dlopen_roots=[]),
        ):
            self.refused(
                "Explicit OpenSSL3 staging descriptor unavailable.",
                STAGER.explicit_digest_sources,
                catalogue,
            )

    def test_lua_search(self):
        module = self.file("m.so")
        calls = []
        self.patch("run", lambda arguments: calls.append(arguments) or str(module))
        self.assertEqual(STAGER.lua_search("jit", "luv", "cpath"), module)
        self.assertEqual(
            calls, [["jit", "-e", 'io.write(assert(package.searchpath("luv", package.cpath)))']]
        )
        self.patch("run", lambda arguments: "m.so")
        self.refused("Native Lua module location refused.", STAGER.lua_search, "j", "a", "path")
        self.patch("run", lambda arguments: str(self.tmp))
        self.refused("Native packaging source refused.", STAGER.lua_search, "j", "a", "path")


if __name__ == "__main__":
    unittest.main()
