<!---
PROPOSAL (E6, 2026-11-29) for docs/info.md - staged submission copy, not the repository file.
Summarised from reports/2026-11-29_serv4_e6_ro_integ_01/BRINGUP.md.
-->

## How it works

A bit-serial RISC-V core (SERV, 4-bit datapath, RV32I subset with 4 general-purpose registers mapped to x10-x13)
fetches every instruction from an external SPI NOR flash (W25Q128JV on the QSPI Pmod) with the standard READ
command (0x03, mode 0, SCK = clk/2 = 10 MHz at 20 MHz). Stores to address 0x1C write a 16-bit output register
(CPU_OUT); stores to 0x20 write the TDC control register.

A time-to-digital converter (TDC) measures the interval between a START and a STOP edge. The delay line is a custom
hard macro (`tdc_core_d16`, 89.4 x 27.8 um): 16 custom delay cells, each tap sampled by a DFF on the rising edge of
STOP. Pre-layout simulation gives about 53 ps per stage (typical corner; 33-98 ps over ff-ss), i.e. a range of
about 0.85 ns. The source of START/STOP
is selected by MODE: external pins (ui[0]/ui[1]), an internal fixed-delay reference, or internal CPU timing probes.
The START and STOP selectors are built from identical cells, so that the same edge applied to both gives a code
near zero. The result (16 raw taps, 5-bit count, overflow) and the CPU output are read on uo[7:0] through the
register address on ui[4:2].

Two calibration ring oscillators (`tdc_ro_d8`, `tdc_ro_d16`) are built from one NAND2 and 8 or 16 copies of the
same custom delay cell as the TDC. Pre-layout estimates are about 1.08 GHz (D8) and 0.56 GHz (D16). Only one runs
at a time; a 20-bit ripple counter counts its periods during a gate window of exactly 2^W clock cycles. The
difference of the two periods, T16 - T8 = 2 x 8 x t_cell, gives the average delay of one cell (the TDC LSB)
independent of the NAND and output loading.

CTRL register (store to 0x20, data bits): [0] arm pulse, [2:1] PSEL (probe pair 0..3), [3] invert START,
[4] invert STOP, [5] START coarse delay on (about 18 LSB, for the ALU carry probe).
The ring oscillators are controlled from the pins only (MODE = 11, see below); the CPU has no access to them.

## How to test

1. Hold rst_n low. While rst_n is low all uio pins are inputs (uio_oe = 0), so the RP2040 can program the Pmod
   flash. The programming script must drive uio[4] (/WP) and uio[5] (/HOLD) high: the Pmod has no pull-ups on
   them. CS# lines have 10 kOhm pull-ups on the Pmod.
2. Program the flash with an image made by mkflash.py (word w at byte address 4w, little endian).
3. Release the RP2040 QSPI pins (high impedance), supply clk = 20 MHz (1-5 MHz for first tests), wait at least
   20 us after power-up (flash tVSL; 400 clocks at 20 MHz), then set rst_n high.
4. Set ADDR = 6/7 and read CPU_OUT on uo[7:0]. Expected values: a0_alive counts 1, 2, 3, ...; a3_x0 -> 0x00A5;
   c0_fib -> 0xB520; c0_gcd -> 0x0015; c0_crc8 -> 0x0041; c0_xorshift32 -> 0x4780; a4_fault_probe -> 0x005A with
   STATUS bit 4 = 1.
5. ADDR = 0 reads STATUS: bit0 done, bit1 valid, bit2 overflow, bit3 armed, bit4 CPU fault, bit5 RO done,
   bit7:6 MODE.
6. Ring oscillators without the CPU: set MODE = 11 (ui[6:5]), ui[0] = 0 (D8) or 1 (D16), ui[1] = 0 (window 256
   clocks) or 1 (window 4096 clocks), then make a rising edge on ARM (ui[7]). After about 300 (or 4200) clocks
   STATUS bit5 = 1 and ADDR = 4/5 give the count (ui[1] = 0: CNT[15:0]; ui[1] = 1: CNT[19:4]).
   f_RO = count x f_clk / 256 (or count x 16 x f_clk / 4096). t_cell = (1/f16 - 1/f8) / 16.

## External hardware

QSPI Pmod (v2.2) on the uio header: uio[0] flash CS#, uio[1] MOSI, uio[2] MISO, uio[3] SCK, uio[4]/uio[5] /WP and
/HOLD (driven high by the design), uio[6]/uio[7] PSRAM CS# (driven high). A pulse generator or a second board can
drive START/STOP on ui[0]/ui[1] for external TDC measurements. The RO measurement needs only the clock and the
ui/uo pins.
