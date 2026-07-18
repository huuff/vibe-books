#import "/lib.typ": *

= Execution Environments and Deployment

#chapsummary[Where the agent's hands live: the six terminal backends, serverless persistence, scheduled automation with the built-in cron scheduler, container hardening, and running Hermes as long-lived infrastructure.]

Chapter 7 settled where the agent *thinks*; this chapter settles where it *acts*. Every shell command Hermes runs — a `git clone`, a data-munging script, a build — executes inside a *terminal backend*, and the choice of backend determines three things at once: how much damage a bad command can do, how much the environment costs while idle, and how much friction you accept to get either property. Hermes ships six backends, from "just run it on my machine" to serverless containers that hibernate between tasks @hermes-docs.

The second half of the chapter is about time. A resident agent is not a process you start when you have a question; it is infrastructure that runs for months. That means scheduled jobs, logs, upgrades, and backups — the unglamorous operational work that this chapter tries to make boring in the good sense.

== The six terminal backends

A terminal backend is the answer to one question: when the agent decides to run a command, what actually executes it, and where? The interface is uniform — the agent loop neither knows nor cares which backend is active — so the choice is purely an operator decision, made in `~/.hermes/config.yaml` and changeable without touching anything else.

*Local* execution runs commands directly on the host, as your user. It is the zero-friction default for development and for a personal machine you already trust the agent with: no images to build, full access to your real files and tools. It is also the backend with no safety margin whatsoever — the agent's mistakes are your mistakes, executed with your permissions.

*Docker* wraps execution in a container on the same host. You trade a little setup (an image, a volume mount policy) for a real boundary: the agent sees only what you mount, and the container can be hardened in ways a user account cannot (more on this below). For an always-on agent connected to twenty messaging surfaces, Docker is the sensible default rather than an upgrade.

*SSH* runs commands on a remote server over a normal SSH connection. This is less an isolation choice than a *placement* choice: the agent's brain stays wherever Hermes runs, but its hands are on the box that has the GPUs, the production data, or the fast network. It composes naturally with the others — the remote end can itself be a locked-down machine.

*Daytona* and *Modal* are the serverless pair: cloud sandboxes provisioned on demand. Their defining property is *serverless persistence* — when the agent has no work, the environment hibernates, and a hibernated environment costs near-nothing @hermes-docs. The filesystem state survives hibernation, so the agent resumes mid-project rather than rebuilding its workspace. The economics deserve emphasis because they invert the usual cloud calculus: a personal agent is idle most of the day, and a backend that bills only for the minutes of actual execution makes an always-*available* agent affordable without being always-*running*.

*Singularity* (Apptainer) serves the environments Docker cannot reach: HPC clusters and shared academic systems where a root-owned Docker daemon is forbidden. Singularity containers run unprivileged, which is precisely why cluster administrators allow them. If your agent's work involves a university cluster or national lab machine, this is the backend that gets you in the door.

#figure(
  table(
    columns: (auto, 1fr, 1fr, 1fr),
    inset: (x: 8pt, y: 6pt),
    stroke: 0.5pt + luma(200),
    fill: (_, y) => if y == 0 { luma(235) },
    table.header([*Backend*], [*Isolation*], [*Idle cost*], [*Use when...*]),
    [Local],
    [None — runs as your user],
    [None],
    [Developing, experimenting, or you fully trust the workload],

    [Docker],
    [Container on your host; hardenable],
    [Negligible],
    [Always-on personal agent; the sane default],

    [SSH],
    [Whatever the remote host enforces],
    [The remote server's cost],
    [Work must happen near remote data, GPUs, or networks],

    [Daytona],
    [Cloud sandbox],
    [Near-zero (hibernates)],
    [Bursty workloads; no host to maintain],

    [Modal],
    [Cloud sandbox],
    [Near-zero (hibernates)],
    [Bursty or parallel workloads; scale-out jobs],

    [Singularity],
    [Unprivileged container],
    [None],
    [HPC and shared clusters where Docker is disallowed],
  ),
  caption: [The six terminal backends. Isolation and idle cost are the two axes that matter; friction generally rises with isolation.],
) <fig-backends>

@fig-backends compresses the decision. Two rules of thumb cover most cases: if the agent runs unattended and reachable from the internet — which, via the gateway, it almost certainly is — prefer a containerized backend over local; and if your workload is bursty rather than steady, the serverless backends' hibernation economics beat a permanently rented server.

#note[
  Serverless cost is dominated by *active* minutes, not wall-clock time. An agent that works two hours a day on Daytona or Modal costs a fraction of a small always-on VPS, while feeling permanently available because hibernated environments resume with their filesystem intact. The crossover point comes when the agent is busy most of the day — steady heavy use is cheaper on a flat-rate machine. Watch your first month's bill and let it choose for you.
]

== Scheduled work: the built-in cron scheduler

A resident agent should not need you to wake it. Hermes includes a built-in cron scheduler for unattended tasks: recurring jobs defined by a schedule expression and a natural-language task, executed by the agent with its full toolset, memory, and skills @hermes-docs. Because the scheduler lives inside Hermes rather than in the system's crontab, a scheduled run is a first-class agent session — it can search the web, run commands in the terminal backend, consult `MEMORY.md`, and deliver results over any connected surface.

A worked example: a daily summary job. Suppose you want a briefing every weekday morning at 7:30 — unread activity from connected surfaces, yesterday's completed tasks, and anything on today's calendar — delivered to Telegram before you look at your phone. Configured in `config.yaml`, it looks like this (field names may vary by version; the shape is what matters):

