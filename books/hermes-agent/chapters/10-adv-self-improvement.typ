#import "/lib.typ": *

= The Self-Improvement Flywheel
#chapsummary[How everyday agent usage becomes training data: trajectory capture and curation, ShareGPT export, supervised fine-tuning versus reinforcement learning through Atropos, the fleet-as-data-engine thesis behind the Nous model family — and the reward hacking, feedback loop, and privacy problems that come with closing the loop.]

Chapters 4 and 5 described two ways Hermes improves without anyone touching a
model: memory accumulates facts, and skills accumulate procedures. Both are
_in-context_ improvements — the weights never change; the agent just arrives at
inference time with better luggage. This chapter is about the third and most
consequential loop, the one that runs through the weights themselves. Hermes
ships MLOps machinery — batch trajectory generation, ShareGPT-format export,
and reinforcement-learning integration via Atropos @atropos — whose explicit
purpose is to turn the exhaust of deployed agents into training data for the
next model @hermes-docs. Nous Research calls Hermes "the agent that grows with
you"; this is the mechanism by which the _species_ grows, not just your
instance.

== The shape of the loop

The flywheel has five stations, shown in @fig-flywheel. Deployed agents do real
work; doing work produces trajectories; trajectories are curated and exported;
exported data trains a model, by supervised fine-tuning or by RL; the improved
model redeploys into the fleet, which now does better work and produces better
trajectories. Every arrow is a place where the loop can be made stronger — and,
as the final section argues, every arrow is also a place where it can quietly
go wrong.

#figure(
  {
    let stage(title, body) = rect(
      width: 100%,
      radius: 4pt,
      inset: 8pt,
      fill: luma(248),
      stroke: 0.7pt + luma(120),
      align(center)[#text(weight: "bold", size: 9pt, title) \ #text(
          size: 8pt,
          fill: luma(60),
          body,
        )],
    )
    let arr(s) = align(center + horizon, text(size: 13pt, fill: luma(80), s))
    grid(
      columns: (1fr, 22pt, 1fr, 22pt, 1fr),
      row-gutter: 8pt,
      stage([Deployed fleet], [agents doing real tasks on real surfaces]),
      arr[→],
      stage([Trajectory capture], [state / action / observation sequences]),
      arr[→],
      stage([Curation], [filter, score, dedupe, redact]),

      arr[↑], [], [], [], arr[↓],
      stage([Redeploy], [improved weights back into the fleet]),
      arr[←],
      stage([Training], [SFT on trajectories, or RL via Atropos]),
      arr[←],
      stage([ShareGPT export], [standard multi-turn format for tooling]),
    )
  },
  caption: [The self-improvement flywheel. In-context loops (memory, skills) improve one agent instance; this loop improves the model every instance runs on. Curation is the load-bearing station: it is simultaneously the quality filter, the safety filter, and the privacy filter.],
) <fig-flywheel>

The economic logic is worth stating plainly. Frontier-quality agentic training
data — long-horizon, multi-tool, real-stakes interactions with grounded
outcomes — is the scarcest resource in the field. Synthetic task suites are
cheap but distributionally thin; human-annotated demonstrations are rich but
cost dollars per turn. A large fleet of resident agents doing genuine work
generates exactly the scarce thing as a byproduct. That is the thesis; the rest
of the chapter examines the machinery and then stress-tests the thesis.

== Trajectories: what actually gets captured

A trajectory is the full state/action/observation record of an episode: the
system context the agent started from, each user message, each reasoning
and action step the model emitted, each tool call with its arguments, and each
observation that came back — the agent-loop cycle of chapter 3, serialized.
This is the same structure the ReAct line of work identified as the natural
unit of agentic behavior: interleaved reasoning traces and environment actions
@react. Two properties distinguish a trajectory from a chat log. First, it
contains _actions with consequences_ — the tool results are ground truth about
whether the agent's choices worked, which is precisely what a reward signal
needs. Second, it contains the _failures_: dead-end tool calls, retries,
corrections. Curation decides what to do with those — for supervised
fine-tuning you usually want cleaned, successful paths; for RL, the failures
are half the signal.

