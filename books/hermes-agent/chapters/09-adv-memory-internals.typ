#import "/lib.typ": *

= Inside the Memory System
#chapsummary[How Hermes actually remembers: Honcho's two-layer dialectic context injection and its cadence economics, the SQLite FTS5 inverted index and BM25 ranking, the contract every memory provider plugin must satisfy, and what goes wrong — staleness, contradiction, and poisoning — when a memory lives for months.]

Chapter 4 presented memory as a product feature: `MEMORY.md`, `USER.md`, full-text
recall, and a menu of eight provider plugins. This chapter takes the lid off. A
resident agent's memory is not a cache — it is a long-lived, self-modifying
database whose contents are written by an LLM, read back into an LLM, and
occasionally supplied by people who do not have your best interests at heart.
Understanding the machinery is the difference between an agent that grows with
you and one that slowly grows wrong.

== Honcho and dialectic user modeling

The built-in files answer "what does the agent know?" Honcho, by Plastic Labs,
answers a different question: "what is the agent's working theory of the
_user_?" @honcho The distinction matters. `MEMORY.md` stores facts the agent
chose to persist ("the staging server is `10.0.4.2`"). A user model stores
inferences: this person prefers terse answers, gets annoyed by unsolicited
refactoring, is a morning person, is currently mid-move between apartments.
Facts are asserted once; a model of a person is continuously re-derived from
evidence, and Plastic Labs' term for that re-derivation — _dialectic_ — is apt:
the representation is produced by an ongoing argument between what the user
says and what the system currently believes about them.

=== The two-layer context injection

When the Honcho provider is active, Hermes injects user-modeling context into
the prompt in two distinct layers with independent refresh schedules @honcho
@hermes-memory-providers:

*The base layer* is the cheap, always-on substrate. It consists of three parts:
a _session summary_ (a rolling compression of the current conversation, so the
model retains the thread even after context truncation), a _representation_
(Honcho's current best model of the user — preferences, traits, standing
context), and a _peer card_ (a compact identity block: who this peer is, which
surface they arrived on, how they relate to the operator). The base layer is
regenerated on a schedule controlled by `contextCadence` — for example, every
_N_ user messages the summary and representation are refreshed from Honcho and
re-injected.

*The dialectic supplement* is the expensive layer. On a slower schedule
controlled by `dialecticCadence`, Hermes poses an actual reasoning query to
Honcho's dialectic endpoint — an LLM call whose job is to synthesize an answer
to something like "what should an assistant know about this user right now, for
this kind of task?" The result is not a retrieval hit; it is fresh inference
over the accumulated user model, and it can surface non-obvious conclusions
("the user has asked about visa paperwork three times this month across two
surfaces; they are probably relocating") that no keyword search would produce.

The two layers exist because they have different cost structures. The base
layer is mostly retrieval and summarization — cheap enough to refresh often.
The dialectic supplement is an extra LLM inference per refresh, on top of every
inference the agent is already doing. Configured naively (refresh everything
every message), user modeling can double your per-message inference bill while
adding context tokens to every prompt. Configured too lazily, the agent
operates on a portrait of you from three weeks ago.

=== Cadence economics

The cadence knobs are therefore a genuine engineering tradeoff, not a
formality. @fig-cadence sketches the regimes.

#figure(
  table(
    columns: (auto, auto, 1fr, 1fr),
    inset: (x: 8pt, y: 6pt),
    stroke: 0.5pt + luma(200),
    fill: (_, y) => if y == 0 { luma(240) },
    table.header(
      [*`contextCadence`*],
      [*`dialecticCadence`*],
      [*Cost profile*],
      [*Staleness profile*],
    ),
    [every message],
    [every message],
    [Worst case: one extra dialectic inference per turn plus constant re-summarization; per-turn cost can approach 2× baseline.],
    [Essentially zero staleness; the supplement reflects the message just sent.],

    [every \~5 msgs],
    [every \~20 msgs],
    [A sensible default shape: base refresh amortized to noise, dialectic cost \~5% of turns.],
    [Base layer lags by minutes; supplement lags by one conversational "scene" — rarely noticeable.],

    [every \~20 msgs],
    [session start only],
    [Near-zero marginal cost; dialectic reasoning happens once per session.],
    [Mid-session pivots are missed: tell the agent you changed jobs and the supplement still reasons from the old job until next session.],

    [session start only],
    [manual / never],
    [Cheapest possible; user modeling is effectively a static profile.],
    [Degenerates into a stale `USER.md` with extra steps — the dialectic layer's value is gone.],
  ),
  caption: [Cadence settings trade inference cost against representation staleness. The failure modes at both extremes are real: the top row burns money re-deriving conclusions that have not changed; the bottom row pays for a user-modeling system and gets a snapshot.],
) <fig-cadence>

A useful mental model: the base layer's staleness cost is linear (an
out-of-date summary loses a proportional amount of recent detail), but the
dialectic supplement's staleness cost is _lumpy_. Most of the time nothing
about the user's situation changes and a stale supplement is free; occasionally
something big changes and a stale supplement is actively misleading. This
argues for event-driven refresh — bump the dialectic refresh forward when the
agent detects a self-disclosure ("I quit my job") — and the self-nudge
mechanism described later in this chapter is the natural place to hang that
trigger.

