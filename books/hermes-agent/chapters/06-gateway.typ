#import "/lib.typ": *

= The Gateway: One Agent, Many Surfaces

#chapsummary[How a single gateway process puts one agent — one identity, one memory — behind more than twenty messaging surfaces, and what routing, configuration, access control, and per-surface quirks that entails.]

Everything described so far — the loop, the tools, the memory, the skills —
belongs to a single agent process living on your server. This chapter is
about how you _reach_ it. Hermes's answer is the gateway: one process that
speaks the native protocol of every messaging system you already use and
presents them all to the agent as interchangeable pipes @hermes-docs. You do
not install a Telegram bot, a Slack bot, and an email responder that happen
to share a backend; you run one agent, and the gateway makes it answer the
phone wherever it rings.

The design principle, stated once and applied everywhere: *surfaces are
transport, not identity.* The agent does not know itself as "the Slack bot".
It knows itself as your agent, and Slack is merely where this particular
sentence arrived.

== One process, many rooms

A stock Hermes install can bind more than twenty surfaces from the single
gateway process: Telegram, Discord, Slack, WhatsApp, Signal, Matrix,
Mattermost, Email, SMS, Microsoft Teams, Google Chat, DingTalk, Feishu,
WeCom, QQ Bot, BlueBubbles (for iMessage), Home Assistant, and a plain CLI,
among others @hermes-docs. @fig-gateway shows the topology: every spoke is a
protocol adapter, and everything inside the hub — model, memory, skills,
tools — is shared.

#figure(
  align(center, text(size: 9pt, block(width: 34em, height: 26em, {
    let surfaces = (
      "Telegram",
      "Discord",
      "Slack",
      "WhatsApp",
      "Signal",
      "Matrix",
      "Mattermost",
      "Email",
      "SMS",
      "MS Teams",
      "Google Chat",
      "DingTalk",
      "Feishu",
      "WeCom",
      "QQ Bot",
      "BlueBubbles",
      "Home Assistant",
      "CLI",
    )
    let n = surfaces.len()
    let cx = 17em
    let cy = 13em
    let rx = 13em
    let ry = 11em
    for (i, s) in surfaces.enumerate() {
      let ang = i * 360deg / n - 90deg
      let ddx = calc.cos(ang) * rx
      let ddy = calc.sin(ang) * ry
      place(top + left, dx: cx, dy: cy, line(
        start: (0em, 0em),
        end: (ddx, ddy),
        stroke: 0.6pt + luma(160),
      ))
    }
    for (i, s) in surfaces.enumerate() {
      let ang = i * 360deg / n - 90deg
      let ddx = calc.cos(ang) * rx
      let ddy = calc.sin(ang) * ry
      place(top + left, dx: cx + ddx - 3.5em, dy: cy + ddy - 0.85em, rect(
        width: 7em,
        height: 1.7em,
        radius: 3pt,
        fill: luma(247),
        stroke: 0.6pt + luma(120),
        align(center + horizon, text(size: 0.75em, s)),
      ))
    }
    place(top + left, dx: cx - 5em, dy: cy - 1.7em, rect(
      width: 10em,
      height: 3.4em,
      radius: 5pt,
      fill: rgb("#e8eef9"),
      stroke: 1pt + rgb("#2e4a8f"),
      align(center + horizon)[
        #text(weight: "bold", size: 0.95em)[Hermes Gateway]
        #linebreak()
        #text(size: 0.72em, fill: luma(80))[one process · one identity]
      ],
    ))
  }))),
  caption: [The gateway fan-out. Each spoke is a protocol adapter for one
    messaging surface; the agent, its memory, and its skills sit once, in the
    middle. Adding a surface adds a spoke, never a second agent.],
) <fig-gateway>

The alternative architecture — one bot per platform — is so common that it is
worth spelling out why Hermes rejects it. Per-platform bots fragment three
things that a resident agent needs whole. They fragment _memory_: the fact
you told the Telegram bot never reaches the Slack bot. They fragment
_identity_: each bot develops its own partial picture of you, and none is
authoritative. And they fragment _operations_: five bots are five deployments,
five credential sets, five things to monitor. The gateway trades all of that
for a single process whose only per-surface state is the adapter
configuration and the connection itself.

== One identity, one memory

Because every surface routes into the same agent, the memory system of
Chapter 4 is global by construction. `MEMORY.md`, `USER.md`, the FTS5-indexed
conversation history, the Honcho user model — all of it sits behind the hub,
not on the spokes @hermes-docs. Tell the agent over Signal that you have
switched timezones, and the morning summary it emails you shifts accordingly.
Ask it in the CLI to "send that draft we discussed to the team channel", and
"that draft" resolves against a conversation that happened on WhatsApp.

