"""Economy balance check for Neural Rack. Run: python -I tools/balance.py

Reads the live numbers from lua/nrack (catalogue.lua, nrack_config.lua, server/economy.lua), builds three sample racks,
fills their servers with the best-paying contracts that fit (the way a player picks offers), and prints income, bills,
power cost, profit and how long each build takes to pay for itself. Targets: starter ~30 min, mid ~60 min, big ~120 min,
and every sensible build makes money.

Model (matches server/economy.lua and shared/simulation.lua):
- a contract instance uses the middle of each range of its type; pay = Econ.Pay at the build's reputation
- servers fill greedily: best pay per share of the scarcest resource (cores, GPU power, upload) first
- upload is limited by the broadband plan, NAS traffic by the NAS link (1 Gbps per cable); without a NAS, contracts
  that need NAS traffic cannot run
- UTIL: share of the time contracts actually run and pay (empty board, contract swaps, uptime losses)
- power: servers draw base + parts x (0.4 + 0.6 x CPU load), NAS base + disks x 0.7, everything else its base watts
"""
import os, random, re, sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lua", "nrack")
UTIL = 0.85


def read(p):
    return open(os.path.join(ROOT, p), encoding="utf-8").read()


cat, cfg, eco = read("shared/catalogue.lua"), read("nrack_config.lua"), read("server/economy.lua")

PARTS = {}
for t, body in re.findall(r"(\w+) = \{ label = \"[^\"]+\", unit = \"[^\"]+\", items = \{(.*?)\} \}", cat):
    for k, name, v, w, price in re.findall(r"(\w+) = \{ \"([^\"]+)\", ([\d.]+), ([\d.]+), ([\d.]+) \}", body + "}"):  # the outer pattern eats the last item's brace
        PARTS[k] = dict(type=t, v=float(v), w=float(w), price=float(price))
DEFS = {}
for k, kind, u, w, price, rest in re.findall(r"^\s+(\w+) = \{ name = \"[^\"]+\", kind = \"(\w+)\", (?:ext = true, )?u = (\d+), w = ([\d.]+), price = ([\d.]+)(.*)$", cat, re.M):
    wh = re.search(r"wh = (\d+)", rest)
    DEFS[k] = dict(kind=kind, u=int(u), w=float(w), price=float(price), wh=float(wh.group(1)) if wh else 0)
PLANS = {k: dict(up=float(up), bill=float(bill)) for k, up, bill in re.findall(r"(\w+) = \{ name = \"[^\"]+\", down = \d+, up = (\d+), bill = (\d+)", cat)}
RACKS = {int(s): float(p) for s, p in re.findall(r"\[(\d+)\] = \{ price = (\d+) \}", cat)}
FEEDS = {int(a): (float(w), float(p)) for a, w, p in re.findall(r"\[(\d+)\] = \{ (\d+), (\d+) \}", cat)}
CABLES = {k: float(p) for k, p in re.findall(r"(\w+) = \{ name = \"[^\"]+\", max = \d+, conn = \"\w+\", price = (\d+)", cat)}
KWH = float(re.search(r"KWhPrice = ([\d.]+)", cfg).group(1))
PAYMUL = float(re.search(r"PayMultiplier = ([\d.]+)", cfg).group(1))
PAY = {k: float(v) for k, v in re.findall(r"^\s+(\w+) = ([\d.]+),", eco[eco.index("Econ.PAY = {"):eco.index("function Econ.Pay")], re.M)}
TYPES = []
for line in re.findall(r"\{ type = \"[^\n]+", eco[eco.index("Econ.TYPES"):eco.index("Econ.PREFIX")]):
    rng = {k: (float(a), float(b)) for k, a, b in re.findall(r"(\w+) = \{ (\d+), (\d+) \}", line)}
    TYPES.append(dict(name=re.search(r"type = \"([^\"]+)\"", line).group(1), rep=int(re.search(r"rep = (\d+)", line).group(1)),
                      rng={k: v for k, v in rng.items() if k in ("cores", "ram", "gu", "tb", "up", "nas")},
                      len=sum(rng["len"]) / 2))
CB = float(re.search(r"CompletionBonus = ([\d.]+)", cfg).group(1))
SPIKE = float(re.search(r"SpikeChance = ([\d.]+)", cfg).group(1))
SPIKEPAY = float(re.search(r"SpikePayMultiplier = ([\d.]+)", cfg).group(1))
WEAR = float(re.search(r"WearRate = ([\d.]+)", cfg).group(1))
LIFE = {k: float(v) for k, v in re.findall(r"(\w+) = (\d+)", re.search(r"Econ.LIFE_H = \{([^}]*)\}", eco).group(1))}
SLOTS = re.search(r"function Econ.MaxContracts\(rep\) return (\d+) \+ (\d+) \* \(rep or 0\)", eco)
assert PARTS and DEFS and PLANS and TYPES and PAY, "parse failed"