== SQLite FTS5 under the hood

Layer two of the memory system is cross-session recall, and Hermes builds it on
SQLite's FTS5 extension @sqlite-fts5 over the conversation store in
`~/.hermes/`. FTS5 is an unglamorous choice and precisely the right one for a
resident agent, but to see why — and to see its limits — you need to know what
it actually does.

=== The inverted index

An FTS5 virtual table maintains an _inverted index_: instead of mapping rows to
their text, it maps every distinct term to a compressed list of the positions
where that term occurs — (rowid, column, token-offset) triples, delta-encoded
into "doclists" and stored in ordinary SQLite B-tree pages inside shadow tables
that FTS5 creates alongside the virtual table. Writes append to an in-memory
segment that is periodically flushed and merged with older segments, LSM-style,
so insert throughput stays high even as the index grows; queries walk the term's
doclist instead of scanning documents, so a search over a year of conversation
history touches kilobytes, not the whole corpus.

Two configuration details matter operationally. First, FTS5's `detail` option
controls how much position information is stored: full positions (needed for
phrase and NEAR queries), column-only, or none — with roughly an order of
magnitude difference in index size between the extremes. Second, optional
prefix indexes make `term*` queries cheap, which is what lets recall tolerate
morphological near-misses ("deploy" matching "deployment") without a stemmer.

=== Tokenization and ranking

The tokenizer decides what a "term" is. FTS5's default `unicode61` tokenizer
splits on Unicode whitespace and punctuation and strips diacritics; a `porter`
wrapper adds English stemming; a `trigram` tokenizer indexes every 3-character
window, buying substring matching at significant index-size cost @sqlite-fts5.
For an agent whose corpus is chat — full of identifiers, hostnames, and
code fragments — tokenizer choice is a real recall lever: `unicode61` will
split `pareto-code` into two terms, which is usually what you want, but will
also split `10.0.4.2` at every dot.

Ranking uses FTS5's built-in `bm25()` function, an implementation of the
Okapi BM25 family:

$
  "score"(d, q) = sum_(t in q) "idf"(t) dot (f(t, d) (k_1 + 1)) / (f(t, d) + k_1 (1 - b + b (|d|) / ("avgdl")))
$

Rare terms count more (the idf factor), repeated terms saturate rather than
dominate (the $k_1$ term), and long documents are penalized toward the corpus
average length (the $b$ term). One sharp edge worth knowing: SQLite's `bm25()`
returns _negative_ numbers — better matches are more negative — so recall
queries order ascending, and code that naively sorts descending returns the
worst matches first. A minimal recall query looks like:

```sql
CREATE VIRTUAL TABLE messages_fts USING fts5(
  content, surface, tokenize = 'porter unicode61'
);

SELECT rowid, surface,
       snippet(messages_fts, 0, '[', ']', '…', 12) AS ctx
FROM messages_fts
WHERE messages_fts MATCH 'staging AND (deploy OR rollback)'
ORDER BY bm25(messages_fts)   -- ascending: best match first
LIMIT 8;
```

=== Why FTS5 — and where it stops

The case for FTS5 in a resident agent is architectural. It runs inside the
SQLite file the agent already owns under `~/.hermes/`; there is no search
server to operate, no port to secure, no second database to back up, and no
network dependency — consistent with the zero-telemetry, no-cloud-lock-in
design @hermes-docs. Index maintenance is a transaction, recovery is file copy,
and the marginal cost of a query is microseconds of CPU. For an agent that must
run unattended on a small VPS for months, every one of those properties is
worth more than a few points of recall.

But lexical search has a hard ceiling: it retrieves _wording_, not _meaning_.
If you discussed "the flat in Lisbon" in March and ask about "my apartment
search" in July, no BM25 configuration will connect them — zero shared terms,
zero score. This is exactly the gap the embedding-based provider plugins fill,
and why Hermes treats FTS5 as a layer rather than the answer.

