# AGENTS.md — Mest Innebandy

Instruktioner för AI-agenter (Claude Code, Codex m.fl.) som arbetar i detta repo.

## Vad projektet är

En Godot 4.7-nyversion av **MER Innebandy** (Unique Development Studios, 1997).
Målet är att göra spelet spelbart på moderna datorer, med **Steam Deck (native Linux, 1280×800, handkontroll)** som huvudmål.

Spelet har två oberoende inställningsaxlar i `GameState` (`godot/scripts/autoload/game_state.gd`):

| Axel | Värden | Betydelse |
|---|---|---|
| `gameplay_mode` | `CLASSIC` / `ENHANCED` (standard) | Classic = konstanter och AI efterliknade från `Floorball.exe`. Enhanced = modern spelkänsla. Kolla med `GameState.is_classic_mode()`. |
| `graphics_mode` | `MEST_INNEBANDY` (standard) / `MER_INNEBANDY` | Mest = fristående, procedurell/egen grafik, kräver inga originalfiler. Mer = använder extraherade originalresurser. Kolla med `is_mest_graphics()` / `is_mer_graphics()`. |

**Grundregler för lägena:**
- **Sanningen är `Floorball.exe`, inte anteckningarna i `decomp/`.** Classic-beteende ska verifieras mot riktig disassembly (`decomp/tools/dis.py`, kräver `pip install capstone`) med adress i en kodkommentar. Anteckningar i `decomp/` är bara pålitliga där de uttryckligen är märkta **VERIFIERAD**. Allt annat (särskilt äldre text i `pseudo_c_core.md`) är hypoteser.
- Om originalets beteende inte är lokaliserat än (t.ex. målvakten), ska koden märkas `# CLASSIC-APPROX: ej verifierad mot exe` i stället för att låtsas vara trogen.
- Moderniseringar läggs bakom Enhanced.
- Allt måste fungera i Mest-läget **utan** `DATA/` och utan `user://assets/`. Saknade resurser ska falla tillbaka (procedurellt eller `ThemeDB.fallback_font`), aldrig returnera `null` som kraschar UI.

## Upphovsrätt — viktigast av allt

Följande är originalmaterial eller lokal reverse engineering och får **aldrig** committas, kopieras in i `godot/resources/` eller bäddas in i kod:
`DATA/`, `Floorball.exe`, `Floorball.BAK`, `DSETUP*.DLL`, `decomp/`, `godot/assets/` (extraherat), `bug_reports/`.

- `godot/resources/` är för **eget** material som följer med i Mest-läget. Lägg aldrig extraherade originalbilder/ljud där.
- Det går bra att citera konstanter och adresser från `decomp/` i kodkommentarer (t.ex. `# 0x4127B1: restitution -0.7`), men kopiera inte in stora block av dekompilerad kod.

## Struktur

```
godot/
  project.godot          GL Compatibility, 1280x800, canvas_items/expand, InputMap
  scenes/                boot_screen → main_menu → match / playoff_screen
  scripts/autoload/      AssetLoader, GameState, AudioManager, ModelLibrary, InputConfig, BugReporter (+ asset_extractor)
  scripts/core/          procedural_graphics.gd — all grafik för Mest-läget
  scripts/match/         match_controller (huvudloop), field_player, goalkeeper, ball_physics, match_hud, ai_debug_overlay
  scripts/ui/            menyer och kontrollinställningar
  tests/verify_game.tscn skärmdumpsbaserad verifiering (kräver originalresurser)
  resources/             eget, committat material för Mest-läget
tools/extract_assets.py  valfri Python-extraktor (spelet extraherar själv vid första start)
decomp/                  LOKAL RE-referens (ignorerad av git) — README_DECOMP.md; bara VERIFIERAD-märkt är sant
```

## Köra och verifiera

Godot finns på `C:\Tools\Godot\`. Använd **konsolversionen** för automatisering så att utdata hamnar i terminalen.

```bash
GODOT=/c/Tools/Godot/Godot_v4.7.2-stable_win64_console.exe

# Importera om resurser (efter nya filer i godot/resources/)
$GODOT --headless --path godot --import

# Röktest: starta spelet headless ~300 frames och leta fel. Tom utdata = OK.
$GODOT --headless --path godot --quit-after 300 2>&1 | grep -iE "error|parse|warning"

# Starta spelet med fönster (valfria användarargument efter --)
$GODOT --path godot -- -debug
```

- Kör röktestet efter varje GDScript-ändring. Parse-fel i ett autoload-skript bryter hela spelet.
- `-debug` låser upp **AI VS AI (DEBUG-VY)** och AI-overlay. Det är bästa sättet att se AI- och fysikändringar i praktiken.
- **End-to-end-test:** `tests/verify_game.tscn` kontrollerar lag, dräkter, menyer, match och ett riktigt fysikskott som ska ge mål. Det körs alltid i Mest-läget, och även i Mer-läget om extraherade resurser finns. Exit-kod 1 vid fel.
  ```bash
  $GODOT --headless --path godot res://tests/verify_game.tscn            # bara kontroller
  $GODOT --path godot res://tests/verify_game.tscn -- --out=<mapp>        # + skärmdumpar (standard user://verify/<läge>/)
  ```
- Det finns inget enhetstestramverk. Verifiera beteende genom att köra spelet, inte bara genom att läsa koden.

## Buggrapporter

`F12` i spelet skapar `bug_reports/bug-<tidsstämpel>/` med `summary.txt` (läsbar), `report.json` (30 s snapshots + händelser) och `screenshot.png`.
När användaren hänvisar till en bugg: läs `summary.txt` först (matchstatus, AI-tillstånd per spelare, händelselogg), titta på skärmdumpen och gå sedan till `report.json` för tidsförloppet. Rapporterna är lokala och committas inte.

## Kodstil

- GDScript med **statiska typer** överallt (`var x: int`, `-> void`). Följ befintliga mönster (`const X := preload(...)`, `static func` i `procedural_graphics.gd`).
- Tabbar för indrag (Godots standard). Filerna har LF; git varnar om CRLF, men det är ofarligt.
- Kod, identifierare och kommentarer på engelska. Text som spelaren ser och README är på **svenska** (å/ä/ö ska fungera med pixeltypsnitten — testa).
- Redigera inte `.uid`-filer för hand. Skapa dem genom att köra `--import` när du lägger till skript eller resurser.
- Gör ändringar i `project.godot` försiktigt (InputMap-blocken är långa). Nya ingångar bör också läggas till i `InputConfig` så att de kan byggas om i spelet.

## Steam Deck-checklista för ändringar

- Alla menyer och dialoger måste gå att använda med **enbart handkontroll** (fokus, A = välj, B = tillbaka).
- Layouten måste fungera i 1280×800 och vid andra bildformat (`stretch/aspect=expand`).
- Använd endast funktioner som stöds av renderaren `gl_compatibility` (inga Forward+-specifika effekter).
- Använd inga Windows-specifika sökvägar i spelkoden. Använd `user://` / `res://` och `OS.get_executable_path()`.
- Lagom GPU- och CPU-budget. Deck ska klara stabila 60 fps, eller 40 fps på batteri.

## Git

- Arbeta på `main` om inget annat sägs. Commit-meddelanden på engelska, i imperativ, och beskrivande (se `git log`).
- Kontrollera alltid `git status` innan commit så att inga ignorerade eller upphovsrättsskyddade filer har tvingats in.
