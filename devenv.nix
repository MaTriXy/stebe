{ pkgs, ... }:
let
  blood = pkgs.stdenvNoCC.mkDerivation {
    pname = "blood";
    version = "0.0.26";
    src = pkgs.fetchurl {
      url = "https://github.com/anomalyco/blood/releases/download/v0.0.26/blood-0.0.26-macos-arm64.tar.gz";
      hash = "sha256-0FepiXMal11o2jIqXO5Ua3Lf9aBVOumn3wvzzb4r8Cg=";
    };
    sourceRoot = ".";
    dontFixup = true;
    installPhase = "mkdir -p $out/bin && cp -R . $out/toolchain && ln -s $out/toolchain/blood $out/bin/blood";
  };
in
{
  packages = [
    blood
    pkgs.jq
  ];
  # Keep Apple's native Xcode / iOS SDK toolchain untouched on macOS.
  stdenv = pkgs.stdenvNoCC;
  apple.sdk = null;
  env.BLOOD_CC = "/usr/bin/clang";
  env.BLOOD_STD_STORE = "${blood}/toolchain/std-store";
}