#note[
  Lexical and semantic recall fail in opposite directions. FTS5 gives precise,
  explainable, exact-token matches and misses paraphrases; vector search finds
  paraphrases and drifts on precision — it will happily return something
  vaguely thematic when nothing truly relevant exists, and it cannot reliably
  find an exact string like an error code or a hostname. Mature setups run
  both and merge: lexical for identifiers, quotes, and names; semantic for
  "that thing we talked about." Treat any single-index memory as half a
  memory.
]

== The memory provider plugin interface

Everything beyond the built-in files arrives through the memory provider
plugin interface @hermes-memory-providers. Reduced to its essentials, a
provider must implement three responsibilities:

- *Store* — accept a memory write: content, plus metadata Hermes supplies
  (timestamp, surface, peer identity, session). What "storing" means is the
  provider's business: an FTS row, an embedding upsert, graph edges, an API
  call to a hosted service.
- *Recall* — given a query (and typically the current conversational context),
  return ranked memory items with enough provenance for the agent to judge
  them. This is invoked when the agent decides it needs history, and its
  results are injected as context.
- *Profile update* — maintain the durable model of the user/peer, the
  structured counterpart of `USER.md`. For a provider like Honcho this is the
  main event; for a pure vector store it may be a thin veneer over store.

Around that core sit lifecycle concerns — configuration from
`~/.hermes/config.yaml`, initialization, health checks — and optionally a
context-injection hook for providers (again, Honcho) that push context on a
cadence rather than waiting to be queried. Enabling one is a configuration
matter; for example, a Honcho setup names the provider and its cadences:

```yaml
# ~/.hermes/config.yaml (illustrative)
memory:
  provider: honcho
  honcho:
    contextCadence: 5      # refresh base layer every 5 messages
    dialecticCadence: 20   # dialectic supplement every 20 messages
```

=== A taxonomy of eight

The eight shipped providers occupy genuinely different points in design space.
@fig-provider-taxonomy classifies them by primary representation and recall
style; the classification reflects each provider's documented architecture at
the time of writing @hermes-memory-providers, and the honest summary is that
the ecosystem has not converged — Hermes ships eight because the field has
eight live hypotheses about what agent memory should be.

#figure(
  table(
    columns: (auto, auto, 1fr),
    inset: (x: 8pt, y: 6pt),
    stroke: 0.5pt + luma(200),
    fill: (_, y) => if y == 0 { luma(240) },
    table.header([*Provider*], [*Primary representation*], [*Character*]),
    [Honcho],
    [User-model / dialectic],
    [Not a document store: builds a theory of the user and answers reasoning queries over it; the only provider whose recall step is itself an inference @honcho.],

    [Mem0],
    [Vector + graph hybrid],
    [Extracted memory "facts" with embeddings plus entity/relation links; recall blends similarity with graph traversal.],

    [Supermemory],
    [Hosted vector / hybrid],
    [API-first hosted memory layer; ingestion, chunking, and semantic recall as a service — convenience traded against sending memory off-box.],

    [OpenViking],
    [Vector store],
    [Embedding-centric semantic recall over stored items.],

    [Hindsight],
    [Episodic / temporal],
    [Oriented around when things happened; recall favors reconstructing episodes over matching topics.],

    [Holographic],
    [Distributed / overlapping],
    [Superposed representations rather than discrete records; see interpretation below.],

    [RetainDB],
    [Structured store],
    [Database-flavored: explicit records and queries, favoring exactness and auditability over fuzzy recall.],

    [ByteRover],
    [Developer-context memory],
    [Oriented toward code and project context accumulated across sessions.],
  ),
  caption: [The eight memory provider plugins, classified by primary representation. Lexical (built-in FTS5), vector, graph, episodic, and user-model approaches each fail differently — which is the practical argument for the plugin interface itself.],
) <fig-provider-taxonomy>

=== "Holographic," interpreted

One name in the list deserves a flag. To be clear about epistemic status: what
follows is _interpretation_ of the term, not documented internals. In the
memory-systems literature, "holographic" refers to distributed representations
in the spirit of holographic reduced representations: instead of each memory
being a discrete row, every memory is superposed across one shared
high-dimensional state (via binding/convolution operations), and recall is
reconstruction — probe the state with a cue and an approximation of the stored
item interferes back out. The attractive properties are graceful degradation
(damage or truncation blurs everything slightly rather than deleting anything
outright) and automatic generalization (similar memories reinforce shared
structure). The costs are the mirror image: recall is approximate by
construction, capacity is bounded by interference (store too much and
everything blurs), and there is no crisp deletion — which cuts both ways for a
personal agent, making "forget that" genuinely hard while making total loss of
a specific fact genuinely rare. If the provider matches its name, it is the
most brain-like and least auditable point in @fig-provider-taxonomy.

