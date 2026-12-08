//  Based on MAME fastfred.cpp (Zsolt Vasvari, BSD-3-Clause)
//  Based on MAME 119.cpp (David Haywood, BSD-3-Clause)

// Two Z80 sound boards with an AY-3-8910 latch interface, selected by mode:
//   mode 0 (Kaneko: Fly-Boy, Fast Freddie, Red Robin, Imago): Z80 at 3.072 MHz (49.152 MHz / 16), ROM 0000-1FFF,
//     RAM 2000-23FF, 3000 = command latch read / NMI mask write (D0), 5000 / 5001 = AY #1 address / data,
//     6000 / 6001 = AY #2 address / data (both AYs at 1.536 MHz), NMI pulsed at 240 Hz while the mask is set.
//   mode 1 (Coreland 119): Z80 at 4 MHz, ROM 0000-3FFF, RAM 8000-83FF; I/O 00 / 01 = AY data / address (AY at 2 MHz),
//     02 and 04 writes = NMI enable (D6), 03 = MC1408 DAC, 04 read = command latch. INT is held while a command is
//     pending (cleared by the latch read); NMI pulsed every 1024 CPU clocks while enabled.
module galaxian_knsnd
(
    input               clk,
    input               reset,
    input               mode,
    input               pause,

    input               cmd_wr,
    input         [7:0] cmd,

    output reg    [7:0] dac = 8'h80,

    output chip_pool_pkg::z80sed_i_t z80sed_1_i,
    input  chip_pool_pkg::z80sed_o_t z80sed_1_o,
    output chip_pool_pkg::ay8910_i_t ay_0_i,
    input  chip_pool_pkg::ay8910_o_t ay_0_o,
    output chip_pool_pkg::ay8910_i_t ay_1_i,
    input  chip_pool_pkg::ay8910_o_t ay_1_o,
    output       [13:0] rom0_a,
    input         [7:0] rom0_d,
    output ram_pool_pkg::pram_i_t [9:0] pr_i,
    input  ram_pool_pkg::pram_o_t [9:0] pr_o
);

