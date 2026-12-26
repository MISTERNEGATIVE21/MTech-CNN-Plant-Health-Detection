##============================================================================
## ZedBoard Constraints for cnn_industrial_zedboard_top (xc7z020-1clg484)
##============================================================================

## 100 MHz System Clock (GCLK) -> divided internally by 2 to 50 MHz cnn_clk
set_property PACKAGE_PIN Y9 [get_ports sys_clk]
set_property IOSTANDARD LVCMOS33 [get_ports sys_clk]
create_clock -period 10.000 -name sys_clk_pin -waveform {0 5} [get_ports sys_clk]

## Derived 25 MHz CNN Clock (100 MHz / 4 for clean half-cycle negedge BRAM timing)
create_generated_clock -name cnn_clk_gen -source [get_ports sys_clk] -divide_by 4 [get_pins {clk_div_reg[1]/Q}]

## Buttons (active-high on ZedBoard)
set_property PACKAGE_PIN T18 [get_ports btn_reset]
set_property IOSTANDARD LVCMOS18 [get_ports btn_reset]
set_property PACKAGE_PIN P16 [get_ports btn_start]
set_property IOSTANDARD LVCMOS18 [get_ports btn_start]

## UART via ZedBoard Pmod JA1/JA2 (Bank 13 = 3.3V PL pins)
set_property PACKAGE_PIN Y11 [get_ports uart_rx]
set_property IOSTANDARD LVCMOS33 [get_ports uart_rx]
set_property PACKAGE_PIN AA11 [get_ports uart_tx]
set_property IOSTANDARD LVCMOS33 [get_ports uart_tx]

## Status & Result LEDs (LD0-LD8)
set_property PACKAGE_PIN T22 [get_ports led_status]
set_property IOSTANDARD LVCMOS33 [get_ports led_status]

set_property PACKAGE_PIN T21 [get_ports {led_result[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[0]}]
set_property PACKAGE_PIN U22 [get_ports {led_result[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[1]}]
set_property PACKAGE_PIN U21 [get_ports {led_result[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[2]}]
set_property PACKAGE_PIN V22 [get_ports {led_result[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[3]}]

set_property PACKAGE_PIN W22 [get_ports {led_conf[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[0]}]
set_property PACKAGE_PIN U19 [get_ports {led_conf[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[1]}]
set_property PACKAGE_PIN U14 [get_ports {led_conf[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[2]}]
set_property PACKAGE_PIN V14 [get_ports {led_conf[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[3]}]

## Configuration Options
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property CFGBVS VCCO [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
