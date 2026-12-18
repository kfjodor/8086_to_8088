# Intel 8086 to 8088 Bus Bridge Adapter (Maximum Mode)

A compact hardware adapter that allows running a 16-bit **Intel 8086** CPU in an 8-bit **Intel 8088** motherboard socket (designed for IBM PC/XT and clones operating in **Maximum Mode** with an Intel 8288 bus controller).

The entire bus translation logic, address latching, byte steering, and wait-state finite state machine (FSM) are implemented inside a single 5V-native **Altera MAX 7000S CPLD (`EPM7128SLC84`)**, requiring zero external 74-series glue logic.

---

## 1. General Overview

While the Intel 8086 and Intel 8088 share an identical internal 16-bit architecture and a 20-bit physical address space (`A0–A19`, 1 MB), their external bus interfaces differ in two critical ways:

1. **Data Bus Width & Multiplexing:**
   * **Intel 8086:** Features a 16-bit multiplexed address/data bus (`AD0–AD15`) and a Bus High Enable (`BHE#`) signal to select between an even memory bank (`D0–D7`) and an odd memory bank (`D8–D15`).
   * **Intel 8088:** Features an 8-bit multiplexed address/data bus (`AD0–AD7`), while `A8–A19` remain dedicated non-multiplexed address lines throughout the entire bus cycle. All memory and I/O transfers occur sequentially over a single 8-bit data path (`D0–D7`).
2. **Bus Cycle Splitting:**
   * Whenever the 8086 performs a single-byte transfer (even or odd), the bridge routes the byte directly between the corresponding half of the 8086 data bus (`D0–D7` or `D8–D15`) and the motherboard's `D0–D7` lines in a single 4-clock (`T1–T4`) bus cycle.
   * Whenever the 8086 initiates an aligned 16-bit word transfer (`A0 = 0` and `BHE# = 0`), the CPLD pulls the CPU's `READY` line low to insert wait states (`Tw`), splits the operation into **two consecutive 8-bit bus cycles** on the 8088 motherboard (`A0 = 0` followed by `A0 = 1`), and reassembles the data before releasing `READY`.

---

## 2. Internal Architecture: Latches, Buffers & Byte Steering

All latching and bidirectional buffering are synthesized inside the CPLD macrocells and tri-state I/O pins:

### A. 20-Bit Address Latch (`A0–A19` & `BHE#`)
* **Cycle Detection (`T1`):** In Maximum Mode, the start of a bus cycle is detected when the status lines `S2:S0` transition from passive (`111`) to an active bus state.
* **Demultiplexing `AD8–AD15`:** Unlike the 8088, the 8086 switches `AD8–AD15` from address to data during `T2–T4`. The CPLD latches the full 20-bit address (`{A19:A16, AD15:AD0}`) and `BHE#` at the beginning of `T1`, continuously driving `XT_A8–XT_A19` onto the motherboard socket for the duration of the cycle.
* **`A0` Address Substitution:** During single-byte transfers or the first byte of a 16-bit word, `XT_AD0` outputs the latched `A0` during `T1`. During the second cycle of a 16-bit word transfer, the CPLD forces `XT_AD0 = 1` to address the adjacent odd byte (`Address + 1`).

### B. Bidirectional Data Buffers & Byte Steering
The CPLD dynamically routes data between `CPU_AD[15:0]` and `XT_AD[7:0]` based on `(A0, BHE#)` and the transfer direction:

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

*(Note: Unaligned 16-bit word transfers starting at an odd address `A0 = 1` are automatically split by the 8086 CPU itself into two consecutive single-byte cycles, which the bridge handles transparently as standard odd and even byte accesses).*

---

## 3. Maximum Mode Status Decoding Table (`S2, S1, S0`)

In Maximum Mode (`MN/MX# = GND`), the 8086 and 8088 share identical status encoding on pins `28, 27, 26` (`S2, S1, S0`), which drive the external **Intel 8288** bus controller:

| `S2` (Pin 28) | `S1` (Pin 27) | `S0` (Pin 26) | Bus Cycle Type | Bridge (CPLD) Behavior |
| :---: | :---: | :---: | :--- | :--- |
| **0** | **0** | **0** | Interrupt Acknowledge (`INTA`) | Passed through directly (single-byte cycle). |
| **0** | **0** | **1** | Read I/O Port (`IOR`) | Single cycle if 8-bit; split into 2 cycles with low-byte latching if 16-bit (`A0=0, BHE#=0`). |
| **0** | **1** | **0** | Write I/O Port (`IOW`) | Single cycle if 8-bit; split into 2 cycles (low byte then high byte) if 16-bit. |
| **0** | **1** | **1** | Halt (`HALT`) | Passed through directly. |
| **1** | **0** | **0** | Instruction Fetch (`CODE` / `MEMR`) | Single cycle if 8-bit; split into 2 memory read cycles if 16-bit. |
| **1** | **0** | **1** | Read Memory (`MEMR`) | Single cycle if 8-bit; split into 2 memory read cycles if 16-bit. |
| **1** | **1** | **0** | Write Memory (`MEMW`) | Single cycle if 8-bit; split into 2 memory write cycles if 16-bit. |
| **1** | **1** | **1** | **Passive (`PASSIVE`)** | Bus idle. Asserted by the CPLD for 1 clock cycle between split bytes to force the Intel 8288 to issue a new `ALE`. |

### Direct Pass-Through Signals
The following Maximum Mode signals have identical pinouts and electrical behavior on both processors and are routed directly between the 8086 and 8088 sockets:
* `CLK` (Pin 19), `RESET` (Pin 21), `GND` (Pins 1, 20), `VCC` (Pin 40), `MN/MX#` (Pin 33, tied to `GND`)
* `NMI` (Pin 17), `INTR` (Pin 18), `TEST#` (Pin 23)
* `QS1` (Pin 24), `QS0` (Pin 25), `LOCK#` (Pin 29), `RQ/GT1#` (Pin 30), `RQ/GT0#` (Pin 31)
