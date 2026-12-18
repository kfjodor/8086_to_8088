module bridge_8086_8088_max (
    input  wire        clk,
    input  wire        reset,
    // 8086 Bus (Maximum Mode)
    inout  wire [15:0] cpu_ad,
    input  wire [3:0]  cpu_a16_19,
    input  wire        cpu_bhe_n,   // Multiplexed BHE# (T1) / S7 (T2-T4)
    input  wire [2:0]  cpu_s,       // {S2, S1, S0}
    output reg         cpu_ready,
    // 8088 Motherboard Socket (Maximum Mode)
    inout  wire [7:0]  xt_ad,
    output wire [7:0]  xt_a8_15,
    output wire [3:0]  xt_a16_19,
    output reg  [2:0]  xt_s,        // {S2, S1, S0} to Intel 8288
    input  wire        xt_ready
);

    reg [19:0] addr_latch;
    reg        bhe_n_latch;
    reg [7:0]  data_low_latch;
    reg [2:0]  active_s;
    reg        in_cycle;
    reg        second_byte;
    reg        passive_gap;

    // Decode status codes:
    // 000 = INTA, 001 = IOR, 010 = IOW, 011 = HALT
    // 100 = CODE, 101 = MEMR, 110 = MEMW, 111 = PASSIVE
    wire s_in_is_transfer = (cpu_s != 3'b111) && (cpu_s != 3'b011) && (cpu_s != 3'b000);
    wire is_inta          = (active_s == 3'b000);
    wire is_read          = (active_s == 3'b001) || (active_s == 3'b100) || (active_s == 3'b101);
    wire is_write         = (active_s == 3'b010) || (active_s == 3'b110);
    wire is_transfer      = is_read || is_write;

    // Evaluate 16-bit vs 8-bit access using latched T1 signals
    wire is_16bit     = (~addr_latch[0]) & (~bhe_n_latch) & is_transfer;
    wire is_high_only = addr_latch[0] & (~bhe_n_latch) & is_transfer;

    // T1 cycle start detection (transition out of PASSIVE 111)
    wire cycle_start = (!in_cycle) && (cpu_s != 3'b111);

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            in_cycle       <= 1'b0;
            second_byte    <= 1'b0;
            passive_gap    <= 1'b0;
            cpu_ready      <= 1'b1;
            active_s       <= 3'b111;
            addr_latch     <= 20'h00000;
            bhe_n_latch    <= 1'b1;
            data_low_latch <= 8'h00;
        end else begin
            if (cycle_start) begin
                // Sample address and BHE# strictly during T1
                addr_latch  <= {cpu_a16_19, cpu_ad};
                bhe_n_latch <= cpu_bhe_n;
                active_s    <= cpu_s;
                in_cycle    <= 1'b1;
                second_byte <= 1'b0;
                passive_gap <= 1'b0;
                // Insert wait states immediately if this is an aligned 16-bit transfer
                cpu_ready   <= ~((~cpu_ad[0]) & (~cpu_bhe_n) & s_in_is_transfer);
            end else if (in_cycle) begin
                if (is_16bit && !second_byte && !passive_gap) begin
                    if (xt_ready) begin
                        if (is_read) data_low_latch <= xt_ad;
                        passive_gap <= 1'b1; // 1-clock 111 gap to reset Intel 8288
                    end
                end else if (passive_gap) begin
                    passive_gap <= 1'b0;
                    second_byte <= 1'b1;
                end else if (second_byte && xt_ready) begin
                    cpu_ready   <= 1'b1;
                    if (cpu_s == 3'b111) in_cycle <= 1'b0;
                end else if (!is_16bit && xt_ready) begin
                    cpu_ready   <= 1'b1;
                    if (cpu_s == 3'b111) in_cycle <= 1'b0;
                end
            end
        end
    end

    // Drive S2:S0 to Intel 8288 on the 8088 motherboard
    always @(*) begin
        if (passive_gap)
            xt_s = 3'b111;
        else if (in_cycle && second_byte)
            xt_s = active_s;
        else
            xt_s = cpu_s;
    end

    // Address output to 8088 socket (substitute A0 = 1 during second byte of word transfer)
    wire [7:0] xt_addr_low = {addr_latch[7:1], second_byte ? 1'b1 : addr_latch[0]};
    assign xt_a8_15  = addr_latch[15:8];
    assign xt_a16_19 = addr_latch[19:16];

    // Multiplexed XT_AD[7:0] bus:
    // - Drive address during T1 of real transfers (do NOT drive during INTA, where AD is floated)
    // - Drive write data during T2-T4 of write cycles
    wire [7:0] write_byte = (second_byte || is_high_only) ? cpu_ad[15:8] : cpu_ad[7:0];
    assign xt_ad = (cycle_start && s_in_is_transfer) ? xt_addr_low :
                   (in_cycle && !cycle_start && is_write) ? write_byte : 8'hZZ;

    // Return data to 8086 CPU_AD[15:0]:
    // - During INTA read phase, pass 8259A interrupt vector on lower byte D0-D7
    // - During Memory/IO read phase, steer low/high bytes or combined 16-bit word
    wire [7:0] read_low  = second_byte ? data_low_latch : xt_ad;
    wire [7:0] read_high = (second_byte || is_high_only) ? xt_ad : 8'hFF;
    wire       cpu_drive_read = in_cycle && !cycle_start && (is_read || is_inta);

    assign cpu_ad = cpu_drive_read ? {read_high, read_low} : 16'hZZZZ;

endmodule
