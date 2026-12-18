module bridge_8086_8088_max (
    input  wire        clk,
    input  wire        reset,
    // 8086 Bus (Maximum Mode)
    inout  wire [15:0] cpu_ad,
    input  wire [3:0]  cpu_a16_19,
    input  wire        cpu_bhe_n,   // Multiplexed BHE# (T1) / S7 (T2-T4)
    input  wire [2:0]  cpu_s,       // {S2, S1, S0}
    output wire        cpu_ready,
    // 8088 Motherboard Socket (Maximum Mode)
    inout  wire [7:0]  xt_ad,
    output wire [7:0]  xt_a8_15,
    output wire [3:0]  xt_a16_19,
    output reg  [2:0]  xt_s,        // {S2, S1, S0} to Intel 8288
    input  wire        xt_ready
);

    // FSM States matching exact 8086/8088 bus T-states
    localparam [3:0]
        S_IDLE    = 4'd0,
        S_T1_LOW  = 4'd1,
        S_T2_LOW  = 4'd2,
        S_T3_LOW  = 4'd3,
        S_GAP     = 4'd4,
        S_T1_HIGH = 4'd5,
        S_T2_HIGH = 4'd6,
        S_T3_HIGH = 4'd7,
        S_T4      = 4'd8;

    reg [3:0]  state;
    reg [19:0] addr_latch;
    reg        bhe_n_latch;
    reg [7:0]  data_low_latch;
    reg [2:0]  active_s;
    reg        inta_second; // Tracks 1st vs 2nd INTA cycle

    // Status decoding:
    // 000 = INTA, 001 = IOR, 010 = IOW, 011 = HALT
    // 100 = CODE, 101 = MEMR, 110 = MEMW, 111 = PASSIVE
    wire s_in_is_transfer = (cpu_s != 3'b111) && (cpu_s != 3'b011) && (cpu_s != 3'b000);
    wire is_inta          = (active_s == 3'b000);
    wire is_halt          = (active_s == 3'b011);
    wire is_read          = (active_s == 3'b001) || (active_s == 3'b100) || (active_s == 3'b101);
    wire is_write         = (active_s == 3'b010) || (active_s == 3'b110);
    wire is_transfer      = is_read || is_write;

    // 16-bit aligned transfer vs 8-bit transfer
    wire is_16bit     = (~addr_latch[0]) & (~bhe_n_latch) & is_transfer;
    wire is_high_only = addr_latch[0] & (~bhe_n_latch) & is_transfer;

    // Detect T1 cycle start when bus exits PASSIVE (111)
    wire cycle_start = (state == S_IDLE) && (cpu_s != 3'b111);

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
                    if (cpu_s != 3'b111) begin
                        // Latch address and BHE# on the T1 clock edge
                        addr_latch  <= {cpu_a16_19, cpu_ad};
                        bhe_n_latch <= cpu_bhe_n;
                        active_s    <= cpu_s;
                        state       <= S_T1_LOW;

                        // Toggle INTA cycle counter (1st INTA = cascade, 2nd INTA = vector)
                        if (cpu_s == 3'b000)
                            inta_second <= ~inta_second;
                        else
                            inta_second <= 1'b0;
                    end
                end

                S_T1_LOW: begin
                    // Address A0-A7 is driven on xt_ad during this clock; advance to T2
                    state <= S_T2_LOW;
                end

                S_T2_LOW: begin
                    // Address hold complete; data phase begins in T3
                    state <= S_T3_LOW;
                end

                S_T3_LOW: begin
                    // Wait for motherboard READY (handles slow ISA/ROM wait states)
                    if (xt_ready) begin
                        if (is_16bit) begin
                            // Capture low byte of 16-bit read and insert 1-clock 8288 reset gap
                            if (is_read)
                                data_low_latch <= xt_ad;
                            state <= S_GAP;
                        end else begin
                            // Single 8-bit transfer, INTA, or HALT completes in T4
                            state <= S_T4;
                        end
                    end
                end

                S_GAP: begin
                    // 1 clock of S2:S0 = 111 so Intel 8288 ends cycle 1 and prepares new ALE
                    state <= S_T1_HIGH;
                end

                S_T1_HIGH: begin
                    // Address {A7:1, 1'b1} is driven on xt_ad during this clock; advance to T2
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
                    // Hold read data on cpu_ad through T4 while 8086 latches it
                    state <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end

    // READY control to 8086 CPU:
    // - Hold READY=0 during multi-byte splitting and whenever XT_READY=0
    // - Release READY=1 once the final T3 completes (so 8086 exits Tw into T4)
    reg cpu_ready_reg;
    always @(*) begin
        case (state)
            S_IDLE: begin
                // Immediately pull READY=0 on T1 if starting a 16-bit split transfer
                if ((cpu_s != 3'b111) && (~cpu_ad[0]) && (~cpu_bhe_n) && s_in_is_transfer)
                    cpu_ready_reg = 1'b0;
                else
                    cpu_ready_reg = xt_ready;
            end
            S_T1_LOW, S_T2_LOW: begin
                cpu_ready_reg = is_16bit ? 1'b0 : xt_ready;
            end
            S_T3_LOW: begin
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
            S_IDLE:    xt_s = cpu_s;
            S_T1_LOW:  xt_s = active_s;
            S_T2_LOW:  xt_s = active_s;
            S_T3_LOW:  xt_s = is_16bit ? active_s : 3'b111; // 8086 returns S2:S0 to 111 in T3
            S_GAP:     xt_s = 3'b111;                       // Passive gap to reset Intel 8288
            S_T1_HIGH: xt_s = active_s;
            S_T2_HIGH: xt_s = active_s;
            S_T3_HIGH: xt_s = 3'b111;
            S_T4:      xt_s = 3'b111;
            default:   xt_s = 3'b111;
        endcase
    end

    // Upper address lines to 8088 socket
    assign xt_a8_15  = addr_latch[15:8];
    assign xt_a16_19 = addr_latch[19:16];

    // Multiplexed XT_AD[7:0] bus control:
    // 1. Drive low address during T1 of both cycles (skip during INTA/HALT)
    // 2. Drive write data during T2/T3/T4 of write cycles
    wire xt_drive_addr = ((state == S_T1_LOW) || (state == S_T1_HIGH)) && is_transfer;
    wire xt_drive_data = is_write && (
        (state == S_T2_LOW)  || (state == S_T3_LOW)  ||
        (state == S_T2_HIGH) || (state == S_T3_HIGH) ||
        (state == S_T4)
    );

    wire [7:0] xt_addr_out  = (state == S_T1_HIGH) ? {addr_latch[7:1], 1'b1} : addr_latch[7:0];
    wire [7:0] xt_write_out = ((state == S_T2_HIGH) || (state == S_T3_HIGH) || (state == S_T4 && is_16bit) || is_high_only)
                              ? cpu_ad[15:8] : cpu_ad[7:0];

    assign xt_ad = xt_drive_addr ? xt_addr_out  :
                   xt_drive_data ? xt_write_out : 8'hZZ;

    // Return read data to 8086 CPU_AD[15:0]:
    // - Active during T2/T3/T4 of Memory/IO reads and 2nd INTA cycle
    wire cpu_drive_low = (is_read || (is_inta && inta_second)) && (
        (state == S_T2_LOW)  || (state == S_T3_LOW)  ||
        (state == S_T2_HIGH) || (state == S_T3_HIGH) ||
        (state == S_T4)
    );

    wire cpu_drive_high = is_read && (is_16bit || is_high_only) && (
        (state == S_T2_LOW)  || (state == S_T3_LOW)  ||
        (state == S_T2_HIGH) || (state == S_T3_HIGH) ||
        (state == S_T4)
    );

    wire [7:0] cpu_read_low  = ((state == S_T2_HIGH) || (state == S_T3_HIGH) || (state == S_T4 && is_16bit))
                               ? data_low_latch : xt_ad;
    wire [7:0] cpu_read_high = xt_ad;

    assign cpu_ad[7:0]  = cpu_drive_low  ? cpu_read_low  : 8'hZZ;
    assign cpu_ad[15:8] = cpu_drive_high ? cpu_read_high : 8'hZZ;

endmodule
