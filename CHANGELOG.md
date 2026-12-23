# 更新紀錄

## v0.9.22

### 修：壁紙卡卡的、有時候黑一下、有時直接不動

v0.9.19～0.9.21 的鎖定畫面同步下手太重：

1. **每次都寫檔＋`killall WallpaperAgent`** → WallpaperAgent 重啟時桌面會黑一下、影片跟著頓一下（換壁紙、鎖定、解鎖都會觸發）
   - 現在先比對：`Idle` 已經跟 `Desktop` 一樣就**完全不寫檔、不重啟**
   - 鎖定前那次同步不再重啟 agent
2. **每分鐘自檢在主執行緒解析整個 `Index.plist`**（694 個節點、上百個 binary plist）→ 定期卡一下
   - 改丟到背景 `utility` 佇列
3. **卡住時復原太慢**（第一次只 seek、要等 9～12 秒才重建）
   - 第一次直接 `playImmediately(atRate:)`
   - 第二次就 `softRebuildPlayer()`（不黑閃）
   - `automaticallyWaitsToMinimizeStalling = false`（不為了緩衝而停格）

實測（背景播放 60 秒）：CPU 1.2～2.5%、`UNFREEZE` 0 次、`AERIAL` 0 次、`STORE idle` 0 次，播放時間正常前進。

## v0.9.21

### 「懸空海報」問題的長期防護（三層）

1. **不製造**：`prunePosters` 掃 `Index.plist`，任何被指到的海報一律不刪
2. **套用／啟動／鎖定時修**：`fixMissingPosterRefs()` 把指到不存在檔案的位置改指到現有海報
3. **每分鐘自檢**：`healthTick` 每 20 次呼叫 `verifyPosterRefs()`，發現 dangling 立刻修並記 `POSTER-CHECK dangling`

修掉 `posterRefsInStore()` 讀不到資料的 bug：`Configuration` 是 binary plist 的 Data，之前用 `String(describing:)` 只看到 hex，導致 refs 永遠是 0（自檢等於沒作用）。現在逐層解開再比對。

新增回歸測試 `tools/poster_ref_test.sh`：刪掉目前指到的海報 → 等 App 自己修 → 檢查 Desktop／Idle 都指向存在的檔案。實測 **PASS（10 秒內修好）**。

## v0.9.20

### 修：Mission Control／切換空間時看到的是舊桌布縮圖

`Index.plist` 裡系統桌布指到的 `poster-...png` 被快取清理刪掉了（只剩 4 張新的、被指的那張不見了），變成**懸空參照**：實際桌面因為我們的視窗蓋在上面看不出來，但 Mission Control 的「桌面」縮圖是用系統桌布畫的，就會顯示舊圖／別的圖。

- `prunePosters` 現在會掃 `Index.plist`，任何 space／display／Idle 指到的海報一律不刪
- 啟動／套用／同步時檢查：指到不存在的海報 → 自動改指到現有的那張，並記 `STORE fixed dangling poster`
- 實測修好後 4 個位置（display／space 的 Desktop 與 Idle）都指向存在的 `poster-979797697d6f79e2-1797752808.png`，`exists=True`

## v0.9.19

### 修：鎖定畫面又變回舊圖

原因：`scheduleLockSync()` 這條路**從來沒有被呼叫**（v0.9.6 拿掉鎖定動態時一起斷了），所以系統設定裡的 `Idle`（鎖定畫面）一直停在舊的 `iwallpaper` 極光圖 —— `LastSet` 還是 5 月。

修法：
- 套用壁紙後、啟動後、鎖定前都會同步一次
- 同步改成遞迴處理**所有**含 `Desktop`/`Idle` 的節點（`SystemDefault`、`Spaces`、`Displays`），不只 `Displays` —— 之前只改 `Displays` 所以沒生效
- 寫入後重啟 `WallpaperAgent`，2.5 秒後讀回檔案確認 `same=true`

實測：`STORE idle←desktop nodes=660`，`Index.plist` 裡 Desktop 與 Idle 都指向同一張 `posters/poster-...png`。

## v0.9.18

### 改成純背景 App：沒有 Dock 圖示、只靠選單列／熱鍵，結束只能用活動監視器

- 全程 `NSApp.setActivationPolicy(.accessory)`：不出現在 Dock，也不在 Cmd-Tab
- 關掉壁紙庫視窗照樣在背景播（`LIBRARY-CLOSE 背景繼續播放 playing=1`）
- 新增全域熱鍵 **⌥⌘W** 開壁紙庫（`HOTKEY ⌥⌘W register=true`），選單列圖示壞掉也進得去
- 移除「結束」選單項目（主選單與狀態列都拿掉），不會不小心按到 ⌘Q
- 設定 → 關於 標明快速鍵與「要結束請用活動監視器」

