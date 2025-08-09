module top(
input sys_clk,
output IO0,
output IO1,
output IO2,
output LED0,
output LED1,
output LED2,
output LCD_CLK,
output LCD_HS,
output LCD_VS,
output [5:0] LCD_B,
output [5:0] LCD_G,
output [5:0] LCD_R,
output LCD_DE,
output HS_FB,
input HS_BUF,
input VS_BUF,
input DOT_CLK,
input SIG_LO,
input SIG_HI
//output VGA_HS,
//output VGA_VS,
//output VGA_BH,
//output VGA_BL,
//output VGA_GH,
//output VGA_GL,
//output VGA_RH,
//output VGA_RL
);

reg [24:0] cnt;
assign IO0 = cnt[24:23] == 0;
//assign IO1 = cnt[24:23] == 1;
//assign IO2 = cnt[23:22] == 1;

//assign VGA_HS = hs;
//assign VGA_VS = vs;
//assign VGA_RH = 0;
//assign VGA_RL = 0;
//assign VGA_BH = 0;
//assign VGA_BL = 0;
//assign VGA_GH = lcd_de ? (cnt_hs[5:0] == 0 || cnt_vs[4:0] == 0) : 0;
//assign VGA_GL = lcd_de ? 1'b1 : 0;

always @ (posedge sys_clk) begin
  cnt <= cnt + 1;
end

assign LED0 = 1;
assign LED1 = 0;
assign LED2 = 1;

///////////////////////////////////////////////////////
// Video pipeline
///////////////////////////////////////////////////////
reg disp_clk; // 25M
// derive display clock
always @ (posedge sys_clk) begin
  disp_clk <= ~disp_clk;
end

reg [9:0] cnt_disp_hs;
reg [9:0] cnt_disp_vs;

// drive display sync (800x525)
always @ (posedge disp_clk) begin
  if (cnt_disp_hs == 799) begin
    cnt_disp_hs <= 0;
	 if (cnt_disp_vs == 524)
	   cnt_disp_vs <= 0;
	 else
	   cnt_disp_vs <= cnt_disp_vs + 1;
  end else begin
    cnt_disp_hs <= cnt_disp_hs + 1;
  end
end
// 16,640,30,114
wire disp_hs = cnt_disp_hs < 656 || cnt_disp_hs >= 686;
// 7, 480, 3, 35
wire disp_vs = cnt_disp_vs < 487 || cnt_disp_vs >= 490;
wire disp_de = cnt_disp_hs >= 16 && cnt_disp_hs < 656 && cnt_disp_vs >= 7 && cnt_disp_vs < 487;

assign LCD_CLK = disp_clk;
assign LCD_HS = disp_hs;
assign LCD_VS = disp_vs;
assign LCD_DE = disp_de;