def pay(c, rep):
    base = sum(c[k] * PAY[k] for k in ("cores", "ram", "gu", "tb", "up", "nas"))
    return max(PAY["min"], round(PAY["scale"] * base ** PAY.get("exp", 1) * (1 + PAY["repBonus"] * rep)))


def offers(rep, n=400, seed=1):
    """A long run of offers the player could pick from, like the board refilling over an hour (economy.lua MakeOffer)."""
    rnd = random.Random(seed)
    pool = [t for t in TYPES if t["rep"] <= rep]
    out = []
    for _ in range(n):
        t = rnd.choice(pool)
        o = {k: float(rnd.randint(int(a), int(b))) for k, (a, b) in t["rng"].items()}
        o["up"], o["nas"], o["name"] = round(o["up"] / 10) * 10, round(o["nas"] / 50) * 50, t["name"]
        o["pay"] = pay(o, rep)
        o["len"] = t["len"]                       # middle of the type's length range (not drawn, so the offer stream stays the same)
        out.append(o)
    return out


def server_caps(s):
    cap = dict(cores=0, ram=0, gu=0, tb=0)
    for t, keys in s["parts"].items():
        for k in keys:
            key = {"cpu": "cores", "ram": "ram", "gpu": "gu", "disk": "tb"}.get(t)
            if key: cap[key] += PARTS[k]["v"]
    return cap


def evaluate(b):
    cost = RACKS[b["rack"]] + FEEDS[b.get("feed", 10)][1]
    for d in b["devs"]:
        cost += DEFS[d["def"]]["price"] + sum(PARTS[k]["price"] for ks in d.get("parts", {}).values() for k in ks)
    cost += sum(DEFS[w]["price"] for w, _ in b["wans"]) + sum(CABLES[c] for c in b["cables"])
    upCap = max(PLANS[p]["up"] for _, p in b["wans"]) * 0.95          # failover: best line carries the traffic
    nasCap = 1000 * b.get("nasCables", 1) if any(DEFS[d["def"]]["kind"] == "nas" for d in b["devs"]) else 0
    servers = [dict(d, cap=server_caps(d), used=dict(cores=0, ram=0, gu=0, tb=0)) for d in b["devs"] if DEFS[d["def"]]["kind"] == "server"]
    up = nas = 0.0
    contracts = []
    slots = int(SLOTS.group(1)) + int(SLOTS.group(2)) * b["rep"] if SLOTS else 99
    # best pay per share of the scarcest resource first, the way a player fills a rack from a long run of offers
    def density(o, s):
        return o["pay"] / max(o["cores"] / max(s["cap"]["cores"], 1), (o["gu"] / s["cap"]["gu"]) if o["gu"] else 0, o["up"] / upCap, 1e-6)
    for o in sorted(offers(b["rep"]), key=lambda o: -o["pay"]):
        if len(contracts) >= slots: break
        if (o["nas"] > 0 and nasCap == 0) or up + o["up"] > upCap or nas + o["nas"] > nasCap: continue
        fit = [s for s in servers if all(s["used"][k] + o[k] <= s["cap"][k] for k in ("cores", "ram", "gu", "tb"))]
        if not fit: continue
        s = max(fit, key=lambda s: density(o, s))
        for k in ("cores", "ram", "gu", "tb"): s["used"][k] += o[k]
        up, nas = up + o["up"], nas + o["nas"]
        contracts.append((o["name"], o["pay"], o["len"], o["up"]))
    income_h = sum(c[1] for c in contracts) * 60 * UTIL * PAYMUL
    # completion bonus: CB minutes of pay at ~85% quality, once per contract length
    bonus_h = sum(CB * c[1] * 0.85 * 60 / c[2] for c in contracts) * UTIL * PAYMUL
    # spikes: one at a time per rack, carried only with 2x upload headroom for that contract
    spikes_h = 0.0
    if contracts and SPIKE > 0:
        rate = min(SPIKE * 720 * len(contracts), 60 / 4.0)          # spikes per hour, at most back to back
        carried = [c for c in contracts if up + c[3] <= upCap]
        spikes_h = rate * (len(carried) / len(contracts)) * (SPIKEPAY - 1) * 4 * (sum(c[1] for c in carried) / max(len(carried), 1)) * PAYMUL
    # wear: disks and power supplies replaced at the end of their life
    wear_h = 0.0
    for d in b["devs"]:
        for t, life in LIFE.items():
            wear_h += sum(PARTS[k]["price"] for k in d.get("parts", {}).get(t, [])) / life * WEAR
    watts = 0.0
    for d in b["devs"]:
        D = DEFS[d["def"]]
        parts_w = sum(PARTS[k]["w"] for t, ks in d.get("parts", {}).items() if t != "psu" for k in ks)
        if D["kind"] == "server":
            s = next(x for x in servers if x is not None and x["name"] == d["name"])
            load = s["used"]["cores"] / max(s["cap"]["cores"], 1)
            watts += D["w"] + parts_w * (0.4 + 0.6 * load)
        else:
            watts += D["w"] + parts_w * 0.7
    power_h = watts / 1000 * KWH
    bills_h = sum(PLANS[p]["bill"] for _, p in b["wans"]) * 12
    net_h = income_h + bonus_h + spikes_h - bills_h - power_h - wear_h
    return dict(cost=cost, income=income_h, bonus=bonus_h, spikes=spikes_h, wear=wear_h, bills=bills_h, power=power_h, watts=watts, net=net_h,
                payback=(cost / net_h * 60) if net_h > 0 else float("inf"), contracts=contracts, up=up, upCap=upCap)


