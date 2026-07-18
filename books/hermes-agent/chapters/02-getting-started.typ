#import "/lib.typ": *

= Getting Started

#chapsummary[From an empty machine to a working resident agent: install Hermes, connect a first model, hold a conversation over the CLI, and bind your first messaging surface.]

This chapter is deliberately mechanical. By its end you will have Hermes
installed under your home directory, wired to a model provider, answering in
your terminal, and reachable from Telegram. Everything here uses the built-in
defaults — local execution, built-in memory — so that later chapters can vary
one dimension at a time. The whole path is four steps, shown in
@fig-first-run, and on a fresh machine it takes well under half an hour.

#figure(
  table(
    columns: (auto, auto, 1fr, 1.1fr),
    inset: (x: 8pt, y: 6pt),
    stroke: 0.5pt + luma(200),
    fill: (_, y) => if y == 0 { luma(240) },
    align: (x, y) => if y == 0 { center } else { left },
    table.header(
      [*Step*], [*Action*], [*Command / file*], [*You have afterwards*]
    ),
    [1],
    [Install],
    [One-line curl installer],
    [`~/.hermes/` skeleton, `hermes` on your `PATH`],

    [2],
    [Connect a model],
    [`hermes setup --portal` or an OpenRouter key in `.env`],
    [A provider and default model configured],

    [3],
    [First conversation],
    [`hermes`],
    [A working agent loop in your terminal],

    [4],
    [Bind a surface],
    [Telegram section in `config.yaml`],
    [The same agent reachable from your phone],
  ),
  caption: [The install and first-run path. Each step is covered by a section
    of this chapter.],
) <fig-first-run>

== System requirements

Hermes runs as a long-lived process on Linux, macOS, or Windows via WSL2
@hermes-docs. Because the point is residency, prefer a machine that stays on:
a home server, a small VPS, or a spare laptop that never sleeps all work. A
development laptop is fine for this chapter — you can move the `~/.hermes/`
directory to a permanent home later, since all state lives inside it.

#spec(
  ("OS", [Linux, macOS, or Windows under WSL2]),
  ("Install", [Single curl command; dependencies resolved automatically]),
  (
    "Network",
    [Outbound HTTPS to your model provider; no inbound ports needed for most surfaces],
  ),
  (
    "Model access",
    [Nous Portal account, an OpenRouter key, or any provider from Chapter 7],
  ),
  ("Model context", [Minimum 64,000 tokens (see the note below)]),
  (
    "Disk",
    [Modest: config, memory files, and a SQLite database under `~/.hermes/`],
  ),
)

No GPU is required. The models do the heavy lifting on the provider's side
(or on a separate machine you point Hermes at — self-hosted providers are
covered in Chapter 7); the agent process itself is lightweight.

== Step 1: the one-line install

Installation is a single curl command from the official docs, of the form:

```bash
curl -fsSL https://hermes-agent.nousresearch.com/install.sh | sh
```

(Take the exact URL from the documentation rather than this page — installers
move, books do not @hermes-docs.) The installer resolves dependencies
automatically, places the `hermes` binary on your `PATH`, and creates the
data directory. Since piping a script from the network into a shell rightly
makes people pause: the installer, like everything else, is MIT-licensed and
open — you can download it, read it, and run it in two steps instead
@hermes-github.

=== What landed on disk

Everything Hermes is and knows lives under a single directory, laid out in
@fig-hermes-dir. This is worth internalizing early: backing up the agent,
moving it to a new server, or deleting it entirely are all operations on one
directory tree.

#figure(
  align(left)[```
  ~/.hermes/
  ├── config.yaml     # the agent's configuration: model, surfaces,
  │                   # memory, execution backend
  ├── .env            # secrets only: API keys, bot tokens
  ├── MEMORY.md       # agent-curated persistent facts (Chapter 4)
  ├── USER.md         # the agent's evolving profile of you
  ├── hermes.db       # SQLite database; FTS5 full-text index
  │                   # over session history
  └── skills/         # skill documents — 40+ preinstalled,
                      # plus the ones the agent writes itself
  ```],
  caption: [The `~/.hermes/` directory after a fresh install (database
    filename representative). Configuration and memory are plain,
    human-readable files; history lives in SQLite.],
) <fig-hermes-dir>

Two things stand out in @fig-hermes-dir. First, the memory files are
Markdown: you can open `MEMORY.md` in an editor at any time and read — or
correct — what the agent believes. Second, secrets are segregated into
`.env`, separate from `config.yaml`. That separation exists so that
configuration can be shared, versioned, and pasted into bug reports while
credentials never travel with it.

#warning[
  Keep `.env` out of version control, always. It holds every credential the
  agent has: model API keys, bot tokens, and anything else you grant it. If
  you version your `~/.hermes/` directory (a reasonable way to track
  `config.yaml` and watch `MEMORY.md` evolve), add `.env` to `.gitignore`
  *before* the first commit — a token that has ever been committed must be
  treated as leaked and rotated. Chapter 11 covers secrets handling in depth.
]

== Step 2: connect a first model

An agent without a model is a directory of YAML. Hermes supports 40+
providers @hermes-providers, but two paths cover most first installs.

*Nous Portal (recommended).* The Portal is Nous's hosted access layer: one
OAuth sign-in grants access to 300+ models — Claude, GPT, Gemini, DeepSeek,
Qwen, Kimi, MiniMax, Grok, and the Nous family — plus a Tool Gateway. Run:

