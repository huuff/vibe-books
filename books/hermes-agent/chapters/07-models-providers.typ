#import "/lib.typ": *

= Models and Providers

#chapsummary[How Hermes connects to language models: the Nous Portal, OpenRouter, and self-hosted endpoints, plus tool-call parsers, context-length detection, and cost-aware routing.]

Hermes is model-agnostic by design. The agent loop, the memory system, the skills library, and the gateway all sit above a provider abstraction: any model that speaks an OpenAI-compatible chat-completions dialect and can emit structured tool calls will drive the agent. In practice Hermes supports more than forty providers out of the box — from frontier API vendors such as Anthropic, Vertex AI, AWS Bedrock, and Azure AI Foundry, through first-class API-key providers like Fireworks, Novita, xAI, DeepSeek, Moonshot, and NVIDIA NIM, down to a llama.cpp server running on the same machine as the agent @hermes-providers.

This chapter organizes that breadth into three practical paths, shows the configuration for each, and then covers the two things that most often trip people up when they stray from the defaults: tool-call parsers and context length. It closes with the routing machinery — fallbacks, OpenRouter provider routing, and the Pareto Code Router — that turns "a model" into "a resilient, cost-aware model policy."

== Three ways to get a model

Every Hermes installation ultimately needs an endpoint, a model identifier, and credentials. There are three broad ways to supply them.

=== Nous Portal (recommended)

The Nous Portal is the path the installer steers you toward, and for good reason: a single OAuth flow (`hermes setup --portal`) authenticates you once and unlocks access to more than three hundred models — Claude, GPT, Gemini, DeepSeek, Qwen, Kimi, MiniMax, Grok, and the Nous family among them — behind one account and one bill @hermes-providers. There are no API keys to provision, rotate, or leak into a dotfile.

The Portal also bundles a *Tool Gateway*: hosted execution for tools such as web search and image generation that would otherwise each require their own third-party API key. For a new user this collapses the setup checklist from "sign up with five vendors" to "log in once." You can switch among Portal models at any time with `hermes model`, or mid-conversation with the `/model` command.

=== OpenRouter (the default router)

OpenRouter is Hermes's default multi-provider router. One API key fronts more than two hundred models from dozens of upstream vendors, with unified billing and — importantly for the routing features later in this chapter — per-provider metadata about price, throughput, and latency @hermes-providers. If you already have an OpenRouter account, pasting its key into `~/.hermes/.env` is the fastest route to a working agent.

The practical difference from the Portal is one of scope. OpenRouter is a model marketplace; the Portal is an integrated account that also carries the Tool Gateway and Nous's own model family. Many users run both: Portal as the primary, OpenRouter as a fallback or for a specific model the Portal does not carry.

=== Self-hosted and local models

The third path keeps inference entirely under your control. Hermes speaks to Ollama, vLLM, SGLang, llama.cpp's `llama-server`, LM Studio, and generically to *any* endpoint that implements the OpenAI-compatible `/v1/chat/completions` API @hermes-providers. This is the natural choice when the agent handles data that must not leave your network, when you want zero marginal cost per token, or when you are running a fine-tuned model of your own — perhaps one trained on the very trajectories this agent produced, a loop chapter 10 examines in detail.

Self-hosting is also the path with the most sharp edges. A hosted API hands you a model that is already configured to emit tool calls and advertises its context window; a local server does neither unless you tell it to. The next two sections deal with exactly those edges.

#figure(
  table(
    columns: (auto, 1fr, 1fr, 1fr),
    inset: (x: 8pt, y: 6pt),
    stroke: 0.5pt + luma(200),
    fill: (_, y) => if y == 0 { luma(235) },
    table.header(
      [*Aspect*], [*Nous Portal*], [*OpenRouter*], [*Self-hosted / local*]
    ),
    [Setup],
    [One OAuth login (`hermes setup --portal`)],
    [One API key in `~/.hermes/.env`],
    [Run a server; point Hermes at its URL],

    [Model count],
    [300+ across major vendors],
    [200+ across dozens of vendors],
    [Whatever you can serve],

    [Billing],
    [Single Nous account],
    [Single OpenRouter account],
    [Hardware and electricity only],

    [Extras],
    [Tool Gateway (hosted web search, image generation, ...)],
    [Provider routing by price, throughput, or latency; Pareto Code Router],
    [Full data locality; fine-tuned and custom models],

    [Tool calls],
    [Preconfigured],
    [Preconfigured],
    [You must enable a tool-call parser on the server],

    [Context length],
    [Known to Hermes automatically],
    [Known to Hermes automatically],
    [Often needs explicit config or a `/models` endpoint],

    [Best for],
    [New users; one-account simplicity],
    [Model breadth; cost-aware routing],
    [Privacy, air-gapped setups, custom models],
  ),
  caption: [The three provider paths compared. They are not exclusive — a common pattern is Portal or OpenRouter as primary with a local model as an offline fallback, or the reverse.],
) <fig-provider-paths>

