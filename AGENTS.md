# vibe-books

Typst books written with the `bookwriter` skill, one source tree per
`books/<slug>/` (main.typ, lib.typ, chapters/, references.yml). Compiled
PDFs are build artifacts: gitignored, never committed.

- New book: run `/bookwriter <topic>` — it writes into `books/<slug>/`.
- Render all books in place: `render` (inside the devenv shell).
- Render reproducibly: `nix build` → `result/<slug>.pdf` for every book.
- A book compiles standalone with `typst compile --root books/<slug> books/<slug>/main.typ`.

The nix build is offline: any `@preview` package a book imports must be
added to `typst.withPackages` in `nix/package.nix`, and the import version
must match what nixpkgs ships (`nix eval nixpkgs#typstPackages.<name>.version`).
CeTZ is already included.
