// Independent USB 2.0 digital PHY reference model.
// Reference-model result. Error flags describe protocol interpretation at the
// external digital pins; they are not copied from DUT diagnostic outputs.
class usb_phy_rx_model_result extends uvm_object;
  `uvm_object_utils(usb_phy_rx_model_result)
  byte unsigned payload[$];
  bit sync_error;
  bit stuff_error;
  bit align_error;
  bit line_error;
  bit eop_error;
  bit hs_stuff_terminated;
  int unsigned payload_bits;
  int unsigned removed_stuff_bits;
  function new(string name="usb_phy_rx_model_result"); super.new(name); endfunction
  function void clear();
    payload.delete(); sync_error=0; stuff_error=0; align_error=0;
    line_error=0; eop_error=0; hs_stuff_terminated=0;
    payload_bits=0; removed_stuff_bits=0;
  endfunction
endclass

// This model is deliberately written from the packet-level protocol rules;
// it does not inspect RTL state or reuse DUT implementation functions.
class usb_phy_reference_model extends uvm_object;
  `uvm_object_utils(usb_phy_reference_model)

  function new(string name = "usb_phy_reference_model");
    super.new(name);
  endfunction

  function automatic int unsigned bit_period(speed_t speed);
    case (speed)
      LS: return 320;
      FS: return 40;
      HS: return 1;
      default: return 0;
    endcase
  endfunction

  // Returns the externally observable {D+,D-} value for a USB line symbol.
  // This mapping is speed dependent because LS uses opposite J/K polarity.
  function automatic logic [1:0] line_symbol(bit is_j, speed_t speed);
    if (speed == LS)
      return is_j ? 2'b01 : 2'b10;
    return is_j ? 2'b10 : 2'b01;
  endfunction

  // Encode SYNC, LSB-first payload, NRZI and bit stuffing, then append the
  // test-plan's speed-specific digital EOP representation.
  function void encode_tx_packet(
      input speed_t speed,
      input byte unsigned payload[$],
      input bit sof_packet,
      input int unsigned lsfs_eop_bits,
      output logic [1:0] symbols[$],
      output int unsigned stuffed_count);
    bit level_j;
    bit data_bit;
    int unsigned ones;
    int unsigned sync_bits;
    symbols.delete();
    stuffed_count = 0;
    if (!(speed inside {LS,FS,HS})) return;
    level_j = 1'b1; // USB bus is in J before SYNC.
    ones = 0;
    sync_bits = (speed == HS) ? 32 : 8;
    for (int unsigned i=0; i<sync_bits; i++) begin
      data_bit = (i == sync_bits-1);
      if (!data_bit) level_j = ~level_j;
      symbols.push_back(line_symbol(level_j,speed));
    end
    // Bit stuffing applies to the data field, not to the SYNC field.
    ones = 0;
    foreach (payload[byte_index]) begin
      for (int unsigned bit_index=0; bit_index<8; bit_index++) begin
        data_bit = payload[byte_index][bit_index];
        if (!data_bit) level_j = ~level_j;
        symbols.push_back(line_symbol(level_j,speed));
        ones = data_bit ? ones+1 : 0;
        if (ones == 6) begin
          level_j = ~level_j;
          symbols.push_back(line_symbol(level_j,speed));
          stuffed_count++;
          ones = 0;
        end
      end
    end
    if (speed == HS) begin
      repeat (sof_packet ? 40 : 8)
        symbols.push_back(line_symbol(~level_j,speed));
    end else begin
      repeat (lsfs_eop_bits)
        symbols.push_back(2'b00);
      symbols.push_back(line_symbol(1'b1,speed));
    end
  endfunction

  // Decode an observed packet waveform. The caller separately checks that
  // the observed SYNC/EOP symbols and duration match the expected waveform.
  // This decoder checks legal J/K data, NRZI, mandatory stuff-zero removal,
  // LSB-first byte reconstruction and byte alignment.
  function bit decode_tx_packet(
      input speed_t speed,
      input bit sof_packet,
      input logic [1:0] symbols[$],
      output byte unsigned decoded[$]);
    int unsigned sync_bits;
    int unsigned eop_symbols;
    int signed data_end;
    bit previous_j;
    bit current_j;
    bit decoded_bit;
    int unsigned ones;
    int unsigned bits_in_byte;
    byte unsigned value;
    logic [1:0] j_symbol;
    logic [1:0] k_symbol;
    bit ok;
    decoded.delete();
    if (!(speed inside {LS,FS,HS})) return 0;
    sync_bits = (speed == HS) ? 32 : 8;
    eop_symbols = (speed == HS) ? (sof_packet ? 40 : 8) : 3;
    data_end = int'(symbols.size()) - int'(eop_symbols);
    if (data_end < int'(sync_bits)) return 0;
    j_symbol = line_symbol(1'b1,speed);
    k_symbol = line_symbol(1'b0,speed);
    // Validate every SYNC symbol against the USB 2.0 alternating pattern
    // followed by the terminal K symbol (8 symbols LS/FS, 32 symbols HS).
    previous_j = 1'b1;
    for (int unsigned sync_index=0; sync_index<sync_bits; sync_index++) begin
      if (sync_index != sync_bits-1) previous_j = ~previous_j;
      if (symbols[sync_index] !== line_symbol(previous_j,speed)) return 0;
    end
    previous_j = (symbols[sync_bits-1] === j_symbol);
    // Reset the stuffing run at the SYNC/data boundary.
    ones = 0;
    bits_in_byte = 0;
    value = '0;
    ok = 1;
    for (int signed index=int'(sync_bits); index<data_end; index++) begin
      if (symbols[index] !== j_symbol && symbols[index] !== k_symbol) begin
        ok = 0;
        continue;
      end
      current_j = (symbols[index] === j_symbol);
      decoded_bit = (current_j == previous_j);
      previous_j = current_j;
      if (ones == 6) begin
        if (decoded_bit !== 1'b0) ok = 0;
        ones = 0;
        continue;
      end
      value[bits_in_byte] = decoded_bit;
      bits_in_byte++;
      ones = decoded_bit ? ones+1 : 0;
      if (bits_in_byte == 8) begin
        decoded.push_back(value);
        value = '0;
        bits_in_byte = 0;
      end
    end
    if (bits_in_byte != 0) ok = 0;
    return ok;
  endfunction

  // Complete digital RX protocol decode from external D+/D- symbol samples.
  // It validates speed-specific SYNC/EOP, performs NRZI decode, removes stuffed
  // zeros, reconstructs LSB-first bytes and classifies protocol errors.
  // The HS bit-stuff violation rule is special: a missing stuffed zero is
  // interpreted as an HS EOP condition rather than an LS/FS rx_stuff_err.
  function void decode_rx_packet(
      input speed_t speed,
      input bit sof_packet,
      input logic [1:0] symbols[$],
      output usb_phy_rx_model_result result);
    int unsigned sync_bits;
    int unsigned eop_symbols;
    int signed data_end;
    bit previous_j, current_j, decoded_bit, last_data_j;
    int unsigned ones, bits_in_byte;
    byte unsigned value;
    logic [1:0] j_symbol, k_symbol;
    int unsigned se0_count;
    result = usb_phy_rx_model_result::type_id::create("rx_model_result");
    result.clear();
    if (!(speed inside {LS,FS,HS})) begin
      result.line_error=1;
      return;
    end
    sync_bits=(speed==HS)?32:8;
    eop_symbols=(speed==HS)?((sof_packet)?40:8):0;
    if (symbols.size() < sync_bits + ((speed==HS)?eop_symbols:2)) begin
      result.sync_error=1;
      result.eop_error=1;
      return;
    end
    j_symbol=line_symbol(1'b1,speed);
    k_symbol=line_symbol(1'b0,speed);
    previous_j=1'b1;
    for(int unsigned s=0;s<sync_bits;s++) begin
      if(s != sync_bits-1) previous_j=~previous_j;
      if(symbols[s] !== line_symbol(previous_j,speed))
        result.sync_error=1;
    end
    if(result.sync_error) return;
    previous_j=(symbols[sync_bits-1]===j_symbol);

    if(speed==HS) begin
      data_end=int'(symbols.size())-int'(eop_symbols);
      if(data_end<int'(sync_bits)) begin result.eop_error=1; return; end
      last_data_j=previous_j;
      if(data_end>int'(sync_bits))
        last_data_j=(symbols[data_end-1]===j_symbol);
      // HS EOP is checked after data decode. This ordering matters because
      // the HS bit-stuff rule treats an unstuffed bit after six consecutive
      // ones as an EOP termination indication. In that case the remainder
      // of the supplied peer waveform is not decoded as payload.
    end else begin
      // LS/FS EOP is SE0 followed by J. The existing PHY digital receive
      // tests exercise the supported 1..3 sampled-SE0 window; report widths
      // outside that documented checker window as malformed.
      if(symbols.size()<sync_bits+2) begin result.eop_error=1; return; end
      if(symbols[int'(symbols.size())-1] !== j_symbol) result.eop_error=1;
      data_end=int'(symbols.size())-1;
      se0_count=0;
      while(data_end>int'(sync_bits) && symbols[data_end-1]===2'b00) begin
        se0_count++;
        data_end--;
      end
      if(se0_count<1 || se0_count>3) result.eop_error=1;
      if(data_end>int'(sync_bits)) last_data_j=(symbols[data_end-1]===j_symbol);
      else last_data_j=previous_j;
      if(result.eop_error) return;
    end

    ones=0; bits_in_byte=0; value='0;
    for(int signed idx=int'(sync_bits);idx<data_end;idx++) begin
      if(symbols[idx]===2'b11) begin
        result.line_error=1;
        continue;
      end
      if(symbols[idx]!==j_symbol && symbols[idx]!==k_symbol) begin
        result.line_error=1;
        continue;
      end
      current_j=(symbols[idx]===j_symbol);
      decoded_bit=(current_j==previous_j);
      previous_j=current_j;
      if(ones==6) begin
        if(decoded_bit!==1'b0) begin
          if(speed==HS) result.hs_stuff_terminated=1;
          else result.stuff_error=1;
        end else begin
          result.removed_stuff_bits++;
        end
        ones=0;
        if(result.hs_stuff_terminated) break;
        if(decoded_bit!==1'b0) begin
          // Continue decoding only to preserve a deterministic result stream;
          // the error flag ensures this packet cannot be accepted as clean.
        end
        continue;
      end
      value[bits_in_byte]=decoded_bit;
      bits_in_byte++;
      result.payload_bits++;
      ones=decoded_bit?(ones+1):0;
      if(bits_in_byte==8) begin
        result.payload.push_back(value);
        value='0;
        bits_in_byte=0;
      end
    end
    if(bits_in_byte!=0) result.align_error=1;
    if(speed==HS && !result.hs_stuff_terminated) begin
      // Normal HS EOP is an unstuffed transition followed by the selected
      // fixed-polarity symbol run. Compare at the actual final data level.
      last_data_j=previous_j;
      if(data_end>int'(sync_bits))
        last_data_j=(symbols[data_end-1]===j_symbol);
      for(int signed e=data_end;e<int'(symbols.size());e++)
        if(symbols[e] !== line_symbol(~last_data_j,speed)) result.eop_error=1;
    end
    if(result.hs_stuff_terminated) begin
      // HS bit-stuff violation is treated as EOP termination, not as a data
      // packet-level stuffing error. Preserve the preceding complete bytes.
      result.eop_error=0;
      result.align_error=(bits_in_byte!=0);
    end
  endfunction

  // Independent RX peer waveform self-check. The peer generator supplies
  // D+/D- line levels in order; this model reconstructs the expected bytes.
  function bit check_peer_rx_packet(
      input speed_t speed,
      input bit sof_packet,
      input logic [1:0] peer_symbols[$],
      input byte unsigned expected[$],
      input int unsigned lsfs_eop_bits);
    byte unsigned decoded[$];
    logic [1:0] expected_symbols[$];
    int unsigned inserted_stuff_bits;
    usb_phy_rx_model_result result;
    encode_tx_packet(speed,expected,sof_packet,lsfs_eop_bits,
                     expected_symbols,inserted_stuff_bits);
    if(peer_symbols.size()!=expected_symbols.size()) return 0;
    foreach(expected_symbols[i])
      if(peer_symbols[i]!==expected_symbols[i]) return 0;
    decode_rx_packet(speed,sof_packet,peer_symbols,result);
    if(result.sync_error || result.stuff_error || result.align_error ||
       result.line_error || result.eop_error || result.hs_stuff_terminated)
      return 0;
    if(result.payload.size()!=expected.size()) return 0;
    foreach(expected[i])
      if(result.payload[i]!==expected[i]) return 0;
    return 1;
  endfunction
endclass
