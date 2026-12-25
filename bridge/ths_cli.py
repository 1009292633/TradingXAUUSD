#!/usr/bin/env python3
"""
Tonghuashun (THS) CLI & Local HTTP Bridge for Gold Market Data (Au99.99).

Usage:
  python3 ths_cli.py gold --symbol Au9999
  python3 ths_cli.py gold --symbol Au9999 --json
  python3 ths_cli.py list --json
  python3 ths_cli.py serve --host 127.0.0.1 --port 8765

Optional external CLI integration:
  Set THS_CLI_CMD to delegate quote fetching to a local Tonghuashun CLI
  (e.g. iwencai-cli, opencli, or a custom script), using {symbol} placeholder:
    export THS_CLI_CMD="opencli ths quote {symbol} --json"
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import shlex
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any, Dict, List, Optional


SYMBOLS: Dict[str, Dict[str, str]] = {
    "AU9999": {
        "secid": "118.Au9999",
        "sge_instid": "Au99.99",
        "code": "Au99.99",
        "name": "黄金9999",
        "exchange": "上海黄金交易所",
        "unit": "元/克",
    },
    "AU9995": {
        "secid": "118.Au9995",
        "sge_instid": "Au99.95",
        "code": "Au99.95",
        "name": "黄金9995",
        "exchange": "上海黄金交易所",
        "unit": "元/克",
    },
    "AUTD": {
        "secid": "118.AUTD",
        "sge_instid": "Au(T+D)",
        "code": "Au(T+D)",
        "name": "黄金延期",
        "exchange": "上海黄金交易所",
        "unit": "元/克",
    },
}


def normalize_symbol(symbol: str) -> str:
    cleaned = symbol.strip().upper().replace(".", "").replace("(", "").replace(")", "")
    if cleaned in ("AU9999", "AU99.99", "HJ9999", "GOLD"):
        return "AU9999"
    if cleaned in ("AU9995", "AU99.95"):
        return "AU9995"
    if cleaned in ("AUTD", "AU(T+D)", "AU_TD"):
        return "AUTD"
    return cleaned if cleaned in SYMBOLS else "AU9999"


def _http_get_json(url: str, timeout: float = 6.0, retries: int = 3) -> Dict[str, Any]:
    last_err: Optional[Exception] = None
    for attempt in range(retries):
        try:
            proc = subprocess.run(
                ["curl", "-sS", "--max-time", str(int(timeout)), url],
                capture_output=True,
                text=True,
                check=False,
            )
            if proc.returncode == 0 and proc.stdout.strip():
                return json.loads(proc.stdout)
            last_err = RuntimeError(proc.stderr.strip() or f"curl exited {proc.returncode}")
        except Exception as exc:
            last_err = exc
        if attempt < retries - 1:
            import time
            time.sleep(0.4)
    raise RuntimeError(f"HTTP request failed after {retries} attempts: {last_err}")


def _scale_price(raw_val: Any) -> float:
    if raw_val is None or raw_val == "-":
        return 0.0
    try:
        return round(float(raw_val) / 100.0, 2)
    except (TypeError, ValueError):
        return 0.0


def fetch_quote_via_external_cli(symbol_key: str, cmd_template: str) -> Dict[str, Any]:
    """Run user-configured Tonghuashun CLI command and parse JSON output."""
    meta = SYMBOLS[symbol_key]
    cmd_str = cmd_template.format(symbol=meta["code"], raw_symbol=symbol_key)
    args = shlex.split(cmd_str)
    proc = subprocess.run(
        args,
        capture_output=True,
        text=True,
        timeout=12,
        check=False,
    )
    if proc.returncode != 0:
        raise RuntimeError(
            f"External CLI exited with {proc.returncode}: {proc.stderr.strip() or proc.stdout.strip()}"
        )
    stdout = proc.stdout.strip()
    parsed = json.loads(stdout)
    if isinstance(parsed, dict) and "price" in parsed:
        parsed.setdefault("symbol", meta["code"])
        parsed.setdefault("name", meta["name"])
        parsed.setdefault("exchange", meta["exchange"])
        parsed.setdefault("unit", meta["unit"])
        parsed.setdefault("source", f"external-cli ({args[0]})")
        parsed.setdefault("cliCommand", cmd_str)
        parsed.setdefault("updatedAt", dt.datetime.now(dt.timezone.utc).astimezone().isoformat())
        return parsed
    raise ValueError("External CLI JSON must include at least a 'price' field.")


def _fetch_batch_quotes() -> Dict[str, Dict[str, Any]]:
    secids = ",".join(meta["secid"] for meta in SYMBOLS.values())
    url = (
        "https://push2.eastmoney.com/api/qt/ulist.np/get?"
        f"fltt=2&secids={urllib.parse.quote(secids)}"
        "&fields=f2,f3,f4,f5,f6,f12,f14,f15,f16,f17,f18"
    )
    payload = _http_get_json(url, timeout=3.0, retries=1)
    diff = (payload.get("data") or {}).get("diff") or []
    by_code: Dict[str, Dict[str, Any]] = {}
    for row in diff:
        code = str(row.get("f12", "")).upper()
        if code:
            by_code[code] = row
    return by_code


def _to_float(val: Any) -> float:
    if val is None or val == "-":
        return 0.0
    try:
        return round(float(val), 2)
    except (TypeError, ValueError):
        return 0.0


def _fetch_sge_daily_fallback(symbol_key: str, include_trends: bool = True) -> Dict[str, Any]:
    """Fetch official Shanghai Gold Exchange daily OHLC series as reliable primary/fallback source."""
    meta = SYMBOLS[symbol_key]
    instid = urllib.parse.quote(meta["sge_instid"])
    url = f"https://www.sge.com.cn/graph/Dailyhq?instid={instid}"
    payload = _http_get_json(url, timeout=6.0, retries=2)
    rows = payload.get("time") or []
    if not rows:
        raise RuntimeError(f"SGE Dailyhq returned no rows for {meta['sge_instid']}")

    # Each row: [date_str, open, close, low, high]
    latest = rows[-1]
    prev = rows[-2] if len(rows) >= 2 else latest
    open_price = round(float(latest[1]), 2)
    price = round(float(latest[2]), 2)
    low = round(float(latest[3]), 2)
    high = round(float(latest[4]), 2)
    prev_close = round(float(prev[2]), 2)
    change = round(price - prev_close, 2)
    change_pct = round((change / prev_close) * 100.0, 2) if prev_close > 0 else 0.0

    trends: List[Dict[str, Any]] = []
    if include_trends:
        for row in rows[-60:]:
            trends.append(
                {
                    "time": str(row[0])[5:],  # MM-DD
                    "price": round(float(row[2]), 2),
                }
            )

    return {
        "symbol": meta["code"],
        "symbolKey": symbol_key,
        "name": meta["name"],
        "exchange": meta["exchange"],
        "unit": meta["unit"],
        "price": price,
        "change": change,
        "changePercent": change_pct,
        "open": open_price,
        "high": high,
        "low": low,
        "prevClose": prev_close,
        "volume": 0,
        "amount": 0.0,
        "trends": trends,
        "source": f"ths-cli-bridge (SGE Official {latest[0]})",
        "cliCommand": f"ths_cli.py gold --symbol {meta['code']} --json",
        "updatedAt": dt.datetime.now(dt.timezone.utc).astimezone().isoformat(),
    }


def fetch_quote_builtin(
    symbol_key: str,
    include_trends: bool = True,
    batch_cache: Optional[Dict[str, Dict[str, Any]]] = None,
) -> Dict[str, Any]:
    """Fetch live SGE gold quote and intraday trends, falling back to SGE Official Dailyhq."""
    meta = SYMBOLS[symbol_key]
    secid = meta["secid"]
    try:
        by_code = batch_cache if batch_cache is not None else _fetch_batch_quotes()
        data = by_code.get(symbol_key)
        if not data:
            raise RuntimeError(f"No quote data returned for {symbol_key}")
    except Exception:
        return _fetch_sge_daily_fallback(symbol_key, include_trends=include_trends)

    prev_close = _to_float(data.get("f18"))
    raw_price = _to_float(data.get("f2"))
    price = raw_price if raw_price > 0 else prev_close
    change_pct = _to_float(data.get("f3"))
    change = _to_float(data.get("f4"))
    volume = int(data.get("f5") or 0)
    amount = float(data.get("f6") or 0.0)
    high = _to_float(data.get("f15")) or price
    low = _to_float(data.get("f16")) or price
    open_price = _to_float(data.get("f17")) or price

    trends: List[Dict[str, Any]] = []
    if include_trends:
        trends_url = (
            "https://push2.eastmoney.com/api/qt/stock/trends2/get?"
            f"secid={urllib.parse.quote(secid)}"
            "&fields1=f1,f2,f3,f4,f5,f6,f7,f8,f9,f10,f11,f12,f13"
            "&fields2=f51,f52,f53,f54,f55,f56,f57,f58"
        )
        try:
            t_payload = _http_get_json(trends_url, timeout=3.0, retries=1)
            raw_trends = (t_payload.get("data") or {}).get("trends") or []
            step = max(1, len(raw_trends) // 120)
            sampled = raw_trends[::step]
            if raw_trends and sampled[-1] != raw_trends[-1]:
                sampled.append(raw_trends[-1])
            for row in sampled:
                parts = str(row).split(",")
                if len(parts) >= 3:
                    time_str = parts[0].split(" ")[-1][:5]
                    trends.append(
                        {
                            "time": time_str,
                            "price": float(parts[2]),
                        }
                    )
        except Exception:
            try:
                trends = _fetch_sge_daily_fallback(symbol_key, include_trends=True)["trends"]
            except Exception:
                trends = []

    return {
        "symbol": meta["code"],
        "symbolKey": symbol_key,
        "name": data.get("f14") or meta["name"],
        "exchange": meta["exchange"],
        "unit": meta["unit"],
        "price": price,
        "change": change,
        "changePercent": change_pct,
        "open": open_price,
        "high": high,
        "low": low,
        "prevClose": prev_close,
        "volume": volume,
        "amount": amount,
        "trends": trends,
        "source": "ths-cli-bridge (SGE Live)",
        "cliCommand": f"ths_cli.py gold --symbol {meta['code']} --json",
        "updatedAt": dt.datetime.now(dt.timezone.utc).astimezone().isoformat(),
    }


def get_gold_quote(symbol: str = "AU9999", include_trends: bool = True) -> Dict[str, Any]:
    symbol_key = normalize_symbol(symbol)
    ext_cmd = os.environ.get("THS_CLI_CMD", "").strip()
    if ext_cmd:
        return fetch_quote_via_external_cli(symbol_key, ext_cmd)
    return fetch_quote_builtin(symbol_key, include_trends=include_trends)


def get_gold_list() -> List[Dict[str, Any]]:
    ext_cmd = os.environ.get("THS_CLI_CMD", "").strip()
    batch_cache: Optional[Dict[str, Dict[str, Any]]] = None
    if not ext_cmd:
        try:
            batch_cache = _fetch_batch_quotes()
        except Exception:
            batch_cache = None
    results: List[Dict[str, Any]] = []
    for key in ("AU9999", "AU9995", "AUTD"):
        try:
            if ext_cmd:
                results.append(fetch_quote_via_external_cli(key, ext_cmd))
            else:
                results.append(fetch_quote_builtin(key, include_trends=False, batch_cache=batch_cache))
        except Exception as exc:
            meta = SYMBOLS[key]
            results.append(
                {
                    "symbol": meta["code"],
                    "symbolKey": key,
                    "name": meta["name"],
                    "exchange": meta["exchange"],
                    "unit": meta["unit"],
                    "error": str(exc),
                }
            )
    return results


class BridgeHandler(BaseHTTPRequestHandler):
    server_version = "THSGoldBridge/1.0"

    def _send_json(self, status: int, body: Any) -> None:
        encoded = json.dumps(body, ensure_ascii=False, indent=2).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(encoded)))
        self.send_header("Access-Control-Allow-Origin", "*")
        self.end_headers()
        self.wfile.write(encoded)

    def do_GET(self) -> None:  # noqa: N802
        parsed = urllib.parse.urlparse(self.path)
        path = parsed.path.rstrip("/") or "/"
        query = urllib.parse.parse_qs(parsed.query)

        try:
            if path == "/api/health":
                self._send_json(
                    200,
                    {
                        "status": "ok",
                        "cliMode": "external" if os.environ.get("THS_CLI_CMD") else "builtin",
                        "externalCommand": os.environ.get("THS_CLI_CMD") or None,
                        "timestamp": dt.datetime.now(dt.timezone.utc).astimezone().isoformat(),
                    },
                )
                return

            if path in ("/api/gold", "/api/gold/au9999"):
                symbol = query.get("symbol", ["AU9999"])[0]
                data = get_gold_quote(symbol=symbol, include_trends=True)
                self._send_json(200, data)
                return

            if path == "/api/gold/list":
                items = get_gold_list()
                self._send_json(
                    200,
                    {
                        "items": items,
                        "updatedAt": dt.datetime.now(dt.timezone.utc).astimezone().isoformat(),
                    },
                )
                return

            self._send_json(404, {"error": f"Unknown endpoint: {path}"})
        except Exception as exc:
            self._send_json(502, {"error": str(exc)})

    def log_message(self, fmt: str, *args: Any) -> None:
        ts = dt.datetime.now().strftime("%H:%M:%S")
        sys.stderr.write(f"[{ts}] {self.address_string()} - {fmt % args}\n")


def print_human_quote(q: Dict[str, Any]) -> None:
    sign = "+" if q["change"] >= 0 else ""
    print(f"=== {q['name']} ({q['symbol']}) | {q['exchange']} ===")
    print(f"最新价: {q['price']:.2f} {q['unit']}  ({sign}{q['change']:.2f} / {sign}{q['changePercent']:.2f}%)")
    print(f"今  开: {q['open']:.2f}   昨  收: {q['prevClose']:.2f}")
    print(f"最  高: {q['high']:.2f}   最  低: {q['low']:.2f}")
    print(f"成交量: {q['volume']}   分时点数: {len(q.get('trends', []))}")
    print(f"数据源: {q['source']}")
    print(f"更新时间: {q['updatedAt']}")


def main() -> int:
    parser = argparse.ArgumentParser(description="同花顺 CLI 黄金数据桥接工具")
    sub = parser.add_subparsers(dest="command", required=True)

    p_gold = sub.add_parser("gold", help="查询黄金行情")
    p_gold.add_argument("--symbol", default="Au99.99", help="合约代码，如 Au99.99 / Au99.95 / AUTD")
    p_gold.add_argument("--json", action="store_true", help="以 JSON 格式输出")

    p_list = sub.add_parser("list", help="查询国内现货黄金列表")
    p_list.add_argument("--json", action="store_true", help="以 JSON 格式输出")

    p_serve = sub.add_parser("serve", help="启动本地 HTTP 桥接服务供 iOS App 调用")
    p_serve.add_argument("--host", default="127.0.0.1", help="监听地址（模拟器用 127.0.0.1，真机调试可用 0.0.0.0）")
    p_serve.add_argument("--port", type=int, default=8765, help="监听端口，默认 8765")

    args = parser.parse_args()

    if args.command == "gold":
        data = get_gold_quote(args.symbol, include_trends=True)
        if args.json:
            print(json.dumps(data, ensure_ascii=False, indent=2))
        else:
            print_human_quote(data)
        return 0

    if args.command == "list":
        items = get_gold_list()
        if args.json:
            print(json.dumps({"items": items}, ensure_ascii=False, indent=2))
        else:
            for item in items:
                if "error" in item:
                    print(f"{item['symbol']}: ERROR {item['error']}")
                else:
                    sign = "+" if item["change"] >= 0 else ""
                    print(f"{item['symbol']:8s} {item['name']:8s} {item['price']:8.2f} {item['unit']} ({sign}{item['changePercent']:.2f}%)")
        return 0

    if args.command == "serve":
        server = ThreadingHTTPServer((args.host, args.port), BridgeHandler)
        print(f"THS Gold CLI Bridge listening on http://{args.host}:{args.port}")
        print(f"  - Health: http://{args.host}:{args.port}/api/health")
        print(f"  - Au99.99: http://{args.host}:{args.port}/api/gold/au9999")
        print(f"  - List:   http://{args.host}:{args.port}/api/gold/list")
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            print("\nShutting down bridge server.")
            server.server_close()
        return 0

    return 1


if __name__ == "__main__":
    raise SystemExit(main())
