# 同花顺 CLI 黄金数据本地桥接服务

由于 iOS 沙盒无法直接执行 macOS 命令行工具，本项目通过本地轻量级 Python CLI + HTTP 桥接服务 (`ths_cli.py`) 为 iOS App 提供上海黄金交易所现货黄金（`Au99.99`、`Au99.95`、`Au(T+D)`）实时行情与分时走势数据。

## 快速启动

### 1. 命令行直接查看黄金数据
```bash
python3 ths_cli.py gold --symbol Au99.99
python3 ths_cli.py gold --symbol Au99.99 --json
python3 ths_cli.py list
```

### 2. 启动 HTTP 桥接服务（供 iOS 模拟器 / 真机连接）
```bash
# 仅本机 iOS 模拟器访问：
python3 ths_cli.py serve --host 127.0.0.1 --port 8765

# 如需同一局域网 iPhone 真机访问：
python3 ths_cli.py serve --host 0.0.0.0 --port 8765
```

### 3. 接入自定义同花顺 CLI（可选）
如果你本地已安装 `iwencai-cli`、`opencli` 或其他同花顺 CLI 工具，可通过环境变量 `THS_CLI_CMD` 注入：
```bash
export THS_CLI_CMD="opencli ths quote {symbol} --json"
python3 ths_cli.py serve --port 8765
```
外部 CLI 只需返回包含 `price` 字段的 JSON 即可自动接入 iOS App。
