"""Audit chip ledgers, then resample paired, complete rotation groups."""
import hashlib
from collections import Counter, defaultdict
from math import ceil, sqrt
import random
from statistics import NormalDist, mean, variance

DRAWS = 20000


def require(ok, message):
    if not ok:
        raise ValueError(message)


def audit_hand(hand, job):
    """Independently reconstruct stacks from the public ledger, including short blinds."""
    chips = hand["start"].copy()
    for seat, amount in zip(hand["blinds"], (job["sb"], job["bb"])):
        if seat >= 0:
            chips[seat] -= min(amount, chips[seat])
    for a in hand["actions"]:
        seat = a["actor"]
        require(a["action"] in a["legal"]["actions"] and a["stack_before"] == chips[seat]
                and 0 <= a["paid"] <= chips[seat], "invalid action ledger")
        if a["action"] == "raise":
            require(a["legal"]["min_raise_to"] <= a["amount"] <= a["legal"]["max_raise_to"],
                    "illegal raise")
        chips[seat] -= a["paid"]
    for refund in hand["refunds"]:
        chips[refund["player_index"]] += refund["amount"]
    for pot in hand["pots"]:
        require(sum(p["amount"] for p in pot["payouts"]) == pot["amount"], "pot does not balance")
        for payout in pot["payouts"]:
            seat = payout["player_index"]
            require(seat in pot["eligible"] and seat in pot["winner_indices"], "invalid pot recipient")
            chips[seat] += payout["amount"]
    require(chips == hand["end"] and sum(chips) == sum(hand["start"]) and min(chips) >= 0,
            "unbalanced hand")


def audit(group, config, job):
    if len(config["arms"]) > 2:
        # Every control must pair against the *same* focal group and pass
        # exactly the same deck, budget, style and ledger checks as a duel.
        require(len(group["arms"]) == len(config["arms"]), "incomplete roster")
        for i in range(1, len(config["arms"])):
            audit(dict(group, arms=[group["arms"][0], group["arms"][i]]),
                  dict(config, arms=[config["arms"][0], config["arms"][i]]), job)
        return
    require(group["job"] == job and not group["error"] and len(group["arms"]) == 2, "invalid group")
    n = int(job["seats"])
    for hero, arm in zip(config["arms"], group["arms"]):
        require(len(arm) == n, "partial rotations")
        for pos, game in enumerate(arm):
            ids = [hero] + [job["pool"][i % len(job["pool"])] for i in range(n - 1)]
            if config["table"]:
                ids = [job["pool"][0]] + [hero] * (n - 1)
            require(game["rotation"] == pos and game["ids"] == ids, "wrong assignment")
            prev = [job["stack"]] * n
            hands = game["hands"]
            require(hands and hands[0]["button"] == (-pos) % n, "wrong button")
            for index, hand in enumerate(hands, 1):
                require(hand["start"] == prev, "stack discontinuity")
                audit_hand(hand, job)
                turns = Counter()
                for row in hand["actions"]:
                    seat = row["actor"]
                    policy = ids[seat]
                    tag = f"{job['stream']}/{index}/{(seat + pos) % n}/{turns[seat]}"
                    turns[seat] += 1
                    for key in ("sample", "action"):
                        seed = int(hashlib.sha256(f"{key}/{tag}".encode()).hexdigest()[:15], 16)
                        require(row[key + "_seed"] == str(seed), "random stream mismatch")
                    info = row["diagnostics"]
                    require(info["strategy_id"] == policy and info["strategy_version"] == config["versions"][policy]
                            and info["time_ms"] == config["clocks"].get(policy, config["time_ms"])
                            and not info["stop_reason"].startswith("invalid"), "wrong policy, version or clock")
                    if not policy.startswith("legacy_"):
                        require([info["max_samples"], info["max_depth"]] == config["budgets"].get(
                            policy, [config["samples"], config["depth"]]), "wrong work budget")
                prev = hand["end"]
                terminal = prev[0] == 0 or max(prev) == sum(prev) or config["mode"] == "reset"
                terminal |= config["mode"] == "night" and index == 10
                require(terminal == (index == len(hands)), "wrong match length")
            expected = "loss" if prev[0] < max(prev) else "tie" if prev.count(prev[0]) > 1 else "win"
            require(game["outcome"] == expected, "incorrect match result")
    require(len({game["hands"][0]["deal_hash"] for arm in group["arms"] for game in arm}) == 1,
            "wrong rotation deck")
    for left, right in zip(*group["arms"]):
        fixed = slice(0, 1) if config["table"] else slice(1, None)
        require(left["styles"][fixed] == right["styles"][fixed], "unpaired fixed seats")
        for h1, h2 in zip(left["hands"], right["hands"]):
            require(h1["deal_hash"] == h2["deal_hash"], "unpaired deck")
        require(left["hands"][0]["hero_cards"] == right["hands"][0]["hero_cards"],
                "unpaired opening deal")


