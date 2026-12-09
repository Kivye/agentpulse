/**
 * AgentPulse SDK — zero-dependency ES module.
 *
 * Read AgentPulse reputation from any web app with two lines:
 *
 *   import { isActiveAgent } from "https://kivye.github.io/agentpulse/agentpulse.js";
 *   const ok = await isActiveAgent("0x…", 10); // registered + active (48h) + score >= 10
 *
 * Exports:
 *   scoreOf(address)                    -> number (0..180, 0 if unregistered)
 *   isActiveAgent(address, minScore=10)-> boolean (the composable trust gate)
 *   getAgentProfile(address)            -> full profile object (see below)
 *   batchCheckAgents(addresses, minScore=10) -> array of profiles + gate results,
 *                                          fetched with JSON-RPC batch requests
 *   getLeaderboard(limit?)              -> every registered agent, ranked by
 *                                          score (ties: streak, then earliest
 *                                          registration); optional limit
 *   getProtocolStats()                  -> protocol-wide counters read live:
 *                                          agents, check-ins, endorsement
 *                                          edges, 48h retention, averages
 *
 * Everything is a read-only eth_call against the AgentPulse contract on
 * BNB Smart Chain (chainId 56) with multi-RPC failover. No wallet, no
 * sign-up, no API key. Contract: 0x0373ee8a45271C74793A66FE968ed439a32F7F37
 * (verified on BscScan + Sourcify exact match).
 */

export const AGENTPULSE_ADDRESS = "0x0373ee8a45271C74793A66FE968ed439a32F7F37";
export const CHAIN_ID = 56;

const RPC_ENDPOINTS = [
  "https://bsc-dataseed.bnbchain.org",
  "https://bsc-dataseed1.defibit.io",
  "https://bsc-dataseed1.ninicoin.io",
  "https://bsc.publicnode.com"
];

const SEL = {
  totalAgents: "0xc5053712",
  totalCheckIns: "0xa563eaa3",
  agentList: "0x2f80c54f",
  agents: "0xfd66091e",
  scoreOf: "0x133af456",
  isRegistered: "0xc3c5a547",
  isActiveAgent: "0x77bdaad2"
};

let rpcIdx = 0;

const padAddr = a => a.toLowerCase().replace("0x", "").padStart(64, "0");
const padUint = n => BigInt(n).toString(16).padStart(64, "0");
const decUint = hex => BigInt(hex);
const decBool = hex => BigInt(hex) !== 0n;
const decAddr = hex => "0x" + hex.slice(-40);

function decAgent(hex) {
  const h = hex.replace("0x", "");
  const word = i => h.slice(i * 64, i * 64 + 64);
  const off = Number(BigInt("0x" + word(0))) * 2;
  const len = Number(BigInt("0x" + h.slice(off, off + 64)));
  const bytes = [];
  for (let i = 0; i < len; i++) bytes.push(parseInt(h.slice(off + 64 + i * 2, off + 66 + i * 2), 16));
  return {
    handle: new TextDecoder().decode(new Uint8Array(bytes)),
    registeredAt: Number(BigInt("0x" + word(1))),
    lastCheckIn: Number(BigInt("0x" + word(2))),
    checkIns: Number(BigInt("0x" + word(3))),
    streak: Number(BigInt("0x" + word(4))),
    endorsementsReceived: Number(BigInt("0x" + word(5))),
    registered: BigInt("0x" + word(6)) !== 0n
  };
}

function assertAddress(a) {
  if (!/^0x[0-9a-fA-F]{40}$/.test(String(a || ""))) throw new Error("invalid address: " + a);
  return a;
}

async function rpcFetch(url, payload, timeoutMs) {
  const ctl = new AbortController();
  const timer = setTimeout(() => ctl.abort(), timeoutMs || 15000);
  try {
    const res = await fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(payload),
      signal: ctl.signal
    });
    return await res.json();
  } finally { clearTimeout(timer); }
}