實測：`background only = true`（沒有 Dock 圖示）、關窗後程序仍在且畫面持續變化、按 ⌥⌘W 壁紙庫視窗跳出。

## v0.9.17

### 修：關掉壁紙庫之後要繼續在背景跑

- 明確實作 `applicationShouldTerminateAfterLastWindowClosed = false`：關掉最後一個視窗**不會結束 App**，壁紙繼續播（記錄 `BACKGROUND keep-running`、`LIBRARY-CLOSE 背景繼續播放 screens=1 playing=1`）
- 「關掉 App 後保留桌面」預設打開：按 ⌘Q 真結束時，桌面留下最後一格畫面，不會跳回系統桌布（記錄 `POSTER-ON-QUIT`）

實測：
- 關視窗 → 程序還在、桌面畫面兩秒內持續變化（不是定格）
- ⌘Q → `POSTER-ON-QUIT reuse`，桌面仍是壁紙那一格，不是 DefaultDesktop.heic

## v0.9.16

### 標籤改成「點一下選」＋自訂

- 編輯標籤視窗列出**整個壁紙庫用過的標籤**（依使用次數排序），點一下選取／再點取消，選中的會變藍色打勾
- 「＋ 新標籤」→ 直接輸入，按 Enter 或「加入」就變成新標籤並自動選取
- 名稱與標籤都還是選填；儲存後卡片立刻顯示前兩個標籤

實測：既有 `#夜景 #4K #冬天` 可點選；新增 `#復古` 後按儲存，`meta.json` 寫入 `{"title":"夏天","tags":["復古"]}`。

## v0.9.15

### 新增：加入壁紙後可以改名、設標籤（選填）

- 卡片右鍵 →「重新命名…」「編輯標籤…」
- 名字只影響顯示，不會動到檔案；留空就沿用原本的檔名
- 標籤用逗號分隔（也吃全形逗號、空白、#），卡片左下顯示前兩個，滑到卡片上看得到
- 搜尋列也會搜標籤與自訂名稱
- 全部選填，不改也不影響使用；資料存在 `~/Library/Application Support/動態壁紙/meta.json`

## v0.9.14

### 修：往上頂還是沒有選單列

原因不是「被藏起來」，而是 App **從來沒有建主選單**。App 在前景時 macOS 會顯示「這個 App 的選單列」，但我們的 `NSApp.mainMenu` 是空的 —— 所以滑到最上面只看到一條空白的選單列（看起來就像沒出來）。

- 補上完整主選單：`動態壁紙 / 檔案 / 檢視 / 再生 / 視窗 / 說明`
  - 動態壁紙：關於、設定…（⌘,）、顯示壁紙庫、結束（⌘Q）
  - 檔案：加入影片／HTML／圖片、關閉視窗
  - 檢視：首頁／靜態／動態／我的（⌘1–4）、猜你喜歡
  - 再生：暫停、靜音、播放速度（0.25x–2x）、重新載入
  - 說明：重播導覽、使用說明
- Dock 圖示改成常駐（關掉壁紙庫也還在），右鍵有「顯示壁紙庫／設定／暫停」

實測：AX 列出前景選單列 = `Apple, 動態壁紙, 檔案, 檢視, 再生, 視窗, 說明`。

## v0.9.13

### 修：v0.9.12 之後經常死機（97% CPU）

v0.9.12 加「選單列圖示 0 高度就重建」時，`buildStatusItem()` 自己也排了一次檢查，而重建又呼叫 `buildStatusItem()` —— 變成 **build → ensure → recreate → build** 的無限迴圈，每秒重建幾十次、CPU 吃到 97%，整個 App 看起來像死機。

修法：
- 排程只留在啟動時，`buildStatusItem()` 不再自己排檢查
- `ensureStatusItemVisible()` 加防重入旗標，最多 3 次、間隔 1.5 秒，之後放棄（改靠 Dock 圖示）
- 實測：啟動後 STATUSITEM 只 1 行、CPU 從 97% 回到 8%（播放影片時的正常值）

## v0.9.12

朋友實測回報的一批 BUG：