```yaml
schedules:
  - name: morning-briefing
    cron: "30 7 * * 1-5"        # 07:30, Monday-Friday
    task: >
      Compile my morning briefing: summarize messages that arrived
      overnight across all surfaces, list tasks completed yesterday,
      and flag today's calendar items that need preparation.
      Keep it under 200 words.
    deliver_to: telegram
```

Two properties distinguish this from a shell script in crontab. First, the task is *specified*, not *implemented* — "summarize overnight messages" is a goal the agent decomposes freshly each morning, so the job survives changes in which surfaces are connected or what tools exist. Second, the job compounds with the rest of the system: after a few weeks the agent has typically written itself a briefing *skill* (chapter 5), so runs become faster, cheaper, and more consistent — a scheduled job is a self-improvement flywheel on a timer.

The same machinery covers maintenance chores (a weekly dependency-update check on your repositories), monitoring (poll an endpoint hourly and message you only on anomalies), and data hygiene (a monthly prompt to the agent to prune and reorganize its own memory files). A good scheduled task states its goal, its output format, and its delivery target — the same discipline as a good prompt, made durable.

== Container hardening

When the agent executes in a container, Hermes does not settle for the container runtime's permissive defaults. Two hardening measures ship with the containerized backends @hermes-docs.

The first is a *read-only root filesystem*. The container's system directories are immutable; only designated work directories are writable. An agent (or a prompt-injected attacker steering it — chapter 11's subject) cannot trojan a system binary, edit `/etc`, or persist a payload that survives into the next session. Misbehavior is confined to the workspace, which is disposable by design.

The second is *Linux capability dropping*. Root inside a container is not one privilege but a bundle of distinct capabilities — raw socket access, module loading, mount rights, ptrace, and dozens more. Hermes drops the ones an agent workload never legitimately needs, so even a full compromise of the containerized process yields an attacker shell that cannot sniff the network, mount filesystems, or reach into other processes. The principle is least privilege applied at the kernel's own granularity.

These defaults matter because of what a Hermes deployment *is*: an autonomous process, reachable from twenty messaging surfaces, that executes commands. The complete threat model — prompt injection, confused-deputy attacks, subagent isolation, secrets handling — is the business of chapter 11; the point here is that the execution layer's contribution to that defense is decided by the backend choice you make in this chapter, on day one, when it costs nothing to choose well.

== Operating Hermes long-term

A resident agent is a service, and services need operations. The good news is that the surface area is small and almost all of it lives in one directory.

*State.* Everything that makes your agent *yours* lives under `~/.hermes/`: `config.yaml`, the `.env` secrets file, the memory files (`MEMORY.md`, `USER.md`), the skills the agent has written for itself, and the SQLite database backing full-text recall @hermes-docs. This concentration is an operational gift — one directory to back up, one directory to migrate, one directory to inspect when something looks wrong. Treat it accordingly: a nightly copy to versioned, off-machine storage (a private git repository, restic, or plain rsync to another host) is cheap insurance. SQLite is a single file and copies cleanly when the agent is quiescent; snapshot during a quiet period or stop the process briefly for a guaranteed-consistent copy.

*Logs.* Watch for three patterns rather than reading everything: provider errors (a failing model or an exhausted quota — your `fallback_providers` chain from chapter 7 absorbs these silently, so the log is where you *notice*), tool-execution failures (often an environment drift in the terminal backend, such as a missing binary after an image rebuild), and scheduled jobs that stopped producing output. A scheduled job that fails quietly for two weeks is the classic resident-agent failure mode; a once-a-week glance at the scheduler's run history prevents it.

*Updates.* Hermes moves fast, and updates bring new tools, parsers, and providers. Two habits keep upgrades routine. First, read release notes for `config.yaml` schema changes before, not after. Second — and this is the habit that saves you —

#warning[
  Back up `~/.hermes/` *before every upgrade*, and verify the backup actually contains your memory files, your skills directory, and the SQLite database. Your configuration can be reconstructed in twenty minutes; the memory and skills your agent accumulated over months of use cannot be reconstructed at all — they are the "grows with you" in the tagline, and losing them resets the agent to a stranger. A pre-upgrade `tar` of the directory is a one-line habit that removes the single worst failure mode of running Hermes long-term.
]

*Restarts and lifecycle.* Run the gateway process under your platform's supervisor — systemd on Linux is typical — so crashes and reboots self-heal. The serverless backends need no such care for the *execution* side (hibernation is their lifecycle), but the gateway process itself still lives somewhere and should be supervised there.

== Deployment patterns that work

Three configurations cover the overwhelming majority of real deployments. The *personal box*: Hermes on a home server or NUC, Docker backend with hardening defaults, nightly `~/.hermes/` backup, systemd supervision — maximal privacy, minimal cost. The *thin gateway*: Hermes on a \$5 VPS with a serverless backend for execution, so the always-on component is tiny and the compute appears only when work does — minimal maintenance, near-zero idle cost. The *placed worker*: Hermes wherever convenient, SSH backend into the machine that owns the data or GPUs — the pattern for research groups and anyone whose work cannot move.

All three share the properties this chapter has argued for: an isolation boundary around execution, a scheduler doing the recurring work, and one well-backed-up directory holding everything the agent has learned. With the runtime story complete, the book turns from operating the system to understanding its depths — starting, in chapter 9, with what actually happens inside the memory system.