What _is_ kept per surface is conversational context in the narrow sense:
which thread a message belongs to, what was said in this channel recently,
who else is present. The agent distinguishes "what I know" (global) from
"where I am" (per surface, per conversation). This is the same distinction a
person makes between their knowledge and the current meeting, and it matters
for tone as much as content — a reply in a busy Slack channel should not
casually surface something you told the agent in a private Telegram chat.
Hermes's access-control configuration (below) is the blunt instrument for
enforcing that; the agent's own judgment, steered by `USER.md`, is the fine
one.

#note[
  Shared memory across surfaces is the gateway's biggest win and its
  sharpest edge at once. The win: continuity — no more re-explaining
  context to the "work bot" that the "home bot" already knows. The edge:
  anything the agent learns on a private surface is, by default, _knowable_
  on every other surface, including multi-user ones. If some surfaces in
  your setup are shared spaces (a team Slack, a family group), decide
  deliberately which users and channels the agent may serve, and remember
  when talking to it privately that its memory does not carry a
  "confidential" bit per fact. Chapter 11 returns to this as a threat-model
  question; here it is enough to configure shared surfaces with restrictive
  allowlists from day one.
]

== The life of a message

Routing is simple to describe because the topology is a star. An inbound
message traverses five stages:

1. *Receive.* The surface adapter gets the event in native form — a Telegram
  update, a Slack Events API payload, an inbound email — over whatever
  transport that platform requires (long polling, webhook, socket, IMAP).
2. *Authenticate and filter.* The gateway checks the sender and venue against
  that surface's access rules: is this user allowed, is this channel bound,
  does this surface require an explicit mention? Messages that fail are
  dropped before the model ever sees them — filtering is a gateway concern
  precisely so that it costs no tokens.
3. *Normalize.* The platform payload becomes a common internal message:
  sender identity, conversation key, text, attachments, reply-thread
  linkage. Platform-specific formatting is parsed out; attachments are
  fetched so tools can operate on them.
4. *Dispatch.* The normalized message enters the agent loop of Chapter 3,
  tagged with its origin. The tag matters at the far end: a reply, and any
  proactive messages the agent generates (a cron-scheduled report, a
  long-task completion notice), must be routable to a concrete surface and
  conversation.
5. *Render and deliver.* The agent's reply is translated back through the
  originating adapter — Markdown to Telegram's entity format, to Slack
  `mrkdwn`, to plain text with quoting for email — chunked to fit the
  platform's message-size limit, and sent with the platform's threading
  metadata so it lands attached to the right conversation.

The asymmetry worth noticing is between replies and _initiations_. Replies
inherit their route from the inbound message. But a resident agent also
speaks first — scheduled digests, alerts from a watched system, the second
half of a task that outlived the conversation. For those, the agent chooses a
route: the surface and conversation where you asked for the result, or a
configured default. This is why conversation keys are first-class in the
gateway rather than an implementation detail; "post the answer back where the
question came from, even hours later" is a routing feature, not a
conversational one.

== Binding surfaces in configuration

Surfaces are declared in `~/.hermes/config.yaml`, with secrets kept out of it
in `~/.hermes/.env` @hermes-docs. The exact key reference lives in the docs
and evolves; a binding of two surfaces has this general shape:

```yaml
# ~/.hermes/config.yaml — gateway excerpt (illustrative shape;
# consult the docs for the authoritative key reference)
gateway:
  surfaces:
    telegram:
      enabled: true
      token: ${TELEGRAM_BOT_TOKEN}      # resolved from ~/.hermes/.env
      allowed_users: ["haf"]            # DMs from anyone else are dropped
      dm_only: true                     # ignore group chats entirely

    slack:
      enabled: true
      app_token: ${SLACK_APP_TOKEN}
      bot_token: ${SLACK_BOT_TOKEN}
      channels: ["#hermes", "#ops"]     # only these channels are bound
      mention_required: true            # respond only when @-mentioned
      thread_replies: true              # answer in-thread, not in-channel
```

Two decisions in this example generalize to every surface you bind. First,
_scope before enabling_: the Telegram binding is a private line (one allowed
user, DMs only), while the Slack binding is a shared one (two channels,
mention-gated, thread-disciplined). Writing the scope down at bind time is
far easier than retrofitting it after the agent has been chatty somewhere it
should not have been. Second, _secrets by reference_: every credential is an
environment interpolation, so `config.yaml` stays safe to read aloud, commit
to a private repo, or paste into a support thread, while the material that
matters stays in `.env` with tight file permissions.

Adding a third surface later — say, Signal for on-the-road access — is
another block in the same file and a restart of the gateway; nothing about
the agent, its memory, or its skills changes. This is the practical meaning
of "surfaces are transport": binding one is an operational act, not an
architectural one @hermes-github.

== Multiple humans, one agent

