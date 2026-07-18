#import "/lib.typ": *

= The Agent Loop and Tools

#chapsummary[How Hermes turns a language model into an agent: the perceive--reason--act--observe cycle, the context assembled on every turn, the 60+ built-in tools, MCP integration, programmatic tool calling with `execute_code`, and isolated subagents.]

A language model, on its own, does exactly one thing: it reads a context and produces text. Everything that makes Hermes feel like a colleague rather than a text box — checking a website, sending a Telegram message, editing a file on your server, remembering to follow up — comes from wrapping that single capability in a loop and handing it tools. This chapter dissects that loop, catalogues the tools, and explains the two mechanisms that make Hermes's tool use unusually efficient: programmatic tool calling and subagents.

== The loop: perceive, reason, act, observe

Every Hermes turn follows the same cycle. A message arrives from one of the gateway surfaces (Chapter 6) — that is *perception*. The agent assembles a context and asks the model what to do next — *reasoning*. The model either replies in natural language or emits a structured tool call — *action*. If a tool was called, its output is captured and appended to the context — *observation* — and the cycle repeats, without waiting for the user, until the model decides the task is done and produces a final reply.

#figure(
  {
    let c = rgb("#1a5276")
    let stage(name, desc) = rect(
      width: 7.8em,
      height: 4.8em,
      radius: 5pt,
      fill: c.lighten(92%),
      stroke: c + 1pt,
      inset: 5pt,
    )[#align(center + horizon)[#text(
        weight: "bold",
        size: 9.5pt,
      )[#name] #linebreak() #text(size: 7.5pt, fill: luma(60))[#desc]]]
    let arrow = text(size: 13pt, fill: c)[→]
    grid(
      columns: 7,
      align: horizon,
      column-gutter: 5pt,
      stage("Perceive", [input arrives from a gateway surface]),
      arrow,
      stage("Reason", [model plans the next step]),
      arrow,
      stage("Act", [reply, or call a tool]),
      arrow,
      stage("Observe", [tool result is captured]),
    )
    v(6pt)
    align(center)[
      #text(
        size: 8pt,
        fill: c.darken(10%),
      )[⟵ #h(4pt) the observation is appended to the context and the cycle repeats until the task is complete #h(4pt) ⟵]
    ]
  },
  caption: [The Hermes agent loop. A single user message can trigger many internal iterations of reason--act--observe before the final reply is sent.],
) <fig-agent-loop>

The structure in @fig-agent-loop is a direct descendant of the ReAct pattern, which showed that interleaving free-form reasoning traces with concrete actions and their observations makes language models markedly better at multi-step tasks than either pure chain-of-thought or pure action sequences @react. Hermes's contribution is not the pattern itself but the machinery around it: what goes into the context at each iteration, how large the action space is, and how the cost of iterating is kept down.

Two properties of the loop are worth internalising early:

+ *The model never executes anything.* It only emits a description of an action. The Hermes runtime validates that description, executes it inside the configured execution environment (Chapter 8), and feeds the result back. This separation is what makes sandboxing and permission control possible at all — a theme Chapter 11 returns to.
+ *The loop is bounded by context, not by turns.* Each observation consumes context-window tokens. A naive agent that fetches three large web pages has spent much of its window before it starts thinking. This pressure motivates both programmatic tool calling and subagents, described later in this chapter.

== What the model sees: context assembly

Before every reasoning step, Hermes rebuilds the model's context from several layers. Understanding this assembly explains most "why did it do that?" moments.

#spec(
  (
    "System prompt",
    [The agent's standing instructions: identity, behavioural rules, and per-surface conventions from `~/.hermes/config.yaml`.],
  ),
  (
    "Memory",
    [The contents of `MEMORY.md` and `USER.md`, plus provider-supplied context such as the Honcho profile (Chapter 4).],
  ),
  (
    "Skills",
    [Descriptions of applicable skill documents, so the model knows which learned procedures exist and can pull one in when relevant (Chapter 5).],
  ),
  (
    "Tool schemas",
    [Machine-readable signatures for every enabled tool — built-in, MCP-provided, or skill-associated.],
  ),
  (
    "Conversation",
    [The recent message history for the current session, followed by the accumulated tool calls and observations of the current loop.],
  ),
)

