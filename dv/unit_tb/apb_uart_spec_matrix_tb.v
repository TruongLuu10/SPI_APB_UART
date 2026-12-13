`timescale 1ns/1ps
module apb_uart_spec_matrix_tb;
reg pclk=0;
always #20 pclk=~pclk;
reg presetn=1,psel=0,penable=0,pwrite=0,rx=1,cts_n=1;
reg [11:0] paddr=0;
reg [3:0] pstrb=0;
reg [31:0] pwdata=0;
wire pready,pslverr,tx,rts_n,irq;
wire [31:0] prdata;
apb_uart dut(.pclk(pclk),.presetn(presetn),.psel(psel),.penable(penable),
 .pwrite(pwrite),.paddr(paddr),.pstrb(pstrb),.pwdata(pwdata),.pready(pready),
 .pslverr(pslverr),.prdata(prdata),.rx(rx),.cts_n(cts_n),.tx(tx),.rts_n(rts_n),.irq(irq));
integer checks=0,errors=0,reset_mismatches=0;
task check;
 input ok; input [511:0] label_text;
 begin checks=checks+1; if(ok !== 1'b1) begin errors=errors+1;
 $display("FAIL %0s t=%0t",label_text,$time); end end
endtask
task access_bus;
 input wr; input [11:0] a; input [31:0] d; input [3:0] s; input exp_err;
 output [31:0] result;
 begin
 @(negedge pclk);psel=1;penable=0;pwrite=wr;paddr=a;pwdata=d;pstrb=s;
 @(negedge pclk);penable=1;
 @(posedge pclk);result=prdata;
 check(pready===1'b1,"APB ready");check(pslverr===exp_err,"APB error");
 @(negedge pclk);psel=0;penable=0;pwrite=0;pstrb=0;
 end
endtask
reg [31:0] rd;
task write_reg;
 input [11:0] a;input [31:0] d;input [3:0] s;input e;
 begin access_bus(1,a,d,s,e,rd);end
endtask
task read_reg;
 input [11:0] a;
 begin access_bus(0,a,0,0,0,rd);end
endtask
task send_frame;
 input [7:0] d;input integer n,parmode,stops;input real period;
 integer j;reg p;
 begin
 rx=0;#(period);p=0;
 for(j=0;j<n;j=j+1) begin rx=d[j];p=p^d[j];#(period);end
 if(parmode!=0) begin rx=(parmode==1)?p:~p;#(period);end
 rx=1;repeat(stops) #(period);
 end
endtask

// Independent top-port audit: nominal TX plus two back-to-back RX frames per offset.
integer baud_index,n,pm,st,delta,cfg,q,tx_frames=0,rx_frames=0,duplex_frames=0;
integer rates[0:6];
reg [15:0] divisor;
reg [7:0] a,b;
real bit_period,external_period;
task capture_tx;
 input [7:0] expected_byte;input integer len,parmode,stops;input real period;
 integer j;reg p;reg [7:0] actual;
 begin
 @(negedge tx);#(period/2);check(tx===0,"TX start center");
 p=0;actual=0;
 for(j=0;j<len;j=j+1) begin
 #(period);actual[j]=tx;p=p^expected_byte[j];
 check(tx===expected_byte[j],"TX data bit");
 end
 if(parmode!=0) begin #(period);check(tx===((parmode==1)?p:~p),"TX parity");end
 repeat(stops) begin #(period);check(tx===1,"TX stop center");end
 #(period/2+120);
 end
endtask

task receive_byte;
 input [7:0] expected_byte;input real period;
 integer tries;reg found;
 begin
 found=0;tries=0;
 while(!found && tries<160) begin
 read_reg(12'h010);found=rd[1];tries=tries+1;
 if(!found) #(period/8);
 end
 check(found,"RX completion timeout");
 if(found) begin
 check((rd & 32'hc7)===32'h3,"RX flags without parity/frame/overrun");
 read_reg(12'h004);check(rd=== {24'd0,expected_byte},"RX independent data");
 rx_frames=rx_frames+1;
 end
 end
endtask
initial begin
 rates[0]=2400;rates[1]=4800;rates[2]=9600;rates[3]=19200;
 rates[4]=38400;rates[5]=57600;rates[6]=115200;
 #7;presetn=0;repeat(4) @(negedge pclk);presetn=1;cts_n=0;
 repeat(4) @(negedge pclk);
 for(baud_index=0;baud_index<7;baud_index=baud_index+1) begin
 q=$rtoi(25000000.0/rates[baud_index]+0.5);
 divisor=((q%16)<<12)|(q/16);bit_period=q*40.0;
 write_reg(12'h014,{16'd0,divisor},3,0);
 for(n=5;n<=8;n=n+1) for(pm=0;pm<3;pm=pm+1) for(st=1;st<=2;st=st+1) begin
 cfg=(n-5)|((st-1)<<2)|((pm!=0)<<3)|((pm==1)<<4);
 a=(8'ha5^(tx_frames*17)) & ((1<<n)-1);
 b=(~a)&((1<<n)-1);
 write_reg(12'h008,cfg,1,0);write_reg(12'h000,{24'd0,a},1,0);
 fork
 write_reg(12'h00c,1,1,0);
 capture_tx(a,n,pm,st,bit_period);
 join
 read_reg(12'h010);check(rd[0]===1,"TX frame complete");tx_frames=tx_frames+1;
 for(delta=-2;delta<=2;delta=delta+2) begin
 external_period=1.0e9/(rates[baud_index]*(1.0+delta/100.0));
 // Vary launch phase independently of pclk and free-running baud state.
 #(13.0+(rx_frames%4)*10.0);
 fork
 begin send_frame(a,n,pm,st,external_period);send_frame(b,n,pm,st,external_period);end
 begin receive_byte(a,external_period);receive_byte(b,external_period);end
 join
 end
 end
 $display("BAUD_MATRIX baud=%0d tx_cumulative=%0d rx_cumulative=%0d errors=%0d",rates[baud_index],tx_frames,rx_frames,errors);
 end
 // Two different serial streams at once, not loopback. Each of 24 formats.
 for(n=5;n<=8;n=n+1) for(pm=0;pm<3;pm=pm+1) for(st=1;st<=2;st=st+1) begin
 cfg=(n-5)|((st-1)<<2)|((pm!=0)<<3)|((pm==1)<<4);
 a=8'h55 & ((1<<n)-1);b=8'haa & ((1<<n)-1);
 write_reg(12'h008,cfg,1,0);write_reg(12'h000,{24'd0,a},1,0);
 fork
 write_reg(12'h00c,1,1,0);
 capture_tx(a,n,pm,st,8680.0);
 begin #53;send_frame(b,n,pm,st,1.0e9/115200.0);end
 join
 receive_byte(b,8680.0);duplex_frames=duplex_frames+1;
 end
 $display("SPEC_MATRIX_SUMMARY tx_nominal=%0d rx_frames=%0d duplex=%0d checks=%0d errors=%0d",tx_frames,rx_frames,duplex_frames,checks,errors);
 if(errors) $fatal(1,"Spec matrix failed");
 $finish;
end
initial begin #2000000000;$fatal(1,"SPEC_MATRIX_WATCHDOG");end
endmodule
