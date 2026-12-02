#!/usr/bin/env python3
"""Generate MRAs for the Galaxian core straight from MAME's galaxian / galaxold / scramble / scobra / dambustr /
galaxian_rockclim drivers. Engine: RodimusCoresMaster_MiSTer/tools/mra_lib.py (release layout, ioctl index map, game-ID
block, opt-in features); tables in tools/galaxian_tables.py.

Usage:
    gen_mra.py <releases_dir> [set ...]      (no sets: every supported, working set)
    gen_mra.py --check                       every GAME() in DRIVERS accounted for, every ROM_START parsed

Game-ID block (index 1): the fleet layout. Ports 0-3 = the board's IN0-IN3, port 4 = DIP-only fake port (IN4 /
COINAGE: Rock Climber IN4, 4 Fun in 1 game DIPs, non-contiguous DIPs packed by the engine), DIP byte n = port n.
Control ids 56-63 = lines of DIP byte 3, 24-31 = lines of DIP byte 4 (ports reading a fake DIP port's bit).
Byte 3 (flags2): [0] optional mouse, [1] ROT180. Bytes 64-83: the board config (SUPPORTED value after the variant).
verilator/build_rom.py builds its images from Core().setup().
"""
import re
import sys
from pathlib import Path

sys.path.insert(0, "/Work/Projects/RodimusCoresMaster_MiSTer/tools")
sys.path.insert(0, str(Path(__file__).resolve().parent))
import mra_lib                                          # noqa: E402
from galaxian_tables import *                           # noqa: E402,F401,F403


def fin_dips(ports, table):
    """4 Fun in 1: per-game FAKE DIP ports packed into the IN3 / IN4 DIP bytes (FIN_DIPS)."""
    def move(v, src, dst):                              # bits of src (low first) -> bits of dst
        sb = [i for i in range(8) if src >> i & 1]
        db = [i for i in range(8) if dst >> i & 1]
        return sum(1 << d for s_, d in zip(sb, db) if v >> s_ & 1)
    out = {k: v for k, v in ports.items() if k not in table}
    for tag, moves in table.items():
        for m, byte, nm in moves:
            f = next(f for f in ports[tag] if f["kind"] == "dip" and f["mask"] == m)
            out.setdefault(f"IN{byte}", []).append(dict(f, mask=nm, default=move(f["default"], m, nm),
                                                        settings=[(move(v, m, nm), n) for v, n in f["settings"]]))
    return out


def gmgalax_ports(ports):
    """Ghostmuncher Galaxian: MAME reads GMIN0-2 or GLIN0-2 by the Game Select switch; the board has one set of
    wires. IN0-IN2 = Ghost Muncher's controls + Galaxian's fire buttons on Ghost Muncher's unused bits (Galaxian's coin 2 /
    service on Ghost Muncher's P2 up / P1 up / down are dropped); Ghost Muncher's DIPs stay on IN1 / IN2, Galaxian's and
    Game Select go to DIP byte 3 (the board reads them there when Galaxian is selected)."""
    out = fin_dips(ports, {"GLIN1": [(0xC0, 3, 0x03)], "GLIN2": [(0x03, 3, 0x0C), (0x04, 3, 0x10)],
                           "GAMESEL": [(0x01, 3, 0x80)]})
    for i in range(3):
        gl = {f["mask"]: f for f in ports[f"GLIN{i}"]} if f"GLIN{i}" in ports else {}
        fields = []
        for f in out.pop(f"GMIN{i}"):
            if f["kind"] == "unused" and f["mask"] == 0x10 and gl.get(0x10, {}).get("type") == "BUTTON1":
                f = gl[0x10]
            elif f["kind"] == "dip" and f["name"] == "Ghost Muncher - Cabinet":
                f = dict(f, name="Cabinet")
            fields.append(f)
        out[f"IN{i}"] = fields
    out.pop("GLIN0", None)
    return out


def vtr_coins(ports):
    """Nuova Videotron (dkingjrv / dingov / junglekv): only MAME's 'Coin 2' line (IN0 bit 1) credits - Coin 1 is ignored in
    MAME too (2026-11-05 test). The two coin types swap so the MRA's Coin button reaches the working line."""
    swap = {"COIN1": "COIN2", "COIN2": "COIN1"}
    return {t: [dict(f, type=swap.get(f.get("type"), f.get("type"))) for f in fs] for t, fs in ports.items()}


