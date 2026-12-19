# Intel 8086 to 8088 Bus Bridge Adapter (Maximum Mode)

A compact hardware adapter that allows running a 16-bit **Intel 8086** CPU in an 8-bit **Intel 8088** motherboard socket (designed for IBM PC/XT and clones operating in **Maximum Mode** with an Intel 8288 bus controller).

The entire bus translation logic, address/status latching, byte steering, and wait-state finite state machine (FSM) are implemented inside a single 5V-native **Altera MAX 7000S CPLD (`EPM7128SLC84`)**, requiring zero external 74-series glue logic.

---

## 1. General Overview

While the Intel 8086 and Intel 8088 share an identical internal 16-bit architecture and a 20-bit physical address space (`A0–A19`, 1 MB), their external bus interfaces differ in two critical ways:

1. **Data Bus Width & Multiplexing:**
   * **Intel 8086:** Features a 16-bit multiplexed address/data bus (`AD0–AD15`) and a multiplexed Bus High Enable / Status (`BHE#/S7`) signal on Pin 34 to select between an even memory bank (`D0–D7`) and an odd memory bank (`D8–D15`).
   * **Intel 8088:** Features an 8-bit multiplexed address/data bus (`AD0–AD7`), while `A8–A19` remain dedicated non-multiplexed address lines throughout the entire bus cycle (with `A16–A19` multiplexed with `S3–S6`). All memory and I/O transfers occur sequentially over a single 8-bit data path (`D0–D7`).
2. **Bus Cycle Splitting:**
   * Whenever the 8086 performs a single-byte transfer (even or odd), the bridge routes the byte directly between the corresponding half of the 8086 data bus (`D0–D7` or `D8–D15`) and the motherboard's `D0–D7` lines in a single 4-clock (`T1–T4`) bus cycle.
   * Whenever the 8086 initiates an aligned 16-bit word transfer (`A0 = 0` and latched `BHE# = 0`), the CPLD pulls the CPU's `READY` line low to insert wait states (`Tw`), splits the operation into **two consecutive 8-bit bus cycles** on the 8088 motherboard (`A0 = 0` followed by `A0 = 1`), and reassembles the data before releasing `READY`.

---

## 2. Internal Architecture: Latches, Buffers & Byte Steering

All latching and bidirectional buffering are synthesized inside the CPLD macrocells and tri-state I/O pins:

![Routing](./assets/routing.png)

### A. 20-Bit Address & `BHE#/S7` Demultiplexing Latch
* **Cycle Start Detection (`T1`):** In Maximum Mode, the beginning of a bus cycle (`T1`) is detected on the clock edge where status lines `S2:S0` transition from Passive (`111`) to an active bus state (`000–110`).
* **Latching `BHE#/S7` (Pin 34):** On the 8086, Pin 34 carries **`BHE#`** exclusively during **`T1`** and switches to status bit **`S7`** (always `1` on the 8086) during **`T2–T4`**. If `BHE#` were evaluated combinatorially after `T1`, it would appear inactive (`1`) during data phases. Therefore, the CPLD samples and latches Pin 34 (`bhe_n_latch`) strictly at **`T1`** alongside the 20-bit address (`{A19:A16, AD15:AD0}`) and holds this latched value for the entire bus cycle.
* **Demultiplexing `AD8–AD15`:** Unlike the 8088, the 8086 switches `AD8–AD15` from address to data during `T2–T4`. The CPLD continuously drives the latched upper address bits onto `XT_A8–XT_A19` for the duration of the cycle.
* **`A0` Address Substitution:** During single-byte transfers or the first byte of a 16-bit word, `XT_AD0` outputs the latched `A0` during `T1`. During the second cycle of a 16-bit word transfer, the CPLD forces `XT_AD0 = 1` to address the adjacent odd byte (`Address + 1`).

### B. Bidirectional Data Buffers & Byte Steering
The CPLD dynamically routes data between `CPU_AD[15:0]` and `XT_AD[7:0]` based on latched `(A0, BHE#)` and the transfer direction:

