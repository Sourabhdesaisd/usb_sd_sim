
package usb_phy_tb_pkg;

  import uvm_pkg::*;
  import usb_phy_pkg::*;

  `include "uvm_macros.svh"

  typedef enum logic [1:0] {
    USB_SPEED_LS       = 2'b00,
    USB_SPEED_FS       = 2'b01,
    USB_SPEED_HS       = 2'b10,
    USB_SPEED_RESERVED = 2'b11
  } usb_speed_e;

  typedef enum logic [1:0] {
    USB_LINE_SE0 = 2'b00,
    USB_LINE_K   = 2'b01,
    USB_LINE_J   = 2'b10,
    USB_LINE_SE1 = 2'b11
  } usb_line_state_e;


  // Randomized permutation used to guarantee all three supported speeds in
  // each three-packet window while preserving per-packet random selection.
  class usb_phy_speed_permutation extends uvm_object;
    `uvm_object_utils(usb_phy_speed_permutation)
    rand speed_t order[3];
    constraint c_valid_speed { foreach (order[i]) order[i] inside {LS,FS,HS}; }
    constraint c_unique_speed {
      order[0] != order[1];
      order[0] != order[2];
      order[1] != order[2];
    }
    function new(string name="usb_phy_speed_permutation"); super.new(name); endfunction
  endclass


  // --------------------------------------------------
  // PHY AGENT
  // --------------------------------------------------

  `include "../apb_agent/phy_transaction.sv"
  `include "../apb_agent/phy_agent_config.sv"
  `include "../apb_agent/phy_sequencer.sv"
  `include "../apb_agent/phy_simple_tx_seq.sv"
  `include "../apb_agent/phy_driver.sv"
  `include "../apb_agent/phy_monitor.sv"
  `include "../apb_agent/phy_agent.sv"


  // --------------------------------------------------
  // USB BFM AGENT
  // --------------------------------------------------

  `include "../serial_agent/usb_bfm_transaction.sv"
  `include "../serial_agent/usb_bfm_agent_config.sv"
  `include "../serial_agent/usb_bfm_sequencer.sv"
  `include "../serial_agent/usb_bfm_driver.sv"
  `include "../serial_agent/usb_bfm_monitor.sv"
  `include "../serial_agent/usb_bfm_agent.sv"


  // --------------------------------------------------
  // REFERENCE MODEL
  // --------------------------------------------------
  `include "../env/usb_phy_reference_model.sv"


  // --------------------------------------------------
  // SCOREBOARD
  // --------------------------------------------------

  `include "../serial_agent/usb_slave_model.sv"
  `include "../env/usb_phy_scb.sv"
  `include "../env/usb_phy_coverage.sv"


  // --------------------------------------------------
  // ENVIRONMENT
  // --------------------------------------------------

  `include "../env/usb_phy_env_config.sv"
  `include "../env/usb_phy_env.sv"


  // --------------------------------------------------
  // TESTS
  // --------------------------------------------------

  `include "../test/usb_phy_base_test.sv"
  `include "../test/usb_phy_tx_test.sv"
  // Standalone constrained-random TX and external-peer loopback tests.
  `include "../test/usb_phy_tx_random_test.sv"
  `include "../test/usb_phy_loopback_random_test.sv"
  `include "../test/usb_phy_slave_rx_test.sv"
  `include "../test/usb_phy_slave_turnaround_test.sv"
  `include "../test/usb_phy_full_path_test.sv"
  `include "../test/usb_phy_peer_replay_test.sv"
  `include "../test/usb_phy_random_path_test.sv"
  `include "../test/usb_phy_fault_test.sv"
  `include "../test/usb_phy_speed_switch_test.sv"
  `include "../test/usb_phy_reset_test.sv"
  `include "../test/usb_phy_back_to_back_test.sv"
  `include "../test/usb_phy_underrun_test.sv"
  `include "../test/usb_phy_cdr_test.sv"
  `include "../test/usb_phy_alignment_test.sv"
  `include "../test/usb_phy_elastic_buffer_test.sv"
  `include "../test/usb_phy_elastic_overflow_test.sv"
  `include "../test/usb_phy_rx_directed_test.sv"
  `include "../test/usb_phy_rx_error_corner_test.sv"
  `include "../test/usb_phy_tx_corner_test.sv"
  `include "../test/usb_phy_plan_tests.sv"

endpackage : usb_phy_tb_pkg