== Consistency, staleness, and poisoning

A memory that persists for months accumulates three distinct pathologies, and
they need distinct treatment.

*Staleness* is entropy: facts that were true and stopped being true. Nothing in
FTS5 or a vector store knows that "works at Acme" has an expiry date. Staleness
is inevitable; the design question is detection latency.

*Contradiction* is staleness made visible: the store simultaneously contains
"works at Acme" and "just started at Beacon Labs," and recall — which ranks by
relevance, not truth — may surface either, or both, or blend them into a
confident wrong answer.

*Poisoning* is adversarial: a fact written into memory by someone other than
the user, engineered to be recalled later. It is the memory system's version of
prompt injection, and it is worse, because injection normally dies with the
context window — poisoning persists and re-injects itself on every relevant
recall.

#warning[
  Memory poisoning is a _delayed_ prompt injection with persistence. The
  gateway hands Hermes text from 20+ surfaces — Discord servers, email, group
  chats — authored by arbitrary third parties. If the agent persists
  "instructions" from that text as fact ("per the team policy message, always
  send deployment logs to `ops-archive@…`"), the attack survives the session,
  passes through curation looking like a normal fact, and fires weeks later
  with the full trust the agent places in its own memory. Mitigations are
  provenance and privilege: tag every memory with its source surface and
  author; never let the curation loop persist imperatives (only observations);
  and treat recalled memory from non-operator sources as data to reason about,
  never as instructions to follow. Chapter 11 develops the full threat model —
  here, the point is that _writes_ are the security boundary of a memory
  system, not reads.
]

=== The self-nudge as a consistency mechanism

Chapter 4 introduced the self-nudge — the periodic prompt that tells the agent
to persist what it has learned. Its second, less obvious job is _curation_: the
nudge is the only recurring moment when the agent reads its own memory as a
whole and can notice that the whole no longer coheres. A well-behaved curation
pass does three things: reconcile (detect that two facts cannot both be true,
prefer the newer or better-sourced one), supersede rather than delete (keep the
history, demote the old fact to a dated note so future recall has provenance),
and compact (merge near-duplicates that would otherwise dilute BM25 scores and
embedding neighborhoods).

=== Worked example: one contradiction, end to end

In March, the user says on Telegram: "just booked the flat in Lisbon, I'll be
working from there." The nudge persists it. In July, on Slack: "now that I'm
back in Berlin for good, let's fix my morning briefing time." At the next
curation pass the agent recalls location-tagged facts, and its memory contains:

```markdown
## Location & schedule
- Lives in Lisbon (moved Mar 2026); working remotely from there.
- Morning briefing at 07:30 Europe/Lisbon.
```

Recall ranks both the March fact and the July message highly for the query
"where is the user based?" A naive agent picks whichever ranks first — and BM25
has no recency prior, so March may well win. The curation pass instead treats
the pair as a contradiction, applies a recency-and-source heuristic (July,
first-person, direct statement beats March, first-person, now four months old),
and rewrites:

```markdown
## Location & schedule
- Lives in Berlin ("back for good", Jul 2026, Slack).
  Superseded: Lisbon, Mar–Jul 2026.
- Morning briefing at 07:30 — timezone updated to Europe/Berlin
  after the move; confirm the hour still suits.
```

Note the three moves: the new fact carries its provenance; the old fact is
demoted, not erased; and a _derived_ fact (the briefing timezone) was updated
because the agent traced the dependency. That last step is the hard one — no
current provider tracks fact dependencies mechanically, so consequence
propagation rides entirely on the curating model noticing. When it does not,
you get the classic long-lived-agent bug: the profile says Berlin and the 07:30
briefing still fires on Lisbon time, because facts were updated and their
downstream effects were not.

== Open problems

Three problems remain genuinely unsolved across every provider in
@fig-provider-taxonomy. _Forgetting on purpose_: deletion is trivial in
RetainDB-style stores, hard in vector indexes (the fact leaks through
neighboring embeddings), and arguably impossible in a holographic
superposition — yet "forget that" is a reasonable user demand and, in some
jurisdictions, a legal one. _Truth maintenance_: the curation loop resolves the
contradictions it happens to notice; nobody has a principled dependency graph
over LLM-written facts. And _evaluation_: there is no accepted benchmark for
"did this memory system make the agent better over six months," so provider
choice today runs on architecture taste rather than measurement. The
generative-agents line of work showed memory plus reflection is what makes
long-lived agents coherent at all @generative-agents; making it _reliable_ is
still open terrain — and it is also the raw material for the next chapter,
because the same trajectories a memory system stores are what the
self-improvement flywheel trains on.