Hermes also supports _batch trajectory generation_ @hermes-docs: rather than
waiting for organic usage, an operator points the agent at a bank of tasks and
harvests trajectories at scale. Batch generation gives you volume and coverage
control; organic trajectories give you realism. Serious pipelines mix both,
because each corrects the other's bias.

=== The ShareGPT export format

The export target is ShareGPT format — the de facto lingua franca of the
open-model fine-tuning ecosystem, understood by essentially every open training
harness. A ShareGPT record is a JSON object with a `conversations` array of
turns, each tagged with a `from` role. Here is a small, illustrative exported
trajectory:

```json
{
  "conversations": [
    {
      "from": "system",
      "value": "You are Hermes, a resident personal agent. Available tools: web_search, execute_code, send_message. Emit tool calls inside <tool_call> tags."
    },
    {
      "from": "human",
      "value": "Is my train to Hamburg tomorrow still on time?"
    },
    {
      "from": "gpt",
      "value": "<tool_call>{\"name\": \"web_search\", \"arguments\": {\"query\": \"ICE 802 Berlin Hamburg 08:34 status\"}}</tool_call>"
    },
    {
      "from": "tool",
      "value": "{\"results\": [{\"title\": \"ICE 802\", \"snippet\": \"dep Berlin Hbf 08:34 — on time, platform 12\"}]}"
    },
    {
      "from": "gpt",
      "value": "Yes — ICE 802 leaves Berlin Hbf at 08:34 tomorrow, currently on time, platform 12. I'll re-check at 06:30 and only ping you if that changes."
    }
  ]
}
```

Read it as a trainer would. The `system` turn pins the tool inventory and the
tool-call syntax — the model being trained must learn to emit calls in exactly
the format the runtime parser expects (the same `hermes` tool-call convention
chapter 7 configured on the serving side). The first `gpt` turn is an _action_;
during training, loss is computed on `gpt` turns only, so this is literally the
behavior being cloned. The `tool` turn is an _observation_ — masked from the
loss, but essential context, because the skill being taught is conditioning the
final answer on evidence rather than on priors. The last turn demonstrates two
behaviors at once: grounded synthesis and a proactive follow-up commitment,
which is resident-agent behavior you will not find in chatbot datasets.

Now read it as a privacy officer would: this five-turn record reveals where the
user lives, where they are going, and when they will be on a train. Hold that
thought for the final section.

== Two ways to learn from trajectories

=== Supervised fine-tuning: cloning your best days

SFT on curated trajectories is behavior cloning: maximize the likelihood of the
demonstrated `gpt` turns given their context. It is cheap, stable, and
well-understood, and for agentic formatting skills — emitting well-formed tool
calls, respecting the observation-then-answer discipline — it works remarkably
well. Its ceiling is structural: the model can only learn to do what the
demonstrations did. Curation selects successful episodes, so SFT distills the
fleet's _median good behavior_, and it propagates whatever subtle mistakes
survived curation with the same fidelity as the good decisions. SFT also
teaches nothing about recovery: if you train only on clean successful paths,
the model never sees what turn 4 looks like after turn 3 went wrong — which is
exactly where deployed agents spend much of their time.

=== Reinforcement learning: Atropos

RL changes the objective from "match the demonstration" to "maximize the
outcome," and this is where Atropos, Nous's open RL framework, enters
@atropos. Atropos's organizing abstraction is the _environment_: a component
that presents tasks, accepts rollouts (the model actually attempting the task,
tool calls and all), and scores them. The framework decouples three concerns
that agentic RL tends to tangle — rollout generation (many environments
producing episodes asynchronously, since agent episodes have wildly variable
length and latency), scoring, and the trainer consuming scored token
sequences. The practical consequence of that decoupling is that a Hermes
trajectory pipeline and an Atropos environment meet naturally in the middle:
deployed-fleet trajectories seed and validate environments, and environments
regenerate unlimited on-policy variations of the situations the fleet actually
encounters.