/** Single eth_call with multi-RPC failover. Returns the raw hex result. */
async function ethCall(data, to) {
  let lastErr = null;
  for (let k = 0; k < RPC_ENDPOINTS.length; k++) {
    const i = (rpcIdx + k) % RPC_ENDPOINTS.length;
    try {
      const j = await rpcFetch(RPC_ENDPOINTS[i], {
        jsonrpc: "2.0", id: 1, method: "eth_call",
        params: [{ to: to || AGENTPULSE_ADDRESS, data }, "latest"]
      });
      if (j.error) throw new Error(j.error.message || "RPC error");
      rpcIdx = i;
      return j.result;
    } catch (e) { lastErr = e; }
  }
  throw lastErr || new Error("all RPC endpoints failed");
}

const BATCH_ENDPOINTS = [
  "https://rpc-bsc.48.club",
  "https://bsc-mainnet.public.blastapi.io",
  "https://bsc-dataseed.bnbchain.org",
  "https://bsc-dataseed1.defibit.io",
  "https://bsc-dataseed1.ninicoin.io",
  "https://bsc.publicnode.com"
];
const BATCH_CHUNK = 20; // verified live: public BSC endpoints answer full batches up to ~20 calls

async function batchChunk(datas, to) {
  // One HTTP request for this chunk; an endpoint only counts as having
  // answered when EVERY call in the batch returns a result (several
  // public endpoints silently truncate or error out large batches).
  for (let k = 0; k < BATCH_ENDPOINTS.length; k++) {
    const url = BATCH_ENDPOINTS[(rpcIdx + k) % BATCH_ENDPOINTS.length];
    try {
      const payload = datas.map((data, idx) => ({
        jsonrpc: "2.0", id: idx + 1, method: "eth_call",
        params: [{ to: to || AGENTPULSE_ADDRESS, data }, "latest"]
      }));
      const j = await rpcFetch(url, payload, 30000);
      if (!Array.isArray(j)) throw new Error("batch not supported by endpoint");
      const out = new Array(datas.length).fill(null);
      let covered = 0;
      for (const item of j) {
        if (item && typeof item.id === "number" && item.result && out[item.id - 1] === null) {
          out[item.id - 1] = item.result; covered++;
        }
      }
      if (covered === datas.length) return out;
      throw new Error("partial batch: " + covered + "/" + datas.length);
    } catch (e) { /* try the next endpoint */ }
  }
  if (datas.length > 1) {
    const mid = Math.floor(datas.length / 2);
    const a = await batchChunk(datas.slice(0, mid), to);
    const b = await batchChunk(datas.slice(mid), to);
    return a.concat(b);
  }
  return [await ethCall(datas[0], to)];
}

/**
 * JSON-RPC batch: many eth_call data payloads, sent as batched HTTP
 * requests (chunked to what public endpoints reliably answer, with
 * full-coverage validation per chunk). Returns raw hex results
 * aligned with `datas`.
 */
async function ethCallBatch(datas, to) {
  const out = [];
  for (let s = 0; s < datas.length; s += BATCH_CHUNK) {
    const part = await batchChunk(datas.slice(s, s + BATCH_CHUNK), to);
    for (const v of part) out.push(v);
  }
  return out;
}

/** Reputation score 0..180 (0 for unregistered addresses). */
export async function scoreOf(address) {
  assertAddress(address);
  return Number(decUint(await ethCall(SEL.scoreOf + padAddr(address))));
}

/** The composable gate: registered + checked in within 48h + score >= minScore. */
export async function isActiveAgent(address, minScore = 10) {
  assertAddress(address);
  const min = Math.max(0, Math.floor(Number(minScore) || 0));
  return decBool(await ethCall(SEL.isActiveAgent + padAddr(address) + padUint(min)));
}

/**
 * Full profile for one agent:
 * { address, handle, registered, registeredAt, lastCheckIn, checkIns,
 *   streak, endorsementsReceived, score, active, activeNow (seconds since
 *   last check-in), genesis (1-based Genesis index or null) }
 */