* **Even Byte Transfer (`A0 = 0`, `BHE# = 1`):**
  * **Read / Write:** Connects `CPU_AD[7:0]` directly to `XT_AD[7:0]` via tri-state buffers. `CPU_AD[15:8]` remains undriven (High-Z) during reads.
* **Odd Byte Transfer (`A0 = 1`, `BHE# = 0`):**
  * **Read / Write:** Routes the upper byte lane `CPU_AD[15:8]` directly to `XT_AD[7:0]`, translating the 8086's odd-bank alignment onto the 8088's single 8-bit bus.
* **16-Bit Word Read (`A0 = 0`, `BHE# = 0`):**
  1. **First Cycle (`A0 = 0`):** `CPU_READY` is held low (`0`). When the motherboard completes the first read (`XT_READY = 1`), the CPLD captures the low byte from `XT_AD[7:0]` into an internal 8-bit holding register (`data_low_latch`).
  2. **Bus Reset Gap:** The CPLD drives `XT_S[2:0] = 111` (Passive) for one clock cycle so the motherboard's **Intel 8288** bus controller terminates the first cycle and generates a fresh `ALE` pulse for the second byte.
  3. **Second Cycle (`A0 = 1`):** The motherboard outputs the high byte onto `XT_AD[7:0]`. The CPLD simultaneously drives both halves of the 8086 data bus—combining the stored `data_low_latch` on `CPU_AD[7:0]` with the live `XT_AD[7:0]` on `CPU_AD[15:8]`—and releases `CPU_READY = 1`.
* **16-Bit Word Write (`A0 = 0`, `BHE# = 0`):**
  1. **First Cycle (`A0 = 0`):** `CPU_READY` is held low (`0`), freezing the 8086 in wait states (`Tw`) while it continues to hold valid 16-bit write data on `CPU_AD[15:0]`. The CPLD routes `CPU_AD[7:0]` onto `XT_AD[7:0]`.
  2. **Second Cycle (`A0 = 1`):** After a 1-clock `111` passive gap to trigger a new `ALE` from the 8288, the CPLD switches the output multiplexer to route `CPU_AD[15:8]` onto `XT_AD[7:0]`. Once `XT_READY = 1`, `CPU_READY` is released.

---

## 3. Edge Cases & Protocol Details

### A. Interrupt Acknowledge Cycles (`INTA`, `S2:S0 = 000`)
When an external hardware interrupt occurs (`INTR`), the 8086 executes **two back-to-back `INTA` bus cycles** (`S2:S0 = 000`) separated by idle clocks and locked via `LOCK#`:
* **First `INTA` Cycle:** Cascades the interrupt controller (Intel 8259A); no data is read from the bus (`AD0–AD15` are floated by the CPU).
* **Second `INTA` Cycle:** The 8259A places the 8-bit interrupt vector number onto the lower data bus (`D0–D7`).
* **Why `INTA` is Never Split:** Because the 8086 floats `AD0–AD15` during `T1` of an `INTA` cycle, `AD0` and `BHE#` do not carry valid memory/port alignment attributes. The CPLD explicitly qualifies cycle-splitting (`s_is_transfer`) **only** for Memory and I/O status codes (`001`, `010`, `100`, `101`, `110`). When `S2:S0 == 000` (`INTA`), the splitting FSM is bypassed completely: `XT_S[2:0]` mirrors `CPU_S[2:0]` directly, `XT_AD[7:0]` is routed to `CPU_AD[7:0]` during the read phase, and both `INTA` cycles execute natively without artificial wait states or bus splitting.

