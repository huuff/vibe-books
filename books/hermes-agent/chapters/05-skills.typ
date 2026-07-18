#import "/lib.typ": *

= Skills: Learning by Doing

#chapsummary[How Hermes turns a hard-won solution into a named, reusable procedure document — written by the agent itself, loaded when it matters, refined every time it is used, and shareable through an open standard.]

Chapter 4 described how Hermes remembers _facts_: things about you, about your
systems, about past conversations. This chapter is about a different kind of
memory — memory of _procedure_. Knowing that your staging database lives at a
particular host is a fact. Knowing the twelve-step dance required to safely
restore a snapshot into it — which flags to pass, which service to pause
first, which error message is harmless and which one means stop — is a skill.
Facts fit in `MEMORY.md`. Procedures deserve a document of their own, and
Hermes gives them one.

A *skill* in Hermes is a reusable, named procedure document: a small file that
states what task it applies to, when it should be used, and the concrete
steps to follow, in an order and phrasing that a language model can execute
reliably @hermes-docs. Skills are not code and they are not fine-tuned
weights. They are structured prose — closer to a good runbook than to a
plugin — which is exactly why an LLM-based agent can both _write_ them and
_follow_ them. When Hermes recalls a skill at the right moment, the effect is
that the agent appears to have done this task many times before, because in a
meaningful sense it has: the document is the distilled residue of those
earlier attempts.

This is the second loop of Hermes's "grows with you" design. The memory loop
accumulates knowledge; the skill loop accumulates competence.

== Born from work, not written in advance

The most distinctive property of Hermes skills is where they come from. You
can write skills by hand, and the community writes plenty (we return to the
Skills Hub below), but the primary source is the agent itself: *after
completing a complex task, Hermes autonomously writes a skill document
capturing how it did it* @hermes-docs.

The trigger is the completion of work that was genuinely nontrivial — a task
that took multiple tool calls, a few wrong turns, some error messages, and a
final working path. At that point the agent has something valuable and
perishable in its context window: the full trajectory of what was tried, what
failed, and what succeeded. Left alone, that trajectory would be lost when the
session ends, and the next occurrence of the same task would replay the same
wrong turns at the same cost. Instead, Hermes performs a distillation step:
it re-reads its own trajectory, separates the incidental from the essential,
and writes the essential down as a procedure.

The distillation is the important part, and it is worth being precise about
what it removes and what it keeps:

- *Removed:* dead ends, retries, the specific values of one-off parameters,
  apologies and reasoning chatter, anything tied to the particular session.
- *Kept:* the ordering constraints that turned out to matter, the exact
  commands or tool invocations that worked, the checks that distinguish
  success from failure, and — critically — the traps. "If you see error X,
  it means Y, do Z" lines are the highest-value sentences in any skill,
  because they encode the expensive part of the original experience.

This mirrors what the research literature calls verbal self-reflection:
agents that convert episodic failure and success into linguistic feedback for
future attempts substantially outperform agents that start fresh each time
@reflexion. Hermes operationalizes the idea as a file on disk, which has a
pleasant consequence: the learning is inspectable. You can open the skill the
agent wrote, read it, and correct it — something you cannot do with learning
baked into model weights.

== The skill lifecycle

@fig-skill-lifecycle shows the whole loop. A task arrives that no existing
skill covers; the agent solves it the slow way, with reasoning and tools;
it distills a skill; the next matching task loads that skill and runs fast;
and each reuse is an opportunity to refine the document.

#figure(
  text(size: 9pt)[
    #let stage(title, sub) = rect(
      width: 6.6em,
      height: 4.6em,
      radius: 4pt,
      fill: luma(248),
      stroke: 0.7pt + luma(110),
      align(center + horizon)[
        #text(weight: "bold", size: 0.9em, title)
        #v(1pt)
        #text(size: 0.78em, fill: luma(80), sub)
      ],
    )
    #let arr = text(size: 1.2em, fill: luma(90), sym.arrow.r)
    #grid(
      columns: 9,
      column-gutter: 4pt,
      row-gutter: 8pt,
      align: center + horizon,
      stage([Encounter], [novel task, no skill matches]),
      arr,
      stage([Solve], [slow path: reasoning, tools, retries]),
      arr,
      stage([Distill], [agent writes a skill document]),
      arr,
      stage([Reuse], [next match loads the skill]),
      arr,
      stage([Refine], [edits from what reuse revealed]),
      grid.cell(colspan: 9)[
        #line(length: 92%, stroke: (
          paint: luma(120),
          thickness: 0.6pt,
          dash: "dashed",
        ))
        #v(2pt)
        #text(
          size: 0.85em,
          fill: luma(90),
        )[#sym.arrow.l.hook refinements are written back into the same document; the next reuse starts from the improved version]
      ],
    )
  ],
  caption: [The skill lifecycle. The slow path is paid once; every later
    occurrence of the task takes the fast path through the distilled document,
    and reuse feeds refinements back into it.],
) <fig-skill-lifecycle>