class Core(mra_lib.Core):
    RBF = RBF
    MAME_VERSION = MAME_VERSION
    MRA_TIMESTAMP = "20260928000000"
    DRIVERS = ["galaxian.cpp", "galaxold.cpp", "scramble.cpp", "scobra.cpp", "dambustr.cpp", "galaxian_rockclim.cpp",
               "fastfred.cpp", "119.cpp"]
    PER_DRIVER = True
    # drivers that only hold parent sets of our clones (dockman, thepit, ckong, scorpion ...)
    PARENT_DRIVERS = ["bagman.cpp", "cclimber.cpp", "centiped.cpp", "cvs.cpp", "ladybug.cpp", "pacman.cpp", "phoenix.cpp",
                      "rallyx.cpp", "roundup.cpp", "dkong.cpp", "taitosj.cpp"]
    # Main_MiSTer's names.txt lookup is a substring search for "<file name>:": a bare "Scramble" matches another core's
    # line (user, 2026-09-29); "Victory" clashes with Exidy's Victory.mra in _RodimusCores/_Arcade/ (2026-10-22)
    FILE_NAME = {"scramble": "Scramble (Konami)", "victoryc": "Victory (Comsoft)"}
    SAFE_QMARK = "-"                                    # 'Swarm (Bootleg-).mra'
    PATCHED = {"froggerp": dict(parent="frogger", name="Frogger (Patched)", manuf="philmurr", year="2023", zip="hbfrogger.zip",
                                parts={"frogger.27": ("froggerp/frogger.27p", "b05c6d06"),
                                       "frsm3.7": ("froggerp/frsm3.7p", "098a8093")})}
    ARTWORK = False                                     # no artwork module in this core yet
    DEFAULT_CATEGORY = "Shooter"
    SERIES_BY_PARENT = SERIES_BY_PARENT

    CLK_HZ, FRAME_HZ = CLK_HZ, FRAME_HZ
    HISCORE_INIT_FRAME = HISCORE_INIT_FRAME
    HISCORE_SKIP = HISCORE_SKIP
    HISCORE_IGNORE_DELAY = True                         # START_WAIT is measured on the core, not MAME's @delay
    HISCORE_OWN_FIRST = True

    REGIONS = REGIONS
    IGNORED_REGIONS = IGNORED_REGIONS
    REGION_OVERRIDE = REGION_OVERRIDE
    # user1 PROM tails the hardware never addresses (Mariner / Strategy X background PROM)
    REGION_TRUNCATE = {(k[-2], "user1") for k in SUPPORTED if k[-2] not in REGION_OVERRIDE}
    STANDIN = STANDIN
    WORKING_HERE = WORKING_HERE
    PORT_REWRITE = {m: vtr_coins for m in ("dkingjrv", "dingov", "junglekv")}
    REGION_FROM = REGION_FROM
    # stores read in the same clock as the main CPU program (passaudit 5c): everything else packs into prog_rom
    ROM_PARALLEL = {"gfx0": "video: plane 0 (tiles + sprites) every pixel, while the CPUs run",
                    "gfx1": "video: plane 1, in the same clock as plane 0",
                    "gfx2": "video: third plane / Kaneko blue PROM, in the same clock as planes 0 / 1",
                    "gfx3": "video: Rock Climber background, in the same clock as the sprite / tile planes",
                    "audiocpu": "sound CPU program (rom0), fetched while the main CPU runs",
                    "aux": "sample / speech ROM, read by its chip (Moon Shuttle samples, Digitalker, TMS5110, 8039) while "
                           "the CPUs run"}
    ROM_MOVE = ROM_MOVE
    WORD_SWAP_AS_DUMPED = True                          # BMX Stunts: the board swaps the byte pair (A0 inverted)
    SUPPORTED = SUPPORTED

    PORTS = [("IN0", "BUTTONS"), ("IN1", "JOYS"), ("IN2", "DSW0", "DSW1"), ("IN3", "FAKE", "DSW", "DSW1", "DSW2"),
             ("IN4", "COINAGE", "LIVES"), ("",)]
    UNIQUE_PORT_TAGS = True
    MAX_DIP_PORTS = 5
    DIP_BYTE_PER_PORT = True
    DIP_LINE_IDS = {3: 56, 4: 24}
    DIP_SPILL_PORT = 4
    CUSTOM_LINES = {r"azurian_port_r<(\d)>": (3, lambda m: int(m.group(1))),
                    r"muxbit_r": (3, 1),                # King & Balloon Speech DIP; the board swaps in service (B003)
                    r"vpool_lives_r<0x0?([0-9a-fA-F]+)>": (4, lambda m: 0 if int(m.group(1), 16) == 0x01 else 1),
                    r"(?:stratgyx|ckongs)_coinage_r<0x0?([0-9a-fA-F]+)>": (4, lambda m: int(m.group(1), 16).bit_length() - 1)}
    CTL = {**mra_lib.Core.CTL, ("BILL1", 0): 18}
    TRACKBALL = {}
    IGNORED_TYPES = IGNORED_TYPES
    SKIP = SKIP

    @staticmethod
    def cfg(variant, n=21):
        return (list(variant) + [0] * n)[:n]

    def pre_place(self, segs, g, variant):
        """S2650 ROM pages 0000 / 2000 / 4000 / 6000 (4K) -> 0000-3FFF; gfx1 / gfx2 bitplanes to their plane stores."""
        cfg, name = self.cfg(variant), g["name"]
        if cfg[0] & 0x40:
            segs = self.kn_split(segs, cfg[0])
        if cfg[13] & B7_S2650:
            for s in segs:
                if s["region"] == "maincpu":
                    if s["dst"] & 0x1000 or (s["dst"] & 0xFFF) + s["len"] > 0x1000:
                        raise SystemExit(f"{name}: S2650 page")
                    s["dst"] = (s["dst"] >> 13 << 12) | (s["dst"] & 0xFFF)
        hi = []                                         # WIDE_GFX: program ROM past 64K in its own load window
        for s in segs:
            if s["region"] == "maincpu" and s["dst"] + s["len"] > 0x10000 and g["machine"] in WIDE_GFX:
                lo = max(s["dst"], 0x10000)
                if s["dst"] < 0x10000:
                    hi.append(dict(s, len=0x10000 - s["dst"]))
                hi.append(dict(s, region="maincpu_hi", src=s["src"] + lo - s["dst"], dst=lo - 0x10000,
                               len=s["dst"] + s["len"] - lo))
            else:
                hi.append(s)
        planes = self.split_planes(hi, bool(cfg[1] & V_PACKED), bool(cfg[11] & V4_BPP3), name)
        if cfg[4] & X_VTR:                              # Videotron: sprite ROM (gfx2) in the upper 8K of each plane
            planes = [dict(s, region={"gfx2_p0": "gfx1_p0h", "gfx2_p1": "gfx1_p1h"}.get(s["region"], s["region"]))
                      for s in planes]
        if g["machine"] in WIDE_GFX:                    # 32K planes: gfx1_w0 / gfx1_w1
            planes = [dict(s, region={"gfx1_p0": "gfx1_w0", "gfx1_p1": "gfx1_w1"}.get(s["region"], s["region"]))
                      for s in planes]
        else:
            planes = self.split_high(planes)
        return self.to_store(planes, name)

    @staticmethod
    def to_store(segs, setname):
        """sub-regions (STORE) -> their physical store at the store's offset: one download window per store."""
        out = []
        for s in segs:
            st = STORE.get(s["region"])
            if st is None:
                out.append(s)
                continue
            store, off, size = st
            if s["dst"] >= size:
                continue
            if s["dst"] + s["len"] > size:
                raise SystemExit(f"{setname}: {s['name']} overruns {s['region']}")
            out.append(dict(s, region=store, dst=s["dst"] + off))
        return out

    @staticmethod
    def kn_split(segs, variant):
        """Extra boards (fastfred.cpp / 119.cpp): each 3-plane gfx region by thirds into the KN windows (third n = plane
        n); Kaneko colour PROMs (R / G / B, 0x100 each) to their gfx blocks. Imago: gfx2 = sprite DMA source, gfx3 = fg
        (only plane 0 is ROM, the rest ROM_FILL), gfx4 = web (1 plane)."""
        xmap = (variant >> 6 & 2) | (variant >> 5 & 1)
        out = []
        for s in segs:
            rg = s["region"]
            if rg in ("gfx1", "tiles"):
                names = ("kn_t0", "kn_t1", "kn_t2")
            elif rg == "gfx2":
                names = ("kn_d0", "kn_d1", "kn_s2") if xmap == 2 else ("kn_s0", "kn_s1", "kn_s2")
            elif rg == "gfx3":
                names = ("kn_fg", None, None)
            elif rg == "gfx4":
                out.append(dict(s, region="kn_web"))
                continue
            elif rg == "proms" and xmap != 3 and s["rsize"] == 0x300:
                names = ("kn_r", "kn_g", "kn_b")
            elif rg == "proms" and xmap != 3:          # Boggy '84 bootleg set 2: one 32-byte PROM (MAME: not working)
                out.append(dict(s, region="kn_r"))
                continue
            else:
                out.append(s)
                continue
            third = s["rsize"] // 3
            for i, nm in enumerate(names):
                lo, hi = max(s["dst"], i * third), min(s["dst"] + s["len"], (i + 1) * third)
                if nm and lo < hi:
                    out.append(dict(s, region=nm, src=s["src"] + lo - s["dst"], dst=lo - i * third, len=hi - lo))
        return out

    @staticmethod
    def split_planes(segs, packed, bpp3, setname):
        """gfx1 / gfx2 = two bitplanes, RGN_FRAC(0,2) and RGN_FRAC(1,2): each half goes to its own plane store.
        Packed gfx (both planes in each byte, V_PACKED): the whole region goes to both stores."""
        out = []
        for s in segs:
            if s["region"] not in ("gfx1", "gfx2"):
                out.append(s)
                continue
            if packed:
                out += [dict(s, region=f'{s["region"]}_p0'), dict(s, region=f'{s["region"]}_p1')]
                continue
            if bpp3:
                for base, rg in BPP3_PLANES:
                    lo, hi = max(s["dst"], base), min(s["dst"] + s["len"], base + 0x1000)
                    if lo < hi:
                        out.append(dict(s, region=rg, src=s["src"] + lo - s["dst"], dst=lo - base, len=hi - lo))
                continue
            if s["region"] == "gfx1" and setname in GFX_QUARTERS:
                for q in range(4):
                    lo, hi = max(s["dst"], q * 0x2000), min(s["dst"] + s["len"], (q + 1) * 0x2000)
                    if lo < hi:
                        out.append(dict(s, region=f"gfx1_p{q & 1}" + ("h" if q & 2 else ""), src=s["src"] + lo - s["dst"],
                                        dst=lo - q * 0x2000, len=hi - lo))
                continue
            rg = s["region"]
            half = s["rsize"] // 2
            lo, hi = s["dst"], s["dst"] + s["len"]
            if lo < half:
                out.append(dict(s, region=f"{rg}_p0", len=min(hi, half) - lo))
            if hi > half:
                start = max(lo, half)
                out.append(dict(s, region=f"{rg}_p1", src=s["src"] + start - lo, dst=start - half, len=hi - start))
        return out

    @staticmethod
    def split_high(segs):
        """16K bitplanes: the upper 8K of each plane goes to its own load window."""
        out = []
        for s in segs:
            if s["region"] in ("gfx1_p0", "gfx1_p1") and s["dst"] + s["len"] > 0x2000:
                lo, hi = s["dst"], s["dst"] + s["len"]
                if lo < 0x2000:
                    out.append(dict(s, len=0x2000 - lo))
                start = max(lo, 0x2000)
                out.append(dict(s, region=s["region"] + "h", src=s["src"] + start - lo, dst=start - 0x2000, len=hi - start))
            else:
                out.append(s)
        return out

    def index0(self, segs, g, variant):
        """4K gfx planes read with 8K codes (GFX_MIRROR): the upper 4K mirrors the lower; bytes 64+ = board config."""
        if g["name"] in GFX_MIRROR:
            for base in (REGIONS["gfx0"][0], REGIONS["gfx1"][0]):
                half = [s for s in segs if base <= s["addr"] < base + 0x1000]
                if not half or any(s["addr"] + s["len"] > base + 0x1000 for s in half):
                    raise SystemExit(f'{g["name"]}: gfx mirror')
                segs = segs + [dict(s, addr=s["addr"] + 0x1000) for s in half]
            segs.sort(key=lambda s: s["addr"])
        return segs, self.cfg(variant)[1:]

    def dsnd_program(self, g):
        """Discrete sound on the dsnd_engine (index 5), as the dispatcher mixes it: Space Battle board (bflags12[0]),
        else Galaxian / Moon Cresta; none with B2_NODISC."""
        cfg = self.cfg(self.variant(g))
        import dsnd_boards
        if cfg[19] & 0x01:
            return dsnd_boards.program("sbhoei")
        if cfg[5] & B2_NODISC:
            return None
        return dsnd_boards.program("mooncrst" if cfg[2] & B_MCSND else "galaxian")

    def flags2(self, g):
        return (0x01 if g["name"] in MOUSE_SETS else 0) | (0x02 if g["rot"] == "ROT180" else 0)

    def port_fixup(self, g, ports):
        """PORT_CONDITION alternatives of one DIP value become one setting ("A / B"); 4 Fun in 1 DIP packing; a
        non-contiguous DIP on the DIP-only fake port (IN4 / COINAGE) is read by handlers the board does not model
        (Crazy Kong ckongg_coinage_r): it stays at its default, not selectable. Video Pool's LIVES port (mask 0x41)
        is repacked to DIP byte 4 lines 0 / 1, read back on DSW0 bit 0 / IN1 bit 6 (CUSTOM_LINES)."""
        for fields in ports.values():
            for f in fields:
                if f["kind"] == "dip":
                    merged = {}
                    for v, n in f["settings"]:
                        merged[v] = f"{merged[v]} / {n}" if v in merged else n
                    f["settings"] = list(merged.items())
        if g["inputs"] in FIN_DIPS:
            ports = fin_dips(ports, FIN_DIPS[g["inputs"]])
        if g["inputs"] == "gmgalax":
            ports = gmgalax_ports(ports)
        for f in ports.get("LIVES", []):            # Video Pool: Lives = two switches, read on DSW0 bit 0 / IN1 bit 6
            if f["kind"] == "dip" and f["mask"] == 0x41:
                rp = lambda v: (v & 0x01) | (v >> 5 & 0x02)                # -> DIP byte 4 lines 0 / 1
                f["mask"], f["default"] = 0x03, rp(f["default"])
                f["settings"] = [(rp(v), n) for v, n in f["settings"]]
        tag = next((n for n in self.PORTS[4] if n in ports), None)
        for f in ports.get(tag, []):
            hi, lo = f["mask"].bit_length() - 1, (f["mask"] & -f["mask"]).bit_length() - 1
            if f["kind"] == "dip" and f["mask"] != (1 << (hi + 1)) - (1 << lo):
                f["kind"] = "unused"
        return ports

    def hiscore_addr(self, g, a):
        """S2650 sets: hiscore.dat holds S2650 addresses; their RAM (1C00-1FFF and its mirrors) is replayed at 4000
        (galaxian_board.sv s26_zaddr)."""
        if self.cfg(self.variant(g))[13] & B7_S2650:
            if a & 0x1C00 != 0x1C00:
                raise SystemExit(f'{g["name"]}: hiscore address {a:04X} outside S2650 RAM')
            return 0x4000 | (a & 0x3FF)
        return a


# module-level API for verilator/scripts (runset.py, cmp.py) and verilator/hsmeasure/run.py
PROM_STANDIN = {k: v[:3] for k, v in STANDIN.items()}
_core = None


def core():
    global _core
    if _core is None:
        _core = Core()
    return _core


def parse_games(src):
    return core().parse_games(src)


def hs_addr(g, a):
    return core().hiscore_addr(core().games()[g["name"]], a)


def __getattr__(name):
    if name == "HISCORES":
        return core().hiscores
    raise AttributeError(name)


if __name__ == "__main__":
    Core().main(sys.argv)
