
class usb_phy_base_test extends uvm_test;

  `uvm_component_utils(usb_phy_base_test)

  // --------------------------------------------------
  // Environment configuration and environment handles
  // --------------------------------------------------

  usb_phy_env_config env_cfg;
  usb_phy_env        env;

  // --------------------------------------------------
  // Constructor
  // --------------------------------------------------

  function new(
    string name = "usb_phy_base_test",
    uvm_component parent = null
  );
    super.new(name, parent);
  endfunction

  // --------------------------------------------------
  // Build phase
  // --------------------------------------------------

  function void build_phase(uvm_phase phase);

    super.build_phase(phase);

    // Get environment configuration created by top_tb.
    if (!uvm_config_db#(usb_phy_env_config)::get(
          this,
          "",
          "env_cfg",
          env_cfg
        )) begin

      `uvm_fatal(
        "BASE_TEST",
        "Cannot get env_cfg from uvm_config_db. Check top_tb."
      )

    end

    // Check configuration handle.
    if (env_cfg == null) begin

      `uvm_fatal(
        "BASE_TEST",
        "Environment configuration handle is NULL."
      )

    end

    // At least one verification component must be enabled.
    if (!env_cfg.enable_phy_agent &&
        !env_cfg.enable_usb_bfm_agent &&
        !env_cfg.enable_scoreboard) begin

      `uvm_fatal(
        "BASE_TEST",
        "PHY agent, USB BFM agent and scoreboard are all disabled."
      )

    end

    // Pass configuration to the environment.
    uvm_config_db#(usb_phy_env_config)::set(
      this,
      "env",
      "cfg",
      env_cfg
    );

    // Create UVM environment.
    env = usb_phy_env::type_id::create(
      "env",
      this
    );

    `uvm_info(
      "BASE_TEST",
      "USB PHY base test build phase completed.",
      UVM_LOW
    )

  endfunction

  // --------------------------------------------------
  // Connect phase
  // --------------------------------------------------

  function void connect_phase(uvm_phase phase);

    super.connect_phase(phase);

    `uvm_info(
      "BASE_TEST",
      "USB PHY base test connect phase completed.",
      UVM_LOW
    )

  endfunction

  // --------------------------------------------------
  // Start of simulation
  // --------------------------------------------------
  // The current PHY has no HS recovered sample-valid path. Keep HS peer
  // packets scoreable so any test that drives valid HS RX traffic will fail
  // when the DUT does not return the expected SIE bytes. This is intentionally
  // not a waiver or a skip.
  function void start_of_simulation_phase(uvm_phase phase);
    super.start_of_simulation_phase(phase);

    if (env_cfg != null) begin
      if (env == null || env.usb_ag == null || env.scoreboard == null)
        `uvm_fatal("BASE_TEST", "RX peer scoring requires USB peer and scoreboard")
      // Enable HS expected-byte checking for every test, including tests that
      // change speed at packet boundaries after simulation has started.
      env.usb_ag.score_hs_rx = 1'b1;
      `uvm_info("BASE_TEST",
        "Expected-byte checking enabled for LS/FS/HS. Missing HS RX behavior is a failure, not a waiver.", UVM_LOW)
    end
  endfunction

  // --------------------------------------------------
  // End of elaboration phase
  // --------------------------------------------------

  function void end_of_elaboration_phase(
    uvm_phase phase
  );

    super.end_of_elaboration_phase(phase);

    `uvm_info(
      "BASE_TEST",
      "Printing USB PHY UVM testbench topology.",
      UVM_LOW
    )

    uvm_top.print_topology();

  endfunction

  // --------------------------------------------------
  // Run phase
  // --------------------------------------------------

    task run_phase(uvm_phase phase);
    
      phase.raise_objection(this);
    
      `uvm_info(
        "BASE_TEST",
        "USB PHY base test started",
        UVM_LOW
      )
    
      // Wait until reset is released by top_tb.
      wait (env_cfg.phy_cfg.vif.rst_n === 1'b1);
    
      `uvm_info(
        "BASE_TEST",
        "DUT reset released",
        UVM_LOW
      )
    
      // Allow one clock after reset release.
      @(posedge env_cfg.phy_cfg.vif.clk);
    
      `uvm_info(
        "BASE_TEST",
        "USB PHY base test completed",
        UVM_LOW
      )
    
      phase.drop_objection(this);
    
    endtask
  // Change speed only when both directions and the external peer are idle.
  // Updates the live virtual interface and both agent configuration objects.
  task automatic select_speed_when_idle(input speed_t next_speed,
                                        input int unsigned timeout_cycles=100000);
    virtual usb_phy_if #(8) vif;
    virtual usb_bus_if bus_vif;
    int unsigned waited;
    vif = env_cfg.phy_cfg.vif;
    bus_vif = env_cfg.usb_bfm_cfg.bus_vif;
    waited = 0;
    while ((vif.tx_valid === 1'b1 || vif.RxActive === 1'b1 ||
            vif.RxValid === 1'b1 || bus_vif.device_oe === 1'b1) &&
           waited < timeout_cycles) begin
      @(posedge vif.clk);
      waited++;
    end
    if (vif.tx_valid === 1'b1 || vif.RxActive === 1'b1 ||
        vif.RxValid === 1'b1 || bus_vif.device_oe === 1'b1)
      `uvm_fatal("USB_SPEED_SWITCH",$sformatf(
        "Refusing speed change to %s: bus did not become quiescent in %0d clocks",
        next_speed.name(),timeout_cycles))
    if (!(next_speed inside {LS,FS,HS}))
      `uvm_fatal("USB_SPEED_SWITCH","Invalid packet speed request")
    @(negedge vif.clk);
    env_cfg.set_speed(next_speed);
    vif.usb_speed = next_speed;
    repeat (8) @(posedge vif.clk);
    `uvm_info("USB_SPEED_SWITCH",$sformatf(
      "Packet speed changed legally to %s after %0d idle clocks",
      next_speed.name(),waited),UVM_LOW)
  endtask

  // --------------------------------------------------
  // Report phase
  // --------------------------------------------------

  function void report_phase(uvm_phase phase);

    super.report_phase(phase);

    `uvm_info(
      "BASE_TEST",
      "USB PHY base test completed.",
      UVM_LOW
    )

  endfunction

endclass