The economics of this loop are what make a resident agent different from a
session-scoped one. The first restore-the-staging-database task might cost
twenty minutes and thirty tool calls. The tenth costs a fraction of that,
because the skill collapses exploration into execution. And because Hermes is
long-running, "the tenth time" actually happens — the investment amortizes in
a way it never can for an agent whose memory ends with the tab.

== Anatomy of a skill document

Hermes skills follow the *agentskills.io* open standard @agentskills, which
keeps them deliberately boring: a directory per skill containing a `SKILL.md`
file — YAML frontmatter for machine-readable metadata, Markdown body for the
procedure — plus any support files the procedure needs. The frontmatter
carries three essential fields: a *name*, a one-line *description*, and
guidance on *when to use* the skill. The body carries the steps.

Here is a complete, realistic example — the kind of file Hermes writes for
itself after wrestling a release process into submission:

```markdown
---
name: release-hotfix
description: Cut and deploy a hotfix release for the api-server repo,
  from a clean main branch to a verified production rollout.
when_to_use: Use when the user asks to ship a hotfix, emergency patch,
  or urgent production fix for api-server. Do NOT use for regular
  scheduled releases (those go through the weekly release train).
---

# Cutting a hotfix release for api-server

## Preconditions — check these first
1. Confirm the fix is already merged to `main`. If the user gives you a
   branch instead, stop and ask whether to merge it first.
2. Run `git status` in the repo; the working tree must be clean.
3. Check that CI on `main` is green. A red main means stop — a hotfix on
   top of a broken build has caused outages here before.

## Steps
1. Read the current version from `VERSION`; a hotfix bumps the patch
   number only (1.14.2 -> 1.14.3).
2. Create the tag: `git tag -a v<version> -m "hotfix: <one-line summary>"`
   and push it. Pushing the tag is what triggers the release pipeline —
   do not run the deploy workflow by hand.
3. Watch the pipeline. The `build` and `staging-smoke` stages are
   automatic; the `production` stage waits for manual approval.
4. Before approving production, hit `/healthz` on staging and confirm
   the new version string is reported.
5. Approve, then watch the error-rate dashboard for 10 minutes.

## Traps
- If the pipeline fails in `staging-smoke` with "migration pending",
  it means the fix included a schema change. Hotfixes must not carry
  migrations; back out and escalate to the user.
- The tag push can be rejected with a shallow-clone error when run
  from a fresh checkout; fetch full history first (`git fetch
  --unshallow`).

## Success criteria
Production `/healthz` reports the new version and the error-rate
dashboard is flat 10 minutes after rollout.
```

Every section of this file earns its place. The `when_to_use` field is as
much about _negative_ scope as positive — the "do NOT use for regular
releases" sentence prevents the most likely misfire. The preconditions stop
the agent before it can do damage rather than after. The traps section
carries the expensive lessons. And the success criteria give the agent a
concrete test for "done", which is what separates a procedure an LLM follows
reliably from one it merely paraphrases.

#spec(
  (
    "Format",
    [One directory per skill; `SKILL.md` with YAML frontmatter plus optional support files],
  ),
  (
    "Required metadata",
    [`name`, `description`, when-to-use guidance @agentskills],
  ),
  ("Body", [Markdown: preconditions, numbered steps, traps, success criteria]),
  (
    "Author",
    [The agent itself (post-task distillation), the user, or the community],
  ),
  ("Standard", [agentskills.io — portable across agents that implement it]),
  ("Distribution", [Skills Hub; ordinary files, so also git, tarballs, chat]),
)

== Discovery: the right skill at the right moment

A library of procedures is only useful if the right one surfaces at the right
time, and this is a harder problem than it sounds. Loading every skill into
the context window on every message would drown the model in irrelevant
instructions and burn tokens; loading none would make the library dead
weight.

Hermes resolves this with a two-stage scheme that follows directly from the
metadata/body split in the standard @hermes-docs @agentskills. The
lightweight metadata of every installed skill — name, one-line description,
when-to-use guidance — is cheap enough to keep available as an index, so the
agent always knows _what it knows how to do_. The full body of a skill is
loaded only when an incoming task matches that guidance. In effect, the
frontmatter is the skill's advertisement and the body is its payload; the
agent reads the advertisements constantly and the payloads rarely.

