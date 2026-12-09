---
name: godot-verify
description: Verify a change in the Mest Innebandy Godot project - headless smoke test for script/parse errors, optional windowed run with -debug, and screenshot capture. Use after editing any .gd, .tscn or project.godot file, or when asked to run/test/check the game.
---

# Verifiera Mest Innebandy

Godot: `/c/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe` (använd alltid `_console`-varianten för att få utdata).
Kör från repo-roten med `--path godot`.

## 1. Importera (om nya filer/resurser lagts till)

```bash
/c/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe --headless --path godot --import 2>&1 | grep -iE "error|warning" || echo "import OK"
```

## 2. Röktest (alltid)

```bash
/c/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe --headless --path godot --quit-after 300 2>&1 \
  | grep -iE "SCRIPT ERROR|Parse Error|ERROR:|WARNING:" || echo "smoke OK"
```

- Startar boot_screen → main_menu utan fönster. Tom grep = OK.
- Täcker autoloads och menyer men **inte** matchkoden. För ändringar i `scripts/match/`: gå vidare till steg 3 och 4.
- Rapportera exakta felrader (fil:rad) till användaren och laga dem innan du säger att något är klart.

## 3. End-to-end-test (vid ändringar i match, fysik, lag, menyer eller resursladdning)

```bash
/c/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe --headless --path godot res://tests/verify_game.tscn 2>&1 \
  | grep -E "ASSERT|VERIFICATION|SKIP|SCRIPT ERROR|Parse"
```

Ska sluta med `VERIFICATION COMPLETE: all checks passed` (exit 0). Kör Mest-läget alltid, och Mer-läget om resurser finns.
För skärmdumpar: kör utan `--headless` och lägg till `-- --out=<scratchpad>/verify`. Titta sedan på PNG-filerna med Read.

## 4. Spelkänsla i praktiken

För AI- eller spelkänsleändringar som testet inte täcker: starta med fönster och debug:

```bash
/c/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe --path godot -- -debug
```

Kör i bakgrunden (`run_in_background`), och be användaren starta **AI VS AI (DEBUG-VY)** och trycka `F12` vid intressanta lägen.
Läs sedan den nyaste `bug_reports/bug-*/summary.txt` och `screenshot.png`.
Testa båda lägena om ändringen rör dem: **Classic** och **Enhanced** (Inställningar eller pausmenyn).

## 5. Fristående läge

Ändringar i grafik/resursladdning ska fungera i Mest-läget utan originalfiler.
Verifiera genom att leta efter `AssetLoader: Missing` och `null`-relaterade fel i röktestets utdata; varningar om saknade Mer-resurser är OK i Mest-läget, krascher är det inte.

## Rapportera

Säg vilka steg som kördes, och klistra in felutdata ordagrant om något misslyckades. Säg uttryckligen om steg 4 inte kördes (t.ex. ingen användare tillgänglig för att spela).
