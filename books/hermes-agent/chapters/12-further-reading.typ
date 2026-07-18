#import "/lib.typ": *

= Further Reading and the Road Ahead

#chapsummary[Where to go next: the Hermes ecosystem, the open problems that remain, a compact glossary of the terms used throughout this book, and the seminal papers worth reading.]

You have now seen Hermes end to end: the agent loop and tools (chapter 3),
memory (chapters 4 and 9), skills (chapter 5), the gateway (chapter 6),
providers (chapter 7), execution (chapter 8), the self-improvement flywheel
(chapter 10), and the security posture that makes all of it safe to run
(chapter 11). This closing chapter points outward — to the living ecosystem
around the project, to the problems nobody has fully solved yet, and to a
reading list for going deeper than any single book can.

== The ecosystem

Hermes is developed in the open by Nous Research @nous-research and moves fast.
Rather than memorize any single release, learn the map of where things live.

#spec(
  (
    "Official documentation",
    [The source of truth. Install, configuration, every feature, and provider/backend specifics live here @hermes-docs.],
  ),
  (
    "Source repository",
    [The code, issues, and release history on GitHub @hermes-github. Reading the source is the fastest way to resolve a question the docs leave ambiguous.],
  ),
  (
    "awesome-hermes-agent",
    [A community-maintained directory of skills, integrations, deployment recipes, MCP servers, and write-ups. The best starting point for "has someone already built this?"],
  ),
  (
    "Skills Hub",
    [The community exchange for portable skills built on the agentskills.io open standard @agentskills — install a skill someone else wrote, or publish your own (chapter 5).],
  ),
  (
    "Memory provider plugins",
    [Documentation for the eight external memory backends beyond the built-in files — Honcho, OpenViking, Mem0, Hindsight, Holographic, RetainDB, ByteRover, Supermemory @hermes-memory-providers.],
  ),
  (
    "Nous Research",
    [The lab behind Hermes and the Hermes/Nomos/Psyche model family @nous-research; context for where the agent and its models come from.],
  ),
  (
    "Atropos",
    [Nous's reinforcement-learning framework @atropos, the training-side counterpart to the trajectory capture described in chapter 10.],
  ),
)

The connective tissue worth internalizing is that these are not separate
products but one loop. Skills authored locally flow to the Skills Hub and back;
usage trajectories flow through ShareGPT export into Atropos and return as better
models; memory-provider plugins let the same agent grow richer context over
time. The ecosystem *is* the self-improvement story told at community scale.

#note[
  Hermes evolves quickly — features, flags, provider lists, and backends change
  between releases. Treat the *official documentation* @hermes-docs as the
  authoritative reference and this book as the conceptual map. Where a specific
  command or flag in these pages has drifted, the docs win.
]

== Open problems

Hermes is production software, but the ideas it embodies sit on active research
frontiers. Four problems stand out as genuinely unsolved.

- *Evaluating self-improving agents.* When an agent rewrites its own skills and
  its own training data, "did it get better?" becomes hard to measure. Static
  benchmarks go stale the moment the agent adapts to them; there is no settled
  methodology for evaluating a system whose capabilities are a moving target, or
  for detecting silent regressions introduced by the flywheel (chapter 10).
- *Long-horizon memory.* The three-layer loop (chapter 4) and Honcho's dialectic
  modeling (chapter 9) are strong, but memory over months and years raises
  unsolved questions: what to forget, how to reconcile contradictions, how to
  keep retrieval relevant as the store grows, and how to bound staleness without
  constant recomputation.
- *Safety of autonomous authority.* Prompt injection and the confused-deputy
  problem (chapter 11) do not have a clean solution — only layered mitigations.
  As agents take on more irreversible actions, the gap between "mitigated" and
  "solved" becomes the central safety question.
- *Standardization of skills.* agentskills.io @agentskills is an early attempt at
  a portable format. Whether the wider agent community converges on it — versus
  fragmenting into per-framework formats — will decide how much skills can truly
  be shared rather than rewritten.

None of these has a final answer at the time of writing, which is precisely why
a resident, self-improving agent is an interesting thing to run: you are
operating at the edge of what is understood, not merely consuming a finished
product.

== Glossary

@fig-glossary collects the terms used throughout the book, each defined in a
single line, as a quick reference.