This is why the `when_to_use` field deserves more care than any other line in
the file. It is written for the matching step, not for the execution step. A
vague trigger ("use for release tasks") causes both failure modes at once:
the skill fires on tasks it should not touch, and fails to fire on phrasings
it should catch. Good triggers name the user's likely words ("hotfix",
"emergency patch"), the artifacts involved (the repo name), and the explicit
exclusions.

Skill selection composes with everything else in the loop from Chapter 3: a
loaded skill does not bypass the agent's reasoning, it _steers_ it. The model
still perceives, reasons, acts, and observes — but with the procedure in
context, its action choices collapse onto the known-good path, and its
observations are checked against the skill's stated success criteria.

== Self-improvement through use

A skill document is a hypothesis about a procedure, and reuse is how the
hypothesis gets tested. Hermes skills *self-improve during use*: when
following a skill surfaces something the document got wrong or left out — a
flag that changed, a step that turned out to be unnecessary, a new failure
mode — the agent updates the document @hermes-docs. The refinement edge in
@fig-skill-lifecycle is not decoration; it is the mechanism by which a skill
converges from "what worked once" toward "what reliably works".

Refinement in practice looks like small diffs: a new trap appended after an
unfamiliar error was diagnosed, a step reworded after the old phrasing was
misread, a precondition added after the skill fired in a situation it should
have refused. Because skills are plain files under your Hermes data
directory, the history of these edits is yours to keep — putting the skills
directory under version control is a cheap way to watch your agent's
competence accrete, and to revert a refinement that made things worse.

#warning[
  Skills go stale, and a stale skill is worse than no skill. A procedure
  distilled in March encodes March's world: the deploy pipeline's stage
  names, the API's flags, the assumption that staging and production share a
  schema. When the world changes, the skill keeps steering the agent down
  the old path — confidently, because that is what skills are for. Worse, a
  skill can encode an assumption that was _never_ right: if the agent's one
  successful trajectory happened to work by coincidence (a flag that was
  ignored, a step that succeeded despite being wrong), distillation
  faithfully preserves the coincidence as doctrine. Treat agent-written
  skills the way you treat a new colleague's runbook: skim them when they
  are created, prune ones for tasks that no longer exist, and when a
  skill-guided task fails strangely, suspect the skill before you suspect
  the model. The self-refinement loop repairs skills that fail _visibly_;
  it cannot repair a skill that succeeds at doing the wrong thing.
]

== Portability and the Skills Hub

Because a skill is a self-contained directory in an open format, it travels.
The agentskills.io standard exists precisely so that a procedure written by
one agent — or one person — is not locked to it: any agent that implements
the standard can index the same frontmatter and follow the same body
@agentskills. Within the Hermes ecosystem, the *Skills Hub* is the shared
marketplace of such documents: community-contributed skills you can browse
and install, and a place to publish the ones your own agent has written
@hermes-docs.

The interesting consequence is social rather than technical. A skill is
distilled experience, so sharing skills is sharing experience without sharing
data. Nothing about your conversations, your memory files, or your
credentials leaves your server — the skill contains the procedure, not the
episodes that produced it. A team can maintain a common skill set for its
infrastructure the way it maintains runbooks today, except these runbooks are
executed rather than merely consulted, and they improve in the field.

The usual cautions about running other people's instructions apply with full
force, though. Installing a skill means installing text that will steer an
agent that holds your credentials and your tools. Read a community skill
before you install it exactly as you would read a shell script before piping
it to `sh` — Chapter 11 treats skills as an injection surface in the broader
threat model.

== The preconfigured library

Hermes does not arrive empty-handed: a fresh install ships with more than 40
pre-configured skills covering the ground most users hit in their first weeks
@hermes-docs — working with the built-in tool catalog (web research, browser
automation, image and speech generation), everyday operations (summarizing
inboxes, drafting and scheduling messages across the gateway surfaces),
developer workflows (repository triage, code review passes, release
mechanics), and self-management skills by which the agent maintains its own
memory and configuration.

These serve two purposes. The obvious one is a useful day-one agent. The
subtler one is pedagogy for the agent itself: the shipped skills are worked
examples of the format, and the distillation step visibly imitates their
structure — preconditions, steps, traps, success criteria — when it writes
new ones. They are also worked examples for _you_. Before writing a skill by
hand, read three or four of the shipped ones; the house style exists because
it is what the model executes most reliably.

Skills are procedures the agent carries with it. The next chapter turns to
where the agent meets you: the gateway, and how one identity stays coherent
across twenty messaging surfaces.