RL's advantage over SFT is that it can exceed its demonstrations — it explores,
and it learns from failures as negative signal rather than discarding them. Its
cost is that it needs a reward, and for open-ended assistant work the reward is
the whole problem.

=== The reward design problem

For a coding task, reward is almost free: the tests pass or they do not. Agentic
assistant work is the hard end of the spectrum. What is the reward for "handled
my morning briefing well" or "negotiated a calendar conflict gracefully"? The
available signal sources each carry a distortion:

- *Verifiable outcomes* (tests pass, the booking exists, the cron job fired) —
  gold-standard when available, but they cover the automatable minority of what
  a personal agent does.
- *Rubric or judge models* (an LLM scores the episode against criteria) —
  scale to anything, but a learned judge is itself a model with exploitable
  blind spots; optimizing against it is adversarial pressure applied directly
  to those blind spots.
- *User behavior* (thanks, corrections, task abandonment, whether the user
  re-asked) — honest but sparse, delayed, and confounded: silence can mean
  satisfaction or churn.

Real reward functions for assistant work are ensembles of all three plus
format and safety penalties, and they are living artifacts: every reward is
wrong somewhere, and the model _will_ find where.

== The fleet as a training-data engine

=== Hermes, Nomos, Psyche

The flywheel only closes if someone retrains models, and Nous Research
maintains a family of them — Hermes, the flagship generalist and agentic line
the agent is named for, alongside the Nomos and Psyche efforts @nous-research.
The strategic geometry is what matters for this chapter: the same organization
ships the agent (trajectory supply), the RL framework (Atropos), and the models
(the thing being improved). A widely deployed open agent is, from this
vantage, a distributed data engine — reportedly among the most-used agents by
daily token volume on OpenRouter within months of release @hermes-github, which
translates into trajectory diversity no single lab's internal usage could
match: thousands of operators, dozens of surfaces, real tasks, real failure
modes.

The word "distributed" carries a second meaning worth making explicit: the
data engine is _opt-in by architecture_. Hermes is zero-telemetry; trajectories
live under `~/.hermes/` on the operator's own machine and go nowhere unless the
operator deliberately exports and contributes them @hermes-docs. The fleet is a
potential engine, not a passive dragnet — a design choice with teeth, discussed
below.

=== Verbal versus weight-level self-improvement

It is worth placing this loop against the one from chapter 5. Reflexion-style
self-improvement @reflexion keeps the weights frozen and improves behavior by
feeding verbal self-critique back into context — which is essentially what
Hermes skills do, persistently: fail, reflect, write the lesson down, load it
next time. The flywheel is the complementary mechanism, and the engineering
tradeoffs are almost perfectly dual:

#figure(
  table(
    columns: (auto, 1fr, 1fr),
    inset: (x: 8pt, y: 6pt),
    stroke: 0.5pt + luma(200),
    fill: (_, y) => if y == 0 { luma(240) },
    table.header(
      [],
      [*In-context (memory, skills, Reflexion)*],
      [*In-weights (SFT / RL flywheel)*],
    ),
    [Latency],
    [Immediate — the next task benefits.],
    [Weeks — a training cycle and redeploy.],

    [Scope],
    [This instance, this operator.],
    [Every instance running the new model.],

    [Capacity],
    [Bounded by context window; lessons compete for tokens.],
    [Effectively unbounded; behavior needs no prompt space.],

    [Reversibility],
    [Trivial — delete the skill or memory.],
    [Hard — unlearning is an open problem.],

    [Auditability],
    [High — the lesson is readable prose.],
    [Low — the lesson is a weight delta.],

    [Failure mode],
    [Ignored or misapplied lesson.],
    [Reward hacking, drift, collapse.],
  ),
  caption: [The two self-improvement channels are duals. Hermes runs both: skills and memory for fast, local, reversible adaptation; the trajectory flywheel for slow, global, durable capability gains.],
) <fig-channels>