Hermes is a personal agent, but "personal" does not mean "single-user
surfaces". The moment you bind a group chat, a team channel, or a family
WhatsApp, several humans can address one agent that holds one memory and one
set of credentials — yours. Three questions need deliberate answers.

*Who may speak to it?* Every surface binding supports allowlisting — by user,
by channel or group, or by requiring an explicit mention. The safe default
posture is deny-by-default on shared surfaces: bind named channels, list
named users, and treat "the agent answers anyone who finds it" as a
misconfiguration.

*Who is speaking?* The gateway attaches the platform identity of the sender
to every message, so the agent can distinguish you from your colleagues in
the same channel. That enables the reasonable middle ground for teams: others
may _use_ the agent (ask questions, trigger read-only skills) while
consequential actions — spending money, sending messages as you, touching
production — remain reserved for the owner. Be conscious, though, of what
platform identity is: a Telegram username or Slack user ID, as strong or as
weak as that platform's own account security. Email and SMS sender
identities, in particular, are trivially spoofable and should never gate a
privileged action on their own.

*On whose behalf does it act?* This is the subtle one. When a colleague in
`#ops` asks the agent to restart a service, the agent acts with _your_
credentials and _your_ tool access — the classic confused-deputy shape. The
gateway's access rules bound who can ask; they do not change who the agent
_is_ when it answers. Multi-user surfaces are therefore best treated as a
consultation interface to a single-principal agent, not as a multi-tenant
system; genuine multi-tenancy (per-user memory, per-user credentials) is a
different deployment shape, discussed with the scaling material in
Chapter 11.

== Presence, rate limits, and the shape of a message

Normalization makes surfaces interchangeable for the agent's reasoning, but
delivery still happens in the real world, where every platform has opinions.
The adapters absorb three families of differences, summarized in
@fig-surface-matrix.

_Formatting._ There is no portable rich text. Telegram wants HTML or
MarkdownV2 with aggressive escaping; Slack speaks its own `mrkdwn`; Discord
takes standard Markdown with embeds; Signal, SMS, and QQ are essentially
plain text; email wants either plain text or full HTML. The agent composes
replies once, in a rich internal form, and each adapter renders down —
degrading gracefully, so a table becomes aligned monospace text on Signal
rather than a syntax error. When you notice the agent being terse on SMS and
generous with structure on Slack, that is rendering awareness, not mood.

_Presence and pacing._ Chat platforms have social protocol: typing
indicators while the agent works, read receipts, online presence. Adapters
emit these where the platform supports them, which matters more than it
sounds — a thirty-second tool-using turn with no typing indicator reads as a
dead bot. Email inverts the expectation: nobody wants sixty replies as a
task progresses; one message when the work is done is correct. Pacing is a
per-surface behavior, not an agent behavior.

_Rate limits and message shape._ Every platform throttles bots and caps
message sizes (on the order of 4,000 characters on Telegram, 40,000 on
Slack, 160-character segments on SMS). The adapters queue, chunk long
replies at sensible boundaries, and back off when the platform pushes back,
so a burst of scheduled jobs does not get your bot token flagged. The
practical consequence for you is choosing the right surface for the right
output: a long report belongs on a surface that can carry it (email, Slack),
with a one-line pointer sent to the surface where you asked.

#figure(
  table(
    columns: (auto, 1fr, 1fr, 1.3fr),
    inset: (x: 7pt, y: 5pt),
    stroke: 0.5pt + luma(200),
    fill: (_, y) => if y == 0 { luma(240) },
    align: (x, y) => if y == 0 { center } else { left },
    table.header(
      [Surface], [Formatting], [Presence cues], [Notable constraints]
    ),
    [Telegram],
    [HTML / MarkdownV2],
    [typing indicator],
    [strict escaping; \~4k-char messages],

    [Slack],
    [`mrkdwn`, threads],
    [presence, typing],
    [per-workspace rate limits; thread etiquette],

    [Discord],
    [Markdown, embeds],
    [typing indicator],
    [embed limits; per-channel throttles],

    [Signal],
    [plain text],
    [typing, receipts],
    [minimal markup; render tables as monospace],

    [Email],
    [plain text or HTML],
    [none],
    [batch replies; threading via headers],

    [SMS], [plain text], [none], [160-char segments; cost per message],
    [CLI], [ANSI-styled text], [spinner], [local only; no delivery limits],
  ),
  caption: [Representative per-surface differences the gateway adapters
    absorb. The agent composes one reply; each adapter renders, paces, and
    chunks it to fit the platform.],
) <fig-surface-matrix>

The gateway is what makes "resident" mean something day to day: the agent is
not an app you open but a contact that is simply _there_, in every place you
already talk, with one memory of you. The next two chapters turn to what sits
behind the hub — the models that do the thinking (Chapter 7) and the
execution environments where the agent's actions actually run (Chapter 8).
