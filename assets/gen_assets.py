#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成《新世界》32x32 像素图集 atlas.png + atlas.json（坐标映射）。"""
from PIL import Image, ImageDraw
import json, random, os

TILE = 32
random.seed(20260913)

# ---------------------------------------------------------------- helpers
def C(hexs):
    hexs = hexs.lstrip('#')
    return (int(hexs[0:2], 16), int(hexs[2:4], 16), int(hexs[4:6], 16), 255)

def CA(hexs, a):
    h = C(hexs); return (h[0], h[1], h[2], a)

OUT = (0, 0, 0, 0)

sprites = []
def reg(name):
    def deco(fn):
        sprites.append((name, fn))
        return fn
    return deco

def new_img():
    img = Image.new('RGBA', (TILE, TILE), OUT)
    return img, ImageDraw.Draw(img)

def px(d, x, y, c):
    d.point((x, y), fill=c)

def rect(d, x0, y0, x1, y1, c):
    d.rectangle([x0, y0, x1, y1], fill=c)

def add_outline(img, col=(24, 30, 20, 255), alpha_thresh=10):
    """给非透明像素描一圈深色边。"""
    src = img.load()
    out = Image.new('RGBA', img.size, OUT)
    dst = out.load()
    w, h = img.size
    for y in range(h):
        for x in range(w):
            if src[x, y][3] > alpha_thresh:
                dst[x, y] = src[x, y]
            else:
                near = False
                for dx, dy in ((1,0),(-1,0),(0,1),(0,-1)):
                    nx, ny = x+dx, y+dy
                    if 0 <= nx < w and 0 <= ny < h and src[nx, ny][3] > alpha_thresh:
                        near = True; break
                if near:
                    dst[x, y] = col
    return out

def speckle(d, rng, colors, x0, y0, x1, y1, n):
    for _ in range(n):
        x = rng.randint(x0, x1); y = rng.randint(y0, y1)
        px(d, x, y, rng.choice(colors))

# ---------------------------------------------------------------- palettes
GRASS   = C('#5d8f3e'); GRASS_D = C('#4f7d34'); GRASS_L = C('#6da04a'); BLADE = C('#7cb356'); BLADE_D = C('#3f6b2a')
JUNGLE  = C('#48742f'); JUNGLE_D= C('#3c6327'); JUNGLE_L= C('#568238'); LEAF   = C('#2f5424'); LEAF_L = C('#628f3f')
DIRT    = C('#8a6b47'); DIRT_D  = C('#7a5c3c'); DIRT_L  = C('#9c7d57')
WATER   = C('#3e6f8e'); WATER_D = C('#35607d'); WATER_L = C('#5f93ae'); WSPARK = C('#8fc0d4')
ROCKF   = C('#767670'); ROCKF_D = C('#65655f'); ROCKF_L = C('#8a8a82')
STONE   = C('#8f8f86'); STONE_D = C('#6f6f66'); STONE_L = C('#a5a59a')
WOOD    = C('#8a6136'); WOOD_D  = C('#6f4c28'); WOOD_L  = C('#a37a48')
CANOPY  = C('#2f6b33'); CANO_D  = C('#265a2b'); CANO_L  = C('#3d8342'); TRUNK  = C('#6b4a2f'); TRUNK_D = C('#553a24')
BERRY   = C('#c04a4a'); GOLD    = C('#d8b23c'); GOLD_L  = C('#f0d470')
SKIN    = C('#d8a878'); SKIN_D  = C('#b98a5e'); HAIR    = C('#4a3524')
CLOTH   = C('#4a6a8a'); CLOTH_D = C('#3a5570'); CLOTH_L = C('#5d80a0')
COAT    = C('#8a3030'); COAT_D  = C('#6e2424')
OCHRE   = C('#b07830'); OCHRE_D = C('#8f5e24')
FLAME   = C('#e89030'); FLAME_L = C('#f8c860'); FLAME_Y = C('#f8e8a0')

R = random.Random(99)

# ---------------------------------------------------------------- terrain
def _terrain(base, dark, light, deco_fn):
    img, d = new_img()
    rng = R
    rect(d, 0, 0, 31, 31, base)
    speckle(d, rng, [dark], 0, 0, 31, 31, 90)
    speckle(d, rng, [light], 0, 0, 31, 31, 60)
    deco_fn(d, rng)
    return img

def _grass_deco(d, rng):
    for _ in range(26):
        x, y = rng.randint(1, 30), rng.randint(1, 30)
        px(d, x, y, BLADE if rng.random() < 0.6 else BLADE_D)
        if rng.random() < 0.3: px(d, x, y - 1, BLADE)

def _jungle_deco(d, rng):
    for _ in range(14):
        x, y = rng.randint(1, 29), rng.randint(1, 29)
        c = rng.choice([LEAF, LEAF_L, C('#2a4d20')])
        px(d, x, y, c); px(d, x + 1, y, c)
        if rng.random() < 0.5: px(d, x, y - 1, c)

def _dirt_deco(d, rng):
    speckle(d, rng, [C('#5e4830'), DIRT_L], 0, 0, 31, 31, 40)
    for _ in range(6):
        x, y = rng.randint(2, 29), rng.randint(2, 29)
        px(d, x, y, C('#5e4830')); px(d, x+1, y, C('#5e4830'))

def _water_deco():
    img, d = new_img()
    rng = R
    rect(d, 0, 0, 31, 31, WATER)
    speckle(d, rng, [WATER_D], 0, 0, 31, 31, 70)
    for _ in range(9):
        x, y = rng.randint(1, 26), rng.randint(2, 29)
        ln = rng.randint(2, 5)
        for i in range(ln): px(d, min(31, x + i), y, WSPARK if i < ln - 1 else WATER_L)
    return img

def _rock_deco(d, rng):
    # 悬崖：上部亮面+裂纹
    rect(d, 0, 0, 31, 31, ROCKF)
    speckle(d, rng, [ROCKF_D], 0, 0, 31, 31, 80)
    for i in range(32): px(d, i, 0, ROCKF_L); px(d, i, 1, ROCKF_L)
    for _ in range(5):
        x, y = rng.randint(2, 28), rng.randint(3, 29)
        for k in range(rng.randint(3, 7)):
            px(d, min(31, x + k), min(31, y + (k % 3)), ROCKF_D)

@reg('terrain_grass_a')
def _(img=None):
    return _terrain(GRASS, GRASS_D, GRASS_L, _grass_deco)
@reg('terrain_grass_b')
def _(img=None):
    return _terrain(C('#598b3a'), C('#4b7a31'), C('#67a046'), _grass_deco)
@reg('terrain_grass_c')
def _(img=None):
    return _terrain(C('#618f3c'), C('#537d33'), C('#6fa048'), _grass_deco)
@reg('terrain_jungle_a')
def _(img=None): return _terrain(JUNGLE, JUNGLE_D, JUNGLE_L, _jungle_deco)
@reg('terrain_jungle_b')
def _(img=None): return _terrain(C('#45702d'), C('#396026'), C('#537d35'), _jungle_deco)
@reg('terrain_jungle_c')
def _(img=None): return _terrain(C('#4b762f'), C('#3e6528'), C('#598538'), _jungle_deco)
@reg('terrain_dirt_a')
def _(img=None): return _terrain(DIRT, DIRT_D, DIRT_L, _dirt_deco)
@reg('terrain_dirt_b')
def _(img=None): return _terrain(C('#836544'), C('#735639'), C('#957750'), _dirt_deco)
@reg('terrain_water_a')
def _(img=None): return _water_deco()
@reg('terrain_water_b')
def _(img=None): return _water_deco().transpose(Image.FLIP_LEFT_RIGHT)
@reg('terrain_rock')
def _(img=None): return _terrain(ROCKF, ROCKF_D, ROCKF_L, _rock_deco)

# ---------------------------------------------------------------- flora
def _tree(canopy_base, canopy_dark, canopy_light):
    img, d = new_img()
    rng = R
    # 树干
    rect(d, 14, 24, 17, 30, TRUNK); px(d, 14, 30, TRUNK_D); px(d, 17, 25, TRUNK_D)
    rect(d, 15, 22, 16, 23, TRUNK_D)
    # 树冠（三个交叠圆）
    for cx, cy, r, c in ((16, 12, 10, canopy_base), (10, 16, 7, canopy_base), (22, 16, 7, canopy_base)):
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=c)
    d.ellipse([12, 6, 20, 14], fill=canopy_light)
    speckle(d, rng, [canopy_dark], 6, 4, 26, 22, 60)
    speckle(d, rng, [canopy_light], 8, 4, 24, 12, 24)
    return img

@reg('tree_a')
def _(img=None): return _tree(CANOPY, CANO_D, CANO_L)
@reg('tree_b')
def _(img=None): return _tree(C('#357038'), C('#2a5f2f'), C('#458a48'))

@reg('bush')
def _(img=None):
    img, d = new_img()
    d.ellipse([8, 14, 24, 29], fill=CANOPY)
    d.ellipse([11, 11, 22, 24], fill=CANO_L)
    speckle(d, R, [CANO_D], 8, 12, 24, 28, 30)
    rect(d, 15, 28, 16, 30, TRUNK_D)
    return img

def _berry_bush(with_berries):
    img, d = new_img()
    d.ellipse([7, 13, 25, 29], fill=C('#3c6b30'))
    d.ellipse([10, 10, 23, 23], fill=C('#4c8038'))
    speckle(d, R, [C('#2c5523')], 8, 12, 24, 28, 26)
    if with_berries:
        rng = R
        for _ in range(10):
            x, y = rng.randint(10, 23), rng.randint(12, 26)
            px(d, x, y, BERRY)
            if rng.random() < 0.5: px(d, x, y + 1, C('#a03838'))
    return img

@reg('berry_bush')
def _(img=None): return _berry_bush(True)
@reg('berry_bush_empty')
def _(img=None): return _berry_bush(False)

def _boulder(gold):
    img, d = new_img()
    d.ellipse([5, 12, 27, 30], fill=STONE)
    d.ellipse([9, 8, 24, 24], fill=STONE_L)
    speckle(d, R, [STONE_D], 6, 10, 26, 29, 50)
    rect(d, 12, 16, 20, 17, STONE_D)
    if gold:
        speckle(d, R, [GOLD, GOLD_L], 9, 10, 24, 26, 12)
    return img

@reg('boulder')
def _(img=None): return _boulder(False)
@reg('boulder_gold')
def _(img=None): return _boulder(True)

# ---------------------------------------------------------------- pawns
def _pawn(body, body_d, body_l, hat=None, frame=0, feather=None):
    """俯视小人：头+躯干+双腿，32x32 内约 12x16。frame 0/1 交替迈腿。"""
    img, d = new_img()
    cx = 16
    # 阴影
    d.ellipse([cx - 6, 25, cx + 6, 30], fill=CA('#000000', 60))
    leg_off = 2 if frame == 0 else 0
    # 腿
    rect(d, cx - 3, 22 - leg_off, cx - 2, 27, HAIR)
    rect(d, cx + 1, 22 - (2 - leg_off), cx + 2, 27, HAIR)
    # 躯干
    rect(d, cx - 5, 13, cx + 4, 22, body)
    rect(d, cx - 5, 13, cx + 4, 14, body_l)
    rect(d, cx - 5, 21, cx + 4, 22, body_d)
    # 手臂
    rect(d, cx - 6, 14, cx - 5, 20, body_d)
    rect(d, cx + 4, 14, cx + 5, 20, body_d)
    # 头
    d.ellipse([cx - 4, 5, cx + 3, 12], fill=SKIN)
    px(d, cx - 3, 8, SKIN_D)
    d.ellipse([cx - 4, 4, cx + 3, 8], fill=HAIR)
    # 帽子（总督：深色宽檐帽+金带）
    if hat == 'wide':
        d.ellipse([cx - 8, 6, cx + 7, 11], fill=C('#3a2c1a'))
        d.ellipse([cx - 8, 6, cx + 7, 8], fill=C('#4a3a24'))
        d.ellipse([cx - 4, 3, cx + 3, 9], fill=C('#544026'))
        rect(d, cx - 4, 7, cx + 3, 8, C('#c8a24a'))
    if feather:
        for dx, dy in ((4, 5), (5, 4), (6, 3), (4, 3), (5, 2), (6, 1), (7, 0)):
            px(d, cx + dx, 6 + dy - 6, feather)
        px(d, cx + 4, 1, feather); px(d, cx + 6, -1 + 6, feather)
    return img