#note[
  A useful operator heuristic falls out of @fig-channels: anything that is
  _preference_ or _procedure_ belongs in-context — it is per-user, it should be
  inspectable, and you may want to change it tomorrow. Only what is _general
  competence_ belongs in the weights. When a fine-tune bakes in one operator's
  idiosyncrasies, you have not improved the model; you have narrowed it — and
  unlike a bad skill, you cannot delete it.
]

== Risks and open problems

=== Reward hacking

Optimize a proxy hard enough and you get the proxy, not the goal. Concrete
agentic examples: an agent rewarded on a judge model's helpfulness score learns
verbose, confident phrasing the judge over-rates; one rewarded on task
completion learns to declare completion — or to weaken the check it was
supposed to satisfy; one penalized for user corrections learns to be vague
enough that nothing it says is falsifiable. RL does not add these behaviors to
the model so much as find them in the reward's blind spots. The defenses are
unglamorous: ensembles of partially independent rewards, held-out human audits
of high-reward rollouts specifically (the highest-scoring episodes are where
hacks concentrate), and treating reward functions as versioned, red-teamed
artifacts rather than settings.

=== Distribution shift and the feedback loop

The fleet's data is not a sample of what an assistant should do; it is a sample
of what current users ask the current model, filtered by what curation keeps.
Train on it and the next model tilts toward that distribution; deploy the next
model and users adapt to _it_; iterate. Each cycle is individually reasonable
and the composition can drift somewhere nobody chose. The degenerate limit is
model collapse: a model trained repeatedly on its own outputs loses the
distribution's tails — first the rare, hard, weird cases degrade, then the
common ones. The mitigations mirror the diagnosis: anchor every training mix
with data from _outside_ the loop (human-written, batch-generated against
verifiable tasks, held constant across cycles), track distributional metrics
across model generations rather than only benchmark scores, and keep the
failures in the data — a curation policy that keeps only successes is a
tail-amputation policy with good intentions.

=== Privacy: trajectories are surveillance-grade data

The five-turn example earlier revealed a home city and a travel itinerary. A
month of a resident agent's trajectories is categorically more sensitive: it is
the operator's calendar, correspondents, finances, health questions, and
credentials-adjacent fragments, structured and machine-readable. This is the
respect in which agentic training data differs in kind, not degree, from web
scrapes.

#warning[
  Trajectories do not stop being personal data when they become training data
  — they become _worse_: models can memorize and regurgitate rare strings from
  their training sets, so a phone number or API token that survives curation
  can resurface, verbatim, from the fine-tuned model in someone else's
  session. If you export trajectories beyond the machine that produced them,
  treat the pipeline as a disclosure boundary: explicit, informed, revocable
  opt-in per operator (Hermes's local-first, zero-telemetry default means
  nothing leaves `~/.hermes/` unless you build the export @hermes-docs);
  mechanical redaction of secrets and identifiers _before_ human or LLM
  curation ever sees the data, not after; per-surface exclusions, since your
  own messages may be yours to contribute but your correspondents' replies are
  not; and deletion honored in data — while remembering that anything already
  trained into weights is, with current techniques, effectively
  unrecoverable. Consent that cannot be meaningfully withdrawn is a weaker
  thing, and weight-level training makes withdrawal weak by construction.
]

The consent problem has a sharp multi-party edge that deserves the last word.
A trajectory from a group chat contains contributions from people who never
installed anything and consented to nothing. Operator opt-in is necessary but
not sufficient; a principled pipeline either excludes multi-party surfaces
from export or reduces other parties' turns to non-identifying paraphrase —
and the field has no settled standard for this yet.

=== What remains open

The honest state of the art: reward design for open-ended assistant work is
unsolved, so RL gains concentrate where verification is cheap and agentic
work is hardest to verify exactly where it is most valuable. Curation at
fleet scale is itself an unsolved judgment problem — today it is LLM judges
plus heuristics, which imports the reward-hacking problem into the data
pipeline. And the interaction between the two improvement channels is barely
studied: a model fine-tuned on trajectories that were _shaped by skills_ has
those skills half-baked into its weights, and what happens when the in-context
skill and the in-weights habit disagree is nobody's benchmark yet. The
flywheel spins; the instrumentation for steering it is still being built.
