#import "/lib.typ": *

= Introduction

#chapsummary[Why a resident, self-improving agent on your own server is a different kind of software than a chatbot or an IDE copilot — and what this book will teach you about running one.]

Most people's first contact with large language models was a chat window: you
type, the model answers, the tab closes, and everything is forgotten. The
second wave lived inside the editor — copilots that complete code and answer
questions about the file you have open, scoped to a project and to the hours
you spend in the IDE. Hermes Agent belongs to a third category that is only
now becoming practical: a _resident_ agent. It is a long-running process on a
machine you control, reachable from wherever you already talk — Telegram,
Slack, Signal, email, a terminal — carrying one identity and one memory across
all of them, and improving itself as it works @hermes-docs.

Hermes was built by Nous Research and released in February 2026 under the MIT
license, with the tagline "the agent that grows with you"
@hermes-github @nous-research. The phrase is doing real work. A chatbot does
not grow: every session starts from zero. A copilot grows only as far as your
repository's context. A resident agent accumulates — facts about you, skills it
has taught itself, records of what worked and what did not — and that
accumulation compounds. The longer you run it, the better it fits you.

== From sessions to residency

The distinction between these three categories is architectural, not
cosmetic, and it is worth being precise about because it drives every design
decision covered in this book.

A *chatbot* is a stateless request/response service wrapped in a
conversational interface. State, where it exists, is a transcript replayed
into the context window. When the transcript ends, so does the relationship.

A *copilot* is an agent embedded in a host application — usually an editor —
that borrows the host's context. It can be genuinely agentic within a task
(searching files, running tests, editing code), but its world ends at the
project boundary, and it is awake only while the host application is.

A *resident agent* inverts the relationship: instead of the agent living
inside your tools, your tools become surfaces onto the agent. Hermes runs as
a daemon on your own server — a home machine, a VPS, a container — and its
gateway process exposes that single agent over more than twenty messaging
surfaces at once @hermes-docs. You can start a conversation from the CLI at
your desk, continue it from Telegram on the train, and get the result posted
to a Slack channel, all against the same memory and the same identity.
@fig-agent-classes summarizes the contrast.

#figure(
  table(
    columns: (auto, 1fr, 1fr, 1.2fr),
    inset: (x: 8pt, y: 6pt),
    stroke: 0.5pt + luma(200),
    fill: (_, y) => if y == 0 { luma(240) },
    align: (x, y) => if y == 0 { center } else { left },
    table.header([], [*Chatbot*], [*IDE copilot*], [*Resident agent (Hermes)*]),
    [Where it runs],
    [Vendor's cloud],
    [Inside your editor],
    [A server you control],

    [Lifetime], [One session], [While the editor is open], [Continuous daemon],
    [Memory],
    [Transcript replay],
    [Project context],
    [Persistent, agent-curated, searchable],

    [Reachable from],
    [One app or web page],
    [The IDE],
    [20+ surfaces via one gateway],

    [Initiative],
    [Answers when asked],
    [Acts within a task],
    [Scheduled and unattended automations],

    [Improvement],
    [Only via vendor updates],
    [Only via vendor updates],
    [Writes and refines its own skills],

    [Data custody],
    [Vendor-held],
    [Mixed],
    [Local under `~/.hermes/`, zero telemetry],
  ),
  caption: [Three classes of LLM-backed assistants. The resident agent differs
    in kind, not degree: it persists, remembers, and self-modifies.],
) <fig-agent-classes>

The last two rows of @fig-agent-classes are the ones that make residency
worthwhile rather than merely novel. Because the process never dies, it can
act on a schedule without you present. Because it owns its own storage, what
it learns is yours, on your disk, in plain files and a SQLite database — not
an opaque embedding store in someone else's cloud.

== What concretely makes Hermes different

Several projects have attempted pieces of this. Hermes is notable for
shipping all of the following as one coherent, open system @hermes-github:

*Persistent, layered memory.* Hermes maintains two human-readable files —
`MEMORY.md`, a set of facts the agent itself curates, and `USER.md`, a
profile of you — backed by full-text search over past sessions and a
user-modeling layer that reasons about your preferences over time. The agent
periodically nudges itself to persist what it has learned, closing a loop
that pure context-window systems cannot close. Chapter 4 covers the
mechanics; Chapter 9 goes deep on the internals.

*Autonomous skill creation.* After completing a complex task, Hermes writes
itself a reusable skill document describing how to do that task again, and
refines it on subsequent uses. Skills follow the agentskills.io open
standard, so they are portable and shareable @agentskills; the agent ships
with more than forty pre-configured, and a community Skills Hub supplies
more. This is the "grows with you" claim made concrete: capability is not
fixed at install time.