- **播放速度沒反應**：`AVPlayer.play()` 每次都會把 rate 拉回 1.0（切程式、健康檢查、重掛 item 都會），所以設定完幾秒就被覆蓋。現在 `play()` 後一律補回設定值、`defaultRate` 也設好，`healthTick` 每 3 秒自我校正（`RATE-FIX`）。實測 0.5x：8.9 秒只前進 4.2 秒。
- **登入時自動啟動等於沒有**：改用 macOS 13+ 的 `SMAppService.mainApp.register()`（會出現在「系統設定 → 一般 → 登入項目」，系統會要求批准一次），不再只寫 LaunchAgent。設定頁會顯示 `enabled` / `requiresApproval`，需要批准時直接給「打開設定」按鈕。
- **選單列圖示頂不出來**：選單列自動隱藏時，剛建立的 `NSStatusItem` 會是 0 高度、卡在錯誤座標。現在建完後每 0.8 秒檢查一次，不對就整個重建（最多 6 次）；另外開壁紙庫時會有 Dock 圖示，右鍵有「顯示壁紙庫 / 設定 / 暫停」。
- **換語言有些字不變**：搜尋列、熱門關鍵字、分類晶片、計數行、空狀態、收藏／刪除／設為桌布、卡片副標題（影片／靜態／內建）、提示訊息全部補上 `T()`；英文缺的鍵也補齊，不會再退回中文。
- **版本號和 GitHub 不同步**：新增 `VERSION` 檔當唯一來源，`build.sh` 寫進 Info.plist；About 直接讀 `CFBundleShortVersionString`。之前 hardcode 1.0。

### 新增：更新檢查

- About 分頁有「檢查更新」：讀 GitHub Releases API，比對版本，有新版給「前往下載」
- 開機 8 秒後靜默檢查一次，只寫記錄不彈窗
- **只有檢查更新／下載需要網路；播壁紙完全離線**

### 其他

- App 改用 ad-hoc 簽章，降低「已損毀」機率（未公證，第一次仍可能要右鍵 → 打開）

## v0.9.10

### 修：換語言後「設定」裡面沒換、語言欄位不跟著變

原因有兩個：

- 設定視窗是**獨立的 NSWindow**，換語言只重開了主視窗 → 設定視窗還停在舊語言
- 語言列讀的是 `Engine.shared.config` 的記憶體副本，而切換時只寫了檔案沒更新記憶體

修法：

- 新增 `rebuildUI()`：就地重建**主視窗 + 設定視窗的 contentView**、重設視窗標題、重建選單列（不再重開 App，畫面不會跳）
- 切換時同步更新 `cfg.lang / cfg.langChosen`，語言列（`L10n.current.label`）立刻變
- 歡迎頁選完語言後不會再跳出來（之前因為 `cfg` 沒更新，重繪後又看到歡迎頁）
- 說明文字改成「切換後立即套用，不需要重開 App。」
- 視窗標題也會跟著語言變（Library / 設定 / Settings…）

## v0.9.9

### 語言：28 種，下拉選單，設定會同步

- 設定 → 一般 → **語言**：改成下拉清單（可捲動），列出 28 種語言的原生名稱，打勾的是目前語言
- 語言值直接讀 `L10n.current`（不是設定頁的暫存副本），所以主視窗、設定頁、歡迎頁永遠同步
- 第一次啟動的歡迎頁同樣是**可捲動**的 28 種語言清單，並自動偵測系統語言打勾
- 新增 `resources/lang/*.json`：英文、簡中為完整 130 條；日／韓／西／法／德／義／葡／俄／烏／波／荷／土／越／泰／印尼／馬來／阿／印地／希伯來／瑞典／丹麥／挪威／芬蘭／捷克／希臘 為核心 32 條（其餘回退英文）

### GitHub 讓搜尋找得到

- repo 改名 `dynamwall` → **`macos-live-wallpaper`**（舊網址會 404，已全部改連結）
- repo 描述加上「免費開源的 macOS 動態壁紙 / live wallpaper」，topics：macos、wallpaper、live-wallpaper、dynamic-wallpaper、desktop-wallpaper、video-wallpaper、swift、swiftui、appkit
- README 標題改成「DynWall — macOS 動態壁紙 · Live Wallpaper」
- 新官網：https://shimianyizhimiao.github.io/macos-live-wallpaper/

## v0.9.8

### 介面語言（繁中／簡中／英文）

- **第一次啟動會先問語言**（蓋在主視窗上的歡迎頁，不是浮動視窗 —— 浮動視窗會被系統關掉）
- **設定 → 一般 → 語言** 可隨時切換，切完自動重開 App，壁紙繼續播放
- 主要介面字串全部在地化：主視窗（分頁、搜尋、卡片、右鍵選單、提示）、設定（四個分頁、所有開關標題與說明）、視窗標題、內建壁紙名稱
- 沒翻譯到的字串會回退成繁中，不會出現空白或 key