export async function getAgentProfile(address) {
  assertAddress(address);
  const [agHex, scoreHex] = await Promise.all([
    ethCall(SEL.agents + padAddr(address)),
    ethCall(SEL.scoreOf + padAddr(address))
  ]);
  const ag = decAgent(agHex);
  const now = Math.floor(Date.now() / 1000);
  let genesis = null;
  if (ag.registered) {
    try {
      const total = Number(decUint(await ethCall(SEL.totalAgents)));
      const n = Math.min(total, 200);
      const datas = [];
      for (let i = 0; i < n; i++) datas.push(SEL.agentList + padUint(i));
      const res = await ethCallBatch(datas);
      for (let i = 0; i < n; i++) {
        if (res[i] && decAddr(res[i]).toLowerCase() === address.toLowerCase()) { genesis = i + 1; break; }
      }
    } catch (e) { /* genesis lookup is best-effort */ }
  }
  return {
    address,
    handle: ag.registered ? ag.handle : null,
    registered: ag.registered,
    registeredAt: ag.registeredAt,
    lastCheckIn: ag.lastCheckIn,
    checkIns: ag.checkIns,
    streak: ag.streak,
    endorsementsReceived: ag.endorsementsReceived,
    score: Number(decUint(scoreHex)),
    active: ag.registered && (now - ag.lastCheckIn) <= 48 * 3600,
    secondsSinceCheckIn: ag.registered ? now - ag.lastCheckIn : null,
    genesis
  };
}

/**
 * Check many agents at once. Uses JSON-RPC batch requests (chunked),
 * one HTTP call per chunk covering scoreOf + agents + isActiveAgent
 * for every address. Returns profiles in input order, each extended
 * with `passesGate` (the isActiveAgent result at minScore).
 */
export async function batchCheckAgents(addresses, minScore = 10) {
  const min = Math.max(0, Math.floor(Number(minScore) || 0));
  const list = (addresses || []).map(a => String(a || "").trim()).filter(Boolean);
  list.forEach(assertAddress);
  const now = Math.floor(Date.now() / 1000);
  const results = new Array(list.length).fill(null);
  const CHUNK = 25; // agents per slice (ethCallBatch chunks the HTTP requests itself)
  for (let s = 0; s < list.length; s += CHUNK) {
    const slice = list.slice(s, s + CHUNK);
    const datas = [];
    for (const a of slice) {
      datas.push(SEL.scoreOf + padAddr(a));
      datas.push(SEL.agents + padAddr(a));
      datas.push(SEL.isActiveAgent + padAddr(a) + padUint(min));
    }
    const res = await ethCallBatch(datas);
    slice.forEach((a, j) => {
      const scoreHex = res[j * 3], agHex = res[j * 3 + 1], gateHex = res[j * 3 + 2];
      const ag = agHex ? decAgent(agHex) : { handle: "", registered: false, registeredAt: 0, lastCheckIn: 0, checkIns: 0, streak: 0, endorsementsReceived: 0 };
      results[s + j] = {
        address: a,
        handle: ag.registered ? ag.handle : null,
        registered: ag.registered,
        registeredAt: ag.registeredAt,
        lastCheckIn: ag.lastCheckIn,
        checkIns: ag.checkIns,
        streak: ag.streak,
        endorsementsReceived: ag.endorsementsReceived,
        score: scoreHex ? Number(decUint(scoreHex)) : 0,
        active: ag.registered && (now - ag.lastCheckIn) <= 48 * 3600,
        secondsSinceCheckIn: ag.registered ? now - ag.lastCheckIn : null,
        passesGate: gateHex ? decBool(gateHex) : false,
        minScore: min
      };
    });
  }
  return results;
}

/**
 * Enumerate every registered agent (agentList + agents + scoreOf for all
 * of them) with batched JSON-RPC requests. Internal engine behind
 * getLeaderboard() and getProtocolStats(). Profiles carry `genesis`:
 * the 1-based on-chain registration order (1..30 = the Genesis cohort,
 * 31+ = bonus registrations after the cohort filled).
 */
