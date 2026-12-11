#!/usr/bin/env python3
"""Deterministic generator for the Trogue inventory / equipment UI art.

Run from anywhere:  python3 src/assets/ui/inventory/generate_art.py

Every tile is drawn from the same palette as the existing PixelLab HUD frames
(olive-grey stone, warm wood, brass) so the inventory reads as one family with
the status bar, buttons and character frame.

Two art profiles are produced, each authored at its own 1x pixel size:

  l  cell 30 / socket 32 / rail 8   used at art scale 1, 2 and 3
  s  cell 20 / socket 24 / rail 6   used at art scale 1 for small windows

Rules the art obeys, because the runtime depends on them:

  * frame_edge tiles horizontally with period = its width, and its first and
    last columns are identical, so the rotated copies used for the vertical
    rails tile vertically too;
  * frame_corner is a mitred corner: its right column equals the edge tile's
    first column and its bottom row equals the same profile read sideways, so
    corner and rail join with no notch at any art scale;
  * the corner's brass cap is radially shaded (bright at the outer corner,
    dark at the inner corner), so rotating the tile for the other three
    corners keeps the lighting consistent;
  * panel_fill tiles on both axes;
  * cells and sockets keep a neutral rim; the rarity tint and the focus ring
    are drawn by the runtime inside / outside that rim, never baked in.
"""
import os

from PIL import Image

OUT = os.path.dirname(os.path.abspath(__file__))

# --- palette: sampled from assets/ui/main_frame.png, gear_frame.png,
# --- status_bar.png and button_a.png so the inventory matches the HUD.
OUTLINE = (0x17, 0x19, 0x14)
PANEL = (0x17, 0x19, 0x14)
PANEL_2 = (0x19, 0x1B, 0x15)
STONE_HI = (0x77, 0x78, 0x6D)
STONE_MID = (0x55, 0x56, 0x4E)
STONE_LO = (0x39, 0x3A, 0x35)
STONE_DK = (0x25, 0x26, 0x22)
WOOD_HI = (0x69, 0x51, 0x3A)
WOOD_MID = (0x45, 0x33, 0x29)
WOOD_LO = (0x29, 0x20, 0x18)
BRASS_HI = (0x92, 0x86, 0x41)
BRASS_MID = (0x80, 0x65, 0x42)
BRASS_LO = (0x5E, 0x4A, 0x2E)
WELL = (0x1E, 0x1F, 0x1A)
WELL_SH = (0x14, 0x15, 0x10)
WELL_LIP = (0x2A, 0x2B, 0x24)
WELL2 = (0x23, 0x24, 0x1E)
WELL2_SH = (0x17, 0x18, 0x13)
WELL2_LIP = (0x30, 0x31, 0x2A)
GHOST = (0x4D, 0x4E, 0x45)
GHOST_SH = (0x2E, 0x2F, 0x29)

# --- rail cross-sections, outside -> inside.
RAIL_L = [OUTLINE, STONE_HI, STONE_MID, STONE_LO, WOOD_HI, WOOD_MID, WOOD_LO, OUTLINE]
RAIL_S = [OUTLINE, STONE_HI, STONE_MID, WOOD_MID, WOOD_LO, OUTLINE]

PROFILES = {
    "l": dict(rail=RAIL_L, cap=4, cell=30, bevel=2, socket=32, stone=2,
              grain=[0, 0, 1, 1, 0, 0, 1, 0], joint=3),
    "s": dict(rail=RAIL_S, cap=3, cell=20, bevel=1, socket=24, stone=2,
              grain=[0, 1, 0, 1, 1, 0], joint=2),
}


def darker(colour):
    order = [OUTLINE, STONE_DK, STONE_LO, STONE_MID, STONE_HI,
             WOOD_LO, WOOD_MID, WOOD_HI, BRASS_LO, BRASS_MID, BRASS_HI]
    if colour in order:
        return order[max(0, order.index(colour) - 1)]
    return colour


def new(size):
    return Image.new("RGBA", (size, size), (0, 0, 0, 0))


def put(img, x, y, colour):
    img.putpixel((x, y), colour + (255,))


def edge_tile(profile):
    rail = profile["rail"]
    size = len(rail)
    img = new(size)
    for x in range(size):
        for d in range(size):
            colour = rail[d]
            if profile["grain"][x]:
                if colour == WOOD_MID:
                    colour = WOOD_LO
                elif colour == WOOD_HI:
                    colour = WOOD_MID
            if x == profile["joint"] and colour not in (OUTLINE,):
                colour = darker(colour)
            put(img, x, d, colour)
    return img


def corner_tile(profile):
    rail = profile["rail"]
    size = len(rail)
    cap = profile["cap"]
    img = new(size)
    for x in range(size):
        for y in range(size):
            depth = min(x, y)
            colour = rail[depth]
            if x < cap and y < cap:
                colour = [OUTLINE, BRASS_HI, BRASS_MID, BRASS_LO][depth]
            put(img, x, y, colour)
    return img