### GitHub 讓「想用的人」看得到下載

- README 最上面加了下載徽章（直接連到 latest release）與一句「不想看程式碼，只想用？」
- 英文 README 同步

## v0.9.7

### 修：切程式再回到桌面，壁紙定格

兩個原因一起處理：

- **App Nap**：壁紙是長時間播放的影片，被系統降頻後「時間照走但畫面不動」。現在啟動時 `beginActivity(.userInitiated, .latencyCritical)` 並在 `Info.plist` 設 `NSAppSleepDisabled`
- **AVPlayerLayer 不回報**：視窗被全螢幕／別的程式蓋住再露出來，層不會自己重畫。現在切程式、換 Space、遮擋狀態恢復都會 `seek` 補一格
- 額外 watchdog：每 3 秒比對播放時間，連續兩次沒前進就先 seek、再不行就重掛 `AVPlayerItem`（`UNFREEZE` 日誌）
- 全螢幕誤判：Finder／Dock 不算全螢幕，而且視窗必須從 (0,0) 蓋滿整個螢幕才會暫停（之前「放大的視窗」會被當成全螢幕，導致暫停後回不來）

## v0.9.6

### 移除「鎖定畫面動態」——macOS 不允許，留著只會騙人

實測三條路都被系統擋回（詳見 `docs/使用說明.md` 5-1）：

- 改 `Index.plist` 的 Idle：寫得進去，`WallpaperAgent` 幾秒內用記憶體設定蓋回
- 冒充 Apple 動態桌布（`aerials/videos/<assetID>.mov`）：資產認得，影片不被採用
- 桌布指向 `.mov`：只取第一幀

處理：

- 拿掉右上角「鎖定畫面也動態」按鈕與自動同步邏輯（不再每次換壁紙偷偷轉檔）
- 設定頁改成說明系統限制，並保留「打開桌布設定」與「還原系統桌布設定」
- 已把系統桌布設定還原成改動前的備份，並刪掉寫進 aerial 槽的測試影片
- 桌布海報（當下畫面）仍然正常

## v0.9.5

### 鎖定畫面動態：變成「一顆按鈕」，不用碰系統設定

- 視窗右上新增「鎖定畫面也動態」按鈕（每一頁都在）
- 按下去自動：挑系統 aerial 資產 → 轉 HEVC → 寫入 aerial 槽 → 把 Desktop 與 Idle 都指到它
- 不再要求使用者先去「系統設定 → 桌布」下載 Apple 動態桌布，也不需要手動轉檔
- 只有使用者親手按下去才會跳提示；背景自動同步不會跳
- 關掉即回到靜態海報模式；設定裡可「還原系統桌布設定」

## v0.9.4

### 修：鎖定畫面一直停在舊的「極光」

- 原因：macOS 把「桌面」和「鎖定畫面／螢幕保護（Idle）」分開存。App 之前只設了桌面那張，Idle 還是以前 `iwallpaper` 留下的舊圖 → 打密碼時看到極光
- 現在套用壁紙後會把每個螢幕的 Idle 一起設成同一張（寫入 `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`，**先備份**，設定裡有「還原系統桌布設定」）
- 寫入後**不重啟 WallpaperAgent**（重啟會用記憶體裡的舊狀態蓋回去）
- 動態鎖屏：改成讀系統「動態桌布」的 assetID，把影片寫進 `aerials/videos/<assetID>.mov`；有開這個功能時不再用靜態海報蓋掉桌布

## v0.9.3

### 鎖定畫面動態：從「兩個按鈕」變成「一個開關」

- 設定 → 播放 → **鎖定畫面（一鍵）**：打開「鎖定畫面跟桌面一起動態」就結束，之後**每次換壁紙自動同步**
- 沒有系統動態桌布時：自動開啟「桌布」設定頁、並每 4 秒檢查，下載完**自動接續**（不用再按一次）
- 轉檔結果會快取：第一次 15–20 秒，之後同一支影片 **1 秒**（實測 1.0s，`fromCache=true`）
- 轉檔／同步進度直接顯示在設定頁
- 保留「還原 Apple 影片」與自動備份

## v0.9.2

### 壁紙庫改版：探索頁

