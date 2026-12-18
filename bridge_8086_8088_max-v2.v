module bridge_8086_8088_max (
    input  wire        clk,
    input  wire        reset,
    // 8086 Bus (Maximum Mode)
    inout  wire [15:0] cpu_ad,
    input  wire [3:0]  cpu_a16_19,
    input  wire        cpu_bhe_n,   // Multiplexed BHE# (T1) / S7 (T2-T4)
    input  wire [2:0]  cpu_s,       // {S2, S1, S0}
    input  wire        cpu_lock_n,  // Active-low LOCK# (tie low if unused)
    output wire        cpu_ready,
    // 8088 Motherboard Socket (Maximum Mode)
    inout  wire [7:0]  xt_ad,
    output wire [7:0]  xt_a8_15,
    output wire [3:0]  xt_a16_19,
    output reg  [2:0]  xt_s,        // {S2, S1, S0} to Intel 8288
    input  wire        xt_ready
);

    // FSM States aligned 1:1 with 8086/8088 T-states
    // Note: S_IDLE acts directly as T1 when cpu_s != 3'b111
    localparam [3:0]
        S_IDLE    = 4'd0, // T1 of single cycle OR T1 of low byte (16-bit)
        S_T2_LOW  = 4'd1,
        S_T3_LOW  = 4'd2,
        S_GAP     = 4'd3, // 1-clock passive state (111) to reset Intel 8288
        S_T1_HIGH = 4'd4, // T1 of high byte (16-bit)
        S_T2_HIGH = 4'd5,
        S_T3_HIGH = 4'd6,
        S_T4      = 4'd7;

    reg [3:0]  state;
    reg [19:0] addr_latch;
    reg        bhe_n_latch;
    reg [7:0]  data_low_latch;
    reg [2:0]  active_s;
    reg        inta_second;      // Tracks 1st vs 2nd INTA cycle
    reg        addr_hold_negedge;// Extends A0-A7 hold time by 0.5 clock after T1->T2

    // Live status decoding during T1 (S_IDLE)
    wire s_in_is_transfer = (cpu_s != 3'b111) && (cpu_s != 3'b011) && (cpu_s != 3'b000);
    wire s_in_is_16bit    = s_in_is_transfer && (~cpu_ad[0]) && (~cpu_bhe_n);

    // Latched status decoding during T2-T4
    wire is_inta          = (active_s == 3'b000);
    wire is_halt          = (active_s == 3'b011);
    wire is_read          = (active_s == 3'b001) || (active_s == 3'b100) || (active_s == 3'b101);
    wire is_write         = (active_s == 3'b010) || (active_s == 3'b110);
    wire is_transfer      = is_read || is_write;

    wire is_16bit         = (~addr_latch[0]) & (~bhe_n_latch) & is_transfer;
    wire is_high_only     = addr_latch[0] & (~bhe_n_latch) & is_transfer;

    // Half-clock address hold extension (safe for 74LS373 ALE falling edge on XT board)
    always @(negedge clk or posedge reset) begin
        if (reset)
            addr_hold_negedge <= 1'b0;
        else
            addr_hold_negedge <= ((state == S_IDLE) && s_in_is_transfer) || (state == S_T1_HIGH);
    end

    // Main Bus State Machine
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state          <= S_IDLE;
            addr_latch     <= 20'h00000;
            bhe_n_latch    <= 1'b1;
            data_low_latch <= 8'h00;
            active_s       <= 3'b111;
            inta_second    <= 1'b0;
        end else begin
            case (state)
                S_IDLE: begin
                    // We are currently in T1 of the 8086 bus cycle.
                    // At this rising edge (T1 -> T2), latch address, BHE#, and status.
                    if (cpu_s != 3'b111) begin
                        addr_latch  <= {cpu_a16_19, cpu_ad};
                        bhe_n_latch <= cpu_bhe_n;
                        active_s    <= cpu_s;
                        state       <= S_T2_LOW;

                        if (cpu_s == 3'b000)
                            inta_second <= ~inta_second;
                        else
                            inta_second <= 1'b0;
                    end else if (cpu_lock_n) begin
                        inta_second <= 1'b0;
                    end
                end

                S_T2_LOW: begin
                    // T2 complete -> enter T3
                    state <= S_T3_LOW;
                end

                S_T3_LOW: begin
                    // Wait in Tw until motherboard READY is high
                    if (xt_ready) begin
                        if (is_16bit) begin
                            if (is_read)
                                data_low_latch <= xt_ad;
                            state <= S_GAP;
                        end else begin
                            state <= S_T4;
                        end
                    end
                end

                S_GAP: begin
                    // 1 clock of S2:S0 = 111 so Intel 8288 terminates cycle 1
                    state <= S_T1_HIGH;
                end

                S_T1_HIGH: begin
                    // T1 of second (odd) byte complete -> enter T2
                    state <= S_T2_HIGH;
                end

                S_T2_HIGH: begin
                    state <= S_T3_HIGH;
                end

                S_T3_HIGH: begin
                    if (xt_ready) begin
                        state <= S_T4;
                    end
                end

                S_T4: begin
                    // Cycle finished; return to S_IDLE ready for immediate next T1
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

    // READY control to 8086 CPU:
    // Sampled by 8086 at the end of T2 / Tw to decide whether to insert Tw or proceed to T3/T4
    reg cpu_ready_reg;
    always @(*) begin
        case (state)
            S_IDLE: begin
                cpu_ready_reg = s_in_is_16bit ? 1'b0 : xt_ready;
            end
            S_T2_LOW, S_T3_LOW: begin
                cpu_ready_reg = is_16bit ? 1'b0 : xt_ready;
            end
            S_GAP, S_T1_HIGH, S_T2_HIGH: begin
                cpu_ready_reg = 1'b0;
            end
            S_T3_HIGH: begin
                cpu_ready_reg = xt_ready;
            end
            S_T4: begin
                cpu_ready_reg = 1'b1;
            end
            default: cpu_ready_reg = 1'b1;
        endcase
    end
    assign cpu_ready = cpu_ready_reg;

    // Status lines S2:S0 to Intel 8288 on the 8088 motherboard
    always @(*) begin
        case (state)
            S_IDLE:    xt_s = cpu_s;                        // Live T1 status directly to 8288
            S_T2_LOW:  xt_s = active_s;
            S_T3_LOW:  xt_s = is_16bit ? active_s : 3'b111; // Return to Passive in T3 for 8288 command close
            S_GAP:     xt_s = 3'b111;                       // Passive gap to reset Intel 8288 for 2nd byte
            S_T1_HIGH: xt_s = active_s;
            S_T2_HIGH: xt_s = active_s;
            S_T3_HIGH: xt_s = 3'b111;
            S_T4:      xt_s = 3'b111;
            default:   xt_s = 3'b111;
        endcase
    end

    // Upper address lines to 8088 socket (live during T1, latched during T2-T4)
    assign xt_a8_15  = (state == S_IDLE) ? cpu_ad[15:8] : addr_latch[15:8];
    assign xt_a16_19 = (state == S_IDLE) ? cpu_a16_19   : addr_latch[19:16];

    // Multiplexed XT_AD[7:0] bus control:
    // 1. Drive low address during T1 + 0.5-clock hold (skip during INTA/HALT)
    // 2. Drive write data during T2/T3/GAP/T4 of write cycles (after address hold ends)
    wire xt_addr_phase = ((state == S_IDLE) && s_in_is_transfer) ||
                         (state == S_T1_HIGH) ||
                         addr_hold_negedge;

    wire xt_data_phase = is_write && (~addr_hold_negedge) && (
        (state == S_T2_LOW)  || (state == S_T3_LOW)  ||
        (state == S_GAP)     || // Keep low byte valid while 8288 closes MWTC#/IOWC#
        (state == S_T2_HIGH) || (state == S_T3_HIGH) ||
        (state == S_T4)
    );

    wire [7:0] xt_addr_out = (state == S_IDLE)    ? cpu_ad[7:0] :
                             (state == S_T1_HIGH) ? {addr_latch[7:1], 1'b1} :
                             (addr_hold_negedge && (state == S_T2_HIGH)) ? {addr_latch[7:1], 1'b1} :
                             addr_latch[7:0];

    wire [7:0] xt_write_out = ((state == S_T2_HIGH) || (state == S_T3_HIGH) || (state == S_T4 && is_16bit) || is_high_only)
                              ? cpu_ad[15:8] : cpu_ad[7:0];

    assign xt_ad = xt_addr_phase ? xt_addr_out  :
                   xt_data_phase ? xt_write_out : 8'hZZ;

    // Return read data to 8086 CPU_AD[15:0]:
    // Enabled starting in T3 (after 8086 finishes floating AD0-AD15 in T2) through T4
    wire cpu_drive_low = (is_read || (is_inta && inta_second)) && (
        ((state == S_T3_LOW) && (~is_16bit)) ||
        (state == S_T3_HIGH) ||
        (state == S_T4)
    );

    wire cpu_drive_high = is_read && (
        ((state == S_T3_LOW) && is_high_only) ||
        (state == S_T3_HIGH) ||
        ((state == S_T4) && (is_16bit || is_high_only))
    );

    wire [7:0] cpu_read_low  = ((state == S_T3_HIGH) || (state == S_T4 && is_16bit))
                               ? data_low_latch : xt_ad;
    wire [7:0] cpu_read_high = xt_ad;

    assign cpu_ad[7:0]  = cpu_drive_low  ? cpu_read_low  : 8'hZZ;
    assign cpu_ad[15:8] = cpu_drive_high ? cpu_read_high : 8'hZZ;

endmodule
