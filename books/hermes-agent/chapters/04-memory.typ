#import "/lib.typ": *

= Memory: Remembering Across Sessions

#chapsummary[Why statelessness is the chatbot's defining weakness, how Hermes layers agent-curated files, full-text recall, and user modeling into a closed learning loop, and the eight external memory providers you can plug in.]

Chapter 3 ended on a limitation: the agent loop, however capable within a session, forgets everything when the session ends. This chapter is about removing that limitation. Memory is where Hermes's tagline — "the agent that grows with you" — stops being a slogan and becomes an architecture: specific files, a specific database, and a specific division of labour between what the agent writes down deliberately, what it can search mechanically, and what is modelled about *you* over time.

== The statelessness problem

A language model has no memory. Each API call is a pure function from context to output; the "conversation" you experience with a chatbot is an illusion maintained by resending the transcript with every request. When the transcript ends, so does everything the model appeared to know about you.

For a chat product this is an inconvenience. For a *resident* agent it is disqualifying. An assistant that lives on your server, that you talk to across Telegram, email, and the CLI for months, cannot ask what timezone you are in every Tuesday. Worse than re-asking facts, a stateless agent cannot *improve*: it repeats yesterday's mistakes with yesterday's confidence, because from its point of view every day is the first day. Research on long-running agent simulations reached the same conclusion early — believable long-horizon behaviour requires an explicit memory architecture that records, retrieves, and synthesises experience, not just a longer transcript @generative-agents.

Hermes's answer is not one mechanism but three, layered. Before examining the layers, meet the two files at the centre of them.

== The built-in files: `MEMORY.md` and `USER.md`

Under `~/.hermes/`, alongside `config.yaml` and the SQLite database, live two plain Markdown files:

#spec(
  (
    "`MEMORY.md`",
    [Agent-curated facts: durable knowledge the agent has decided is worth keeping — preferences, project context, decisions, recurring corrections. Written and pruned by the agent itself.],
  ),
  (
    "`USER.md`",
    [The user profile: who you are, how you like to be addressed, standing constraints. More stable than `MEMORY.md`; the agent consults it to shape *tone and defaults*, not just answers.],
  ),
  (
    "Format",
    [Plain Markdown. Human-readable, human-editable, `grep`-able, trivially backed up or version-controlled.],
  ),
  (
    "Injection",
    [Both files are injected into the context assembled every turn (Chapter 3), so remembered facts are simply *present* — no retrieval step, no similarity search, no chance of a miss.],
  ),
)

The choice of plain text is a philosophy, not a shortcut. Your agent's memory of you is yours to read, edit, and delete with any text editor — consistent with Hermes's zero-telemetry, no-cloud-lock-in stance @hermes-docs. If the agent remembers something wrong, you open the file and fix the line.

Always-injected files have an obvious limit: they must stay small, or they eat the context window. That constraint is what forces the layered design — `MEMORY.md` holds the distilled facts, and the layers below hold everything else.

== The three-layer learning loop

Hermes closes the loop between experience and behaviour with three layers, each answering a different question.

=== Layer 1: agent-curated memory — "what have I decided to keep?"

The agent treats `MEMORY.md` as a working notebook. When a conversation surfaces something durable — "I've switched teams", "never send calendar invites before 9am", "the staging server is the one called `mule`" — the agent appends a dated entry. Just as important, it *curates*: superseded facts are rewritten or removed, so the file stays a distillate rather than a log.

What makes this a loop rather than a habit is the *nudge* mechanism. Periodically, Hermes prompts itself to review recent activity and persist anything worth keeping before it scrolls out of reach.

#note[*The self-nudge.* Left alone, a model under task pressure will never pause to take notes — writing memory competes with finishing the job, and the job always wins. So Hermes schedules the pause: at intervals, the runtime injects a nudge that in effect asks, _"anything from recent sessions that future-you will need? Write it to `MEMORY.md` now."_ The design echoes the Reflexion result — agents that are made to verbally reflect on recent episodes and store the reflection measurably improve on later attempts @reflexion. The nudge turns note-taking from a virtue into a scheduled process, which is the only way virtues survive automation.]

=== Layer 2: full-text recall — "what did we actually say?"

Curated memory is deliberately lossy. For everything that didn't make the cut, Hermes stores conversation history in its local SQLite database and indexes it with FTS5, SQLite's full-text search engine @sqlite-fts5. When the agent needs to recall a past exchange — "what was that restaurant I recommended in March?" — it searches the index rather than hoping the fact was curated.

Conceptually, a recall looks like:

```sql
SELECT session_id, sent_at, snippet(messages_fts, 2, '[', ']', '…', 12)
FROM messages_fts
WHERE messages_fts MATCH 'restaurant NEAR/8 lisbon'
ORDER BY rank
LIMIT 5;
```

FTS5 gives ranked keyword search with phrase and proximity operators, over an index that lives in the same local file as everything else — no vector database to run, no embedding API to call, no data leaving the machine. The tradeoff is that it matches *terms*, not meanings: a search for "restaurant" will not find a message that only said "that little tasca". In practice the layers cover for each other — semantically important facts get curated into `MEMORY.md` by layer 1, and layer 3 captures the person-level patterns — while FTS5 does what it is best at: fast, exact, local recall of what was actually said.

