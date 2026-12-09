#!/usr/bin/env python3
"""
Extracts original MER Innebandy (1997) assets from DATA/ into godot/assets/
without modifying any original files in DATA/.
"""

import json
import os
import shutil
import struct
from pathlib import Path
from PIL import Image

REPO_ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = REPO_ROOT / "DATA"
OUT_ASSETS = REPO_ROOT / "godot" / "assets"

# Canonical team order in DATA/Floorball.exe (0x43DF8C..0x43E03C) + kit mapping (0x4170D0..0x417538)
CANONICAL_TEAMS = [
    {"id": "ibka", "bin": "IBKA.BIN", "display": "IBK ALBA", "shirt": "shwhite", "shorts": "trwhite", "socks": "sowhite", "primary": "#EEEEEE", "secondary": "#1D4ED8"},
    {"id": "ibk", "bin": "IBK.BIN", "display": "LOCKERUD", "shirt": "shwhite", "shorts": "trblack", "socks": "sowhite", "primary": "#EEEEEE", "secondary": "#1F2937"},
    {"id": "ibke", "bin": "IBKE.BIN", "display": "IBK SUCCÉ", "shirt": "shredwhi", "shorts": "trred", "socks": "sored", "primary": "#DC2626", "secondary": "#F8FAFC"},
    {"id": "ibks", "bin": "IBKS.BIN", "display": "IBK SUNDSVALL", "shirt": "shyelpur", "shorts": "trpurple", "socks": "sopurple", "primary": "#EAB308", "secondary": "#7E22CE"},
    {"id": "ifk", "bin": "IFK.BIN", "display": "IFK VÄSTERÅS", "shirt": "shred", "shorts": "trred", "socks": "sored", "primary": "#DC2626", "secondary": "#FFFFFF"},
    {"id": "uci", "bin": "UCI.BIN", "display": "UMEÅ CITY", "shirt": "shblue", "shorts": "trblack", "socks": "soblue", "primary": "#2563EB", "secondary": "#111827"},
    {"id": "jik", "bin": "JIK.BIN", "display": "JÖNKÖPING", "shirt": "shyellow", "shorts": "trwhite", "socks": "sowhite", "primary": "#FACC15", "secondary": "#1E3A8A"},
    {"id": "osk", "bin": "OSK.BIN", "display": "ÖRNSKÖLDSVIK", "shirt": "shblue", "shorts": "trwhite", "socks": "soblue", "primary": "#2563EB", "secondary": "#F8FAFC"},
    {"id": "nbk", "bin": "NBK.BIN", "display": "NB-87", "shirt": "shred", "shorts": "trblue", "socks": "sowhite", "primary": "#DC2626", "secondary": "#1D4ED8"},
    {"id": "fib", "bin": "FIB.BIN", "display": "FORNUDDEN", "shirt": "shwhite", "shorts": "trred", "socks": "sowhite", "primary": "#F3F4F6", "secondary": "#DC2626"},
    {"id": "pix", "bin": "PIX.BIN", "display": "PIXBO", "shirt": "shwhite", "shorts": "trwhite", "socks": "sowhite", "primary": "#F3F4F6", "secondary": "#B91C1C"},
    {"id": "boik", "bin": "BOIK.BIN", "display": "BALROG", "shirt": "shblue", "shorts": "trblue", "socks": "soblue", "primary": "#1D4ED8", "secondary": "#FACC15"},
]

# LAGLOGO.PIC (288x258) is a 4x3 grid of 72x86 cells, verified visually:
# Row 0: 00=Lockerud, 01=Sundsvall, 02=IBK Alba, 03=NB-87
# Row 1: 04=Pixbo, 05=Umea City, 06=IBK Succe, 07=IFK Vasteras
# Row 2: 08=Jonkoping, 09=Balrog, 10=Fornudden, 11=Ornskoldsvik
TEAM_LOGO_CELLS = {
    0: "cell_02.png",   # IBK ALBA
    1: "cell_00.png",   # LOCKERUD
    2: "cell_06.png",   # IBK SUCCÉ
    3: "cell_01.png",   # IBK SUNDSVALL
    4: "cell_07.png",   # IFK VÄSTERÅS
    5: "cell_05.png",   # UMEÅ CITY
    6: "cell_08.png",   # JÖNKÖPING
    7: "cell_11.png",   # ÖRNSKÖLDSVIK
    8: "cell_03.png",   # NB-87
    9: "cell_10.png",   # FORNUDDEN
    10: "cell_04.png",  # PIXBO
    11: "cell_09.png",  # BALROG
}

