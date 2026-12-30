# tools/build/remap-runtime/tests/patch/remap_runtime_patch_digest_mutation_support.py
"""Digests the namespace-patch tests compare against.

RELEASED is computed from the files of the upstream checkout at the pinned
commit; DERIVED from the stages run over those real files; HEADERS from the
checked-in owned headers. PRODUCED is what the reviewed stages emit over the
reduced fixtures. Each file is named by its last folder and file name, joined by a colon.
"""

RELEASED = {
    "console_user_server:components_manager.hpp": "9e7d856e7b5efbfefb855926cd48830c660d2255ac86ed2d837774a6dcf6774d",
    "console_user_server:runtime.h": "aed536dc7a58e9e1091ae047591aa38917ceef27a87dfdfb96113a34e19c9d49",
    "console_user_server:ui_bridge.h": "e1c6f3d5855dff09b30877eea4938b1c03c1f50dccfc233b10284d56a3e9ebc1",
    "ConsoleUserServer:project.yml": "16d44a6b79415b91a095d533d247b7a1898b672e3b02b086d0af0c11bc68947e",
    "src:runtime.cpp": "e6db5905ff0231a8c7bec7f581f922b137fa7f79b25c6114265d6e08beca85c1",
    "swift:KarabinerConsoleUserServerApp.swift": "f807712854907b9db4c9079a6d406c937e12eb6af202f08cdfc1a717d623a5fe",
    "agent:permission_checker.hpp": "560f204958e808637b40cdfd57c05f7be67ea468ea1735e53c4dc4914b4b0d23",
    "daemon:receiver.hpp": "575c7122a9a2448b81637bbfb50925cd3ff07f0613fcc09abbf1143d19de766d",
    "main:agent.hpp": "d9dacbc698493858eae85bc02dcb09e947e48e4fb3bb9f6e6757faa8eb7f72a1",
    "main:daemon.hpp": "192288ef32b69095f128cbc3f42c6d508b4639c0ef90eec960e650c42a32bd70",
    "CoreService:project.yml": "5ddca1a9a891665789d9d38d8265faa5582d43b04f6ebdcebe2149726c38c8e7",
    "cli:project.yml": "03182afff7f5d48c6c7d813a482e12c9e00d089c9cad0e8bc3e07107122d8c6b",
    "share:constants.hpp": "78396544ae00d2cf8d66bb8b959bc54cf6bca506d0985ad1499c5e844a187aa9",
    "share:process_lifecycle_manager.hpp": "3a7f800def33c311e6029887fe18b0874b2d4f89b7e389349038fb6683e474a0",
}

DERIVED = {
    "parent": {
        "src:runtime.cpp": "9dc04f4c7b0848876d940b4cced2cc44deb9d84b7b62ece31611a9615ac62989",
        "ConsoleUserServer:project.yml": "eca70b1ac82ab03871d6acefc85bfec9d09f29c435b1b3d6472f8fa186c0d0cf",
        "CoreService:project.yml": "0f6ff6bd28011fd77c3404d07a19868dd48c71b3353ab3181ce4c35a62731ada",
        "cli:project.yml": "0172415385bfc92ceb6e387031918b9d7b331165a909dce7bc3f3e5fc456caa5",
        "share:process_lifecycle_manager.hpp": "0175d82ed8ec61e2c3372e0003ddac0ac08b4a77f8893650254486a639d69d26",
    },
    "auth": {
        "src:runtime.cpp": "0648f5fc0765465e7f19727b623454fdb8af2d6ba508e0445b2513bcfd93995d",
        "share:process_lifecycle_manager.hpp": "0175d82ed8ec61e2c3372e0003ddac0ac08b4a77f8893650254486a639d69d26",
    },
    "framework": {
        "src:runtime.cpp": "6ac4abf38287e1d3c99db51737e8ed5f98e10ffc20505a6c2f39649c7f66f1b3",
        "share:process_lifecycle_manager.hpp": "0b1b2fc32cbc5c60c132e4cab3439f311de688d3ea11c9a0ed49dd44c40986f7",
    },
}

HEADERS = {
    "share:remap_runtime_identity.hpp": "c80131954487b83c4942611468c28a5d06524f35bcd1b95946ea94da851583c5",
    "share:remap_runtime_parent.hpp": "04bd8cc05fa0eeb104a45ace09743d83f7acb2fe61485a31551187d9f82e4d61",
    "share:remap_runtime_parent_policy.hpp": "813a111b62a1b96d05fc084f9977ae4a7e0d532563dc2ccf09111a743f94cd49",
}

