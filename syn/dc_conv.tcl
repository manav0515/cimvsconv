
# ---- user settings (edit paths / library names) ----
set DESIGN      conv_top
set CLK_PERIOD  3.5
set TAG         ${DESIGN}

set LIB_DIR     /home/achyut/Documents/minor/Workshop/ref/lib/stdcell_rvt
set LIB_FILE    saed32rvt_tt0p78vn40c.db
set SAIF_FILE   conv_sp50.saif
set SAIF_INST   tb_conv/dut

set search_path [list . $LIB_DIR /home/achyut/Documents/minor/RTL]
set target_library $LIB_FILE
set link_library   [list * $LIB_FILE]

define_design_lib WORK -path ./work

analyze -format verilog [list conv_top.v conv_weight_memory.v conv_mac.v \
                              conv_controller.v conv_out_reg.v]
#   CIM: analyze -format verilog [list imc_top.v compute_column.v weight_memory.v mult_unit.v]

elaborate $DESIGN
current_design $DESIGN
link
uniquify

create_clock -name clk -period $CLK_PERIOD [get_ports clk]
set_clock_uncertainty 0.05 [get_clocks clk]
set_input_delay  0.2 -clock clk [remove_from_collection [all_inputs] [get_ports clk]]
set_output_delay 0.2 -clock clk [all_outputs]
set_load 0.02 [all_outputs]
set_driving_cell -lib_cell NBUFFX2_RVT [remove_from_collection [all_inputs] [get_ports clk]]
set_false_path -from [get_ports rst_n]

compile_ultra

file mkdir reports
report_area        -hierarchy                   > reports/${TAG}_area.rpt
report_timing      -max_paths 5 -delay_type max > reports/${TAG}_timing.rpt
report_qor                                      > reports/${TAG}_qor.rpt
report_constraint  -all_violators               > reports/${TAG}_viol.rpt
report_reference                                > reports/${TAG}_cells.rpt

reset_switching_activity
read_saif -input $SAIF_FILE -instance $SAIF_INST -auto_map_names
report_power -hierarchy                         > reports/${TAG}_power.rpt

write -format verilog -hierarchy -output ${TAG}_netlist.v
write_sdc ${TAG}.sdc


