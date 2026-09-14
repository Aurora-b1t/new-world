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

# ---------------------------------------------------------------- assemble
def main():
    COLS = 16
    rows = (len(sprites) + COLS - 1) // COLS
    atlas = Image.new('RGBA', (COLS * TILE, rows * TILE), OUT)
    mapping = {}
    for i, (name, fn) in enumerate(sprites):
        img = fn()
        if name.startswith('b_') or name.startswith('terrain_'):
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
