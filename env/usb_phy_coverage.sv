// Functional coverage for externally observable PHY transactions and stimulus.
// RX-attempt coverage is sampled from peer packet metadata so HS RX attempts
// remain visible even when the RTL does not return HS data. Actual RX coverage
// is sampled separately and must therefore miss HS bins when HS RX is absent.
class usb_phy_coverage extends uvm_component;
  `uvm_component_utils(usb_phy_coverage)

  virtual usb_phy_if #(8) vif;
  uvm_tlm_analysis_fifo #(usb_bfm_transaction) rx_attempt_fifo;

  int unsigned tx_len;
  int unsigned rx_len;
  int unsigned tx_ones_run;
  int unsigned tx_gap_cycles;
  int unsigned tx_pattern;
  bit tx_sof;
  bit tx_stuff;
  bit tx_stall_seen;
  bit tx_all_zero;
  bit tx_all_ones;
  bit tx_alt;
  bit tx_dense;
  bit rx_error_seen, rx_stuff_seen, rx_align_seen, rx_line_seen;
  bit rx_sync_seen, rx_reset_seen;
  bit rx_active_prev;
  bit [4:0] old_status, new_status;
  speed_t previous_speed;
  bit previous_speed_valid;

  covergroup cg_tx with function sample(speed_t speed, int length,
      int pattern, bit sof, bit stuffing, bit stalled, int eop_kind,
      int gap_class);
    option.per_instance = 1;
    cp_speed: coverpoint speed { bins ls={LS}; bins fs={FS}; bins hs={HS}; }
    cp_length: coverpoint length {
      bins one={1}; bins short_pkt={[2:4]}; bins medium_pkt={[5:64]};
      bins long_pkt={[65:255]}; bins boundary_256={256};
    }
    cp_pattern: coverpoint pattern {
      bins zero={1}; bins ones={2}; bins alternating={3};
      bins dense={4}; bins random={0};
    }
    cp_sof: coverpoint sof { bins normal={0}; bins sof={1}; }
    cp_stuff: coverpoint stuffing { bins no_stuff={0}; bins stuffed={1}; }
    cp_stall: coverpoint stalled { bins no_stall={0}; bins stalled={1}; }
    cp_eop: coverpoint eop_kind { bins lsfs_se0={0}; bins hs_short={1}; bins hs_sof={2}; }
    cp_gap: coverpoint gap_class { bins zero={0}; bins short_gap={1}; bins long_gap={2}; }
    speed_length: cross cp_speed,cp_length;
    speed_pattern: cross cp_speed,cp_pattern;
    speed_stuff: cross cp_speed,cp_stuff;
    speed_eop: cross cp_speed,cp_eop {
      ignore_bins lsfs_hs_eop = binsof(cp_speed) intersect {LS,FS} &&
                                binsof(cp_eop) intersect {1,2};
      ignore_bins hs_se0_eop = binsof(cp_speed) intersect {HS} &&
                               binsof(cp_eop) intersect {0};
    }
    speed_stall: cross cp_speed,cp_stall;
  endgroup

  covergroup cg_rx_actual with function sample(speed_t speed, int length,
      bit rx_error, bit stuff, bit align, bit line_error, bit sync_error,
      bit bus_reset, int overflow_observability);
    option.per_instance = 1;
    cp_speed: coverpoint speed { bins ls={LS}; bins fs={FS}; bins hs={HS}; }
    cp_length: coverpoint length {
      bins one={1}; bins short_pkt={[2:4]}; bins medium_pkt={[5:64]};
      bins long_pkt={[65:255]}; bins boundary_256={256};
    }
    cp_error: coverpoint rx_error { bins clean={0}; bins error={1}; }
    cp_stuff: coverpoint stuff { bins no={0}; bins yes={1}; }
    cp_align: coverpoint align { bins no={0}; bins yes={1}; }
    cp_line: coverpoint line_error { bins no={0}; bins yes={1}; }
    cp_sync: coverpoint sync_error { bins no={0}; bins yes={1}; }
    cp_reset: coverpoint bus_reset { bins no={0}; bins yes={1}; }
    // -1 means the DUT does not expose the overflow cause at its top-level.
    // This bin is deliberately distinct from a real no-overflow observation.
    cp_overflow: coverpoint overflow_observability {
      bins interface_missing={-1}; bins no_overflow={0}; bins overflow={1};
    }
    speed_error: cross cp_speed,cp_error;
    speed_stuff: cross cp_speed,cp_stuff;
  endgroup

  covergroup cg_rx_attempt with function sample(speed_t speed, int length,
      int pattern, int fault, int fault_position, int phase, int jitter,
      int eop_kind);
    option.per_instance = 1;
    cp_speed: coverpoint speed { bins ls={LS}; bins fs={FS}; bins hs={HS}; }
    cp_length: coverpoint length {
      bins one={1}; bins short_pkt={[2:4]}; bins medium_pkt={[5:64]};
      bins long_pkt={[65:255]}; bins boundary_256={256};
    }
    cp_pattern: coverpoint pattern {
      bins random={0}; bins zero={1}; bins ones={2}; bins alternating={3}; bins dense={4};
    }
    cp_fault: coverpoint fault {
      bins clean={0}; bins se1={1}; bins missing_stuff={2};
      bins bad_sync={3}; bins bad_eop={4};
    }
    cp_fault_position: coverpoint fault_position {
      bins no_fault={-1}; bins first_byte={0}; bins early_byte={[1:3]};
      bins middle_byte={[4:15]}; bins late_byte={[16:31]};
    }
    cp_phase: coverpoint phase { bins phase0={0}; bins phase1={[1:2]}; bins phase2={[3:5]}; bins phase3={[6:7]}; }
    cp_jitter: coverpoint jitter { bins nominal={0}; bins small_jitter={1}; bins larger_jitter={[2:$]}; }
    cp_eop: coverpoint eop_kind { bins lsfs_se0={0}; bins hs_normal={1}; bins hs_sof={2}; }
    speed_fault: cross cp_speed,cp_fault;
    speed_pattern: cross cp_speed,cp_pattern;
    speed_eop: cross cp_speed,cp_eop {
      ignore_bins lsfs_hs_eop = binsof(cp_speed) intersect {LS,FS} &&
                                binsof(cp_eop) intersect {1,2};
      ignore_bins hs_se0_eop = binsof(cp_speed) intersect {HS} &&
                               binsof(cp_eop) intersect {0};
    }
    speed_timing: cross cp_speed,cp_phase,cp_jitter;
  endgroup

  covergroup cg_status with function sample(speed_t speed, bit stuff,
      bit align, bit line_error, bit sync_error, bit bus_reset);
    option.per_instance = 1;
    cp_speed: coverpoint speed { bins ls={LS}; bins fs={FS}; bins hs={HS}; }
    cp_status: coverpoint {stuff,align,line_error,sync_error,bus_reset} {
      bins no_error={5'b00000};
      bins stuff_error={5'b10000}; bins align_error={5'b01000};
      bins line_error={5'b00100}; bins sync_error={5'b00010};
      bins bus_reset={5'b00001};
      bins combinations=default;
    }
  endgroup

  covergroup cg_speed_transition with function sample(speed_t old_speed,
                                                        speed_t new_speed);
    option.per_instance = 1;
    cp_old: coverpoint old_speed { bins ls={LS}; bins fs={FS}; bins hs={HS}; }
    cp_new: coverpoint new_speed { bins ls={LS}; bins fs={FS}; bins hs={HS}; }
    old_new: cross cp_old,cp_new;
  endgroup

  covergroup cg_direction with function sample(int direction, speed_t speed,
                                                 int length);
    option.per_instance = 1;
    cp_direction: coverpoint direction { bins tx={0}; bins rx={1}; }
    cp_speed: coverpoint speed { bins ls={LS}; bins fs={FS}; bins hs={HS}; }
    cp_length: coverpoint length { bins short_pkt={[1:4]}; bins normal={[5:64]}; bins long_pkt={[65:$]}; }
    direction_speed: cross cp_direction,cp_speed;
  endgroup

  function new(string name="usb_phy_coverage", uvm_component parent=null);
    super.new(name,parent);
    cg_tx = new();
    cg_rx_actual = new();
    cg_rx_attempt = new();
    cg_status = new();
    cg_speed_transition = new();
    cg_direction = new();
    rx_attempt_fifo = new("rx_attempt_fifo",this);
    tx_len=0; rx_len=0; tx_ones_run=0; tx_gap_cycles=0;
    tx_pattern=0; tx_sof=0; tx_stuff=0; tx_stall_seen=0;
    tx_all_zero=1; tx_all_ones=1; tx_alt=1; tx_dense=1;
    rx_active_prev=0;
    rx_error_seen=0;rx_stuff_seen=0;rx_align_seen=0;rx_line_seen=0;
    rx_sync_seen=0;rx_reset_seen=0;
    old_status='0; previous_speed=FS; previous_speed_valid=0;
  endfunction

  function void build_phase(uvm_phase phase);
    super.build_phase(phase);
    if (!uvm_config_db#(virtual usb_phy_if #(8))::get(this,"","vif",vif))
      `uvm_fatal("USB_COV","Missing usb_phy_if")
  endfunction

  function automatic int classify_tx_pattern();
    if (tx_all_zero) return 1;
    if (tx_all_ones) return 2;
    if (tx_alt && tx_len > 1) return 3;
    if (tx_dense && tx_len > 1) return 4;
    return 0;
  endfunction

  task sample_rx_attempts();
    usb_bfm_transaction tr;
    forever begin
      rx_attempt_fifo.get(tr);
      if (tr == null) begin
        `uvm_error("USB_COV","Null RX-attempt coverage transaction")
        continue;
      end
      cg_rx_attempt.sample(tr.speed,tr.packet_length,
        tr.payload_pattern,tr.fault_type,tr.fault_position,
        tr.cdr_phase_cycles,tr.jitter_cycles,tr.eop_type);
      cg_direction.sample(1,tr.speed,tr.packet_length);
    end
  endtask

  task monitor_vif();
    int this_gap_class;
    forever begin
      @(vif.cb_mon);
      if (vif.cb_mon.rst_n !== 1'b1) begin
        tx_len=0;rx_len=0;tx_ones_run=0;tx_gap_cycles=0;
        tx_sof=0;tx_stuff=0;tx_stall_seen=0;
        tx_all_zero=1;tx_all_ones=1;tx_alt=1;tx_dense=1;
        rx_active_prev=0;rx_error_seen=0;rx_stuff_seen=0;
        rx_align_seen=0;rx_line_seen=0;rx_sync_seen=0;
        rx_reset_seen=0;old_status='0;
        previous_speed_valid=0;
        continue;
      end

      if (previous_speed_valid && vif.cb_mon.usb_speed != previous_speed &&
          !vif.cb_mon.tx_valid && !vif.cb_mon.RxActive)
        cg_speed_transition.sample(previous_speed,vif.cb_mon.usb_speed);
      previous_speed=vif.cb_mon.usb_speed;
      previous_speed_valid=1;

      if (vif.cb_mon.sie_valid && !vif.cb_mon.sie_ready)
        tx_stall_seen=1;
      if (vif.cb_mon.tx_valid===1'b0 && tx_gap_cycles < 1000000)
        tx_gap_cycles++;

      if (vif.cb_mon.sie_clk_en === 1'b1 &&
          vif.cb_mon.sie_valid === 1'b1 && vif.cb_mon.sie_ready === 1'b1) begin
        if (vif.cb_mon.sie_sop) begin
          tx_len=0; tx_sof=vif.cb_mon.sof_packet; tx_stuff=0;
          tx_ones_run=0; tx_all_zero=1; tx_all_ones=1; tx_alt=1; tx_dense=1;
          this_gap_class=(tx_gap_cycles==0) ? 0 : (tx_gap_cycles<=8 ? 1 : 2);
          tx_gap_cycles=0;
        end
        tx_len++;
        tx_all_zero &= (vif.cb_mon.sie_data==8'h00);
        tx_all_ones &= (vif.cb_mon.sie_data==8'hff);
        if (vif.cb_mon.sie_data !== (((tx_len-1) % 2 == 1) ? 8'haa : 8'h55))
          tx_alt=0;
        if (vif.cb_mon.sie_data !== (((tx_len-1) % 2 == 1) ? 8'hff : 8'h7f))
          tx_dense=0;
        for (int b=0;b<8;b++) begin
          if (vif.cb_mon.sie_data[b]) tx_ones_run++;
          else tx_ones_run=0;
          if (tx_ones_run==6) begin tx_stuff=1; tx_ones_run=0; end
        end
        if (vif.cb_mon.sie_eop) begin
          tx_pattern=classify_tx_pattern();
          cg_tx.sample(vif.cb_mon.usb_speed,tx_len,tx_pattern,tx_sof,
            tx_stuff,tx_stall_seen,
            (vif.cb_mon.usb_speed==HS) ? (tx_sof?2:1) : 0,
            this_gap_class);
          cg_direction.sample(0,vif.cb_mon.usb_speed,tx_len);
          tx_len=0;tx_stall_seen=0;
        end
      end

      if (vif.cb_mon.RxActive && !rx_active_prev) begin
        rx_len=0;rx_error_seen=0;rx_stuff_seen=0;rx_align_seen=0;
        rx_line_seen=0;rx_sync_seen=0;rx_reset_seen=0;
      end
      if (vif.cb_mon.RxActive) begin
        if (vif.cb_mon.sie_clk_en===1'b1 && vif.cb_mon.RxValid) rx_len++;
        rx_error_seen |= vif.cb_mon.RxError;
        rx_stuff_seen |= vif.cb_mon.rx_stuff_err;
        rx_align_seen |= vif.cb_mon.rx_align_err;
        rx_line_seen |= vif.cb_mon.rx_line_err;
        rx_sync_seen |= vif.cb_mon.rx_sync_err;
        rx_reset_seen |= vif.cb_mon.rx_bus_reset;
      end
      // Overflow has no phy_top output in this RTL. Do not sample the
      // testbench tie-off as a functional zero; overflow remains an explicit
      // interface-missing coverage bin below.
      new_status={vif.cb_mon.rx_stuff_err,vif.cb_mon.rx_align_err,
                  vif.cb_mon.rx_line_err,vif.cb_mon.rx_sync_err,
                  vif.cb_mon.rx_bus_reset};
      if ((new_status & ~old_status) != 5'b0)
        cg_status.sample(vif.cb_mon.usb_speed,new_status[4],new_status[3],
          new_status[2],new_status[1],new_status[0]);
      old_status=new_status;
      if (!vif.cb_mon.RxActive && rx_active_prev) begin
        cg_rx_actual.sample(vif.cb_mon.usb_speed,rx_len,rx_error_seen,
          rx_stuff_seen,rx_align_seen,rx_line_seen,rx_sync_seen,
          rx_reset_seen,-1);
        rx_len=0;
      end
      rx_active_prev=vif.cb_mon.RxActive;
    end
  endtask

  task run_phase(uvm_phase phase);
    fork
      monitor_vif();
      sample_rx_attempts();
    join
  endtask

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    if ($test$plusargs("COVERAGE_STRICT")) begin
      if (cg_tx.get_inst_coverage() < 100.0)
        `uvm_error("USB_COV_CLOSURE",$sformatf("TX functional coverage incomplete: %0.2f%%",cg_tx.get_inst_coverage()))
      if (cg_rx_actual.get_inst_coverage() < 100.0)
        `uvm_error("USB_COV_CLOSURE",$sformatf("Actual RX functional coverage incomplete: %0.2f%% (HS RX absence must remain visible)",cg_rx_actual.get_inst_coverage()))
      if (cg_rx_attempt.get_inst_coverage() < 100.0)
        `uvm_error("USB_COV_CLOSURE",$sformatf("RX stimulus/attempt coverage incomplete: %0.2f%%",cg_rx_attempt.get_inst_coverage()))
      if (cg_status.get_inst_coverage() < 100.0)
        `uvm_error("USB_COV_CLOSURE",$sformatf("RX status coverage incomplete: %0.2f%%",cg_status.get_inst_coverage()))
    end
  endfunction

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    `uvm_info("USB_COV","========== USB PHY FUNCTIONAL COVERAGE ==========",UVM_NONE)
    `uvm_info("USB_COV",$sformatf("TX wire/SIE coverage          : %0.2f%%",cg_tx.get_inst_coverage()),UVM_NONE)
    `uvm_info("USB_COV",$sformatf("RX actual output coverage    : %0.2f%%",cg_rx_actual.get_inst_coverage()),UVM_NONE)
    `uvm_info("USB_COV",$sformatf("RX peer stimulus coverage    : %0.2f%%",cg_rx_attempt.get_inst_coverage()),UVM_NONE)
    `uvm_info("USB_COV",$sformatf("RX status coverage            : %0.2f%%",cg_status.get_inst_coverage()),UVM_NONE)
    `uvm_info("USB_COV",$sformatf("Speed transition coverage     : %0.2f%%",cg_speed_transition.get_inst_coverage()),UVM_NONE)
    `uvm_info("USB_COV",$sformatf("TX/RX direction coverage      : %0.2f%%",cg_direction.get_inst_coverage()),UVM_NONE)
    `uvm_info("USB_COV","HS RX actual-output bins are intentionally retained; they cannot be waived as unsupported.",UVM_NONE)
  endfunction
endclass
