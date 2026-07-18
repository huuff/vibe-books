# Renders every book under books/<slug>/ to $out/<slug>.pdf.
#
# The nix sandbox has no network, so any `@preview` package a book imports
# must be listed in withPackages below, at the version nixpkgs ships
# (check with: nix eval nixpkgs#typstPackages.<name>.version).
{
  stdenvNoCC,
  lib,
  typst,
}:

let
  typstEnv = typst.withPackages (p: [ p.cetz ]);
in
stdenvNoCC.mkDerivation {
  pname = "vibe-books";
  version = "0.1.0";

  src = lib.fileset.toSource {
    root = ../.;
    # Sources only — locally rendered PDFs must not trigger rebuilds.
    fileset = lib.fileset.difference ../books (lib.fileset.fileFilter (f: f.hasExt "pdf") ../books);
  };

  nativeBuildInputs = [ typstEnv ];

  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    shopt -s nullglob
    for main in books/*/main.typ; do
      dir=$(dirname "$main")
      slug=$(basename "$dir")
      echo "rendering $slug"
      typst compile --root "$dir" "$main" "$out/$slug.pdf"
    done
    runHook postInstall
  '';

  meta = {
    description = "Typst books written with the bookwriter skill, rendered to PDF";
    license = lib.licenses.cc-by-sa-40;
  };
}
