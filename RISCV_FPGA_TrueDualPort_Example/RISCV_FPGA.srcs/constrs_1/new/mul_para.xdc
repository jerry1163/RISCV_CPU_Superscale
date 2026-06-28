# Clock input is already constrained by clk_wiz_sys.xdc on top-level port CLK_FPGA.
# This project no longer has a top-level port named clk, and duplicating CLK_FPGA
# here overrides the clock wizard constraint in Vivado 2019.2.