@fig-provider-paths summarizes the trade. The columns are deliberately not ranked: a research lab with an H100 box and confidentiality obligations will read it top-to-bottom differently than someone who wants a working agent in five minutes.

== Configuring a provider in config.yaml

Provider configuration lives in `~/.hermes/config.yaml`, with secrets kept separately in `~/.hermes/.env`. For hosted providers the configuration is usually a model name and nothing else. A custom or local endpoint needs slightly more. The following example points Hermes at a vLLM server on the local network:

```yaml
# ~/.hermes/config.yaml — custom OpenAI-compatible endpoint
model:
  provider: openai-compatible
  base_url: "http://192.168.1.50:8000/v1"
  model: "NousResearch/Hermes-4-70B"
  api_key_env: LOCAL_VLLM_KEY   # resolved from ~/.hermes/.env
  context_length: 131072        # optional; see auto-detection below
```

Three things are worth noting. First, the `base_url` ends at `/v1` — Hermes appends `/chat/completions` itself, and a doubled or missing version segment is the most common cause of an immediate 404. Second, the API key is referenced indirectly via an environment variable name rather than pasted into the YAML; `config.yaml` is the file you will someday paste into a bug report, and `.env` is the file you will not. Third, `context_length` is optional here only because it may be detected automatically — a subject we return to shortly.

The second worked example configures resilience. `fallback_providers` declares an ordered chain of backups that Hermes walks when the primary provider fails — an outage, a rate limit, an exhausted quota:

```yaml
model:
  provider: nous-portal
  model: "hermes-4-405b"

fallback_providers:
  - provider: openrouter
    model: "deepseek/deepseek-v3"
  - provider: openai-compatible
    base_url: "http://localhost:11434/v1"   # Ollama
    model: "qwen3:32b"
```

The ordering encodes a policy: prefer the frontier model, degrade to a strong hosted alternative, and in the worst case fall back to a local model that works even when the internet does not. For a resident agent that is expected to answer a Telegram message at 3 a.m., this chain is the difference between a degraded reply and no reply. Keep the chain short and deliberate — two or three entries — because each fallback the agent silently absorbs is also an incident you did not notice.

== Tool-call parsers

An agent is only an agent because the model can *act*, and it acts by emitting tool calls: structured requests, typically JSON, that Hermes parses and executes. Hosted APIs handle this server-side and return tool calls as a distinct, already-parsed field in the response. A raw open-weights model does no such thing. It was trained to emit tool calls inside its text output using some model-specific convention — special tokens, XML-ish tags, a JSON block in a particular position — and *someone* has to extract them.

That someone is the inference server, and it only does the job if asked. This is why the self-hosted path has mandatory flags:

```bash
# vLLM: enable tool-call extraction with the Hermes-format parser
vllm serve NousResearch/Hermes-4-70B \
  --enable-auto-tool-choice --tool-call-parser hermes

# llama.cpp: apply the model's chat template, incl. tool-call syntax
llama-server -m hermes-4-70b.gguf --jinja

# SGLang: parse Qwen-convention tool calls (for Qwen-family models)
python -m sglang.launch_server --model Qwen/Qwen3-32B \
  --tool-call-parser qwen
```

The parser name must match the *model family's* trained convention, not your preference: a Hermes-family model emits Hermes-format tool calls, a Qwen model emits Qwen-format ones, and pointing the wrong parser at either yields nothing. llama.cpp's `--jinja` flag is the same idea from the other direction — it tells the server to use the chat template shipped inside the model file, which is where the tool-call formatting instructions live; without it the model is never even *prompted* in the syntax the parser expects. Hermes ships eleven tool-call parsers of its own to cover cases where the client side must do or repair the extraction, but the robust configuration is to enable parsing at the server @hermes-providers.

