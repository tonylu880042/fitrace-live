# FitRace Live — GCP 台灣機房部署紀錄與維運手冊

更新日期：2026-12-08

本文件記錄 **FitRace Live** 部署於 Google Cloud Platform（台灣彰化機房）的正式設定、連線方式、重新部署腳本與日常維運指令。

> **安全提醒**：`FITRACE_ADMIN_KEY` 僅保存於 VM 本機的 `/etc/fitrace-live.env`（權限 `600`），**不寫入 Git 儲存庫**。需要查詢時請使用下方指令從 VM 讀取。

---

## 1. 服務網址與連線設定

| 用途 | 位址 / 填法 | 說明 |
| --- | --- | --- |
| **大螢幕實況看板** | `https://35-189-181-75.sslip.io/display` | Caddy 自動簽發 Let's Encrypt 憑證，WebSocket 自動走 `wss://` |
| **雲端賽事控制台** | `https://35-189-181-75.sslip.io/admin` | 需輸入 `FITRACE_ADMIN_KEY` |
| **公開房間列表 API** | `https://35-189-181-75.sslip.io/rooms` | JSON 健康檢查與房間查詢 |
| **FitOS Android App（現有版本）** | Host 填 **`35.189.181.75:8080`** | 因目前 `RaceClient.kt` 寫死 `http://` / `ws://`，暫透過 8080 埠直連；日後改支援 `https://` / `wss://` 後可改連 `35-189-181-75.sslip.io` |

---

## 2. GCP 雲端資源配置

| 項目 | 設定值 |
| --- | --- |
| **GCP 專案 ID** | `fitrace-live-tw`（名稱：`FitRace Live`） |
| **帳單帳戶** | 綁定 Google Developer Program 每月 GCP Credits 的帳單帳戶（ID 不寫入公開儲存庫，請至 GCP Console → Billing 查詢） |
| **區域 / 可用區** | `asia-east1-b`（台灣彰化） |
| **VM 名稱** | `fitrace-live-vm` |
| **機器規格** | `e2-small`（2 vCPU / 2 GB RAM）+ 本機 2 GB Swap（`/swapfile`） |
| **作業系統 / 磁碟** | Debian 12（`debian-cloud/debian-12`），20 GB `pd-standard` |
| **網路標籤（Tags）** | `fitrace-live` |
| **防火牆規則** | `allow-fitrace-web`（允許 `INGRESS` `tcp:80, 443, 8080` 至 tag `fitrace-live`） |
| **外部 IP** | `35.189.181.75`（目前為浮動外部 IP；若關機再開可能變更，見 §5） |
| **HTTPS 網域** | `35-189-181-75.sslip.io`（透過 `sslip.io` + Caddy 自動 HTTPS） |

---

## 3. VM 本機目錄與服務架構

| 路徑 / 服務 | 職責 |
| --- | --- |
| `/opt/fitrace-live/server/` | Rust 原始碼與編譯產物（`target/release/fitrace_live`） |
| `/opt/fitrace-live/web/` | `display.html`、`admin.html`（release 版於編譯時以 `include_str!` 編進執行檔；改 HTML 必須重新編譯並重啟） |
| `/var/lib/fitrace-live/fitrace.db` | SQLite WAL 持久化資料庫（房間快照與歷史成績） |
| `/etc/fitrace-live.env` | 環境變數（`FITRACE_PORT=8080`、`FITRACE_DB`、`FITRACE_ADMIN_KEY`，`chmod 600`） |
| `/etc/systemd/system/fitrace-live.service` | systemd 常駐服務（`Restart=always`、`LimitNOFILE=65536`） |
| `/etc/caddy/Caddyfile` | Caddy 反向代理（`<DOMAIN> -> 127.0.0.1:8080`，自動 TLS 與 WebSocket Upgrade） |

---

## 4. 一鍵重新部署（更新程式碼到 GCP）

修改 `server/` 或 `web/` 後，在專案根目錄執行：

```bash
./server/deploy_gcp.sh
```

