##============================================================================
## Zedboard Constraints for CNN Plant Health Detector
## FPGA: XC7Z020-1CLG484
##============================================================================

## System Clock - 100 MHz (GCLK)
set_property PACKAGE_PIN Y9 [get_ports sys_clk]
set_property IOSTANDARD LVCMOS33 [get_ports sys_clk]
create_clock -period 10.000 -name sys_clk_pin -waveform {0 5} -add [get_ports sys_clk]

## Buttons (active-high on Zedboard)
set_property PACKAGE_PIN T18 [get_ports btn_reset]
set_property IOSTANDARD LVCMOS18 [get_ports btn_reset]
set_property PACKAGE_PIN P16 [get_ports btn_start]
set_property IOSTANDARD LVCMOS18 [get_ports btn_start]

## UART (USB-UART)
set_property PACKAGE_PIN Y4  [get_ports uart_rx]
set_property IOSTANDARD LVCMOS18 [get_ports uart_rx]
set_property PACKAGE_PIN V2  [get_ports uart_tx]
set_property IOSTANDARD LVCMOS18 [get_ports uart_tx]

## Status LED (LD0)
set_property PACKAGE_PIN T22 [get_ports led_status]
set_property IOSTANDARD LVCMOS33 [get_ports led_status]

## Result LEDs (LD1-LD4)
## LD1 = Unhealthy indicator (result bit 0)
## LD2 = Healthy indicator (result bit 1)
set_property PACKAGE_PIN T21 [get_ports {led_result[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[0]}]
set_property PACKAGE_PIN U22 [get_ports {led_result[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[1]}]
set_property PACKAGE_PIN U21 [get_ports {led_result[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[2]}]
set_property PACKAGE_PIN V22 [get_ports {led_result[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_result[3]}]

## Confidence LEDs (LD5-LD8)
set_property PACKAGE_PIN W22 [get_ports {led_conf[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[0]}]
set_property PACKAGE_PIN U19 [get_ports {led_conf[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[1]}]
set_property PACKAGE_PIN U14 [get_ports {led_conf[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[2]}]
set_property PACKAGE_PIN V14 [get_ports {led_conf[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_conf[3]}]

## Configuration options
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property CFGBVS VCCO [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]

## Timing constraints
set_clock_groups -asynchronous -group [get_clocks sys_clk_pin]