*One gateway, many surfaces.* A single gateway process connects Telegram,
Discord, Slack, WhatsApp, Signal, Matrix, Mattermost, email, SMS, Microsoft
Teams, Google Chat, and a dozen more, plus a CLI — one agent identity across
all of them.

*Model agnosticism.* Hermes speaks to more than forty providers: the Nous
Portal, OpenRouter, the major cloud APIs, and self-hosted runtimes such as
Ollama, vLLM, and llama.cpp @hermes-providers. You can switch models
mid-session, route by price or quality, and chain fallbacks. The agent is
not a wrapper around any one vendor's model — including Nous's own.

*Open and private by construction.* The entire system is MIT-licensed and
fully open source. There is no telemetry, no tracking, and no cloud
dependency you cannot swap out. Everything the agent knows lives under
`~/.hermes/` on your machine.

#history[
  Hermes Agent was released by Nous Research in February 2026 and adopted
  unusually fast for infrastructure software: it reportedly passed 100,000
  GitHub stars within months of release, and was reported among the most-used
  agents by daily token volume on OpenRouter over the same period
  @hermes-github. Nous — previously known for its open-weight Hermes model
  family — positioned the agent as the consumption side of an open loop:
  agents generate usage trajectories, and trajectories can become training
  data for the next generation of open models (Chapter 10).
]

== Intellectual lineage

None of these ideas appeared from nowhere, and knowing where they came from
helps in reasoning about the system's behavior.

The basic operating cycle — interleaving chain-of-thought reasoning with tool
actions and feeding observations back into the next reasoning step — descends
from ReAct, which showed that reasoning traces and actions reinforce each
other rather than competing for the model's attention @react. Every Hermes
turn that searches the web, runs code, or edits a file is running a
descendant of that loop; Chapter 3 examines it in detail.

The self-improvement machinery descends from Reflexion, which demonstrated
that an agent can improve without gradient updates by generating verbal
reflections on its own failures and carrying them into future attempts
@reflexion. Hermes generalizes the idea from episodic self-critique to
durable artifacts: reflections become skill documents and memory entries that
outlive the session that produced them.

The memory architecture — an ever-growing store of experience, curated and
summarized by the agent itself, retrieved by relevance when needed — traces
to Generative Agents, the "Smallville" simulation in which believable
long-horizon behavior emerged precisely from a memory stream plus reflection
and retrieval @generative-agents. Hermes swaps the simulated town for your
actual life and the research prototype's store for `MEMORY.md`, SQLite
full-text search, and pluggable memory providers.

Hermes's contribution is less any single mechanism than the integration: a
production system where the reasoning loop, the self-improvement loop, and
the memory loop feed one another continuously on hardware you own.

== Who this book is for

You should be comfortable with a Unix shell, editing a YAML file, and the
idea of an API key. You do not need prior experience with agent frameworks,
and you do not need to know how transformers work. Chapters 1 through 8 take
you from an empty server to a hardened, long-running deployment. Chapters 9
through 11 are marked advanced and assume the earlier material: they are
written for readers who want to understand internals, tradeoffs, and failure
modes — including the uncomfortable ones — before trusting a resident agent
with real access to their systems and accounts.

If you only want a hosted chatbot, this book (and Hermes) is the wrong tool.
The premise throughout is that you want custody: of the process, the memory,
the skills, and the data.

== A roadmap of the book

The book is organized in four movements. This chapter and Chapter 2, _Getting
Started_, get you running: installation, the `~/.hermes/` layout, a first
model, and a first conversation over the CLI and Telegram. Chapters 3 through
5 cover the agent's mind — Chapter 3, _The Agent Loop and Tools_, on the
perceive-reason-act-observe cycle, the tool catalog, MCP integration, and
subagents; Chapter 4, _Memory_, on the three-layer learning loop and the
memory provider plugins; Chapter 5, _Skills_, on autonomous skill creation
and the agentskills.io ecosystem. Chapters 6 through 8 cover its body —
Chapter 6, _The Gateway_, on running one identity across twenty-plus
surfaces; Chapter 7, _Models and Providers_, on Portal, OpenRouter, local
runtimes, routing, and fallbacks; Chapter 8, _Execution and Deployment_, on
the six terminal backends, the cron scheduler, and operating the agent
long-term. The advanced movement follows: Chapter 9, _Inside the Memory
System_, Chapter 10, _The Self-Improvement Flywheel and MLOps_, and Chapter
11, _Security, Isolation and Operating at Scale_. Chapter 12, _Further
Reading and The Road Ahead_, closes with the wider ecosystem, open problems,
and a glossary.

A note on method: every chapter works through at least one concrete example
you can reproduce, and configuration shown in the text is meant to be typed
in, not admired. The best way to read this book is next to a terminal with
Hermes installed — which is exactly where Chapter 2 begins.
