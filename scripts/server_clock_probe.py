# -*- coding: utf-8 -*-
"""
Mede o viés entre a CHEGADA PREVISTA (relógio NTP + RTT/2) e o instante em que o
servidor da Xiaomi realmente processa a requisição, usando a virada do cabeçalho
HTTP `Date` (resolução 1 s) como régua. Não usa cookie, não envia solicitação de
desbloqueio: só HEAD na raiz de sgp-api.buy.mi.com (resposta 404 do front-end).

Saída: viés b em ms (b = chegada_real_no_relógio_do_servidor - chegada_prevista).
  b > 0  -> chegamos MAIS TARDE do que o engine acha
  b < 0  -> chegamos MAIS CEDO do que o engine acha

Uso: python -I server_clock_probe.py [--trials 60] [--json]
"""
from __future__ import annotations

import argparse
import json
import statistics
import sys
import time
from email.utils import parsedate_to_datetime

import ntplib
import requests

BASE = "https://sgp-api.buy.mi.com"
NTP_SERVERS = ("time.google.com", "pool.ntp.org", "time.windows.com")

_anchor_wall = time.time()
_anchor_perf = time.perf_counter()


def now() -> float:
    return _anchor_wall + (time.perf_counter() - _anchor_perf)


def sync_ntp() -> float:
    global _anchor_wall, _anchor_perf
    offs = []
    c = ntplib.NTPClient()
    for s in NTP_SERVERS:
        try:
            offs.append(c.request(s, version=3, timeout=3).offset)
        except Exception:
            pass
    off = statistics.median(offs) if offs else 0.0
    _anchor_perf = time.perf_counter()
    _anchor_wall = time.time() + off
    return off


def session() -> requests.Session:
    s = requests.Session()
    s.headers.update({"User-Agent": "okhttp/4.12.0", "Connection": "Keep-Alive"})
    return s


def rtt_samples(s: requests.Session, n: int) -> list[float]:
    out = []
    for i in range(n + 1):
        t0 = time.perf_counter()
        try:
            s.head(BASE, timeout=5)
        except Exception:
            continue
        if i:
            out.append(time.perf_counter() - t0)
    return out


def wait_until(t: float) -> None:
    while True:
        r = t - now()
        if r <= 0:
            return
        time.sleep(r - 0.03 if r > 0.05 else 0)


def probe(trials: int) -> dict:
    ntp_off = sync_ntp()
    s = session()
    rtts = rtt_samples(s, 12)
    one_way = statistics.median(rtts) / 2
    # escada adaptativa sobre delta (ms) = chegada prevista - virada do segundo
    delta, step, last, reversals, pts = 0.0, 64.0, None, [], []
    for _ in range(trials):
        n = float(int(now()) + 2)                  # próxima virada com folga
        send = n + delta / 1000 - one_way
        wait_until(send)
        t0 = time.perf_counter()
        try:
            r = s.head(BASE, timeout=5)
        except Exception:
            continue
        rtt = time.perf_counter() - t0
        d = r.headers.get("Date")
        if not d:
            return {"error": "servidor não enviou Date"}
        srv = parsedate_to_datetime(d).timestamp()
        after = srv >= n                           # servidor já estava no segundo n?
        pts.append((round(delta, 1), after, round(rtt * 1000)))
        # se 'after', a chegada real já passou a virada -> prever mais cedo
        if last is not None and after != last:
            reversals.append(delta)
            step = max(step / 2, 2.0)
        last = after
        delta += -step if after else step
    if len(reversals) < 4:
        return {"error": "poucas reversões", "points": pts}
    tail = reversals[2:]
    thr = statistics.mean(tail)                    # delta* em que a chegada real = virada
    return {
        "ntp_offset_ms": round(ntp_off * 1000, 1),
        "rtt_median_ms": round(statistics.median(rtts) * 1000, 1),
        "rtt_p10_ms": round(sorted(rtts)[len(rtts) // 10] * 1000, 1),
        "rtt_p90_ms": round(sorted(rtts)[(len(rtts) * 9) // 10] * 1000, 1),
        "threshold_ms": round(thr, 1),
        "bias_ms": round(-thr, 1),                 # b = -delta*
        "spread_ms": round(statistics.pstdev(tail), 1),
        "reversals": len(reversals),
        "trials": len(pts),
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--trials", type=int, default=60)
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    res = probe(a.trials)
    if a.json:
        print(json.dumps(res))
    else:
        for k, v in res.items():
            if k != "points":
                print(f"{k}: {v}")
    return 0 if "error" not in res else 1


if __name__ == "__main__":
    sys.exit(main())