// clock enables: Kaneko CPU 49.152 / 16, AY 49.152 / 32; 119 CPU 4 MHz (125 / 1536), AY 2 MHz (125 / 3072)
reg  [4:0] div = 5'd0;
reg [10:0] c19 = 11'd0;
reg [11:0] a19 = 12'd0;
reg        cen19 = 1'b0, aen19 = 1'b0;
always @(posedge clk) begin
    div <= div + 5'd1;
    if (c19 >= 11'd1411) begin c19 <= c19 - 11'd1411; cen19 <= 1'b1; end
    else                 begin c19 <= c19 + 11'd125;  cen19 <= 1'b0; end
    if (a19 >= 12'd2947) begin a19 <= a19 - 12'd2947; aen19 <= 1'b1; end
    else                 begin a19 <= a19 + 12'd125;  aen19 <= 1'b0; end
end
wire cen    = ~pause & (mode ? cen19 : div[3:0] == 4'd0);
wire ay_cen = ~pause & (mode ? aen19 : div == 5'd0);

wire        m1_n, mreq_n, iorq_n, rd_n, wr_n, rfsh_n;
wire [15:0] addr;
wire  [7:0] dout;
reg   [7:0] din;

assign addr   = z80sed_1_o.a;
assign dout   = z80sed_1_o.dout;
assign m1_n   = z80sed_1_o.m1_n   | reset;
assign mreq_n = z80sed_1_o.mreq_n | reset;
assign iorq_n = z80sed_1_o.iorq_n | reset;
assign rd_n   = z80sed_1_o.rd_n   | reset;
assign wr_n   = z80sed_1_o.wr_n   | reset;
assign rfsh_n = z80sed_1_o.rfsh_n | reset;

wire mem = ~mreq_n & rfsh_n;
wire io  = ~iorq_n & m1_n;

reg wr_d = 1'b1, rd_d = 1'b1;
always @(posedge clk) begin wr_d <= wr_n; rd_d <= rd_n; end
wire wr_p = ~wr_n & wr_d;
wire rd_p = ~rd_n & rd_d;

wire rom_cs   = mem && (mode ? addr[15:14] == 2'b00 : addr[15:13] == 3'b000);
wire ram_cs   = mem && (mode ? addr[15:10] == 6'b100000 : addr[15:10] == 6'b001000);
wire latch_rd = mode ? io && addr[7:0] == 8'h04 : mem && addr == 16'h3000;

reg  [7:0] latch = 8'd0;
reg        pending = 1'b0;
reg        nmi_mask = 1'b0;
reg [13:0] nmi_cnt = 14'd0;
reg  [3:0] nmi_hold = 4'd0;

always @(posedge clk) begin
    if (reset) begin
        pending  <= 1'b0;
        nmi_mask <= 1'b0;
        nmi_cnt  <= 14'd0;
        nmi_hold <= 4'd0;
        dac      <= 8'h80;
    end
    else begin
        if (cmd_wr) begin latch <= cmd; pending <= 1'b1; end
        else if (rd_p && latch_rd) pending <= 1'b0;

        if (wr_p && !mode && mem && addr == 16'h3000) nmi_mask <= dout[0];
        if (wr_p && mode && io && (addr[7:0] == 8'h02 || addr[7:0] == 8'h04)) nmi_mask <= dout[6];
        if (wr_p && mode && io && addr[7:0] == 8'h03) dac <= dout;

        if (cen) begin
            if (nmi_cnt == (mode ? 14'd1023 : 14'd12799)) begin
                nmi_cnt <= 14'd0;
                if (nmi_mask) nmi_hold <= 4'd15;
            end
            else nmi_cnt <= nmi_cnt + 14'd1;
            if (nmi_hold != 4'd0) nmi_hold <= nmi_hold - 4'd1;
        end
    end
end

assign z80sed_1_i.reset_n = ~reset;
assign z80sed_1_i.wait_n  = 1'b1;
assign z80sed_1_i.ce      = cen;
assign z80sed_1_i.int_n   = ~(mode & pending);
assign z80sed_1_i.nmi_n   = nmi_hold == 4'd0;
assign z80sed_1_i.di      = din;

assign rom0_a = mode ? addr[13:0] : {1'b0, addr[12:0]};

assign pr_i[8].a_addr = {6'd0, addr[9:0]};
assign pr_i[8].a_d    = dout;
assign pr_i[8].a_we   = ram_cs & ~wr_n;
assign pr_i[8].b_addr = 16'd0;
assign pr_i[8].b_d    = 8'd0;
assign pr_i[8].b_we   = 1'b0;
assign pr_i[7:0] = '0;
assign pr_i[9]   = '0;

// AY bus: Kaneko address_data_w (offset 0 = address, 1 = data) on 5000 / 6000; 119 data_address_w (port 00 = data,
// 01 = address)
wire a0_addr = ~wr_n & (mode ? io & addr[7:0] == 8'h01 : mem & addr == 16'h5000);
wire a0_data = ~wr_n & (mode ? io & addr[7:0] == 8'h00 : mem & addr == 16'h5001);
wire a1_addr = ~wr_n & ~mode & mem & addr == 16'h6000;
wire a1_data = ~wr_n & ~mode & mem & addr == 16'h6001;

assign ay_0_i.rst    = reset;
assign ay_0_i.sel    = 1'b1;
assign ay_0_i.bc2    = 1'b1;
assign ay_0_i.ce     = ay_cen;
assign ay_0_i.bdir   = a0_addr | a0_data;
assign ay_0_i.bc1    = a0_addr;
assign ay_0_i.din    = dout;
assign ay_0_i.ioa_in = 8'hFF;
assign ay_0_i.iob_in = 8'hFF;
assign ay_0_i.ym = 1'b0;

assign ay_1_i.rst    = reset | mode;
assign ay_1_i.sel    = 1'b1;
assign ay_1_i.bc2    = 1'b1;
assign ay_1_i.ce     = ay_cen;
assign ay_1_i.bdir   = a1_addr | a1_data;
assign ay_1_i.bc1    = a1_addr;
assign ay_1_i.din    = dout;
assign ay_1_i.ioa_in = 8'hFF;
assign ay_1_i.iob_in = 8'hFF;
assign ay_1_i.ym = 1'b0;

always @(*) begin
    din = 8'h00;
    if      (~iorq_n & ~m1_n) din = 8'hFF;      // interrupt acknowledge: no vector on the bus (RST 38)
    else if (rom_cs)   din = rom0_d;
    else if (ram_cs)   din = pr_o[8].a_q;
    else if (latch_rd) din = latch;
end

endmodule
