# vibe-books

Typst books written with the `bookwriter` skill, one source tree per
`books/<slug>/` (main.typ, lib.typ, chapters/, references.yml). Rendered
PDFs live in `pdf/<slug>.pdf` and are committed (for now) — re-run `render`
and commit the PDF whenever a book's source changes. Stray PDFs inside
`books/` itself stay gitignored.

- New book: run `/bookwriter <topic>` — it writes into `books/<slug>/`.
- Render all books into `pdf/`: `render` (inside the devenv shell).
- Render reproducibly: `nix build` → `result/<slug>.pdf` for every book.
- A book compiles standalone with `typst compile --root books/<slug> books/<slug>/main.typ`.

The nix build is offline: any `@preview` package a book imports must be
added to `typst.withPackages` in `nix/package.nix`, and the import version
must match what nixpkgs ships (`nix eval nixpkgs#typstPackages.<name>.version`).
CeTZ is already included.