The important consequence: tools, skills, and memory are not separate subsystems the model "queries". They are all just text injected into the same window, refreshed every turn. When you add an MCP server or when the agent writes a new skill after a task, the very next turn already sees the new capability — no restart, no retraining. The flip side is that everything competes for the same finite window, which is why Hermes requires a minimum context length of 64,000 tokens from any model it runs on @hermes-docs.

== The built-in tool catalog

Hermes ships more than sixty built-in tools @hermes-github. Enumerating them individually would date this book quickly; the groups are stable and tell you what the agent can reach without any configuration.

#figure(
  table(
    columns: (auto, 1fr),
    align: (left, left),
    stroke: 0.5pt + luma(200),
    inset: (x: 8pt, y: 6pt),
    fill: (_, y) => if y == 0 { luma(240) },
    table.header([*Group*], [*What it covers*]),
    [Web & search],
    [Web search, page fetching and extraction, structured lookups. The agent's window onto the live internet.],

    [Media generation],
    [Image generation, text-to-speech, and related synthesis tools — the agent can answer with a diagram or a voice note, not only text.],

    [Browser automation],
    [Driving a real browser: navigating, clicking, filling forms, taking screenshots, and *vision* — reading those screenshots — for sites without an API.],

    [Filesystem & code],
    [Reading, writing, and searching files; running shell commands; executing code inside the configured terminal backend (local, Docker, SSH, or serverless — Chapter 8).],

    [Communication & scheduling],
    [Sending messages out through any connected gateway surface, and the built-in cron scheduler for unattended, recurring jobs.],
  ),
  caption: [The built-in tool catalog, grouped. Individual tool names evolve; the groups are the durable mental model.],
) <fig-tool-catalog>

The groups in @fig-tool-catalog compose freely inside one loop. A single request — "find out when the ferry strike ends and put a reminder in my calendar the day before" — can traverse web search, page extraction, and the scheduler without the user seeing any seams.

#history[Teaching models to call tools at all was once a research problem: Toolformer demonstrated in 2023 that a model could learn *when* to call an API and how to fold the result into its own generation @toolformer. Three years later the frontier has moved from "can it call a tool?" to the questions this chapter spends its second half on: how to call *many* tools cheaply, and how to keep a large action space safe.]

== Extending the catalog with MCP

Sixty tools cannot cover your company's internal issue tracker or your home automation quirks. For that, Hermes speaks the Model Context Protocol, the open standard for connecting language-model applications to external tool servers @mcp. An MCP server is a small process that advertises tools (and resources) over a standard interface; Hermes connects to it, reads the advertised schemas, and merges them into the tool list assembled each turn — from the model's point of view an MCP tool is indistinguishable from a built-in.

This has two practical payoffs. First, ecosystem reuse: any MCP server written for any MCP-capable client works with Hermes unchanged, so integrations for databases, ticketing systems, cloud APIs, and hundreds of other services are available off the shelf. Second, a clean trust boundary: MCP servers run as separate processes, declared explicitly in your configuration, so "what external systems can my agent touch?" has a short, auditable answer.

#warning[Every tool you add is attack surface as well as capability. A tool that reads untrusted content (web pages, inbound email) feeding a loop that can also *act* (send messages, run code) is the classic confused-deputy setup. Be deliberate about which MCP servers you enable, especially on surfaces where strangers can message your agent. Chapter 11 treats this threat model in full.]

== Programmatic tool calling: `execute_code`

The standard tool-calling loop has a hidden cost. Every tool call is one full inference round trip: the model reads the entire context, emits one call, waits, reads the result, and reasons again. A five-step pipeline means five model invocations — and every intermediate result, however bulky or mechanical, flows through the context window and back through the model.

Hermes's answer is *programmatic tool calling* via the `execute_code` tool. Instead of emitting five separate calls, the model writes one code snippet in which tools are exposed as ordinary functions. The runtime executes the snippet inside the sandboxed execution environment, running the whole pipeline locally, and only the snippet's final output returns to the model. One inference call replaces five, and the intermediate data never touches the context window.

