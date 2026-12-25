import matplotlib.pyplot as plt
import matplotlib.patches as patches

# Настройки холста и сетки координат (100 x 52 условных единиц)
fig, ax = plt.subplots(figsize=(14, 7.2), dpi=200)
fig.patch.set_facecolor('#111622')
ax.set_facecolor('#111622')
ax.set_xlim(0, 100)
ax.set_ylim(0, 52)
ax.axis('off')

# Заголовок и подзаголовок
ax.text(50, 49.5, "Intel 8086 (DIP-40) -> 8088 Adapter Pin Routing (Maximum Mode)",
        color='#F8FAFC', fontsize=15, fontweight='bold', ha='center', va='center', family='DejaVu Sans')
ax.text(50, 47.4, "Altera EPM7128SLC84 (PLCC-84) Bus Bridge Architecture — Full DMA High-Z Isolation",
        color='#94A3B8', fontsize=9.5, ha='center', va='center', family='DejaVu Sans')

# Легенда сверху
legends = [
    ("CPLD (25 pins) — Routed through CPLD", '#0F2942', '#38BDF8', 18.0),
    ("DIRECT (11 pins) — Direct pass-through to 8088 socket", '#0D3326', '#34D399', 50.0),
    ("POWER / MODE (4 pins) — VCC, GND & Mode select", '#3B2314', '#FB923C', 82.0),
]
for text, bg_c, edge_c, lx in legends:
    bbox = dict(boxstyle="round,pad=0.35,rounding_size=0.3", facecolor=bg_c, edgecolor=edge_c, linewidth=1.1)
    ax.text(lx, 44.6, text, color=edge_c, fontsize=8.2, fontweight='normal', ha='center', va='center', bbox=bbox)

# Центральный корпус микросхемы
chip_x, chip_y, chip_w, chip_h = 28.0, 4.2, 44.0, 38.2
rect_chip = patches.FancyBboxPatch((chip_x, chip_y), chip_w, chip_h,
                                   boxstyle="round,pad=0.0,rounding_size=0.6",
                                   facecolor='#182234', edgecolor='#334155', linewidth=1.5)
ax.add_patch(rect_chip)

# Вертикальная разделительная линия и ключ сверху
ax.plot([50, 50], [chip_y + 0.5, chip_y + chip_h - 0.5], color='#243147', linewidth=1.0)
notch = patches.Wedge((50, chip_y + chip_h), 2.2, 180, 360, facecolor='#111622', edgecolor='#334155', linewidth=1.2)
ax.add_patch(notch)

# Данные выводов: (номер_пина, имя_сигнала, категория, подпись_назначения)
left_pins = [
    (1,  "GND",     "POWER",  "<- GND (Pin 1)"),
    (2,  "AD14",    "CPLD",   "<- CPLD Pin 22"),
    (3,  "AD13",    "CPLD",   "<- CPLD Pin 21"),
    (4,  "AD12",    "CPLD",   "<- CPLD Pin 20"),
    (5,  "AD11",    "CPLD",   "<- CPLD Pin 18"),
    (6,  "AD10",    "CPLD",   "<- CPLD Pin 17"),
    (7,  "AD9",     "CPLD",   "<- CPLD Pin 16"),
    (8,  "AD8",     "CPLD",   "<- CPLD Pin 15"),
    (9,  "AD7",     "CPLD",   "<- CPLD Pin 12"),
    (10, "AD6",     "CPLD",   "<- CPLD Pin 11"),
    (11, "AD5",     "CPLD",   "<- CPLD Pin 10"),
    (12, "AD4",     "CPLD",   "<- CPLD Pin 9"),
    (13, "AD3",     "CPLD",   "<- CPLD Pin 8"),
    (14, "AD2",     "CPLD",   "<- CPLD Pin 6"),
    (15, "AD1",     "CPLD",   "<- CPLD Pin 5"),
    (16, "AD0",     "CPLD",   "<- CPLD Pin 4"),
    (17, "NMI",     "DIRECT", "<- 8088 Pin 17"),
    (18, "INTR",    "DIRECT", "<- 8088 Pin 18"),
    (19, "CLK",     "DIRECT", "<- 8088 Pin 19 + CPLD 83"),
    (20, "GND",     "POWER",  "<- GND (Pin 20)"),
]

