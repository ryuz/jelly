
set_clock_groups -asynchronous -group clk_out1_design_1_clk_wiz_0_0 -group clk_out2_design_1_clk_wiz_0_0

# LED
set_property PACKAGE_PIN D5 [get_ports {led[0]}]
set_property PACKAGE_PIN D6 [get_ports {led[1]}]
set_property PACKAGE_PIN A5 [get_ports {led[2]}]
set_property PACKAGE_PIN B5 [get_ports {led[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[3]}]

# FPGA UART
set_property PACKAGE_PIN C19 [get_ports uart_tx]
set_property PACKAGE_PIN A20 [get_ports uart_rx]
set_property IOSTANDARD LVCMOS18 [get_ports uart_tx]
set_property IOSTANDARD LVCMOS18 [get_ports uart_rx]
