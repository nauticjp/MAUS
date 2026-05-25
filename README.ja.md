# MAUS — Mac App Update Supporter

macOS のメニューバーに常駐し、インストール済みアプリの更新を自動でチェックするユーティリティです。

[English version here](README.md)

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)

---

## スクリーンショット

<p align="center">
  <img src="docs/screenshots/ja/notification.png" width="460" alt="更新検出時のシステム通知">
  &nbsp;&nbsp;
  <img src="docs/screenshots/ja/popover.png" width="460" alt="更新一覧ポップオーバー">
</p>

<p align="center">
  <img src="docs/screenshots/ja/all-apps.png" width="700" alt="インストール済みアプリ一覧（110件）">
</p>

<p align="center">
  <img src="docs/screenshots/ja/settings-general.png" width="340" alt="設定 — 一般">
  &nbsp;&nbsp;
  <img src="docs/screenshots/ja/settings-advanced.png" width="340" alt="設定 — 詳細">
</p>

---

## 機能

### 更新の検出経路

| 経路 | 対象 |
|------|------|
| **Mac App Store** | MAS レシートを持つアプリ |
| **Sparkle** | `Info.plist` に `SUFeedURL` / `SUUpdateURL` を持つアプリ |
| **Homebrew Cask** | Cask に登録されているアプリ（GitHub Releases と照合して誤検知を抑制） |
| **GitHub Releases** | Cask 未登録の Electron アプリ（GitHub Desktop など） |
| **Web チェック** | Cask・Sparkle 非対応のアプリ（DaVinci Resolve、dspMixFx UR-C） |
| **iTunes Lookup** | MAS レシートなしで App Store にも存在するアプリ（GoPro Webcam） |

### カバレッジ表示

全アプリ一覧では、各アプリの追跡状況をバッジで表示します。

| バッジ | 意味 |
|--------|------|
| ✅（チェックマーク） | 追跡済み・最新 |
| 🟠 更新あり | 新しいバージョンが検出された |
| 🔵 App Store | Mac App Store 経由で管理 |
| 🟣 アップデーター名 | 専用アップデーター（MAU / Adobe CC / JetBrains Toolbox など）で管理 |
| ⬜ 未対応 | 追跡方法が見つからないアプリ |

### フィルタリング

不要なアプリは自動で一覧から除外します。

- **コンパニオンアプリ除外**：メインアプリとセットの付属ユーティリティを非表示（ScanSnap Online Update、Adobe Distiller、Blackmagic Design ユーティリティなど）
- **Web アプリ除外**：Chrome / Edge PWA、Google Drive ショートカット（Docs / Sheets / Slides など）を除外
- **自動更新アプリ除外**：Dropbox など独自のバックグラウンドアップデーターが常時管理しているアプリはバージョン比較をスキップ

### その他

- 更新検出時にメニューバーアイコン・バッジ・通知で知らせる
- 更新を **1 日 / 1 週間** スヌーズ可能
- 更新チェック間隔・通知・カスタムアップデータープレフィックスを設定パネルで変更可能
- 日本語・英語・ドイツ語・スペイン語・フランス語・中国語（簡体字）対応

---

## 動作環境

- macOS 14 Sonoma 以上
- Apple Silicon / Intel 両対応

---

## インストール

1. [Releases](https://github.com/nauticjp/MAUS/releases/latest) から最新の `MAUS-1.0.dmg` をダウンロード
2. DMG を開いて `MAUS.app` を `/Applications` フォルダにドラッグ
3. `MAUS.app` を起動 → メニューバーにアイコンが表示されます

> **Gatekeeper の警告が出た場合：**
> `MAUS.app` を**右クリック → 「開く」** を選択し、ダイアログで**「開く」**をクリックしてください。
> 2回目以降は通常通り起動できます。

---

## 使い方

### メニューバーポップオーバー

| 操作 | 内容 |
|------|------|
| アイコンをクリック | 更新一覧ポップオーバーを表示 |
| ↻ ボタン | 今すぐ更新を確認 |
| ⚙ ボタン | 設定パネルを開く |
| **開く** ボタン | 対象アプリを開く（Homebrew 管理アプリはアップデーターを起動） |
| 🕐 ボタン | その更新を 1 日 / 1 週間スヌーズ |
| ↗ ボタン | リリースノートをブラウザで開く |

### 全アプリ一覧

ポップオーバー下部のリンクから開くグリッドウィンドウです。

| フィルタータブ | 表示内容 |
|----------------|----------|
| すべて | スキャンした全アプリ |
| 更新あり | 更新が検出されたアプリのみ |
| 未対応 | 追跡方法が見つからないアプリのみ |

---

## 対応している「独自アップデーター」アプリ

以下のアプリは Cask / GitHub Releases で更新を検出・通知します。「開く」ボタンを押すとアプリ本体ではなく専用アップデーターが起動します。

| アップデーター | 対象アプリ |
|---------------|-----------|
| Microsoft AutoUpdate | Office, Teams, OneDrive など |
| Adobe Creative Cloud | Photoshop, Illustrator, Premiere など |
| JetBrains Toolbox | IntelliJ, PyCharm, WebStorm など |
| Docker | Docker Desktop |
| ScanSnap Home | ScanSnap ドライバー・ユーティリティ |

設定パネルからカスタムプレフィックスを追加して、他のアプリも同様に扱えます。

> **バージョン比較を完全スキップするアプリ：** Dropbox など独自のバックグラウンドアップデーターが透過的に最新を維持するアプリは、Cask に beta バージョンが掲載されても誤通知しないよう比較自体を行いません。

---

## ライセンス

[MIT License + Commons Clause](LICENSE)

ソースコードの閲覧・個人利用・改変は自由です。ただし、このソフトウェアの機能を実質的に利用した製品・サービスを**有償で販売・配布することは禁止**しています。
