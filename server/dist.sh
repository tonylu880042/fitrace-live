#!/bin/sh
# 打包給客戶：產出 ../dist/fitrace_live 單一執行檔（網頁已編進去），並把本機家目錄從內嵌路徑中換掉。
# ponytail: 只編本機平台；客戶是 Linux/Windows 時再加 --target 與對應的 linker
cd "$(dirname "$0")" || exit 1
RUSTFLAGS="--remap-path-prefix=$HOME=~" cargo build --release --bin fitrace_live --target-dir target-dist || exit 1
mkdir -p ../dist && cp target-dist/release/fitrace_live ../dist/ && echo "已輸出 dist/fitrace_live"
