#!/usr/bin/env python3
"""Fetch live street (parallel) exchange rates for TrustPay, hourly.

Sources (all free, no API key):
  - USD/MMK street buy/sell: https://etcurrency.com/usd-to-mmk-black-market
    (parallel/P2P indicative rate, updated hourly; parsed from the page).
  - USD crosses (THB/KRW/MYR/SGD per USD): https://open.er-api.com/v6/latest/USD
    (free, no key; these are normal free-floating currencies, so the
    cross is reliable).

THB/KRW/MYR/SGD street rates are derived:  X/MMK = (USD/MMK street)
  / (USD/X). E.g. THB sell = 5393 / 33.99 = 158.67 MMK per THB,
  which matches the street THB quotes observed in Myanmar (~156).

Writes rates.json (or the path in argv[1]) and exits 0 only when the
parse succeeded and the numbers pass sanity checks. On any failure it
exits 1 WITHOUT writing, so the last good file stays in place.
Standard library only.
"""

import json
import re
import sys
import urllib.request
from datetime import datetime, timezone

ETC_URL = "https://etcurrency.com/usd-to-mmk-black-market"
ER_API_URL = "https://open.er-api.com/v6/latest/USD"

# (currency code, decimals to show in the app)
CURRENCIES = [
    ("USD", 0),
    ("THB", 2),
    ("KRW", 3),
    ("MYR", 1),
    ("SGD", 1),
]

# Sanity bounds for the USD/MMK street rate; refuse to publish garbage
# if the source page ever changes format.
USD_BUY_MIN, USD_BUY_MAX = 4000.0, 7000.0
USD_SELL_MIN, USD_SELL_MAX = 4000.0, 7500.0

HEADERS = {"User-Agent": "TrustPay-Rates-Bot/1.0 (+https://trustpay-ashen.vercel.app)"}


def fetch_text(url, timeout=20):
    req = urllib.request.Request(url, headers=HEADERS)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read().decode("utf-8", errors="replace")


def parse_usd_street(html):
    """Return (buy, sell) MMK per USD from the etcurrency page."""
    patterns = [
        # Meta description: "5,300 MMK/USD · Sell 5,393 MMK/USD · Official ..."
        r"([\d,]+(?:\.\d+)?)\s*MMK/USD\s*·\s*Sell\s*([\d,]+(?:\.\d+)?)",
        # Body text: "Buy Rate, 5,322, MMK/USD, Sell Rate, 5,489.5, MMK/USD"
        r"Buy Rate,?\s*([\d,]+(?:\.\d+)?),?\s*MMK/USD,?\s*Sell Rate,?\s*"
        r"([\d,]+(?:\.\d+)?)",
    ]
    for pat in patterns:
        m = re.search(pat, html)
        if m:
            buy = float(m.group(1).replace(",", ""))
            sell = float(m.group(2).replace(",", ""))
            return buy, sell
    raise ValueError("USD/MMK street rate not found in etcurrency page")


def main():
    out_path = sys.argv[1] if len(sys.argv) > 1 else "rates.json"

    html = fetch_text(ETC_URL)
    usd_buy, usd_sell = parse_usd_street(html)
    if not (USD_BUY_MIN <= usd_buy <= USD_BUY_MAX):
        raise ValueError(f"USD buy {usd_buy} outside sane bounds")
    if not (USD_SELL_MIN <= usd_sell <= USD_SELL_MAX):
        raise ValueError(f"USD sell {usd_sell} outside sane bounds")
    if usd_sell < usd_buy:
        raise ValueError(f"USD sell {usd_sell} < buy {usd_buy}")

    er = json.loads(fetch_text(ER_API_URL))
    crosses = er["rates"]  # units of X per 1 USD

    rates = {}
    for code, decimals in CURRENCIES:
        if code == "USD":
            buy, sell = usd_buy, usd_sell
        else:
            per_usd = float(crosses[code])  # X per USD
            buy = usd_buy / per_usd
            sell = usd_sell / per_usd
        rates[code] = {
            "buy": round(buy, decimals),
            "sell": round(sell, decimals),
            "decimals": decimals,
        }

    payload = {
        "updated_at": datetime.now(timezone.utc).strftime(
            "%Y-%m-%dT%H:%M:%SZ"
        ),
        "source": "ETCurrency parallel (street) rate + ExchangeRate-API crosses",
        "note": (
            "Indicative street rates; merchants set their own buy/sell prices."
        ),
        "rates": rates,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(payload, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(
        f"Wrote {out_path}: USD {usd_buy}/{usd_sell} | "
        + " | ".join(f"{c} {rates[c]['buy']}/{rates[c]['sell']}" for c, _ in CURRENCIES[1:])
    )


if __name__ == "__main__":
    main()
