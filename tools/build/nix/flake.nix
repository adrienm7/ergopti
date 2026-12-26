{
  # tools/build/nix/flake.nix
  #
  # NixOS and Home Manager modules for the Ergopti+ Linux daemon.
  #
  # WHY A FLAKE AND NOT install.sh:
  # install.sh writes to /etc/udev/rules.d, /etc/modules-load.d and
  # ~/.local/bin, adds the user to two groups, and assumes /usr/bin/env bash
  # resolves. None of that is how a NixOS machine is configured — the store is
  # read-only, groups and udev rules are declared rather than mutated, and a
  # `curl | sh` installer aimed at /usr is simply inapplicable. Telling a NixOS
  # user to run it anyway produces a machine that half-works until the next
  # rebuild reverts it.
  #
  # WHAT THE TWO MODULES SPLIT:
  #   nixosModules.ergopti      — the parts that need root and are system state:
  #                               the uinput group, the udev rule, the kernel
  #                               module. Mirrors what services.kanata declares.
  #   homeManagerModules.ergopti — the parts that are the user's: the daemon
  #                               itself, its systemd --user unit, its config.
  # Splitting them is not tidiness. A user without root can still take the
  # second half on a machine whose administrator has applied the first.

  description = "Ergopti+ — hotstring engine, keystroke metrics and keyboard remapping";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs, ... }:
    let
      forAllSystems = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ];
    in
    {
      # ── The daemon itself ─────────────────────────────────────────────────
      packages = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          runtimeLuaJIT = pkgs.luajit.withPackages (lua: [ lua.luv ]);
        in {
          default = self.packages.${system}.ergopti;

          ergopti = pkgs.stdenv.mkDerivation {
            pname = "ergopti-plus";
            version = "dev";
            src = ../../..;

            nativeBuildInputs = [ pkgs.makeWrapper pkgs.wrapGAppsHook3 ];
            buildInputs = [ runtimeLuaJIT pkgs.at-spi2-core pkgs.gtk3 pkgs.glib-networking pkgs.gsettings-desktop-schemas pkgs.dconf ];
            dontWrapGApps = true;

            # stdenv supplies the compiler for this derivation's target. A
            # stdenvNoCC or host-built private fixture cannot provide this ELF.
            buildPhase = ''
              runHook preBuild
              bash tools/build/linux/build-linux-native-output.sh
              runHook postBuild
            '';

            installPhase = ''
              runHook preInstall

              mkdir -p $out/lib/ergopti
              cp -r apps/ergoptia/src/linux/. $out/lib/ergopti/
              install -Dm755 build/linux/linux/bin/libergopti_archive_publication.so \
                $out/lib/ergopti/bin/libergopti_archive_publication.so
              mkdir -p $out/lib/ergopti/_shared
              cp -r apps/ergoptia/src/_shared/. $out/lib/ergopti/_shared/
              # The layout registry below the driver root, where the packages
              # carry it (layouts/engine/registry/registry.lua bundled_dir): the
              # Ergopti extension inside it supplies SFB reduction, rolls and
              # the magic key's repeat corrections.
              mkdir -p $out/lib/ergopti/packages/layout/layouts/catalog/common
              cp -r packages/layout/layouts/catalog/common/. $out/lib/ergopti/packages/layout/layouts/catalog/common/
              # The app downloads this layout: its licence refuses commercial use.
              rm -r $out/lib/ergopti/packages/layout/layouts/catalog/common/optimot

              # The shared tree is a SIBLING of the driver at runtime and the
              # daemon resolves it that way, so the layout above is part of the
              # contract rather than a convenience.
              mkdir -p $out/bin
              makeWrapper ${runtimeLuaJIT}/bin/luajit $out/bin/ergoptia \
                --add-flags "$out/lib/ergopti/ergopti_hotstrings.lua" \
                --set LUA_PATH "$out/lib/ergopti/?.lua;$out/lib/ergopti/?/init.lua;$out/lib/ergopti/_shared/?.lua;$out/lib/ergopti/_shared/?/init.lua;;" \
                --prefix PATH : ${nixpkgs.lib.makeBinPath (with pkgs; [
                  xclip wl-clipboard xdotool wmctrl libxkbcommon libnotify curl xdg-utils
                  # Metrics must not borrow key derivation, SQLite or directory
                  # creation commands from the user's optional login profile.
                  openssl sqlite coreutils
                  # secret-tool: remote API keys live in the desktop secret service.
                  libsecret
                ])} \
                --prefix LD_LIBRARY_PATH : ${nixpkgs.lib.makeLibraryPath (with pkgs; [
                  # BEGIN GENERATED LINUX NATIVE REQUIREMENTS
                  libayatana-appindicator gtk3 glib libxkbcommon at-spi2-core glib-networking libproxy duktape dconf openssl xorg.libX11
                  # END GENERATED LINUX NATIVE REQUIREMENTS
                ])}

              runHook postInstall
            '';

            # wrap-gapps collects schemas in preFixup, after installPhase.
            # Apply the completed owned environment to this single entry point.
            postFixup = ''
              wrapGApp "$out/bin/ergoptia"
              # The command up to 1.2.x, an alias.
              ln -s ergoptia "$out/bin/ergopti-hotstrings"
            '';

            meta = with nixpkgs.lib; {
              description = "Ergonomic keyboard optimizer with a hotstring engine";
              platforms = platforms.linux;
              license = licenses.mit;
            };
          };
        });

      # ── System state: what needs root ─────────────────────────────────────
      nixosModules.ergopti = { config, lib, pkgs, ... }:
        let cfg = config.services.ergopti;
        in {
          options.services.ergopti = {
            enable = lib.mkEnableOption "Ergopti+ input device permissions";

            users = lib.mkOption {
              type = lib.types.listOf lib.types.str;
              default = [ ];
              description = ''
                Users granted access to the input devices.

                Being in the `input` group means being able to read EVERY
                keystroke on the seat, including passwords typed into any
                application. That is what a hotstring engine requires, and it is
                what kanata, keyd and xremap require too — but it is stated here
                rather than granted quietly.

                `uaccess` is deliberately NOT used: systemd's own udev guidance
                forbids it for input devices, because it would make unprivileged
                keylogging trivial on any seat.
              '';
            };
          };

          config = lib.mkIf cfg.enable {
            users.groups.uinput = { };

            users.users = lib.genAttrs cfg.users (_: {
              extraGroups = [ "input" "uinput" ];
            });

            # The module must be loaded for /dev/uinput to exist at all; the
            # rule below matches nothing until it is.
            boot.kernelModules = [ "uinput" ];

            services.udev.extraRules = ''
              KERNEL=="uinput", MODE="0660", GROUP="uinput", OPTIONS+="static_node=uinput"
            '';
          };
        };

      # ── User state: the daemon and its unit ───────────────────────────────
      homeManagerModules.ergopti = { config, lib, pkgs, ... }:
        let cfg = config.services.ergopti;
        in {
          options.services.ergopti = {
            enable = lib.mkEnableOption "Ergopti+ hotstring daemon";

            package = lib.mkOption {
              type = lib.types.package;
              default = self.packages.${pkgs.system}.ergopti;
              description = "The daemon package to run.";
            };

            tray = lib.mkOption {
              type = lib.types.bool;
              default = true;
              description = ''
                Show the tray icon. Needs a StatusNotifierItem host: KDE, XFCE,
                LXQt, COSMIC and most wlroots panels have one natively; GNOME
                needs the AppIndicator extension, which is not something this
                module can install for you.
              '';
            };
          };

          config = lib.mkIf cfg.enable {
            home.packages = [ cfg.package ];

            systemd.user.services.ergoptia = {
              Unit = {
                Description = "Ergoptia — expansion de texte et métriques clavier";
                # PartOf as well as After: without it the daemon outlives the
                # session it probed at startup, and logging back in under the
                # other display server finds it holding a stale answer.
                After = [ "graphical-session.target" ];
                PartOf = [ "graphical-session.target" ];
              };

              Service = {
                Type = "simple";
                ExecStart = "${cfg.package}/bin/ergoptia"
                  + lib.optionalString cfg.tray " --tray";
                Restart = "on-failure";
                RestartSec = 3;
                # No Environment=DISPLAY. The daemon probes the session at
                # runtime; a pinned value is wrong on a second seat and under
                # Wayland, and breaks the switch this unit exists to survive.
              };

              Install.WantedBy = [ "graphical-session.target" ];
            };
          };
        };
    };
}
