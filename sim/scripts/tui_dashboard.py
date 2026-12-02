#!/usr/bin/env python3
import curses
import sys
import os
import subprocess
import time

class TUIDashboard:
    def __init__(self):
        self.menu_options = [
            ("💻 Run RTL Sim (Icarus Verilog)", self.run_iverilog_sim),
            ("⚡ Run Fast Sim (Verilator)", self.run_verilator_sim),
            ("🛠️ Run Yosys Synthesis (ASIC Top)", self.run_yosys_synth_asic),
            ("📐 Run ASIC Flow (RTL-to-GDS2)", self.run_asic_flow),
            ("🔍 Open Layout in KLayout", self.open_klayout),
            ("📊 View Validation Report", self.view_validation_report),
            ("❌ Exit TUI", self.exit_tui)
        ]
        self.current_selection = 0
        self.proj_dir = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

    def run(self, stdscr):
        # Setup curses
        curses.curs_set(0) # Hide cursor
        curses.start_color()
        
        # Color palettes
        curses.init_pair(1, curses.COLOR_CYAN, curses.COLOR_BLACK)   # Header / Borders
        curses.init_pair(2, curses.COLOR_BLACK, curses.COLOR_CYAN)   # Selected menu item
        curses.init_pair(3, curses.COLOR_GREEN, curses.COLOR_BLACK)  # Success / Highlights
        curses.init_pair(4, curses.COLOR_RED, curses.COLOR_BLACK)    # Errors / Warning
        curses.init_pair(5, curses.COLOR_YELLOW, curses.COLOR_BLACK) # Subtitles

        while True:
            stdscr.clear()
            height, width = stdscr.getmaxyx()
            
            # Check terminal size
            if height < 20 or width < 70:
                stdscr.addstr(0, 0, "Terminal too small! Must be at least 70x20.", curses.color_pair(4))
                stdscr.refresh()
                time.sleep(1)
                continue

            # Draw border
            stdscr.attron(curses.color_pair(1))
            stdscr.border()
            stdscr.attroff(curses.color_pair(1))

            # Header
            stdscr.attron(curses.color_pair(1) | curses.A_BOLD)
            stdscr.addstr(1, 4, "🍀 CNN PLANT HEALTH ACCELERATOR - DASHBOARD TUI 🍀")
            stdscr.attroff(curses.color_pair(1) | curses.A_BOLD)
            stdscr.hline(2, 2, curses.ACS_HLINE, width - 4)

            # Draw Menu Pane (Left Side)
            menu_width = 38
            stdscr.attron(curses.color_pair(5) | curses.A_BOLD)
            stdscr.addstr(3, 4, "SELECT AN ACTION:")
            stdscr.attroff(curses.color_pair(5) | curses.A_BOLD)

            for idx, (option, _) in enumerate(self.menu_options):
                x = 4
                y = 5 + idx * 2
                if idx == self.current_selection:
                    stdscr.attron(curses.color_pair(2))
                    stdscr.addstr(y, x, f" > {option.ljust(menu_width - 6)} ")
                    stdscr.attroff(curses.color_pair(2))
                else:
                    stdscr.addstr(y, x, f"   {option}")

            # Draw Vertical Splitter
            for y_line in range(3, height - 2):
                stdscr.addch(y_line, menu_width, curses.ACS_VLINE, curses.color_pair(1))

            # Draw Description Pane (Right Side)
            desc_start_x = menu_width + 3
            stdscr.attron(curses.color_pair(5) | curses.A_BOLD)
            stdscr.addstr(3, desc_start_x, "DESCRIPTION & DETAILS:")
            stdscr.attroff(curses.color_pair(5) | curses.A_BOLD)
            
            self.draw_description(stdscr, desc_start_x, height)

            # Footer / Status bar
            stdscr.hline(height - 3, 2, curses.ACS_HLINE, width - 4)
            stdscr.addstr(height - 2, 4, "[↑/↓] Navigate  [Enter] Select  [Q] Quit", curses.color_pair(1))

            stdscr.refresh()

            # Handle Keystrokes
            key = stdscr.getch()
            if key in [ord('q'), ord('Q')]:
                break
            elif key == curses.KEY_UP:
                self.current_selection = (self.current_selection - 1) % len(self.menu_options)
            elif key == curses.KEY_DOWN:
                self.current_selection = (self.current_selection + 1) % len(self.menu_options)
            elif key in [curses.KEY_ENTER, 10, 13]: # Enter key
                # Execute selected option
                _, func = self.menu_options[self.current_selection]
                func(stdscr)

    def draw_description(self, stdscr, start_x, height):
        desc_map = [
            [
                "Run cycle-accurate behavioral RTL simulation",
                "using Icarus Verilog (iverilog).",
                "",
                "This compiles the verilog code with the testbench,",
                "streams image data pixel-by-pixel, performs",
                "CNN inference, and validates the output classification",
                "scores against the reference model."
            ],
            [
                "Run fast simulation using Verilator.",
                "",
                "This compiles the design into a native C++ model",
                "for high-speed execution.",
                "Ideal for running large batch sizes of validation",
                "images very quickly (less than a second per run)."
            ],
            [
                "Run generic logic synthesis using Yosys.",
                "",
                "Compiles the synthesizable ASIC accelerator design",
                "into generic logic gates (AND, OR, MUX, DFF).",
                "Shows exact gate-level netlist statistics before",
                "mapping to standard cells."
            ],
            [
                "Run full physical design layout generation flow",
                "using SiliconCompiler and the SkyWater 130nm PDK.",
                "",
                "Executes logic synthesis, floorplanning, placement,",
                "clock-tree synthesis (CTS), routing, and exports the",
                "complete layout as a GDSII stream file."
            ],
            [
                "Launch KLayout Layout Viewer inside the container",
                "to visually inspect the synthesized GDSII silicon",
                "layout file (cnn_asic_top.gds).",
                "",
                "Requires X11/Wayland display permissions enabled."
            ],
            [
                "Display the validation report file",
                "containing performance comparisons between",
                "Verilog RTL, Verilator C++, and Python reference",
                "fixed-point execution."
            ],
            [
                "Quit the Text User Interface (TUI) dashboard."
            ]
        ]

        lines = desc_map[self.current_selection]
        for idx, line in enumerate(lines):
            if idx + 5 < height - 3:
                stdscr.addstr(5 + idx, start_x, line)

    def execute_command_fullscreen(self, stdscr, command, cwd=None):
        """Temporary suspend curses to run a shell command full screen"""
        curses.def_shell_mode()
        stdscr.clear()
        stdscr.refresh()
        
        # Clear screen on standard terminal
        os.system('clear')
        print(f"Running command: {' '.join(command)}")
        print("=" * 60)
        
        # Run command
        try:
            p = subprocess.Popen(command, cwd=cwd)
            p.wait()
        except KeyboardInterrupt:
            print("\nCommand interrupted by user.")
        except Exception as e:
            print(f"\nFailed to execute command: {e}")
            
        print("\n" + "=" * 60)
        input("Press Enter to return to the TUI Menu...")
        
        # Restore curses
        stdscr.clear()
        curses.reset_shell_mode()
        curses.curs_set(0)

    # --- Menu Actions ---

    def run_iverilog_sim(self, stdscr):
        cmd = ["bash", os.path.join(self.proj_dir, "sim", "scripts", "run_sim.sh"), "full"]
        cwd = os.path.join(self.proj_dir, "sim")
        self.execute_command_fullscreen(stdscr, cmd, cwd=cwd)

    def run_verilator_sim(self, stdscr):
        cmd = ["python3", os.path.join(self.proj_dir, "sim", "scripts", "interface.py")]
        cwd = os.path.join(self.proj_dir, "sim")
        self.execute_command_fullscreen(stdscr, cmd, cwd=cwd)

    def run_yosys_synth_asic(self, stdscr):
        # Run Yosys generic synthesis inside the container via osic wrapper
        cmd = ["osic", "yosys", "-s", "/foss/designs/asic/openroad/synth_generic.ys"]
        self.execute_command_fullscreen(stdscr, cmd, cwd=self.proj_dir)

    def run_asic_flow(self, stdscr):
        # Run full ASIC design flow inside the container via osic wrapper
        cmd = ["osic", "python3", "/foss/designs/asic/openroad/run_asic_flow.py"]
        self.execute_command_fullscreen(stdscr, cmd, cwd=os.path.join(self.proj_dir, "asic", "openroad"))

    def open_klayout(self, stdscr):
        # Open layout in KLayout via detached osic wrapper
        cmd = ["osic", "-d", "klayout", "/foss/designs/asic/openroad/cnn_asic_top.gds"]
        # Launch detached in background so TUI remains active
        try:
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            stdscr.addstr(18, 42, "KLayout layout opened in container!", curses.color_pair(3) | curses.A_BOLD)
            stdscr.refresh()
            time.sleep(1.5)
        except Exception as e:
            stdscr.addstr(18, 42, f"Failed: {e}", curses.color_pair(4) | curses.A_BOLD)
            stdscr.refresh()
            time.sleep(2)

    def view_validation_report(self, stdscr):
        # Simple text viewer
        report_path = os.path.join(self.proj_dir, "sim", "results", "cross_engine_validation.txt")
        if not os.path.exists(report_path):
            report_path = os.path.join(self.proj_dir, "asic", "openroad", "asic_report.txt")

        curses.def_shell_mode()
        stdscr.clear()
        stdscr.refresh()
        os.system('clear')

        print(f"Viewing file: {report_path}")
        print("=" * 60)
        
        try:
            with open(report_path, "r") as f:
                content = f.read()
            print(content)
        except Exception as e:
            print(f"Error opening report: {e}")

        print("\n" + "=" * 60)
        input("Press Enter to return to the TUI Menu...")
        
        stdscr.clear()
        curses.reset_shell_mode()
        curses.curs_set(0)

    def exit_tui(self, stdscr):
        sys.exit(0)

if __name__ == "__main__":
    tui = TUIDashboard()
    curses.wrapper(tui.run)
