# SDD Project Creator — `setup-sdd-agents.bat`

複数の AI コーディングアシスタントが個別に持つスキル・エージェントディレクトリを、プロジェクトルートの `.agents/` に一元化し、各ツールのパスからジャンクションリンクを張るスクリプトです。

## 背景

Claude、Cursor、Gemini、Codex、GitHub Copilot などの AI アシスタントはそれぞれ独自のディレクトリ（`.claude/skills`、`.cursor/skills` など）にスキル定義を置きます。このスクリプトを一度実行すると、すべてのファイルが `.agents/` に集約され、各ツールはジャンクション経由で同じ場所を参照するようになります。

## 要件

- Windows（ジャンクション作成に `mklink /J` を使用）
- PowerShell 5.1 以上

管理者権限は不要です。

## 使い方

```batch
setup-sdd-agents.bat [TARGET_ROOT_PATH]
```

| 引数 | 説明 |
|---|---|
| `TARGET_ROOT_PATH` | 対象プロジェクトのルートディレクトリ。省略時はカレントディレクトリ。 |

**例:**

```batch
:: カレントディレクトリに対して実行
setup-sdd-agents.bat

:: 特定のプロジェクトに対して実行
setup-sdd-agents.bat C:\Projects\MyApp
```

## 実行後の構造

```
<PROJECT_ROOT>/
├── .agents/
│   ├── skills/          ← 統合されたスキル置き場（実体）
│   └── agents/          ← 統合されたエージェント置き場（実体）
├── .claude/
│   └── skills/          → .agents/skills/ へのジャンクション
├── .cursor/
│   └── skills/          → .agents/skills/ へのジャンクション
├── .gemini/
│   ├── skills/          → .agents/skills/ へのジャンクション
│   └── agents/          → .agents/agents/ へのジャンクション
├── .codex/
│   └── agents/          → .agents/agents/ へのジャンクション
├── .github/
│   └── skills/          → .agents/skills/ へのジャンクション
├── .migration-backups/  ← 移行前のバックアップ（.gitignore に追加される）
└── .gitignore           ← ジャンクションパスが自動追記される
```

## 処理の流れ

1. **Resolve** — `TARGET_ROOT_PATH` を正規化し、`.agents/skills` と `.agents/agents` を作成
2. **Merge** — 各ツールのディレクトリを `.agents/` にマージ
   - 移行前に `.migration-backups/agents-consolidation-<timestamp>/` へバックアップ
   - ファイルが競合する場合は更新日時・サイズで比較し、新しい・大きいほうを優先
3. **Link** — 各ツールのパスにジャンクションを作成（既存のジャンクションは再作成）
4. **Cleanup** — 空になった設定フォルダを削除し、`.gitignore` に除外エントリを追記

## データ保全

- 実行前に既存ファイルをすべてバックアップするため、データが失われることはありません
- 複数回実行しても安全（冪等）。バックアップはタイムスタンプ付きで蓄積されます
- `.gitignore` への追記は重複チェックあり

## マイグレーション対象

| マージ元 | マージ先 |
|---|---|
| `.claude\skills` | `.agents\skills` |
| `.cursor\skills` | `.agents\skills` |
| `.gemini\skills` | `.agents\skills` |
| `.gemini\agents` | `.agents\agents` |
| `.codex\agents` | `.agents\agents` |
| `.github\skills` | `.agents\skills` |

## 実行例（コンソール出力）

```
[SDD agents] Target root: C:\Projects\MyApp
[SDD agents] Backup: C:\Projects\MyApp\.migration-backups\agents-consolidation-20260530-120000
[SDD agents] Source directories backed up: 3
[SDD agents] Files moved as new: 12
[SDD agents] Files overwritten: 2
[SDD agents] Existing files kept: 1
[SDD agents] Junction: .claude\skills -> C:\Projects\MyApp\.agents\skills
[SDD agents] Junction: .cursor\skills -> C:\Projects\MyApp\.agents\skills
...
```
