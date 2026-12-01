{
  description = "Poca — a thin CEF window for localhost development";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/6201e203d09599479a3b3450ed24fa81537ebc4e";

  outputs = { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };

      # The CEF distribution is the one CMakeLists.txt names (POCA_CEF_DIST), so that a build with Nix
      # and one without are against the same CEF. Changing POCA_CEF_DIST changes the url below; the
      # hash then fails and has to be given anew (nix store prefetch-file <url>).
      lib = pkgs.lib;
      cefDist =
        let
          lines = lib.splitString "\n" (builtins.readFile ./CMakeLists.txt);
          found = lib.findFirst (l: builtins.match ''set\(POCA_CEF_DIST "[^"]+"\)'' l != null)
            (throw "flake.nix: POCA_CEF_DIST not found in CMakeLists.txt") lines;
        in
        builtins.head (builtins.match ''set\(POCA_CEF_DIST "([^"]+)"\)'' found);
      cefVersion = builtins.head (builtins.match "cef_binary_([^+]+)\\+.*" cefDist);

      # The minimal archive is enough: it has cmake/, include/, libcef_dll/ (the wrapper Poca builds),
      # Release/ and Resources/, but not Debug/ and tests/ (about 2 GB less than the standard one).
      # nixpkgs' installPhase patches Release/libEGL.so and Release/libGLESv2.so, which CEF 152 no longer
      # ships: a file that is not there is skipped.
      cefBinary = pkgs.cef-binary.overrideAttrs (old: {
        version = cefVersion;
        src = pkgs.fetchurl {
          url = "https://cef-builds.spotifycdn.com/${cefDist}_minimal.tar.bz2";
          hash = "sha256-Jc+MlVMgYP2iLC+F3i5xug4BZtNE5nQeAGKTVlPvqU8=";
        };
        preInstall = (old.preInstall or "") + ''
          patchelf_present() {
            local f="''${!#}"
            if [ -e "$f" ]; then patchelf "$@"; else echo "cef-binary: no $f, not patched"; fi
          }
        '';
        installPhase = builtins.replaceStrings [ "patchelf " ] [ "patchelf_present " ] old.installPhase;
      });

      # Chromium reaches the input method (fcitx5, IBus) through GTK 3's IM modules. libcef.so loads
      # nixpkgs' GTK 3, which ships no fcitx5 or IBus module and does not look in the system's
      # /usr/lib/gtk-3.0; without one, GTK falls back to XIM (XMODIFIERS=@im=fcitx), where Chromium
      # shows nothing while a word is being composed: the caret stays put, the text appears only on
      # commit, and keys can land out of order. So the package carries its own module list: GTK's
      # own modules plus nixpkgs' fcitx5-gtk, which talks to the running daemon over D-Bus (the
      # system's daemon, whatever its distribution). The GTK here must be the one libcef.so loads
      # (its RUNPATH), so the modules and the cache are of the same GTK. IBus is not covered: its
      # module would bring nixpkgs' IBus with GStreamer, FFmpeg and systemd (about 750 MB more),
      # so under IBus Poca stays on XIM. The comment lines are dropped, as they name gtk3.dev.
      # fcitx5-gtk without its GTK 4 module: that one alone brings GTK 4 and, through it,
      # GStreamer, PipeWire and systemd (about 500 MB). Poca needs the GTK 3 module only.
      fcitx5Gtk3 = pkgs.fcitx5-gtk.overrideAttrs (old: {
        cmakeFlags = (old.cmakeFlags or [ ]) ++ [ "-DENABLE_GTK4_IM_MODULE=off" ];
        buildInputs = builtins.filter (p: p != pkgs.gtk4) old.buildInputs;
      });
      imModules = pkgs.runCommand "poca-gtk3-immodules" { } ''
        mkdir -p "$out"
        GTK_PATH= ${pkgs.gtk3.dev}/bin/gtk-query-immodules-3.0 \
          ${pkgs.gtk3}/lib/gtk-3.0/3.0.0/immodules/*.so \
          ${fcitx5Gtk3}/lib/gtk-3.0/3.0.0/immodules/im-fcitx5.so \
          | grep -v '^#' > "$out/immodules.cache"
        grep -q '"fcitx5"' "$out/immodules.cache"
      '';

      poca = pkgs.stdenv.mkDerivation {
        pname = "poca";
        version = "0.1.0";
        src = self;

        nativeBuildInputs = [ pkgs.cmake ];
        buildInputs = [ cefBinary pkgs.libX11 pkgs.xorgproto ];

        cmakeFlags = [
          "-DCEF_ROOT=${cefBinary}"
          "-DCMAKE_BUILD_TYPE=Release"
        ];

        # Poca and its pages are copied; CEF's files (libcef.so alone is 1.4 GB) are links into
        # cef-binary, not a second copy. CEF finds them beside the executable either way.
        #
        # bin/poca is a launcher for the real executable (bin/.poca-wrapped). libcef.so finds
        # libglvnd through its RUNPATH, but libglvnd looks for a driver only in /run/opengl-driver,
        # which exists on NixOS alone; elsewhere ANGLE fails ("glXQueryExtensionsString returned
        # NULL") and Chromium draws and composites everything on the CPU, slow enough to make typing
        # lag. So outside NixOS the launcher puts nixpkgs' Mesa on LD_LIBRARY_PATH (Intel / AMD /
        # other Mesa GPUs; NVIDIA's own driver is not covered and stays on the CPU). The old value
        # goes in POCA_ORIG_LD_LIBRARY_PATH, and box's programs get it back (src/programs.cc), so
        # the Mesa of Poca's store does not reach the person's programs and terminals.
        #
        # The launcher also points GTK_IM_MODULE_FILE at imModules (above), on NixOS as well: the
        # list must be of the GTK libcef.so loads. box's programs get the old value back the same way.
        installPhase = ''
          runHook preInstall
          mkdir -p "$out/bin"
          cp -a Release/poca_resources "$out/bin/"
          cp -a Release/poca "$out/bin/.poca-wrapped"
          for f in ${cefBinary}/Release/* ${cefBinary}/Resources/*; do
            ln -s "$f" "$out/bin/''${f##*/}"
          done
          cat > "$out/bin/poca" <<EOF
        #!${pkgs.runtimeShell}
        if [ ! -e /run/opengl-driver/lib ]; then
          if [ -n "\''${LD_LIBRARY_PATH+x}" ]; then
            export POCA_ORIG_LD_LIBRARY_PATH="=\$LD_LIBRARY_PATH"
          else
            export POCA_ORIG_LD_LIBRARY_PATH=
          fi
          export LD_LIBRARY_PATH="${pkgs.mesa}/lib\''${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
        fi
        if [ -n "\''${GTK_IM_MODULE_FILE+x}" ]; then
          export POCA_ORIG_GTK_IM_MODULE_FILE="=\$GTK_IM_MODULE_FILE"
        else
          export POCA_ORIG_GTK_IM_MODULE_FILE=
        fi
        export GTK_IM_MODULE_FILE="${imModules}/immodules.cache"
        exec "$out/bin/.poca-wrapped" "\$@"
        EOF
          chmod +x "$out/bin/poca"
          runHook postInstall
        '';

        meta = {
          description = "A thin CEF window for localhost development";
          license = pkgs.lib.licenses.mit;
          platforms = [ "x86_64-linux" ];
        };
      };
    in
    {
      packages.${system} = {
        default = poca;
        inherit poca;
        cef-binary = cefBinary;
      };

      apps.${system}.default = {
        type = "app";
        program = "${poca}/bin/poca";
      };

      devShells.${system}.default = pkgs.mkShell {
        packages = [
          pkgs.cmake
          pkgs.pkg-config
          pkgs.gcc
          cefBinary
          pkgs.libX11
          pkgs.xorgproto
        ];

        shellHook = ''
          export CEF_ROOT="${cefBinary}"
          echo "Poca development shell (${cefDist})"
          echo "  build: cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCEF_ROOT=\$CEF_ROOT"
          echo "         cmake --build build --target poca -j2"
        '';
      };
    };
}