```bash
hermes setup --portal
```

and follow the browser prompt. No API keys to copy; the credential is stored
for you and every Portal model becomes available to `hermes model`.

*OpenRouter.* If you prefer a plain API key, OpenRouter is the default
multi-provider router, fronting 200+ models behind one key. Create a key on
their site and put it in `~/.hermes/.env`:

```bash
# ~/.hermes/.env — secrets only; never commit this file
OPENROUTER_API_KEY=sk-or-xxxxxxxxxxxxxxxx
```

Either way, pick a default model with `hermes model`, which lists what your
configured providers offer and writes your choice to `config.yaml`. Model
choice is not a commitment: you can change it there, rerun `hermes model`, or
switch mid-conversation with `/model` (Chapter 7 covers routing, fallbacks,
and the Pareto code router).

#note[
  Hermes requires a model context window of at least 64,000 tokens. The agent
  resolves a model's context length automatically — checking your config,
  then its cache, the provider's `/models` endpoint, the models.dev registry,
  and finally family defaults — and will refuse models below the floor. The
  limit is not arbitrary: a resident agent's prompt carries memory, skill
  documents, and tool definitions before your message even arrives, and small
  contexts starve the loop. This matters mainly for self-hosted models; if
  you run your own vLLM or llama.cpp server (Chapter 7), pick a model and
  serving configuration that clear 64k.
]

=== A minimal config.yaml

`hermes setup` writes a working configuration, but you should read what it
wrote, because `config.yaml` is where every later chapter's knobs live. A
minimal file looks like this (keys abridged to the ones this chapter
touches — the documented schema is the reference @hermes-docs):

```yaml
# ~/.hermes/config.yaml — minimal single-user setup
model:
  provider: openrouter          # or: portal
  id: anthropic/claude-sonnet-4
  fallback_providers:           # tried in order if the primary fails
    - deepseek

gateway:
  surfaces:
    cli:
      enabled: true
    telegram:
      enabled: true
      allowed_users:
        - "your_telegram_username"   # allowlist — see the text

memory:
  provider: builtin             # MEMORY.md + USER.md + SQLite FTS5

execution:
  backend: local                # docker | ssh | daytona | modal | singularity
```

Note what is _not_ here: no API keys, no tokens. Values like
`OPENROUTER_API_KEY` and the Telegram bot token are read from `.env` by
name. The `fallback_providers` list is worth setting even on day one — when
your primary provider has an outage, the agent fails over instead of falling
silent.

== Step 3: first conversation over the CLI

Start the agent:

```bash
hermes
```

You get a REPL bound to the same agent identity every other surface will
share. Ask it something that exercises tools rather than trivia — for
example: "check whether this machine's disk is filling up, and remember how I
like reports formatted: terse, bullet points." Two things happen that a
chatbot cannot do. First, the agent acts: it runs commands in its execution
backend, observes output, and iterates (the loop dissected in Chapter 3).
Second, it remembers: preferences like "terse, bullet points" are exactly
what the memory layer persists into `MEMORY.md` and `USER.md`. Open
`~/.hermes/MEMORY.md` after the session — seeing your preference written
down, in prose, by the agent itself is the moment residency stops being
abstract.

Mid-session, `/model` switches models without losing the conversation —
useful the first time you want a cheaper model for chat and a stronger one
for a hard task.

== Step 4: bind a Telegram surface

The CLI proves the agent works; a messaging surface makes it part of your
day. Telegram is the customary first binding because bot creation takes a
minute: message Telegram's BotFather, create a bot, and copy the token it
gives you. The token is a secret, so it goes in `.env`:

```bash
# appended to ~/.hermes/.env
TELEGRAM_BOT_TOKEN=1234567890:AAxxxxxxxxxxxxxxxxxxxxxxx
```

The `telegram` block in the `config.yaml` above already enables the surface.
The `allowed_users` allowlist is the part not to skip: a bot without one will
talk to anyone who finds it, and this agent has your memory and your tools
behind it. Restart Hermes so the gateway picks up the new surface, then
message your bot from your phone.

Ask it: "what do you know about me so far?" It will answer with the
preferences from your CLI session — same memory, same identity, different
surface. That continuity is the gateway's core property (Chapter 6), and it
extends unchanged to the other twenty-odd surfaces: Slack, Discord, Signal,
WhatsApp, Matrix, email, and the rest each bind the same way — a credential
in `.env`, a block in `config.yaml`.

== Verifying the installation

Before moving on, confirm the four properties the rest of the book builds on:

+ *The loop works.* Over the CLI, ask for a task requiring a tool (a web
  search, a shell command) and confirm the agent executes it rather than
  describing it.
+ *Memory persists.* End the session, start a new one, and ask about the
  preference you stated earlier. Confirm it also appears in
  `~/.hermes/MEMORY.md`.
+ *Recall works across sessions.* Ask about a detail from the first
  conversation that you did _not_ ask it to remember — this exercises the
  SQLite FTS5 full-text index over session history @sqlite-fts5.
+ *Surfaces share identity.* Confirm the Telegram answer reflects the CLI
  session, and that a stranger's account (or a second account of yours not on
  the allowlist) gets no response.

If all four hold, you have a resident agent: installed in one directory,
talking to a model you chose, remembering across sessions, reachable from
your pocket. What runs inside each of those turns — the
perceive-reason-act-observe cycle and the sixty-plus tools it can wield — is
the subject of Chapter 3.