PRODUCED = {
    "namespace": {
        "share:constants.hpp": "5f6f5fb364fe9422e741f3b2a0885fc64033d5b66b22eb2edd767b8242434b3b",
        "main:daemon.hpp": "9d4c19f0cf4a99312095589269ad4d589e7af70e30d0621a0056ded9dde5ec29",
        "CoreService:project.yml": "eef6ad3f2caa1b4fe22fcf4ba90b8352bbdadbe6d8b16ad9d6a17546bf76db2f",
        "ConsoleUserServer:project.yml": "0e57b3706b9c60696305eeef0f315537ae537c8f2998fc70d78e0886f175b2e4",
        "cli:project.yml": "fd0d01c74c694d43361bf89f1b78a98f633d15ee8dd48a36926ab37509ff1948",
    },
    "headless": {
        "console_user_server:components_manager.hpp": "0492596aa14339b4d4c8265caab97299e0027fe3ae573200d4105407cfc05036",
        "console_user_server:ui_bridge.h": "79d623f3f0f384f2964b1d52a868fea170424a69b6790ba58473fc982ccdbceb",
        "ConsoleUserServer:project.yml": "a19e73ba6fb34691173f6e81ec6d2834c7ce2355120db010f9809b704702433f",
        "src:runtime.cpp": "8eb9acd1ae580af800722601a82476c47f8f4063a52f15f753d84201bf5abf7b",
        "swift:KarabinerConsoleUserServerApp.swift": "be5c7156daee4ab25801089da05a3dbf662d04bb3874d98c960451640f1ed56a",
        "agent:permission_checker.hpp": "cd6b6923e3fef4374fa6c62851011e078818699b54944ce46f2f74bf3f1578d2",
        "daemon:receiver.hpp": "bb9dd0a275710281d08a87c90f011e1018c7d4feb630904d1cd6d998143d54fe",
        "main:agent.hpp": "526e6f92a712789b7b66845e76417c4228c46e2097410a27bdaa15395c85d81b",
        "main:daemon.hpp": "76897d095b91a33b1d0e28b83f7b58c53a82648fc0db775d13bb2309232e2cc7",
        "CoreService:project.yml": "eef6ad3f2caa1b4fe22fcf4ba90b8352bbdadbe6d8b16ad9d6a17546bf76db2f",
        "cli:project.yml": "fd0d01c74c694d43361bf89f1b78a98f633d15ee8dd48a36926ab37509ff1948",
        "share:constants.hpp": "94dff16b325ddb92aeb3163e54a015e43179da154c26a9f8ccaa2f4a40bc5c9c",
    },
    "parent": {
        "console_user_server:components_manager.hpp": "cb01bf0076af5c1bdf385957c08b42710e21c498aa00a775af79340bc2f40163",
        "console_user_server:ui_bridge.h": "79d623f3f0f384f2964b1d52a868fea170424a69b6790ba58473fc982ccdbceb",
        "ConsoleUserServer:project.yml": "a19e73ba6fb34691173f6e81ec6d2834c7ce2355120db010f9809b704702433f",
        "src:runtime.cpp": "252dfdd02042efbee4f6278c39ee1d6b89de59e99f300a34a42bfcef380f44a7",
        "swift:KarabinerConsoleUserServerApp.swift": "b12c2874c1c25279e8f7bfaee04d2daa66e26da82481dbba502580ce0a49432c",
        "agent:permission_checker.hpp": "cd6b6923e3fef4374fa6c62851011e078818699b54944ce46f2f74bf3f1578d2",
        "daemon:receiver.hpp": "bb9dd0a275710281d08a87c90f011e1018c7d4feb630904d1cd6d998143d54fe",
        "main:agent.hpp": "526e6f92a712789b7b66845e76417c4228c46e2097410a27bdaa15395c85d81b",
        "main:daemon.hpp": "76897d095b91a33b1d0e28b83f7b58c53a82648fc0db775d13bb2309232e2cc7",
        "CoreService:project.yml": "eef6ad3f2caa1b4fe22fcf4ba90b8352bbdadbe6d8b16ad9d6a17546bf76db2f",
        "cli:project.yml": "fd0d01c74c694d43361bf89f1b78a98f633d15ee8dd48a36926ab37509ff1948",
        "share:constants.hpp": "17d4c5d5aa5b09c8548064b4cabf7475be673b53530610d024d19b859778ae7c",
        "console_user_server:runtime.h": "240bcc2d25744841c8542ef80a847231ad3bb95c116036ec5ae08c2ce1d9c32e",
        "share:remap_runtime_identity.hpp": "c80131954487b83c4942611468c28a5d06524f35bcd1b95946ea94da851583c5",
        "share:remap_runtime_parent.hpp": "04bd8cc05fa0eeb104a45ace09743d83f7acb2fe61485a31551187d9f82e4d61",
        "share:remap_runtime_parent_policy.hpp": "813a111b62a1b96d05fc084f9977ae4a7e0d532563dc2ccf09111a743f94cd49",
    },
    "lifecycle": {
        "console_user_server:components_manager.hpp": "cb01bf0076af5c1bdf385957c08b42710e21c498aa00a775af79340bc2f40163",
        "console_user_server:ui_bridge.h": "79d623f3f0f384f2964b1d52a868fea170424a69b6790ba58473fc982ccdbceb",
        "ConsoleUserServer:project.yml": "a19e73ba6fb34691173f6e81ec6d2834c7ce2355120db010f9809b704702433f",
        "src:runtime.cpp": "252dfdd02042efbee4f6278c39ee1d6b89de59e99f300a34a42bfcef380f44a7",
        "swift:KarabinerConsoleUserServerApp.swift": "b12c2874c1c25279e8f7bfaee04d2daa66e26da82481dbba502580ce0a49432c",
        "agent:permission_checker.hpp": "cd6b6923e3fef4374fa6c62851011e078818699b54944ce46f2f74bf3f1578d2",
        "daemon:receiver.hpp": "bb9dd0a275710281d08a87c90f011e1018c7d4feb630904d1cd6d998143d54fe",
        "main:agent.hpp": "526e6f92a712789b7b66845e76417c4228c46e2097410a27bdaa15395c85d81b",
        "main:daemon.hpp": "76897d095b91a33b1d0e28b83f7b58c53a82648fc0db775d13bb2309232e2cc7",
        "CoreService:project.yml": "eef6ad3f2caa1b4fe22fcf4ba90b8352bbdadbe6d8b16ad9d6a17546bf76db2f",
        "cli:project.yml": "fd0d01c74c694d43361bf89f1b78a98f633d15ee8dd48a36926ab37509ff1948",
        "share:constants.hpp": "17d4c5d5aa5b09c8548064b4cabf7475be673b53530610d024d19b859778ae7c",
        "console_user_server:runtime.h": "240bcc2d25744841c8542ef80a847231ad3bb95c116036ec5ae08c2ce1d9c32e",
        "share:remap_runtime_identity.hpp": "c80131954487b83c4942611468c28a5d06524f35bcd1b95946ea94da851583c5",
        "share:remap_runtime_parent.hpp": "04bd8cc05fa0eeb104a45ace09743d83f7acb2fe61485a31551187d9f82e4d61",
        "share:remap_runtime_parent_policy.hpp": "813a111b62a1b96d05fc084f9977ae4a7e0d532563dc2ccf09111a743f94cd49",
        "share:process_lifecycle_manager.hpp": "0175d82ed8ec61e2c3372e0003ddac0ac08b4a77f8893650254486a639d69d26",
    },
    "auth_runtime": "0648f5fc0765465e7f19727b623454fdb8af2d6ba508e0445b2513bcfd93995d",
    "framework": {
        "src:runtime.cpp": "6ac4abf38287e1d3c99db51737e8ed5f98e10ffc20505a6c2f39649c7f66f1b3",
        "share:process_lifecycle_manager.hpp": "0b1b2fc32cbc5c60c132e4cab3439f311de688d3ea11c9a0ed49dd44c40986f7",
    },
    "cleanup": {
        "share:process_lifecycle_manager.hpp": "ccf251694683737c1d06aafebbe6b62dbf030ca3d9a93fa3e8f8d073c1663586",
        "src:runtime.cpp": "c796d4e8450338fc5194bcb8760320f1a52b9f42940ecfa09b79d3614ba56ce0",
    },
    "links": {
        "ConsoleUserServer:project.yml": "25f96215541ea7e6ed800d0f6e934ad9f79efb7c916cef9426e3aa4d672ae43e",
        "CoreService:project.yml": "c142454453ff6501453f9b142e9a3ed72d65946c7130ace02da198a72691bbae",
        "cli:project.yml": "5aaf9b7ef51c822ea32bc7278ae6d65cc9bd4068335982cb1ac40ea2e2f3b1d6",
    },
}