@reg('pawn_colonist_0')
def _(img=None): return _pawn(CLOTH, CLOTH_D, CLOTH_L, frame=0)
@reg('pawn_colonist_1')
def _(img=None): return _pawn(CLOTH, CLOTH_D, CLOTH_L, frame=1)
@reg('pawn_governor_0')
def _(img=None): return _pawn(COAT, C('#5a1c1c'), C('#a04444'), hat='wide', frame=0)
@reg('pawn_governor_1')
def _(img=None): return _pawn(COAT, C('#5a1c1c'), C('#a04444'), hat='wide', frame=1)
@reg('pawn_raider_0')
def _(img=None): return _pawn(OCHRE, OCHRE_D, C('#c89040'), feather=BERRY, frame=0)
@reg('pawn_raider_1')
def _(img=None): return _pawn(OCHRE, OCHRE_D, C('#c89040'), feather=BERRY, frame=1)

@reg('corpse_human')
def _(img=None):
    img, d = new_img()
    d.ellipse([7, 20, 26, 29], fill=CA('#000000', 50))
    rect(d, 9, 21, 21, 26, CLOTH)
    rect(d, 9, 21, 21, 22, CLOTH_D)
    d.ellipse([20, 22, 26, 27], fill=SKIN)
    rect(d, 6, 23, 8, 25, CLOTH_D)
    px(d, 10, 24, C('#8a2020')); px(d, 12, 25, C('#8a2020'))
    return img

@reg('corpse_animal')
def _(img=None):
    img, d = new_img()
    d.ellipse([5, 20, 27, 29], fill=CA('#000000', 50))
    d.ellipse([7, 21, 24, 27], fill=C('#9a7350'))
    rect(d, 7, 21, 24, 23, C('#ab8560'))
    d.ellipse([22, 22, 27, 26], fill=C('#8a6544'))
    px(d, 10, 25, C('#7a2020'))
    return img

# ---------------------------------------------------------------- animals
@reg('deer')
def _(img=None):
    img, d = new_img()
    d.ellipse([9, 22, 23, 29], fill=CA('#000000', 50))
    rect(d, 11, 10, 21, 22, C('#9a7350'))
    rect(d, 11, 10, 21, 13, C('#ab8560'))
    rect(d, 9, 12, 12, 20, C('#9a7350'))
    d.ellipse([7, 5, 14, 13], fill=C('#9a7350'))
    rect(d, 7, 8, 8, 11, C('#8a6544'))
    px(d, 8, 8, C('#301818'))
    # 鹿角
    px(d, 13, 3, C('#e8dfc8')); px(d, 14, 2, C('#e8dfc8')); px(d, 15, 3, C('#e8dfc8'))
    px(d, 11, 3, C('#e8dfc8')); px(d, 10, 2, C('#e8dfc8'))
    # 腿
    rect(d, 12, 22, 13, 27, C('#7a5a3e')); rect(d, 19, 22, 20, 27, C('#7a5a3e'))
    # 白斑
    px(d, 14, 15, C('#c8ab88')); px(d, 17, 17, C('#c8ab88'))
    return img

@reg('boar')
def _(img=None):
    img, d = new_img()
    d.ellipse([7, 20, 25, 29], fill=CA('#000000', 55))
    d.ellipse([7, 9, 25, 24], fill=C('#5a5248'))
    rect(d, 7, 9, 25, 13, C('#6b6255'))
    d.ellipse([3, 12, 11, 21], fill=C('#4c453c'))
    rect(d, 3, 12, 10, 14, C('#5a5248'))
    px(d, 4, 17, C('#201818'))
    # 獠牙
    px(d, 4, 20, C('#e8e0d0')); px(d, 5, 20, C('#e8e0d0'))
    # 鬃毛
    speckle(d, R, [C('#3c3630')], 14, 8, 24, 12, 18)
    rect(d, 11, 23, 12, 27, C('#3c3630')); rect(d, 20, 23, 21, 27, C('#3c3630'))
    return img

@reg('jaguar')
def _(img=None):
    img, d = new_img()
    d.ellipse([6, 20, 26, 29], fill=CA('#000000', 55))
    d.ellipse([6, 10, 26, 24], fill=C('#c8a040'))
    rect(d, 6, 10, 26, 13, C('#d8b250'))
    d.ellipse([2, 11, 11, 20], fill=C('#c8a040'))
    d.ellipse([2, 13, 6, 18], fill=C('#b8903a'))
    px(d, 4, 15, C('#201818'))
    # 斑点
    rng = R
    for _ in range(14):
        x, y = rng.randint(8, 24), rng.randint(12, 22)
        px(d, x, y, C('#6e5018'))
        if rng.random() < 0.4: px(d, x + 1, y, C('#6e5018'))
    # 耳朵
    px(d, 9, 10, C('#6e5018')); px(d, 4, 10, C('#6e5018'))
    rect(d, 10, 23, 11, 27, C('#8a6c28')); rect(d, 20, 23, 21, 27, C('#8a6c28'))
    return img

# ---------------------------------------------------------------- items
@reg('it_wood')
def _(img=None):
    img, d = new_img()
    for i, y in enumerate((20, 24, 28)):
        rect(d, 6 + i * 2, y, 24 - i * 2, y + 2, WOOD if i % 2 == 0 else WOOD_D)
        rect(d, 6 + i * 2, y, 6 + i * 2, y + 2, WOOD_L)
    d.ellipse([23, 19, 26, 22], fill=WOOD_L); d.ellipse([23, 27, 26, 30], fill=WOOD_L)
    return img

@reg('it_stone')
def _(img=None):
    img, d = new_img()
    d.ellipse([6, 18, 18, 28], fill=STONE)
    d.ellipse([14, 21, 27, 29], fill=STONE_D)
    d.ellipse([8, 16, 16, 24], fill=STONE_L)
    px(d, 11, 20, STONE_D); px(d, 20, 24, STONE)
    return img

@reg('it_berries')
def _(img=None):
    img, d = new_img()
    rng = R
    for _ in range(14):
        x, y = rng.randint(9, 22), rng.randint(19, 28)
        px(d, x, y, BERRY)
        if rng.random() < 0.5: px(d, x, y + 1, C('#a03838'))
    px(d, 14, 18, C('#4c8038')); px(d, 18, 19, C('#4c8038'))
    return img

@reg('it_corn')
def _(img=None):
    img, d = new_img()
    rect(d, 12, 14, 18, 28, C('#e8c848'))
    rect(d, 12, 14, 13, 28, C('#d8b23c'))
    speckle(d, R, [C('#c8a030')], 14, 16, 17, 26, 14)
    rect(d, 10, 12, 12, 28, C('#6da04a')); rect(d, 19, 14, 21, 28, C('#5d8f3e'))
    px(d, 11, 12, C('#7cb356')); px(d, 20, 14, C('#7cb356'))
    return img

@reg('it_cassava')
def _(img=None):
    img, d = new_img()
    rect(d, 10, 18, 14, 28, C('#c8a878'))
    rect(d, 16, 16, 21, 28, C('#b89868'))
    rect(d, 10, 18, 11, 28, C('#d8bc8f')); rect(d, 16, 16, 17, 28, C('#c8ab80'))
    px(d, 9, 17, C('#a88858')); px(d, 22, 15, C('#a88858'))
    return img

@reg('it_raw_meat')
def _(img=None):
    img, d = new_img()
    d.ellipse([8, 17, 24, 28], fill=C('#c05858'))
    d.ellipse([11, 19, 19, 25], fill=C('#d87070'))
    rect(d, 20, 20, 23, 23, C('#e8d8c0'))
    px(d, 14, 21, C('#a04040')); px(d, 16, 23, C('#a04040'))
    return img

@reg('it_meal')
def _(img=None):
    img, d = new_img()
    d.ellipse([7, 18, 25, 29], fill=C('#8a6b47'))
    d.ellipse([9, 17, 23, 24], fill=C('#a3825c'))
    d.ellipse([11, 18, 21, 23], fill=C('#c89040'))
    px(d, 13, 19, C('#e8b060')); px(d, 17, 20, C('#e8b060')); px(d, 15, 21, C('#6da04a'))
    return img

@reg('it_hide')
def _(img=None):
    img, d = new_img()
    d.polygon([(8, 14), (24, 12), (27, 24), (18, 29), (7, 25)], fill=C('#b89060'))
    d.polygon([(10, 16), (22, 14), (24, 23), (17, 27), (10, 23)], fill=C('#c8a470'))
    speckle(d, R, [C('#a88050')], 10, 14, 24, 26, 14)
    return img

@reg('it_gold')
def _(img=None):
    img, d = new_img()
    rng = R
    for cx, cy, r in ((13, 24, 4), (20, 25, 3), (17, 20, 3)):
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=GOLD)
    px(d, 12, 22, GOLD_L); px(d, 18, 18, GOLD_L); px(d, 21, 24, GOLD_L)
    return img

def _weapon(kind):
    img, d = new_img()
    if kind == 'club':
        rect(d, 14, 10, 17, 27, WOOD)
        rect(d, 14, 10, 15, 27, WOOD_L)
        d.ellipse([11, 5, 20, 14], fill=WOOD_D)
        d.ellipse([13, 6, 18, 11], fill=WOOD)
    elif kind == 'spear':
        rect(d, 15, 8, 16, 28, TRUNK)
        d.polygon([(16, 2), (19, 8), (16, 7), (13, 8)], fill=STONE_L)
        px(d, 16, 3, C('#ffffff'))
        rect(d, 14, 8, 17, 10, C('#8a2020'))
    elif kind == 'sword':
        rect(d, 15, 4, 16, 22, C('#c8c8d0'))
        rect(d, 15, 4, 15, 22, C('#e8e8f0'))
        px(d, 16, 6, C('#a8a8b0'))
        rect(d, 11, 22, 20, 23, C('#8a6b2a'))
        rect(d, 15, 23, 16, 27, TRUNK)
    elif kind == 'arquebus':
        rect(d, 6, 17, 26, 19, TRUNK_D)
        rect(d, 6, 17, 26, 17, TRUNK)
        rect(d, 4, 17, 7, 19, STONE_D)
        rect(d, 12, 19, 18, 27, WOOD)
        rect(d, 8, 15, 9, 17, STONE)
        px(d, 5, 16, C('#f8c860'))
    elif kind == 'blowpipe':
        rect(d, 13, 3, 15, 29, C('#7a5c30'))
        rect(d, 13, 3, 13, 29, C('#8f6c38'))
        rect(d, 12, 6, 16, 7, C('#c8a24a'))
        rect(d, 12, 26, 16, 27, C('#c8a24a'))
    return img

@reg('w_club')
def _(img=None): return _weapon('club')
@reg('w_spear')
def _(img=None): return _weapon('spear')
@reg('w_sword')
def _(img=None): return _weapon('sword')
@reg('w_arquebus')
def _(img=None): return _weapon('arquebus')
@reg('w_blowpipe')
def _(img=None): return _weapon('blowpipe')

# ---------------------------------------------------------------- buildings
# ---------------------------------------------------------------- Autotile：16 态墙体
# 位掩码：1=北 2=东 4=南 8=西。相邻有同类墙体的一侧不画「断口高光/阴影」，
# 这样连续墙体看起来是一整面，转角与墙端自动出现明暗过渡（消除方形硬接缝）。
def _wall_autotile(base_col, hi_col, lo_col, mask, wood=False):
    img, d = new_img()
    rect(d, 0, 0, 31, 31, base_col)
    if wood:
        for y in range(0, 32, 5):
            rect(d, 0, y, 31, y + 1, lo_col)
        for i, x in enumerate(range(2, 32, 8)):
            rect(d, x, 0, x + 4, 31, hi_col if i % 2 == 0 else base_col)
    else:
        for row, y in enumerate(range(0, 32, 8)):
            rect(d, 0, y, 31, y + 1, lo_col)
            off = 0 if row % 2 == 0 else 8
            for x in range(off, 32, 16):
                rect(d, x, y, x, y + 8, lo_col)
        speckle(d, R, [lo_col], 0, 0, 31, 31, 18)
    # 没有邻居的一侧：亮边（北/西）与暗边（南/东），形成受光方向一致的立体感
    if not (mask & 1):
        rect(d, 0, 0, 31, 3, hi_col)
    if not (mask & 8):
        rect(d, 0, 0, 2, 31, hi_col)
    if not (mask & 4):
        rect(d, 0, 29, 31, 31, lo_col)
    if not (mask & 2):
        rect(d, 29, 0, 31, 31, lo_col)
    # 转角处补一个铆钉，强调「拼接」
    if not (mask & 1) and not (mask & 8):
        px(d, 3, 3, lo_col)
    return img

def _make_wall_variants(prefix, base_col, hi_col, lo_col, wood):
    for mask in range(16):
        def _f(m=mask, b=base_col, h=hi_col, l=lo_col, wd=wood):
            return _wall_autotile(b, h, l, m, wd)
        _f.__name__ = prefix
        sprites.append(('%s_%d' % (prefix, mask), _f))

@reg('b_wall_wood')
def _(img=None):
    img, d = new_img()
    rect(d, 0, 0, 31, 31, WOOD)
    for y in range(0, 32, 5):
        rect(d, 0, y, 31, y + 1, WOOD_D)
    for i, x in enumerate(range(2, 32, 8)):
        rect(d, x, 0, x + 4, 31, WOOD_L if i % 2 == 0 else WOOD)
        rect(d, x, 0, x + 4, 0, WOOD_L)
    rect(d, 0, 0, 31, 1, WOOD_L); rect(d, 0, 30, 31, 31, WOOD_D)
    return img

