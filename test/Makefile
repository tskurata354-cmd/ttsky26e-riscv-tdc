# Makefile
# See https://docs.cocotb.org/en/stable/quickstart.html for more info

# defaults
SIM ?= icarus
FST ?= -fst # Use more efficient FST format
TOPLEVEL_LANG ?= verilog
SRC_DIR = $(PWD)/../src
PROJECT_SOURCES = tt_top2.v tt_common.v serv_rf_small_top.v serv_rf_top.v serv_top.v serv_state.v serv_decode.v \
                  serv_immdec.v serv_compdec.v serv_aligner.v serv_alu.v serv_bufreg.v serv_bufreg2.v serv_csr.v \
                  serv_ctrl.v serv_debug.v serv_mem_if.v serv_rf_if.v serv_rf_ram.v serv_rf_ram_if.v

# Functional models of the TDC and RO hard macros (both RTL and gate level) and the SPI NOR flash model
MODEL_SOURCES = $(SRC_DIR)/macros/tdc_core_d16/tdc_core_d16_sim.v $(SRC_DIR)/macros/tdc_ro_d8/tdc_ro_d8_sim.v \
                $(SRC_DIR)/macros/tdc_ro_d16/tdc_ro_d16_sim.v $(PWD)/spi_nor_beh.v

ifneq ($(GATES),yes)

# RTL simulation (explicit SKY130 cells are behavioural without SKY130_CELLS):
SIM_BUILD				= sim_build/rtl
VERILOG_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))

else

# Gate level simulation:
SIM_BUILD				= sim_build/gl
COMPILE_ARGS    += -DGL_TEST
COMPILE_ARGS    += -DFUNCTIONAL
COMPILE_ARGS    += -DUSE_POWER_PINS
COMPILE_ARGS    += -DSIM
COMPILE_ARGS    += -DUNIT_DELAY=\#1
VERILOG_SOURCES += $(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd/verilog/primitives.v
VERILOG_SOURCES += $(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd/verilog/sky130_fd_sc_hd.v

# this gets copied in by the GDS action workflow
VERILOG_SOURCES += $(PWD)/gate_level_netlist.v

endif

VERILOG_SOURCES += $(MODEL_SOURCES)

# Allow sharing configuration between design and testbench via `include`:
COMPILE_ARGS 		+= -I$(SRC_DIR)

# Include the testbench sources:
VERILOG_SOURCES += $(PWD)/tb.v
TOPLEVEL = tb

# List test modules to run, separated by commas and without the .py suffix:
COCOTB_TEST_MODULES = test

# include cocotb's make rules to take care of the simulator setup
include $(shell cocotb-config --makefiles)/Makefile.sim