def fill_tile():
    img = new(8)
    for x in range(8):
        for y in range(8):
            put(img, x, y, PANEL_2 if (x + y) % 4 == 0 else PANEL)
    return img


def edge_light(x, y, last):
    """Directional bevel: top brightest, left mid, bottom dark, right darkest."""
    distances = ((y, 2), (x, 1), (last - y, -1), (last - x, -2))
    return min(distances, key=lambda item: (item[0], -item[1]))[1]


RAMP = [STONE_DK, STONE_LO, STONE_MID, STONE_HI]


def plate(size, bevel, well, well_sh, well_lip, rivets=False, stone=0):
    """Bevelled plate with a recessed well; light comes from the top left."""
    img = new(size)
    last = size - 1
    for x in range(size):
        for y in range(size):
            depth = min(x, y, last - x, last - y)
            if depth == 0 and (x in (0, last)) and (y in (0, last)):
                continue  # rounded corner
            if depth == 0:
                colour = OUTLINE
            elif depth <= bevel:
                light = edge_light(x, y, last)
                if depth > 1:
                    light -= 1 if light > 0 else -1
                colour = RAMP[max(0, min(3, light + 2))]
            elif depth == bevel + 1 and stone > 0:
                colour = STONE_DK  # inner outline that separates stone from well
            else:
                inner = depth - bevel - (1 if stone > 0 else 0)
                if inner == 1:
                    top_or_left = (y == bevel + (1 if stone else 0)) or (x == bevel + (1 if stone else 0))
                    colour = well_sh if top_or_left else well_lip
                else:
                    colour = well
            put(img, x, y, colour)

    if rivets:
        for cx, cy, sx, sy in ((0, 0, 1, 1), (last, 0, -1, 1),
                               (0, last, 1, -1), (last, last, -1, -1)):
            put(img, cx + sx, cy + sy, BRASS_HI)
            put(img, cx + 2 * sx, cy + sy, BRASS_MID)
            put(img, cx + sx, cy + 2 * sy, BRASS_MID)
            put(img, cx + 2 * sx, cy + 2 * sy, BRASS_LO)
    return img


def cell_tile(profile):
    return plate(profile["cell"], profile["bevel"], WELL, WELL_SH, WELL_LIP)


def socket_tile(profile):
    return plate(profile["socket"], profile["bevel"], WELL2, WELL2_SH, WELL2_LIP,
                 rivets=True, stone=profile["stone"])


GHOSTS = {
    "main_hand": [
        "................",
        ".......##.......",
        "......####......",
        "......#o##......",
        "......#o##......",
        "......#o##......",
        "......#o##......",
        "......#o##......",
        "......#o##......",
        "..###########...",
        "..###########...",
        "......####......",
        "......####......",
        ".......##.......",
        ".......##.......",
        "................",
    ],
    "off_hand": [
        "................",
        "................",
        "..############..",
        "..############..",
        "..####oooo####..",
        "..###oooooo###..",
        "..###oooooo###..",
        "..####oooo####..",
        "..############..",
        "...##########...",
        "...##########...",
        "....########....",
        ".....######.....",
        "......####......",
        "................",
        "................",
    ],
    "armor": [
        "................",
        "..###......###..",
        "..####....####..",
        "..#####..#####..",
        "..############..",
        "..############..",
        "..####oooo####..",
        "..###oooooo###..",
        "..###oooooo###..",
        "...##########...",
        "...##########...",
        "...##########...",
        "...##########...",
        "....########....",
        "................",
        "................",
    ],
    "helmet": [
        "................",
        ".....######.....",
        "....########....",
        "...##########...",
        "...##########...",
        "..############..",
        "..############..",
        "..###oo##oo###..",
        "..###oo##oo###..",
        "..############..",
        "..############..",
        "...##########...",
        "...##########...",
        "....########....",
        "................",
        "................",
    ],
}


def ghost_tile(rows):
    img = new(16)
    for y, row in enumerate(rows):
        for x, ch in enumerate(row):
            if ch == "#":
                put(img, x, y, GHOST)
            elif ch == "o":
                put(img, x, y, GHOST_SH)
    return img


def save(img, name):
    path = os.path.join(OUT, name)
    img.save(path)
    return path


def main():
    written = []
    for key, profile in PROFILES.items():
        written.append(save(edge_tile(profile), f"inv_{key}_edge.png"))
        written.append(save(corner_tile(profile), f"inv_{key}_corner.png"))
        written.append(save(fill_tile(), f"inv_{key}_fill.png"))
        written.append(save(cell_tile(profile), f"inv_{key}_cell.png"))
        written.append(save(socket_tile(profile), f"inv_{key}_socket.png"))
    for name, rows in GHOSTS.items():
        written.append(save(ghost_tile(rows), f"ghost_{name}.png"))
    for path in written:
        img = Image.open(path)
        print(f"{os.path.basename(path):24s} {img.size[0]}x{img.size[1]}")


if __name__ == "__main__":
    main()