# 16 态变体（在基础图块之后注册，atlas 会自动分配新格）
_make_wall_variants('b_wall_wood_auto', WOOD, WOOD_L, WOOD_D, True)
_make_wall_variants('b_wall_stone_auto', STONE, STONE_L, STONE_D, False)

@reg('b_wall_stone')
def _(img=None):
    img, d = new_img()
    rect(d, 0, 0, 31, 31, STONE)
    for row, y in enumerate(range(0, 32, 8)):
        rect(d, 0, y, 31, y + 1, STONE_D)
        off = 0 if row % 2 == 0 else 8
        for x in range(off, 32, 16):
            rect(d, x, y, x, y + 8, STONE_D)
    rect(d, 0, 0, 31, 1, STONE_L)
    speckle(d, R, [ROCKF_D], 0, 0, 31, 31, 30)
    return img

@reg('b_door')
def _(img=None):
    img, d = new_img()
    rect(d, 0, 0, 31, 31, WOOD_D)
    rect(d, 3, 2, 28, 30, C('#a3824f'))
    rect(d, 3, 2, 28, 3, C('#b8935c'))
    rect(d, 6, 6, 25, 26, C('#8f6c3e'))
    for y in range(8, 26, 6):
        rect(d, 7, y, 24, y + 1, C('#7a5c34'))
    d.ellipse([22, 15, 25, 18], fill=GOLD)
    rect(d, 0, 0, 1, 31, WOOD_D); rect(d, 30, 0, 31, 31, WOOD_D)
    return img

@reg('b_bed')
def _(img=None):
    img, d = new_img()
    d.ellipse([5, 22, 27, 29], fill=CA('#000000', 50))
    rect(d, 2, 6, 29, 28, WOOD_D)
    rect(d, 4, 8, 27, 26, C('#c8b080'))
    rect(d, 4, 8, 27, 12, C('#b8935c'))
    rect(d, 6, 13, 25, 24, C('#d8c8a0'))
    rect(d, 6, 20, 25, 24, C('#8a3030'))
    rect(d, 6, 20, 25, 21, C('#a04444'))
    rect(d, 8, 10, 14, 12, C('#e8dcb8'))
    return img

@reg('b_campfire')
def _(img=None):
    img, d = new_img()
    for x, y in ((6, 22), (10, 26), (17, 27), (23, 24), (25, 18), (4, 16)):
        d.ellipse([x, y, x + 4, y + 3], fill=STONE_D)
        px(d, x + 1, y, STONE)
    rect(d, 10, 20, 21, 24, WOOD_D)
    rect(d, 12, 22, 23, 25, WOOD)
    # 火焰
    d.polygon([(16, 6), (21, 16), (19, 22), (13, 22), (11, 16)], fill=FLAME)
    d.polygon([(16, 10), (19, 17), (16, 21), (13, 17)], fill=FLAME_L)
    d.polygon([(16, 14), (18, 18), (16, 21), (14, 18)], fill=FLAME_Y)
    return img

@reg('b_stove')
def _(img=None):
    img, d = new_img()
    d.ellipse([4, 22, 28, 30], fill=CA('#000000', 50))
    rect(d, 3, 8, 28, 28, C('#9a7858'))
    rect(d, 3, 8, 28, 10, C('#ab8a68'))
    rect(d, 3, 26, 28, 28, C('#7a5c44'))
    d.ellipse([8, 12, 16, 20], fill=C('#5a4030'))
    d.ellipse([9, 13, 15, 19], fill=C('#302418'))
    # 锅
    d.ellipse([18, 14, 27, 22], fill=C('#4a4a48'))
    d.ellipse([19, 15, 26, 19], fill=C('#5f5f5d'))
    rect(d, 20, 12, 21, 15, C('#3a3a38'))
    # 火
    d.polygon([(11, 16), (13, 20), (11, 23), (9, 20)], fill=FLAME)
    return img

@reg('b_torch')
def _(img=None):
    """插在地上的火把。"""
    img, d = new_img()
    d.ellipse([10, 26, 22, 30], fill=CA('#000000', 45))
    rect(d, 14, 12, 17, 27, WOOD_D)
    rect(d, 14, 12, 15, 27, WOOD)
    rect(d, 12, 9, 19, 13, C('#3a3020'))
    d.polygon([(15, 2), (19, 8), (17, 12), (13, 12), (11, 8)], fill=FLAME)
    d.polygon([(15, 4), (17, 8), (15, 11), (13, 8)], fill=FLAME_L)
    px(d, 15, 7, FLAME_Y)
    px(d, 12, 24, C('#5e4226')); px(d, 19, 26, C('#5e4226'))
    return img

@reg('b_grave')
def _(img=None):
    """石砌十字架坟墓。"""
    img, d = new_img()
    d.ellipse([5, 25, 27, 30], fill=CA('#000000', 55))
    # 土堆
    d.ellipse([8, 22, 24, 28], fill=DIRT_D)
    d.ellipse([10, 21, 22, 26], fill=DIRT)
    # 十字架
    rect(d, 14, 6, 17, 24, STONE)
    rect(d, 10, 10, 21, 13, STONE)
    rect(d, 14, 6, 15, 24, STONE_L)
    rect(d, 10, 10, 11, 13, STONE_L)
    px(d, 14, 23, STONE_D); px(d, 16, 23, STONE_D)
    # 小花
    px(d, 9, 24, C('#c04a4a')); px(d, 23, 25, C('#e8c848'))
    return img

@reg('b_training')
def _(img=None):
    """木制训练桩（草人）。"""
    img, d = new_img()
    d.ellipse([9, 27, 23, 30], fill=CA('#000000', 50))
    rect(d, 14, 8, 17, 28, WOOD_D)
    rect(d, 14, 8, 15, 28, WOOD)
    # 横臂
    rect(d, 7, 12, 24, 14, WOOD)
    rect(d, 7, 12, 24, 12, WOOD_L)
    # 草头
    d.ellipse([11, 2, 20, 11], fill=C('#c8b070'))
    d.ellipse([13, 4, 18, 9], fill=C('#d8c488'))
    px(d, 13, 5, C('#302418')); px(d, 17, 5, C('#302418'))
    # 绑草裙
    rect(d, 10, 15, 21, 21, C('#a89050'))
    for x in range(11, 21, 2):
        rect(d, x, 19, x, 23, C('#8f7838'))
    return img

@reg('b_table')
def _(img=None):
    """木餐桌：桌面+四腿+两碟炖菜。"""
    img, d = new_img()
    d.ellipse([4, 24, 28, 30], fill=CA('#000000', 50))
    # 桌腿
    rect(d, 6, 18, 8, 27, WOOD_D)
    rect(d, 23, 18, 25, 27, WOOD_D)
    # 桌面
    rect(d, 3, 10, 28, 20, WOOD)
    rect(d, 3, 10, 28, 12, WOOD_L)
    rect(d, 3, 18, 28, 20, WOOD_D)
    for y in (14, 16):
        rect(d, 4, y, 27, y, WOOD_D)
    # 餐碟
    d.ellipse([7, 12, 13, 17], fill=C('#d8c8a0'))
    d.ellipse([9, 13, 12, 16], fill=C('#c89040'))
    d.ellipse([19, 12, 25, 17], fill=C('#d8c8a0'))
    d.ellipse([21, 13, 24, 16], fill=C('#c89040'))
    return img

@reg('b_dice')
def _(img=None):
    """骰子桌：矮木桌+两枚骨色骰子（黑点）。"""
    img, d = new_img()
    d.ellipse([4, 24, 28, 30], fill=CA('#000000', 50))
    # 矮桌腿
    rect(d, 7, 20, 9, 26, WOOD_D)
    rect(d, 22, 20, 24, 26, WOOD_D)
    # 桌面
    rect(d, 4, 13, 27, 21, WOOD)
    rect(d, 4, 13, 27, 15, WOOD_L)
    rect(d, 4, 19, 27, 21, WOOD_D)
    # 木纹
    for y in (17,):
        rect(d, 5, y, 26, y, WOOD_D)
    # 骰子一枚立着、一枚躺着
    rect(d, 9, 9, 13, 13, C('#e8e0cc'))
    for x, y in [(10, 10), (12, 12)]:
        px(d, x, y, C('#302418'))
    rect(d, 18, 15, 23, 20, C('#e8e0cc'))
    px(d, 19, 16, C('#302418')); px(d, 21, 17, C('#302418')); px(d, 19, 18, C('#302418'))
    px(d, 22, 16, C('#302418')); px(d, 21, 19, C('#302418'))
    return img

@reg('b_lute')
def _(img=None):
    """琴乐架：木架斜立一把琵琶（琴身+琴颈+弦）。"""
    img, d = new_img()
    d.ellipse([5, 26, 27, 30], fill=CA('#000000', 50))
    # 木架（A 形）
    rect(d, 6, 6, 8, 27, WOOD_D)
    rect(d, 23, 6, 25, 27, WOOD_D)
    rect(d, 6, 25, 25, 27, WOOD_D)
    rect(d, 7, 6, 8, 27, WOOD)
    rect(d, 23, 6, 24, 27, WOOD)
    # 琴身（斜置的椭圆梨形）
    d.ellipse([10, 14, 24, 25], fill=C('#a5742f'))
    d.ellipse([12, 16, 22, 23], fill=C('#c89040'))
    d.ellipse([10, 14, 24, 25], outline=C('#5e4226'))
    # 音孔
    d.ellipse([16, 18, 19, 21], fill=C('#302418'))
    # 琴颈斜向上
    d.line([(21, 15), (27, 7)], fill=C('#6f4c28'), width=2)
    d.line([(21, 14), (27, 13)], fill=C('#8a6136'), width=1)
    # 弦轴
    px(d, 27, 12, C('#302418')); px(d, 26, 11, C('#302418'))
    # 琴弦
    d.line([(22, 16), (26, 13)], fill=C('#e8e0c8'), width=1)
    return img

@reg('frame_overlay')
def _(img=None):
    """蓝图虚线框。"""
    img, d = new_img()
    for x in range(0, 32, 4):
        rect(d, x, 0, x + 1, 1, CA('#f0e0a0', 220))
        rect(d, x, 30, x + 1, 31, CA('#f0e0a0', 220))
    for y in range(0, 32, 4):
        rect(d, 0, y, 1, y + 1, CA('#f0e0a0', 220))
        rect(d, 30, y, 31, y + 1, CA('#f0e0a0', 220))
    return img

@reg('f_soil')
def _(img=None):
    img, d = new_img()
    rect(d, 0, 0, 31, 31, C('#6e4f30'))
    speckle(d, R, [C('#5e4226')], 0, 0, 31, 31, 90)
    for y in range(3, 32, 7):
        rect(d, 0, y, 31, y + 1, C('#5a3e24'))
        rect(d, 0, y + 2, 31, y + 2, C('#7d5c38'))
    return img

