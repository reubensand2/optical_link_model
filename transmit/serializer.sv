`timescale 1ps / 1fs

module serializer_64to1 (
    input   logic   clk_64g,
    input   logic   rst_n,
    input   logic  [63:0] serializer_in,
    output  logic   data_out,
    output  wire    clk_parallel   // Clock for the upstream DSP output register
);

    logic [31:0] data_32b;
    logic [15:0] data_16b;
    logic [7:0]  data_8b;
    logic [3:0]  data_4b;
    logic [1:0]  data_2b;
    logic clk_32g, clk_16g, clk_8g, clk_4g, clk_2g;

    // Legacy clock names describe ratios, not fixed frequencies.
    // clk_parallel = clk_64g / 32; output changes on both clk_64g edges.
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

    ser_stage_wretime #(.WIDTH(32)) ser_64to32 (
        .clk_slow(clk_2g), 
        .clk_fast(clk_4g),
        .rst_n(rst_n),
        .data_in(serializer_in),
        .data_out(data_32b)
    );

    ser_stage_wretime #(.WIDTH(16)) ser_32to16 (
        .clk_slow(clk_4g), 
        .clk_fast(clk_8g),
        .rst_n(rst_n),
        .data_in(data_32b), 
        .data_out(data_16b)
    );

    ser_stage_wretime #(.WIDTH(8)) ser_16to8 (
        .clk_slow(clk_8g), 
        .clk_fast(clk_16g),
        .rst_n(rst_n),
        .data_in(data_16b), 
        .data_out(data_8b)
    );

    ser_stage_wretime #(.WIDTH(4)) ser_8to4 (
        .clk_slow(clk_16g), 
        .clk_fast(clk_32g),
        .rst_n(rst_n),
        .data_in(data_8b), 
        .data_out(data_4b)
    );

    ser_stage_wretime #(.WIDTH(2)) ser_4to2 (
        .clk_slow(clk_32g), 
        .clk_fast(clk_64g),
        .rst_n(rst_n),
        .data_in(data_4b), 
        .data_out(data_2b)
    );

    // final 2:1 stage (no retiming)
    logic b_latched;

    // latch lower portion
    always_latch begin 
        if(!clk_64g)
            b_latched = data_2b[0];
    end
    
    // mux between direct upper portion and latched lower portion
    assign data_out = clk_64g ? b_latched : data_2b[1];

endmodule

/*
    1. On rising edge of slow: upstream register generates 64 bit word A
    2. When slow clock is low: mux outputs upper half of word A, latches lower half of word A
    3. When slow clock is high: mux outputs latched lower half; upstream register can update
    4. Retime output each half cycle of slow clock (using fast clock)
*/
module ser_stage_wretime #(
    parameter WIDTH = 8
) (
    input  logic                    clk_slow,  // Clock for THIS stage's muxing
    input  logic                    clk_fast,  // Clock for THIS stage's output register
    input  logic                    rst_n,
    input  logic [(2*WIDTH)-1:0]    data_in,
    output logic [WIDTH-1:0]        data_out
);
    logic [WIDTH-1:0] b_latched;
    logic [WIDTH-1:0] mux_out;

    // latch lower portion
    always_latch begin 
        if(!clk_slow)
            b_latched = data_in[WIDTH-1:0];
    end

    // mux between direct upper portion and latched lower portion
    assign mux_out = clk_slow ? b_latched : data_in[(2*WIDTH)-1:WIDTH];

    // retime with fast clock
    always_ff @(posedge clk_fast or negedge rst_n) begin
        if (!rst_n)
            data_out <= '0;
        else
            data_out <= mux_out;
    end
endmodule

module clk_divider (
    input   logic   clk,
    input   logic   rst_n,
    output  logic   clk_divided
);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            clk_divided <= '0;
        else    
            clk_divided <= ~clk_divided;
    end
    
endmodule