=== Layer 3: user modeling — "who am I talking to?"

The first two layers store *content*. The third models *you*. Hermes integrates Honcho, Plastic Labs' dialectic user-modeling system, which observes conversations and maintains a persistent, evolving representation of the user — preferences, patterns, communication style — going beyond stated facts to inferred ones @honcho. Where `MEMORY.md` might record "prefers terse answers" because you said so, the user model can arrive at it because your longest replies are one line and you thin out when answers run long.

At the user level, the effect is an agent that adapts without being told: explanations at your level, jokes calibrated to land, suggestions that fit how you actually work. The machinery — the two-layer context injection, its `contextCadence` and `dialecticCadence` refresh knobs, and what "dialectic" means operationally — is Chapter 9's subject; here it is enough to know the third layer exists and runs continuously alongside the other two.

Together the layers close a loop: sessions produce experience; nudged curation and user modeling distill it; distilled memory is injected into future contexts; future behaviour improves; better sessions produce better experience. This is the first of Hermes's self-improvement flywheels — skills (Chapter 5) and MLOps (Chapter 10) are the others.

== A worked example: the life of a fact

Suppose that in a Tuesday session over Telegram, Dana tells her agent:

```
dana: heads up — we moved the weekly release from friday to
      wednesday, and staging is now deploy2, not mule
```

The session continues and eventually ends. At the next nudge, the agent reviews recent activity, judges both facts durable, and updates `MEMORY.md` — appending one and *rewriting* another, since the staging server was already recorded:

```markdown
## Work
- 2026-03-10: Weekly release day is Wednesday (moved from Friday).
- 2026-01-22 (updated 2026-03-10): Staging server is `deploy2`
  (previously `mule`).
```

Three weeks later, in a fresh session on a different surface entirely, Dana writes from the CLI:

```
dana: prep the release checklist for this week
```

No retrieval is needed for the headline facts: `MEMORY.md` was injected into the context at turn start, so the agent already "knows" the release is Wednesday and targets `deploy2`. While drafting the checklist it also wants the specifics discussed back in March, so it searches layer 2 — a query along the lines of `MATCH 'release NEAR checklist'` against the FTS5 index — and pulls the exact steps from the old transcript. And because the user model has long since inferred that Dana wants checklists as terse numbered lists with no preamble, that is the shape the answer takes.

One fact, three layers, zero repeated questions — and if the agent had gotten the server name wrong, Dana could have fixed it with a text editor.

#warning[Memory is also attack surface. Anything written to `MEMORY.md` is injected into *every future context*, so a malicious instruction that tricks the agent into "remembering" it becomes persistent prompt injection. Review the file occasionally the way you would review `sudoers` — it is short, and it is exactly the part of your agent's mind that outlives any single conversation. Chapter 11 covers this threat model properly.]

== Beyond the built-ins: memory provider plugins

The built-in stack — files, FTS5, Honcho — is deliberately simple and local. Teams with existing memory infrastructure, or needs the defaults don't cover (semantic retrieval, shared memory across a fleet, managed hosting), can swap in an external provider. Hermes ships eight provider plugins @hermes-memory-providers, summarised in @fig-memory-providers.

#figure(
  table(
    columns: (auto, 1fr),
    align: (left, left),
    stroke: 0.5pt + luma(200),
    inset: (x: 8pt, y: 6pt),
    fill: (_, y) => if y == 0 { luma(240) },
    table.header([*Provider*], [*One-line view*]),
    [Honcho],
    [Plastic Labs' dialectic user modeling — the same engine behind built-in layer 3, usable as a full provider (deep dive in Chapter 9).],

    [OpenViking],
    [Open-source agent memory engine with its own storage and retrieval pipeline, for teams that want the whole stack inspectable.],

    [Mem0],
    [A self-improving memory layer that automatically extracts, consolidates, and updates facts from conversations.],

    [Hindsight],
    [Episodic memory oriented around recalling and learning from past sessions in retrospect.],

    [Holographic],
    [Associative memory that superposes many traces in a single distributed store, trading exactness for graceful recall (internals in Chapter 9).],

    [RetainDB],
    [Database-backed retention store aimed at durable, structured long-term memories.],

    [ByteRover],
    [Memory layer geared to developer workflows — retaining codebase context and engineering decisions across sessions.],

    [Supermemory],
    [A universal memory API aggregating knowledge across apps and sources into one queryable layer.],
  ),
  caption: [The eight external memory provider plugins shipped with Hermes. Descriptions are orientation-level; see the memory providers documentation @hermes-memory-providers for current capabilities and configuration.],
) <fig-memory-providers>

Providers are configured in `~/.hermes/config.yaml` and slot in behind the same interface the built-ins use, so switching providers does not change how the agent *behaves* with memory — only where memories live and how retrieval works under the hood. The plugin interface itself, and the consistency and staleness tradeoffs that come with remote memory, are covered in Chapter 9.

== Where this leaves us

Memory gives the agent loop a past: curated facts always in context, a searchable record of everything else, and a model of the person it serves. But remembering *facts* is only half of growing with you — the other half is remembering *how to do things*. That is the province of skills, where the agent turns a hard-won solution into a reusable procedure, and it is where we go next.
