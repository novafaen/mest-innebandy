# Mest Innebandy — Godot 4.7 Remake

En modern **Godot 4.7**-nyversion av klassiska **MER Innebandy** (*Unique Development Studios*, 1997), med arbetsnamnet **Mest Innebandy**. Spelet använder alla 12 lag, 72 spelare, 3D-modeller, texturer, klubbmärken, pixeltypsnitt, arenaljud och Mats Strandbergs kommentarer från originalets `DATA/`-mapp.

Originalfilerna i `DATA/` ingår **inte** i detta Git-repository (de ligger i `.gitignore`). Vid **första start** letar spelet automatiskt upp din `DATA/`-mapp och packar upp allt till `user://assets/` utan att Python behövs (saknas `DATA/` visas en dialog där du kan välja mappen själv).

---

## Spela direkt på Windows

1. Lägg din originalmapp `DATA/` (med undermapparna `DATA` och `DATA_MER`) i projektets rot eller bredvid `.exe`-filen.
2. Dubbelklicka på **[Spela_Mest_Innebandy.bat](Spela_Mest_Innebandy.bat)**, eller kör från kommandoraden:

```powershell
& "C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe" --path c:\git\mest_innebandy\godot
```

*(Alternativt kan du fortfarande för-extrahera till `godot/assets/` med `python tools/extract_assets.py` om du vill.)*

---

## Kontroller

### Handkontroll / Steam Deck
- **Vänster styrspak / Styrkors:** Spring (snabbtryck 2× åt ett håll för spurt!)
- **A:** Passa till medspelare *(med boll)* / Byt spelare närmast bollen *(utan boll)*
- **X eller B:** Håll in för att ladda skott och släpp för att skjuta *(med boll)* / Brytning & tackling *(utan boll)*
- **Y eller Back/View:** Byt kamera mellan **Sidovy (TV)** och **Längdvy**
- **Start / Menu:** Paus

### Tangentbord
Tangentbordskontrollerna använder Godots `InputMap` och kan ändras fritt inne i spelet under **Inställningar -> Kontroller (Tangentbord)** eller via pausmenyn (**Kontroller**). Ändringarna sparas automatiskt och kan återställas till standardvärdena när som helst.

Standardtangenter:
- **Spelare 1:** Piltangenter + `Enter` *(Passa/Byt)* + `Space` *(Skjut/Tackla)*
- **Spelare 2 (Soff-match):** `W A S D` + `Q` *(Passa/Byt)* + `E` *(Skjut/Tackla)*
- **Byt kamera:** `C` eller `Tab`
- **Paus:** `Esc`
- **Buggrapport:** `F12` *(sparar skärmdump samt de senaste 30 sekundernas spelar-, AI- och matchlogg i `bug_reports/`)*

---

## Barnvänliga funktioner & hemligheter
- **7-åringsläge (*Nybörjare*):** Valt som standard under *Inställningar*. Lagom tempo för att hinna reagera, snällare motståndarmålvakt och extra hjälpsamma passningar. Går att växla till *Normal (medel)* eller *Elitserien* när som helst (även i pausmenyn!).
- **Spelkänsla (*Enhanced* / *Classic (Original 1997)*):** Växla mellan **Enhanced** *(förbättrad fysik, passningar, zon-AI och målvaktskontroll — valt som standard)* och **Classic** *(fysikkonstanter, studs, AI-pass/skott och automatisk målvakt efterliknade från originalets `Floorball.exe` 1997)* under *Inställningar* eller i pausmenyn.
- **AI vs AI & Debug-vy (`-debug`):** Starta spelet med `-debug` (t.ex. `Spela_Mest_Innebandy.bat -debug` eller `Godot... --path godot -- -debug`) för att låsa upp **AI VS AI (DEBUG-VY)** på huvudmenyn samt visa 3D-projicerade målpunkter, tillståndsetiketter och realtidsstatistik även i vanliga matcher (kan växlas i pausmenyn).
- **Smurf-Mats:** Under *Inställningar -> Kommentator* kan du slå på originalets klassiska *Smurf-Mats*-läge där Mats Strandberg kommenterar med ljus heliumröst!
- **SM-Slutspel:** 8-lagsturnering från kvartsfinal till SM-final (med Sudden Death vid oavgjort).

---

## Spela native på Steam Deck (utan Proton-strul)

Projektet körs med **OpenGL (`gl_compatibility`)** i **1280×800** (Steam Decks skärmupplösning). För att få en färdig Linux-fil till Steam Deck:

1. Öppna `godot/project.godot` i **Godot 4.7.2** (`C:\Tools\Godot\Godot_v4.7.2-stable_win64.exe`).
2. Välj **Editor -> Manage Export Templates...** och klicka **Download and Install** (behövs bara en gång).
3. Välj **Project -> Export... -> Add... -> Linux**, ställ in arkitektur `x86_64`, och klicka **Export Project** (t.ex. till `mest_innebandy_linux/mest_innebandy.x86_64`).
4. Kopiera mappen till ditt Steam Deck, högerklicka på `.x86_64`-filen i Desktop Mode -> **Add to Steam**, och starta direkt från Gaming Mode (ingen Proton behövs)!

---

## Extrahera originalresurser igen

Om du vill köra om extraheringen av `.BIN`, `.PIC`, `.LFT`, `.TGA`, `.L3D` och `.WAV` från `DATA/`:

```powershell
py tools/extract_assets.py
```