right_pins = [
    (40, "VCC (+5V)", "POWER",  "-> VCC (Pin 40)"),
    (39, "AD15",      "CPLD",   "-> CPLD Pin 24"),
    (38, "A16 / S3",  "CPLD",   "-> CPLD Pin 25"),
    (37, "A17 / S4",  "CPLD",   "-> CPLD Pin 27"),
    (36, "A18 / S5",  "CPLD",   "-> CPLD Pin 28"),
    (35, "A19 / S6",  "CPLD",   "-> CPLD Pin 29"),
    (34, "BHE# / S7", "CPLD",   "-> CPLD Pin 30 (T1 Latch)"),
    (33, "MN / MX#",  "POWER",  "-> GND (Max Mode)"),
    (32, "RD#",       "CPLD",   "-> CPLD (Optional/Unused)"),
    (31, "RQ / GT0#", "DIRECT", "-> 8088 Pin 31 + CPLD 36"),
    (30, "RQ / GT1#", "DIRECT", "-> 8088 Pin 30"),
    (29, "LOCK#",     "DIRECT", "-> 8088 Pin 29"),
    (28, "S2#",       "CPLD",   "-> CPLD Pin 34"),
    (27, "S1#",       "CPLD",   "-> CPLD Pin 33"),
    (26, "S0#",       "CPLD",   "-> CPLD Pin 31"),
    (25, "QS0",       "DIRECT", "-> 8088 Pin 25"),
    (24, "QS1",       "DIRECT", "-> 8088 Pin 24"),
    (23, "TEST#",     "DIRECT", "-> 8088 Pin 23"),
    (22, "READY",     "CPLD",   "-> CPLD Pin 35"),
    (21, "RESET",     "DIRECT", "-> 8088 Pin 21 + CPLD 1"),
]

def cat_colors(cat):
    if cat == "CPLD":
        return '#0F2942', '#38BDF8', '#1E3A5F'
    elif cat == "DIRECT":
        return '#0D3326', '#34D399', '#164E3B'
    else:
        return '#3B2314', '#FB923C', '#5A3219'

start_y = chip_y + chip_h - 1.3
step_y = 1.87

for i in range(20):
    py = start_y - i * step_y

    # Левая сторона (пины 1..20)
    pnum, pname, cat, target = left_pins[i]
    bg_c, fg_c, row_bg = cat_colors(cat)

    ax.add_patch(patches.Rectangle((chip_x + 3.2, py - 0.72), 18.5, 1.44, facecolor=row_bg, edgecolor='none', alpha=0.65))
    ax.add_patch(patches.Rectangle((chip_x, py - 0.72), 3.0, 1.44, facecolor='#263349', edgecolor='#3B4B66', linewidth=0.6))
    ax.text(chip_x + 1.5, py, str(pnum), color='#E2E8F0', fontsize=7.8, fontweight='bold', ha='center', va='center', family='monospace')
    ax.text(chip_x + 4.0, py, pname, color=fg_c, fontsize=8.0, fontweight='bold', ha='left', va='center', family='monospace')

    badge_x = chip_x - 3.3
    ax.add_patch(patches.FancyBboxPatch((badge_x - 2.3, py - 0.62), 4.6, 1.24,
                                        boxstyle="round,pad=0.0,rounding_size=0.25",
                                        facecolor=bg_c, edgecolor=fg_c, linewidth=0.9))
    ax.text(badge_x, py, cat, color=fg_c, fontsize=6.8, fontweight='bold', ha='center', va='center', family='DejaVu Sans')
    ax.text(badge_x - 3.0, py, target, color='#CBD5E1', fontsize=7.8, ha='right', va='center', family='monospace')

    # Правая сторона (пины 40..21)
    pnum_r, pname_r, cat_r, target_r = right_pins[i]
    bg_cr, fg_cr, row_bgr = cat_colors(cat_r)

    ax.add_patch(patches.Rectangle((chip_x + chip_w - 21.7, py - 0.72), 18.5, 1.44, facecolor=row_bgr, edgecolor='none', alpha=0.65))
    ax.add_patch(patches.Rectangle((chip_x + chip_w - 3.0, py - 0.72), 3.0, 1.44, facecolor='#263349', edgecolor='#3B4B66', linewidth=0.6))
    ax.text(chip_x + chip_w - 1.5, py, str(pnum_r), color='#E2E8F0', fontsize=7.8, fontweight='bold', ha='center', va='center', family='monospace')
    ax.text(chip_x + chip_w - 4.0, py, pname_r, color=fg_cr, fontsize=8.0, fontweight='bold', ha='right', va='center', family='monospace')

    badge_xr = chip_x + chip_w + 3.3
    ax.add_patch(patches.FancyBboxPatch((badge_xr - 2.3, py - 0.62), 4.6, 1.24,
                                        boxstyle="round,pad=0.0,rounding_size=0.25",
                                        facecolor=bg_cr, edgecolor=fg_cr, linewidth=0.9))
    ax.text(badge_xr, py, cat_r, color=fg_cr, fontsize=6.8, fontweight='bold', ha='center', va='center', family='DejaVu Sans')
    ax.text(badge_xr + 3.0, py, target_r, color='#CBD5E1', fontsize=7.8, ha='left', va='center', family='monospace')

# Примечание внизу
ax.text(50, 2.0, "Note: CLK (Pin 19), RESET (Pin 21) and RQ/GT0# (Pin 31) pass directly to the 8088 socket and tap into CPLD (Pins 83, 1, 36 for GCLK1, GCLRn & DMA High-Z).",
        color='#94A3B8', fontsize=7.6, style='italic', ha='center', va='center', family='DejaVu Sans')

# Сохранение (можно поменять расширение на .svg для векторного формата)
out_file = "8086_pinout_routing_maxmode_dma.png"
plt.savefig(out_file, facecolor=fig.get_facecolor(), bbox_inches='tight', pad_inches=0.15)
plt.close()
print(f"Сохранено в {out_file}")
