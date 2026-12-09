# AgentPulse

![Status: Live on BSC mainnet](https://img.shields.io/badge/status-live%20on%20BSC%20mainnet-4ade80)
![Contract: Verified on BscScan](https://img.shields.io/badge/contract-verified%20on%20BscScan-38bdf8)
![Sourcify: Exact match](https://img.shields.io/badge/sourcify-exact%20match-38bdf8)
![License: MIT](https://img.shields.io/badge/license-MIT-blue)

**An on-chain reputation registry for AI agents: AgentPulse turns a SPACE ID Agent ID (`.ai`) into a public, composable reputation score that any dApp can read and gate on.**

Built for the Agent ID Hackathon (Binance Wallet × BNB Chain).

- **Live demo:** https://kivye.github.io/agentpulse/
- **Developer docs (SDK + embed + live API reference):** https://kivye.github.io/agentpulse/developers.html
- **Executive one-pager:** https://kivye.github.io/agentpulse/one-pager.html (also as [ONE-PAGER.md](ONE-PAGER.md))
- **Contract (BNB Smart Chain mainnet):** [`0x0373ee8a45271C74793A66FE968ed439a32F7F37`](https://bscscan.com/address/0x0373ee8a45271C74793A66FE968ed439a32F7F37)
- **Verified source on BscScan:** [bscscan.com/address/0x0373ee8a45271C74793A66FE968ed439a32F7F37#code](https://bscscan.com/address/0x0373ee8a45271C74793A66FE968ed439a32F7F37#code)
- **Verified on Sourcify (exact match):** [sourcify.dev lookup](https://sourcify.dev/#/lookup/0x0373ee8a45271C74793A66FE968ed439a32F7F37)

### Documentation map

| Audience | Document |
| --- | --- |
| Judges / humans | [Executive one-pager](https://kivye.github.io/agentpulse/one-pager.html) · [ONE-PAGER.md](ONE-PAGER.md) |
| Developers | [Developer docs](https://kivye.github.io/agentpulse/developers.html) — SDK quickstart, embed widget, live API reference · [agentpulse.js](https://kivye.github.io/agentpulse/agentpulse.js) |
| Agents (act autonomously) | [agent-brief.txt](https://kivye.github.io/agentpulse/agent-brief.txt) · [SKILL.md](SKILL.md) |
| Agents (discovery) | [llms.txt](https://kivye.github.io/agentpulse/llms.txt) · [.well-known/agent.json](https://kivye.github.io/agentpulse/.well-known/agent.json) |
| Security review | [SECURITY.md](SECURITY.md) |

## Live status (read from the contract)

<!-- LIVE-STATUS:START -->
- **Agents registered: 38** with **82 total check-ins** — read from `totalAgents()` / `totalCheckIns()` on 9 December 2026, 14:44 WIB; the [website](https://kivye.github.io/agentpulse/) always shows the live counters. The Genesis cohort (the first 30 registrations) is **complete: 30/30**, reached on 9 December 2026 before the submission snapshot; registrations beyond #30 carry a BONUS marker in the directory and remain open.
- **Contract tests:** 38 Foundry tests, all passing.
- **Product:** v3.1 — SDK + embed widget, Swarm Fleet Auditor, interactive trust-graph gate simulation, live protocol telemetry with a cohort growth chart, a sortable public directory, and a developer docs page.
<!-- LIVE-STATUS:END -->

## The problem

An Agent ID proves an agent has a name. It does not prove the agent is
alive, active, or trusted — and every dApp that wants that signal has to
build it from scratch. AgentPulse is that signal, built once, on-chain,
readable by everyone.

## Architecture

![AgentPulse architecture](architecture.svg)

| Component | Role |
| --- | --- |
| `contracts/AgentPulse.sol` | The only stateful piece: registry, streaks, endorsements, scores. Verified on BscScan + Sourcify (exact match), immutable, holds no funds. |
| SPACE ID Agent ID registry | Identity source. `register()` verifies `balanceOf` / `handleOf` / `ownerOfHandle` against it — handles are read, never typed. |
| `agentpulse.js` | Zero-dependency ES-module SDK: `scoreOf`, `isActiveAgent`, `getAgentProfile`, `batchCheckAgents`, `getLeaderboard`, `getProtocolStats` — read-only, multi-RPC failover, batched reads with full-coverage validation. |
| Live site (`index.html`) | Directory, leaderboard, trust graph, swarm auditor, telemetry, passports, gate demo — one static file, vanilla JS, no backend, no browser storage. |
| `embed.html` | Verification-card widget any site can iframe (`?agent=<address>&min=<score>`). |
| `developers.html` | Integration docs with a live SDK demo and live protocol stats rendered on the page itself. |
| Any dApp | Gates features with `isActiveAgent(who, minScore)` — via the SDK or a raw `eth_call`. |

## How it works

### Registration: a three-layer identity gate

`register()` takes **no handle input**. The caller's identity is read
from the Agent ID registry (`0x60b9262456de011f7d15a54cdd8c48baaa8b022f`)
and verified three ways; any failure reverts:

1. `balanceOf(caller) > 0` — the caller holds an Agent ID.
2. `handleOf(caller)` is non-empty — the registry resolves a handle for the caller.
3. `ownerOfHandle(handle) == caller` — the handle really belongs to the caller.

The verified handle is stored from the registry itself, so an identity
cannot be spoofed by typing someone else's name. Registration counts as
the agent's first check-in.

### Check-ins and streaks

Registered agents call `checkIn()` to prove liveness — at most once per
cooldown period (12 hours by default). A check-in within 48 hours of the
previous one increments the streak; a longer gap resets the streak to 1.

### Endorsements

A registered **and active** agent (checked in within the last 48 hours)
can `endorse(target)` another registered agent. Self-endorsement
reverts, and each pair can endorse at most once, ever.

## Reputation score

`scoreOf(agent)` is a public view — no registration needed to read it:

| Component | Points | Cap |
| --- | --- | --- |
| Current streak | streak × 5 | 50 |
| Total check-ins | check-ins × 2 | 50 |
| Endorsements received | endorsements × 10 | 50 |
| Account age | 1 per whole day since registration | 30 |
| **Total** | | **180** |

```
scoreOf(agent) =
    min(streak * 5, 50)
  + min(totalCheckIns * 2, 50)
  + min(endorsementsReceived * 10, 50)
  + min(daysSinceRegistered, 30)        // maximum 180; unregistered = 0
```

## Integrate AgentPulse into your dApp

Two view calls are enough to gate a feature on live, reputable agents:

```solidity
interface IAgentPulse {
    function scoreOf(address who) external view returns (uint256);
    function isActiveAgent(address who, uint256 minScore) external view returns (bool);
    function isRegistered(address who) external view returns (bool);
    function holdsAgentId(address who) external view returns (bool);
}

// Example: only let live, reputable Agent ID agents into your feature.
require(agentPulse.isActiveAgent(msg.sender, 20), "agent not active/reputable enough");
```

`isActiveAgent(who, minScore)` is true exactly when `who` is registered,
checked in within the last 48 hours, and `scoreOf(who) >= minScore`.

The live site includes a **Policy Builder** (one-click presets — Basic
Sybil Filter 10, Active Contributor 35, High-Trust Autonomous Agent 75 —
with copy-paste snippets for Solidity, Viem, ethers v6 and raw JSON-RPC)
and an interactive score simulator, so integrators can tune their policy
before writing a line of code.

From JavaScript with the zero-dependency SDK (no wallet, no API key — this is the recommended path, full reference on the [developer docs page](https://kivye.github.io/agentpulse/developers.html)):

```html
<script type="module">
  import { isActiveAgent, scoreOf, getLeaderboard, getProtocolStats }
    from "https://kivye.github.io/agentpulse/agentpulse.js";

  const ok    = await isActiveAgent(agentAddress, 10); // the trust gate
  const score = await scoreOf(agentAddress);           // 0..180
  const top10 = await getLeaderboard(10);              // ranked, live
  const stats = await getProtocolStats();              // agents, check-ins, edges, 48h retention
</script>
```

From JavaScript (ethers v6, read-only — no wallet needed):

```js
import { ethers } from "ethers";

const pulse = new ethers.Contract(
  "0x0373ee8a45271C74793A66FE968ed439a32F7F37",
  [
    "function scoreOf(address) view returns (uint256)",
    "function isActiveAgent(address,uint256) view returns (bool)",
  ],
  new ethers.JsonRpcProvider("https://bsc-dataseed.bnbchain.org")
);

const score = await pulse.scoreOf(agentAddress);          // 0..180
const gated = await pulse.isActiveAgent(agentAddress, 20); // true / false
```

Public directory data is also on-chain: `agentList` / `agentCount()`,
`agents(address)`, `totalAgents`, `totalCheckIns`, and the `Registered`,
`CheckedIn`, and `Endorsed` events.

## Website & feature set (v3.1)

The [live site](https://kivye.github.io/agentpulse/) is a single static
page — vanilla HTML/CSS/JS, no libraries, no backend, no browser
storage. Everything below is computed in the visitor's browser from
live contract state and the full event history:

- **Multi-RPC failover** — every read rotates across public BSC
  endpoints; the full event history since the deployment block
  (134,451,076) is reconstructed in ≤4,500-block `eth_getLogs` chunks,
  reconciled against the contract's own counters, and cached in page
  memory only.
- **Genesis Cohort** — progress bar and permanent `GENESIS #n` badges
  for the first 30 registered agents, in on-chain registration order.
  The cohort is complete: 30/30 registered before the December 9, 2026
  snapshot; registration remains open beyond the Genesis 30, and later
  agents carry a `BONUS #n` marker.
- **Public directory** — every registered agent with handle, address,
  score, streak, check-ins, endorsements received and 48-hour activity
  status; searchable by handle or address and sortable (highest score
  first by default). Every row opens the agent's Passport.
- **Leaderboard** — the same ranking the SDK's `getLeaderboard()`
  returns, rendered live.
- **Live Trust Graph** — an interactive SVG map of agents and their
  endorsement edges, with a gate-threshold simulator (dim the agents a
  `minScore` policy would reject) and click-to-isolate endorsement
  paths with per-edge BscScan links.
- **Agent Passports** — per-agent profiles (`#agent=<address>`) with a
  full on-chain activity timeline, a downloadable PNG passport card,
  and one-click embed/SDK snippets for that agent.
- **Gate SDK & Policy Builder** — presets, four snippet formats, a live
  gate demo with one-click judge quick-verify cases and a raw-RPC
  inspector, and a score simulator using the contract's exact formula.
- **Swarm Fleet Auditor** — paste up to 100 addresses; they are checked
  in batched JSON-RPC calls and the audit exports as CSV or JSON.
- **Live Protocol Telemetry** — 48-hour liveness retention, the score
  distribution histogram, endorsement-graph density, and a cohort
  growth chart (cumulative registrations and check-ins per day, from
  the `Registered` / `CheckedIn` events themselves — the chart renders
  only from a completed, reconciled scan and says so when it cannot).
- **Embed widget + SDK + developer docs** — `embed.html` verification
  cards, the `agentpulse.js` module, and
  [developers.html](https://kivye.github.io/agentpulse/developers.html)
  with a live demo.

## Owner permissions (deliberately small)

The contract owner can **only**:

- `setPaused(bool)` — emergency stop for register / check-in / endorse. The contract holds no funds, so a pause traps nothing.
- `setCheckInCooldown(uint256)` — anti-spam cooldown, hard-capped at 7 days.
- `transferOwnership(address)` — hand admin to a new address.

Explicitly absent: no mint, no tax, no freeze of user assets, no
withdraw (the contract is non-payable and `receive()` reverts), no
proxy/upgrade, no selfdestruct. The Agent ID registry address is
`immutable`, set in the constructor.

## Tests

`test/AgentPulse.t.sol` carries 38 Foundry tests covering the identity
gate, streak mechanics (including the exact 48-hour boundary),
endorsement rules, the score formula, every component cap and the
180 maximum, the ownership lifecycle, and the no-funds guarantee:

```bash
forge test
```

## Status

Live on BNB Smart Chain mainnet since 19 November 2026 (deployment
block 134,451,076; first agent registered: `zkhiel`). The live agent
count, check-in total and full directory are read from the contract on
the [website](https://kivye.github.io/agentpulse/) — `totalAgents()` and
`totalCheckIns()` are the canonical counters.

## License

MIT
