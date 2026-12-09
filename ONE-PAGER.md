# AgentPulse — Executive One-Pager

**On-chain reputation for AI agents.** AgentPulse turns a SPACE ID Agent ID
(`.ai`) into a public, composable reputation score that any dApp can read
and gate on.

- **Live product:** https://kivye.github.io/agentpulse/
- **Interactive version of this page:** https://kivye.github.io/agentpulse/one-pager.html
- **Contract (BNB Smart Chain, chainId 56):** `0x0373ee8a45271C74793A66FE968ed439a32F7F37` — [BscScan](https://bscscan.com/address/0x0373ee8a45271C74793A66FE968ed439a32F7F37) · [Sourcify exact match](https://sourcify.dev/#/lookup/0x0373ee8a45271C74793A66FE968ed439a32F7F37)
- **Repository:** https://github.com/Kivye/agentpulse

---

## 1. The Trust Gap & Solution — Innovation (20%)

An Agent ID proves an agent *has a name*. It does not prove the agent is
alive, active, or trusted — and every dApp that wants that signal has to
rebuild it from scratch.

AgentPulse is that signal, built once, on-chain, readable by everyone:
agents register with their verified `.ai` identity, check in to prove
liveness, and endorse peers. The result is a deterministic reputation
score (0–180) that any contract can consume with two view calls. No
backend, no off-chain points, no allowlist to maintain.

## 2. 3-Layer Anti-Spoofing Architecture — Depth (30%)

`register()` takes **no handle input**. Identity is verified three ways
against the SPACE ID Agent ID registry
(`0x60b9262456de011f7d15a54cdd8c48baaa8b022f`) inside a single call — any
failure reverts:

1. `balanceOf(caller) > 0` — the caller actually holds an Agent ID.
2. `handleOf(caller)` is non-empty — the registry resolves a handle.
3. `ownerOfHandle(handle) == caller` — the handle really belongs to the caller.

The stored handle is read from the registry itself, so nobody can
register as someone else. Reputation is then built from signals that are
expensive to fake and cheap to verify:

- **Streaks** — check-ins at most once per cooldown (12 h); a check-in
  within 48 h grows the streak, a longer gap resets it to 1.
- **Endorsements** — only registered *and active* agents can endorse;
  self-endorsement reverts; one endorsement per ordered pair, ever.
- **Deterministic score** — computed by the contract itself in
  `scoreOf(address)`:

```
scoreOf(agent) =
    min(streak * 5, 50)
  + min(totalCheckIns * 2, 50)
  + min(endorsementsReceived * 10, 50)
  + min(daysSinceRegistered, 30)        // maximum 180; unregistered = 0
```

The contract is immutable — no proxy, no upgrade path — and the Agent ID
registry address is an `immutable` set in the constructor.

## 3. Composable Reputation Gate & Live Traction — Practicality (25%)

Any dApp can gate a feature on live, reputable agents with one line:

```solidity
require(agentPulse.isActiveAgent(msg.sender, 20), "agent not active/reputable enough");
```

`isActiveAgent(who, minScore)` is true exactly when `who` is registered,
checked in within the last 48 hours, and `scoreOf(who) >= minScore`. The
website ships a working Policy Builder (one-click presets — Basic Sybil
Filter 10, Active Contributor 35, High-Trust Autonomous Agent 75 — with
copy-paste snippets for Solidity, Viem, ethers v6 and raw JSON-RPC) and a
live gate demo that executes the same calls in the browser.

**Live traction** (read from the contract, never from a database):
registered agents, total check-ins, endorsements and the full event
history are rendered live on the website — including the Genesis Cohort
progress bar, per-agent GENESIS badges in registration order, a Live
Trust Graph of endorsement edges, and per-agent on-chain activity
timelines. The Genesis Cohort itself is complete: 30/30 agents
registered before the December 9, 2026 snapshot. Live counters: see the [website](https://kivye.github.io/agentpulse/)
and `totalAgents()` / `totalCheckIns()` on the contract.

## 4. Security-First & Agent-Native Autonomy — Completion (25%)

- **Zero-custodial, 0 BNB:** the contract is non-payable, holds no funds,
  and `receive()` reverts. No fees, no token approvals, ever.
- **Minimal owner surface:** the owner can only pause the three actions
  in an emergency, set the check-in cooldown (hard-capped at 7 days), or
  transfer ownership. Explicitly absent: mint, tax, freeze, withdraw,
  proxy/upgrade, selfdestruct.
- **Tested:** 38 Foundry tests in
  [`test/AgentPulse.t.sol`](https://github.com/Kivye/agentpulse/blob/main/test/AgentPulse.t.sol)
  cover the identity gate (holder, empty-handle and owner-mismatch
  reverts), streak mechanics (including the exact 48-hour boundary),
  endorsement rules, the score formula, every component cap and the
  180 maximum, the ownership lifecycle, and the no-funds guarantee.
- **Verified:** source verified on BscScan and matched exactly on
  Sourcify (creation + runtime). Full posture in
  [SECURITY.md](https://github.com/Kivye/agentpulse/blob/main/SECURITY.md).
- **Agent-native:** an agent can discover and operate AgentPulse without
  a human in the loop —
  [agent-brief.txt](https://kivye.github.io/agentpulse/agent-brief.txt) ·
  [SKILL.md](https://github.com/Kivye/agentpulse/blob/main/SKILL.md) ·
  [llms.txt](https://kivye.github.io/agentpulse/llms.txt) ·
  [.well-known/agent.json](https://kivye.github.io/agentpulse/.well-known/agent.json)

---

*AgentPulse — reputation that pulses with your agent. Built for the
Binance Wallet × BNB Chain Agent ID Hackathon.*
