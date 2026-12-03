// Test-plan-specific USB 2.0 PHY tests.
// Each class below is independently selectable with +UVM_TESTNAME. Where an
// existing directed regression already implements the scenario, a dedicated
// plan-ID class inherits that tested sequence rather than duplicating drivers.

// -----------------------------------------------------------------------------
// Shared random RX packet configuration. The test selects speed independently
// per packet; all other packet attributes are randomized here.
// -----------------------------------------------------------------------------
class usb_phy_rx_rand_cfg extends uvm_object;
  `uvm_object_utils(usb_phy_rx_rand_cfg)
  typedef enum bit [2:0] {RX_RANDOM, RX_ZERO, RX_ONES, RX_ALT, RX_DENSE} rx_pattern_e;
  rand speed_t speed;
  rand byte unsigned payload[];
  rand rx_pattern_e pattern;
  rand int unsigned phase_cycles;
  rand int unsigned jitter_cycles;
  rand int unsigned idle_gap_cycles;
  rand bit sof_eop;

  constraint c_speed { speed inside {LS,FS,HS}; }
  constraint c_length { payload.size() inside {[1:256]}; }
  constraint c_pattern {
    if (pattern == RX_ZERO) foreach (payload[i]) payload[i] == 8'h00;
    if (pattern == RX_ONES) foreach (payload[i]) payload[i] == 8'hff;
    if (pattern == RX_ALT) foreach (payload[i]) payload[i] == ((i%2) ? 8'haa : 8'h55);
    if (pattern == RX_DENSE) foreach (payload[i]) payload[i] == ((i%2) ? 8'hff : 8'h7f);
  }
  // Integer-clock jitter is a characterization stimulus, not automatically
  // considered USB-compliant. The normal RX random test stays at nominal rate.
  constraint c_timing { phase_cycles inside {[0:7]}; jitter_cycles == 0; idle_gap_cycles inside {[0:8]}; }
  constraint c_eop { if (speed != HS) sof_eop == 0; else sof_eop dist {0:=8,1:=2}; }
  function new(string name="usb_phy_rx_rand_cfg"); super.new(name); endfunction
endclass

class usb_phy_fault_rand_cfg extends uvm_object;
  `uvm_object_utils(usb_phy_fault_rand_cfg)
  rand int unsigned fault_kind;
  rand int unsigned fault_position;
  rand int unsigned recovery_gap_cycles;
  rand byte unsigned payload[];
  constraint c_fault { fault_kind inside {1,2,3}; }
  constraint c_length { payload.size() inside {[4:32]}; }
  constraint c_position { fault_position inside {[0:payload.size()-1]}; }
  constraint c_stuff_fault_run {
    if (fault_kind==2) foreach(payload[i]) payload[i]==8'hff;
  }
  constraint c_recovery_gap { recovery_gap_cycles inside {[0:8]}; }
  function new(string name="usb_phy_fault_rand_cfg"); super.new(name); endfunction
endclass


// Dedicated sequence for PHY-02. It preserves a legal source-side valid/data/
// tag contract while sweeping accepted byte counts and the first-byte phase.
// The PHY driver holds VALID and all byte metadata until READY+SIE_CLK_EN.
class usb_phy_sie_protocol_seq extends uvm_sequence #(phy_transaction);
  `uvm_object_utils(usb_phy_sie_protocol_seq)
  speed_t packet_speed = FS;
  int unsigned packet_length = 1;
  int unsigned first_delay_cycles = 0;
  int unsigned transaction_id_base = 0;
  function new(string name="usb_phy_sie_protocol_seq"); super.new(name); endfunction
  virtual task body();
    phy_transaction req;
    if (!(packet_speed inside {LS,FS,HS}) || packet_length==0)
      `uvm_fatal("SIE_PROTOCOL_SEQ","Invalid speed or zero packet length")
    for (int unsigned i=0;i<packet_length;i++) begin
      req=phy_transaction::type_id::create($sformatf("sie_protocol_byte_%0d",i));
      start_item(req);
      req.speed=packet_speed;
      req.valid=1'b1;
      req.ready=1'b0;
      req.sop=(i==0);
      req.eop=(i==packet_length-1);
      req.sof_packet=1'b0;
      req.delay_cycles=(i==0)?first_delay_cycles:0;
      req.valid_gap_cycles=0;
      req.transaction_id=transaction_id_base+i;
      req.rx_error=1'b0;
      req.rx_stuff_err=1'b0;
      req.rx_align_err=1'b0;
      req.rx_line_err=1'b0;
      req.rx_sync_err=1'b0;
      req.rx_bus_reset=1'b0;
      req.rx_eb_overflow=1'b0;
      if (!req.randomize(data))
        `uvm_fatal("SIE_PROTOCOL_SEQ",$sformatf("Payload randomization failed for byte %0d",i))
      finish_item(req);
    end
  endtask
endclass

// -----------------------------------------------------------------------------
// PHY-01: reset, clock and speed-mode reset baseline.
// -----------------------------------------------------------------------------
class usb_phy_reset_clock_mode_test extends usb_phy_reset_test;
  `uvm_component_utils(usb_phy_reset_clock_mode_test)
  function new(string name="usb_phy_reset_clock_mode_test", uvm_component parent=null);
    super.new(name,parent);
  endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_01","PHY-01 RESET_CLK_MODE: power-on/reset behavior at selected speed",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-02: accepted-byte handshakes, direct-PISO ready and stable SIE data.
class usb_phy_tx_sie_protocol_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_tx_sie_protocol_test)
  function new(string name="usb_phy_tx_sie_protocol_test", uvm_component parent=null);
    super.new(name,parent);
  endfunction
  virtual task run_phase(uvm_phase phase);
    usb_phy_sie_protocol_seq seq;
    int unsigned lengths[5]='{1,2,3,16,64};
    int unsigned accepted_before,bytes_before,packets_before,expected_bytes;
    int unsigned timeout,case_index;
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    if(env.phy_ag==null || env.phy_ag.sequencer==null ||
       env.scoreboard==null || env.tx_wire_checker==null)
      `uvm_fatal("PHY_02","PHY sequencer, scoreboard and public-pin checker are required")
    accepted_before=env.scoreboard.tx_handshake_count;
    bytes_before=env.scoreboard.serial_tx_bytes_checked;
    packets_before=env.tx_wire_checker.packets_checked;
    expected_bytes=0;
    for(case_index=0;case_index<5;case_index++) begin
      seq=usb_phy_sie_protocol_seq::type_id::create($sformatf("sie_len_%0d",lengths[case_index]));
      seq.packet_speed=env_cfg.speed;
      seq.packet_length=lengths[case_index];
      seq.first_delay_cycles=case_index%8;
      seq.transaction_id_base=case_index*256;
      `uvm_info("PHY_02_CASE",$sformatf("speed=%s length=%0d first_valid_delay=%0d clocks; valid remains asserted until handshake",env_cfg.speed.name(),seq.packet_length,seq.first_delay_cycles),UVM_LOW)
      seq.start(env.phy_ag.sequencer);
      expected_bytes+=seq.packet_length;
      timeout=0;
      while((env.tx_wire_checker.packets_checked<packets_before+case_index+1 ||
             env.scoreboard.serial_tx_bytes_checked<bytes_before+expected_bytes) &&
            timeout<2_000_000) begin
        @(posedge env_cfg.phy_cfg.vif.clk); timeout++;
      end
      if(env.tx_wire_checker.packets_checked!=packets_before+case_index+1)
        `uvm_error("PHY_02_WIRE",$sformatf("Length case %0d did not complete a pin-level packet",lengths[case_index]))
      if(env.scoreboard.serial_tx_bytes_checked!=bytes_before+expected_bytes)
        `uvm_error("PHY_02_BYTE_COUNT",$sformatf("Accepted-byte sequence mismatch after length %0d: expected_delta=%0d actual_delta=%0d",lengths[case_index],expected_bytes,env.scoreboard.serial_tx_bytes_checked-bytes_before))
    end
    if(env.scoreboard.tx_handshake_count-accepted_before!=expected_bytes)
      `uvm_error("PHY_02_ACCEPT_COUNT",$sformatf("SIE accept count expected=%0d actual=%0d",expected_bytes,env.scoreboard.tx_handshake_count-accepted_before))
    phase.drop_objection(this);
  endtask
endclass

// PHY-03: independent SYNC/NRZI/stuffing pin-level oracle.
class usb_phy_tx_encoding_test extends usb_phy_tx_corner_test;
  `uvm_component_utils(usb_phy_tx_encoding_test)
  function new(string name="usb_phy_tx_encoding_test", uvm_component parent=null);
    super.new(name,parent);
  endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_03","PHY-03 TX_SYNC_NRZI_STUFF: independent line-symbol oracle",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-04: speed-specific EOP/SOF EOP and release checks.
