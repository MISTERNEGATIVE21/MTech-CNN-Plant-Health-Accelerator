#=============================================================================
# CNN Accelerator - Cadence ncsim TCL Control Script
# Purpose: Probe signals, run simulation, check assertions, save coverage
#=============================================================================

# ---------------------------------------------------------------------------
# Simulation Configuration
# ---------------------------------------------------------------------------
set DESIGN_NAME "cnn_accel_top"
set TB_MODULE   "tb_cnn_accel_top"

# ---------------------------------------------------------------------------
# Waveform Dumping Setup (SHM format)
# ---------------------------------------------------------------------------

# Create SHM database for waveform recording
database -open ${DESIGN_NAME}_shm -shm

# Probe top-level signals
probe -create ${TB_MODULE} -all -depth 1 -shm -database ${DESIGN_NAME}_shm

# Probe DUT top-level and internal signals
probe -create ${TB_MODULE}.dut -all -depth 2 -shm -database ${DESIGN_NAME}_shm

# Probe clock and reset specifically
probe -create ${TB_MODULE}.dut.clk -shm -database ${DESIGN_NAME}_shm
probe -create ${TB_MODULE}.dut.rst_n -shm -database ${DESIGN_NAME}_shm

# Probe convolution engine (critical path for verification)
probe -create ${TB_MODULE}.dut.conv_engine_inst -all -depth 3 \
      -shm -database ${DESIGN_NAME}_shm

# Probe MAC array (verify computation)
probe -create ${TB_MODULE}.dut.conv_engine_inst.mac_array_inst -all -depth 2 \
      -shm -database ${DESIGN_NAME}_shm

# Probe control unit (FSM verification)
probe -create ${TB_MODULE}.dut.ctrl_unit_inst -all -depth 3 \
      -shm -database ${DESIGN_NAME}_shm

# Probe memory interfaces
probe -create ${TB_MODULE}.dut.weight_mem_inst -all -depth 2 \
      -shm -database ${DESIGN_NAME}_shm
probe -create ${TB_MODULE}.dut.data_buffer_inst -all -depth 2 \
      -shm -database ${DESIGN_NAME}_shm
probe -create ${TB_MODULE}.dut.output_buffer_inst -all -depth 2 \
      -shm -database ${DESIGN_NAME}_shm

# Probe DMA interface
probe -create ${TB_MODULE}.dut.dma_if_inst -all -depth 2 \
      -shm -database ${DESIGN_NAME}_shm

# Probe configuration registers
probe -create ${TB_MODULE}.dut.config_reg_inst -all -depth 2 \
      -shm -database ${DESIGN_NAME}_shm

# ---------------------------------------------------------------------------
# Assertion Configuration
# ---------------------------------------------------------------------------

# Enable assertion reporting
assertion -verbose -global

# Set assertion action on failure: report and continue
assertion -action fail -global -recursive

# Set assertion fail action: print message and continue
set_assertion_property -global -action {print "ASSERTION FAILED at time %0t" $now}

# ---------------------------------------------------------------------------
# Breakpoint / Watchpoint Setup
# ---------------------------------------------------------------------------

# Stop simulation on fatal assertion failures
when -label assert_fail {/sim::/assertion_fail} {
    echo ">>> ASSERTION FAILURE DETECTED <<<"
    echo "  Time: $now"
    echo "  Stopping simulation..."
    stop
}

# ---------------------------------------------------------------------------
# Simulation Run Control
# ---------------------------------------------------------------------------

# Run initialization phase (reset sequence)
echo ">>> Running reset sequence..."
run 100ns

# Check that reset has properly initialized the design
# Monitor key signals after reset
when -label reset_check {$now == 100ns} {
    echo "  Reset check at time: $now"
    echo "  dut.rst_n = [examine ${TB_MODULE}.dut.rst_n]"
}

# Run main simulation
echo ">>> Running main simulation..."
run 10ms

# ---------------------------------------------------------------------------
# Mid-simulation Checks
# ---------------------------------------------------------------------------

# Check convolution engine activity periodically
when -label conv_check {$now > 1us && $now < 9ms} -every 1ms {
    set ctrl_state [examine ${TB_MODULE}.dut.ctrl_unit_inst.state]
    echo "  [format %.3f [expr {$now / 1ms}]]ms - Ctrl State: $ctrl_state"
}

# Check for stuck FSM
when -label stuck_check {$now > 5ms} -every 1ms {
    set ctrl_state [examine ${TB_MODULE}.dut.ctrl_unit_inst.state]
    if {$ctrl_state == "IDLE"} {
        # Check if stuck in IDLE after initial phase
        set active [examine ${TB_MODULE}.dut.ctrl_unit_inst.running]
        if {$active == 0} {
            echo "  WARNING: FSM in IDLE state, not running at time $now"
        }
    }
}

# ---------------------------------------------------------------------------
# Coverage Configuration
# ---------------------------------------------------------------------------

# Enable all coverage types
coverage -save -directive -fsm -toggle -branch -condition -assertion

# Define coverage exclusion for reset logic
coverage -exclude -instance ${TB_MODULE}.dut -fsm -toggle -pin rst_n
coverage -exclude -instance ${TB_MODULE}.dut -toggle -pin clk

# Define functional coverage groups for key operations
coverage -group -name "conv_ops" \
    -instance ${TB_MODULE}.dut.conv_engine_inst \
    -toggle -all

coverage -group -name "mem_ops" \
    -instance ${TB_MODULE}.dut.weight_mem_inst \
    -toggle -all

# ---------------------------------------------------------------------------
# Complete Simulation
# ---------------------------------------------------------------------------

# Run to completion (or use the time-based run above)
# run

# Check final assertion status
echo ""
echo "============================================"
echo "  Assertion Summary"
echo "============================================"
assertion -report -summary

# Save coverage data
echo ""
echo ">>> Saving coverage data..."
coverage -save -testname ${DESIGN_NAME}_sim

# Close SHM database
database -close ${DESIGN_NAME}_shm

# Final report
echo ""
echo "============================================"
echo "  Simulation Complete"
echo "============================================"
echo "  Total simulation time: $now"
echo "  Waveform saved in: ${DESIGN_NAME}_shm"
echo "============================================"

# Exit simulation
exit