### B. Unaligned 16-Bit Transfers (`A0 = 1`) & Segment Boundary Wrap-Around
When software executes a 16-bit word read or write at an odd effective address (`A0 = 1`), the 8086 Execution Unit / Bus Interface Unit natively decomposes the instruction into **two separate single-byte bus cycles** at the CPU pin level:
1. **Bus Cycle 1 (Odd Address `N`):** The 8086 asserts `A0 = 1` and `BHE# = 0` during `T1`, transferring the low byte of the word over `CPU_AD[15:8]`. The CPLD detects `(A0 = 1, BHE# = 0)` as a single odd-byte cycle and maps `CPU_AD[15:8] <-> XT_AD[7:0]`.
2. **Bus Cycle 2 (Even Address `N + 1`):** The 8086 increments the address to `N + 1`, asserting `A0 = 0` and `BHE# = 1` during `T1`, and transfers the high byte of the word over `CPU_AD[7:0]`. The CPLD detects `(A0 = 0, BHE# = 1)` as a single even-byte cycle and maps `CPU_AD[7:0] <-> XT_AD[7:0]`.

**Boundary Caveat (`0xFFFF` Segment Offset / `0xFFFFF` Physical Wrap):**
* On an 8086, an unaligned word access at segment offset `0xFFFF` wraps around within the 64 KB segment to offset `0x0000` (maintaining the same segment base). Because the 8086 CPU itself performs this offset wrap internally before driving `A0–A19` across the two split single-byte cycles, the CPLD simply forwards the exact addresses generated by the 8086 on each cycle—preserving 100% architectural compatibility with 8086/8088 segment wrap-around behavior.
* Similarly, if an unaligned word crosses the 1 MB physical boundary (`0xFFFFF` → `0x00000` with `A20` wrap on XT), the 8086 computes both physical addresses independently, avoiding any carry-propagation errors inside the bridge.

---

## 4. Maximum Mode Status Decoding Table (`S2, S1, S0`)

In Maximum Mode (`MN/MX# = GND`), the 8086 and 8088 share identical status encoding on pins `28, 27, 26` (`S2, S1, S0`), which drive the external **Intel 8288** bus controller:

| `S2` (Pin 28) | `S1` (Pin 27) | `S0` (Pin 26) | Bus Cycle Type | Bridge (CPLD) Behavior |
| :---: | :---: | :---: | :--- | :--- |
| **0** | **0** | **0** | Interrupt Acknowledge (`INTA`) | **Bypassed (No Split):** Passed through directly as two native 8-bit `INTA` cycles; vector read on `D0–D7`. |
| **0** | **0** | **1** | Read I/O Port (`IOR`) | Single cycle if 8-bit; split into 2 cycles with low-byte latching if 16-bit (`A0=0, BHE#=0`). |
| **0** | **1** | **0** | Write I/O Port (`IOW`) | Single cycle if 8-bit; split into 2 cycles (low byte then high byte) if 16-bit. |
| **0** | **1** | **1** | Halt (`HALT`) | **Bypassed (No Split):** Passed through directly. |
| **1** | **0** | **0** | Instruction Fetch (`CODE` / `MEMR`) | Single cycle if 8-bit; split into 2 memory read cycles if 16-bit. |
| **1** | **0** | **1** | Read Memory (`MEMR`) | Single cycle if 8-bit; split into 2 memory read cycles if 16-bit. |
| **1** | **1** | **0** | Write Memory (`MEMW`) | Single cycle if 8-bit; split into 2 memory write cycles if 16-bit. |
| **1** | **1** | **1** | **Passive (`PASSIVE`)** | Bus idle. Asserted by the CPLD for 1 clock cycle between split bytes to force the Intel 8288 to issue a new `ALE`. |

### Direct Pass-Through Signals
The following Maximum Mode signals have identical pinouts and electrical behavior on both processors and are routed directly between the 8086 and 8088 sockets:
* `CLK` (Pin 19), `RESET` (Pin 21), `GND` (Pins 1, 20), `VCC` (Pin 40), `MN/MX#` (Pin 33, tied to `GND`)
* `NMI` (Pin 17), `INTR` (Pin 18), `TEST#` (Pin 23)
* `QS1` (Pin 24), `QS0` (Pin 25), `LOCK#` (Pin 29), `RQ/GT1#` (Pin 30), `RQ/GT0#` (Pin 31)
