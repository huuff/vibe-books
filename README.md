# vibe-books

A collection of books written with Claude Code's `bookwriter` skill. Each
book is a Typst source tree under `books/<slug>/`; PDFs are rendered, not
committed.

## Rendering

```sh
nix build github:CHANGEME/vibe-books   # or `nix build` in a checkout
ls result/                             # one <slug>.pdf per book
```

For iterating locally, enter the dev shell (`devenv shell` or `direnv allow`)
and run `render`, which compiles every book in place.

## Writing

Books are written by Claude Code — run `claude` inside the dev shell (a
nono-sandboxed wrapper) and ask for `/bookwriter <topic>`. See `AGENTS.md`
for the conventions agents follow.