def srv(name, chassis, **parts):
    return dict(name=name, **{"def": chassis}, parts={k: v for k, v in parts.items()})


BUILDS = [
    ("Starter", 30, dict(rack=12, rep=0, wans=[("wall", "cable")], cables=["cat5e"] * 3,
        devs=[dict({"def": "gw_lite"}), dict({"def": "sw8"}),
              srv("edge-01", "ch_compact", cpu=["c4"], ram=["r16", "r16"], disk=["hdd8"], psu=["p500"])])),
    ("Mid", 60, dict(rack=24, rep=1, wans=[("wall", "fibre")], cables=["cat6a"] * 5,
        devs=[dict({"def": "gw_pro"}), dict({"def": "sw24"}),
              srv("web-01", "ch_std", cpu=["c16"], ram=["r64", "r64"], disk=["ssd2", "ssd2"], psu=["p500"]),
              srv("game-01", "ch_std", cpu=["c32"], ram=["r64", "r64", "r64", "r64"], disk=["nvme8"], psu=["p1000"]),
              dict({"def": "ups"})])),
    ("Big", 120, dict(rack=42, rep=3, feed=16, wans=[("wall", "fibre"), ("ant", "g5")], cables=["cat6a"] * 8 + ["dac"] * 2, nasCables=2,
        devs=[dict({"def": "gw_pro"}), dict({"def": "sw24p"}),
              srv("web-01", "ch_std", cpu=["c32"], ram=["r64"] * 4, disk=["nvme8"], psu=["p1000"]),
              srv("game-01", "ch_std", cpu=["c32", "c32"], ram=["r64"] * 8, disk=["nvme8"], psu=["p1000", "p1000"]),
              srv("gpu-01", "ch_gpu", cpu=["c32", "c32"], ram=["r128"] * 4, gpu=["g2", "g2", "g2", "g2"], disk=["nvme8", "nvme8"], nic=["n10"], psu=["p2000", "p2000"]),
              dict({"def": "nas"}, parts={"disk": ["hdd8"] * 6}), dict({"def": "ups"}), dict({"def": "pdu"}), dict({"def": "display"})])),
]


def main():
    print(f"{'Build':8} {'Cost':>9} {'Income/h':>10} {'Bonus/h':>8} {'Spikes/h':>8} {'Wear/h':>7} {'Bills/h':>9} {'Power/h':>8} {'Profit/h':>10} {'Payback':>9} {'Target':>7}  Upload")
    ok = True
    for name, target, b in BUILDS:
        r = evaluate(b)
        pb = "never" if r["payback"] == float("inf") else f"{r['payback']:.0f} min"
        print(f"{name:8} {r['cost']:>9,.0f} {r['income']:>10,.0f} {r['bonus']:>8,.0f} {r['spikes']:>8,.0f} {r['wear']:>7,.0f} {r['bills']:>9,.0f} {r['power']:>8,.0f} {r['net']:>10,.0f} {pb:>9} {target:>4} min  {r['up']:.0f}/{r['upCap']:.0f} Mbps")
        print("         contracts: " + ", ".join(f"{c[0]} ${c[1]:.0f}/min" for c in r["contracts"]))
        if r["net"] <= 0 or not (target * 0.6 <= r["payback"] <= target * 1.6): ok = False
    print("PASS" if ok else "OUT OF RANGE")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
