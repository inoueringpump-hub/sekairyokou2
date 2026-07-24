# World Trip Simulator

旅行シミュレーター本体です。

## 起動方法

### Windows

`start.bat` をダブルクリックしてください。

ブラウザが自動的に開きます。

通常:

```text
http://127.0.0.1:8777
```

## APIモードのパスワード

```text
100000
```

## 機能

- LOCAL
- LIVE API
- HYBRID
- Google Maps
- Street View
- 3D都市
- Routes
- Open-Meteo
- OpenStreetMap
- OpenAI
- Amadeus
- 車両シミュレーション
- 撮影モード
- 飛行機モード
- 睡眠 / 食事 / 疲労 / 時差ボケ
- ランダムイベント
- 旅の記憶 / 実績
- 状態保存
- 旅行ドキュメンタリー生成

## GitHubへアップする方法

このフォルダの中身を、そのままGitHubリポジトリへアップロードしてください。

必要な構成はこれだけです:

```text
world-trip-simulator/
├─ app.py
├─ start.bat
├─ README.md
└─ static/
   ├─ index.html
   └─ offline.html
```

※GitHub PagesだけではPythonは実行できません。
完全版はダウンロード後に `start.bat` で起動してください。