def score(arm, bb, mode):
    if mode == "reset":
        return 100 * mean((g["hands"][0]["end"][0] - g["hands"][0]["start"][0]) / bb for g in arm)
    return 100 * mean(g["outcome"] == "win" for g in arm)


def quantile(ordered, q):
    return ordered[max(0, ceil(len(ordered) * q) - 1)]


def estimate(point, samples, valid):
    result = {"mean": point}
    if valid:
        ordered = sorted(samples)
        for key, tail in (("95", .025), ("98.75", .00625)):
            result[key] = [quantile(ordered, tail), quantile(ordered, 1 - tail)]
    return result


def bootstrap(cells, seed, draws=DRAWS):
    """Cells are a full Cartesian product. Equal cell weights imply equal table weights."""
    rng = random.Random(seed)
    sums = {}
    output = {}
    for cell, pairs in sorted(cells.items()):
        n = len(pairs)
        section = "HU" if cell.startswith("2p-") else "multi"
        results = [[], [], []]
        means = [mean(column) for column in zip(*pairs)]
        means.append(means[0] - means[1])
        for _ in range(draws):
            a = b = 0.
            for left, right in rng.choices(pairs, k=n):
                a += left
                b += right
            results[0].append(a / n)
            results[1].append(b / n)
            results[2].append((a - b) / n)
        output[cell] = [estimate(m, samples, n > 1) for m, samples in zip(means, results)]
        for label in ("overall", section):
            if label not in sums:
                sums[label] = [0, [0.] * 3, [[0.] * draws for _ in range(3)]]
            acc = sums[label]
            acc[0] += 1
            for k in range(3):
                acc[1][k] += means[k]
                acc[2][k] = [x + y for x, y in zip(acc[2][k], results[k])]
    for label, (size, points, totals) in sums.items():
        valid = all(len(v) > 1 for v in cells.values())
        output[label] = [estimate(m / size, [s / size for s in samples], valid)
                         for m, samples in zip(points, totals)]
    return output


class Metrics:
    def __init__(self):
        self.c = Counter()
        self.times = []
        self.busts = Counter()
        self.fallbacks = Counter()
        self.worst = 0

    def add(self, game, bb):
        c = self.c
        c["sessions"] += 1
        c[game["outcome"]] += 1
        if game["hands"][-1]["end"][0] == 0:
            self.busts[len(game["hands"])] += 1
        for metric, pair in game["counts"].get("0", {}).items():
            c[metric] += pair["hits"]
            c[metric + "_opps"] += pair["opportunities"]
        for hand in game["hands"]:
            delta = (hand["end"][0] - hand["start"][0]) / bb
            self.worst = min(self.worst, delta)
            c["hands"] += 1
            c["profit"] += delta
            c["positive"] += delta > 0
            for row in hand["actions"]:
                if row["actor"] != 0:
                    continue
                info = row["diagnostics"]
                self.times.append(row["duration_us"])
                c["decisions"] += 1
                c["samples"] += info["samples"]
                c["timeout"] += info["stop_reason"] == "time_budget"
                c["fold"] += row["action"] == "fold"
                if info["fallback_strategy"]:
                    c["fallback"] += 1
                    self.fallbacks[info["fallback_strategy"]] += 1
                if row["all_in"]:
                    if row["increased_current_bet"]:
                        c["shove"] += 1
                        c["preflop_shove"] += row["street"] == "preflop"
                    else:
                        c["call_off"] += 1

    def summary(self):
        t = sorted(self.times)
        return dict(counts=dict(self.c), worst_bb=self.worst, busts_by_hand=dict(self.busts),
                    fallbacks=dict(self.fallbacks), latency_ms={
                        p: quantile(t, p / 100) / 1000 for p in (50, 95, 99, 100)} if t else {})


def review(targets, arm, job, game):
    for i, hand in enumerate(game["hands"], 1):
        delta = (hand["end"][0] - hand["start"][0]) / job["bb"]
        ref = f"{job['id']}/arm{arm}/r{game['rotation']}/h{i}"
        ratings = {}
        if delta:
            ratings["win" if delta > 0 else "loss"] = abs(delta)
        for a in hand["actions"]:
            if a["actor"] == 0:
                if a["diagnostics"]["fallback_strategy"]:
                    ratings["fallback"] = abs(delta)
                if a["all_in"]:
                    ratings["shove" if a["increased_current_bet"] else "call_off"] = a["paid"]
                ratings["slow"] = max(ratings.get("slow", 0), a["duration_us"])
        for reason, magnitude in ratings.items():
            if magnitude > targets.get(reason, {}).get("magnitude", -1):
                targets[reason] = dict(ref=ref, magnitude=magnitude, net_bb=delta)