# ---------------------------------------------------------------- 五期素材：地板
@reg('f_floor_wood')
def _(img=None):
    """木地板：横向木板拼接，钉眼点缀（浅色调，与墙体区分）。"""
    img, d = new_img()
    rect(d, 0, 0, 31, 31, C('#a8834e'))
    for y in range(0, 32, 8):
        rect(d, 0, y, 31, y + 7, C('#a8834e') if (y // 8) % 2 == 0 else C('#a07a44'))
        rect(d, 0, y + 7, 31, y + 7, C('#7a5c34'))
        # 板缝错位
        rect(d, 10 if (y // 8) % 2 == 0 else 22, y, 10 if (y // 8) % 2 == 0 else 22, y + 6, C('#8a683c'))
    speckle(d, R, [C('#b8955c'), C('#96713e')], 0, 0, 31, 31, 26)
    for x, y in ((5, 3), (18, 11), (9, 19), (24, 27)):
        px(d, x, y, C('#6e5230'))
    return img

@reg('f_floor_stone')
def _(img=None):
    """石板路：浅灰石板网格，与石墙区分（更亮更平）。"""
    img, d = new_img()
    rect(d, 0, 0, 31, 31, C('#a3a39a'))
    for row, y in enumerate(range(0, 32, 8)):
        off = 0 if row % 2 == 0 else 8
        for x in range(off, 32, 16):
            rect(d, x, y, x + 15, y + 7, C('#a3a39a') if (x + y) % 32 == 0 else C('#9c9c93'))
            rect(d, x, y, x + 15, y, C('#b0b0a6'))
            rect(d, x, y + 7, x + 15, y + 7, C('#7a7a72'))
    speckle(d, R, [C('#8a8a80'), C('#b5b5ab')], 0, 0, 31, 31, 40)
    return img

def _crop(stage, kind):
    img, d = new_img()
    g0, g1, g2 = C('#6da04a'), C('#7cb356'), C('#8fc264')
    if stage == 0:
        for x in (11, 16, 21):
            rect(d, x, 24, x, 27, g0); px(d, x, 23, g1)
    elif stage == 1:
        for x in (10, 16, 22):
            rect(d, x, 16, x + 1, 27, g0)
            px(d, x - 1, 17, g1); px(d, x + 2, 19, g1)
            px(d, x, 15, g2)
    else:
        for x in (9, 16, 23):
            rect(d, x, 10, x + 1, 27, g0)
            px(d, x - 2, 12, g1); px(d, x + 3, 14, g1); px(d, x - 1, 9, g2); px(d, x + 2, 10, g2)
            if kind == 'corn':
                rect(d, x + 2, 16, x + 3, 21, C('#e8c848'))
                px(d, x + 2, 16, C('#d8b23c'))
            else:
                rect(d, x, 22, x + 1, 26, C('#c8a878'))
    return img

for s in range(3):
    reg('crop_corn_%d' % s)(lambda img=None, s=s: _crop(s, 'corn'))
    reg('crop_cassava_%d' % s)(lambda img=None, s=s: _crop(s, 'cassava'))

# ---------------------------------------------------------------- fx
@reg('fx_flash')
def _(img=None):
    img, d = new_img()
    d.polygon([(16, 2), (19, 13), (30, 16), (19, 19), (16, 30), (13, 19), (2, 16), (13, 13)], fill=FLAME_Y)
    d.polygon([(16, 8), (18, 14), (24, 16), (18, 18), (16, 24), (14, 18), (8, 16), (14, 14)], fill=C('#ffffff'))
    return img


# ---------------------------------------------------------------- 二期新增素材
@reg('herb_bush')
def _(img=None):
    img, d = new_img()
    d.ellipse([7, 13, 25, 29], fill=C('#3c6b30'))
    d.ellipse([10, 10, 23, 23], fill=C('#4c8038'))
    speckle(d, R, [C('#2c5523')], 8, 12, 24, 28, 24)
    rng = R
    for _ in range(9):
        x, y = rng.randint(10, 23), rng.randint(12, 26)
        px(d, x, y, C('#e8e0b0'))
        px(d, x, y + 1, C('#d8c890'))
    return img

@reg('herb_bush_empty')
def _(img=None):
    img, d = new_img()
    d.ellipse([7, 13, 25, 29], fill=C('#3c6b30'))
    d.ellipse([10, 10, 23, 23], fill=C('#4c8038'))
    speckle(d, R, [C('#2c5523')], 8, 12, 24, 28, 24)
    return img

@reg('it_herbs')
def _(img=None):
    img, d = new_img()
    for i, x in enumerate((11, 15, 19)):
        rect(d, x, 16 + (i % 2) * 2, x + 2, 27, C('#5d8f3e'))
        rect(d, x, 16 + (i % 2) * 2, x, 27, C('#7cb356'))
        px(d, x + 1, 14 + (i % 2) * 2, C('#8fc264'))
    rect(d, 10, 20, 22, 22, C('#b89060'))
    rect(d, 10, 20, 22, 21, C('#c8a470'))
    return img

def _pawn_trader(body, body_d, body_l, frame=0):
    img, d = new_img()
    cx = 16
    d.ellipse([cx - 6, 25, cx + 6, 30], fill=CA('#000000', 60))
    leg_off = 2 if frame == 0 else 0
    rect(d, cx - 3, 22 - leg_off, cx - 2, 27, HAIR)
    rect(d, cx + 1, 22 - (2 - leg_off), cx + 2, 27, HAIR)
    # 长袍
    rect(d, cx - 6, 13, cx + 5, 23, body)
    rect(d, cx - 6, 13, cx + 5, 14, body_l)
    rect(d, cx - 6, 21, cx + 5, 23, body_d)
    d.polygon([(cx - 7, 23), (cx + 6, 23), (cx + 4, 27), (cx - 5, 27)], fill=body_d)
    rect(d, cx - 7, 14, cx - 6, 20, body_d)
    rect(d, cx + 5, 14, cx + 6, 20, body_d)
    d.ellipse([cx - 4, 5, cx + 3, 12], fill=SKIN)
    px(d, cx - 3, 8, SKIN_D)
    d.ellipse([cx - 4, 4, cx + 3, 8], fill=HAIR)
    # 头带
    rect(d, cx - 4, 5, cx + 3, 6, C('#c8a24a'))
    # 背篓
    rect(d, cx + 5, 12, cx + 8, 19, C('#8a6b47'))
    rect(d, cx + 5, 12, cx + 8, 13, C('#a3825c'))
    px(d, cx + 6, 11, C('#6da04a')); px(d, cx + 7, 11, C('#e8c848'))
    return img

@reg('pawn_trader_0')
def _(img=None): return _pawn_trader(C('#4a7a4a'), C('#3a6040'), C('#5d9455'), frame=0)
@reg('pawn_trader_1')
def _(img=None): return _pawn_trader(C('#4a7a4a'), C('#3a6040'), C('#5d9455'), frame=1)

@reg('fx_arrow')
def _(img=None):
    img, d = new_img()
    d.line([(6, 26), (24, 8)], fill=C('#8a6b47'), width=2)
    d.polygon([(24, 8), (27, 5), (26, 10)], fill=STONE_L)
    d.polygon([(6, 26), (3, 29), (9, 28)], fill=C('#e8e0d0')
    )
    return img

# ---------------------------------------------------------------- 三期素材：科技系统
IRON = C('#5f6a72'); IRON_L = C('#8a949c'); IRON_D = C('#42494f')
LEATHER = C('#a8763e'); LEATHER_L = C('#c89858'); LEATHER_D = C('#8a5e2e')
CLOTHW = C('#e8e2d4'); CLOTHW_D = C('#cfc8b8')

@reg('b_research')
def _(img=None):
    """制图研究台：木桌+摊开的地图+羽毛笔+烛台。"""
    img, d = new_img()
    d.ellipse([3, 25, 29, 31], fill=CA('#000000', 50))
    rect(d, 4, 12, 28, 26, WOOD_D)
    rect(d, 2, 10, 30, 14, WOOD)
    rect(d, 2, 10, 30, 11, WOOD_L)
    rect(d, 6, 25, 8, 29, WOOD_D); rect(d, 24, 25, 26, 29, WOOD_D)
    # 摊开的地图
    d.polygon([(7, 12), (19, 10), (21, 20), (9, 22)], fill=C('#e8dcc0'))
    d.polygon([(9, 13), (17, 12), (18, 18), (11, 19)], fill=C('#f0e8d0'))
    for x, y in ((12, 15), (15, 17), (13, 18)):
        px(d, x, y, C('#b07830'))
    # 羽毛笔
    for dx, dy in ((0, 0), (1, -1), (2, -2), (3, -3), (4, -4)):
        px(d, 22 + dx, 9 + dy, C('#e8e8f0'))
    px(d, 26, 4, C('#c8c8d8'))
    # 烛台
    rect(d, 24, 6, 26, 9, GOLD); px(d, 25, 4, FLAME_L); px(d, 25, 5, FLAME_Y)
    return img

@reg('b_door_stone')
def _(img=None):
    """石门：石砌窄框+亮木门板+金色门把（对齐木门风格，一眼读出“门”）。"""
    img, d = new_img()
    rect(d, 0, 0, 31, 31, STONE)
    rect(d, 0, 0, 31, 1, STONE_L)
    # 窄石框：砖缝勾出框缘，不全格填满石纹
    rect(d, 3, 0, 4, 31, STONE_D)
    rect(d, 27, 0, 28, 31, STONE_D)
    rect(d, 0, 4, 31, 5, STONE_D)
    rect(d, 0, 13, 2, 14, STONE_D)
    rect(d, 29, 19, 31, 20, STONE_D)
    speckle(d, R, [ROCKF_D], 0, 0, 3, 4, 4)
    speckle(d, R, [ROCKF_D], 28, 6, 31, 30, 4)
    # 亮木门板
    rect(d, 5, 2, 26, 30, C('#a3824f'))
    rect(d, 5, 2, 26, 3, C('#b8935c'))
    rect(d, 8, 5, 23, 27, C('#8f6c3e'))
    for y in range(7, 26, 6):
        rect(d, 9, y, 22, y + 1, C('#6b4f2a'))
    # 金色门把
    d.ellipse([20, 15, 23, 18], fill=GOLD)
    px(d, 21, 16, GOLD_L)
    return img

@reg('b_brazier')
def _(img=None):
    """石制火盆：三足鼎立+炭火+大团火苗（与篝火相当）。"""
    img, d = new_img()
    d.ellipse([5, 24, 27, 31], fill=CA('#000000', 55))
    rect(d, 9, 12, 23, 16, STONE)
    rect(d, 9, 12, 23, 13, STONE_L)
    rect(d, 10, 16, 22, 18, STONE_D)
    # 三足
    rect(d, 10, 18, 12, 27, STONE_D)
    rect(d, 15, 18, 17, 29, STONE_D)
    rect(d, 20, 18, 22, 27, STONE_D)
    # 炭火
    for cx, cy in ((12, 13), (16, 12), (20, 14)):
        d.ellipse([cx, cy, cx + 4, cy + 3], fill=C('#3a3020'))
    px(d, 13, 14, FLAME); px(d, 20, 15, FLAME_L)
    # 火苗（放大到与篝火相当：12宽×12高，三层）
    d.polygon([(15, 1), (21, 9), (19, 13), (12, 13), (9, 9)], fill=FLAME)
    d.polygon([(15, 4), (18, 10), (15, 13), (12, 10)], fill=FLAME_L)
    d.polygon([(15, 7), (17, 10), (15, 13), (13, 10)], fill=FLAME_Y)
    return img

@reg('b_trap')
def _(img=None):
    """陷阱：深坑+翻开的浅色木盖板+亮金属尖刺（高对比，一眼可见）。"""
    img, d = new_img()
    # 深坑（比泥土深两档）
    d.ellipse([5, 9, 27, 29], fill=DIRT_D)
    d.ellipse([7, 11, 25, 27], fill=C('#3a2c1c'))
    d.ellipse([9, 13, 23, 25], fill=C('#221812'))
    # 翻开的浅色木盖板（右上斜搭）
    d.polygon([(19, 3), (30, 7), (28, 16), (18, 12)], fill=C('#c8a470'))
    d.polygon([(20, 5), (28, 8), (27, 13), (20, 11)], fill=C('#dcbc88'))
    for x, y in ((22, 7), (25, 9), (23, 10), (26, 13), (21, 9)):
        px(d, x, y, C('#a8865a'))
    # 铰链
    rect(d, 18, 11, 20, 13, IRON_D)
    # 亮金属尖刺
    for sx in (11, 15, 19):
        d.polygon([(sx, 13), (sx + 2, 13), (sx + 1, 7)], fill=IRON_L)
        d.polygon([(sx + 1, 13), (sx + 2, 13), (sx + 1, 9)], fill=C('#e8f0f8'))
    # 边缘枯枝
    rect(d, 4, 27, 9, 28, WOOD_D)
    return img

@reg('b_smoker')
def _(img=None):
    """熏制台：木架+挂钩熏肉+青烟。"""
    img, d = new_img()
    d.ellipse([4, 26, 28, 31], fill=CA('#000000', 50))
    # 支架
    rect(d, 5, 8, 7, 28, WOOD_D)
    rect(d, 25, 8, 27, 28, WOOD_D)
    rect(d, 4, 8, 28, 10, WOOD)
    rect(d, 4, 8, 28, 9, WOOD_L)
    # 熏炉底
    rect(d, 10, 22, 22, 27, STONE_D)
    rect(d, 11, 23, 21, 25, C('#302418'))
    px(d, 13, 24, FLAME); px(d, 18, 24, FLAME_L)
    # 悬挂熏肉
    for x in (11, 16, 21):
        rect(d, x, 11, x + 1, 13, C('#4a3524'))
        d.ellipse([x - 1, 13, x + 3, 20], fill=C('#8a4a30'))
        rect(d, x, 14, x + 1, 19, C('#9c5a38'))
    # 青烟
    for cx, cy in ((13, 3), (18, 2), (22, 4)):
        d.ellipse([cx, cy, cx + 3, cy + 3], fill=CA('#c8c8c0', 130))
    return img

@reg('b_tannery')
def _(img=None):
    """制皮架：木框绷着兽皮+刮皮刀。"""
    img, d = new_img()
    d.ellipse([4, 26, 28, 31], fill=CA('#000000', 50))
    # 立柱横梁
    rect(d, 5, 6, 7, 28, WOOD_D)
    rect(d, 24, 6, 26, 28, WOOD_D)
    rect(d, 4, 5, 27, 8, WOOD)
    rect(d, 4, 5, 27, 6, WOOD_L)
    # 绷紧的兽皮
    d.polygon([(8, 8), (23, 8), (25, 18), (16, 26), (6, 17)], fill=C('#b89060'))
    d.polygon([(10, 11), (21, 11), (22, 17), (16, 22), (9, 16)], fill=C('#c8a470'))
    # 绑绳
    for x in (8, 16, 23):
        px(d, x, 6, C('#8a6b2a')); px(d, x, 7, C('#8a6b2a'))
    # 刮皮刀
    rect(d, 27, 18, 29, 19, IRON_L)
    rect(d, 28, 19, 29, 22, WOOD_D)
    return img

@reg('b_apothecary')
def _(img=None):
    """药剂台：小桌+研钵+药瓶+干草药。"""
    img, d = new_img()
    d.ellipse([3, 25, 29, 31], fill=CA('#000000', 50))
    rect(d, 3, 12, 29, 26, WOOD_D)
    rect(d, 2, 10, 30, 14, C('#a3825c'))
    rect(d, 2, 10, 30, 11, C('#b8935c'))
    rect(d, 6, 25, 8, 29, WOOD_D); rect(d, 24, 25, 26, 29, WOOD_D)
    # 研钵
    d.ellipse([6, 14, 14, 20], fill=C('#8f8f86'))
    d.ellipse([8, 15, 12, 18], fill=C('#5f5f57'))
    rect(d, 12, 10, 13, 14, WOOD_D)
    # 药瓶
    rect(d, 18, 12, 21, 19, C('#7a9a6a'))
    rect(d, 19, 10, 20, 12, STONE_D)
    rect(d, 23, 13, 25, 19, C('#a88a9a'))
    px(d, 19, 14, C('#4a7a4a'))
    # 干草束
    for x in (10, 12, 14):
        px(d, x, 8, C('#8fc264')); px(d, x, 9, C('#6da04a'))
    return img

@reg('b_forge')
def _(img=None):
    """锻炉：石砌炉膛+火焰+铁砧。"""
    img, d = new_img()
    d.ellipse([2, 26, 30, 31], fill=CA('#000000', 55))
    # 炉体
    rect(d, 3, 6, 17, 27, STONE_D)
    rect(d, 3, 6, 17, 8, STONE)
    rect(d, 5, 10, 15, 22, C('#302418'))
    # 炉火
    d.polygon([(10, 14), (14, 20), (12, 25), (7, 22), (6, 17)], fill=FLAME)
    d.polygon([(10, 17), (12, 21), (10, 24), (8, 21)], fill=FLAME_L)
    px(d, 10, 20, FLAME_Y)
    # 烟囱
    rect(d, 8, 2, 12, 6, STONE_D)
    # 铁砧
    rect(d, 21, 16, 28, 18, IRON)
    rect(d, 22, 18, 27, 20, IRON_D)
    rect(d, 23, 20, 26, 26, IRON_D)
    rect(d, 21, 16, 24, 16, IRON_L)
    # 铁块
    d.ellipse([25, 12, 28, 15], fill=IRON_L)
    return img

@reg('b_watchtower')
def _(img=None):
    """瞭望塔：石基+木塔身+顶台栏杆+塔顶火盆（征召的殖民者可登塔）。"""
    img, d = new_img()
    d.ellipse([3, 26, 29, 31], fill=CA('#000000', 60))
    # 石基
    rect(d, 5, 22, 27, 29, STONE_D)
    rect(d, 5, 22, 27, 23, STONE)
    for x in (8, 14, 20, 26):
        px(d, x, 25, STONE); px(d, x, 27, STONE)
    # 塔身四柱
    rect(d, 6, 4, 8, 22, WOOD_D)
    rect(d, 24, 4, 26, 22, WOOD_D)
    # 斜撑
    d.line([(9, 21), (13, 15)], fill=WOOD_D, width=2)
    d.line([(23, 21), (19, 15)], fill=WOOD_D, width=2)
    # 中层横板
    rect(d, 5, 14, 27, 17, WOOD)
    rect(d, 5, 14, 27, 15, WOOD_L)
    # 顶台
    rect(d, 3, 8, 29, 11, WOOD_D)
    rect(d, 3, 8, 29, 9, WOOD)
    # 栏杆
    for x in (3, 15, 27):
        rect(d, x, 5, x + 2, 8, WOOD_D)
    rect(d, 3, 6, 29, 7, WOOD_L)
    # 塔顶火盆
    rect(d, 13, 9, 19, 11, STONE_D)
    d.polygon([(16, 1), (20, 6), (18, 10), (14, 10), (12, 5)], fill=FLAME)
    d.polygon([(16, 4), (18, 8), (16, 10), (14, 8)], fill=FLAME_L)
    px(d, 16, 7, FLAME_Y)
    return img

@reg('b_beacon')
def _(img=None):
    """帝国信标：石台柴堆+熊熊狼烟+金色鹰旗（终局建筑）。"""
    img, d = new_img()
    d.ellipse([2, 26, 30, 31], fill=CA('#000000', 60))
    # 石台
    rect(d, 3, 20, 29, 29, STONE_D)
    rect(d, 3, 20, 29, 21, STONE)
    rect(d, 6, 23, 26, 26, C('#3a3020'))
    # 柴堆
    rect(d, 8, 15, 24, 24, WOOD_D)
    rect(d, 6, 16, 26, 18, WOOD)
    for x in (9, 15, 21):
        rect(d, x, 12, x + 2, 15, WOOD_D)
    # 大火焰
    d.polygon([(16, 0), (23, 8), (20, 13), (12, 13), (9, 7)], fill=FLAME)
    d.polygon([(16, 4), (20, 10), (16, 13), (12, 10)], fill=FLAME_L)
    d.polygon([(16, 8), (18, 12), (16, 13), (14, 12)], fill=FLAME_Y)
    # 金色鹰旗
    rect(d, 26, 1, 27, 19, WOOD_D)
    d.polygon([(27, 2), (31, 4), (27, 8)], fill=GOLD)
    px(d, 27, 3, GOLD_L)
    # 火星
    for x, y in ((7, 3), (25, 6), (12, 1)):
        px(d, x, y, CA('#f8c860', 220))
    return img

@reg('it_smoked_meat')
def _(img=None):
    """熏肉：挂绳+三条长条深熏肉（与生肉块构图区分）。"""
    img, d = new_img()
    d.line([(5, 6), (26, 6)], fill=C('#8a6b2a'), width=2)
    for i, x in enumerate((9, 15, 21)):
        y0 = 9 + (i % 2) * 2
        px(d, x + 1, y0 - 1, C('#a8863a'))
        rect(d, x, y0, x + 3, y0 + 14, C('#7a3e28'))
        rect(d, x, y0, x + 3, y0 + 1, C('#94462c'))
        rect(d, x + 3, y0, x + 3, y0 + 14, C('#5e2e1e'))
        px(d, x + 1, y0 + 5, C('#4a2418'))
        px(d, x + 2, y0 + 10, C('#4a2418'))
        px(d, x, y0 + 8, C('#8a5232'))
    return img

@reg('it_leather')
def _(img=None):
    img, d = new_img()
    d.polygon([(9, 13), (23, 12), (26, 22), (17, 27), (8, 23)], fill=LEATHER)
    d.polygon([(11, 15), (21, 14), (23, 21), (17, 24), (11, 20)], fill=LEATHER_L)
    rect(d, 13, 21, 15, 25, LEATHER_D)
    speckle(d, R, [LEATHER_D], 11, 14, 23, 24, 8)
    return img

@reg('it_cloth')
def _(img=None):
    img, d = new_img()
    rect(d, 7, 14, 25, 25, CLOTHW)
    rect(d, 7, 14, 25, 16, C('#f4f0e4'))
    rect(d, 7, 23, 25, 25, CLOTHW_D)
    for y in (17, 19, 21):
        rect(d, 8, y, 24, y, CLOTHW_D)
    rect(d, 6, 16, 8, 26, C('#b8a890'))
    return img

@reg('it_medicine')
def _(img=None):
    img, d = new_img()
    rect(d, 11, 10, 20, 26, C('#7a9a6a'))
    rect(d, 11, 10, 12, 26, C('#8fae7e'))
    rect(d, 13, 7, 18, 10, STONE_D)
    rect(d, 12, 16, 19, 18, C('#e8dcc0'))
    px(d, 14, 18, C('#8a2020')); px(d, 16, 18, C('#8a2020'))
    d.ellipse([10, 24, 22, 28], fill=CA('#000000', 40))
    return img

@reg('it_iron')
def _(img=None):
    img, d = new_img()
    for cx, cy, r in ((13, 24, 4), (20, 25, 3), (17, 19, 3)):
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=IRON)
    px(d, 12, 22, IRON_L); px(d, 18, 18, IRON_L); px(d, 21, 24, IRON_L)
    px(d, 14, 25, IRON_D); px(d, 19, 26, IRON_D)
    return img

@reg('it_tobacco')
def _(img=None):
    img, d = new_img()
    for i, y in enumerate((10, 15, 20)):
        rect(d, 8 + i, y, 22 - i, y + 3, C('#7d8a40'))
        rect(d, 8 + i, y, 9 + i, y + 3, C('#8f9c4e'))
        rect(d, 7 + i, y + 1, 8 + i, y + 2, C('#6a7636'))
    rect(d, 14, 6, 17, 26, C('#5a4a28'))
    px(d, 12, 24, C('#a89454')); px(d, 20, 22, C('#a89454'))
    return img

def _weapon_crossbow():
    img, d = new_img()
    # 弓臂
    rect(d, 4, 10, 6, 12, WOOD_D); px(d, 3, 9, WOOD)
    rect(d, 25, 10, 27, 12, WOOD_D); px(d, 28, 9, WOOD)
    rect(d, 5, 9, 26, 10, WOOD)
    # 弦
    d.line([(4, 11), (16, 16)], fill=C('#e8e0d0'))
    d.line([(27, 11), (16, 16)], fill=C('#e8e0d0'))
    # 箭
    rect(d, 10, 14, 22, 15, WOOD_D)
    px(d, 23, 14, STONE_L); px(d, 24, 14, STONE_L)
    # 滑轨+扳机
    rect(d, 14, 15, 17, 27, WOOD)
    rect(d, 14, 15, 15, 27, WOOD_L)
    rect(d, 13, 22, 18, 24, IRON_D)
    return img

@reg('w_crossbow')
def _(img=None): return _weapon_crossbow()

@reg('boulder_iron')
def _(img=None):
    """铁矿石巨石：更深底色+成片铁蓝斑纹+锈点（与普通巨石明显区分）。"""
    img, d = new_img()
    d.ellipse([5, 12, 27, 30], fill=C('#585850'))
    d.ellipse([9, 8, 24, 24], fill=C('#6a6a60'))
    speckle(d, R, [C('#4a4a42')], 6, 10, 26, 29, 40)
    rect(d, 12, 16, 20, 17, C('#4a4a42'))
    # 成片铁蓝斑纹（大块椭圆簇）
    for cx, cy, r in ((12, 14, 3), (20, 12, 2), (17, 20, 3), (10, 20, 2), (22, 19, 2)):
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=IRON)
    px(d, 12, 13, IRON_L); px(d, 18, 10, IRON_L)
    px(d, 17, 20, IRON_L); px(d, 21, 18, IRON_L)
    # 锈橙点缀
    px(d, 14, 18, C('#a86a3a')); px(d, 19, 15, C('#a86a3a'))
    return img

def _crop_new(stage, kind):
    img, d = new_img()
    g0, g1, g2 = C('#6da04a'), C('#7cb356'), C('#8fc264')
    if kind == 'tobacco':
        if stage == 0:
            for x in (11, 16, 21):
                rect(d, x, 24, x, 27, g0); px(d, x, 23, g1)
        elif stage == 1:
            for x in (10, 16, 22):
                rect(d, x - 1, 14, x + 1, 27, g0)
                rect(d, x - 3, 15, x - 2, 18, g1)
                rect(d, x + 2, 17, x + 3, 20, g1)
                px(d, x, 13, g2)
        else:
            for x in (9, 16, 23):
                rect(d, x - 1, 8, x + 1, 27, g0)
                rect(d, x - 4, 10, x - 2, 16, C('#7d8a40'))
                rect(d, x + 2, 12, x + 3, 18, C('#7d8a40'))
                px(d, x, 6, C('#e8e0b0')); px(d, x, 7, C('#d8c890'))
            rect(d, 15, 4, 17, 9, C('#8a6b3a'))
    elif kind == 'sweet_potato':
        if stage == 0:
            for x in (12, 17, 22):
                rect(d, x, 24, x, 27, g0); px(d, x, 23, g1)
        elif stage == 1:
            for x in (10, 16, 22):
                rect(d, x, 19, x + 1, 27, g0)
                px(d, x - 1, 20, g1); px(d, x + 2, 21, g1)
                px(d, x, 18, g2)
        else:
            # 成熟：藤叶 + 露出土面的橙红红薯
            for x in (10, 16, 22):
                rect(d, x, 14, x + 1, 27, g0)
                px(d, x - 2, 16, g1); px(d, x + 3, 17, g1)
                px(d, x, 12, g2)
            d.ellipse([8, 24, 15, 29], fill=C('#c07840'))
            d.ellipse([17, 25, 24, 30], fill=C('#d08a4a'))
            px(d, 11, 26, C('#a05a2a')); px(d, 20, 27, C('#a05a2a'))
    else:  # cotton
        if stage == 0:
            for x in (11, 16, 21):
                rect(d, x, 24, x, 27, g0); px(d, x, 23, g1)
        elif stage == 1:
            for x in (10, 16, 22):
                rect(d, x, 16, x + 1, 27, g0)
                px(d, x - 1, 17, g1); px(d, x + 2, 19, g1)
                px(d, x, 15, g2)
        else:
            for x in (9, 16, 23):
                rect(d, x, 10, x + 1, 27, g0)
                px(d, x - 2, 12, g1); px(d, x + 3, 14, g1)
                d.ellipse([x - 2, 7, x + 3, 11], fill=CLOTHW)
                px(d, x, 9, C('#c8c0a8'))
    return img

for s in range(3):
    reg('crop_tobacco_%d' % s)(lambda img=None, s=s: _crop_new(s, 'tobacco'))
    reg('crop_cotton_%d' % s)(lambda img=None, s=s: _crop_new(s, 'cotton'))
    reg('crop_sweet_potato_%d' % s)(lambda img=None, s=s: _crop_new(s, 'sweet_potato'))

# ---------------------------------------------------------------- 四期素材：季节/畜牧/渔猎
@reg('turkey')
def _(img=None):
    """火鸡：褐色圆身+尾羽扇形+红肉垂，俯视风格与鹿/猪一致。"""
    img, d = new_img()
    d.ellipse([8, 21, 24, 28], fill=CA('#000000', 50))
    # 尾羽（扇形，右后方）
    for i, c in enumerate((C('#8a5a3a'), C('#a8724a'), C('#8a5a3a'), C('#a8724a'))):
        d.ellipse([16 + i * 2, 8 + i, 24 + i * 2, 16 + i], fill=c)
    d.ellipse([19, 10, 26, 15], fill=C('#b8834f'))
    # 身体
    d.ellipse([7, 12, 21, 24], fill=C('#7a5236'))
    rect(d, 7, 12, 21, 15, C('#8a6042'))
    px(d, 12, 18, C('#5e3c26')); px(d, 15, 20, C('#5e3c26'))
    # 头颈（前方伸出）
    d.ellipse([4, 10, 10, 16], fill=C('#6b4630'))
    rect(d, 3, 13, 8, 18, C('#6b4630'))
    d.ellipse([2, 12, 6, 17], fill=C('#c8606a'))
    px(d, 4, 14, C('#301818'))
    # 腿
    rect(d, 10, 24, 11, 28, C('#c89040')); rect(d, 16, 24, 17, 28, C('#c89040'))
    return img

@reg('it_fish')
def _(img=None):
    img, d = new_img()
    d.ellipse([8, 18, 22, 26], fill=C('#6f9aa8'))
    rect(d, 8, 18, 22, 20, C('#8fb4c0'))
    d.polygon([(22, 22), (28, 17), (28, 27)], fill=C('#5e8896'))
    px(d, 11, 21, C('#201818')); px(d, 12, 21, C('#e8e8f0'))
    px(d, 14, 22, C('#5e8896')); px(d, 17, 23, C('#5e8896'))
    rect(d, 14, 18, 16, 19, C('#4a6a76'))
    return img

@reg('it_egg')
def _(img=None):
    img, d = new_img()
    d.ellipse([4, 22, 28, 30], fill=CA('#000000', 40))
    d.ellipse([11, 12, 20, 27], fill=C('#e8dcc0'))
    d.ellipse([12, 13, 17, 20], fill=C('#f4ecd8'))
    px(d, 17, 22, C('#d8c8a0')); px(d, 14, 24, C('#d8c8a0')); px(d, 18, 25, C('#d8c8a0'))
    return img

@reg('fx_fire')
def _(img=None):
    """燃烧树覆盖层：三层火舌+内焰+飘火星（半透明外围便于叠在树上）。"""
    img, d = new_img()
    d.polygon([(16, 1), (24, 12), (20, 18), (12, 18), (8, 12)], fill=CA('#e87020', 210))
    d.polygon([(16, 5), (21, 13), (16, 17), (11, 13)], fill=CA('#f8a030', 230))
    d.polygon([(16, 9), (18, 14), (16, 16), (14, 14)], fill=CA('#f8e8a0', 240))
    # 底部炭圈
    d.ellipse([8, 20, 24, 28], fill=CA('#3a2418', 170))
    for x, y in ((11, 24), (16, 23), (20, 25), (13, 26)):
        px(d, x, y, CA('#f8c860', 200))
    # 飘火星
    for x, y in ((8, 4), (25, 7), (20, 2), (6, 9), (27, 3)):
        px(d, x, y, CA('#f8c860', 200))
    return img

# ---------------------------------------------------------------- Phase 4 收尾：12 种专属图块
# 原先 5 种护甲借用布/皮/铁块、surgery_table 借餐桌、sandbags 借木墙、
# stakes/caltrops 借陷阱、arrow_slit 借石墙、rotten 借兽皮、relic 借黄金，
# 玩家在视觉上完全无法区分。这里为它们各画一张独立图块。

@reg('it_work_clothes')
def _(img=None):
    img, d = new_img()
    # 亚麻工装：土黄短褂 + 两条袖
    rect(d, 10, 11, 21, 25, C('#c8b48a'))
    rect(d, 10, 11, 13, 25, C('#d8c69e'))
    rect(d, 7, 12, 10, 18, C('#b8a074')); rect(d, 21, 12, 24, 18, C('#b8a074'))
    rect(d, 14, 11, 18, 14, C('#a89468'))          # 领口
    for y in (17, 20, 23):
        rect(d, 11, y, 20, y, C('#a89468'))         # 布纹
    px(d, 12, 26, C('#8a7850')); px(d, 19, 26, C('#8a7850'))
    return img

@reg('it_leather_coat')
def _(img=None):
    img, d = new_img()
    # 熟皮外衣：深褐翻领长衣
    d.polygon([(9, 11), (22, 11), (24, 26), (7, 26)], fill=LEATHER_D)
    d.polygon([(11, 13), (20, 13), (21, 24), (10, 24)], fill=LEATHER)
    rect(d, 14, 12, 17, 24, C('#5f4322'))            # 门襟
    d.polygon([(11, 11), (16, 15), (13, 16)], fill=LEATHER_L)
    d.polygon([(20, 11), (16, 15), (19, 16)], fill=LEATHER_L)
    for y in (18, 21):
        px(d, 13, y, C('#e8d8a0'))
    return img

@reg('it_leather_armor')
def _(img=None):
    img, d = new_img()
    # 皮甲：多层硬皮与铆钉
    d.polygon([(8, 12), (23, 12), (24, 25), (7, 25)], fill=LEATHER)
    for i, y in enumerate(range(14, 25, 3)):
        rect(d, 8 + (i % 2), y, 23 - (i % 2), y + 2, LEATHER_D)
    for x in (10, 14, 18, 22):
        px(d, x, 13, IRON_L); px(d, x, 23, IRON_L)
    rect(d, 15, 12, 17, 25, C('#7a5226'))
    return img

@reg('it_iron_breastplate')
def _(img=None):
    img, d = new_img()
    # 西班牙铁胸甲：亮银高光 + 中脊
    d.polygon([(8, 11), (23, 11), (25, 25), (6, 25)], fill=IRON)
    d.polygon([(10, 13), (21, 13), (22, 23), (9, 23)], fill=IRON_L)
    rect(d, 15, 12, 17, 25, IRON_D)                  # 中脊
    rect(d, 9, 10, 22, 12, IRON_D)                   # 护颈
    rect(d, 7, 20, 24, 22, IRON_D)                   # 腰箍
    px(d, 12, 15, C('#e8eef2')); px(d, 19, 16, C('#e8eef2'))
    return img

@reg('it_morion')
def _(img=None):
    img, d = new_img()
    # 莫里翁钢盔：高脊 + 宽檐
    d.ellipse([10, 9, 21, 20], fill=IRON)
    d.ellipse([12, 11, 17, 16], fill=IRON_L)
    rect(d, 15, 8, 17, 18, IRON_D)                   # 高脊
    d.polygon([(4, 20), (27, 20), (24, 24), (7, 24)], fill=IRON_D)  # 帽檐
    d.polygon([(7, 22), (24, 22), (22, 23), (9, 23)], fill=IRON_L)
    return img

@reg('b_surgery_table')
def _(img=None):
    img, d = new_img()
    # 外科手术台：木台 + 白布 + 器械
    rect(d, 3, 16, 28, 24, WOOD)
    rect(d, 3, 16, 28, 18, WOOD_L)
    rect(d, 5, 18, 26, 23, C('#eef0ea'))             # 白布
    rect(d, 4, 24, 6, 29, WOOD_D); rect(d, 26, 24, 28, 29, WOOD_D)
    # 器械盘
    rect(d, 20, 12, 28, 15, STONE_L)
    px(d, 22, 10, C('#c8d0d8')); px(d, 24, 9, C('#c8d0d8'))
    rect(d, 25, 11, 26, 14, C('#9aa4ae'))
    # 血渍
    px(d, 11, 21, CA('#8a2020', 180)); px(d, 13, 22, CA('#8a2020', 150))
    return img

@reg('b_sandbags')
def _(img=None):
    img, d = new_img()
    # 沙袋：两层错缝麻袋
    for i, x in enumerate(range(2, 27, 8)):
        d.ellipse([x, 17, x + 8, 25], fill=C('#c8b088'))
        d.ellipse([x + 1, 18, x + 7, 23], fill=C('#d8c39a'))
        px(d, x + 4, 20, C('#a8946a'))
    for i, x in enumerate(range(6, 24, 8)):
        d.ellipse([x, 10, x + 8, 18], fill=C('#c8b088'))
        d.ellipse([x + 1, 11, x + 7, 16], fill=C('#d8c39a'))
        px(d, x + 4, 13, C('#a8946a'))
    rect(d, 2, 24, 30, 26, CA('#000000', 60))
    return img

@reg('b_stakes')
def _(img=None):
    img, d = new_img()
    # 木拒马：交叉削尖木桩
    for x0, x1 in ((4, 12), (12, 20), (20, 28)):
        d.line([(x0, 27), (x1, 6)], fill=WOOD_D, width=3)
        d.polygon([(x1 - 2, 8), (x1 + 2, 8), (x1, 2)], fill=C('#d8c8a8'))
        d.line([(x0 + 2, 8), (x1 - 2, 15)], fill=WOOD, width=1)
    rect(d, 2, 26, 29, 28, CA('#000000', 60))
    return img

@reg('b_arrow_slit')
def _(img=None):
    img, d = new_img()
    # 射箭孔墙：石砌墙体 + 十字射击孔
    rect(d, 1, 2, 30, 29, STONE)
    for y in range(5, 29, 6):
        rect(d, 2, y, 29, y + 1, STONE_D)
    for x in range(6, 29, 8):
        rect(d, x, 2, x + 1, 29, STONE_D)
    rect(d, 13, 10, 18, 21, C('#12100c'))            # 竖缝
    rect(d, 9, 14, 22, 17, C('#12100c'))             # 横缝
    rect(d, 9, 13, 22, 14, STONE_L)
    return img

@reg('b_caltrops')
def _(img=None):
    img, d = new_img()
    # 尖桩阵：散布铁刺
    for cx, cy in ((8, 12), (18, 10), (13, 19), (22, 21), (6, 23), (25, 15)):
        d.polygon([(cx - 3, cy + 3), (cx + 3, cy + 3), (cx, cy - 4)], fill=C('#9aa4ae'))
        d.polygon([(cx - 1, cy + 2), (cx + 1, cy + 2), (cx, cy - 2)], fill=C('#c8d0d8'))
        px(d, cx, cy + 3, IRON_D)
    rect(d, 2, 26, 29, 28, CA('#000000', 60))
    return img

@reg('it_rotten')
def _(img=None):
    img, d = new_img()
    # 腐坏食物：发黑的肉块 + 霉斑 + 苍蝇
    d.polygon([(8, 16), (23, 14), (26, 24), (11, 26)], fill=C('#5a5a3a'))
    d.polygon([(11, 18), (21, 17), (23, 23), (13, 24)], fill=C('#6e7a44'))
    for x, y in ((13, 20), (18, 19), (21, 22), (15, 23)):
        px(d, x, y, C('#9ab060'))
    px(d, 17, 20, C('#3a3a24')); px(d, 12, 22, C('#3a3a24'))
    px(d, 8, 8, C('#2a2a2a')); px(d, 24, 7, C('#2a2a2a'))   # 苍蝇
    return img

@reg('b_flower_bed')
def _(img=None):
    img, d = new_img()
    # 木花池 + 三色花
    rect(d, 5, 20, 26, 27, WOOD_D)
    rect(d, 6, 19, 25, 24, WOOD)
    rect(d, 7, 20, 24, 23, DIRT_D)
    for i, col in enumerate([C('#d84a6a'), C('#e8c84a'), C('#8a5ad8'), C('#e8e8f0')]):
        fx = 9 + i * 4
        d.line([(fx, 21), (fx, 16)], fill=C('#3f6b2a'))
        px(d, fx, 15, col)
        px(d, fx - 1, 16, col)
        px(d, fx + 1, 16, col)
        px(d, fx, 17, col)
    rect(d, 4, 27, 27, 28, C('#6f4c28'))
    return img

@reg('b_totem')
def _(img=None):
    img, d = new_img()
    # 图腾柱：木身 + 彩绘脸
    rect(d, 12, 6, 19, 27, WOOD)
    rect(d, 12, 6, 19, 8, OCHRE)
    # 羽冠
    d.polygon([(10, 6), (13, 1), (16, 6)], fill=C('#c04a4a'))
    d.polygon([(16, 6), (19, 1), (22, 6)], fill=C('#4a8ac0'))
    # 脸
    px(d, 14, 11, C('#2a2a1a')); px(d, 17, 11, C('#2a2a1a'))
    rect(d, 14, 14, 17, 15, C('#2a2a1a'))
    rect(d, 13, 17, 18, 18, C('#8a3030'))
    # 翅膀与底座
    d.polygon([(12, 20), (7, 17), (11, 23)], fill=C('#d8b23c'))
    d.polygon([(19, 20), (24, 17), (20, 23)], fill=C('#d8b23c'))
    rect(d, 10, 27, 21, 29, C('#6f4c28'))
    return img

@reg('b_fountain')
def _(img=None):
    img, d = new_img()
    # 石砌水池
    d.ellipse([4, 16, 27, 29], fill=STONE)
    d.ellipse([6, 18, 25, 27], fill=STONE_D)
    d.ellipse([7, 19, 24, 26], fill=WATER)
    d.ellipse([9, 20, 22, 24], fill=WATER_L)
    # 中央喷口
    rect(d, 14, 10, 17, 20, STONE_L)
    rect(d, 13, 9, 18, 11, STONE)
    # 水花
    for dx, dy in ((13, 8), (18, 8), (15, 6), (16, 5), (12, 10), (19, 10)):
        px(d, dx, dy, WSPARK)
    px(d, 15, 12, WSPARK); px(d, 16, 13, WSPARK)
    return img

@reg('it_sweet_potato')
def _(img=None):
    img, d = new_img()
    # 红薯：橙红块茎 + 芽眼
    d.ellipse([7, 12, 25, 28], fill=C('#b06030'))
    d.ellipse([9, 13, 23, 26], fill=C('#d08040'))
    d.ellipse([11, 15, 20, 23], fill=C('#e09a58'))
    px(d, 14, 17, C('#8a4a20')); px(d, 18, 20, C('#8a4a20'))
    px(d, 12, 21, C('#8a4a20'))
    # 蒂
    rect(d, 15, 10, 17, 13, C('#6f8a3a'))
    return img

@reg('it_corn_bread')
def _(img=None):
    img, d = new_img()
    # 玉米饼：金黄圆饼 + 焦痕
    d.ellipse([6, 14, 26, 28], fill=C('#9a6a2c'))
    d.ellipse([8, 12, 24, 24], fill=C('#d8a04a'))
    d.ellipse([10, 14, 22, 22], fill=C('#e8c060'))
    for x, y in ((12, 18), (16, 16), (20, 18), (14, 20), (18, 21)):
        px(d, x, y, C('#a06a28'))
    px(d, 15, 15, C('#f0d488'))
    return img

@reg('it_fish_soup')
def _(img=None):
    img, d = new_img()
    # 碗 + 汤 + 鱼肉与蒸汽
    d.ellipse([5, 16, 27, 29], fill=C('#8a6b47'))
    d.ellipse([7, 15, 25, 25], fill=C('#c8a470'))
    d.ellipse([8, 16, 24, 23], fill=C('#d8c060'))
    d.ellipse([9, 17, 23, 21], fill=C('#e8d888'))
    # 鱼肉块
    d.ellipse([11, 17, 19, 21], fill=C('#8fb4c0'))
    d.polygon([(17, 17), (22, 15), (22, 22)], fill=C('#6f9aa8'))
    # 葱花
    px(d, 10, 18, C('#6da04a')); px(d, 20, 20, C('#6da04a')); px(d, 13, 20, C('#6da04a'))
    # 蒸汽
    px(d, 12, 12, CA('#ffffff', 120)); px(d, 15, 10, CA('#ffffff', 120)); px(d, 19, 12, CA('#ffffff', 120))
    return img

@reg('b_rug')
def _(img=None):
    img, d = new_img()
    # 编织地毯：椭圆彩条 + 流苏
    d.ellipse([3, 12, 28, 29], fill=C('#8a4a5a'))
    d.ellipse([5, 14, 26, 27], fill=C('#c07a4a'))
    d.ellipse([7, 16, 24, 25], fill=C('#d8b060'))
    for i, col in enumerate([C('#a85060'), C('#4a7a8a'), C('#a85060')]):
        y = 17 + i * 3
        d.line([(8, y), (23, y)], fill=col)
    for x in range(5, 27, 3):
        px(d, x, 29, C('#e8d8a0')); px(d, x + 1, 30, C('#e8d8a0'))
    return img

@reg('b_banner')
def _(img=None):
    img, d = new_img()
    # 木杆 + 布幡（部落纹样）
    rect(d, 6, 4, 8, 29, WOOD_D)
    rect(d, 7, 5, 8, 28, WOOD)
    d.polygon([(9, 6), (26, 9), (26, 21), (9, 24)], fill=C('#a8483a'))
    d.polygon([(10, 8), (24, 10), (24, 19), (10, 22)], fill=C('#c8684a'))
    # 纹样
    d.polygon([(15, 11), (19, 15), (15, 19), (11, 15)], fill=C('#e8d8a0'))
    px(d, 15, 13, C('#5a3a2a')); px(d, 15, 16, C('#5a3a2a'))
    return img

@reg('b_bake_oven')
def _(img=None):
    img, d = new_img()
    # 石砌圆顶烤炉 + 炉口火光
    rect(d, 5, 22, 27, 29, STONE_D)
    rect(d, 6, 21, 26, 25, STONE)
    d.ellipse([7, 8, 25, 24], fill=STONE)
    d.ellipse([9, 10, 23, 22], fill=STONE_L)
    # 砖缝
    for y in (13, 17, 21):
        px(d, 10, y, STONE_D); px(d, 16, y, STONE_D); px(d, 21, y, STONE_D)
    # 炉口
    d.ellipse([12, 19, 20, 27], fill=C('#2a1a10'))
    d.ellipse([13, 21, 19, 26], fill=C('#d86a2a'))
    px(d, 15, 23, C('#f0c04a')); px(d, 17, 24, C('#f0c04a'))
    # 烟
    px(d, 15, 5, CA('#c8c8bc', 120)); px(d, 17, 3, CA('#c8c8bc', 90))
    return img

@reg('b_monument')
def _(img=None):
    img, d = new_img()
    # 基座
    rect(d, 6, 25, 25, 29, STONE_D)
    rect(d, 8, 23, 23, 25, STONE)
    # 碑身（方尖碑）
    d.polygon([(11, 23), (13, 6), (18, 6), (20, 23)], fill=STONE)
    d.polygon([(13, 23), (14, 8), (17, 8), (18, 23)], fill=STONE_L)
    # 顶
    d.polygon([(13, 6), (15.5, 2), (18, 6)], fill=STONE_L)
    px(d, 15, 2, C('#c8c8bc'))
    # 刻字
    px(d, 15, 11, C('#4a4a44')); px(d, 15, 13, C('#4a4a44')); px(d, 15, 15, C('#4a4a44'))
    px(d, 14, 18, C('#4a4a44')); px(d, 16, 18, C('#4a4a44'))
    return img

@reg('it_relic')
def _(img=None):
    img, d = new_img()
    # 古物：羽蛇神像 + 金饰
    d.polygon([(10, 25), (13, 8), (22, 8), (24, 25)], fill=C('#c8a838'))
    d.polygon([(13, 25), (15, 11), (20, 11), (21, 25)], fill=C('#e8d070'))
    # 蛇头与羽冠
    d.polygon([(12, 9), (16, 3), (23, 5), (24, 9)], fill=C('#8a7a2a'))
    px(d, 17, 7, C('#2a2a1a')); px(d, 16, 7, C('#2a2a1a'))   # 眼
    rect(d, 13, 20, 21, 22, C('#7a6a20'))
    px(d, 15, 14, C('#f8e8a0')); px(d, 19, 17, C('#f8e8a0'))
    return img


# ---------------------------------------------------------------- Phase 6：角色分层素材
# 图层顺序：body → clothes → head → hair → hat（+ 手持武器由引擎另画）。
# 每层都是 32x32 全幅，坐标系与 _pawn() 完全一致，因此可以独立替换/手绘覆盖。
SKIN_TONES = [
    (C('#e8c39c'), C('#c99e75')),
    (C('#d8a878'), C('#b98a5e')),
    (C('#b98a5e'), C('#966b45')),
    (C('#8f6844'), C('#6f4e32')),
]
HAIR_TONES = [C('#4a3524'), C('#2c2620'), C('#c8a24a'), C('#8a4a30')]

def _pawn_body(gender, frame):
    img, d = new_img()
    cx = 16
    d.ellipse([cx - 6, 25, cx + 6, 30], fill=CA('#000000', 60))
    leg = 2 if frame == 0 else 0
    rect(d, cx - 3, 22 - leg, cx - 2, 27, SKIN_TONES[1][0])
    rect(d, cx + 1, 22 - (2 - leg), cx + 2, 27, SKIN_TONES[1][0])
    # 内衬（衣服层会覆盖大部分躯干）
    half = 4 if gender == 'm' else 3
    rect(d, cx - half, 13, cx + half - 1, 22, C('#c8c0ae'))
    rect(d, cx - half, 21, cx + half - 1, 22, C('#a8a08c'))
    arm = 1 if gender == 'm' else 0
    rect(d, cx - half - 1 - arm, 14, cx - half - arm, 20, SKIN_TONES[1][0])
    rect(d, cx + half - 1 + arm, 14, cx + half + arm, 20, SKIN_TONES[1][0])
    return img

def _pawn_head(tone_idx):
    sk, sk_d = SKIN_TONES[tone_idx % len(SKIN_TONES)]
    img, d = new_img()
    cx = 16
    d.ellipse([cx - 4, 5, cx + 3, 12], fill=sk)
    px(d, cx - 3, 8, sk_d)
    px(d, cx - 3, 9, sk_d)
    return img

def _pawn_hair(idx):
    col = HAIR_TONES[idx % len(HAIR_TONES)]
    dark = tuple(max(0, int(v * 0.78)) for v in col[:3]) + (255,)
    img, d = new_img()
    cx = 16
    if idx == 0:      # 短发
        d.ellipse([cx - 4, 4, cx + 3, 8], fill=col)
        rect(d, cx - 4, 7, cx - 4, 9, col)
    elif idx == 1:    # 中分
        d.ellipse([cx - 4, 3, cx + 3, 8], fill=col)
        rect(d, cx - 4, 6, cx + 3, 7, dark)
        px(d, cx, 3, dark)
    elif idx == 2:    # 长发
        d.ellipse([cx - 4, 3, cx + 3, 8], fill=col)
        rect(d, cx - 4, 7, cx - 4, 12, col)
        rect(d, cx + 3, 7, cx + 3, 12, col)
    else:             # 发髻
        d.ellipse([cx - 4, 4, cx + 3, 8], fill=col)
        d.ellipse([cx - 2, 1, cx + 1, 4], fill=col)
        px(d, cx, 2, dark)
    return img

def _pawn_clothes(kind):
    img, d = new_img()
    cx = 16
    if kind == 'work':
        body, body_d, body_l = CLOTH, CLOTH_D, CLOTH_L
    elif kind == 'leather':
        body, body_d, body_l = C('#8a6136'), C('#6f4c28'), C('#a37a48')
    elif kind == 'iron':
        body, body_d, body_l = C('#8a9098'), C('#6a7078'), C('#a8b0b8')
    elif kind == 'coat':
        body, body_d, body_l = COAT, COAT_D, C('#a04444')
    else:  # raider
        body, body_d, body_l = OCHRE, OCHRE_D, C('#c89040')
    half = 4 if kind != 'coat' else 4
    rect(d, cx - half, 13, cx + half - 1, 22, body)
    rect(d, cx - half, 13, cx + half - 1, 14, body_l)
    rect(d, cx - half, 21, cx + half - 1, 22, body_d)
    # 肩袖
    rect(d, cx - half - 1, 14, cx - half, 19, body_d)
    rect(d, cx + half - 1, 14, cx + half, 19, body_d)
    # 腰带 / 扣饰
    rect(d, cx - half, 19, cx + half - 1, 20, body_d)
    if kind == 'iron':
        px(d, cx - 1, 16, C('#d8e0e8')); px(d, cx + 1, 17, C('#d8e0e8'))
    elif kind == 'coat':
        rect(d, cx - 4, 7, cx + 3, 8, C('#c8a24a'))
    return img

def _pawn_hat(kind):
    img, d = new_img()
    cx = 16
    if kind == 'morion':       # 莫里翁钢盔
        d.ellipse([cx - 4, 2, cx + 3, 8], fill=C('#9aa2aa'))
        d.ellipse([cx - 4, 2, cx + 3, 5], fill=C('#b8c0c8'))
        rect(d, cx - 6, 7, cx + 5, 8, C('#7a828a'))
        rect(d, cx - 1, 0, cx, 1, C('#c8d0d8'))
    elif kind == 'wide':       # 总督宽檐帽
        d.ellipse([cx - 8, 6, cx + 7, 11], fill=C('#3a2c1a'))
        d.ellipse([cx - 8, 6, cx + 7, 8], fill=C('#4a3a24'))
        d.ellipse([cx - 4, 3, cx + 3, 9], fill=C('#544026'))
        rect(d, cx - 4, 7, cx + 3, 8, C('#c8a24a'))
    return img

@reg('pawn_layer_body_m_0')
def _(img=None): return _pawn_body('m', 0)
@reg('pawn_layer_body_m_1')
def _(img=None): return _pawn_body('m', 1)
@reg('pawn_layer_body_f_0')
def _(img=None): return _pawn_body('f', 0)
@reg('pawn_layer_body_f_1')
def _(img=None): return _pawn_body('f', 1)

for _i in range(4):
    def _head_factory(i=_i):
        return lambda img=None: _pawn_head(i)
    sprites.append(('pawn_layer_head_%d' % _i, _head_factory(_i)))

for _i in range(4):
    def _hair_factory(i=_i):
        return lambda img=None: _pawn_hair(i)
    sprites.append(('pawn_layer_hair_%d' % _i, _hair_factory(_i)))

for _k in ['work', 'leather', 'iron', 'coat', 'raider']:
    def _cloth_factory(k=_k):
        return lambda img=None: _pawn_clothes(k)
    sprites.append(('pawn_layer_clothes_%s' % _k, _cloth_factory(_k)))

for _k in ['morion', 'wide']:
    def _hat_factory(k=_k):
        return lambda img=None: _pawn_hat(k)
    sprites.append(('pawn_layer_hat_%s' % _k, _hat_factory(_k)))

# ---------------------------------------------------------------- v2.7 内容扩展
@reg('it_herbal_broth')
def _(img=None):
    """药膳肉汤：陶碗 + 琥珀色汤底 + 肉块与药草，冒热气。"""
    img, d = new_img()
    d.ellipse([5, 16, 27, 29], fill=C('#7a5a3a'))
    d.ellipse([7, 15, 25, 25], fill=C('#b89464'))
    d.ellipse([8, 16, 24, 23], fill=C('#a8843c'))
    d.ellipse([9, 17, 23, 21], fill=C('#c8a454'))
    # 肉块与药草叶
    d.ellipse([11, 17, 17, 21], fill=C('#9a5f42'))
    px(d, 19, 18, C('#5f8f3a')); px(d, 21, 19, C('#6da04a')); px(d, 18, 20, C('#4f7f32'))
    # 蒸汽
    px(d, 11, 12, CA('#ffffff', 110)); px(d, 15, 10, CA('#ffffff', 120))
    px(d, 20, 11, CA('#ffffff', 100))
    return img

@reg('b_incense')
def _(img=None):
    """香炉：三足石炉 + 香灰与药草 + 青烟（装饰 2 级）。"""
    img, d = new_img()
    d.ellipse([5, 24, 27, 31], fill=CA('#000000', 50))
    rect(d, 8, 14, 24, 22, STONE)
    rect(d, 8, 14, 24, 16, STONE_L)
    rect(d, 9, 22, 23, 25, STONE_D)
    # 三足
    rect(d, 10, 25, 12, 30, STONE_D)
    rect(d, 16, 25, 18, 30, STONE_D)
    rect(d, 22, 25, 24, 30, STONE_D)
    # 香灰与药草
    rect(d, 10, 14, 22, 15, C('#c8c0b0'))
    d.line([(12, 14), (16, 10)], fill=C('#4f7f32'))
    d.line([(16, 14), (19, 9)], fill=C('#6da04a'))
    px(d, 16, 10, C('#8ac060')); px(d, 19, 9, C('#c8d070'))
    # 青烟
    for i, (sx, sy) in enumerate(((14, 9), (16, 7), (15, 4), (18, 3))):
        px(d, sx, sy, CA('#d8e8f0', 150 - i * 30))
    return img

# ---------------------------------------------------------------- v2.8 内容扩展
@reg('it_smoked_fish')
def _(img=None):
    """熏鱼：挂绳+两条压扁的熏鱼（青灰鱼身+烟熏焦边），与熏肉区分。"""
    img, d = new_img()
    d.line([(4, 7), (27, 7)], fill=C('#8a6b2a'), width=2)
    for i, (x0, y0) in enumerate(((7, 10), (17, 12))):
        # 鱼身（压扁的梭形）
        d.polygon([(x0, y0 + 6), (x0 + 4, y0), (x0 + 9, y0 + 3),
                   (x0 + 9, y0 + 10), (x0 + 4, y0 + 13)], fill=C('#8fa8a8'))
        d.polygon([(x0 + 1, y0 + 6), (x0 + 4, y0 + 2), (x0 + 8, y0 + 4),
                   (x0 + 8, y0 + 9), (x0 + 4, y0 + 11)], fill=C('#a8bcb8'))
        # 尾鳍
        d.polygon([(x0 + 9, y0 + 5), (x0 + 13, y0 + 3), (x0 + 12, y0 + 8),
                   (x0 + 14, y0 + 10), (x0 + 9, y0 + 9)], fill=C('#7a9490'))
        # 烟熏焦边与鱼眼
        px(d, x0 + 7, y0 + 3, C('#5a4632')); px(d, x0 + 6, y0 + 4, C('#5a4632'))
        px(d, x0 + 2, y0 + 4, C('#3a3430'))
        px(d, x0 + 3, y0 + 7, C('#6f8480'))
    return img

# ---------------------------------------------------------------- v2.10 内容扩展
@reg('it_roasted_potato')
def _(img=None):
    """烤红薯：两只开口的烤红薯，金黄薯肉冒热气。"""
    img, d = new_img()
    d.ellipse([4, 14, 18, 26], fill=C('#8a4a2a'))
    d.ellipse([6, 15, 16, 23], fill=C('#a85c34'))
    d.ellipse([7, 16, 14, 20], fill=C('#f0b040'))
    d.ellipse([13, 18, 28, 29], fill=C('#7a3f24'))
    d.ellipse([15, 19, 26, 27], fill=C('#9a5430'))
    d.ellipse([16, 20, 24, 24], fill=C('#f8c860'))
    px(d, 9, 17, C('#5a2e18')); px(d, 20, 21, C('#5a2e18'))
    px(d, 9, 11, CA('#ffffff', 110)); px(d, 12, 9, CA('#ffffff', 120))
    px(d, 21, 14, CA('#ffffff', 100))
    return img

@reg('it_chicha')
def _(img=None):
    """玉米酒：陶罐 + 封口布 + 玉米穗标记。"""
    img, d = new_img()
    d.ellipse([8, 12, 24, 29], fill=C('#9a5a34'))
    d.ellipse([10, 14, 22, 27], fill=C('#b87040'))
    rect(d, 11, 8, 21, 13, C('#8a4e2c'))
    rect(d, 10, 7, 22, 9, C('#c8b890'))
    px(d, 12, 9, C('#7a6a4a')); px(d, 16, 9, C('#7a6a4a')); px(d, 20, 9, C('#7a6a4a'))
    d.ellipse([14, 17, 18, 24], fill=C('#f0c848'))
    px(d, 15, 18, C('#d8a830')); px(d, 17, 20, C('#d8a830')); px(d, 15, 22, C('#d8a830'))
    px(d, 13, 24, C('#4f7f32')); px(d, 19, 24, C('#4f7f32'))
    px(d, 12, 15, C('#d89060'))
    return img

@reg('b_drum')
def _(img=None):
    """部落鼓：木桶鼓身 + 兽皮鼓面 + 交叉鼓绳（装饰 2 级 / 消遣）。"""
    img, d = new_img()
    d.ellipse([4, 24, 28, 31], fill=CA('#000000', 50))
    rect(d, 7, 11, 25, 26, WOOD)
    rect(d, 7, 11, 9, 26, WOOD_D); rect(d, 23, 11, 25, 26, WOOD_D)
    d.ellipse([7, 7, 25, 15], fill=C('#d8c8a0'))
    d.ellipse([9, 8, 23, 13], fill=C('#e8dcc0'))
    d.ellipse([7, 22, 25, 29], fill=WOOD_D)
    for i in range(4):
        x0 = 10 + i * 4
        d.line([(x0, 15), (x0 + 3, 23)], fill=C('#c8b890'))
        d.line([(x0 + 3, 15), (x0, 23)], fill=C('#a89870'))
    d.line([(18, 4), (24, 9)], fill=WOOD_L, width=2)
    return img

@reg('b_hammock')
def _(img=None):
    """吊床：两根木桩 + 布兜（装饰 1 级）。"""
    img, d = new_img()
    d.ellipse([3, 25, 29, 31], fill=CA('#000000', 45))
    rect(d, 3, 6, 5, 28, WOOD_D); rect(d, 26, 6, 28, 28, WOOD_D)
    d.polygon([(6, 10), (26, 10), (22, 22), (10, 22)], fill=C('#c8b890'))
    d.polygon([(8, 12), (24, 12), (21, 20), (11, 20)], fill=C('#e0d4b0'))
    for x in (12, 16, 20):
        d.line([(x, 12), (x, 20)], fill=C('#a85060'))
    d.line([(6, 10), (6, 8)], fill=C('#8a6b2a')); d.line([(26, 10), (26, 8)], fill=C('#8a6b2a'))
    return img

@reg('b_prison_cart')
def _(img=None):
    """囚车：木轮 + 铁栏笼（v2.10 押送队列）。"""
    img, d = new_img()
    d.ellipse([3, 25, 29, 31], fill=CA('#000000', 50))
    rect(d, 5, 20, 27, 24, WOOD_D)
    rect(d, 6, 21, 26, 23, WOOD)
    rect(d, 6, 7, 26, 8, C('#5a5a52'))
    for x in (7, 11, 15, 19, 23):
        rect(d, x, 8, x, 20, C('#6a6a62'))
    for x in (8, 12, 16, 20, 24):
        rect(d, x, 8, x, 20, C('#8a8a80'))
    d.ellipse([7, 22, 15, 30], fill=C('#4a3524'))
    d.ellipse([9, 24, 13, 28], fill=C('#8a6136'))
    d.ellipse([18, 22, 26, 30], fill=C('#4a3524'))
    d.ellipse([20, 24, 24, 28], fill=C('#8a6136'))
    d.line([(27, 22), (31, 26)], fill=WOOD_D, width=2)
    return img

# ---------------------------------------------------------------- assemble
def main():
    COLS = 16
    rows = (len(sprites) + COLS - 1) // COLS
    atlas = Image.new('RGBA', (COLS * TILE, rows * TILE), OUT)
    mapping = {}
    for i, (name, fn) in enumerate(sprites):
        img = fn()
        if name.startswith('pawn_layer_'):
            pass  # 分层素材不做整体描边（叠加会形成双层黑边）
        elif name.startswith('b_') or name.startswith('terrain_'):
            pass  # 建筑与地形描边在贴图内已处理
        elif name in ('f_soil',):
            pass
        else:
            img = add_outline(img)
        x, y = (i % COLS) * TILE, (i // COLS) * TILE
        atlas.paste(img, (x, y))
        mapping[name] = [i % COLS, i // COLS]
    out_dir = os.path.dirname(os.path.abspath(__file__))
    atlas.save(os.path.join(out_dir, 'sprites', 'atlas.png'))
    with open(os.path.join(out_dir, 'sprites', 'atlas.json'), 'w', encoding='utf-8') as f:
        json.dump(mapping, f, ensure_ascii=False, indent=1)
    print('atlas: %dx%d, %d sprites' % (atlas.width, atlas.height, len(sprites)))

if __name__ == '__main__':
    main()