腳本會自動打包 `server/` 與 `web/`、透過 `gcloud compute scp` 上傳到 `fitrace-live-vm`、執行 `server/setup_vm.sh` 重新編譯與重啟服務，最後驗證 `https://<DOMAIN>/rooms` 回應。

> 只修改 `web/display.html` 或 `web/admin.html` 也必須重跑此腳本：release 版的網頁是編譯時編進執行檔的，直接 `scp` 覆蓋 `/opt/fitrace-live/web/` 不會生效。
>
> 腳本打包的是**本機工作目錄**（含未 commit 的修改），不是某個 commit。部署前請先 commit，才能對得上線上跑的是哪一版。

---

## 5. 日常維運指令速查

### 查詢管理金鑰（`FITRACE_ADMIN_KEY`）
```bash
gcloud compute ssh --project=fitrace-live-tw --zone=asia-east1-b fitrace-live-vm \
  --command="sudo grep '^FITRACE_ADMIN_KEY=' /etc/fitrace-live.env"
```

### 查看即時日誌與服務狀態
```bash
# FitRace Live 伺服器日誌
gcloud compute ssh --project=fitrace-live-tw --zone=asia-east1-b fitrace-live-vm \
  --command="sudo journalctl -u fitrace-live -f"

# Caddy HTTPS 代理日誌
gcloud compute ssh --project=fitrace-live-tw --zone=asia-east1-b fitrace-live-vm \
  --command="sudo journalctl -u caddy -n 50 --no-pager"

# 檢查服務狀態
gcloud compute ssh --project=fitrace-live-tw --zone=asia-east1-b fitrace-live-vm \
  --command="sudo systemctl status fitrace-live caddy --no-pager"
```

### 省額度：非展示期間關機／重新開機
```bash
# 關機（停止計費 CPU/RAM，僅保留 20GB 磁碟）
gcloud compute instances stop fitrace-live-vm \
  --project=fitrace-live-tw --zone=asia-east1-b

# 開機
gcloud compute instances start fitrace-live-vm \
  --project=fitrace-live-tw --zone=asia-east1-b
```

> **浮動 IP 注意事項**：關機重開後若外部 IP 改變，請 SSH 進去重跑一次 `bash /tmp/setup_vm.sh`（或改寫 `/etc/caddy/Caddyfile` 並 `sudo systemctl reload caddy`）更新 `sslip.io` 網域；若要固定 IP，請到 GCP Console → VPC network → IP addresses 將 `35.189.181.75` 升級為 **Static**。

### 換成自訂網域（例如 `live.fitrace.example.com`）
1. 在 DNS 將 `A` 紀錄指向 VM 的外部 IP（建議先升級為 Static IP）。
2. SSH 進 VM 修改 `/etc/caddy/Caddyfile`：
   ```caddy
   live.fitrace.example.com {
       reverse_proxy 127.0.0.1:8080
   }
   ```
3. 執行 `sudo systemctl reload caddy`，Caddy 會自動替新網域申請 Let's Encrypt 憑證。

### 備份 SQLite 資料庫到本機
```bash
gcloud compute scp --project=fitrace-live-tw --zone=asia-east1-b \
  fitrace-live-vm:/var/lib/fitrace-live/fitrace.db ./fitrace-backup-$(date +%Y%m%d).db
```

---

## 6. 從零重建同規格環境（災難復原參考）

```bash
# 1. 建立防火牆規則
gcloud compute firewall-rules create allow-fitrace-web \
  --project=fitrace-live-tw \
  --allow=tcp:80,tcp:443,tcp:8080 \
  --target-tags=fitrace-live \
  --description="Allow HTTP, HTTPS/WSS (Caddy), and FitRace direct port 8080"

# 2. 建立台灣機房 e2-small VM
gcloud compute instances create fitrace-live-vm \
  --project=fitrace-live-tw \
  --zone=asia-east1-b \
  --machine-type=e2-small \
  --image-family=debian-12 \
  --image-project=debian-cloud \
  --boot-disk-size=20GB \
  --boot-disk-type=pd-standard \
  --tags=fitrace-live

# 3. 執行一鍵部署
./server/deploy_gcp.sh
```
