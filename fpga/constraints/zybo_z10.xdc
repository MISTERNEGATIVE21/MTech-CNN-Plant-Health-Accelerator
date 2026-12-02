##============================================================================
## Zybo Z10 Constraints for CNN Plant Health Detector
## FPGA: XC7Z010-1CLG400C
##============================================================================

## System Clock - 125 MHz (GCLK)
set_property PACKAGE_PIN H16 [get_ports sys_clk]
set_property IOSTANDARD LVCMOS33 [get_ports sys_clk]
create_clock -period 8.000 -name sys_clk_pin -waveform {0 4} -add [get_ports sys_clk]

## Buttons (active-high on Zybo Z10)
set_property PACKAGE_PIN G15 [get_ports btn_reset]
set_property IOSTANDARD LVCMOS18 [get_ports btn_reset]
set_property PACKAGE_PIN P15 [get_ports btn_start]
set_property IOSTANDARD LVCMOS18 [get_ports btn_start]

## UART
set_property PACKAGE_PIN Y6  [get_ports uart_rx]
set_property IOSTANDARD LVCMOS18 [get_ports uart_rx]
set_property PACKAGE_PIN T10 [get_ports uart_tx]
set_property IOSTANDARD LVCMOS18 [get_ports uart_tx]

## Status LED (LD0)
set_property PACKAGE_PIN M14 [get_ports led_status]
set_property IOSTANDARD LVCMOS33 [get_ports led_status]

## Result LEDs (LD1-LD4)
## LD1 = Unhealthy indicator (result bit 0)
## LD2 = Healthy indicator (result bit 1)
## LD3 = result bit 2
## LD4 = result bit 3
set_property PACKAGE_PIN M15 [get_ports {led_result[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[0]}]
set_property PACKAGE_PIN G14 [get_ports {led_result[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[1]}]
set_property PACKAGE_PIN D18 [get_ports {led_result[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[2]}]
set_property PACKAGE_PIN P16 [get_ports {led_result[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[3]}]

## Confidence LEDs (LD5-LD8)
set_property PACKAGE_PIN K15 [get_ports {led_conf[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[0]}]
set_property PACKAGE_PIN J15 [get_ports {led_conf[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[1]}]
set_property PACKAGE_PIN N16 [get_ports {led_conf[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[2]}]
set_property PACKAGE_PIN L14 [get_ports {led_conf[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[3]}]

## Configuration options
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property CFGBVS VCCO [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]

## Timing constraints
set_clock_groups -asynchronous -group [get_clocks sys_clk_pin]