#warning[
  A missing parser flag fails *silently*, and it is the single most-reported local-model problem. The model still answers — fluently — but its tool calls arrive as inert text in the chat instead of as structured actions, so Hermes never executes anything. The symptom is an agent that narrates ("I'll search the web for that...") and then simply stops, or that pastes raw `<tool_call>` JSON into the conversation. Nothing errors, because nothing is technically wrong: the server returned valid text. If a local model chats but never acts, check the server flags before anything else.
]

== Context length and the 64,000-token minimum

A resident agent carries far more context than a chatbot: the system prompt, the tool catalog, injected memory, the active skill document, and the conversation itself. Hermes therefore needs to know each model's context window precisely — too optimistic and requests fail mid-task; too conservative and memory gets truncated for no reason.

Rather than demand this in configuration, Hermes resolves it through a cascade @hermes-docs: an explicit `context_length` in `config.yaml` wins; otherwise a previously cached value; otherwise the server's `/models` endpoint, which many servers (including vLLM) populate correctly; otherwise the models.dev community registry, keyed by model name; and finally a per-family default. The practical consequence for self-hosters is that you usually need to set `context_length` only when serving a model under a name the registry does not recognize, or when you have deliberately shortened the window (for example, `--max-model-len` in vLLM to fit a smaller GPU) — in which case the explicit value must reflect reality, because the cascade cannot see your server's memory limits.

Hermes enforces a floor of *64,000 tokens*. This is not arbitrary: below that, the fixed overhead of the tool catalog and memory injection consumes so much of the window that the agent thrashes — evicting the context that makes it useful in order to fit the machinery that makes it an agent. A 32k model can chat; it cannot be Hermes. When choosing a local model, filter by context window before you filter by benchmark score.

== Advanced routing

With connectivity solved, the remaining question is *which* model handles *which* request — a cost and quality policy rather than a plumbing problem.

Because OpenRouter fronts many upstream providers for the same model, Hermes exposes its `provider_routing` controls: you can sort candidate providers by *price* (cheapest first), *throughput* (fastest token generation), or *latency* (fastest first token) @hermes-providers. The right choice is workload-dependent. A batch overnight job cares about price; an interactive Telegram conversation cares about latency; a long code-generation task cares about throughput. The setting is per-model configuration, for example:

```yaml
model:
  provider: openrouter
  model: "deepseek/deepseek-v3"
  provider_routing:
    sort: price
```

The most interesting routing feature is the *Pareto Code Router*, addressed as the pseudo-model `openrouter/pareto-code`. Instead of naming a model, you name a quality bar: a `min_coding_score` threshold. The router then selects, per request, the *cheapest* model whose measured coding quality clears the bar — the Pareto frontier of price versus capability, evaluated continuously as prices and models change @hermes-providers:

```yaml
model:
  provider: openrouter
  model: "openrouter/pareto-code"
  min_coding_score: 55
```

This inverts the usual configuration mindset. You stop asking "which model is best?" — a question whose answer changes monthly — and start asking "what is the minimum quality I will accept?", which is a property of your work, not of the market. When a new model launches that is cheaper at the same quality, your agent migrates to it without a config change.

#note[
  Routing policies compose with `fallback_providers`: routing picks the best option *within* a provider, while fallbacks handle a provider failing *entirely*. A robust production setup uses both — for example, the Pareto Code Router on OpenRouter as the primary, with a Portal model and then a local Ollama model as the fallback chain.
]

== Choosing, in practice

If you are new to Hermes, start with the Portal: one login, a broad model menu, and hosted tools, with `/model` making experimentation free of ceremony. Add OpenRouter when you want routing policies or a model the Portal lacks. Reach for self-hosting when privacy, cost-at-scale, or a custom fine-tune demands it — and when you do, remember the two rules this chapter exists to teach: enable the tool-call parser, and make sure the context window is both real and at least 64k. Chapter 8 turns to the other half of the runtime question — not which model thinks, but where the agent's hands are allowed to act.