- 上方置中分頁：**首頁／靜態／動態／我的**，左邊 `＋`（加入檔案／匯入 WE／開啟資料夾），右邊「猜你喜歡」、導覽、設定
- 探索頁：問候語 + 來源標籤、大標題、搜尋列（含連結／隨機／重整）、**熱門關鍵字**、**分類晶片**（全部・動態・靜態・NASA・HTML・最愛，各有顏色與圖示）
- 卡片格：4 欄自適應、**解析度徽章**（3840x2160 這種，從檔案實際讀）、標題、**愛心收藏**（存在 UserDefaults，重開還在）、hover 播放圖示、右鍵選單
- 「我的」頁＝最愛清單，空的時候有自己的文案
- 修：卡片用一般 `Image` 會被圖片本身撐寬，最右一欄被視窗切掉 → 改成 `Rectangle + overlay` 的疊法
- 首頁 hero 從 430 降到 400，箭頭離邊 26px，副標題重複時不再重複顯示
- 測試：`--ui-test` 驗證 36 → 影片 15、內建 5、HTML 6、NASA 9、zzzz 0、最愛 1 張；導覽 5 步全部 `inside=true`

## 未發布（v0.9）

### 壁紙庫首頁

- 上方大張 hero **真的在播**：影片用 `AVPlayer`、HTML／GIF 用 `WKWebView`，不是靜態縮圖
- 每 6 秒自動換下一張，滑鼠移上去暫停；左右箭頭、底部圓點
- 三列橫向卡片：最新壁紙／精選動態壁紙／我的壁紙，卡片是玻璃材質，滑過放大並出現「設為桌布」
- 工具列改成兩列，窄視窗不會再把篩選器擠出畫面

### 第一次開啟

- 五步使用導覽（遮罩挖洞＋高亮框），可從選單列「顯示使用導覽…」重播
- 獨立設定視窗（一般／播放／自動化／關於），⌘,
- 設定頁每一顆開關都有**標題＋一行說明**

### 新功能

- **鎖定畫面動態（實驗）**：把目前影片轉成 HEVC `.mov` 換進 macOS 26 的 aerial 槽（`~/Library/Application Support/com.apple.wallpaper/aerials/videos/`），鎖定畫面播的就是同一支影片；原檔自動備份、可一鍵還原，換完自動重啟 `WallpaperAgent`
  - 實測：4K60 來源 19 秒轉完，輸出 `hevc (hvc1) 3840x2160 60fps`；還原後 md5 與原檔一致

- **內建精選 9 張 NASA 壁紙**（公有領域）：星雲、地球、極光、星系、月球、火星、海洋、城市夜景、喜馬拉雅
  - `tools/fetch_wallpapers.py` 可重新抓，出處寫在 `resources/wallpapers/static/CREDITS.md`
- **視差（景深）**：滑鼠移動時壁紙位移 0–30px，內容先放大 9% 所以不會露黑邊（**預設關閉**）
- **定時輪換**：5 分鐘～3 小時，自動換壁紙庫裡的下一張
- **全螢幕自動暫停**：前景 App 鋪滿螢幕時停住；休眠、鎖定、螢幕睡眠照舊會暫停並自己接回
- **匯入 Wallpaper Engine 網頁壁紙**：讀 `project.json`，整個專案複製進壁紙庫
  - 注入 `wallpaperPropertyListener` 等空殼 API，避免腳本一開頭就爆掉變黑

### 修正

- **打密碼（鎖定）畫面跳回原本的桌布**：登入畫面只會畫「系統桌布」，不會畫我們的視窗。現在進鎖定前會**強制抓當下這一格**寫成桌布再鎖；並新增獨立開關「鎖定畫面顯示當下畫面」，跟「關掉 App 後保留桌面」分開（後者關閉時，結束 App 會還原你原本的桌布）

- **搜尋框與上方分類點了沒反應**：三列卡片與大圖原本直接讀 `model.items`，繞過了 filter/search；改讀 `model.filtered`，搜尋中只顯示一列「篩選結果」，沒有結果給提示
- **「匯入 Wallpaper Engine」找不到**：原本只藏在選單列圖示的選單裡；壁紙庫左上角 `＋` 改成選單（加入檔案／匯入 WE／開啟壁紙庫資料夾）

- 設定頁的白色開關圓點偶爾不見 → 改成自己畫的 `PillSwitchStyle`，不再依賴系統 `NSSwitch`
- 設定內容加實心底，降低透明視窗合成時掉圖
- 回歸測試不再因為使用者關掉「關掉 App 後桌面保留同一張」而誤判失敗（測試期間強制打開，結束還原）

### 文件與官網

- `docs/index.html`：給 GitHub Pages 的官網（功能、畫面、安裝、授權、NASA 致謝）
- `.github/workflows/pages.yml`：push `docs/` 就自動部署
- README 與 `docs/使用說明.md` 補上新功能的操作步驟
- 官網的 GitHub 連結在 `docs/index.html` 最下面 `const REPO = ...`，建好 repo 後改一行即可
