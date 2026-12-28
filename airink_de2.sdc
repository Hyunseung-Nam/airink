create_clock -name CLOCK_50 -period 20.000 [get_ports {CLOCK_50}]
# UART and switches are asynchronous and enter explicit two-flop synchronizers.
set_false_path -from [get_ports {husky_rx pc_rx reserved_switch reset_n}]
# Asynchronous serial/PWM/LED outputs have no receiving synchronous clock.
set_false_path -to [get_ports {husky_tx pc_tx reserved_output_0 reserved_output_1 heartbeat hand_present result_ready_led reserved_led cpu_halted packet_error}]