reg [9:0] cnt_inp_hs;
reg [8:0] cnt_inp_vs;
reg [4:0] vs_high_cnt;
assign HS_FB = cnt_inp_hs >= 614;
// generate DOT_CLK feeback
always @ (posedge DOT_CLK) begin
  if (vs_high_cnt == 5'h1f && !VS_BUF) begin
    cnt_inp_hs <= 0;
	 cnt_inp_vs <= 0;
  end else begin
    if (cnt_inp_hs == 667) begin
      cnt_inp_hs <= 0;
		cnt_inp_vs <= cnt_inp_vs + 1;
    end else
      cnt_inp_hs <= cnt_inp_hs + 1;
  end
  if (VS_BUF)
    vs_high_cnt <= vs_high_cnt < 5'h1f ? vs_high_cnt + 1 : 5'h1f;
  else
    vs_high_cnt <= 0;
end

reg fifo_wr_en;
reg [31:0] fifo_wr_data;
reg [13:0] pix_in_save;
wire [1:0] pix_in = {SIG_HI, SIG_LO};

wire [5:0] inp_h_pos = cnt_inp_hs[8:3] - 8;
wire [8:0] inp_v_pos = cnt_inp_vs - 24;

// puts pixel data into the fifo
// each packet has 16 pix, horiz, vert position
always @ (posedge DOT_CLK) begin
  if (cnt_inp_hs >= 56 && cnt_inp_hs < 568 && cnt_inp_vs >= 24 && cnt_inp_vs < 280) begin
	 if (cnt_inp_hs[2:0] == 7) begin
	   fifo_wr_en <= 1;
		// 32 bit
		fifo_wr_data <= {pix_in, pix_in_save, inp_v_pos[7:0], inp_h_pos, 2'b11};
	 end else begin
	   pix_in_save[{cnt_inp_hs[2:0], 1'b1} -: 2 ] <= pix_in;
		fifo_wr_en <= 0;
	 end
  end else begin
    fifo_wr_en <= 0;
  end
end

wire fifo_empty;
wire fifo_full;
reg [15:0] fb_wr_data;
reg [13:0] fb_wr_addr;
wire [31:0] fifo_rd_data;
reg fb_wr_en;
reg fifo_rd_en;

assign IO2 = fifo_full;
assign IO1 = fifo_empty;

// puts pixel data from fifo into memory
always @ (posedge disp_clk) begin
  if (!fifo_empty) begin
    fb_wr_data <= fifo_rd_data[31:16];
    fb_wr_addr <= fifo_rd_data[15:2];
    fb_wr_en   <= 1;
    fifo_rd_en <= 1;
  end else begin
    fifo_rd_en <= 0;
    fb_wr_en   <= 0;
  end
end

reg [13:0] fb_rd_addr;
wire [15:0] fb_rd_data;
reg [15:0] disp_pix;

// puts pixels from memory to the screen
//wire [6:0] disp_x = cnt_disp_hs[9:3] - 2;
wire [9:0] disp_y = cnt_disp_vs - 7;
reg [7:0] disp_x;
reg [3:0] dec_cnt;

always @ (posedge disp_clk) begin
  if (cnt_disp_hs == 5)
    dec_cnt <= 0;
  else if (dec_cnt == 9)
	 dec_cnt <= 0;
  else
    dec_cnt <= dec_cnt + 1;
	 
  if (cnt_disp_hs == 13)
	 disp_x <= 0;
  else if (dec_cnt == 7)
    disp_x <= disp_x + 1;

  if (disp_x < 64) begin
    if (dec_cnt == 8)
      fb_rd_addr <= disp_y[8:0] >= 464 ? {disp_y[8:0] - 232, disp_x[5:0]} : {disp_y[8:1], disp_x[5:0]};
    else if (dec_cnt == 9)
	   disp_pix <= fb_rd_data;
  end else begin
    disp_pix <= 0;
  end
end
wire [15:0] d = disp_pix;
//wire [9:0] lo = {d[14],d[14],d[14],d[12],d[10],d[8],d[6],d[4],d[2],d[0]};
//wire [9:0] hi = {d[15],d[15],d[15],d[13],d[11],d[9],d[7],d[5],d[3],d[1]};
wire [9:0] hi = {d[14],d[14],d[14],d[12],d[10],d[8],d[6],d[4],d[2],d[0]};
wire [9:0] lo = {0,0,d[15],d[13],d[11],d[9],d[7],d[5],d[3],d[1]};
assign LCD_G = disp_de & (lo[dec_cnt] | hi[dec_cnt]) ? 6'h3f : 0;
assign LCD_R = disp_de & hi[dec_cnt] ? 6'h3f : 0;
assign LCD_B = disp_de & hi[dec_cnt] ? 6'h3f : 0;

// fifo: 32 deep, 32bit
pixel_fifo pixel_fifo_inst (
  .wr_clk(DOT_CLK),
  .rd_clk(disp_clk),
  .din(fifo_wr_data),
  .wr_en(fifo_wr_en),
  .rd_en(fifo_rd_en),
  .dout(fifo_rd_data),
  .full(fifo_full),
  .empty(fifo_empty)
);

// memory: 512x256
frame_buf frame_buf_inst (
  .clka(disp_clk),
  .wea(fb_wr_en),
  .addra(fb_wr_addr),
  .dina(fb_wr_data),
  .clkb(disp_clk),
  .addrb(fb_rd_addr),
  .doutb(fb_rd_data)
);

endmodule