#figure(
  table(
    columns: (auto, 1fr),
    align: (left, left),
    inset: (x: 6pt, y: 5pt),
    stroke: 0.5pt + luma(210),
    fill: (_, y) => if y == 0 { luma(235) } else if calc.odd(y) { luma(249) },
    table.header([*Term*], [*Definition*]),
    [Gateway],
    [The single process that connects one agent identity to 20+ messaging surfaces and routes messages between them.],

    [Surface],
    [One messaging channel the gateway speaks — Telegram, Discord, Slack, Email, SMS, CLI, and so on.],

    [Skill],
    [A reusable, self-improving task document the agent authors after a complex task, following the agentskills.io open standard.],

    [Trajectory],
    [A recorded sequence of an agent's steps (messages, reasoning, tool calls, results) usable as training data.],

    [Dialectic user modeling],
    [Honcho's technique for building a persistent user profile via LLM reasoning over interaction history, not just stored facts.],

    [Holographic memory],
    [One of the eight external memory provider plugins; an alternative backend for persistent recall.],

    [Tool-call parser],
    [The server-side component that turns a model's raw output into structured tool calls; Hermes ships 11 for different model families.],

    [Subagent],
    [An isolated child agent spawned for a parallel or untrusted workstream, with its own context and tool set.],

    [MCP],
    [Model Context Protocol — an open standard for connecting external tool servers into an agent's toolset.],

    [FTS5],
    [SQLite's full-text search extension, used for fast cross-session recall over the memory store.],

    [ShareGPT],
    [A conversation data format Hermes can export trajectories to, for fine-tuning models.],

    [Atropos],
    [Nous Research's reinforcement-learning framework, the training-side counterpart of trajectory capture.],

    [Pareto router],
    [A routing mode (`openrouter/pareto-code`) that auto-selects the cheapest model meeting a coding-quality threshold.],

    [Self-nudge],
    [The mechanism by which the agent periodically prompts itself to persist newly learned facts into durable memory.],

    [Context cadence],
    [How often Honcho's base context layer (session summary, representation, peer card) is refreshed.],
  ),
  caption: [Glossary of Hermes terms used throughout this book.],
) <fig-glossary>

== Further reading

The docs above are the operational reference. The papers below are the
intellectual foundation — read them to understand *why* an agent is built the way
Hermes is.

#spec(
  (
    "ReAct (Yao et al., 2023)",
    [Interleaving reasoning traces with actions; the conceptual ancestor of the perceive–reason–act–observe loop in chapter 3 @react.],
  ),
  (
    "Toolformer (Schick et al., 2023)",
    [How language models can learn to call tools themselves; foundational to the tool-use paradigm @toolformer.],
  ),
  (
    "Reflexion (Shinn et al., 2023)",
    [Agents that improve via verbal self-feedback — a precursor to the self-improvement ideas in chapters 5 and 10 @reflexion.],
  ),
  (
    "Generative Agents (Park et al., 2023)",
    [Long-running agents with memory, reflection, and planning; groundwork for resident agents with durable memory @generative-agents.],
  ),
  (
    "Model Context Protocol",
    [The specification behind Hermes's external tool integration @mcp.],
  ),
  (
    "SQLite FTS5",
    [The full-text search engine underpinning cross-session recall @sqlite-fts5.],
  ),
  (
    "Honcho",
    [Plastic Labs' personalization infrastructure and the dialectic user modeling of chapter 9 @honcho.],
  ),
  (
    "Official docs & repo",
    [The authoritative, evolving reference for everything Hermes does @hermes-docs @hermes-github.],
  ),
)

== The road ahead

The shift this book has traced — from chatbots you query, to copilots that
assist inside an editor, to a *resident* agent that lives on your own server and
grows with you — is still early. A resident, self-improving agent is not a
finished artifact but a relationship: it accumulates your context, authors its
own skills, and, through the flywheel, feeds its own improvement. That is a
genuinely new kind of software to live alongside, and the interesting questions
about it — how to evaluate it, how to remember well over years, how to keep it
safe as it acts more autonomously — are open precisely because the thing is new.

Hermes will not be the last agent of this shape, but it is among the first to put
the whole loop — many surfaces, durable memory, self-authored skills, and
trajectories that become training data — into one open, self-hostable system you
can actually run today. The best way to understand where this is going is to run
it, watch it grow with you, and read the docs as they change. Start at
@hermes-docs, and build something the agent can learn from.
