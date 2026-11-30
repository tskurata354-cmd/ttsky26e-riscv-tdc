# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0
# tt_um_tskurata354_serv4_tdc: CPU fetch from SPI flash + TDC external-mode + RO calibration (MODE=11) tests.

import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, Timer

GL = os.environ.get("GATES") == "yes"


async def reset(dut, cycles=420):
    """20 MHz clock; rst_n low for >= 20 us (flash tVSL) like the bring-up procedure."""
    cocotb.start_soon(Clock(dut.clk, 50, unit="ns").start())
    dut.ena.value = 1
    dut.ui_in.value = 0x18  # ADDR = 6 (CPU_OUT low byte), MODE = 00, ARM = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, cycles)
    assert int(dut.uio_oe.value) == 0x00, "all uio must be inputs while rst_n is low"
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 2)
    assert int(dut.uio_oe.value) == 0xFB


async def read_reg(dut, addr, keep):
    dut.ui_in.value = (keep & 0xE3) | (addr << 2)
    await Timer(5, unit="ns")
    return int(dut.uo_out.value)


@cocotb.test()
async def test_cpu_a3_x0(dut):
    """SERV fetches a3_x0 from the flash model and writes 0x00A5 to CPU_OUT (ADDR 6/7)."""
    await reset(dut)
    for _ in range(80):
        await ClockCycles(dut.clk, 100)
        lo = await read_reg(dut, 6, 0)
        hi = await read_reg(dut, 7, 0)
        if (hi << 8 | lo) == 0x00A5:
            break
    assert (hi << 8 | lo) == 0x00A5, f"CPU_OUT = {hi << 8 | lo:#06x}"
    st = await read_reg(dut, 0, 0)
    assert (st & 0x10) == 0, "unexpected CPU fault"


@cocotb.test()
async def test_tdc_external(dut):
    """MODE=00: START on ui_in[0], STOP on ui_in[1] after dt; RAW must be a thermometer code, ENC = popcount."""
    await reset(dut)
    last = 0
    for dt_ps in (0, 200, 400, 600, 900):
        dut.ui_in.value = 0x00
        await ClockCycles(dut.clk, 4)
        dut.ui_in.value = 0x80          # ARM rising
        await ClockCycles(dut.clk, 4)
        dut.ui_in.value = 0x00
        await ClockCycles(dut.clk, 4)
        await Timer(7, unit="ns")
        dut.ui_in.value = 0x01          # START
        if dt_ps:
            await Timer(dt_ps, unit="ps")
        dut.ui_in.value = 0x03          # STOP
        await ClockCycles(dut.clk, 8)
        st = await read_reg(dut, 0, 0x03)
        raw = await read_reg(dut, 1, 0x03) | (await read_reg(dut, 2, 0x03) << 8)
        enc = await read_reg(dut, 3, 0x03)
        dut._log.info(f"dt={dt_ps} ps status={st:#04x} raw={raw:#06x} enc={enc}")
        assert st & 0x01, "done not set"
        assert enc == bin(raw).count("1")
        assert raw & (raw + 1) == 0, "RAW is not a thermometer code"
        assert enc >= last, "code not monotonic in dt"
        if not GL:
            assert enc == min(16, dt_ps // 53), f"RTL model: expected {min(16, dt_ps // 53)}"
        last = enc


async def ro_measure(dut, sel, long_win):
    """MODE=11, ARM rising edge: measure RO D8 (sel=0) or D16 (sel=1); returns (status, 16-bit count)."""
    keep = 0x60 | (0x02 if long_win else 0) | (0x01 if sel else 0)   # MODE=11, ui_in[1]=window, ui_in[0]=select
    dut.ui_in.value = keep
    await ClockCycles(dut.clk, 4)
    dut.ui_in.value = keep | 0x80                                     # ARM rising
    await ClockCycles(dut.clk, 4)
    dut.ui_in.value = keep
    await ClockCycles(dut.clk, (4096 if long_win else 256) + 40)
    st = await read_reg(dut, 0, keep)
    cnt = await read_reg(dut, 4, keep) | (await read_reg(dut, 5, keep) << 8)
    return st, cnt


@cocotb.test()
async def test_ro_calibration(dut):
    """MODE=11: count RO periods in a 256-clk window (functional RO models). D16 must be slower than D8."""
    await reset(dut)
    res = {}
    for sel in (0, 1):
        st, cnt = await ro_measure(dut, sel, False)
        dut._log.info(f"RO {'D16' if sel else 'D8'}: status={st:#04x} count={cnt}")
        assert st & 0x20, "RO done (STATUS bit5) not set"
        res[sel] = cnt
    # model: half period 0.464 / 0.888 ns (RTL) or 4.64 / 8.88 ns (gate level); window 256 x 50 ns
    half = (4.64, 8.88) if GL else (0.464, 0.888)
    for sel in (0, 1):
        exp = 256 * 50.0 / (2 * half[sel])
        assert abs(res[sel] - exp) <= 0.01 * exp + 2, f"count {res[sel]} vs expected {exp:.0f}"
    assert res[1] < res[0], "D16 must oscillate slower than D8"
