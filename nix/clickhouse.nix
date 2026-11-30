# ClickHouse builds shared by the analysis and fuzz modules.
#
# mkClickHouse unpacks the narrow source set (../source.nix), links the
# pinned submodules into contrib/ (./contrib), configures with CMake and
# builds the given ninja targets. Every variant goes through it so the
# toolchain, the non-hermetic build flags and the patches live in one place.
#
#   release  RelWithDebInfo `clickhouse` binary
#   asan     same, -DSANITIZE=address,undefined (used by analysis-sanitizers)
#
# Toolchain: nixpkgs' clang 22 with DISABLE_HERMETIC_BUILD (no bundled
# sysroot), as in nixpkgs' own clickhouse package. Rust is off: the Rust
# crates need a vendored cargo tree and contribute nothing to C++ analysis.
#
{
  pkgs,
  lib,
  src,
  contrib,
}:

let
  llvm = pkgs.llvmPackages_22;
  stdenv = llvm.stdenv;
  isx86 = stdenv.hostPlatform.isx86_64;

  cmakeFlags = [
    "-GNinja"
    "-DCMAKE_BUILD_TYPE=RelWithDebInfo"
    "-DDISABLE_HERMETIC_BUILD=ON"
    "-DCOMPILER_CACHE=disabled"
    "-DENABLE_RUST=OFF"
    "-DENABLE_CHDIG=OFF"
    "-DENABLE_DELTA_KERNEL_RS=0"
    "-DENABLE_XRAY=OFF"
    "-DENABLE_TESTS=OFF"
    "-DENABLE_EXAMPLES=OFF"
    "-DENABLE_UTILS=OFF"
    "-DENABLE_THINLTO=OFF"
    "-DSPLIT_DEBUG_SYMBOLS=OFF"
  ]
  ++ lib.optional isx86 "-DX86_ARCH_LEVEL=1"
  ++ lib.optional stdenv.hostPlatform.isAarch64 "-DNO_ARMV81_OR_HIGHER=1";

  # Patches applied to every variant (the unpacked tree is a private copy).
  postPatch = ''
    patchShebangs --build cmake src utils tests/fuzz programs

    # Without the bundled sysroot CMAKE_SYSROOT is empty and the probe
    # looks in /usr/include; point it at the kernel headers glibc uses.
    substituteInPlace contrib/liburing-cmake/CMakeLists.txt \
      --replace-fail '"''${CMAKE_SYSROOT}/usr/include/linux/openat2.h"' \
                     '"${pkgs.linuxHeaders}/include/linux/openat2.h"'

    # The license list walks contrib/*, which are symlinks into the store.
    substituteInPlace utils/list-licenses/list-licenses.sh \
      --replace-fail "FIND_CMD='find'" "FIND_CMD='find -L'"
  '';

  nativeBuildInputs = with pkgs; [
    cmake
    ninja
    python3
    perl
    llvm.lld
    llvm.bintools
    git
    util-linux # prlimit: cmake/heavy_build_check_scripts wraps sanitizer compiles
  ]
  ++ lib.optionals isx86 [
    pkgs.nasm
    pkgs.yasm
  ];

  mkClickHouse =
    {
      pname,
      extraCmakeFlags ? [ ],
      targets ? [ "clickhouse" ],
      buildPhase ? null,
      installPhase ? null,
      extraPostPatch ? "",
      extraNativeBuildInputs ? [ ],
      ...
    }@args:
    stdenv.mkDerivation (
      (removeAttrs args [
        "extraCmakeFlags"
        "targets"
        "extraPostPatch"
        "extraNativeBuildInputs"
      ])
      // {
        inherit pname src;
        version = "nix";

        strictDeps = true;
        nativeBuildInputs = nativeBuildInputs ++ extraNativeBuildInputs;

        # The generators locate the tree with `git rev-parse --show-toplevel`,
        # so the unpacked copy gets an empty repository.
        postUnpack = ''
          chmod -R u+w "$sourceRoot"
          (cd "$sourceRoot" && ${contrib.link} && git init -q)
        '';

        postPatch = postPatch + extraPostPatch;

        cmakeFlags = cmakeFlags ++ extraCmakeFlags;
        dontUseCmakeBuildDir = false;

        env.NIX_CFLAGS_COMPILE = lib.optionalString isx86 "-mcx16";

        # https://github.com/ClickHouse/ClickHouse/issues/49988
        hardeningDisable = [
          "fortify"
          "libcxxhardeningfast"
        ];

        buildPhase =
          if buildPhase != null then
            buildPhase
          else
            ''
              runHook preBuild
              ninja ${lib.concatStringsSep " " targets}
              runHook postBuild
            '';

        installPhase =
          if installPhase != null then
            installPhase
          else
            ''
              runHook preInstall
              mkdir -p $out/bin
              cp programs/clickhouse $out/bin/
              for l in server client local keeper format obfuscator; do
                ln -s clickhouse $out/bin/clickhouse-$l
              done
              runHook postInstall
            '';

        dontStrip = true;
        dontFixup = true;
        requiredSystemFeatures = [ "big-parallel" ];
      }
    );
in
{
  inherit
    mkClickHouse
    cmakeFlags
    llvm
    stdenv
    ;

  release = mkClickHouse { pname = "clickhouse"; };

  asan = mkClickHouse {
    pname = "clickhouse-asan";
    extraCmakeFlags = [ "-DSANITIZE=address,undefined" ];
  };
}