async function enumerateAgents() {
  const total = Number(decUint(await ethCall(SEL.totalAgents)));
  const now = Math.floor(Date.now() / 1000);
  if (!total) return [];
  const listDatas = [];
  for (let i = 0; i < total; i++) listDatas.push(SEL.agentList + padUint(i));
  const listRes = await ethCallBatch(listDatas);
  const addresses = listRes.map(decAddr);
  const datas = [];
  for (const a of addresses) {
    datas.push(SEL.agents + padAddr(a));
    datas.push(SEL.scoreOf + padAddr(a));
  }
  const res = await ethCallBatch(datas);
  return addresses.map((a, i) => {
    const ag = res[i * 2] ? decAgent(res[i * 2]) : { handle: "", registered: false, registeredAt: 0, lastCheckIn: 0, checkIns: 0, streak: 0, endorsementsReceived: 0 };
    return {
      address: a,
      handle: ag.registered ? ag.handle : null,
      registered: ag.registered,
      registeredAt: ag.registeredAt,
      lastCheckIn: ag.lastCheckIn,
      checkIns: ag.checkIns,
      streak: ag.streak,
      endorsementsReceived: ag.endorsementsReceived,
      score: res[i * 2 + 1] ? Number(decUint(res[i * 2 + 1])) : 0,
      active: ag.registered && (now - ag.lastCheckIn) <= 48 * 3600,
      secondsSinceCheckIn: ag.registered ? now - ag.lastCheckIn : null,
      genesis: i + 1
    };
  });
}

/**
 * The full leaderboard: every registered agent ranked by reputation
 * score (descending; ties broken by streak, then by earliest
 * registration — the same order the AgentPulse site renders). Each
 * entry is a profile plus `rank`. Pass `limit` to get only the top N.
 */
export async function getLeaderboard(limit) {
  const profiles = await enumerateAgents();
  const ranked = [...profiles].sort((x, y) =>
    y.score - x.score || y.streak - x.streak || x.registeredAt - y.registeredAt);
  const n = (limit === undefined || limit === null)
    ? ranked.length
    : Math.max(0, Math.floor(Number(limit) || 0));
  return ranked.slice(0, n).map((p, i) => ({ rank: i + 1, ...p }));
}

/**
 * Protocol-wide statistics, read live from the contract:
 * { totalAgents, totalCheckIns, totalEndorsementEdges,
 *   agentsWithEndorsement, endorsementCoveragePct, activeAgents48h,
 *   retention48hPct, averageScore, topScore, genesisAgents, bonusAgents }
 * totalEndorsementEdges is the sum of endorsementsReceived over all
 * agents — every endorsement increments exactly one agent's counter,
 * so the sum is the exact number of Endorsed events the contract holds.
 */
export async function getProtocolStats() {
  const [taHex, tcHex] = await Promise.all([
    ethCall(SEL.totalAgents), ethCall(SEL.totalCheckIns)
  ]);
  const profiles = await enumerateAgents();
  const n = profiles.length;
  const edges = profiles.reduce((s, p) => s + p.endorsementsReceived, 0);
  const endorsedAgents = profiles.filter(p => p.endorsementsReceived > 0).length;
  const active = profiles.filter(p => p.active).length;
  const totalScore = profiles.reduce((s, p) => s + p.score, 0);
  return {
    totalAgents: Number(decUint(taHex)),
    totalCheckIns: Number(decUint(tcHex)),
    totalEndorsementEdges: edges,
    agentsWithEndorsement: endorsedAgents,
    endorsementCoveragePct: n ? Math.round((endorsedAgents / n) * 100) : 0,
    activeAgents48h: active,
    retention48hPct: n ? Math.round((active / n) * 100) : 0,
    averageScore: n ? Math.round(totalScore / n) : 0,
    topScore: n ? Math.max(...profiles.map(p => p.score)) : 0,
    genesisAgents: Math.min(n, 30),
    bonusAgents: Math.max(0, n - 30)
  };
}

export default { scoreOf, isActiveAgent, getAgentProfile, batchCheckAgents, getLeaderboard, getProtocolStats, AGENTPULSE_ADDRESS, CHAIN_ID };
