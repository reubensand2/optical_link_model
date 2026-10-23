`timescale 1ps / 1fs

module deserializer_1to64_128G (
    input   logic           clk_64g,
    input   logic           rst_n,
    input   logic           data_in,
    output  logic   [63:0]  data_out,
    output  wire            clk_parallel
);

    logic clk_32g, clk_16g, clk_8g, clk_4g, clk_2g;
    logic [31:0] data_32b;
    logic [15:0] data_16b;
    logic [7:0]  data_8b;
    logic [3:0]  data_4b;
    logic [1:0]  data_2b;
    assign clk_parallel = clk_2g;

    clk_divider clk_64to32 (
        .clk(clk_64g),
        .rst_n(rst_n),
        .clk_divided(clk_32g)
    );

    clk_divider clk_32to16 (
        .clk(clk_32g),
        .rst_n(rst_n),
        .clk_divided(clk_16g)
    );

    clk_divider clk_16to8 (
        .clk(clk_16g),
        .rst_n(rst_n),
        .clk_divided(clk_8g)
    );

    clk_divider clk_8to4 (
        .clk(clk_8g),
        .rst_n(rst_n),
        .clk_divided(clk_4g)
    );

    clk_divider clk_4to2 (
        .clk(clk_4g),
        .rst_n(rst_n),
        .clk_divided(clk_2g)
    );

    des_stage #(.WIDTH(1)) des_1to2 (
        .clk(clk_64g),
        .rst_n(rst_n),
        .data_in(data_in),
        .data_out(data_2b)
    );

    des_stage #(.WIDTH(2)) des_2to4 (
        .clk(clk_32g),
        .rst_n(rst_n),
        .data_in(data_2b),
        .data_out(data_4b)
    );

    des_stage #(.WIDTH(4)) des_4to8 (
        .clk(clk_16g),
        .rst_n(rst_n),
        .data_in(data_4b),
        .data_out(data_8b)
    );

    des_stage #(.WIDTH(8)) des_8to16 (
        .clk(clk_8g),
        .rst_n(rst_n),
        .data_in(data_8b),
        .data_out(data_16b)
    );

    des_stage #(.WIDTH(16)) des_16to32 (
        .clk(clk_4g),
        .rst_n(rst_n),
        .data_in(data_16b),
        .data_out(data_32b)
    );

    des_stage #(.WIDTH(32)) des_32to64 (
        .clk(clk_2g),
        .rst_n(rst_n),
        .data_in(data_32b),
        .data_out(data_out)
    );
    

endmodule


module des_stage #(
    parameter WIDTH = 8
) (
    input   logic                   clk,
    input   logic                   rst_n,
    input   logic [WIDTH-1:0]       data_in,
    output  logic [(2*WIDTH)-1:0]   data_out
);
    logic [WIDTH-1:0] out_upper_buff;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            out_upper_buff <= '0;
        else
            out_upper_buff <= data_in;
    end

    always_ff @(negedge clk or negedge rst_n) begin
        if (!rst_n)
            data_out <= '0;
        else begin
            data_out[(2*WIDTH)-1:WIDTH] <= out_upper_buff;
            data_out[WIDTH-1:0]         <= data_in;
        end
    end
endmodule

// Temporary digital receiver. Replace the deserializer assembly with the ADC
// when the analog path is added. Requires clk_divider from serializer.sv.
module pam4_rx_digital #(
    parameter int unsigned B_DAC = 7
) (
    input  logic clk_half_rate,
    input  logic rst_n,
    input  logic check_en, // Assert after the complete link pipeline has filled.
    input  logic signed [B_DAC-1:0] data_in,
    output wire clk_parallel,
    output wire signed [B_DAC-1:0] samples [63:0],
    output logic [127:0] recovered_bits, // Bit 0 is earliest in time.
    output wire checker_ready,         // Phase acquired; not a lock guarantee.
    output wire global_error,          // Error in the most recently checked word.
    output wire [127:0] bit_errors,
    output wire [63:0] error_count,
    output wire [63:0] bit_count
);
    wire [63:0] lane_data [B_DAC-1:0];
    wire [B_DAC-1:0] lane_clocks;
    assign clk_parallel = lane_clocks[0];

    for (genvar b = 0; b < B_DAC; b++) begin : bit_lanes
        deserializer_1to64_128G deserializer (
            .clk_64g(clk_half_rate), .rst_n(rst_n), .data_in(data_in[b]),
            .data_out(lane_data[b]), .clk_parallel(lane_clocks[b])
        );
        // Reverse the TX packing: deserializer bit 63 is the earliest sample.
        for (genvar i = 0; i < 64; i++) begin : sample_wiring
            assign samples[i][b] = lane_data[b][63-i];
        end
    end

    // Exact inverse of TX Gray mapping. This is a digital bypass demapper,
    // not an analog slicer. Unexpected levels produce X and fail checking.
    always_comb begin
        for (int i = 0; i < 64; i++) begin
            case ($signed(samples[i]))
                -3: {recovered_bits[2*i], recovered_bits[2*i+1]} = 2'b00;
                -1: {recovered_bits[2*i], recovered_bits[2*i+1]} = 2'b01;
                 1: {recovered_bits[2*i], recovered_bits[2*i+1]} = 2'b11;
                 3: {recovered_bits[2*i], recovered_bits[2*i+1]} = 2'b10;
                default: {recovered_bits[2*i], recovered_bits[2*i+1]} = 'x;
            endcase
        end
    end

    // Deserializer words update on the falling parallel edge; check on rising.
    prbs13_checker_128b prbs_check (
        .clk(clk_parallel), .rst_n(rst_n), .en(check_en),
        .data_in(recovered_bits), .ready(checker_ready),
        .global_error(global_error), .bit_errors(bit_errors),
        .error_count(error_count), .bit_count(bit_count)
    );
endmodule

module prbs13_checker_128b (
    input  logic clk,
    input  logic rst_n,
    input  logic en,
    input  logic [127:0] data_in,
    output logic ready,
    output logic global_error,
    output logic [127:0] bit_errors,
    output logic [63:0] error_count,
    output logic [63:0] bit_count
);
    logic [12:0] expected_state, expected_next;
    logic [12:0] acquired_state;
    logic [127:0] errors_next;
    integer word_errors;

    always_comb begin
        logic [12:0] s;
        // Learn phase from the last 13 received bits, oldest at index 0.
        // Advance 13 times to predict the first 13 bits of the next word.
        for (int i = 0; i < 13; i++) s[i] = data_in[115+i];
        for (int i = 0; i < 13; i++)
            s = {s[12] ^ s[2] ^ s[1] ^ s[0], s[12:1]};
        acquired_state = s;

        s = expected_state;
        errors_next = '0;
        word_errors = 0;
        for (int i = 0; i < 128; i++) begin
            // Case inequality counts an unknown received bit as an error.
            errors_next[i] = (data_in[i] !== s[0]);
            word_errors = word_errors + errors_next[i];
            s = {s[12] ^ s[2] ^ s[1] ^ s[0], s[12:1]};
        end
        expected_next = s;
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            expected_state <= '0;
            ready <= 1'b0;
            global_error <= 1'b0;
            bit_errors <= '0;
            error_count <= '0;
            bit_count <= '0;
        end else if (!en) begin
            // Disabling starts a fresh measurement and reacquisition.
            expected_state <= '0;
            ready <= 1'b0;
            global_error <= 1'b0;
            bit_errors <= '0;
            error_count <= '0;
            bit_count <= '0;
        end else if (!ready) begin
            // The acquisition word is excluded from BER counts. It must be
            // clean: acquisition learns phase, rather than proving PRBS lock.
            if (!$isunknown(data_in) && acquired_state != 13'b0) begin
                expected_state <= acquired_state;
                ready <= 1'b1;
            end
            global_error <= $isunknown(data_in) || acquired_state == 13'b0;
        end else begin
            // Free-run the reference; errors never feed back into it.
            expected_state <= expected_next;
            bit_errors <= errors_next;
            global_error <= |errors_next;
            error_count <= error_count + word_errors;
            bit_count <= bit_count + 64'd128;
        end
    end
endmodule