STATIC_FIELD_MESHES = {
    "golv", "golvreklam", "inre_band", "yttre_band", "stripes", "sarggolv",
    "goal_redblue", "goal_white", "lights", "publik",
    "pelare1", "pelare2", "pelare3", "pelare4",
    "jumbo", "jumboram", "jumbostag",
}

COLOR_KEY_INDEX0_TEXTURES = {
    "goalba", "goalle", "goalri", "goalto",
}

CHROMA_GREEN_TEXTURES = {
    "goalfr",
}

KIT_SLOT_NAMES = {"armu", "tback202", "tside", "ttop", "short2", "short3", "shorts", "ben"}


def decode_uds_swedish(raw_str: str) -> str:
    # UDS uppercase font maps lowercase a->Å, e->Ä, o->Ö
    return (
        raw_str.replace("a", "Å")
        .replace("e", "Ä")
        .replace("o", "Ö")
        .strip()
    )


def extract_teams() -> list[dict]:
    out_dir = OUT_ASSETS / "teams"
    out_dir.mkdir(parents=True, exist_ok=True)
    teams = []
    for idx, meta in enumerate(CANONICAL_TEAMS):
        bin_path = DATA_DIR / "DATA" / meta["bin"]
        b = bin_path.read_bytes()
        assert len(b) == 2108, f"Unexpected .BIN size for {meta['bin']}: {len(b)}"
        raw_name = b[:256].split(b"\x00", 1)[0].decode("latin1")
        player_count = struct.unpack_from("<I", b, 256)[0]
        players = []
        for pi in range(player_count):
            off = 260 + pi * 308
            number = struct.unpack_from("<I", b, off)[0]
            pname_raw = b[off + 4 : off + 260].split(b"\x00", 1)[0].decode("latin1")
            stats = list(struct.unpack_from("<6d", b, off + 260))
            players.append({
                "index": pi,
                "role": "GK" if pi == 0 else "FIELD",
                "number": number,
                "name": decode_uds_swedish(pname_raw),
                "raw_name": pname_raw,
                "stats": [round(s, 3) for s in stats],
            })
        avg_rating = round(sum(sum(p["stats"]) / 6.0 for p in players) / len(players), 3)
        teams.append({
            "index": idx,
            "id": meta["id"],
            "name": meta["display"],
            "raw_name": raw_name,
            "rating": avg_rating,
            "kit": {
                "shirt": meta["shirt"],
                "shorts": meta["shorts"],
                "socks": meta["socks"],
            },
            "colors": {
                "primary": meta["primary"],
                "secondary": meta["secondary"],
            },
            "logo": f"res://assets/ui/logos/{TEAM_LOGO_CELLS[idx]}",
            "players": players,
        })
    (out_dir / "teams.json").write_text(json.dumps({"teams": teams}, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"[teams] Extracted {len(teams)} teams ({sum(len(t['players']) for t in teams)} players)")
    return teams


def decode_pic(pic_path: Path, transparent_zero: bool = False) -> Image.Image:
    b = pic_path.read_bytes()
    size, magic, w, h, x, y, bpp, comp = struct.unpack_from("<IHHHHHHB", b, 0)
    assert magic == 0x9500, f"Bad PIC magic in {pic_path.name}: {hex(magic)}"
    pal = b[78 : 78 + 768]
    pix = b[846 : 846 + w * h]
    assert len(pix) == w * h, f"Truncated PIC pixel data in {pic_path.name}"
    if transparent_zero:
        rgba = bytearray(w * h * 4)
        for i, idx in enumerate(pix):
            o = i * 4
            if idx == 0:
                rgba[o : o + 4] = b"\x00\x00\x00\x00"
            else:
                po = idx * 3
                rgba[o] = pal[po]
                rgba[o + 1] = pal[po + 1]
                rgba[o + 2] = pal[po + 2]
                rgba[o + 3] = 255
        return Image.frombytes("RGBA", (w, h), bytes(rgba))
    rgb = bytearray(w * h * 3)
    for i, idx in enumerate(pix):
        o = i * 3
        po = idx * 3
        rgb[o : o + 3] = pal[po : po + 3]
    return Image.frombytes("RGB", (w, h), bytes(rgb))


def extract_pics() -> None:
    ui_dir = OUT_ASSETS / "ui"
    logos_dir = ui_dir / "logos"
    ui_dir.mkdir(parents=True, exist_ok=True)
    logos_dir.mkdir(parents=True, exist_ok=True)

    pic_files = sorted((DATA_DIR / "DATA").glob("*.PIC"))
    for p in pic_files:
        stem = p.stem.lower()
        img_opaque = decode_pic(p, transparent_zero=False)
        img_opaque.save(ui_dir / f"{stem}.png")
        if stem not in ("menuback", "playoff"):
            img_alpha = decode_pic(p, transparent_zero=True)
            if stem in ("interfac", "domare", "innanim"):
                # Also key out bright chroma green used in 1997 overlay sprites
                px = img_alpha.load()
                for yy in range(img_alpha.height):
                    for xx in range(img_alpha.width):
                        r, g, b, a = px[xx, yy]
                        if a > 0 and g >= 150 and g > r * 1.8 and g > b * 1.8:
                            px[xx, yy] = (0, 0, 0, 0)
            img_alpha.save(ui_dir / f"{stem}_alpha.png")

    # Slice LAGLOGO.PIC (288x258) -> 4 columns x 3 rows (72x86) with transparent outer corners
    laglogo = Image.open(ui_dir / "laglogo_alpha.png")
    cw, ch = laglogo.width // 4, laglogo.height // 3
    for r in range(3):
        for c in range(4):
            idx = r * 4 + c
            crop = laglogo.crop((c * cw, r * ch, (c + 1) * cw, (r + 1) * ch))
            crop.save(logos_dir / f"cell_{idx:02d}.png")
    print(f"[pics] Extracted {len(pic_files)} .PIC files + 12 logo cells ({cw}x{ch})")


def extract_fonts() -> None:
    fonts_dir = OUT_ASSETS / "fonts"
    fonts_dir.mkdir(parents=True, exist_ok=True)
    col_b = (DATA_DIR / "DATA" / "MENU1.COL").read_bytes()
    pal = col_b[8 : 8 + 768]

    for fn in ["INNEBAND.LFT", "SMALL.LFT"]:
        stem = fn.split(".")[0].lower()
        b = (DATA_DIR / "DATA" / fn).read_bytes()
        magic = b[:4]
        assert magic == b"LFT\x00", f"Bad LFT magic in {fn}"
        ver, hdr_sz, space_w, glyph_h = struct.unpack_from("<HHHH", b, 4)
        offs = struct.unpack_from("<224I", b, 0x00C)
        widths = struct.unpack_from("<224h", b, 0x68C)

        glyphs = {}
        for i in range(224):
            o = offs[i]
            w = widths[i]
            if o == 0xFFFFFFFF or w <= 0:
                continue
            data_start = 0x84C + o
            pix = b[data_start : data_start + w * glyph_h]
            if len(pix) != w * glyph_h:
                continue
            code = 32 + i
            glyphs[code] = (w, pix)

        # Pack into a neat atlas (power of two width 256)
        atlas_w = 256
        pad = 2
        x_cur, y_cur = pad, pad
        positions = {}
        for code in sorted(glyphs):
            gw, _ = glyphs[code]
            if x_cur + gw + pad > atlas_w:
                x_cur = pad
                y_cur += glyph_h + pad
            positions[code] = (x_cur, y_cur, gw)
            x_cur += gw + pad

        atlas_h = 1
        while atlas_h < y_cur + glyph_h + pad:
            atlas_h *= 2

        atlas = Image.new("RGBA", (atlas_w, atlas_h), (0, 0, 0, 0))
        px_out = atlas.load()
        for code, (gx, gy, gw) in positions.items():
            _, pix = glyphs[code]
            for row in range(glyph_h):
                for col in range(gw):
                    idx = pix[row * gw + col]
                    if idx != 0:
                        po = idx * 3
                        # Normalize glyph brightness slightly toward white while keeping shading so modulate works nicely,
                        # or keep original warm palette? Keeping original MENU1.COL gives authentic look!
                        px_out[gx + col, gy + row] = (pal[po], pal[po + 1], pal[po + 2], 255)

        atlas_name = f"{stem}_0.png"
        atlas.save(fonts_dir / atlas_name)

        # Build BMFont character entries:
        # 1. All native codes (32..255) that exist
        # 2. Space (32)
        # 3. Map Swedish Unicode chars Å/å (197/229) -> 'a' (97), Ä/ä (196/228) -> 'e' (101), Ö/ö (214/246) -> 'o' (111), É/é (201/233) -> 'E' (69)
        # 4. Map remaining lowercase a-z (97..122) to uppercase A-Z (65..90) so standard mixed-case strings work seamlessly!
        char_entries = []
        # Space
        char_entries.append((32, 0, 0, 0, glyph_h, 0, 0, max(4, space_w // 2)))

        mapped = {}
        for code, (gx, gy, gw) in positions.items():
            # Skip lowercase a,e,o in raw mapping; we remap them to uppercase A,E,O and use their glyphs for Å,Ä,Ö!
            if code in (ord("a"), ord("e"), ord("o")):
                continue
            mapped[code] = (gx, gy, gw)

        # Swedish letters from UDS glyphs
        for u_code, src_code in [(197, ord("a")), (229, ord("a")), (196, ord("e")), (228, ord("e")), (214, ord("o")), (246, ord("o"))]:
            if src_code in positions:
                mapped[u_code] = positions[src_code]
        if ord("E") in positions:
            mapped[201] = positions[ord("E")]
            mapped[233] = positions[ord("E")]

        # Lowercase ASCII a-z -> uppercase A-Z
        for lc in range(ord("a"), ord("z") + 1):
            uc = lc - 32
            if uc in positions:
                mapped[lc] = positions[uc]

        for code in sorted(mapped):
            gx, gy, gw = mapped[code]
            char_entries.append((code, gx, gy, gw, glyph_h, 0, 0, gw + 1))

        fnt_lines = [
            f'info face="{stem}" size=-{glyph_h} bold=0 italic=0 charset="" unicode=1 stretchH=100 smooth=0 aa=0 padding=0,0,0,0 spacing=1,1 outline=0',
            f'common lineHeight={glyph_h + 2} base={glyph_h} scaleW={atlas_w} scaleH={atlas_h} pages=1 packed=0 alphaChnl=0 redChnl=4 greenChnl=4 blueChnl=4',
            f'page id=0 file="{atlas_name}"',
            f'chars count={len(char_entries)}',
        ]
        for cid, x, y, w, h, xo, yo, xa in char_entries:
            fnt_lines.append(f"char id={cid:<4d} x={x:<4d} y={y:<4d} width={w:<4d} height={h:<4d} xoffset={xo:<3d} yoffset={yo:<3d} xadvance={xa:<3d} page=0 chnl=15")

        (fonts_dir / f"{stem}.fnt").write_text("\n".join(fnt_lines) + "\n", encoding="utf-8")
        print(f"[fonts] Exported {stem}.fnt ({len(char_entries)} chars, {atlas_w}x{atlas_h})")


def extract_textures() -> None:
    gfx_root = DATA_DIR / "DATA_MER" / "GFX"
    tex_out = OUT_ASSETS / "textures"
    tex_out.mkdir(parents=True, exist_ok=True)
    count = 0
    for dirpath, _, files in os.walk(gfx_root):
        for f in sorted(files):
            if not f.upper().endswith(".TGA"):
                continue
            src = Path(dirpath) / f
            rel = src.relative_to(gfx_root).as_posix().lower()
            rel_no_ext = rel[:-4]
            dst = tex_out / f"{rel_no_ext}.png"
            dst.parent.mkdir(parents=True, exist_ok=True)

            im = Image.open(src)
            if im.mode == "P" and rel_no_ext in COLOR_KEY_INDEX0_TEXTURES:
                pal = im.getpalette()
                w, h = im.size
                pix = list(im.get_flattened_data())
                rgba = bytearray(w * h * 4)
                for i, idx in enumerate(pix):
                    o = i * 4
                    if idx == 0:
                        rgba[o : o + 4] = b"\x00\x00\x00\x00"
                    else:
                        po = idx * 3
                        rgba[o] = pal[po]
                        rgba[o + 1] = pal[po + 1]
                        rgba[o + 2] = pal[po + 2]
                        rgba[o + 3] = 255
                Image.frombytes("RGBA", (w, h), bytes(rgba)).save(dst)
            elif rel_no_ext in CHROMA_GREEN_TEXTURES:
                rgba_im = im.convert("RGBA")
                px = rgba_im.load()
                for yy in range(rgba_im.height):
                    for xx in range(rgba_im.width):
                        r, g, b, a = px[xx, yy]
                        if g >= 180 and g > r * 2.0 and g > b * 2.0:
                            px[xx, yy] = (0, 0, 0, 0)
                rgba_im.save(dst)
            else:
                im.convert("RGBA").save(dst)
            count += 1
    print(f"[textures] Converted {count} .TGA textures to PNG")


def normalize_tex_path(raw_tex: str) -> tuple[str, str]:
    if not raw_tex:
        return "", ""
    t = raw_tex.replace("\\", "/").strip().lower()
    if t == "tarkett/#temp/m5":
        t = "tarkett/m5"
    elif t == "ben":
        t = "tarkett/sowhite/ben"

    kit_slot = ""
    parts = t.split("/")
    if len(parts) == 3 and parts[0] == "tarkett" and parts[1] in ("shwhite", "trwhite", "sowhite"):
        if parts[2] in KIT_SLOT_NAMES:
            kit_slot = parts[2]
    return t, kit_slot


def parse_l3d(l3d_path: Path, bake_static_pivots: bool) -> dict:
    b = l3d_path.read_bytes()
    root_tag, root_sz = struct.unpack_from("<HI", b, 0)
    assert root_tag == 0x1000 and root_sz == len(b), f"Invalid L3D header in {l3d_path.name}"

    materials = {}
    meshes = {}

    pos = 6
    while pos + 6 <= len(b):
        tag, size = struct.unpack_from("<HI", b, pos)
        if tag == 0x3000:
            mp = pos + 6
            while mp + 6 <= pos + size:
                mt, ms = struct.unpack_from("<HI", b, mp)
                assert mt == 0x3100
                mat = {"id": 0, "name": "", "tex": "", "kit_slot": "", "alpha": 1.0, "diffuse": [1.0, 1.0, 1.0]}
                ip = mp + 6
                while ip + 6 <= mp + ms:
                    it, isz = struct.unpack_from("<HI", b, ip)
                    pay = b[ip + 6 : ip + isz]
                    if it == 0x8001:
                        mat["name"] = pay.split(b"\x00", 1)[0].decode("latin1")
                    elif it == 0x3110:
                        mat["id"] = struct.unpack_from("<I", pay, 0)[0]
                    elif it == 0x3130:
                        tex_norm, kit_slot = normalize_tex_path(pay.split(b"\x00", 1)[0].decode("latin1"))
                        mat["tex"] = tex_norm
                        mat["kit_slot"] = kit_slot
                    elif it == 0x3140:
                        mat["alpha"] = round(struct.unpack_from("<f", pay, 0)[0], 4)
                    elif it == 0x3150:
                        vals = struct.unpack_from("<6f", pay, 0)
                        mat["diffuse"] = [round(vals[3], 4), round(vals[4], 4), round(vals[5], 4)]
                    ip += isz
                materials[str(mat["id"])] = mat
                mp += ms

        elif tag == 0x4000:
            mp = pos + 6
            while mp + 6 <= pos + size:
                mt, ms = struct.unpack_from("<HI", b, mp)
                assert mt == 0x4100
                name = ""
                pivot = [0.0, 0.0, 0.0]
                verts = []
                faces = []
                uvs = []
                ip = mp + 6
                while ip + 6 <= mp + ms:
                    it, isz = struct.unpack_from("<HI", b, ip)
                    pay = b[ip + 6 : ip + isz]
                    if it == 0x8001:
                        name = pay.split(b"\x00", 1)[0].decode("latin1")
                    elif it == 0x4120:
                        pivot = list(struct.unpack_from("<3f", pay, 0))
                    elif it == 0x4130:
                        vcnt = struct.unpack_from("<I", pay, 0)[0]
                        verts = [list(struct.unpack_from("<3f", pay, 4 + i * 12)) for i in range(vcnt)]
                    elif it == 0x4150:
                        fcnt = struct.unpack_from("<I", pay, 0)[0]
                        faces = [list(struct.unpack_from("<4I", pay, 4 + i * 16)) for i in range(fcnt)]
                    elif it == 0x4160:
                        uvs = [list(struct.unpack_from("<6f", pay, i * 24)) for i in range(len(pay) // 24)]
                    ip += isz

                use_pivot = bake_static_pivots and (name in STATIC_FIELD_MESHES)
                # Note: in PL_ANIM.L3D, still_upper and still_lower share pivot (0,0,0.06) while all other poses have (0,0,0).
                # Since both still_upper and still_lower share the exact same pivot, keeping local verts aligns them cleanly
                # at the player's local origin; we only offset static arena meshes.
                out_verts = []
                for vx, vy, vz in verts:
                    if use_pivot:
                        vx += pivot[0]
                        vy += pivot[1]
                        vz += pivot[2]
                    # Convert DirectX left-handed (+X right, +Y up, +Z into screen) -> Godot right-handed (+X, +Y, -Z)
                    out_verts.append([round(vx, 5), round(vy, 5), round(-vz, 5)])

                # Group triangles by material_id so Godot builds clean sub-surfaces
                surfaces_map = {}
                for fi, (mat_id, i0, i1, i2) in enumerate(faces):
                    uv = uvs[fi] if fi < len(uvs) else [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
                    # Flip winding on Z-negate (i0, i2, i1) so front faces stay consistent even with CULL_DISABLED
                    entry = [i0, i2, i1, round(uv[0], 5), round(uv[1], 5), round(uv[4], 5), round(uv[5], 5), round(uv[2], 5), round(uv[3], 5)]
                    surfaces_map.setdefault(str(mat_id), []).append(entry)

                meshes[name] = {
                    "pivot": [round(pivot[0], 5), round(pivot[1], 5), round(-pivot[2], 5)],
                    "verts": out_verts,
                    "surfaces": surfaces_map,
                }
                mp += ms
        pos += size

    return {"materials": materials, "meshes": meshes}


def extract_models() -> None:
    mod_out = OUT_ASSETS / "models"
    mod_out.mkdir(parents=True, exist_ok=True)
    for fn, bake_static in [("FIELD.L3D", True), ("KEEPER.L3D", False), ("PL_ANIM.L3D", False)]:
        src = DATA_DIR / "DATA_MER" / "MODELLER" / fn
        data = parse_l3d(src, bake_static_pivots=bake_static)
        dst = mod_out / f"{fn.split('.')[0].lower()}.json"
        dst.write_text(json.dumps(data, separators=(",", ":")), encoding="utf-8")
        print(f"[models] Exported {dst.name}: {len(data['materials'])} materials, {len(data['meshes'])} meshes")


def extract_audio() -> None:
    snd_src = DATA_DIR / "DATA_MER" / "SOUND"
    snd_dst = OUT_ASSETS / "audio"
    mapping = {
        "0_MENY": "menu",
        "1_SPEL": "game",
        "2_JUMBO": "jumbo",
        "3_MATS1": "mats1",
        "4_MATS2": "mats2",
    }
    count = 0
    for src_sub, dst_sub in mapping.items():
        sdir = snd_src / src_sub
        ddir = snd_dst / dst_sub
        ddir.mkdir(parents=True, exist_ok=True)
        for wav in sorted(sdir.glob("*.WAV")):
            b = wav.read_bytes()
            assert b[:4] == b"RIFF" and b[8:12] == b"WAVE", f"Invalid WAV header in {wav}"
            dst_wav = ddir / wav.name.lower()
            if dst_wav.exists():
                os.chmod(dst_wav, 0o666)
            shutil.copyfile(wav, dst_wav)
            os.chmod(dst_wav, 0o666)
            count += 1
    print(f"[audio] Copied & validated {count} .WAV files")


def main() -> None:
    extract_teams()
    extract_pics()
    extract_fonts()
    extract_textures()
    extract_models()
    extract_audio()
    print("Asset extraction complete.")


if __name__ == "__main__":
    main()