def disagreement(group, target):
    # Only compare decisions after *identical* public prefixes, before the
    # strategies can change the path. This is a review cue, not an EV estimate.
    job = group["job"]
    for pos, (left, right) in enumerate(zip(*group["arms"])):
        a, b = left["hands"][0], right["hands"][0]
        for turn, (x, y) in enumerate(zip(a["actions"], b["actions"]), 1):
            if (x["actor"], x["action"], x["amount"]) == (y["actor"], y["action"], y["amount"]):
                continue
            spread = abs(a["end"][0] - b["end"][0]) / job["bb"]
            if x["actor"] == y["actor"] == 0 and spread > target.get("spread", -1):
                target.update(ref=f"{job['id']}/r{pos}/h1/action{turn}", spread=spread,
                              moves=[(r["action"], r["amount"]) for r in (x, y)])
            break


def analyze(manifest, groups):
    config = manifest["config"]
    cells = defaultdict(list)
    metrics = defaultdict(Metrics)
    targets = [{}, {}]
    disputed = {}
    seconds = 0
    for group in groups:
        job = group["job"]
        cell = job["cell"]
        disagreement(group, disputed)
        seconds += group["duration_us"] / 1e6
        values = tuple(score(arm, job["bb"], config["mode"]) for arm in group["arms"])
        cells[cell].append(values[::-1] if config["table"] else values)
        for i, arm in enumerate(group["arms"]):
            for game in arm:
                review(targets[i], i, job, game)
                for key in ("all", cell, f"{cell}/r{game['rotation']}"):
                    metrics[f"{i}/{key}"].add(game, job["bb"])
    estimates = bootstrap(cells, manifest["bootstrap_seed"])
    n = min(map(len, cells.values()))
    level = "98.75" if manifest["family"] == 4 else "95"
    verdict = "暂不能区分"
    eligible = (manifest["split"] == "blind" and config["mode"] == "reset"
                and not config["timed"] and not config["table"] and n >= 30 and {"HU", "multi"} <= estimates.keys())
    need = None
    if n > 1:
        var = sum(variance(left - right for left, right in values)
                  for values in cells.values()) / len(cells) ** 2
        z = NormalDist().inv_cdf(.99375 if level == "98.75" else .975)
        if var > 0:
            need = max(30, ceil(var * (z / manifest["precision"]) ** 2))
            lo, hi = estimates["overall"][2][level]
            if eligible and lo > 0 and min(estimates[s][2][level][1] for s in ("HU", "multi")) >= 0:
                verdict = "本次内部对照领先"
            elif eligible and hi < 0:
                verdict = "本次内部对照退步"
    return dict(estimates=estimates, metrics={k: m.summary() for k, m in metrics.items()},
                reviews=targets, disagreement=disputed, seconds=seconds, groups_per_cell=n, projected_groups_per_cell=need,
                verdict=verdict, level=level)