class usb_phy_tx_eop_packet_test extends usb_phy_tx_corner_test;
  `uvm_component_utils(usb_phy_tx_eop_packet_test)
  function new(string name="usb_phy_tx_eop_packet_test", uvm_component parent=null);
    super.new(name,parent);
  endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_04","PHY-04 TX_EOP_SOF: EOP adjacency, HS normal/SOF EOP",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-05: CDR lock/recovery with external asynchronous peer input.
class usb_phy_cdr_lock_recovery_test extends usb_phy_cdr_test;
  `uvm_component_utils(usb_phy_cdr_lock_recovery_test)
  function new(string name="usb_phy_cdr_lock_recovery_test", uvm_component parent=null);
    super.new(name,parent);
  endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_05","PHY-05 CDR_ACQUIRE: external packet acquisition/recovery",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-06: phase sweep; all speeds are attempted, including unsupported HS RX.
class usb_phy_cdr_timing_stress_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_cdr_timing_stress_test)
  function new(string name="usb_phy_cdr_timing_stress_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  virtual task run_phase(uvm_phase phase);
    usb_slave_packet_seq packet;
    byte unsigned bytes[$];
    int unsigned period, before_eop, timeout;
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    period=env_cfg.usb_bfm_cfg.default_bit_time_cycles;
    env.scoreboard.require_expected_rx=1;
    bytes.push_back(8'h2d); bytes.push_back(8'hff); bytes.push_back(8'h55);
    for(int phase_idx=0; phase_idx<8; phase_idx++) begin
      packet=usb_slave_packet_seq::type_id::create($sformatf("cdr_phase_%0d",phase_idx));
      packet.packet_speed=env_cfg.speed;
      packet.packet_id=env.usb_ag.next_packet_id++;
      packet.cdr_phase_cycles=phase_idx;
      packet.score_packet=1;
      foreach(bytes[i]) packet.payload.push_back(bytes[i]);
      before_eop=env.scoreboard.rx_eop_count;
      `uvm_info("CDR_PHASE",$sformatf("PHY-06 speed=%s phase=%0d clocks",env_cfg.speed.name(),phase_idx),UVM_LOW)
      packet.start(env.usb_ag.sequencer);
      timeout=0;
      while(env.scoreboard.rx_eop_count==before_eop && timeout<period*40+10000) begin
        @(posedge env_cfg.phy_cfg.vif.clk); timeout++;
      end
      if(env.scoreboard.rx_eop_count==before_eop)
        `uvm_error("CDR_PHASE",$sformatf("No RX completion at source phase %0d, speed=%s",phase_idx,env_cfg.speed.name()))
      repeat(period*3) @(posedge env_cfg.phy_cfg.vif.clk);
    end
    if(env_cfg.speed==HS)
      `uvm_error("CDR_HS_GAP","HS CDR acquisition is mandatory in this test but the supplied top has no HS recovered-sample path")
    `uvm_error("CDR_TIMING_RESOLUTION_GAP","The available digital BFM has integer system-clock timing only; the specified fine-grain source-frequency offset/jitter sweep cannot be represented for FS/HS with the required tolerance. Add a fractional-phase/ppm source model before sign-off.")
    phase.drop_objection(this);
  endtask
endclass

// PHY-07: legal packets, payload byte ordering and packet boundary markers.
class usb_phy_rx_valid_packet_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_rx_valid_packet_test)
  function new(string name="usb_phy_rx_valid_packet_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  virtual task run_phase(uvm_phase phase);
    usb_slave_packet_seq packet;
    byte unsigned payload[$];
    int unsigned lengths[5]='{1,2,3,16,64};
    int unsigned period,old_eop,old_bytes,timeout,case_index;
    longint unsigned max_wait;
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    if(env.usb_ag==null || env.usb_ag.sequencer==null || env.scoreboard==null)
      `uvm_fatal("PHY_07","External peer and RX scoreboard are required")
    env.scoreboard.require_expected_rx=1'b1;
    env.usb_ag.score_hs_rx=1'b1;
    period=env_cfg.usb_bfm_cfg.default_bit_time_cycles;
    // The test-plan row explicitly asks for a zero-byte case. This byte-level
    // peer contract requires at least one octet and does not define PID/CRC
    // ownership for an empty payload; report the gap instead of fabricating it.
    `uvm_error("PHY_07_ZERO_LENGTH_GAP","Zero-data packet cannot be represented by the supplied byte-level peer/API contract; PID/CRC ownership is unspecified. This mandatory scenario remains NOT VERIFIED.")
    for(case_index=0;case_index<5;case_index++) begin
      payload.delete();
      for(int unsigned j=0;j<lengths[case_index];j++) begin
        case(case_index%4)
          0:payload.push_back($urandom_range(0,255));
          1:payload.push_back(8'h00);
          2:payload.push_back(8'hff);
          default:payload.push_back((j%2)?8'haa:8'h55);
        endcase
      end
      packet=usb_slave_packet_seq::type_id::create($sformatf("rx_valid_%0d",lengths[case_index]));
      packet.packet_speed=env_cfg.speed;
      packet.packet_id=env.usb_ag.next_packet_id++;
      packet.score_packet=1;
      packet.cdr_phase_cycles=case_index%8;
      foreach(payload[j]) packet.payload.push_back(payload[j]);
      old_eop=env.scoreboard.rx_eop_count;
      old_bytes=env.scoreboard.rx_byte_count;
      `uvm_info("PHY_07_CASE",$sformatf("packet=%0d speed=%s length=%0d source_phase=%0d",packet.packet_id,env_cfg.speed.name(),payload.size(),packet.cdr_phase_cycles),UVM_LOW)
      packet.start(env.usb_ag.sequencer);
      case(env_cfg.speed) LS:period=320; FS:period=40; HS:period=1; default:period=40; endcase
      max_wait=(longint'(payload.size()*8+32+(payload.size()*8)/6+48)*period)+100000;
      timeout=0;
      while(env.scoreboard.rx_eop_count==old_eop && longint'(timeout)<max_wait) begin
        @(posedge env_cfg.phy_cfg.vif.clk); timeout++;
      end
      if(env.scoreboard.rx_eop_count==old_eop)
        `uvm_error("PHY_07_MISSING_PACKET",$sformatf("Expected RX packet missing: id=%0d speed=%s length=%0d timeout=%0d",packet.packet_id,env_cfg.speed.name(),payload.size(),timeout))
      if(env.scoreboard.rx_byte_count-old_bytes!=payload.size())
        `uvm_error("PHY_07_DATA_COUNT",$sformatf("RX byte count mismatch id=%0d expected=%0d actual=%0d",packet.packet_id,payload.size(),env.scoreboard.rx_byte_count-old_bytes))
    end
    phase.drop_objection(this);
  endtask
endclass

// PHY-08: malformed and truncated SYNC qualification.
class usb_phy_rx_sync_guard_test extends usb_phy_rx_error_corner_test;
  `uvm_component_utils(usb_phy_rx_sync_guard_test)
  function new(string name="usb_phy_rx_sync_guard_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_08","PHY-08 RX_SYNC: nominal/truncated/overlong SYNC checks",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-09: line-state and EOP malformed packet handling.
class usb_phy_rx_eop_line_fault_test extends usb_phy_fault_test;
  `uvm_component_utils(usb_phy_rx_eop_line_fault_test)
  function new(string name="usb_phy_rx_eop_line_fault_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_09","PHY-09 RX_EOP_LINE: SE1 and malformed EOP response",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-10: bit unstuffing, byte alignment and clean recovery.
class usb_phy_rx_stuff_align_test extends usb_phy_alignment_test;
  `uvm_component_utils(usb_phy_rx_stuff_align_test)
  function new(string name="usb_phy_rx_stuff_align_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_10","PHY-10 RX_STUFF_ALIGN: stuffing and alignment boundaries",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-11: LS/FS bus reset detect and clean post-reset packet. HS reset is a
// separate chirp/negotiation feature and is covered as an explicit interface gap.
class usb_phy_rx_bus_reset_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_rx_bus_reset_test)
  function new(string name="usb_phy_rx_bus_reset_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  virtual task run_phase(uvm_phase phase);
    usb_slave_reset_seq rst_seq;
    byte unsigned recovery[$];
    int unsigned before_reset,before_eop,period;
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    period=env_cfg.usb_bfm_cfg.default_bit_time_cycles;
    if(env_cfg.speed==HS) begin
      // HS reset is not an SE0-only reset in this PHY. Do not mislabel it PASS.
      `uvm_error("PHY11_HS_GAP","HS reset/chirp detect is not exposed by the supplied top-level PHY interface")
    end else begin
      before_reset=env.scoreboard.rx_bus_reset_count;
      rst_seq=usb_slave_reset_seq::type_id::create("rx_bus_reset_seq");
      rst_seq.reset_speed=env_cfg.speed;
      rst_seq.start(env.usb_ag.sequencer);
      repeat(period*4) @(posedge env_cfg.phy_cfg.vif.clk);
      if(env.scoreboard.rx_bus_reset_count<=before_reset)
        `uvm_error("PHY11_RESET","Expected LS/FS bus-reset indication was not observed")
      recovery.push_back(8'h2d); recovery.push_back(8'h00);
      before_eop=env.scoreboard.rx_eop_count;
      env.scoreboard.require_expected_rx=1;
      env.usb_ag.send_packet(recovery);
      for(int t=0;t<period*30 && env.scoreboard.rx_eop_count==before_eop;t++)
        @(posedge env_cfg.phy_cfg.vif.clk);
      if(env.scoreboard.rx_eop_count!=before_eop+1)
        `uvm_error("PHY11_RESET","Clean packet did not recover after bus reset")
    end
    phase.drop_objection(this);
  endtask
endclass

// PHY-12: elastic-buffer prefill, short packets and SIE clock-enable flow.
class usb_phy_rx_elastic_flow_test extends usb_phy_elastic_buffer_test;
  `uvm_component_utils(usb_phy_rx_elastic_flow_test)
  function new(string name="usb_phy_rx_elastic_flow_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_12","PHY-12 RX_EB_FLOW: externally visible elastic output flow",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-13: overflow test deliberately retains its failure because overflow
// cause is not available as a top-level port in this RTL revision.
class usb_phy_rx_elastic_overflow_test extends usb_phy_elastic_overflow_test;
  `uvm_component_utils(usb_phy_rx_elastic_overflow_test)
  function new(string name="usb_phy_rx_elastic_overflow_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_13","PHY-13 RX_EB_OVERFLOW: overflow stimulus and explicit observability gap",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-14: full-path TX/RX integration at selected speed; HS RX is scored.
class usb_phy_full_path_speed_test extends usb_phy_full_path_test;
  `uvm_component_utils(usb_phy_full_path_speed_test)
  function new(string name="usb_phy_full_path_speed_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_14","PHY-14 TOP_INTEGRATION: TX+peer-RX complete packet path",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-16: constrained-random TX, independently randomized packet speed.
class usb_phy_tx_random_traffic_test extends usb_phy_tx_random_test;
  `uvm_component_utils(usb_phy_tx_random_traffic_test)
  function new(string name="usb_phy_tx_random_traffic_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
endclass

// PHY-17: >=500 valid peer RX packets per speed, independently randomized
// packet speed, payload size, content pattern and source phase per packet.
class usb_phy_rx_random_packet_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_rx_random_packet_test)
  function new(string name="usb_phy_rx_random_packet_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  virtual task run_phase(uvm_phase phase);
    usb_phy_speed_permutation speed_perm;
    usb_phy_rx_rand_cfg cfg;
    usb_slave_packet_seq packet;
    int unsigned packet_count,ls_count,fs_count,hs_count,timeout;
    int unsigned clocks_per_bit,old_eop;
    longint unsigned packet_timeout;
    int unsigned total_expected_bytes;
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    if(!$value$plusargs("RX_RANDOM_PACKETS=%d",packet_count)) packet_count=1500;
    if(packet_count<1500)
      `uvm_error("RX_RANDOM_CONFIG","RX random test must generate at least 1500 packets to meet 500 per speed")
    if(packet_count==0) `uvm_fatal("RX_RANDOM_CONFIG","RX_RANDOM_PACKETS cannot be zero")
    env.usb_ag.score_hs_rx=1;
    env.scoreboard.require_expected_rx=1;
    speed_perm=usb_phy_speed_permutation::type_id::create("rx_speed_permutation");
    ls_count=0;fs_count=0;hs_count=0;total_expected_bytes=0;
    for(int unsigned i=0;i<packet_count;i++) begin
      cfg=usb_phy_rx_rand_cfg::type_id::create($sformatf("rx_rand_cfg_%0d",i));
      if((i%3)==0 && !speed_perm.randomize())
        `uvm_fatal("RX_RANDOM","Cannot randomize per-packet speed permutation")
      if(!cfg.randomize() with { speed == speed_perm.order[i%3]; })
        `uvm_fatal("RX_RANDOM","Cannot randomize RX packet attributes")
      select_speed_when_idle(cfg.speed);
      case(cfg.speed)
        LS: begin ls_count++; clocks_per_bit=320; end
        FS: begin fs_count++; clocks_per_bit=40; end
        HS: begin hs_count++; clocks_per_bit=1; end
        default: `uvm_fatal("RX_RANDOM","Unsupported randomized speed")
      endcase
      packet=usb_slave_packet_seq::type_id::create($sformatf("rx_random_packet_%0d",i));
      packet.packet_speed=cfg.speed;
      packet.packet_id=env.usb_ag.next_packet_id++;
      packet.score_packet=1;
      packet.cdr_phase_cycles=cfg.phase_cycles;
      packet.jitter_cycles=0; // Nominal-rate compliant stream; phase is randomized.
      packet.hs_sof_eop=cfg.sof_eop;
      foreach(cfg.payload[j]) packet.payload.push_back(cfg.payload[j]);
      old_eop=env.scoreboard.rx_eop_count;
      total_expected_bytes+=cfg.payload.size();
      `uvm_info("RANDOM_PACKET",$sformatf(
        "Packet_ID=%0d Speed=%s Length=%0d Pattern=%s Phase=%0d Expected_RX=QUEUED",
        packet.packet_id,cfg.speed.name(),cfg.payload.size(),cfg.pattern.name(),cfg.phase_cycles),UVM_LOW)
      packet.start(env.usb_ag.sequencer);
      repeat(cfg.idle_gap_cycles*clocks_per_bit) @(posedge env_cfg.phy_cfg.vif.clk);

      // Per-packet completion check. HS is intentionally not removed from
      // the stimulus: the current RTL has no HS CDR/recovered-sample path, so
      // every missing HS RX packet is a genuine required-feature failure.
      // Continue to following packet speeds after this bounded check.
      if(cfg.speed==HS)
        packet_timeout=10000;
      else
        packet_timeout=(longint'(cfg.payload.size()*8 + 32 +
                         (cfg.payload.size()*8)/6 + 8) * clocks_per_bit) + 100000;
      timeout=0;
      while(env.scoreboard.rx_eop_count==old_eop &&
            longint'(timeout)<packet_timeout) begin
        @(posedge env_cfg.phy_cfg.vif.clk); timeout++;
      end
      if(env.scoreboard.rx_eop_count==old_eop)
        `uvm_error("RX_RANDOM_MISSING",$sformatf(
          "Packet_ID=%0d speed=%s length=%0d was not received before timeout=%0d clocks",
          packet.packet_id,cfg.speed.name(),cfg.payload.size(),timeout))
      else
        `uvm_info("RANDOM_PACKET",$sformatf(
          "Packet_ID=%0d Speed=%s Expected_RX=PASS Actual_RX=PASS",
          packet.packet_id,cfg.speed.name()),UVM_LOW)
    end

    if(ls_count<500 || fs_count<500 || hs_count<500)
      `uvm_error("RX_RANDOM_COVERAGE",$sformatf("Speed counts LS=%0d FS=%0d HS=%0d; minimum is 500 each",ls_count,fs_count,hs_count))
    `uvm_info("RX_RANDOM_SUMMARY",$sformatf(
      "Generated=%0d LS=%0d FS=%0d HS=%0d expected_bytes=%0d observed_EOP=%0d observed_bytes=%0d",
      packet_count,ls_count,fs_count,hs_count,total_expected_bytes,
      env.scoreboard.rx_eop_count,env.scoreboard.rx_byte_count),UVM_NONE)
    phase.drop_objection(this);
  endtask
endclass

// PHY-18: random malformed packets followed by independently checked recovery.
class usb_phy_rx_random_fault_recovery_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_rx_random_fault_recovery_test)
  function new(string name="usb_phy_rx_random_fault_recovery_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  virtual task run_phase(uvm_phase phase);
    usb_phy_speed_permutation speed_perm;
    usb_phy_fault_rand_cfg cfg;
    usb_slave_packet_seq fault_seq;
    byte unsigned recovery[$];
    int unsigned iterations,period,old_eop,timeout;
    int unsigned old_stuff,old_line,old_sync;
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    if(!$value$plusargs("RX_FAULT_ITERATIONS=%d",iterations)) iterations=60;
    env.usb_ag.score_hs_rx=1; env.scoreboard.require_expected_rx=1;
    speed_perm=usb_phy_speed_permutation::type_id::create("fault_speed_permutation");
    period=env_cfg.usb_bfm_cfg.default_bit_time_cycles;
    for(int unsigned i=0;i<iterations;i++) begin
      speed_t spd;
      if((i%3)==0 && !speed_perm.randomize()) `uvm_fatal("RX_FAULT","Speed randomization failed")
      spd=speed_perm.order[i%3];
      select_speed_when_idle(spd);
      cfg=usb_phy_fault_rand_cfg::type_id::create($sformatf("fault_cfg_%0d",i));
      if(!cfg.randomize()) `uvm_fatal("RX_FAULT","Fault randomization failed")
      fault_seq=usb_slave_packet_seq::type_id::create($sformatf("fault_seq_%0d",i));
      fault_seq.packet_speed=spd; fault_seq.packet_id=env.usb_ag.next_packet_id++;
      fault_seq.score_packet=0;
      foreach(cfg.payload[j]) fault_seq.payload.push_back(cfg.payload[j]);
      case(cfg.fault_kind)
        1: begin fault_seq.inject_se1=1; fault_seq.inject_se1_after_byte=cfg.fault_position; end
        2: begin
          fault_seq.omit_stuffed_zero=1;
          fault_seq.omit_stuffed_zero_after_byte=cfg.fault_position;
        end
        3: fault_seq.break_sync=1;
      endcase
      `uvm_info("RX_FAULT_RANDOM",$sformatf("iteration=%0d speed=%s fault=%0d position=%0d length=%0d",
        i,spd.name(),cfg.fault_kind,cfg.fault_position,cfg.payload.size()),UVM_LOW)
      old_eop=env.scoreboard.rx_eop_count;
      old_stuff=env.scoreboard.rx_stuff_error_count;
      old_line=env.scoreboard.rx_line_error_count;
      old_sync=env.scoreboard.rx_sync_error_count;
      fault_seq.start(env.usb_ag.sequencer);
      case(spd) LS:period=320; FS:period=40; HS:period=1; default:period=40; endcase
      timeout=0;
      while(timeout < period*(cfg.payload.size()*8+64) &&
            ((cfg.fault_kind==1 && env.scoreboard.rx_line_error_count==old_line) ||
             (cfg.fault_kind==2 && spd!=HS && env.scoreboard.rx_stuff_error_count==old_stuff) ||
             (cfg.fault_kind==2 && spd==HS && env.scoreboard.rx_eop_count==old_eop) ||
             (cfg.fault_kind==3 && env.scoreboard.rx_sync_error_count==old_sync))) begin
        @(posedge env_cfg.phy_cfg.vif.clk); timeout++;
      end
      case(cfg.fault_kind)
        1: if(env.scoreboard.rx_line_error_count==old_line)
             `uvm_error("RX_FAULT_STATUS",$sformatf("SE1 fault was not reported at speed=%s packet=%0d",spd.name(),i))
        2: if(spd==HS) begin
             if(env.scoreboard.rx_eop_count==old_eop)
               `uvm_error("RX_FAULT_STATUS",$sformatf("HS unstuffed-bit termination was not detected at packet=%0d",i))
             if(env.scoreboard.rx_stuff_error_count!=old_stuff)
               `uvm_error("RX_FAULT_STATUS","HS unstuffed-bit termination must not be reported as LS/FS rx_stuff_err")
           end else if(env.scoreboard.rx_stuff_error_count==old_stuff)
             `uvm_error("RX_FAULT_STATUS",$sformatf("Missing stuffed zero was not reported at speed=%s packet=%0d",spd.name(),i))
        3: if(env.scoreboard.rx_sync_error_count==old_sync)
             `uvm_error("RX_FAULT_STATUS",$sformatf("Malformed SYNC was not reported at speed=%s packet=%0d",spd.name(),i))
      endcase
      repeat(cfg.recovery_gap_cycles*period + period*4) @(posedge env_cfg.phy_cfg.vif.clk);
      recovery.delete(); recovery.push_back(8'h2d); recovery.push_back(8'h00); recovery.push_back(8'ha5);
      old_eop=env.scoreboard.rx_eop_count;
      env.usb_ag.send_packet(recovery);
      timeout=0;
      while(env.scoreboard.rx_eop_count==old_eop && timeout<period*80+10000) begin
        @(posedge env_cfg.phy_cfg.vif.clk); timeout++;
      end
      if(env.scoreboard.rx_eop_count==old_eop)
        `uvm_error("RX_FAULT_RECOVERY",$sformatf("No clean recovery packet after fault %0d at %s",cfg.fault_kind,spd.name()))
    end
    if(env_cfg.speed==HS && env.scoreboard.rx_eop_count==0)
      `uvm_error("RX_FAULT_HS","HS RX faults and recovery were attempted but no HS RX path produced decoded packets")
    phase.drop_objection(this);
  endtask
endclass

// PHY-19: randomized external source phase; no unsupported integer-clock
// jitter is mislabeled as compliant. HS receive remains an explicit attempt.
class usb_phy_cdr_random_timing_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_cdr_random_timing_test)
  function new(string name="usb_phy_cdr_random_timing_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  virtual task run_phase(uvm_phase phase);
    usb_phy_speed_permutation speed_perm;
    usb_slave_packet_seq packet;
    int unsigned iterations,period,old_eop,phase_offset,timeout,jitter_offset;
    byte unsigned payload[$];
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    if(!$value$plusargs("CDR_RANDOM_ITERATIONS=%d",iterations)) iterations=90;
    speed_perm=usb_phy_speed_permutation::type_id::create("cdr_speed_permutation");
    env.scoreboard.require_expected_rx=1; env.usb_ag.score_hs_rx=1;
    period=env_cfg.usb_bfm_cfg.default_bit_time_cycles;
    payload.push_back(8'h2d); payload.push_back(8'hff); payload.push_back(8'h55);
    for(int unsigned i=0;i<iterations;i++) begin
      speed_t spd;
      if((i%3)==0 && !speed_perm.randomize()) `uvm_fatal("CDR_RANDOM","Speed randomization failed")
      spd=speed_perm.order[i%3];
      select_speed_when_idle(spd);
      case(spd) LS:period=320; FS:period=40; HS:period=1; default:period=40; endcase
      phase_offset=$urandom_range(0,7);
      // The testbench is clocked at 480 MHz with integer-cycle BFM durations.
      // +/-1 clock is within LS source-rate tolerance, but exceeds the FS
      // source-rate budget; HS has one clock per bit and no sub-clock step.
      jitter_offset=(spd==LS) ? $urandom_range(0,1) : 0;
      packet=usb_slave_packet_seq::type_id::create($sformatf("cdr_random_%0d",i));
      packet.packet_speed=spd; packet.packet_id=env.usb_ag.next_packet_id++;
      packet.cdr_phase_cycles=phase_offset; packet.jitter_cycles=jitter_offset; packet.score_packet=1;
      foreach(payload[j]) packet.payload.push_back(payload[j]);
      old_eop=env.scoreboard.rx_eop_count;
      `uvm_info("CDR_RANDOM",$sformatf("iteration=%0d speed=%s source_phase=%0d alternating_jitter_clocks=%0d",i,spd.name(),phase_offset,jitter_offset),UVM_LOW)
      packet.start(env.usb_ag.sequencer);
      timeout=0;
      while(env.scoreboard.rx_eop_count==old_eop && timeout<period*40+10000) begin
        @(posedge env_cfg.phy_cfg.vif.clk); timeout++;
      end
      if(env.scoreboard.rx_eop_count==old_eop)
        `uvm_error("CDR_RANDOM",$sformatf("No receive completion at iteration %0d speed=%s",i,spd.name()))
    end
    `uvm_error("CDR_RANDOM_RATE_GAP","Random source phase and LS +/-1-clock jitter were exercised, but programmable compliant ppm frequency offset and sub-clock FS/HS jitter are unavailable on the current integer-cycle USB BFM interface")
    phase.drop_objection(this);
  endtask
endclass

// PHY-20: randomized EB fill/stall/recovery. Since the overflow cause is not
// a phy_top output, this test intentionally fails the required observability.
class usb_phy_elastic_random_stress_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_elastic_random_stress_test)
  function new(string name="usb_phy_elastic_random_stress_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  virtual task run_phase(uvm_phase phase);
    usb_phy_speed_permutation speed_perm;
    usb_slave_packet_seq packet;
    byte unsigned recovery[$];
    int unsigned iterations,period,packet_len,gate_phase,hold_after,recovery_gap;
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    if(!$value$plusargs("EB_RANDOM_ITERATIONS=%d",iterations)) iterations=30;
    speed_perm=usb_phy_speed_permutation::type_id::create("eb_speed_permutation");
    period=env_cfg.usb_bfm_cfg.default_bit_time_cycles;
    for(int unsigned n=0;n<iterations;n++) begin
      speed_t spd;
      if((n%3)==0 && !speed_perm.randomize()) `uvm_fatal("EB_RANDOM","Speed randomization failed")
      spd=speed_perm.order[n%3]; select_speed_when_idle(spd);
      case(spd) LS:period=320; FS:period=40; HS:period=1; default:period=40; endcase
      packet=usb_slave_packet_seq::type_id::create($sformatf("eb_stress_%0d",n));
      packet.packet_speed=spd; packet.packet_id=env.usb_ag.next_packet_id++; packet.score_packet=0;
      packet_len=$urandom_range(20,40);
      repeat(packet_len) packet.payload.push_back($urandom);
      gate_phase=$urandom_range(0,7);
      hold_after=$urandom_range(period,period*8);
      recovery_gap=$urandom_range(period,period*12);
      repeat(gate_phase) @(posedge env_cfg.phy_cfg.vif.clk);
      @(negedge env_cfg.phy_cfg.vif.clk); env_cfg.phy_cfg.vif.sie_clk_gate=1'b0;
      packet.start(env.usb_ag.sequencer);
      repeat(hold_after) @(posedge env_cfg.phy_cfg.vif.clk);
      @(negedge env_cfg.phy_cfg.vif.clk); env_cfg.phy_cfg.vif.sie_clk_gate=1'b1;
      repeat(recovery_gap) @(posedge env_cfg.phy_cfg.vif.clk);
      recovery.delete(); recovery.push_back(8'h2d); recovery.push_back(8'h00);
      env.scoreboard.require_expected_rx=1;
      env.usb_ag.send_packet(recovery);
      repeat(period*20) @(posedge env_cfg.phy_cfg.vif.clk);
      `uvm_info("EB_RANDOM_PACKET",$sformatf("iteration=%0d speed=%s length=%0d gate_phase=%0d gate_hold_after=%0d recovery_gap=%0d",n,spd.name(),packet_len,gate_phase,hold_after,recovery_gap),UVM_LOW)
    end
    `uvm_error("EB_RANDOM_INTERFACE_GAP","Random elastic-buffer overflow was stimulated, but rx_eb_overflow cause is not routed to a top-level DUT port; overflow coverage cannot sign off")
    phase.drop_objection(this);
  endtask
endclass

// PHY-21: mixed TX/RX direction, speed, and payload randomization in one run.
class usb_phy_mixed_path_random_regression_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_mixed_path_random_regression_test)
  function new(string name="usb_phy_mixed_path_random_regression_test",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  virtual task run_phase(uvm_phase phase);
    usb_phy_speed_permutation speed_perm;
    usb_phy_rx_rand_cfg cfg;
    usb_directed_tx_seq tx;
    int unsigned iterations,tx_count,rx_count,period;
    int unsigned tx_ls,tx_fs,tx_hs,rx_ls,rx_fs,rx_hs;
    bit first_direction;
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    if(!$value$plusargs("MIXED_ITERATIONS=%d",iterations)) iterations=90;
    speed_perm=usb_phy_speed_permutation::type_id::create("mixed_speed_permutation");
    env.usb_ag.score_hs_rx=1; env.scoreboard.require_expected_rx=1;
    period=env_cfg.usb_bfm_cfg.default_bit_time_cycles; tx_count=0; rx_count=0;
    tx_ls=0;tx_fs=0;tx_hs=0;rx_ls=0;rx_fs=0;rx_hs=0;
    first_direction=$urandom_range(0,1);
    for(int unsigned n=0;n<iterations;n++) begin
      speed_t spd; bit do_tx;
      if((n%3)==0 && !speed_perm.randomize()) `uvm_fatal("MIXED_RANDOM","Speed randomization failed")
      if((n%6)==0) first_direction=$urandom_range(0,1);
      do_tx=((n%6)<3) ? first_direction : !first_direction;
      spd=speed_perm.order[n%3]; select_speed_when_idle(spd);
      case(spd) LS:period=320; FS:period=40; HS:period=1; default:period=40; endcase
      cfg=usb_phy_rx_rand_cfg::type_id::create($sformatf("mixed_cfg_%0d",n));
      if(!cfg.randomize() with { speed==spd; payload.size() inside {[1:64]}; })
        `uvm_fatal("MIXED_RANDOM","Mixed packet payload randomization failed")
      if(do_tx) begin
        tx=usb_directed_tx_seq::type_id::create($sformatf("mixed_tx_%0d",n));
        tx.packet_speed=spd;
        tx.is_sof=cfg.sof_eop;
        foreach(cfg.payload[j]) tx.bytes.push_back(cfg.payload[j]);
        tx.start(env.phy_ag.sequencer); tx_count++;
        case(spd) LS:tx_ls++; FS:tx_fs++; HS:tx_hs++; endcase
      end else begin
        usb_slave_packet_seq rx;
        int unsigned old_eop,rx_timeout;
        longint unsigned rx_timeout_limit;
        rx=usb_slave_packet_seq::type_id::create($sformatf("mixed_rx_%0d",n));
        rx.packet_speed=spd; rx.packet_id=env.usb_ag.next_packet_id++; rx.score_packet=1;
        rx.hs_sof_eop=cfg.sof_eop;
        foreach(cfg.payload[j]) rx.payload.push_back(cfg.payload[j]);
        old_eop=env.scoreboard.rx_eop_count;
        rx.start(env.usb_ag.sequencer); rx_count++;
        case(spd) LS:rx_ls++; FS:rx_fs++; HS:rx_hs++; endcase
        rx_timeout_limit=(longint'(cfg.payload.size()*8 + 32 +
                          (cfg.payload.size()*8)/6 + 8) * period) + 100000;
        rx_timeout=0;
        while(env.scoreboard.rx_eop_count==old_eop &&
              longint'(rx_timeout)<rx_timeout_limit) begin
          @(posedge env_cfg.phy_cfg.vif.clk); rx_timeout++;
        end
        if(env.scoreboard.rx_eop_count==old_eop)
          `uvm_error("MIXED_RANDOM",$sformatf(
            "Expected RX packet missing: iteration=%0d speed=%s id=%0d",
            n,spd.name(),rx.packet_id))
      end
    end
    if(tx_count==0 || rx_count==0) `uvm_error("MIXED_RANDOM","Both TX and RX directions were not exercised")
    if(tx_ls==0 || tx_fs==0 || tx_hs==0 || rx_ls==0 || rx_fs==0 || rx_hs==0)
      `uvm_error("MIXED_RANDOM_COVERAGE",$sformatf("Direction/speed bins missing: TX LS/FS/HS=%0d/%0d/%0d RX LS/FS/HS=%0d/%0d/%0d",tx_ls,tx_fs,tx_hs,rx_ls,rx_fs,rx_hs))
    if(env.scoreboard.rx_eop_count==0) `uvm_error("MIXED_RANDOM","No valid RX completion; HS failures remain signoff failures")
    phase.drop_objection(this);
  endtask
endclass

// Shared explicit interface-gap test base. A missing top-level port/control is
// a sign-off failure and is never silently converted to a pass or warning.
class usb_phy_interface_gap_base extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_interface_gap_base)
  function new(string name="usb_phy_interface_gap_base",uvm_component parent=null);
    super.new(name,parent);
  endfunction
  virtual function string gap_test_id(); return "UNASSIGNED"; endfunction
  virtual function string gap_feature(); return "Required PHY control/observation interface is absent"; endfunction
  virtual task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    `uvm_error("INTERFACE_MISSING",$sformatf(
      "%s BLOCKED: %s. No synthetic result is generated; sign-off remains FAIL.",gap_test_id(),gap_feature()))
    phase.drop_objection(this);
  endtask
endclass

// PHY-22: HS reset/chirp negotiation, hub response, termination and chirp gap.
class usb_phy_hs_reset_chirp_gap_test extends usb_phy_interface_gap_base;
  `uvm_component_utils(usb_phy_hs_reset_chirp_gap_test)
  function new(string name="usb_phy_hs_reset_chirp_gap_test",uvm_component parent=null); super.new(name,parent); endfunction
  virtual function string gap_test_id(); return "PHY-22"; endfunction
  virtual function string gap_feature(); return "HS reset/chirp K-J negotiation, hub response window and termination-select controls are not exposed at phy_top"; endfunction
endclass

// PHY-23: suspend/resume/remote wakeup digital control and state reporting.
class usb_phy_suspend_resume_gap_test extends usb_phy_interface_gap_base;
  `uvm_component_utils(usb_phy_suspend_resume_gap_test)
  function new(string name="usb_phy_suspend_resume_gap_test",uvm_component parent=null); super.new(name,parent); endfunction
  virtual function string gap_test_id(); return "PHY-23"; endfunction
  virtual function string gap_feature(); return "Suspend/resume and remote-wakeup drive/control indications are not exposed at phy_top"; endfunction
endclass

// PHY-24: pull-up/termination and connect/disconnect / port-detect controls.
class usb_phy_port_detect_gap_test extends usb_phy_interface_gap_base;
  `uvm_component_utils(usb_phy_port_detect_gap_test)
  function new(string name="usb_phy_port_detect_gap_test",uvm_component parent=null); super.new(name,parent); endfunction
  virtual function string gap_test_id(); return "PHY-24"; endfunction
  virtual function string gap_feature(); return "Connect/disconnect qualification, pull-up/termination selection and port-detect comparator outputs are absent"; endfunction
endclass

// PHY-25: USB test packet/test-mode and hub/repeater operation.
class usb_phy_testmode_hub_gap_test extends usb_phy_interface_gap_base;
  `uvm_component_utils(usb_phy_testmode_hub_gap_test)
  function new(string name="usb_phy_testmode_hub_gap_test",uvm_component parent=null); super.new(name,parent); endfunction
  virtual function string gap_test_id(); return "PHY-25"; endfunction
  virtual function string gap_feature(); return "TEST_SE0_NAK/TEST_J/TEST_K/TEST_PACKET and hub TEST_FORCE_ENABLE role controls are absent"; endfunction
endclass

// PHY-26: malformed SYNC/encoding/stuffing error response.
class usb_phy_rx_encoding_error_test extends usb_phy_rx_error_corner_test;
  `uvm_component_utils(usb_phy_rx_encoding_error_test)
  function new(string name="usb_phy_rx_encoding_error_test",uvm_component parent=null); super.new(name,parent); endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_26","PHY-26 RX_INJECT_ENCODING: encoding and stuffing error scenarios",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-27: malformed line state/reset interruption and recovery.
class usb_phy_rx_line_reset_error_test extends usb_phy_fault_test;
  `uvm_component_utils(usb_phy_rx_line_reset_error_test)
  function new(string name="usb_phy_rx_line_reset_error_test",uvm_component parent=null); super.new(name,parent); endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_27","PHY-27 RX_INJECT_LINE_RESET: line and reset fault scenario",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-28: RX buffer error test; shares real overflow stimulus and explicit
// top-level observability failure with PHY-13.
class usb_phy_rx_buffer_error_test extends usb_phy_elastic_overflow_test;
  `uvm_component_utils(usb_phy_rx_buffer_error_test)
  function new(string name="usb_phy_rx_buffer_error_test",uvm_component parent=null); super.new(name,parent); endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_28","PHY-28 RX_INJECT_BUFFER: stall/overflow and recovery",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-29: source clock/default bit period checking via actual TX pin monitor.
// Clock parameter sweep cannot be selected by the current top-level/filelist.
class usb_phy_tx_data_rate_clk_test extends usb_phy_tx_corner_test;
  `uvm_component_utils(usb_phy_tx_data_rate_clk_test)
  function new(string name="usb_phy_tx_data_rate_clk_test",uvm_component parent=null); super.new(name,parent); endfunction
  task run_phase(uvm_phase phase);
    phase.raise_objection(this);
    `uvm_info("TRACE_PHY_29","PHY-29 TX_RATE_CLK: exact source-symbol period is checked by usb_tx_wire_checker",UVM_LOW)
    super.run_phase(phase);
    `uvm_error("TX_RATE_PARAMETER_GAP","The current top-level exposes only the default clock parameter; requested CLK_HZ sweep and non-integer divisor characterization are not executable")
    phase.drop_objection(this);
  endtask
endclass

// PHY-30: externally visible DP/DM integrity assertions plus wire checker.
class usb_phy_tx_line_integrity_test extends usb_phy_tx_corner_test;
  `uvm_component_utils(usb_phy_tx_line_integrity_test)
  function new(string name="usb_phy_tx_line_integrity_test",uvm_component parent=null); super.new(name,parent); endfunction
  task run_phase(uvm_phase phase);
    `uvm_info("TRACE_PHY_30","PHY-30 TX_LINE_INTEGRITY: pin X/Z, SE1, ownership and speed timing SVA",UVM_LOW)
    super.run_phase(phase);
  endtask
endclass

// PHY-31: capture actual end-to-next-start idle interval; the owner/minimum
// threshold is explicitly unresolved in the source test plan (OD-1).
class usb_phy_tx_inter_packet_gap_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_tx_inter_packet_gap_test)
  function new(string name="usb_phy_tx_inter_packet_gap_test",uvm_component parent=null); super.new(name,parent); endfunction
  virtual task run_phase(uvm_phase phase);
    usb_directed_tx_seq first_pkt,next_pkt;
    int unsigned cycles,gap_cycles;
    bit saw_end;
    bit previous_valid;
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    first_pkt=usb_directed_tx_seq::type_id::create("ipg_first");
    next_pkt=usb_directed_tx_seq::type_id::create("ipg_next");
    first_pkt.packet_speed=env_cfg.speed; next_pkt.packet_speed=env_cfg.speed;
    first_pkt.bytes.push_back(8'h2d); first_pkt.bytes.push_back(8'h00);
    next_pkt.bytes.push_back(8'ha5); next_pkt.bytes.push_back(8'h5a);
    gap_cycles=0; cycles=0; saw_end=0; previous_valid=0;
    fork
      begin
        forever begin
          @(posedge env_cfg.phy_cfg.vif.clk);
          if(saw_end && env_cfg.phy_cfg.vif.tx_valid===1'b0) gap_cycles++;
          if(saw_end && previous_valid===1'b0 && env_cfg.phy_cfg.vif.tx_valid===1'b1) break;
          previous_valid=env_cfg.phy_cfg.vif.tx_valid;
          cycles++;
          if(cycles>1000000) break;
        end
      end
      begin
        first_pkt.start(env.phy_ag.sequencer);
        wait(env_cfg.phy_cfg.vif.tx_valid===1'b0);
        saw_end=1;
        next_pkt.start(env.phy_ag.sequencer);
      end
    join_any
    disable fork;
    `uvm_info("TX_IPG",$sformatf("Observed idle clocks between TX packets=%0d speed=%s",gap_cycles,env_cfg.speed.name()),UVM_LOW)
    `uvm_error("TX_IPG_OWNER_UNRESOLVED","Measured inter-packet gap, but minimum ownership/limit is unresolved in source plan note OD-1; cannot declare compliance PASS")
    phase.drop_objection(this);
  endtask
endclass

// PHY-32: maximum speed-dependent byte count at the physical TX pins.
class usb_phy_tx_max_length_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_tx_max_length_test)
  function new(string name="usb_phy_tx_max_length_test",uvm_component parent=null); super.new(name,parent); endfunction
  virtual task run_phase(uvm_phase phase);
    usb_directed_tx_seq seq;
    byte unsigned bytes[$];
    int unsigned length,before_packets,before_bytes,timeout;
    phase.raise_objection(this);
    wait(env_cfg.phy_cfg.vif.rst_n===1'b1);
    case(env_cfg.speed) LS:length=8; FS:length=1026; HS:length=1027; default:length=0; endcase
    if(length==0) `uvm_fatal("TX_MAX_LEN","Unsupported speed")
    for(int i=0;i<length;i++) begin
      case(i%5)
        0:bytes.push_back(8'hff); 1:bytes.push_back(8'h7f);
        2:bytes.push_back(8'h00); 3:bytes.push_back(8'h55);
        default:bytes.push_back($urandom);
      endcase
    end
    before_packets=env.tx_wire_checker.packets_checked;
    before_bytes=env.scoreboard.serial_tx_bytes_checked;
    seq=usb_directed_tx_seq::type_id::create("maximum_length_packet");
    seq.packet_speed=env_cfg.speed;
    foreach(bytes[i]) seq.bytes.push_back(bytes[i]);
    seq.start(env.phy_ag.sequencer);
    timeout=0;
    while((env.tx_wire_checker.packets_checked<before_packets+1 ||
           env.scoreboard.serial_tx_bytes_checked<before_bytes+length) && timeout<2_000_000) begin
      @(posedge env_cfg.phy_cfg.vif.clk); timeout++;
    end
    if(env.tx_wire_checker.packets_checked!=before_packets+1 ||
       env.scoreboard.serial_tx_bytes_checked!=before_bytes+length)
      `uvm_error("TX_MAX_LEN",$sformatf("Maximum packet was not fully checked: speed=%s bytes=%0d",env_cfg.speed.name(),length))
    phase.drop_objection(this);
  endtask
endclass

// PHY-33: intentionally violate valid/ready stable-source rule. The SVA must
// fire; the architecture contract must separately define bounded abort behavior.
class usb_phy_tx_sie_contract_violation_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_tx_sie_contract_violation_test)
  function new(string name="usb_phy_tx_sie_contract_violation_test",uvm_component parent=null); super.new(name,parent); endfunction
  virtual task run_phase(uvm_phase phase);
    virtual usb_phy_if #(8) vif;
    int unsigned timeout;
    phase.raise_objection(this);
    vif=env_cfg.phy_cfg.vif; wait(vif.rst_n===1'b1);
    @(negedge vif.clk); vif.sie_valid=1; vif.sie_sop=1; vif.sie_eop=0; vif.sie_data=8'hff; vif.sof_packet=0;
    timeout=0;
    while(vif.sie_ready!==1'b0 && timeout<1000) begin @(negedge vif.clk); timeout++; end
    if(vif.sie_ready!==1'b0)
      `uvm_error("SIE_NEGATIVE","Could not create READY-low condition for contract violation")
    else begin
      // Break the protocol deliberately while stalled.
      @(negedge vif.clk); vif.sie_valid=0; vif.sie_sop=0; vif.sie_data=8'h00;
      repeat(3) @(posedge vif.clk);
    end
    @(negedge vif.clk); vif.sie_valid=0; vif.sie_sop=0; vif.sie_eop=0; vif.sie_data=0;
    repeat(100) @(posedge vif.clk);
    `uvm_error("SIE_CONTRACT_RESPONSE_UNDEFINED","SVA is expected to flag the invalid source sequence; bounded PHY recovery behavior is not specified by available microarchitecture document OD-2")
    phase.drop_objection(this);
  endtask
endclass

// PHY-34: sweep all eight SIE enable phases and capture measurable latency.
// Pass/fail limit depends on the absent TX microarchitecture specification.
class usb_phy_tx_latency_phase_test extends usb_phy_base_test;
  `uvm_component_utils(usb_phy_tx_latency_phase_test)
  function new(string name="usb_phy_tx_latency_phase_test",uvm_component parent=null); super.new(name,parent); endfunction
  virtual task run_phase(uvm_phase phase);
    usb_directed_tx_seq seq;
    byte unsigned bytes[$];
    int unsigned phase_idx,cycle_count,timeout;
    int signed first_accept_cycle,first_sync_cycle,last_accept_cycle,tx_end_cycle;
    int signed sync_latency,eop_tail_latency,tx_duration;
    int signed min_sync,max_sync,min_tail,max_tail;
    bit accepted,seen_sync,seen_end;
    virtual usb_phy_if #(8) vif;
    phase.raise_objection(this);
    vif=env_cfg.phy_cfg.vif; wait(vif.rst_n===1'b1);
    bytes.push_back(8'h2d); bytes.push_back(8'h55); bytes.push_back(8'ha5);
    min_sync='1; max_sync=0; min_tail='1; max_tail=0;
    for(phase_idx=0;phase_idx<8;phase_idx++) begin
      seq=usb_directed_tx_seq::type_id::create($sformatf("latency_phase_%0d",phase_idx));
      seq.packet_speed=env_cfg.speed; foreach(bytes[i]) seq.bytes.push_back(bytes[i]);
      repeat(phase_idx) @(posedge vif.clk);
      cycle_count=0; first_accept_cycle=-1; first_sync_cycle=-1;
      last_accept_cycle=-1; tx_end_cycle=-1; accepted=0; seen_sync=0; seen_end=0;
      fork
        seq.start(env.phy_ag.sequencer);
        begin
          timeout=0;
          while(!seen_end && timeout<1_000_000) begin
            @(posedge vif.clk);
            if(first_accept_cycle<0 && vif.sie_clk_en && vif.sie_valid && vif.sie_ready) begin
              first_accept_cycle=int'(cycle_count); accepted=1;
            end
            if(vif.sie_clk_en && vif.sie_valid && vif.sie_ready && vif.sie_eop)
              last_accept_cycle=int'(cycle_count);
            if(!seen_sync && vif.tx_valid===1'b1) begin
              first_sync_cycle=int'(cycle_count); seen_sync=1;
            end
            if(seen_sync && vif.tx_valid===1'b0) begin
              tx_end_cycle=int'(cycle_count); seen_end=1;
            end
            cycle_count++; timeout++;
          end
          if(!seen_end) `uvm_error("TX_LATENCY","No complete externally visible TX packet before latency watchdog")
        end
      join
      if(!accepted || first_sync_cycle<first_accept_cycle ||
         tx_end_cycle<last_accept_cycle || last_accept_cycle<0) begin
        `uvm_error("TX_LATENCY","Could not measure all SIE-accept/SYNC/EOP timing events")
      end else begin
        sync_latency=first_sync_cycle-first_accept_cycle;
        eop_tail_latency=tx_end_cycle-last_accept_cycle;
        tx_duration=tx_end_cycle-first_sync_cycle;
        if(sync_latency<min_sync) min_sync=sync_latency;
        if(sync_latency>max_sync) max_sync=sync_latency;
        if(eop_tail_latency<min_tail) min_tail=eop_tail_latency;
        if(eop_tail_latency>max_tail) max_tail=eop_tail_latency;
        `uvm_info("TX_LATENCY",$sformatf(
          "phase=%0d speed=%s SIE_accept_to_SYNC=%0d clocks last_byte_accept_to_tx_end=%0d clocks tx_valid_duration=%0d clocks",
          phase_idx,env_cfg.speed.name(),sync_latency,eop_tail_latency,tx_duration),UVM_LOW)
      end
    end
    `uvm_info("TX_LATENCY",$sformatf(
      "Eight-phase measured range: SIE-to-SYNC min/max=%0d/%0d clocks; last-byte-to-EOP-end min/max=%0d/%0d clocks",
      min_sync,max_sync,min_tail,max_tail),UVM_NONE)
    `uvm_error("TX_LATENCY_LIMIT_UNSPECIFIED","The observed latencies are measured, but pass/fail min/max bounds are absent from the supplied TX microarchitecture specification; cannot sign off latency compliance")
    phase.drop_objection(this);
  endtask
endclass
