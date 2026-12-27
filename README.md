# Edamori（枝森）

Mac 心智圖桌面應用（SwiftUI + AppKit）。

## 下載

到 [Releases](https://github.com/huan5678/edamori/releases/latest) 下載 DMG，打開後把 App 拖進「應用程式」；也可以改用 PKG 安裝程式。需要 macOS 14 以上與 Apple 晶片（M1 或更新）。0.1.0 版仍使用舊名 MindBridge。

Intel Mac 請用 [1.1.0](https://github.com/huan5678/edamori/releases/tag/v1.1.0)，那是最後一個支援 Intel 的版本，之後不再更新。

## 結構

內部的 target、模組與資料夾沿用舊工作名稱 MindBridge。

- `MindBridgeCore/` — SwiftPM 核心：資料模型、檔案 Parser/Writer、9 種結構 Layout、匯出/匯入、主題、篩選、搜尋、搬移與方向鍵導覽
- `MindBridgeApp/` — macOS SwiftUI App（XcodeGen 專案）
- `PLAN.md` — 專案計畫
- `FEATURE-COMPARISON.md` — 功能清單與已知缺口
- `wireframe*.html` — 畫面 wireframe（瀏覽器直接開）

## 建置

```bash
cd MindBridgeApp
xcodegen generate
open MindBridge.xcodeproj   # 選 Team 後 Run
```

核心測試：

```bash
cd MindBridgeCore
swift test
```

新增或刪除 app 的原始碼檔案後要重跑 `xcodegen generate`。

## 發版

先更新 `MindBridgeApp/project.yml` 的 `MARKETING_VERSION` 與 `CURRENT_PROJECT_VERSION` 並 commit，再執行：

```bash
scripts/release.sh
```

腳本會跑測試、建置、簽章、公證，並在 `dist/<版本>/` 產生 DMG 與 PKG，最後印出建立 GitHub release 的指令。憑證等事前準備寫在腳本開頭。

## 目前狀態

畫布、大綱、甘特圖三種檢視；九種結構與方向變體；配色與風格；關聯線、外框、概要、標註；標籤、標記、貼圖、圖片、附件；任務；簡報、專注、腦力激盪；裝置端 AI；自己的範本；14 種匯出、7 種匯入格式。

逐項功能狀態與已知缺口見 `FEATURE-COMPARISON.md`。

Bundle ID 為 `com.nekonod.edamori`，已開啟 App Sandbox（權限見 `MindBridgeApp/MindBridge/Edamori.entitlements`）。