def markdown(manifest, result):
    config = manifest["config"]
    reset = config["mode"] == "reset"
    level = result["level"]
    a, b = config["arms"]
    if config["table"]:
        a, b = "测试玩家对 " + b, "测试玩家对 " + a
    units = "BB/100" if reset else "独赢率 %，差值为百分点"
    def interval(stat, key="95"):
        if key not in stat:
            return f"{stat['mean']:+.2f} [样本不足]"
        lo, hi = stat[key]
        return f"{stat['mean']:+.2f} [{lo:+.2f}, {hi:+.2f}]"

    first = manifest["jobs"][0]
    pools = sorted({",".join(j["pool"]) for j in manifest["jobs"]})
    lines = [
        f"# {a} 与 {b} · {result['verdict']}",
        "",
        f"**分层配对差值（甲减乙）** {interval(result['estimates']['overall'][2], level)} {units}，{level}% 区间。",
        "",
        f"{manifest['split']} / {config['mode']}，每格 {result['groups_per_cell']} 组，"
        f"共 {len(manifest['jobs'])} 组。对手 {' / '.join(pools)}，盲注 {first['sb']}/{first['bb']}。"
        f"受测风格 {sorted({j['focal_style'] for j in manifest['jobs']})}。每个桌型、深度、对手池、对手风格在各自层内等权。",
        "",
        f"甲 {a}，乙 {b}。版本 {config['versions']}。候选上限 {config['samples']} 样本、"
        f"{config['depth']} 层，单独配置 {config['budgets']}，时限 {config['time_ms']} ms（-1 为固定工作量），逐策略时限 {config['clocks']}，旧版保留原采样预算。",
        "",
        f"运行 {manifest['revision']}，Godot {manifest['engine']}，{manifest['workers']} 进程。"
        "开发、计时和连续比赛仅供诊断。小样本区间可能过窄。职业水平未校准。",
        "",
        f"## {units} · 层内整组重抽样 {DRAWS:,} 次",
        "",
        "| 范围 | 甲及 95% 区间 | 乙及 95% 区间 | 配对差及 95% 区间 | 配对差及 98.75% 区间 |",
        "|---|---:|---:|---:|---:|",
    ]
    estimates = result["estimates"]
    for label in ["overall", "HU", "multi"] + sorted(k for k in estimates if k not in ("overall", "HU", "multi")):
        if label in estimates:
            x, y, d = estimates[label]
            lines.append(f"| {label} | {interval(x)} | {interval(y)} | {interval(d)} | {interval(d, '98.75')} |")
    n, need = result["groups_per_cell"], result["projected_groups_per_cell"]
    lines += ["", f"累计对战进程用时 {result['seconds']:.2f} 秒。目标半宽 {manifest['precision']:g} {units}。"]
    if need:
        additional = max(0, need - n)
        hours = additional / n * result["seconds"] / 3600 / manifest["workers"]
        lines.append(f"方差粗估每格共需 {need:,} 组，比本批多 {additional:,} 组，按理想并行约多 {hours:.2f} 小时。"
                     "只用于规划新批次，不能追加样本直到显著。")
    else:
        lines.append("无法可靠估算新增样本量。")
    lines += ["", "## 复查索引", "", "按组、策略、初始相对座位和手数定位。主动全下和全下跟注按投入额选例。", ""]
    if result["disagreement"]:
        item = result["disagreement"]
        lines.append(f"- 相同公开行动后首次分歧 `{item['ref']}`，甲乙动作 {item['moves']}，"
                     f"终局相差 {item['spread']:.2f} BB。单手结果不能证明动作优劣。")
    for i, refs in enumerate(result["reviews"]):
        for reason, item in refs.items():
            lines.append(f"- {'乙甲'[i] if config['table'] else '甲乙'[i]} {reason} · `{item['ref']}`，净 {item['net_bb']:+.2f} BB")
    direct = sorted({j["cell"] for j in manifest["jobs"] if j["pool"] == [b]})
    if direct and reset:
        lines += ["", "## 直接对战", "",
                  f"以下只看甲对全桌 {b} 的收益，乙自对战另见上表。", ""]
        for key in direct:
            lines.append(f"- {key} · {interval(estimates[key][0])} BB/100（95%）")
    lines += ["", "## 行动和费用", "",
              "收益是行内原始手均值折算。分层主指标见上表。r0 为初始庄位，r1 起顺时针排列。"
              "连续赛按整场独赢计分，平局单列。出局手数分布和回退去向见 summary.json。",
              "", "| 组别 | 手数 | BB/100 | 盈利手 | 入池 | 再加注 | 翻前主动全下 | 主动全下 | 全下跟注 | "
              "爆仓 | 最差 BB | 回退 | 超时 | 决策 p50/p95/p99 ms | 独赢/平/场次 |",
              "|---|" + "---:|" * 14]
    for key, row in sorted(result["metrics"].items(), key=lambda pair: (not pair[0].endswith("/all"), pair[0])):
        c = Counter(row["counts"])
        t = row["latency_ms"]
        def rate(k, base="hands"):
            return f"{c[k]}/{c[base]}"
        latency = "/".join(f"{t[p]:.2f}" for p in (50, 95, 99)) if t else "—"
        lines.append(f"| {'乙甲'[int(key[0])] if config['table'] else '甲乙'[int(key[0])]} {key[2:]} | {c['hands']} | {100*c['profit']/c['hands']:+.2f} | "
                     f"{rate('positive')} | {rate('vpip','vpip_opps')} | {rate('reraise','reraise_opps')} | "
                     f"{rate('preflop_shove')} | {rate('shove')} | {rate('call_off')} | "
                     f"{sum(row['busts_by_hand'].values())}/{c['sessions']} | {row['worst_bb']:.1f} | "
                     f"{rate('fallback','decisions')} | {rate('timeout','decisions')} | {latency} | "
                     f"{c['win']}/{c['tie']}/{c['sessions']} |")
    return "\n".join(lines) + "\n"