Concretely, suppose you ask over Slack: "total up this week's sales from the three regional CSV exports and post the top five products to `#sales`." With plain tool calling the loop looks like:

+ Fetch the EU export — the full CSV lands in context.
+ Fetch the US export — likewise.
+ Fetch the APAC export — likewise.
+ Reason over thousands of raw rows to sum and rank them — slow, expensive, and arithmetic in a language model's head is error-prone.
+ Call the messaging tool to post the result.

Five round trips, three large files through the window, and the risky step — arithmetic — done by the least suitable component. With `execute_code`, the model instead emits a single action (function names illustrative):

```python
regions = ["eu", "us", "apac"]
rows = []
for r in regions:
    csv_text = tools.web_fetch(f"https://internal.example.com/sales/{r}.csv")
    for line in csv_text.strip().splitlines()[1:]:
        product, region, amount = line.split(",")
        rows.append((product, float(amount)))

total = sum(a for _, a in rows)
by_product = {}
for product, a in rows:
    by_product[product] = by_product.get(product, 0) + a
top5 = sorted(by_product.items(), key=lambda kv: -kv[1])[:5]

report = "\n".join(f"{p}: {a:,.0f}" for p, a in top5)
tools.send_message("slack", channel="#sales",
                   text=f"Weekly total: {total:,.0f}\nTop 5:\n{report}")
print(f"posted; {len(rows)} rows across {len(regions)} regions")
```

One inference call. The three CSVs are fetched, parsed, and aggregated inside the sandbox; the arithmetic is exact because Python did it; and the only thing the model observes afterwards is the one-line `print` confirming success. Latency drops roughly in proportion to the round trips saved, token cost drops with the intermediate data kept out of context, and reliability *rises*, because loops and sums moved from probabilistic generation into deterministic code.

#note[*When to expect which mode.* Plain tool calling shines when the next step genuinely depends on model judgement of the previous result — reading a page and deciding whether it answers the question. `execute_code` shines when the pipeline shape is known up front and the intermediate data is mechanical: fan-out fetches, filtering, aggregation, format conversion, batch messaging. Hermes uses both, and the model chooses per task; you will see `execute_code` appear whenever a task smells like a script rather than a judgement call.]

Because the snippet runs inside the configured execution environment, it inherits that environment's isolation — in a hardened Docker backend that means a read-only root filesystem and dropped Linux capabilities (Chapter 8). Code written by the model is treated with exactly the suspicion it deserves.

== Subagents: parallel, isolated workstreams

The loop in @fig-agent-loop is sequential, and sometimes that is the wrong shape. Researching four vendors, or refactoring while a long test suite runs, wants concurrency. Hermes can spawn *subagents*: child agent instances, each with its own loop, its own fresh context, and its own slice of the task, running in parallel while the parent coordinates.

Isolation is the point as much as parallelism:

- *Context isolation.* Each subagent starts with only its delegated brief. Ten fetched pages of vendor documentation stay in the subagent's window; the parent receives a paragraph of conclusions. This is the same economy `execute_code` buys for data, applied to reasoning.
- *Failure isolation.* A subagent that wedges on a broken website is abandoned without contaminating the parent's state.
- *Permission isolation.* A subagent can be granted a narrower tool set than its parent — a research child needs web tools, not the ability to message your contacts.

The pattern to reach for: when a task decomposes into independent pieces whose *details* you don't need — only their conclusions — delegate the pieces and keep the parent loop clean. The parent's context then reads as a tidy sequence of briefs and summaries instead of a swamp of raw observations.

== Where this leaves us

The agent loop is deliberately simple — perceive, reason, act, observe — and everything else in this chapter is economics: context assembly decides what the model knows each turn, the tool catalog and MCP decide what it can do, and `execute_code` and subagents decide how cheaply it can do a lot of it. What the loop cannot do by itself is *get better over time*: nothing here persists past the end of a session. That is the job of memory, which the next chapter takes up, and of skills, which follow in Chapter 5.
